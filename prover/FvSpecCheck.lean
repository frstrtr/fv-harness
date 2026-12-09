/-
FvSpecCheck — method (a): spec vacuity and satisfiability, and (a') statements true by definition.

For every theorem the gate names (comparator.json `theorem_names`), elaborated against the Challenge alone:
- a theorem with hypotheses (leading binders whose type is a Prop) needs a spec-side companion `<name>_sat`, written
  and proved by the spec owner in the Challenge. Its type must be, up to definitional equality, the theorem's
  hypotheses holding together on some instance: `∃ <the non-Prop binders>, hyp₁ ∧ … ∧ hypₙ`. It must use only the
  permitted axioms (no `sorryAx`). A missing, mistyped or unproved companion means the hypotheses are not shown
  satisfiable: the theorem could be true only because nothing meets them.
- a theorem without hypotheses needs no companion.
- (a') every statement is also tried with `decide` and `rfl`, briefly. One that closes is listed TRIVIAL: labels only,
  never a verdict (a simple statement is allowed, but a reviewer should see it).

Output, one line per theorem, parsed by the gate:
  SPEC-SAT <name> OK|NOHYP|MISSING|TYPE|AXIOMS|DEPENDENT|NOTHEOREM [TRIVIAL]
and a last line "SPEC-SAT-DONE <n>". The gate's verdict: FAIL if any line is MISSING, TYPE, AXIOMS, DEPENDENT or
NOTHEOREM; TRIVIAL is recorded. DEPENDENT: a hypothesis whose type mentions an earlier hypothesis (unsupported
shape: the spec owner restates it).

Run as `lean --run FvSpecCheck.lean ARGS.json` (v0.4.2): the checker is elaborated against the toolchain alone and
imports the Challenge at run time (FV_CHALLENGE_PATH), so no module, macro or elaborator of the spec applies to its
code, and its inputs are JSON values, never Lean source. (The TRIVIAL probes run tactics in the Challenge's
environment, which may define its own: they give labels only.)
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

/-- Whether `tac` closes `stmt`: a bounded probe. It runs with its own small recursion depth and heartbeat budget, and
any exception, including the runtime ones (maximum recursion depth, heartbeats: `decide` over a bounded ∀ with a large
bound), only makes the probe inconclusive: not TRIVIAL, and never the end of the run. -/
def closesBy (stmt : Expr) (tac : TSyntax `tactic) : TermElabM Bool := do
  let saved ← saveState
  tryCatchRuntimeEx
    (do
      let ok ← withTheReader Core.Context (fun c => { c with maxRecDepth := 512, maxHeartbeats := 50000 * 1000 }) <|
        withCurrHeartbeats do
          let mv ← mkFreshExprMVar stmt
          let gs ← Tactic.run mv.mvarId! (Tactic.evalTactic tac)
          pure gs.isEmpty
      saved.restore
      return ok)
    (fun _ => do saved.restore; return false)

def trivial (stmt : Expr) : TermElabM Bool := do
  if ← closesBy stmt (← `(tactic| decide)) then return true
  closesBy stmt (← `(tactic| (intros; rfl)))

def checkOne (n : Name) (permitted : List Name) : TermElabM String := do
  let env ← getEnv
  let some ci := env.find? n | return s!"SPEC-SAT {n} NOTHEOREM"
  let ty := ci.type
  let tr := if ← trivial ty then " TRIVIAL" else ""
  match ← expectedSat ty with
  | .none => return s!"SPEC-SAT {n} NOHYP{tr}"
  | .dependent => return s!"SPEC-SAT {n} DEPENDENT{tr}"
  | .some want =>
    let satN := n.appendAfter "_sat"
    let some sci := env.find? satN | return s!"SPEC-SAT {n} MISSING{tr}"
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
  let x : TermElabM Unit := main a.thms a.permitted
  discard <| (x.run' {} {} |>.run' {} {}).toIO { fileName := "<FvSpecCheck>", fileMap := default } { env }
  return 0

end FvSpecCheck

def main (args : List String) : IO UInt32 := do
  match args with
  | [p] => FvSpecCheck.run p
  | _ => IO.eprintln "usage: lean --run FvSpecCheck.lean ARGS.json"; return 2
