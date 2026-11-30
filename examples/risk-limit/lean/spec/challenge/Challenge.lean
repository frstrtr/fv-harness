import RiskSpec.Model
import Mutants

/-!
# Challenge: theorem statements only

Every theorem here is a hole (`sorry`) that `spec/solution/` must discharge under the same name
and the same statement.
-/

namespace Risk

/-- No event changes the limit. -/
theorem step_limit (s : State) (op q : Nat) : (step s op q).limit = s.limit := by
  sorry

/-- A buy is accepted exactly when it keeps position + open buys within the limit. -/
theorem accept_iff (s : State) (q : Nat) :
    (step s 0 q).last = 1 ↔ s.pos + s.openQty + q ≤ s.limit := by
  sorry

/-- Every event preserves the risk invariant. -/
theorem step_preserves (s : State) (op q : Nat) (h : Inv s) : Inv (step s op q) := by
  sorry

/-- No sequence of events, of any length, can breach the limit. -/
theorem run_preserves (s : State) (evs : List (Nat × Nat)) (h : Inv s) : Inv (run s evs) := by
  sorry

/-- Under the invariant with a 64-bit limit, every field after an event fits 64 bits, so the
C++ needs no wider type and never wraps. -/
theorem step_fits (s : State) (op q : Nat) (h : Inv s) (hl : s.limit < 2 ^ 64) :
    (step s op q).pos < 2 ^ 64 ∧ (step s op q).openQty < 2 ^ 64 := by
  sorry

/-- Events other than a buy leave no accepted order behind. -/
theorem other_last (s : State) (op q : Nat) (h : op % 4 ≠ 0) : (step s op q).last = 0 := by
  sorry

/-- An accepted buy adds its whole quantity to the open buys. -/
theorem submit_adds (s : State) (q : Nat) (h : s.pos + s.openQty + q ≤ s.limit) :
    (step s 0 q).openQty = s.openQty + q := by
  sorry

/-- A cancel releases `q` of the open buys, clamped to what is open. -/
theorem cancel_open (s : State) (q : Nat) : (step s 1 q).openQty = s.openQty - min q s.openQty := by
  sorry

/-- A fill moves `q` of the open buys into the position, clamped to what is open. -/
theorem fill_moves (s : State) (q : Nat) :
    (step s 2 q).openQty = s.openQty - min q s.openQty ∧ (step s 2 q).pos = s.pos + min q s.openQty := by
  sorry

/-- A reduction lowers the position by `q`, clamped to the position. -/
theorem reduce_pos (s : State) (q : Nat) : (step s 3 q).pos = s.pos - min q s.pos := by
  sorry

/-! ## Spec methods (spec-side, proved here)

(a) The hypotheses of each statement hold together on an instance. (b) Each generated mutant of `step`
(Mutants.lean, scripts/spec_mutate.py) is ruled out by one statement: a kernel-checked counterexample to it with
`step` replaced by the mutant. other_last, submit_adds, cancel_open, fill_moves and reduce_pos were added because
mutants 4, 8, 9, 11, 12, 14, 16 and 17 survived the first five statements.
-/

theorem step_preserves_sat : ∃ (s : State) (op q : Nat), Inv s := ⟨⟨0, 0, 0, 0⟩, 0, 0, by unfold Inv; decide⟩
theorem run_preserves_sat : ∃ (s : State) (evs : List (Nat × Nat)), Inv s := ⟨⟨0, 0, 0, 0⟩, [], by unfold Inv; decide⟩
theorem step_fits_sat : ∃ (s : State) (op q : Nat), Inv s ∧ s.limit < 2 ^ 64 :=
  ⟨⟨0, 0, 0, 0⟩, 0, 0, by unfold Inv; decide, by decide⟩
theorem other_last_sat : ∃ (s : State) (op q : Nat), op % 4 ≠ 0 := ⟨⟨0, 0, 0, 0⟩, 1, 0, by decide⟩
theorem submit_adds_sat : ∃ (s : State) (q : Nat), s.pos + s.openQty + q ≤ s.limit := ⟨⟨0, 0, 0, 0⟩, 0, by decide⟩

theorem kill_step_mut1 : ¬ ∀ (s : State) (q : Nat), (step_mut1 s 0 q).last = 1 ↔ s.pos + s.openQty + q ≤ s.limit :=
  fun h => absurd (h ⟨1, 0, 1, 0⟩ 1) (by decide)
theorem kill_step_mut2 : ¬ ∀ (s : State) (q : Nat), (step_mut2 s 0 q).last = 1 ↔ s.pos + s.openQty + q ≤ s.limit :=
  fun h => absurd (h ⟨0, 0, 0, 0⟩ 1) (by decide)
theorem kill_step_mut3 : ¬ ∀ (s : State) (q : Nat), (step_mut3 s 0 q).last = 1 ↔ s.pos + s.openQty + q ≤ s.limit :=
  fun h => absurd (h ⟨1, 0, 0, 0⟩ 1) (by decide)
