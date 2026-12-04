import WalletV3Spec.Model

/-! Proofs of the challenge statements (agent-writable side; written here as the example's
reference solution). Every statement about one message splits on the wallet's five decisions. -/

namespace WalletV3

theorem s1_auth (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true) :
    m.sigOk = true := by
  (by_cases h0 : m.headOk = true <;> by_cases ht : m.tailOk = true <;>
    by_cases h1 : m.validUntil ≤ now <;> by_cases h2 : m.seqno = s.seqno <;>
    by_cases h3 : m.subwallet = s.subwallet <;> cases hs : m.sigOk <;>
    by_cases h5 : 2 ^ 32 ≤ s.seqno + 1 <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte] at h) <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte]) <;>
    (try simp_all) <;> (try omega))

theorem s2_seqno (s : State) (now : Nat) (m : Ext) :
    ((recvExternal s now m).exit = 0 → (recvExternal s now m).accepted = true →
        m.seqno = s.seqno ∧ (recvExternal s now m).state.seqno = s.seqno + 1) ∧
    (m.seqno ≠ s.seqno → (recvExternal s now m).accepted = false) := by
  (by_cases h0 : m.headOk = true <;> by_cases ht : m.tailOk = true <;>
    by_cases h1 : m.validUntil ≤ now <;> by_cases h2 : m.seqno = s.seqno <;>
    by_cases h3 : m.subwallet = s.subwallet <;> cases hs : m.sigOk <;>
    by_cases h5 : 2 ^ 32 ≤ s.seqno + 1 <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte] at h) <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte]) <;>
    (try simp_all) <;> (try omega))

theorem s3_accept_iff (s : State) (now : Nat) (m : Ext) :
    (recvExternal s now m).accepted = true ↔
      (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) := by
  (by_cases h0 : m.headOk = true <;> by_cases ht : m.tailOk = true <;>
    by_cases h1 : m.validUntil ≤ now <;> by_cases h2 : m.seqno = s.seqno <;>
    by_cases h3 : m.subwallet = s.subwallet <;> cases hs : m.sigOk <;>
    by_cases h5 : 2 ^ 32 ≤ s.seqno + 1 <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte] at h) <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte]) <;>
    (try simp_all) <;> (try omega))

theorem s4_subwallet (s : State) (now : Nat) (m : Ext) (h : m.subwallet ≠ s.subwallet) :
    (recvExternal s now m).accepted = false := by
  (by_cases h0 : m.headOk = true <;> by_cases ht : m.tailOk = true <;>
    by_cases h1 : m.validUntil ≤ now <;> by_cases h2 : m.seqno = s.seqno <;>
    by_cases h3 : m.subwallet = s.subwallet <;> cases hs : m.sigOk <;>
    by_cases h5 : 2 ^ 32 ≤ s.seqno + 1 <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte] at h) <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte]) <;>
    (try simp_all) <;> (try omega))

theorem s5_expiry (s : State) (now : Nat) (m : Ext) (hh : m.headOk = true) (h : m.validUntil ≤ now) :
    (recvExternal s now m).accepted = false ∧ (recvExternal s now m).exit = 35 := by
  (by_cases h0 : m.headOk = true <;> by_cases ht : m.tailOk = true <;>
    by_cases h1 : m.validUntil ≤ now <;> by_cases h2 : m.seqno = s.seqno <;>
    by_cases h3 : m.subwallet = s.subwallet <;> cases hs : m.sigOk <;>
    by_cases h5 : 2 ^ 32 ≤ s.seqno + 1 <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte] at h) <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte]) <;>
    (try simp_all) <;> (try omega))

theorem s6_sends (s : State) (now : Nat) (m : Ext) :
    ((recvExternal s now m).exit = 0 → (recvExternal s now m).accepted = true →
        (recvExternal s now m).actions = m.msgs) ∧
    ((recvExternal s now m).exit ≠ 0 → (recvExternal s now m).actions = []) := by
  (by_cases h0 : m.headOk = true <;> by_cases ht : m.tailOk = true <;>
    by_cases h1 : m.validUntil ≤ now <;> by_cases h2 : m.seqno = s.seqno <;>
    by_cases h3 : m.subwallet = s.subwallet <;> cases hs : m.sigOk <;>
    by_cases h5 : 2 ^ 32 ≤ s.seqno + 1 <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte] at h) <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte]) <;>
    (try simp_all) <;> (try omega))

theorem emits_all_or_nothing (s : State) (now : Nat) (m : Ext) :
    (recvExternal s now m).actions = m.msgs ∨ (recvExternal s now m).actions = [] := by
  (by_cases h0 : m.headOk = true <;> by_cases ht : m.tailOk = true <;>
    by_cases h1 : m.validUntil ≤ now <;> by_cases h2 : m.seqno = s.seqno <;>
    by_cases h3 : m.subwallet = s.subwallet <;> cases hs : m.sigOk <;>
    by_cases h5 : 2 ^ 32 ≤ s.seqno + 1 <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte] at h) <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte]) <;>
    (try simp_all) <;> (try omega))

