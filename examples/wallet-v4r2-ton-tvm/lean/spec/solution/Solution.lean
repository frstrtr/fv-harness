import WalletV4R2Spec.Model

/-! Proofs of the challenge statements (reference solution): an external reduces to whether the
pre-accept `verdict` is `none`, then to the seqno limit, then to `afterCommit`. -/

namespace WalletV4

theorem verdict_none (s : State) (now : Nat) (m : Ext) (h : verdict s now m = none) :
    m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true := by
  unfold verdict at h
  repeat' (split at h)
  all_goals (first | (simp at h) | skip)
  all_goals (simp_all; try omega)

theorem accepted_iff (s : State) (now : Nat) (m : Ext) :
    (recvExternal s now m).accepted = true ↔ verdict s now m = none := by
  unfold recvExternal; cases verdict s now m <;> simp; split <;> simp

theorem refused (s : State) (now : Nat) (m : Ext) (e : Nat) (h : verdict s now m = some e) :
    recvExternal s now m = ⟨e, false, [], s⟩ := by
  unfold recvExternal; rw [h]

theorem limit (s : State) (now : Nat) (m : Ext) (h : verdict s now m = none) (hs : ¬ s.seqno + 1 < 2 ^ 32) :
    recvExternal s now m = ⟨5, true, [], s⟩ := by
  unfold recvExternal; rw [h]; simp [hs]

theorem committed (s : State) (now : Nat) (m : Ext) (h : verdict s now m = none) (hs : s.seqno + 1 < 2 ^ 32) :
    recvExternal s now m = ⟨(afterCommit s m).1, true, (afterCommit s m).2.1, (afterCommit s m).2.2⟩ := by
  unfold recvExternal; rw [h]; simp [hs]

theorem ac_fixed (s : State) (m : Ext) :
    (afterCommit s m).2.2.seqno = s.seqno + 1 ∧ (afterCommit s m).2.2.subwallet = s.subwallet ∧
    (afterCommit s m).2.2.key = s.key := by
  unfold afterCommit; repeat' split
  all_goals simp [bump]

theorem ac_fail (s : State) (m : Ext) (he : (afterCommit s m).1 ≠ 0) :
    (afterCommit s m).2.1 = [] ∧ (afterCommit s m).2.2 = bump s := by
  unfold afterCommit at *; repeat' split
  all_goals simp_all

theorem ac_plugins (s : State) (m : Ext) (h : (afterCommit s m).2.2.plugins ≠ s.plugins) :
    (afterCommit s m).1 = 0 ∧ (m.op = 1 ∨ m.op = 2 ∨ m.op = 3) := by
  unfold afterCommit at *; repeat' split
  all_goals simp_all [bump]
  all_goals omega

theorem ac_install (s : State) (m : Ext) (hop : m.op = 1 ∨ m.op = 2) (he : (afterCommit s m).1 = 0) :
    m.plugin ∈ (afterCommit s m).2.2.plugins := by
  unfold afterCommit at *; repeat' split
  all_goals simp_all [bump]
  all_goals omega

theorem ac_remove (s : State) (m : Ext) (hop : m.op = 3) (he : (afterCommit s m).1 = 0) :
    m.plugin ∉ (afterCommit s m).2.2.plugins := by
  unfold afterCommit at *; repeat' split
  all_goals simp_all [bump]

theorem v1_auth (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true) :
    m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true :=
  verdict_none s now m ((accepted_iff s now m).1 h)

theorem v2_seqno (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true)
    (hs : s.seqno + 1 < 2 ^ 32) : (recvExternal s now m).state.seqno = s.seqno + 1 := by
  rw [committed s now m ((accepted_iff s now m).1 h) hs]; exact (ac_fixed s m).1

