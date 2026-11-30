import FaucetSpec.Model
import Mutants

/-!
# Challenge: theorem statements only

Every theorem here is a hole (`sorry`) that `spec/solution/` must discharge under the same name
and the same statement.
-/

namespace Faucet

/-- No request changes the cap. -/
theorem step_cap (s : State) (op q : Nat) : (step s op q).cap = s.cap := by
  sorry

/-- Every request preserves the invariant: the cap is never exceeded. -/
theorem step_preserves (s : State) (op q : Nat) (h : Inv s) : Inv (step s op q) := by
  sorry

/-- No sequence of requests, of any length, exceeds the cap. -/
theorem run_preserves (s : State) (evs : List (Nat × Nat)) (h : Inv s) : Inv (run s evs) := by
  sorry

/-- Tokens are neither created nor destroyed: the three balances always add up to the same total. -/
theorem step_conserves (s : State) (op q : Nat) : total (step s op q) = total s := by
  sorry

/-- A dispense moves at most one unit to the recipient, and only by counting it against the cap. -/
theorem dispense_one (s : State) (op q : Nat) :
    (step s op q).user ≤ s.user + 1 ∧
    ((step s op q).user = s.user + 1 → (step s op q).given = s.given + 1) := by
  sorry

/-- A refused request changes no balance and no count. -/
theorem refused_changes_nothing (s : State) (op q : Nat) (h : (step s op q).ok = 0) :
    (step s op q).pool = s.pool ∧ (step s op q).user = s.user ∧ (step s op q).owner = s.owner ∧
    (step s op q).given = s.given := by
  sorry

/-- If the total fits 64 bits, every balance after a request fits 64 bits, and so does `given`
when the cap does: the 64-bit implementation never wraps. -/
theorem step_fits (s : State) (op q : Nat) (ht : total s < 2 ^ 64) (hc : s.cap < 2 ^ 64)
    (h : Inv s) :
    (step s op q).pool < 2 ^ 64 ∧ (step s op q).user < 2 ^ 64 ∧ (step s op q).owner < 2 ^ 64 ∧
    (step s op q).given < 2 ^ 64 := by
  sorry

/-- A dispense is carried out exactly when the cap and the pool allow one more unit. -/
theorem dispense_ok_iff (s : State) (q : Nat) : (step s 0 q).ok = 1 ↔ s.given < s.cap ∧ 1 ≤ s.pool := by
  sorry

/-- A request to dispense to the faucet itself is always refused. -/
theorem self_refused (s : State) (q : Nat) : (step s 1 q).ok = 0 := by
  sorry

/-- The owner's withdrawal is carried out exactly when the pool holds the amount. -/
theorem withdraw_ok_iff (s : State) (q : Nat) : (step s 2 q).ok = 1 ↔ q ≤ s.pool := by
  sorry

/-- A withdrawal by anyone other than the owner is always refused. -/
theorem stranger_refused (s : State) (q : Nat) : (step s 3 q).ok = 0 := by
  sorry

/-! ## Spec methods (spec-side, proved here)

(a) The hypotheses of each statement hold together on an instance. (b) Each generated mutant of `step`
(Mutants.lean, scripts/spec_mutate.py) is ruled out by one statement: a kernel-checked counterexample to it with
`step` replaced by the mutant. dispense_ok_iff, self_refused, withdraw_ok_iff and stranger_refused were added because
mutants 2, 10, 11, 12, 16 and 17 survived the first seven statements.
-/

theorem step_preserves_sat : ∃ (s : State) (op q : Nat), Inv s := ⟨⟨0, 0, 0, 0, 0, 0⟩, 0, 0, by unfold Inv; decide⟩
theorem run_preserves_sat : ∃ (s : State) (evs : List (Nat × Nat)), Inv s :=
  ⟨⟨0, 0, 0, 0, 0, 0⟩, [], by unfold Inv; decide⟩
theorem refused_changes_nothing_sat : ∃ (s : State) (op q : Nat), (step s op q).ok = 0 :=
  ⟨⟨0, 0, 0, 0, 0, 0⟩, 1, 0, by decide⟩
theorem step_fits_sat : ∃ (s : State) (op q : Nat), total s < 2 ^ 64 ∧ s.cap < 2 ^ 64 ∧ Inv s :=
  ⟨⟨0, 0, 0, 0, 0, 0⟩, 0, 0, by decide, by decide, by unfold Inv; decide⟩

theorem kill_step_mut1 : ¬ ∀ (s : State) (q : Nat), (step_mut1 s 0 q).ok = 1 ↔ s.given < s.cap ∧ 1 ≤ s.pool :=
  fun h => absurd (h ⟨0, 0, 1, 0, 0, 0⟩ 0) (by decide)
theorem kill_step_mut2 : ¬ ∀ (s : State) (q : Nat), (step_mut2 s 0 q).ok = 1 ↔ s.given < s.cap ∧ 1 ≤ s.pool :=
  fun h => absurd (h ⟨1, 0, 1, 0, 0, 0⟩ 0) (by decide)
