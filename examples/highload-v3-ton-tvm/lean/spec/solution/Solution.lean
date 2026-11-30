import HighloadV3Spec.Model

/-! Proofs of the challenge statements (reference solution): every statement reduces to whether the
pre-accept `verdict` is `none` (accepted) or `some e` (refused). -/

namespace HighloadV3

theorem verdict_none (s : State) (now : Nat) (m : Ext) (h : verdict s now m = none) :
    m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧
    now < m.createdAt + s.timeout ∧ m.createdAt ≤ now ∧ seenOld s now m = false ∧ seenNew s now m = false ∧ m.bit ≠ 1023 := by
  unfold verdict at h
  repeat' (split at h)
  all_goals (first | (simp at h) | skip)
  all_goals (simp_all; try omega)

theorem accepted_iff (s : State) (now : Nat) (m : Ext) :
    (recvExternal s now m).accepted = true ↔ verdict s now m = none := by
  unfold recvExternal; cases verdict s now m <;> simp

theorem refused (s : State) (now : Nat) (m : Ext) (e : Nat) (h : verdict s now m = some e) :
    recvExternal s now m = ⟨e, false, [], s⟩ := by
  unfold recvExternal; rw [h]

theorem accepted_out (s : State) (now : Nat) (m : Ext) (h : verdict s now m = none) :
    recvExternal s now m = ⟨(afterCommit m).1, true, (afterCommit m).2, stored s now m⟩ := by
  unfold recvExternal; rw [h]

theorem clean_fixed (s : State) (now : Nat) :
    (clean s now).pubkey = s.pubkey ∧ (clean s now).subwallet = s.subwallet ∧ (clean s now).timeout = s.timeout := by
  unfold clean; split <;> simp

theorem h1_auth (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true) :
    m.sigOk = true :=
  (verdict_none s now m ((accepted_iff s now m).1 h)).2.1

theorem h2_no_replay (s : State) (now : Nat) (m : Ext)
    (h : (m.shift, m.bit) ∈ (clean s now).old ∨ (m.shift, m.bit) ∈ (clean s now).queries) :
    (recvExternal s now m).accepted = false := by
  cases hv : verdict s now m with
  | some e => rw [refused s now m e hv]
  | none =>
    have v := verdict_none s now m hv
    have a : decide (q m ∈ (clean s now).old) = false := v.2.2.2.2.2.2.2.1
    have b : decide (q m ∈ (clean s now).queries) = false := v.2.2.2.2.2.2.2.2.1
    rcases h with h | h
    · exact absurd h (of_decide_eq_false a)
    · exact absurd h (of_decide_eq_false b)

theorem h3_recorded (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true) :
    (m.shift, m.bit) ∈ (recvExternal s now m).state.queries := by
  rw [accepted_out s now m ((accepted_iff s now m).1 h)]; simp [stored, q]

theorem h4_checks (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true) :
    m.headOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧
    now < m.createdAt + s.timeout ∧ m.createdAt ≤ now := by
  have v := verdict_none s now m ((accepted_iff s now m).1 h)
  exact ⟨v.1, v.2.2.1, v.2.2.2.1, v.2.2.2.2.1, v.2.2.2.2.2.1, v.2.2.2.2.2.2.1⟩

theorem h5_one_send (s : State) (now : Nat) (m : Ext) :
    (recvExternal s now m).sends = [] ∨
    ((recvExternal s now m).sends = [m.mode ||| 2] ∧ m.kind ≠ 1 ∧ m.kind ≠ 2 ∧ m.kind ≠ 3 ∧ m.kind ≠ 4) := by
  cases hv : verdict s now m with
  | some e => left; rw [refused s now m e hv]
  | none =>
    rw [accepted_out s now m hv]; unfold afterCommit
    by_cases k : m.kind = 1 ∨ m.kind = 2 ∨ m.kind = 3
    · left; simp [k]
    · by_cases k4 : m.kind = 4
      · left; simp [k4]
      · right
        refine ⟨by simp [k, k4], ?_⟩
        simp only [not_or] at k
        exact ⟨k.1, k.2.1, k.2.2, k4⟩