theorem s7_getters (s : State) (now : Nat) (m : Ext) :
    getPublicKey (recvExternal s now m).state = s.pubkey ∧
    (recvExternal s now m).state.subwallet = s.subwallet ∧
    getSeqno (recvExternal s now m).state = (recvExternal s now m).state.seqno := by
  (by_cases h0 : m.headOk = true <;> by_cases ht : m.tailOk = true <;>
    by_cases h1 : m.validUntil ≤ now <;> by_cases h2 : m.seqno = s.seqno <;>
    by_cases h3 : m.subwallet = s.subwallet <;> cases hs : m.sigOk <;>
    by_cases h5 : 2 ^ 32 ≤ s.seqno + 1 <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte] at h) <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte]) <;>
    (try simp_all) <;> (try omega)) <;> simp [getPublicKey, getSeqno]

theorem s8_reject_unchanged (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).exit ≠ 0) :
    (recvExternal s now m).state = s ∧ (recvExternal s now m).actions = [] := by
  (by_cases h0 : m.headOk = true <;> by_cases ht : m.tailOk = true <;>
    by_cases h1 : m.validUntil ≤ now <;> by_cases h2 : m.seqno = s.seqno <;>
    by_cases h3 : m.subwallet = s.subwallet <;> cases hs : m.sigOk <;>
    by_cases h5 : 2 ^ 32 ≤ s.seqno + 1 <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte] at h) <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte]) <;>
    (try simp_all) <;> (try omega))

theorem exit_codes (s : State) (now : Nat) (m : Ext) (hh : m.headOk = true) :
    (now < m.validUntil → m.seqno ≠ s.seqno → (recvExternal s now m).exit = 33) ∧
    (now < m.validUntil → m.seqno = s.seqno → m.subwallet ≠ s.subwallet → (recvExternal s now m).exit = 34) ∧
    (now < m.validUntil → m.seqno = s.seqno → m.subwallet = s.subwallet → m.sigOk = false →
        (recvExternal s now m).exit = 35) := by
  (by_cases h0 : m.headOk = true <;> by_cases ht : m.tailOk = true <;>
    by_cases h1 : m.validUntil ≤ now <;> by_cases h2 : m.seqno = s.seqno <;>
    by_cases h3 : m.subwallet = s.subwallet <;> cases hs : m.sigOk <;>
    by_cases h5 : 2 ^ 32 ≤ s.seqno + 1 <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte] at h) <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte]) <;>
    (try simp_all) <;> (try omega))

theorem s9_malformed (s : State) (now : Nat) (m : Ext) :
    (m.headOk = false → (recvExternal s now m).accepted = false ∧ (recvExternal s now m).exit = 9) ∧
    (m.headOk = true → now < m.validUntil → m.seqno = s.seqno → m.subwallet = s.subwallet → m.sigOk = true →
        m.tailOk = false →
        (recvExternal s now m).accepted = true ∧ (recvExternal s now m).exit = 9 ∧
        (recvExternal s now m).actions = [] ∧ (recvExternal s now m).state = s) := by
  (by_cases h0 : m.headOk = true <;> by_cases ht : m.tailOk = true <;>
    by_cases h1 : m.validUntil ≤ now <;> by_cases h2 : m.seqno = s.seqno <;>
    by_cases h3 : m.subwallet = s.subwallet <;> cases hs : m.sigOk <;>
    by_cases h5 : 2 ^ 32 ≤ s.seqno + 1 <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte] at h) <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte]) <;>
    (try simp_all) <;> (try omega))

theorem internal_inert (s : State) : (recvInternal s).state = s ∧ (recvInternal s).actions = [] := by
  simp [recvInternal]

theorem internal_accepted (s : State) : (recvInternal s).exit = 0 ∧ (recvInternal s).accepted = true := by
  simp [recvInternal]

theorem seqno_fits (s : State) (now : Nat) (m : Ext) (h : s.seqno < 2 ^ 32) :
    (recvExternal s now m).state.seqno < 2 ^ 32 := by
  (by_cases h0 : m.headOk = true <;> by_cases ht : m.tailOk = true <;>
    by_cases h1 : m.validUntil ≤ now <;> by_cases h2 : m.seqno = s.seqno <;>
    by_cases h3 : m.subwallet = s.subwallet <;> cases hs : m.sigOk <;>
    by_cases h5 : 2 ^ 32 ≤ s.seqno + 1 <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte] at h) <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte]) <;>
    (try simp_all) <;> (try omega))

