import SM.Model
import Mutants

/-!
# Challenge (the spec-methods control spec): statements, their satisfiability companions, and the mutant kills

The statements are holes (`sorry`) for the solution. Spec-side and proved here:
- method (a): each statement's hypotheses hold together on an instance (`<name>_sat`);
- method (b): each generated mutant of `bump` (Mutants.lean) is ruled out by one statement (`kill_<mutant>`).
-/

namespace SM

/-- Below or at the cap, one bump stays within the cap. -/
theorem bump_le (n cap : Nat) (h : n ≤ cap) : bump n cap ≤ cap := by
  sorry

/-- Below the cap, a bump counts one up. -/
theorem bump_grows (n cap : Nat) (h : n < cap) : bump n cap = n + 1 := by
  sorry

/-- At or above the cap, a bump changes nothing. -/
theorem bump_stays (n cap : Nat) (h : cap ≤ n) : bump n cap = n := by
  sorry

theorem bump_le_sat : ∃ n cap : Nat, n ≤ cap := ⟨0, 0, Nat.le_refl 0⟩
theorem bump_grows_sat : ∃ n cap : Nat, n < cap := ⟨0, 1, by decide⟩
theorem bump_stays_sat : ∃ n cap : Nat, cap ≤ n := ⟨0, 0, Nat.le_refl 0⟩

theorem kill_bump_mut1 : ¬ ∀ (n cap : Nat), n ≤ cap → bump_mut1 n cap ≤ cap :=
  fun h => absurd (h 0 0 (Nat.le_refl 0)) (by decide)
theorem kill_bump_mut2 : ¬ ∀ (n cap : Nat), n < cap → bump_mut2 n cap = n + 1 :=
  fun h => absurd (h 0 1 (by decide)) (by decide)
theorem kill_bump_mut3 : ¬ ∀ (n cap : Nat), n < cap → bump_mut3 n cap = n + 1 :=
  fun h => absurd (h 0 1 (by decide)) (by decide)

end SM
