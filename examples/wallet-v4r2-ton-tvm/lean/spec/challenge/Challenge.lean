import WalletV4R2Spec.Model

/-! # Challenge: wallet v4 r2 statements (holes discharged in spec/solution). -/

namespace WalletV4

/-- V1: an accepted external passed every check before the accept. -/
theorem v1_auth (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true) :
    m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true := by
  sorry

/-- V2: an accepted external increments the seqno (when it fits), whatever its op does after the commit. -/
theorem v2_seqno (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true)
    (hs : s.seqno + 1 < 2 ^ 32) : (recvExternal s now m).state.seqno = s.seqno + 1 := by
  sorry

/-- V3 no replay: an accepted external is refused from the state it leaves, at any later time. -/
theorem v3_no_replay (s : State) (now now' : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true)
    (hs : s.seqno + 1 < 2 ^ 32) : (recvExternal (recvExternal s now m).state now' m).accepted = false := by
  sorry

/-- V4 the seqno limit: at seqno 2^32 - 1 an external that passes the checks is accepted with exit 5 and
changes nothing (so it can be accepted again). -/
theorem v4_seqno_limit (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true)
    (hs : s.seqno + 1 = 2 ^ 32) : recvExternal s now m = ⟨5, true, [], s⟩ := by
  sorry

/-- V5 a refused external changes nothing and sends nothing. -/
theorem v5_reject_unchanged (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = false) :
    (recvExternal s now m).state = s ∧ (recvExternal s now m).sends = [] := by
  sorry

/-- V6 a failure after the accept sends nothing and keeps at most the increment. -/
theorem v6_failure_after_accept (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true)
    (he : (recvExternal s now m).exit ≠ 0) :
    (recvExternal s now m).sends = [] ∧
    (recvExternal s now m).state.plugins = s.plugins ∧ (recvExternal s now m).state.subwallet = s.subwallet ∧
    (recvExternal s now m).state.key = s.key := by
  sorry

/-- V7 an external changes the plugin set only by op 1, 2 or 3, completing with exit 0. -/
theorem v7_plugins_by_op (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).state.plugins ≠ s.plugins) :
    (recvExternal s now m).exit = 0 ∧ (m.op = 1 ∨ m.op = 2 ∨ m.op = 3) := by
  sorry

/-- V8 install and remove: after op 1 or 2 completes the plugin is recorded; after op 3, it is not. -/
theorem v8_install_remove (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true)
    (he : (recvExternal s now m).exit = 0) :
    ((m.op = 1 ∨ m.op = 2) → m.plugin ∈ (recvExternal s now m).state.plugins) ∧
    (m.op = 3 → m.plugin ∉ (recvExternal s now m).state.plugins) := by
  sorry

/-- V9 an internal that is bounced, too short, of another op, or not from a recorded plugin does nothing. -/
theorem v9_internal_inert (s : State) (i : IntMsg)
    (h : i.sender ∉ s.plugins ∨ i.op = 2 ∨ i.bounced = true ∨ i.short = true) :
    recvInternal s i = ⟨0, true, [], s⟩ := by
  sorry

/-- V10 an internal never changes the seqno, the subwallet id or the key, and never adds a plugin. -/
theorem v10_internal_state (s : State) (i : IntMsg) :
    (recvInternal s i).state.seqno = s.seqno ∧ (recvInternal s i).state.subwallet = s.subwallet ∧
    (recvInternal s i).state.key = s.key ∧ ∀ p ∈ (recvInternal s i).state.plugins, p ∈ s.plugins := by
  sorry

/-- V11 funds are sent only to a recorded plugin that asked for them and whose request the balance covers. -/
theorem v11_funds (s : State) (i : IntMsg) (p : Nat) (h : Send.funds p ∈ (recvInternal s i).sends) :
    p = i.sender ∧ i.sender ∈ s.plugins ∧ i.op = 0 ∧ i.enough = true := by
  sorry

/-- V12 the exit code of each check, in order (for a body with its head). -/
theorem v12_exit_codes (s : State) (now : Nat) (m : Ext) (hh : m.headOk = true) :
    (m.validUntil ≤ now → (recvExternal s now m).exit = 36) ∧
    (now < m.validUntil → m.seqno ≠ s.seqno → (recvExternal s now m).exit = 33) ∧
    (now < m.validUntil → m.seqno = s.seqno → m.subwallet ≠ s.subwallet → (recvExternal s now m).exit = 34) ∧
    (now < m.validUntil → m.seqno = s.seqno → m.subwallet = s.subwallet → m.sigOk = false →
      (recvExternal s now m).exit = 35) := by
  sorry

/-- V13 no sequence of externals and internals changes the subwallet id or the key. -/
theorem v13_run_fixed (s : State) (evs : List Ev) : (run s evs).subwallet = s.subwallet ∧ (run s evs).key = s.key := by
  sorry

/-! ### The action phase (`transact`, Model.lean) -/

/-- A1 replay after an action-phase failure: when the compute phase completes but the action phase fails,
the persistent data is unchanged (the committed seqno too), the message was accepted and emitted its list, and the same message from
that state has the same outcome, so it can be sent again (paying gas each time: not modelled). -/
theorem a1_replay_after_action_failure (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List ASend)
    (h : (transact s now m avail sends).2 ≠ 0) :
    (transact s now m avail sends).1.state = s ∧ (transact s now m avail sends).1.accepted = true ∧
    (transact s now m avail sends).1.sends = (recvExternal s now m).sends ∧
    transact (transact s now m avail sends).1.state now m avail sends = transact s now m avail sends := by
  sorry

/-- A2 ignore errors: an action phase whose every send carries +2 never fails. -/
theorem a2_ignore_errors (avail : Nat) (sends : List ASend) (h : ∀ x ∈ sends, x.mode % 4 / 2 = 1) :
    actionPhase avail sends = 0 := by
  sorry

/-- A3 when the action phase succeeds, the transaction is the compute phase's outcome: V1-V13 apply. -/
theorem a3_success (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List ASend)
    (h : (transact s now m avail sends).2 = 0) : (transact s now m avail sends).1 = recvExternal s now m := by
  sorry

/-- A4 one plain send fits exactly when its fee fits inside its value and its value fits the balance. -/
theorem a4_plain_fit (avail v f : Nat) : actionPhase avail [⟨0, v, f⟩] = 0 ↔ f ≤ v ∧ v ≤ avail := by
  sorry

/-- A5 with +1 (pay fees separately) one send fits exactly when value + fee fits the balance. -/
theorem a5_separate_fees (avail v f : Nat) : actionPhase avail [⟨1, v, f⟩] = 0 ↔ v + f ≤ avail := by
  sorry

/-- A6 all the balance (+128), then any plain send with a fee: the action phase fails (37). -/
theorem a6_all_then_plain (avail v w f g : Nat) (hf : f ≤ avail) (hg : 0 < g) :
    actionPhase avail [⟨128, v, f⟩, ⟨0, w, g⟩] = 37 := by
  sorry

end WalletV4