theorem kill_step_mut4 : ¬ ∀ (s : State) (q : Nat), s.pos + s.openQty + q ≤ s.limit → (step_mut4 s 0 q).openQty = s.openQty + q :=
  fun h => absurd (h ⟨5, 0, 1, 0⟩ 1 (by decide)) (by decide)
theorem kill_step_mut5 : ¬ ∀ (s : State) (q : Nat), (step_mut5 s 0 q).last = 1 ↔ s.pos + s.openQty + q ≤ s.limit :=
  fun h => absurd (h ⟨1, 0, 0, 0⟩ 1) (by decide)
theorem kill_step_mut6 : ¬ ∀ (s : State) (q : Nat), (step_mut6 s 0 q).last = 1 ↔ s.pos + s.openQty + q ≤ s.limit :=
  fun h => absurd (h ⟨0, 0, 0, 0⟩ 1) (by decide)
theorem kill_step_mut7 : ¬ ∀ (s : State) (q : Nat), (step_mut7 s 1 q).openQty = s.openQty - min q s.openQty :=
  fun h => absurd (h ⟨0, 0, 1, 0⟩ 1) (by decide)
theorem kill_step_mut8 : ¬ ∀ (s : State) (q : Nat), (step_mut8 s 1 q).openQty = s.openQty - min q s.openQty :=
  fun h => absurd (h ⟨0, 0, 2, 0⟩ 1) (by decide)
theorem kill_step_mut9 : ¬ ∀ (s : State) (op q : Nat), op % 4 ≠ 0 → (step_mut9 s op q).last = 0 :=
  fun h => absurd (h ⟨0, 0, 0, 0⟩ 1 0 (by decide)) (by decide)
theorem kill_step_mut10 : ¬ ∀ (s : State) (q : Nat), (step_mut10 s 2 q).openQty = s.openQty - min q s.openQty ∧ (step_mut10 s 2 q).pos = s.pos + min q s.openQty :=
  fun h => absurd (h ⟨0, 0, 1, 0⟩ 1) (by decide)
theorem kill_step_mut11 : ¬ ∀ (s : State) (q : Nat), (step_mut11 s 2 q).openQty = s.openQty - min q s.openQty ∧ (step_mut11 s 2 q).pos = s.pos + min q s.openQty :=
  fun h => absurd (h ⟨0, 0, 2, 0⟩ 1) (by decide)
theorem kill_step_mut12 : ¬ ∀ (s : State) (q : Nat), (step_mut12 s 2 q).openQty = s.openQty - min q s.openQty ∧ (step_mut12 s 2 q).pos = s.pos + min q s.openQty :=
  fun h => absurd (h ⟨0, 1, 1, 0⟩ 1) (by decide)
theorem kill_step_mut13 : ¬ ∀ (s : State) (q : Nat), (step_mut13 s 2 q).openQty = s.openQty - min q s.openQty ∧ (step_mut13 s 2 q).pos = s.pos + min q s.openQty :=
  fun h => absurd (h ⟨0, 0, 1, 0⟩ 2) (by decide)
theorem kill_step_mut14 : ¬ ∀ (s : State) (op q : Nat), op % 4 ≠ 0 → (step_mut14 s op q).last = 0 :=
  fun h => absurd (h ⟨0, 0, 0, 0⟩ 2 0 (by decide)) (by decide)
theorem kill_step_mut15 : ¬ ∀ (s : State) (q : Nat), (step_mut15 s 3 q).pos = s.pos - min q s.pos :=
  fun h => absurd (h ⟨0, 1, 0, 0⟩ 1) (by decide)
theorem kill_step_mut16 : ¬ ∀ (s : State) (q : Nat), (step_mut16 s 3 q).pos = s.pos - min q s.pos :=
  fun h => absurd (h ⟨0, 2, 0, 0⟩ 1) (by decide)
theorem kill_step_mut17 : ¬ ∀ (s : State) (op q : Nat), op % 4 ≠ 0 → (step_mut17 s op q).last = 0 :=
  fun h => absurd (h ⟨0, 0, 0, 0⟩ 3 0 (by decide)) (by decide)

theorem kill_Inv_mut1 : ¬ ∀ (s : State) (op q : Nat), (Inv_mut1 s) → Inv_mut1 (step s op q) :=
  fun h => absurd (h ⟨1, 1, 1, 0⟩ 2 1 (by unfold Inv_mut1; decide)) (by unfold Inv_mut1; decide)
theorem kill_Inv_mut2 : ¬ ∀ (s : State) (op q : Nat), (Inv_mut2 s) → Inv_mut2 (step s op q) :=
  fun h => absurd (h ⟨2, 0, 0, 0⟩ 0 2 (by unfold Inv_mut2; decide)) (by unfold Inv_mut2; decide)

end Risk