theorem v3_no_replay (s : State) (now now' : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true)
    (hs : s.seqno + 1 < 2 ^ 32) : (recvExternal (recvExternal s now m).state now' m).accepted = false := by
  have hv := (accepted_iff s now m).1 h
  have hq := (verdict_none s now m hv).2.2.1
  have hn := v2_seqno s now m h hs
  cases hv' : verdict (recvExternal s now m).state now' m with
  | some e => rw [refused _ now' m e hv']
  | none => have := (verdict_none _ now' m hv').2.2.1; omega

theorem v4_seqno_limit (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true)
    (hs : s.seqno + 1 = 2 ^ 32) : recvExternal s now m = ⟨5, true, [], s⟩ :=
  limit s now m ((accepted_iff s now m).1 h) (by omega)

theorem v5_reject_unchanged (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = false) :
    (recvExternal s now m).state = s ∧ (recvExternal s now m).sends = [] := by
  cases hv : verdict s now m with
  | some e => rw [refused s now m e hv]; simp
  | none =>
    by_cases hs : s.seqno + 1 < 2 ^ 32
    · rw [committed s now m hv hs] at h; simp at h
    · rw [limit s now m hv hs] at h; simp at h

theorem v6_failure_after_accept (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true)
    (he : (recvExternal s now m).exit ≠ 0) :
    (recvExternal s now m).sends = [] ∧
    (recvExternal s now m).state.plugins = s.plugins ∧ (recvExternal s now m).state.subwallet = s.subwallet ∧
    (recvExternal s now m).state.key = s.key := by
  have hv := (accepted_iff s now m).1 h
  by_cases hs : s.seqno + 1 < 2 ^ 32
  · rw [committed s now m hv hs] at he ⊢
    obtain ⟨a, b⟩ := ac_fail s m he
    simp [a, b, bump]
  · rw [limit s now m hv hs]; simp

theorem v7_plugins_by_op (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).state.plugins ≠ s.plugins) :
    (recvExternal s now m).exit = 0 ∧ (m.op = 1 ∨ m.op = 2 ∨ m.op = 3) := by
  cases hv : verdict s now m with
  | some e => rw [refused s now m e hv] at h; simp at h
  | none =>
    by_cases hs : s.seqno + 1 < 2 ^ 32
    · rw [committed s now m hv hs] at h ⊢; exact ac_plugins s m h
    · rw [limit s now m hv hs] at h; simp at h

theorem v8_install_remove (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true)
    (he : (recvExternal s now m).exit = 0) :
    ((m.op = 1 ∨ m.op = 2) → m.plugin ∈ (recvExternal s now m).state.plugins) ∧
    (m.op = 3 → m.plugin ∉ (recvExternal s now m).state.plugins) := by
  have hv := (accepted_iff s now m).1 h
  by_cases hs : s.seqno + 1 < 2 ^ 32
  · rw [committed s now m hv hs] at he ⊢
    exact ⟨fun o => ac_install s m o he, fun o => ac_remove s m o he⟩
  · rw [limit s now m hv hs] at he; simp at he

theorem v9_internal_inert (s : State) (i : IntMsg)
    (h : i.sender ∉ s.plugins ∨ i.op = 2 ∨ i.bounced = true ∨ i.short = true) :
    recvInternal s i = ⟨0, true, [], s⟩ := by
  have hc : i.bounced = true ∨ i.short = true ∨ i.op = 2 ∨ i.sender ∉ s.plugins := by
    rcases h with h | h | h | h <;> simp [h]
  unfold recvInternal; simp [hc]

theorem v10_internal_state (s : State) (i : IntMsg) :
    (recvInternal s i).state.seqno = s.seqno ∧ (recvInternal s i).state.subwallet = s.subwallet ∧
    (recvInternal s i).state.key = s.key ∧ ∀ p ∈ (recvInternal s i).state.plugins, p ∈ s.plugins := by
  unfold recvInternal; repeat' split
  all_goals simp_all [List.mem_filter]

theorem v11_funds (s : State) (i : IntMsg) (p : Nat) (h : Send.funds p ∈ (recvInternal s i).sends) :
    p = i.sender ∧ i.sender ∈ s.plugins ∧ i.op = 0 ∧ i.enough = true := by
  unfold recvInternal at h; repeat' split at h
  all_goals simp_all

theorem v12_exit_codes (s : State) (now : Nat) (m : Ext) (hh : m.headOk = true) :
    (m.validUntil ≤ now → (recvExternal s now m).exit = 36) ∧
    (now < m.validUntil → m.seqno ≠ s.seqno → (recvExternal s now m).exit = 33) ∧
    (now < m.validUntil → m.seqno = s.seqno → m.subwallet ≠ s.subwallet → (recvExternal s now m).exit = 34) ∧
    (now < m.validUntil → m.seqno = s.seqno → m.subwallet = s.subwallet → m.sigOk = false →
      (recvExternal s now m).exit = 35) := by
  refine ⟨fun a => ?_, fun a b => ?_, fun a b c => ?_, fun a b c d => ?_⟩
  · rw [refused s now m 36 (by simp [verdict, hh, a])]
  · rw [refused s now m 33 (by simp [verdict, hh, b]; omega)]
  · rw [refused s now m 34 (by simp [verdict, hh, b, c]; omega)]
  · rw [refused s now m 35 (by simp [verdict, hh, b, c, d]; omega)]

theorem ext_fixed (s : State) (now : Nat) (m : Ext) :
    (recvExternal s now m).state.subwallet = s.subwallet ∧ (recvExternal s now m).state.key = s.key := by
  cases hv : verdict s now m with
  | some e => rw [refused s now m e hv]; simp
  | none =>
    by_cases hs : s.seqno + 1 < 2 ^ 32
    · rw [committed s now m hv hs]; exact (ac_fixed s m).2
    · rw [limit s now m hv hs]; simp

theorem v13_run_fixed (s : State) (evs : List Ev) : (run s evs).subwallet = s.subwallet ∧ (run s evs).key = s.key := by
  induction evs generalizing s with
  | nil => simp [run]
  | cons e es ih =>
    obtain ⟨a, b⟩ := ih (step s e)
    have : (step s e).subwallet = s.subwallet ∧ (step s e).key = s.key := by
      cases e with
      | ext now m => exact ext_fixed s now m
      | int i => exact ⟨(v10_internal_state s i).2.1, (v10_internal_state s i).2.2.1⟩
    simp only [run, List.foldl] at *
    exact ⟨a.trans this.1, b.trans this.2⟩

theorem a1_replay_after_action_failure (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List ASend)
    (h : (transact s now m avail sends).2 ≠ 0) :
    (transact s now m avail sends).1.state = s ∧ (transact s now m avail sends).1.accepted = true ∧
    (transact s now m avail sends).1.sends = (recvExternal s now m).sends ∧
    transact (transact s now m avail sends).1.state now m avail sends = transact s now m avail sends := by
  unfold transact at *
  by_cases hc : (recvExternal s now m).exit = 0 ∧ (recvExternal s now m).accepted = true
  · rw [ite_eq_left_of_eq_true _ _ (eq_true hc)] at h ⊢
    by_cases ha : actionPhase avail sends = 0
    · rw [ite_eq_left_of_eq_true _ _ (eq_true ha)] at h; exact absurd rfl h
    · rw [ite_eq_right_of_eq_false _ _ (eq_false ha)]
      refine ⟨rfl, hc.2, rfl, ?_⟩
      · simp only [ite_eq_left_of_eq_true _ _ (eq_true hc), ite_eq_right_of_eq_false _ _ (eq_false ha)]
  · rw [ite_eq_right_of_eq_false _ _ (eq_false hc)] at h; exact absurd rfl h

theorem a2_ignore_errors (avail : Nat) (sends : List ASend) (h : ∀ x ∈ sends, x.mode % 4 / 2 = 1) :
    actionPhase avail sends = 0 := by
  induction sends generalizing avail with
  | nil => rfl
  | cons x xs ih =>
    have hx := h x (List.mem_cons_self ..)
    have hxs : ∀ y ∈ xs, y.mode % 4 / 2 = 1 := fun y hy => h y (List.mem_cons_of_mem _ hy)
    simp only [actionPhase]
    cases hp : perform avail x with
    | some a => exact ih a hxs
    | none => simp only [hx, ↓reduceIte]; exact ih avail hxs

theorem a3_success (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List ASend)
    (h : (transact s now m avail sends).2 = 0) : (transact s now m avail sends).1 = recvExternal s now m := by
  unfold transact at *
  by_cases hc : (recvExternal s now m).exit = 0 ∧ (recvExternal s now m).accepted = true
  · rw [ite_eq_left_of_eq_true _ _ (eq_true hc)] at h ⊢
    by_cases ha : actionPhase avail sends = 0
    · rw [ite_eq_left_of_eq_true _ _ (eq_true ha)]
    · rw [ite_eq_right_of_eq_false _ _ (eq_false ha)] at h; exact absurd h ha
  · rw [ite_eq_right_of_eq_false _ _ (eq_false hc)]

theorem a4_plain_fit (avail v f : Nat) : actionPhase avail [⟨0, v, f⟩] = 0 ↔ f ≤ v ∧ v ≤ avail := by
  by_cases hc : f ≤ v ∧ v ≤ avail <;> simp [actionPhase, perform, hc]
  all_goals omega

theorem a5_separate_fees (avail v f : Nat) : actionPhase avail [⟨1, v, f⟩] = 0 ↔ v + f ≤ avail := by
  by_cases hc : v + f ≤ avail <;> simp [actionPhase, perform, hc]

theorem a6_all_then_plain (avail v w f g : Nat) (hf : f ≤ avail) (hg : 0 < g) :
    actionPhase avail [⟨128, v, f⟩, ⟨0, w, g⟩] = 37 := by
  have h : ¬(g ≤ w ∧ w = 0) := by omega
  simp [actionPhase, perform, hf, h]


theorem v14_accept_iff (s : State) (now : Nat) (m : Ext) :
    (recvExternal s now m).accepted = true ↔
      (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) := by
  constructor
  · exact v1_auth s now m
  · intro ⟨h1, h2, h3, h4, h5⟩
    apply (accepted_iff s now m).2
    unfold verdict
    simp [h1, h3, h4, h5, Nat.not_le.mpr h2]

theorem v15_sends_op0 (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true)
    (hs : s.seqno + 1 < 2 ^ 32) (ho : m.op = 0) (ha : m.argsOk = true) :
    (recvExternal s now m).exit = 0 ∧ (recvExternal s now m).sends = (List.range m.nsends).map Send.body := by
  rw [committed s now m ((accepted_iff s now m).1 h) hs]
  simp [afterCommit, ho, ha]

theorem v16_internal_accepted (s : State) (i : IntMsg) : (recvInternal s i).accepted = true := by
  unfold recvInternal
  repeat' split
  all_goals rfl

theorem v17_destructed (s : State) (i : IntMsg) (p : Nat) (h : Send.destructed p ∈ (recvInternal s i).sends) :
    i.bounce = true := by
  unfold recvInternal at h
  repeat' split at h
  all_goals simp_all

theorem v18_destruct_removes (s : State) (i : IntMsg) (hb : i.bounced = false) (hs : i.short = false) (ho : i.op = 1)
    (hp : i.sender ∈ s.plugins) : i.sender ∉ (recvInternal s i).state.plugins := by
  unfold recvInternal
  simp [hb, hs, ho, hp]

theorem a7_all_fit (avail v f : Nat) : actionPhase avail [⟨128, v, f⟩] = 0 ↔ f ≤ avail := by
  by_cases hc : f ≤ avail <;> simp [actionPhase, perform, hc]

theorem a8_two_separate (avail v f w g : Nat) :
    actionPhase avail [⟨1, v, f⟩, ⟨1, w, g⟩] = 0 ↔ v + f ≤ avail ∧ w + g ≤ avail - v - f := by
  by_cases h1 : v + f ≤ avail <;> by_cases h2 : w + g ≤ avail - v - f <;> simp [actionPhase, perform, h1, h2]

theorem a9_two_plain (avail v f w g : Nat) :
    actionPhase avail [⟨0, v, f⟩, ⟨0, w, g⟩] = 0 ↔ (f ≤ v ∧ v ≤ avail) ∧ (g ≤ w ∧ w ≤ avail - v) := by
  by_cases h1 : f ≤ v ∧ v ≤ avail <;> by_cases h2 : g ≤ w ∧ w ≤ avail - v <;> simp [actionPhase, perform, h1, h2]
  all_goals omega

theorem a10_action_runs (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List ASend)
    (h0 : (recvExternal s now m).exit = 0) (ha : (recvExternal s now m).accepted = true) :
    (transact s now m avail sends).2 = actionPhase avail sends := by
  unfold transact
  rw [if_pos ⟨h0, ha⟩]
  split <;> simp_all

end WalletV4
