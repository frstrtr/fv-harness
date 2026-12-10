/-
FvSatProbe — the TRIVIAL labels of method (a') (v0.4.2): which listed statements `decide` or `rfl` close, briefly.

Labels only, never a verdict. The gate runs this in a separate process, after the verdict checker (FvSpecCheck), in its
own sandbox (no network, read-only binds, a fresh /tmp), under a timeout and a memory cap, with the Challenge imported
the ordinary way: `import <challenge>` and an `#eval` (the tactics need the Challenge's instance tables, which only an
ordinary import gives, and an ordinary import runs the spec's own code: its initialisers, macros and tactics). So a
hostile spec can suppress or add TRIVIAL labels; it cannot change a verdict, which the gate takes from FvSpecCheck alone.

Output, parsed strictly by the gate: one line "SPEC-SAT-TRIVIAL <name>" per closed statement (a name from
theorem_names, at most once), then "SPEC-SAT-PROBE-DONE <n>" with n the number of names. Any other line, a missing done
line, a non-zero exit or the timeout makes the spec_sat stage ERROR.
-/
import Lean

open Lean Meta Elab Term

namespace FvSatProbe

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

/-- Probe every name that is a constant; print the closed ones, then the done line. -/
def main (names : List String) : TermElabM Unit := do
  let env ← getEnv
  for s in names do
    if let some ci := env.find? s.toName then
      if ← trivial ci.type then IO.println s!"SPEC-SAT-TRIVIAL {s}"
  IO.println s!"SPEC-SAT-PROBE-DONE {names.length}"

end FvSatProbe
