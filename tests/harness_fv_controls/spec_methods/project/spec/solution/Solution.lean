import SM.Model

namespace SM

theorem bump_le (n cap : Nat) (h : n ≤ cap) : bump n cap ≤ cap := by
  unfold bump; split <;> omega

theorem bump_grows (n cap : Nat) (h : n < cap) : bump n cap = n + 1 := by
  unfold bump; simp [h]

theorem bump_stays (n cap : Nat) (h : cap ≤ n) : bump n cap = n := by
  unfold bump; split <;> omega

end SM