theorem h6_fixed (s : State) (now : Nat) (m : Ext) :
    (recvExternal s now m).state.pubkey = s.pubkey ∧ (recvExternal s now m).state.subwallet = s.subwallet ∧
    (recvExternal s now m).state.timeout = s.timeout := by
  cases hv : verdict s now m with
  | some e => rw [refused s now m e hv]; simp
  | none => rw [accepted_out s now m hv]; simpa [stored] using clean_fixed s now

theorem h7_reject_unchanged (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = false) :
    (recvExternal s now m).state = s ∧ (recvExternal s now m).sends = [] := by
  cases hv : verdict s now m with
  | some e => rw [refused s now m e hv]; simp
  | none => rw [accepted_out s now m hv] at h; simp at h

theorem h8_cleanup (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true) :
    (recvExternal s now m).state.old = (clean s now).old ∧
    (recvExternal s now m).state.lastClean = (clean s now).lastClean ∧
    (recvExternal s now m).state.queries = (m.shift, m.bit) :: (clean s now).queries := by
  rw [accepted_out s now m ((accepted_iff s now m).1 h)]; simp [stored, q]

theorem h9_refused_after_accept (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true)
    (hk : m.kind = 1 ∨ m.kind = 2 ∨ m.kind = 3) :
    (recvExternal s now m).exit = 37 ∧ (recvExternal s now m).sends = [] := by
  rw [accepted_out s now m ((accepted_iff s now m).1 h)]; simp [afterCommit, hk]

theorem h10_exit_codes (s : State) (now : Nat) (m : Ext) (hh : m.headOk = true) (hs : m.sigOk = true) (hi : m.innerOk = true) :
    (m.subwallet ≠ s.subwallet → (recvExternal s now m).exit = 34) ∧
    (m.subwallet = s.subwallet → m.timeout ≠ s.timeout → (recvExternal s now m).exit = 38) ∧
    (m.subwallet = s.subwallet → m.timeout = s.timeout → m.createdAt + s.timeout ≤ now → (recvExternal s now m).exit = 35) := by
  refine ⟨fun a => ?_, fun a b => ?_, fun a b c => ?_⟩
  · rw [refused s now m 34 (by simp [verdict, hh, hs, hi, a])]
  · rw [refused s now m 38 (by simp [verdict, hh, hs, hi, a, b])]
  · rw [refused s now m 35 (by simp [verdict, hh, hs, hi, a, b, c])]

theorem h11_run_fixed (s : State) (evs : List (Nat × Ext)) :
    (run s evs).pubkey = s.pubkey ∧ (run s evs).subwallet = s.subwallet ∧ (run s evs).timeout = s.timeout := by
  induction evs generalizing s with
  | nil => simp [run]
  | cons e es ih =>
    obtain ⟨a, b, c⟩ := ih (recvExternal s e.1 e.2).state
    obtain ⟨k, sw, t⟩ := h6_fixed s e.1 e.2
    simp only [run, List.foldl] at *
    exact ⟨a.trans k, b.trans sw, c.trans t⟩