private theorem step_monotone (s : State) (now : Nat) (m : Ext) :
    (recvExternal s now m).state.pubkey = s.pubkey ∧ (recvExternal s now m).state.subwallet = s.subwallet ∧
    s.seqno ≤ (recvExternal s now m).state.seqno := by
  (by_cases h0 : m.headOk = true <;> by_cases ht : m.tailOk = true <;>
    by_cases h1 : m.validUntil ≤ now <;> by_cases h2 : m.seqno = s.seqno <;>
    by_cases h3 : m.subwallet = s.subwallet <;> cases hs : m.sigOk <;>
    by_cases h5 : 2 ^ 32 ≤ s.seqno + 1 <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte] at h) <;>
    (try simp only [recvExternal, h0, ht, h1, h2, h3, hs, h5, ne_eq, eq_self_iff_true, not_true_eq_false, not_false_eq_true, Bool.true_eq_false, Bool.false_eq_true, ↓reduceIte]) <;>
    (try simp_all) <;> (try omega))

theorem run_monotone (s : State) (evs : List (Nat × Ext)) :
    (run s evs).pubkey = s.pubkey ∧ (run s evs).subwallet = s.subwallet ∧ s.seqno ≤ (run s evs).seqno := by
  induction evs generalizing s with
  | nil => simp [run]
  | cons e es ih =>
    obtain ⟨a, b, c⟩ := ih (recvExternal s e.1 e.2).state
    obtain ⟨k, sw, hs⟩ := step_monotone s e.1 e.2
    simp only [run, List.foldl] at *
    exact ⟨a.trans k, b.trans sw, Nat.le_trans hs c⟩

theorem replay_after_failure (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true)
    (he : (recvExternal s now m).exit ≠ 0) :
    (recvExternal s now m).state = s ∧ recvExternal (recvExternal s now m).state now m = recvExternal s now m := by
  have hs := (s8_reject_unchanged s now m he).1
  exact ⟨hs, by rw [hs]⟩

theorem a1_replay_after_action_failure (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List Send)
    (h : (transact s now m avail sends).2 ≠ 0) :
    (transact s now m avail sends).1.state = s ∧ (transact s now m avail sends).1.accepted = true ∧
    (transact s now m avail sends).1.actions = m.msgs ∧
    transact (transact s now m avail sends).1.state now m avail sends = transact s now m avail sends := by
  unfold transact at *
  by_cases hc : (recvExternal s now m).exit = 0 ∧ (recvExternal s now m).accepted = true
  · rw [ite_eq_left_of_eq_true _ _ (eq_true hc)] at h ⊢
    by_cases ha : actionPhase avail sends = 0
    · rw [ite_eq_left_of_eq_true _ _ (eq_true ha)] at h; exact absurd rfl h
    · rw [ite_eq_right_of_eq_false _ _ (eq_false ha)]
      refine ⟨rfl, hc.2, ?_, ?_⟩
      · exact (s6_sends s now m).1 hc.1 hc.2
      · simp only [ite_eq_left_of_eq_true _ _ (eq_true hc), ite_eq_right_of_eq_false _ _ (eq_false ha)]
  · rw [ite_eq_right_of_eq_false _ _ (eq_false hc)] at h; exact absurd rfl h

theorem a2_ignore_errors (avail : Nat) (sends : List Send) (h : ∀ x ∈ sends, x.mode % 4 / 2 = 1) :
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

theorem a3_success (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List Send)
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


theorem a7_all_fit (avail v f : Nat) : actionPhase avail [⟨128, v, f⟩] = 0 ↔ f ≤ avail := by
  by_cases hc : f ≤ avail <;> simp [actionPhase, perform, hc]

theorem a8_two_separate (avail v f w g : Nat) :
    actionPhase avail [⟨1, v, f⟩, ⟨1, w, g⟩] = 0 ↔ v + f ≤ avail ∧ w + g ≤ avail - v - f := by
  by_cases h1 : v + f ≤ avail <;> by_cases h2 : w + g ≤ avail - v - f <;> simp [actionPhase, perform, h1, h2]

theorem a9_two_plain (avail v f w g : Nat) :
    actionPhase avail [⟨0, v, f⟩, ⟨0, w, g⟩] = 0 ↔ (f ≤ v ∧ v ≤ avail) ∧ (g ≤ w ∧ w ≤ avail - v) := by
  by_cases h1 : f ≤ v ∧ v ≤ avail <;> by_cases h2 : g ≤ w ∧ w ≤ avail - v <;> simp [actionPhase, perform, h1, h2]
  all_goals omega

theorem a10_action_runs (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List Send)
    (h0 : (recvExternal s now m).exit = 0) (ha : (recvExternal s now m).accepted = true) :
    (transact s now m avail sends).2 = actionPhase avail sends := by
  unfold transact
  rw [if_pos ⟨h0, ha⟩]
  split <;> simp_all

end WalletV3
