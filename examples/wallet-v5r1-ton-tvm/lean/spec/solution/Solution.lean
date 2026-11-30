import WalletV5R1Spec.Model

/-! Proofs of the challenge statements (reference solution). -/

namespace WalletV5

theorem xstep_fixed (s t : State) (b : Bool) (x : XAct) (h : xstep s b x = .ok t) :
    t.key = s.key ∧ t.walletId = s.walletId ∧ t.seqno = s.seqno ∧ (b = false → t.sigAllowed = s.sigAllowed) := by
  cases x <;> simp only [xstep] at h <;> (repeat' split at h) <;> simp_all <;> (cases h; simp_all)

theorem xrun_fixed (s t : State) (b : Bool) (xs : List XAct) (h : xrun s b xs = .ok t) :
    t.key = s.key ∧ t.walletId = s.walletId ∧ t.seqno = s.seqno ∧ (b = false → t.sigAllowed = s.sigAllowed) := by
  induction xs generalizing s with
  | nil => simp [xrun] at h; subst h; simp
  | cons x xs ih =>
    simp only [xrun] at h
    split at h
    · simp at h
    · rename_i u hu
      obtain ⟨a1, a2, a3, a4⟩ := xstep_fixed s u b x hu
      obtain ⟨c1, c2, c3, c4⟩ := ih u h
      exact ⟨c1.trans a1, c2.trans a2, c3.trans a3, fun hb => (c4 hb).trans (a4 hb)⟩

theorem xstep_live (s t : State) (b : Bool) (x : XAct) (h : xstep s b x = .ok t) (hl : live s) : live t := by
  unfold live at *
  cases x <;> simp only [xstep] at h <;> (repeat' split at h) <;> simp_all <;> (cases h; simp_all)
  all_goals (try (cases hb : s.sigAllowed <;> simp_all))

theorem xrun_live (s t : State) (b : Bool) (xs : List XAct) (h : xrun s b xs = .ok t) (hl : live s) : live t := by
  induction xs generalizing s with
  | nil => simp [xrun] at h; subst h; exact hl
  | cons x xs ih =>
    simp only [xrun] at h
    split at h
    · simp at h
    · rename_i u hu; exact ih u h (xstep_live s u b x hu hl)

theorem actions_ok (s t : State) (e b : Bool) (a : Acts) (ms : List Nat) (h : actions s e b a = .ok (t, ms)) :
    checkC5 a e = none ∧ xrun s b a.xs = .ok t ∧ ms = a.modes := by
  unfold actions at h
  split at h
  · simp at h
  · rename_i hc
    split at h
    · simp at h
    · rename_i u hu; simp at h; obtain ⟨rfl, rfl⟩ := h; exact ⟨hc, hu, rfl⟩

theorem c5_modes (a : Acts) (h : checkC5 a true = none) : ∀ m ∈ a.modes, 2 ≤ m % 4 := by
  unfold checkC5 at h
  intro m hm
  split at h
  · simp at h
  · split at h
    · simp at h
    · rename_i h2
      have : ¬ (a.modes.any (fun m => m % 4 < 2) = true) := by simpa using h2
      simp only [List.any_eq_true, decide_eq_true_eq, not_exists, not_and] at this
      have := this m hm; omega

theorem xstep_err (s : State) (b : Bool) (x : XAct) (e : Nat) (h : xstep s b x = .error e) : e ≠ 0 := by
  cases x <;> simp only [xstep] at h <;> (repeat' split at h) <;> simp_all <;> (cases h; decide)

theorem xrun_err (s : State) (b : Bool) (xs : List XAct) (e : Nat) (h : xrun s b xs = .error e) : e ≠ 0 := by
  induction xs generalizing s with
  | nil => simp [xrun] at h
  | cons x xs ih =>
    simp only [xrun] at h
    split at h
    · rename_i e' he'; simp at h; subst h; exact xstep_err s b x _ he'
    · rename_i u _; exact ih u h

theorem actions_err (s : State) (ex b : Bool) (a : Acts) (e : Nat) (h : actions s ex b a = .error e) : e ≠ 0 := by
  unfold actions at h
  split at h
  · rename_i e' hc; simp at h; subst h
    unfold checkC5 at hc; (repeat' split at hc) <;> simp_all <;> (cases hc; decide)
  · split at h
    · rename_i e' hx; simp at h; subst h; exact xrun_err s b a.xs _ hx
    · simp at h

/-- The shape of an external's outcome. -/
theorem ext_cases (s : State) (now : Nat) (r : Req) :
    (recvExternal s now r).accepted = false ∧ (recvExternal s now r).state = s ∧ (recvExternal s now r).sends = [] ∨
    (r.prefixOk = true ∧ r.headOk = true ∧ r.sigOk = true ∧ sverdict s now r = none ∧ (
      (s.seqno + 1 < 2 ^ 32 ∧ (recvExternal s now r).accepted = true ∧ (
        ((recvExternal s now r).exit ≠ 0 ∧ (recvExternal s now r).state = signed s ∧ (recvExternal s now r).sends = []) ∨
        (∃ t, actions (signed s) true false r.acts = .ok (t, r.acts.modes) ∧ (recvExternal s now r).exit = 0 ∧
          (recvExternal s now r).state = t ∧ (recvExternal s now r).sends = r.acts.modes))) ∨
      (¬ s.seqno + 1 < 2 ^ 32 ∧ recvExternal s now r = ⟨5, true, [], s⟩))) := by
  unfold recvExternal
  by_cases p : r.prefixOk = false
  · left; simp [p]
  by_cases hd : r.headOk = false
  · left; simp [p, hd]
  by_cases sg : r.sigOk = false
  · left; simp [p, hd, sg]
  have p' : r.prefixOk = true := by simpa using p
  have hd' : r.headOk = true := by simpa using hd
  have sg' : r.sigOk = true := by simpa using sg
  cases hv : sverdict s now r with
  | some e => left; simp [p, hd, sg]
  | none =>
    right
    refine ⟨p', hd', sg', rfl, ?_⟩
    by_cases hs : s.seqno + 1 < 2 ^ 32
    · left
      refine ⟨hs, by simp [p, hd, sg, hs]; split <;> simp, ?_⟩
      cases ha : actions (signed s) true false r.acts with
      | error e =>
        left
        have he : e ≠ 0 := actions_err _ _ _ _ _ ha
        simp [p, hd, sg, hs, he]
      | ok v =>
        right
        obtain ⟨t, ms⟩ := v
        have := (actions_ok _ _ _ _ _ _ ha).2.2
        subst this
        exact ⟨t, rfl, by simp [p, hd, sg, hs]⟩
    · right; exact ⟨hs, by simp [p, hd, sg, hs]⟩

theorem sverdict_none (s : State) (now : Nat) (r : Req) (h : sverdict s now r = none) :
    (s.sigAllowed = true ∨ s.exts = []) ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧ now < r.validUntil := by
  unfold sverdict at h
  repeat' (split at h)
  all_goals (first | (simp at h) | skip)
  all_goals (simp_all; try omega)
  all_goals (cases hb : s.sigAllowed <;> simp_all)

theorem w1_auth (s : State) (now : Nat) (r : Req) (h : (recvExternal s now r).accepted = true) :
    r.prefixOk = true ∧ r.headOk = true ∧ r.sigOk = true ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧
    now < r.validUntil ∧ (s.sigAllowed = true ∨ s.exts = []) := by
  rcases ext_cases s now r with ⟨a, _, _⟩ | ⟨p, hd, sg, hv, _⟩
  · simp [a] at h
  · obtain ⟨x1, x2, x3, x4⟩ := sverdict_none s now r hv
    exact ⟨p, hd, sg, x2, x3, x4, x1⟩

theorem ext_state_seqno (s : State) (now : Nat) (r : Req) (h : (recvExternal s now r).accepted = true)
    (hs : s.seqno + 1 < 2 ^ 32) : (recvExternal s now r).state.seqno = s.seqno + 1 ∧
    (recvExternal s now r).state.key = s.key ∧ (recvExternal s now r).state.walletId = s.walletId ∧
    (recvExternal s now r).state.sigAllowed = true := by
  rcases ext_cases s now r with ⟨a, _, _⟩ | ⟨_, _, _, _, ⟨_, _, ⟨_, b, _⟩ | ⟨t, ha, _, b, _⟩⟩ | ⟨hs', _⟩⟩
  · simp [a] at h
  · simp [b, signed]
  · rw [b]
    obtain ⟨_, hx, _⟩ := actions_ok _ _ _ _ _ _ ha
    obtain ⟨k1, k2, k3, k4⟩ := xrun_fixed _ _ _ _ hx
    simp [signed] at k1 k2 k3 k4
    exact ⟨k3, k1, k2, k4⟩
  · exact absurd hs hs'

theorem w2_no_replay (s : State) (now now' : Nat) (r : Req) (h : (recvExternal s now r).accepted = true)
    (hs : s.seqno + 1 < 2 ^ 32) :
    (recvExternal s now r).state.seqno = s.seqno + 1 ∧
    (recvExternal (recvExternal s now r).state now' r).accepted = false := by
  have q := (w1_auth s now r h).2.2.2.1
  have n := (ext_state_seqno s now r h hs).1
  refine ⟨n, ?_⟩
  cases h2 : (recvExternal (recvExternal s now r).state now' r).accepted with
  | false => rfl
  | true => have := (w1_auth _ now' r h2).2.2.2.1; omega

theorem w3_reject_unchanged (s : State) (now : Nat) (r : Req) (h : (recvExternal s now r).accepted = false) :
    (recvExternal s now r).state = s ∧ (recvExternal s now r).sends = [] := by
  rcases ext_cases s now r with ⟨_, a, b⟩ | ⟨_, _, _, _, ⟨_, a, _⟩ | ⟨_, a⟩⟩
  · exact ⟨a, b⟩
  · simp [a] at h
  · rw [a] at h; simp at h

theorem w4_external_modes (s : State) (now : Nat) (r : Req) :
    ∀ m ∈ (recvExternal s now r).sends, 2 ≤ m % 4 := by
  rcases ext_cases s now r with ⟨_, _, b⟩ | ⟨_, _, _, _, ⟨_, _, ⟨_, _, b⟩ | ⟨t, ha, _, _, b⟩⟩ | ⟨_, a⟩⟩
  · simp [b]
  · simp [b]
  · rw [b]; exact c5_modes _ (actions_ok _ _ _ _ _ _ ha).1
  · rw [a]; simp

theorem w5_failure_after_accept (s : State) (now : Nat) (r : Req) (h : (recvExternal s now r).accepted = true)
    (he : (recvExternal s now r).exit ≠ 0) :
    (recvExternal s now r).sends = [] ∧ (recvExternal s now r).state.exts = s.exts := by
  rcases ext_cases s now r with ⟨a, _, _⟩ | ⟨_, _, _, _, ⟨_, _, ⟨_, b, c⟩ | ⟨_, _, e0, _, _⟩⟩ | ⟨_, a⟩⟩
  · simp [a] at h
  · simp [b, c, signed]
  · exact absurd e0 he
  · rw [a]; simp

theorem signed_cases (s : State) (now : Nat) (r : Req) :
    recvSigned s now r = ⟨(recvSigned s now r).exit, true, [], s⟩ ∨
    (∃ t, actions (signed s) false false r.acts = .ok (t, r.acts.modes) ∧ sverdict s now r = none ∧
      r.headOk = true ∧ r.sigOk = true ∧ s.seqno + 1 < 2 ^ 32 ∧ recvSigned s now r = ⟨0, true, r.acts.modes, t⟩) := by
  unfold recvSigned
  by_cases a : r.headOk = false ∨ r.sigOk = false
  · left; simp [a]
  · rw [if_neg a]
    cases hv : sverdict s now r with
    | some e => left; simp
    | none =>
      by_cases hs : s.seqno + 1 < 2 ^ 32
      · simp only [hs, if_true]
        cases ha : actions (signed s) false false r.acts with
        | error e => left; simp
        | ok v =>
          right; obtain ⟨t, ms⟩ := v
          have := (actions_ok _ _ _ _ _ _ ha).2.2; subst this
          simp at a
          exact ⟨t, rfl, by first | trivial | rfl, by simpa using a.1, by simpa using a.2, by first | trivial | exact hs, rfl⟩
      · left; simp [hs]

theorem extension_cases (s : State) (sender : Nat) (a : Acts) :
    recvExtension s sender a = ⟨(recvExtension s sender a).exit, true, [], s⟩ ∨
    (∃ t, actions s false true a = .ok (t, a.modes) ∧ recvExtension s sender a = ⟨0, true, a.modes, t⟩) := by
  unfold recvExtension
  split
  · left; simp
  · cases ha : actions s false true a with
    | error e => left; simp
    | ok v =>
      right; obtain ⟨t, ms⟩ := v
      have := (actions_ok _ _ _ _ _ _ ha).2.2; subst this
      exact ⟨t, rfl, rfl⟩

theorem w6_internal_failure (s : State) (now : Nat) (r : Req) (sender : Nat) (a : Acts) :
    ((recvSigned s now r).exit ≠ 0 → (recvSigned s now r).state = s ∧ (recvSigned s now r).sends = []) ∧
    ((recvExtension s sender a).exit ≠ 0 → (recvExtension s sender a).state = s ∧ (recvExtension s sender a).sends = []) := by
  constructor
  · intro he
    rcases signed_cases s now r with h | ⟨t, _, _, _, _, _, h⟩
    · rw [h]; simp
    · rw [h] at he; simp at he
  · intro he
    rcases extension_cases s sender a with h | ⟨t, _, h⟩
    · rw [h]; simp
    · rw [h] at he; simp at he

theorem w7_signature_by_extension_only (s : State) (now : Nat) (r : Req) :
    ((recvExternal s now r).state.sigAllowed = false → (recvExternal s now r).state = s) ∧
    ((recvSigned s now r).state.sigAllowed = false → (recvSigned s now r).state = s) := by
  constructor
  · intro hf
    cases ha : (recvExternal s now r).accepted with
    | false => exact (w3_reject_unchanged s now r ha).1
    | true =>
      by_cases hs : s.seqno + 1 < 2 ^ 32
      · have := (ext_state_seqno s now r ha hs).2.2.2; rw [this] at hf; simp at hf
      · rcases ext_cases s now r with ⟨a, _, _⟩ | ⟨_, _, _, _, ⟨hs', _⟩ | ⟨_, b⟩⟩
        · simp [a] at ha
        · exact absurd hs' hs
        · rw [b]
  · intro hf
    rcases signed_cases s now r with h | ⟨t, ha, _, _, _, _, h⟩
    · rw [h]
    · rw [h] at hf ⊢
      obtain ⟨_, hx, _⟩ := actions_ok _ _ _ _ _ _ ha
      have := (xrun_fixed _ _ _ _ hx).2.2.2 rfl
      simp [signed] at this hf; rw [this] at hf; simp at hf

theorem w8_extension_auth (s : State) (sender : Nat) (a : Acts) (h : sender = 8 ∨ sender ∉ s.exts) :
    recvExtension s sender a = ⟨0, true, [], s⟩ := by
  unfold recvExtension; simp [h]

theorem w9_signature_lockout (s : State) (now : Nat) (r : Req) (hd : s.sigAllowed = false) (he : s.exts ≠ []) :
    (recvExternal s now r).accepted = false ∧ (recvSigned s now r).state = s := by
  have hv : sverdict s now r = some 132 := by unfold sverdict; simp [hd, he]
  constructor
  · cases ha : (recvExternal s now r).accepted with
    | false => rfl
    | true =>
      have := (w1_auth s now r ha).2.2.2.2.2.2
      simp [hd] at this; exact absurd this he
  · rcases signed_cases s now r with h | ⟨t, _, hv', _, _, _, _⟩
    · rw [h]
    · rw [hv] at hv'; simp at hv'

theorem w10_live (s : State) (e : Ev) (h : live s) : live (step s e) := by
  cases e with
  | ext now r =>
    simp only [step]
    rcases ext_cases s now r with ⟨_, a, _⟩ | ⟨_, _, _, _, ⟨_, _, ⟨_, b, _⟩ | ⟨t, ha, _, b, _⟩⟩ | ⟨_, a⟩⟩
    · rw [a]; exact h
    · rw [b]; simp [live, signed]
    · rw [b]
      obtain ⟨_, hx, _⟩ := actions_ok _ _ _ _ _ _ ha
      exact xrun_live _ _ _ _ hx (by simp [live, signed])
    · rw [a]; exact h
  | sint now r =>
    simp only [step]
    rcases signed_cases s now r with hh | ⟨t, ha, _, _, _, _, hh⟩
    · rw [hh]; exact h
    · rw [hh]
      obtain ⟨_, hx, _⟩ := actions_ok _ _ _ _ _ _ ha
      exact xrun_live _ _ _ _ hx (by simp [live, signed])
  | extn sender a =>
    simp only [step]
    rcases extension_cases s sender a with hh | ⟨t, ha, hh⟩
    · rw [hh]; exact h
    · rw [hh]
      obtain ⟨_, hx, _⟩ := actions_ok _ _ _ _ _ _ ha
      exact xrun_live _ _ _ _ hx h
  | other => exact h

theorem step_fixed (s : State) (e : Ev) : (step s e).key = s.key ∧ (step s e).walletId = s.walletId := by
  cases e with
  | ext now r =>
    simp only [step]
    rcases ext_cases s now r with ⟨_, a, _⟩ | ⟨_, _, _, _, ⟨_, _, ⟨_, b, _⟩ | ⟨t, ha, _, b, _⟩⟩ | ⟨_, a⟩⟩
    · rw [a]; simp
    · rw [b]; simp [signed]
    · rw [b]
      obtain ⟨_, hx, _⟩ := actions_ok _ _ _ _ _ _ ha
      obtain ⟨k1, k2, _⟩ := xrun_fixed _ _ _ _ hx
      simp [signed] at k1 k2; exact ⟨k1, k2⟩
    · rw [a]; simp
  | sint now r =>
    simp only [step]
    rcases signed_cases s now r with hh | ⟨t, ha, _, _, _, _, hh⟩
    · rw [hh]; simp
    · rw [hh]
      obtain ⟨_, hx, _⟩ := actions_ok _ _ _ _ _ _ ha
      obtain ⟨k1, k2, _⟩ := xrun_fixed _ _ _ _ hx
      simp [signed] at k1 k2; exact ⟨k1, k2⟩
  | extn sender a =>
    simp only [step]
    rcases extension_cases s sender a with hh | ⟨t, ha, hh⟩
    · rw [hh]; simp
    · rw [hh]
      obtain ⟨_, hx, _⟩ := actions_ok _ _ _ _ _ _ ha
      obtain ⟨k1, k2, _⟩ := xrun_fixed _ _ _ _ hx
      exact ⟨k1, k2⟩
  | other => simp [step]

theorem w11_run_fixed (s : State) (evs : List Ev) : (run s evs).key = s.key ∧ (run s evs).walletId = s.walletId := by
  induction evs generalizing s with
  | nil => simp [run]
  | cons e es ih =>
    obtain ⟨a, b⟩ := ih (step s e)
    obtain ⟨c, d⟩ := step_fixed s e
    simp only [run, List.foldl] at *
    exact ⟨a.trans c, b.trans d⟩

theorem w12_exit_codes (s : State) (now : Nat) (r : Req) :
    (r.prefixOk = false → (recvExternal s now r).exit = 138) ∧
    (r.prefixOk = true → r.headOk = true → r.sigOk = false → (recvExternal s now r).exit = 135) ∧
    (r.prefixOk = true → r.headOk = true → r.sigOk = true → s.sigAllowed = false → s.exts ≠ [] →
      (recvExternal s now r).exit = 132) := by
  refine ⟨fun a => ?_, fun a b c => ?_, fun a b c d e => ?_⟩
  · simp [recvExternal, a]
  · simp [recvExternal, a, b, c]
  · have hv : sverdict s now r = some 132 := by unfold sverdict; simp [d, e]
    simp [recvExternal, a, b, c, hv]


theorem sverdict_ok (s : State) (now : Nat) (r : Req) (hq : r.seqno = s.seqno) (hw : r.walletId = s.walletId)
    (hv : now < r.validUntil) (hk : s.sigAllowed = true ∨ s.exts = []) : sverdict s now r = none := by
  unfold sverdict
  have h1 : ¬ (s.sigAllowed = false ∧ s.exts ≠ []) := by
    rcases hk with hk | hk <;> simp [hk]
  simp [h1, hq, hw, Nat.not_le.mpr hv]

theorem w13_accept_iff (s : State) (now : Nat) (r : Req) :
    (recvExternal s now r).accepted = true ↔
      (r.prefixOk = true ∧ r.headOk = true ∧ r.sigOk = true ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧
        now < r.validUntil ∧ (s.sigAllowed = true ∨ s.exts = [])) := by
  constructor
  · exact w1_auth s now r
  · rintro ⟨p, hd, sg, hq, hw, hv, hk⟩
    have hsv := sverdict_ok s now r hq hw hv hk
    unfold recvExternal
    simp only [p, hd, sg, hsv, Bool.true_eq_false, if_false]
    split
    · split <;> rfl
    · rfl

theorem w14_internal_accepted (s : State) (now : Nat) (r : Req) (sender : Nat) (a : Acts) :
    (recvSigned s now r).accepted = true ∧ (recvExtension s sender a).accepted = true := by
  constructor
  · rcases signed_cases s now r with h | ⟨t, _, _, _, _, _, h⟩ <;> rw [h]
  · rcases extension_cases s sender a with h | ⟨t, _, h⟩ <;> rw [h]

theorem w15_signed_seqno (s : State) (now : Nat) (r : Req) (hh : r.headOk = true) (hg : r.sigOk = true)
    (hs : r.seqno = s.seqno) (hw : r.walletId = s.walletId) (hv : now < r.validUntil) (ha : s.sigAllowed = true)
    (hl : s.seqno + 1 < 2 ^ 32) (hc : r.acts = ⟨true, [], []⟩) : (recvSigned s now r).state.seqno = s.seqno + 1 := by
  have hsv := sverdict_ok s now r hs hw hv (Or.inl ha)
  unfold recvSigned
  simp [hh, hg, hsv, hl, hc, actions, checkC5, xrun, signed]

theorem w16_signed_limit (s : State) (now : Nat) (r : Req) (hl : s.seqno + 1 = 2 ^ 32) : (recvSigned s now r).state = s := by
  have hn : ¬ s.seqno + 1 < 2 ^ 32 := by omega
  rcases signed_cases s now r with h | ⟨t, _, _, _, _, hs, _⟩
  · rw [h]
  · exact absurd hs hn

theorem w17_external_limit (s : State) (now : Nat) (r : Req) (h : (recvExternal s now r).accepted = true)
    (hl : s.seqno + 1 = 2 ^ 32) : recvExternal s now r = ⟨5, true, [], s⟩ := by
  rcases ext_cases s now r with ⟨a, _, _⟩ | ⟨_, _, _, _, ⟨hs, _⟩ | ⟨_, e⟩⟩
  · simp [a] at h
  · omega
  · exact e

theorem w18_external_sends (s : State) (now : Nat) (r : Req) (h : (recvExternal s now r).accepted = true)
    (hl : s.seqno + 1 < 2 ^ 32) (hc : r.acts.c5ok = true) (hm : ∀ m ∈ r.acts.modes, 2 ≤ m % 4) (hx : r.acts.xs = []) :
    (recvExternal s now r).exit = 0 ∧ (recvExternal s now r).sends = r.acts.modes := by
  obtain ⟨p, hd, sg, hq, hw, hv, hk⟩ := w1_auth s now r h
  have hsv := sverdict_ok s now r hq hw hv hk
  have hany : r.acts.modes.any (fun m => decide (m % 4 < 2)) = false := by
    rw [List.any_eq_false]; intro m hm'; have := hm m hm'; simp; omega
  have hc5 : checkC5 r.acts true = none := by simp [checkC5, hc, hany]
  have hact : actions (signed s) true false r.acts = .ok (signed s, r.acts.modes) := by
    simp [actions, hc5, hx, xrun]
  unfold recvExternal
  simp [p, hd, sg, hsv, hl, hact]

theorem w19_ext_remove (s : State) (sender a : Nat) (hs : sender ≠ 8) (he : sender ∈ s.exts) (ha : a ≠ 8)
    (hr : a ∈ s.exts) (hk : s.sigAllowed = true) :
    (step s (.extn sender ⟨true, [], [XAct.remove a]⟩)).exts = s.exts.filter (· ≠ a) := by
  simp [step, recvExtension, hs, he, actions, checkC5, xrun, xstep, ha, hr, hk]

theorem w20_setsig (s : State) (sender : Nat) (b : Bool) (hs : sender ≠ 8) (he : sender ∈ s.exts) (hb : b ≠ s.sigAllowed) :
    (step s (.extn sender ⟨true, [], [XAct.setSig b]⟩)).sigAllowed = b := by
  have hne : s.exts ≠ [] := List.ne_nil_of_mem he
  simp [step, recvExtension, hs, he, actions, checkC5, xrun, xstep, hb, hne]

end WalletV5