theorem h12_accept_iff (s : State) (now : Nat) (m : Ext) :
    (recvExternal s now m).accepted = true ↔
      (m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧
        now < m.createdAt + s.timeout ∧ m.createdAt ≤ now ∧ (m.shift, m.bit) ∉ (clean s now).old ∧
        (m.shift, m.bit) ∉ (clean s now).queries ∧ m.bit ≠ 1023) := by
  constructor
  · intro h
    have v := verdict_none s now m ((accepted_iff s now m).1 h)
    exact ⟨v.1, v.2.1, v.2.2.1, v.2.2.2.1, v.2.2.2.2.1, v.2.2.2.2.2.1, v.2.2.2.2.2.2.1,
      of_decide_eq_false v.2.2.2.2.2.2.2.1, of_decide_eq_false v.2.2.2.2.2.2.2.2.1, v.2.2.2.2.2.2.2.2.2⟩
  · rintro ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, h10⟩
    apply (accepted_iff s now m).2
    have e1 : edgeOld s now m = false := by simp [edgeOld, h10]
    have e2 : edgeNew s now m = false := by simp [edgeNew, h10]
    have s1 : seenOld s now m = false := by simp [seenOld, q, h8]
    have s2 : seenNew s now m = false := by simp [seenNew, q, h9]
    unfold verdict
    simp [h1, h2, h3, h4, h5, h10, e1, e2, s1, s2, Nat.not_le.mpr h6, Nat.not_lt.mpr h7]


theorem h13_bit1023 (s : State) (now : Nat) (m : Ext) (hh : m.headOk = true) (hs : m.sigOk = true) (hi : m.innerOk = true)
    (hw : m.subwallet = s.subwallet) (ht : m.timeout = s.timeout) (hc : now < m.createdAt + s.timeout)
    (hc2 : m.createdAt ≤ now) (hb : m.bit = 1023) :
    (recvExternal s now m).exit =
      (if (∃ x ∈ (clean s now).old, x.1 = m.shift) ∨ (∃ x ∈ (clean s now).queries, x.1 = m.shift) then 9 else 8) := by
  have e1 : ¬ (m.createdAt + s.timeout ≤ now) := Nat.not_le.mpr hc
  have e2 : ¬ (now < m.createdAt) := Nat.not_lt.mpr hc2
  unfold recvExternal verdict edgeOld edgeNew seenOld seenNew hasShift q
  by_cases ho : ∃ x ∈ (clean s now).old, x.1 = m.shift
  · have : (clean s now).old.any (fun x => x.1 == m.shift) = true := by
      obtain ⟨x, hx, he⟩ := ho; exact List.any_eq_true.mpr ⟨x, hx, by simp [he]⟩
    simp [hh, hs, hi, hw, ht, hb, e1, e2, this, ho]
  · have a1 : (clean s now).old.any (fun x => x.1 == m.shift) = false := by
      simp only [List.any_eq_false]; intro x hx he; exact ho ⟨x, hx, by simpa using he⟩
    have a2 : (m.shift, 1023) ∉ (clean s now).old := fun hm => ho ⟨_, hm, rfl⟩
    by_cases hq : ∃ x ∈ (clean s now).queries, x.1 = m.shift
    · have : (clean s now).queries.any (fun x => x.1 == m.shift) = true := by
        obtain ⟨x, hx, he⟩ := hq; exact List.any_eq_true.mpr ⟨x, hx, by simp [he]⟩
      simp [hh, hs, hi, hw, ht, hb, e1, e2, a1, a2, this, ho, hq]
    · have b1 : (clean s now).queries.any (fun x => x.1 == m.shift) = false := by
        simp only [List.any_eq_false]; intro x hx he; exact hq ⟨x, hx, by simpa using he⟩
      have b2 : (m.shift, 1023) ∉ (clean s now).queries := fun hm => hq ⟨_, hm, rfl⟩
      simp [hh, hs, hi, hw, ht, hb, e1, e2, a1, a2, b1, b2, ho, hq]

theorem h14_clean_rule (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true) :
    (recvExternal s now m).state.lastClean = (if s.lastClean + s.timeout < now then now else s.lastClean) ∧
    (recvExternal s now m).state.old =
      (if s.lastClean + s.timeout < now then (if s.lastClean + 2 * s.timeout < now then [] else s.queries) else s.old) := by
  rw [accepted_out s now m ((accepted_iff s now m).1 h)]
  simp only [stored]; unfold clean; split <;> simp_all

end HighloadV3
