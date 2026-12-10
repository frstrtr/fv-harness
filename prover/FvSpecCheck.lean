/-
FvSpecCheck — method (a): spec vacuity and satisfiability, and (a') statements true by definition.

For every theorem the gate names (comparator.json `theorem_names`), elaborated against the Challenge alone:
- a theorem with hypotheses (leading binders whose type is a Prop) needs a spec-side companion `<name>_sat`, written
  and proved by the spec owner in the Challenge. Its type must be, up to definitional equality, the theorem's
  hypotheses holding together on some instance: `∃ <the non-Prop binders>, hyp₁ ∧ … ∧ hypₙ`. It must use only the
  permitted axioms (no `sorryAx`). A missing, mistyped or unproved companion means the hypotheses are not shown
  satisfiable: the theorem could be true only because nothing meets them.
- a theorem without hypotheses needs no companion.
- (a') TRIVIAL labels (statements `decide` or `rfl` closes) are NOT computed here: prover/FvSatProbe.lean computes them
  in a separate, label-only process (v0.4.2), and the gate adds them to these lines. Labels only, never a verdict.

Output, one line per theorem, parsed by the gate:
  SPEC-SAT <name> OK|NOHYP|MISSING|TYPE|AXIOMS|DEPENDENT|NOTHEOREM [TRIVIAL]
and a last line "SPEC-SAT-DONE <n>". The gate's verdict: FAIL if any line is MISSING, TYPE, AXIOMS, DEPENDENT or
NOTHEOREM; TRIVIAL is recorded. DEPENDENT: a hypothesis whose type mentions an earlier hypothesis (unsupported
shape: the spec owner restates it). NOTHEOREM: the listed name is no constant, or ("NOTHEOREM <name>_sat") its
companion is not a theorem: a definition of the companion's type (`unsafe def x_sat : T := x_sat`) has no axioms and
proves nothing. (v0.4.0 and v0.4.1 read OK for it.)

Run as `lean --run FvSpecCheck.lean ARGS.json` (v0.4.2): the checker is elaborated against the toolchain alone and
imports the Challenge at run time (FV_CHALLENGE_PATH), so no module, macro or elaborator of the spec applies to its
code, and its inputs are JSON values, never Lean source. The run-time import has no instance tables (no environment
extension state is loaded, so nothing of the spec runs), which is why the TRIVIAL probe lives elsewhere.
-/
import Lean

open Lean Meta Elab Term

namespace FvSpecCheck

/-- `a ∧ b` -/
def mkAnd' (a b : Expr) : Expr := mkApp2 (mkConst ``And) a b

/-- The companion type expected for a theorem of type `ty`: `.none` when it has no hypotheses, `.dependent` when a
    hypothesis mentions an earlier one, else `.some e` with `e = ∃ vars, hyp₁ ∧ … ∧ hypₙ`. -/
inductive Expected where
  | none
  | dependent
  | some (e : Expr)

def expectedSat (ty : Expr) : MetaM Expected :=
  forallTelescope ty fun xs _ => do
    let mut vars : Array Expr := #[]
    let mut hypVars : Array Expr := #[]
    let mut hyps : Array Expr := #[]
    for x in xs do
      let t ← inferType x
      if ← isProp t then
        hypVars := hypVars.push x
        hyps := hyps.push t
      else
        vars := vars.push x
    if hyps.isEmpty then return .none
    if hyps.any (fun h => hypVars.any (fun v => h.containsFVar v.fvarId!)) then return .dependent
    let last := hyps.back!
    let conj := hyps.pop.foldr mkAnd' last
    let mut e := conj
    for v in vars.reverse do
      let α ← inferType v
      let u ← getLevel α
      let body ← mkLambdaFVars #[v] e
      e := mkApp2 (mkConst ``Exists [u]) α body
    return .some e

def checkOne (n : Name) (permitted : List Name) : TermElabM String := do
  let env ← getEnv
  let some ci := env.find? n | return s!"SPEC-SAT {n} NOTHEOREM"
  let ty := ci.type
  let tr := ""   -- TRIVIAL labels come from FvSatProbe (a separate process); the gate merges them
  match ← expectedSat ty with
  | .none => return s!"SPEC-SAT {n} NOHYP{tr}"
  | .dependent => return s!"SPEC-SAT {n} DEPENDENT{tr}"
  | .some want =>
    let satN := n.appendAfter "_sat"
    let some sci := env.find? satN | return s!"SPEC-SAT {n} MISSING{tr}"
    -- the companion must be a theorem: the only kind of constant whose value the kernel has checked as a proof and
    -- that cannot be unsafe or partial (`unsafe def x_sat : ∃ n, n < 0 := x_sat` has the type, no axioms, no proof)
    let isThm := sci matches .thmInfo _
    unless isThm do return s!"SPEC-SAT {n} NOTHEOREM {satN}{tr}"
    unless ← isDefEq sci.type want do return s!"SPEC-SAT {n} TYPE{tr}"
    let axs ← collectAxioms satN
    unless axs.all (fun a => permitted.contains a) do
      return s!"SPEC-SAT {n} AXIOMS {axs.toList}{tr}"
    return s!"SPEC-SAT {n} OK{tr}"

/-- Check every name; print one line each, then the done line. -/
def main (names : List String) (permitted : List String) : TermElabM Unit := do
  let ps := permitted.map String.toName
  for s in names do
    let line ← checkOne s.toName ps
    IO.println line
  IO.println s!"SPEC-SAT-DONE {names.length}"

/-- The gate's inputs (one JSON file written with jq). -/
structure Args where
  challenge : String
  thms : List String
  permitted : List String
  deriving FromJson

/-- Import the Challenge at run time (FV_CHALLENGE_PATH) and check. -/
def run (path : String) : IO UInt32 := do
  let a : Args ← IO.ofExcept ((Json.parse (← IO.FS.readFile path)).bind fromJson?)
  let sp := ((← IO.getEnv "FV_CHALLENGE_PATH").getD "").splitOn ":" |>.filter (· != "") |>.map System.FilePath.mk
  let some bin := (← IO.appPath).parent | throw <| IO.userError "no toolchain directory"
  let some root := bin.parent | throw <| IO.userError "no toolchain directory"
  initSearchPath root sp
  let env ← importModules #[{ module := a.challenge.toName }] {}
  -- No module of the spec may import a module of the compiler (Lean, Lake): code that adds declarations or runs at
  -- build time needs such an import. Read from the imported modules' headers, whatever the text lint saw. Every
  -- module whose name does not start with Init, Std, Lean or Lake counts as the spec's.
  let compiler : List Name := [`Lean, `Lake]
  for i in [0:env.header.moduleNames.size] do
    let m := env.header.moduleNames[i]!
    unless compiler.contains m.getRoot || [`Init, `Std].contains m.getRoot do
      for imp in env.header.moduleData[i]!.imports do
        let compilerImport := compiler.contains imp.module.getRoot
        if compilerImport then
          IO.println s!"SPEC-SAT-CONFIG the spec module {m} imports {imp.module}, a module of the compiler"
          return 4
  let x : TermElabM Unit := main a.thms a.permitted
  discard <| (x.run' {} {} |>.run' {} {}).toIO { fileName := "<FvSpecCheck>", fileMap := default } { env }
  return 0

end FvSpecCheck

def main (args : List String) : IO UInt32 := do
  match args with
  | [p] => FvSpecCheck.run p
  | _ => IO.eprintln "usage: lean --run FvSpecCheck.lean ARGS.json"; return 2
