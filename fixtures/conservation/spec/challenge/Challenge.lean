import FVSpec.Ledger
import Mutants

/-!
# Challenge: theorem statements only

Every theorem here is a hole (`sorry`) that `spec/solution/` must discharge under the same name
and the same statement.
-/

namespace FV

/-- A transfer never creates or destroys value. -/
theorem transfer_conserves (l : Ledger) (amt bps : Nat) :
    (transfer l amt bps).total = l.total := by
  sorry

/-- A transfer never increases the source balance. -/
theorem transfer_source_le (l : Ledger) (amt bps : Nat) :
    (transfer l amt bps).a ≤ l.a := by
  sorry

/-! ## Spec methods (spec-side, proved here)

- (a) The statements above have no hypotheses, so they need no `_sat` companions.
- (b) Each generated mutant of `transfer` (Mutants.lean, scripts/spec_mutate.py) is ruled out by a statement:
  a kernel-checked counterexample to the statement with `transfer` replaced by the mutant. `feeOf` is not mutated:
  no statement here fixes the fee's amount, only that value is conserved and the source does not grow.
-/

/-- `x := max amt l.a` creates value: amt 1 from an empty ledger. -/
theorem kill_transfer_mut1 : ¬ ∀ (l : Ledger) (amt bps : Nat), (transfer_mut1 l amt bps).total = l.total :=
  fun h => absurd (h ⟨0, 0, 0⟩ 1 0) (by decide)
/-- `a := l.a + x` grows the source. -/
theorem kill_transfer_mut2 : ¬ ∀ (l : Ledger) (amt bps : Nat), (transfer_mut2 l amt bps).a ≤ l.a :=
  fun h => absurd (h ⟨1, 0, 0⟩ 1 0) (by decide)
/-- `b := l.b - (x - f)` destroys value. -/
theorem kill_transfer_mut3 : ¬ ∀ (l : Ledger) (amt bps : Nat), (transfer_mut3 l amt bps).total = l.total :=
  fun h => absurd (h ⟨1, 0, 0⟩ 1 0) (by decide)
/-- `x + f` to the destination creates value when the fee is positive. -/
theorem kill_transfer_mut4 : ¬ ∀ (l : Ledger) (amt bps : Nat), (transfer_mut4 l amt bps).total = l.total :=
  fun h => absurd (h ⟨1, 0, 0⟩ 1 10000) (by decide)
/-- `fee := l.fee - f` destroys the fee. -/
theorem kill_transfer_mut5 : ¬ ∀ (l : Ledger) (amt bps : Nat), (transfer_mut5 l amt bps).total = l.total :=
  fun h => absurd (h ⟨1, 0, 0⟩ 1 10000) (by decide)

end FV