theorem kill_step_mut3 : ¬ ∀ (s : State) (op q : Nat), (step_mut3 s op q).user ≤ s.user + 1 ∧ ((step_mut3 s op q).user = s.user + 1 → (step_mut3 s op q).given = s.given + 1) :=
  fun h => absurd (h ⟨1, 0, 1, 0, 0, 0⟩ 0 0) (by decide)
theorem kill_step_mut4 : ¬ ∀ (s : State) (op q : Nat), (step_mut4 s op q).user ≤ s.user + 1 ∧ ((step_mut4 s op q).user = s.user + 1 → (step_mut4 s op q).given = s.given + 1) :=
  fun h => absurd (h ⟨1, 0, 1, 0, 0, 0⟩ 0 0) (by decide)
theorem kill_step_mut5 : ¬ ∀ (s : State) (op q : Nat), total (step_mut5 s op q) = total s :=
  fun h => absurd (h ⟨1, 0, 1, 0, 0, 0⟩ 0 0) (by decide)
theorem kill_step_mut6 : ¬ ∀ (s : State) (op q : Nat), total (step_mut6 s op q) = total s :=
  fun h => absurd (h ⟨1, 0, 1, 0, 0, 0⟩ 0 0) (by decide)
theorem kill_step_mut7 : ¬ ∀ (s : State) (op q : Nat), total (step_mut7 s op q) = total s :=
  fun h => absurd (h ⟨1, 0, 1, 0, 0, 0⟩ 0 0) (by decide)
theorem kill_step_mut8 : ¬ ∀ (s : State) (op q : Nat), total (step_mut8 s op q) = total s :=
  fun h => absurd (h ⟨1, 0, 1, 1, 0, 0⟩ 0 0) (by decide)
theorem kill_step_mut9 : ¬ ∀ (s : State) (op q : Nat), (step_mut9 s op q).ok = 0 → (step_mut9 s op q).pool = s.pool ∧ (step_mut9 s op q).user = s.user ∧ (step_mut9 s op q).owner = s.owner ∧ (step_mut9 s op q).given = s.given :=
  fun h => absurd (h ⟨1, 0, 1, 0, 0, 0⟩ 0 0 (by decide)) (by decide)
theorem kill_step_mut10 : ¬ ∀ (s : State) (q : Nat), (step_mut10 s 0 q).ok = 1 ↔ s.given < s.cap ∧ 1 ≤ s.pool :=
  fun h => absurd (h ⟨0, 0, 0, 0, 0, 0⟩ 0) (by decide)
theorem kill_step_mut11 : ¬ ∀ (s : State) (q : Nat), (step_mut11 s 1 q).ok = 0 :=
  fun h => absurd (h ⟨0, 0, 0, 0, 0, 0⟩ 0) (by decide)
theorem kill_step_mut12 : ¬ ∀ (s : State) (q : Nat), (step_mut12 s 2 q).ok = 1 ↔ q ≤ s.pool :=
  fun h => absurd (h ⟨0, 0, 1, 0, 0, 0⟩ 1) (by decide)
theorem kill_step_mut13 : ¬ ∀ (s : State) (op q : Nat), total (step_mut13 s op q) = total s :=
  fun h => absurd (h ⟨0, 0, 1, 0, 0, 0⟩ 2 1) (by decide)
theorem kill_step_mut14 : ¬ ∀ (s : State) (op q : Nat), total (step_mut14 s op q) = total s :=
  fun h => absurd (h ⟨0, 0, 1, 0, 1, 0⟩ 2 1) (by decide)
theorem kill_step_mut15 : ¬ ∀ (s : State) (op q : Nat), (step_mut15 s op q).ok = 0 → (step_mut15 s op q).pool = s.pool ∧ (step_mut15 s op q).user = s.user ∧ (step_mut15 s op q).owner = s.owner ∧ (step_mut15 s op q).given = s.given :=
  fun h => absurd (h ⟨0, 0, 1, 0, 0, 0⟩ 2 1 (by decide)) (by decide)
theorem kill_step_mut16 : ¬ ∀ (s : State) (q : Nat), (step_mut16 s 2 q).ok = 1 ↔ q ≤ s.pool :=
  fun h => absurd (h ⟨0, 0, 0, 0, 0, 0⟩ 1) (by decide)
theorem kill_step_mut17 : ¬ ∀ (s : State) (q : Nat), (step_mut17 s 3 q).ok = 0 :=
  fun h => absurd (h ⟨0, 0, 0, 0, 0, 0⟩ 0) (by decide)

theorem kill_Inv_mut1 : ¬ ∀ (s : State) (op q : Nat), (Inv_mut1 s) → Inv_mut1 (step s op q) :=
  fun h => absurd (h ⟨1, 0, 1, 0, 0, 0⟩ 0 0 (by unfold Inv_mut1; decide)) (by unfold Inv_mut1; decide)
theorem kill_total_mut1 : ¬ ∀ (s : State) (op q : Nat), total_mut1 (step s op q) = total_mut1 s :=
  fun h => absurd (h ⟨1, 0, 5, 0, 0, 0⟩ 0 0) (by decide)
theorem kill_total_mut2 : ¬ ∀ (s : State) (op q : Nat), total_mut2 (step s op q) = total_mut2 s :=
  fun h => absurd (h ⟨0, 0, 5, 0, 0, 0⟩ 2 2) (by decide)

end Faucet
