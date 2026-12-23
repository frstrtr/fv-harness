/-
FvCodeCheck — what the spec's compiled code may rest on (the gate's stage spec_code).

The fuzz oracle is the compiled model, and the proofs speak about the model's definitions. A `@[csimp]` theorem
`@f = @g` makes the compiler call `g` where the source says `f`, in every definition compiled after it. If its proof is
a `sorry` or an axiom, the oracle runs a function that the proofs say nothing about, and no other stage reads that
theorem: it need not be listed, and it can stand in a module that the Challenge does not import (the oracle's own).

So every module of the locked tree is imported here, each on its own, and of each module's own declarations:
- CSIMP: every entry of Lean's csimp table must name a theorem that rests on permitted axioms only. The attribute can
  also be `local`, which leaves no entry in the compiled module; so every declaration, of whatever kind, whose type has
  the one shape Lean accepts for csimp (`@f = @g` between two constants: Lean.Compiler.CSimp, isConstantReplacement?)
  must be safe and rest on permitted axioms only, tagged or not. A listed theorem is exempt from this second rule: its
  proof is the solution's, which the gate judges.
- SORRY, AXIOM: every constant but the listed theorems, of whatever kind, rests on permitted axioms only. A definition
  or an instance over an axiom or a `sorry` is compiled into the oracle as well, and no other stage reads it. A constant
  may rest on a listed theorem, whose proof is the solution's (`@[simp]` on one makes such a constant). A name of
  definition_names, which the Challenge leaves open for the solution, is exempt itself, unless it is exported: the
  oracle would run the Challenge's body, and the theorems speak about the solution's. What rests on it is not exempt.
- EXPORT: every C name that a declaration is exported under (`@[export c]`), for the gate to compare with the names
  that the fuzzer's other parts define. A definition `main` counts as exported under that name: Lean compiles it so.
- OPAQUE, information only: a constant whose compiled code the kernel does not see (`opaque`, `partial`, `unsafe`). The
  oracle runs it, and no theorem can say what it returns.
A listed theorem is the one that the Challenge has under that name, in the module that declares it there: a module that
the Challenge does not import can declare the same name for another statement, and is exempt from nothing.

Output, parsed by the gate:
  SPEC-CODE <module> CSIMP <name> <why>
  SPEC-CODE <module> SORRY <name>
  SPEC-CODE <module> AXIOM <name> rests on <axioms>
  SPEC-CODE <module> EXPORT <C name> <name>
  SPEC-CODE <module> OPAQUE <name>
  SPEC-CODE <module> OK|FINDINGS <constants> constant(s), <theorems> theorem(s), <entries> csimp
and a last line "SPEC-CODE-DONE <modules>". Any CSIMP, SORRY or AXIOM line is a FAIL.

Run as `lean --run FvCodeCheck.lean ARGS.json`: as for FvSpecCheck, the checker is elaborated against the toolchain
alone and imports the spec's modules at run time (FV_CHALLENGE_PATH), so nothing of the spec runs here.
-/
import Lean

open Lean

namespace FvCodeCheck

structure Args where
  modules : List String
  challenge : String
  listed : List String
  open_ : List String   -- definition_names
  permitted : List String
  deriving FromJson

/-- The axioms that `ns` rest on, all together: one walk over the types and values as imported, which does not go into
`leaves`. (`Lean.collectAxioms`
can answer from lists stored beside the compiled modules, `exportedAxiomsExt`; those are the spec's build output.) -/
def axiomsOf (env : Environment) (ns : Array Name) (leaves : NameSet := {}) : Array Name := Id.run do
  let mut todo := ns
  let mut seen := leaves
  let mut axs : Array Name := #[]
  while !todo.isEmpty do
    let n := todo.back!
    todo := todo.pop
    if seen.contains n then continue
    seen := seen.insert n
    let some ci := env.find? n | continue
    todo := todo ++ ci.type.getUsedConstants
    match ci with
    | .axiomInfo _ => axs := axs.push n
    | .inductInfo v => todo := todo ++ v.ctors
    | _ => if let some v := ci.value? (allowOpaque := true) then todo := todo ++ v.getUsedConstants
  return axs

/-- `@f = @g` between two constants: what Lean's csimp attribute accepts, a little wider (its condition on the
universe parameters is left out). -/
def csimpShape (ty : Expr) : Bool :=
  match ty.eq? with
  | some (_, .const .., .const ..) => true
  | _ => false

/-- listed: the listed theorems that this module declares for the Challenge; open_: the same of definition_names;
leaves: all the listed theorems, where this environment has them from the module that declares them for the Challenge. -/
def checkModule (env : Environment) (m : Name) (listed open_ leaves permitted : NameSet) : Option (Array String) := do
  let i ← env.getModuleIdx? m
  let own := env.header.moduleData[i.toNat]!.constants
  let mut out : Array String := #[]
  -- why a constant may not stand behind a csimp rewrite, if it may not
  let why (n : Name) : Option String :=
    match env.find? n with
    | none => some "is no constant"
    | some ci =>
      if ci.isUnsafe then some "is unsafe" else
      let bad := (axiomsOf env #[n]).filter (!permitted.contains ·)
      if bad.isEmpty then none else some s!"rests on {bad.toList}"
  let entries := (Compiler.CSimp.ext.ext.getModuleEntries env i).map fun
    | .global e => e.thmName
    | .scoped _ e => e.thmName
  let mut seen : NameSet := {}
  for n in entries do
    seen := seen.insert n
    unless env.find? n matches some (.thmInfo _) do
      out := out.push s!"SPEC-CODE {m} CSIMP {n} is not a theorem"; continue
    if let some w := why n then out := out.push s!"SPEC-CODE {m} CSIMP {n} {w}"
  for ci in own do
    if csimpShape ci.type && !seen.contains ci.name && !listed.contains ci.name then
      if let some w := why ci.name then out := out.push s!"SPEC-CODE {m} CSIMP {ci.name} {w}"
  let exported : NameSet := (exportAttr.ext.getModuleEntries env i).foldl (fun s (n, _) => s.insert n) {}
  let names := (own.map (·.name)).filter fun n => !listed.contains n && !(open_.contains n && !exported.contains n)
  -- all together first: one walk over what they share
  unless (axiomsOf env names leaves).all permitted.contains do
    for n in names do
      let bad := (axiomsOf env #[n] leaves).filter (!permitted.contains ·)
      if bad.contains ``sorryAx then out := out.push s!"SPEC-CODE {m} SORRY {n}"
      else unless bad.isEmpty do out := out.push s!"SPEC-CODE {m} AXIOM {n} rests on {bad.toList}"
  let word := if out.isEmpty then "OK" else "FINDINGS"
  for (n, c) in exportAttr.ext.getModuleEntries env i do
    out := out.push s!"SPEC-CODE {m} EXPORT {c} {n}"
  if own.any fun | .defnInfo v => v.name == `main | .opaqueInfo v => v.name == `main | _ => false then out := out.push s!"SPEC-CODE {m} EXPORT main main"
  for ci in own do
    -- but not Lean's own unsafe twin of a definition that the kernel has (`f._unsafe_rec` of a recursive f, `f._impl`).
    -- That it is Lean's own and not the author's is known from the spec lint alone, which refuses these names in the text.
    let twin := (ci.isUnsafe || ci.isPartial) && match ci.name with
      | .str p "_unsafe_rec" | .str p "_impl" => env.contains p
      | _ => false
    if (ci.isUnsafe || ci.isPartial || ci matches .opaqueInfo _) && !twin then
      out := out.push s!"SPEC-CODE {m} OPAQUE {ci.name}"
  let thms := own.filter fun | .thmInfo _ => true | _ => false
  return out.push s!"SPEC-CODE {m} {word} {names.size} constant(s), {thms.size} theorem(s), {entries.size} csimp"

def run (path : String) : IO UInt32 := do
  let a : Args ← IO.ofExcept ((Json.parse (← IO.FS.readFile path)).bind fromJson?)
  let sp := ((← IO.getEnv "FV_CHALLENGE_PATH").getD "").splitOn ":" |>.filter (· != "") |>.map System.FilePath.mk
  let some bin := (← IO.appPath).parent | throw <| IO.userError "no toolchain directory"
  let some root := bin.parent | throw <| IO.userError "no toolchain directory"
  initSearchPath root sp
  let set (l : List String) : NameSet := l.foldl (fun s x => s.insert x.toName) {}
  -- the module that declares each listed theorem, and each name of definition_names, as the Challenge has it
  let chal ← importModules #[{ module := a.challenge.toName }] {}
  let home (l : List String) := l.filterMap fun x => do
    let i ← chal.getModuleIdxFor? x.toName
    return (chal.header.moduleNames[i.toNat]!, x)
  let (thms, defs) := (home a.listed, home a.open_)
  for x in a.modules do
    let m := x.toName
    let env ← importModules #[{ module := m }] {}
    let here (l : List (Name × String)) := set ((l.filter (·.1 == m)).map (·.2))
    let leaves := set ((thms.filter fun (h, x) => (env.getModuleIdxFor? x.toName).any (env.header.moduleNames[·.toNat]! == h)
      && env.find? x.toName matches some (.thmInfo _)).map (·.2))
    let some lines := checkModule env m (here thms) (here defs) leaves (set a.permitted) | throw <| IO.userError s!"{m} is not in its own import"
    for l in lines do IO.println l
  IO.println s!"SPEC-CODE-DONE {a.modules.length}"
  return 0

end FvCodeCheck

def main (args : List String) : IO UInt32 := do
  match args with
  | [p] => FvCodeCheck.run p
  | _ => IO.eprintln "usage: lean --run FvCodeCheck.lean ARGS.json"; return 2
