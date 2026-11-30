import WalletV4R2Spec.Model
import Mutants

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


/-- An external is accepted exactly when every check before the accept passes. -/
theorem v14_accept_iff (s : State) (now : Nat) (m : Ext) :
    (recvExternal s now m).accepted = true ↔
      (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) := by
  sorry

/-- An accepted op-0 external whose arguments parse, with room for the next seqno, completes and sends one
message per reference, in order. -/
theorem v15_sends_op0 (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true)
    (hs : s.seqno + 1 < 2 ^ 32) (ho : m.op = 0) (ha : m.argsOk = true) :
    (recvExternal s now m).exit = 0 ∧ (recvExternal s now m).sends = (List.range m.nsends).map Send.body := by
  sorry

/-- Every internal message is accepted. -/
theorem v16_internal_accepted (s : State) (i : IntMsg) : (recvInternal s i).accepted = true := by
  sorry

/-- A plugin is told it was destructed only when the message may bounce. -/
theorem v17_destructed (s : State) (i : IntMsg) (p : Nat) (h : Send.destructed p ∈ (recvInternal s i).sends) :
    i.bounce = true := by
  sorry

/-- A plugin's own well-formed "dstr" removes it from the plugins. -/
theorem v18_destruct_removes (s : State) (i : IntMsg) (hb : i.bounced = false) (hs : i.short = false) (ho : i.op = 1)
    (hp : i.sender ∈ s.plugins) : i.sender ∉ (recvInternal s i).state.plugins := by
  sorry

/-- A +128 send (all the balance left) fits exactly when the balance covers its forward fee. -/
theorem a7_all_fit (avail v f : Nat) : actionPhase avail [⟨128, v, f⟩] = 0 ↔ f ≤ avail := by
  sorry

/-- Two +1 sends: each must fit, value and fee, in what the one before it left. -/
theorem a8_two_separate (avail v f w g : Nat) :
    actionPhase avail [⟨1, v, f⟩, ⟨1, w, g⟩] = 0 ↔ v + f ≤ avail ∧ w + g ≤ avail - v - f := by
  sorry

/-- Two plain sends: each must carry its fee inside its value and fit in what the one before it left. -/
theorem a9_two_plain (avail v f w g : Nat) :
    actionPhase avail [⟨0, v, f⟩, ⟨0, w, g⟩] = 0 ↔ (f ≤ v ∧ v ≤ avail) ∧ (g ≤ w ∧ w ≤ avail - v) := by
  sorry

/-- A message the compute phase completed and accepted goes through the action phase over its sends. -/
theorem a10_action_runs (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List ASend)
    (h0 : (recvExternal s now m).exit = 0) (ha : (recvExternal s now m).accepted = true) :
    (transact s now m avail sends).2 = actionPhase avail sends := by
  sorry


/-! ## Spec methods (spec-side, proved here)

(a) The hypotheses of each statement hold together on an instance. (b) Each generated mutant (Mutants.lean,
scripts/spec_mutate.py) of `verdict` and `afterCommit` (through `recvExternal`), `bump` (through `afterCommit` and
`recvExternal`), `recvExternal`, `recvInternal`, `perform` (through `actionPhase`) and `transact` is ruled out by one
statement: a kernel-checked counterexample to it with the function replaced by the mutant. v14-v18 and a7-a10 were added
because mutants survived the first statements: a valid external rejected, an op-0 external with good arguments failing,
an internal reported as not accepted, a destructed notice without bounce, a dstr that keeps its sender, and the
action-phase mutants.
-/
theorem v1_auth_sat : ∃ (s : State) (now : Nat) (m : Ext), (recvExternal s now m).accepted = true :=
  ⟨⟨0, 0, 0, []⟩, 0, ⟨true, true, 0, 1, 0, 4, true, 0, 0⟩, by decide⟩
theorem v2_seqno_sat : ∃ (s : State) (now : Nat) (m : Ext), (recvExternal s now m).accepted = true ∧ s.seqno + 1 < 2 ^ 32 :=
  ⟨⟨0, 0, 0, []⟩, 0, ⟨true, true, 0, 1, 0, 4, true, 0, 0⟩, by decide, by decide⟩
theorem v3_no_replay_sat : ∃ (s : State) (now now' : Nat) (m : Ext), (recvExternal s now m).accepted = true ∧ s.seqno + 1 < 2 ^ 32 :=
  ⟨⟨0, 0, 0, []⟩, 0, 0, ⟨true, true, 0, 1, 0, 4, true, 0, 0⟩, by decide, by decide⟩
theorem v4_seqno_limit_sat : ∃ (s : State) (now : Nat) (m : Ext), (recvExternal s now m).accepted = true ∧ s.seqno + 1 = 2 ^ 32 :=
  ⟨⟨2 ^ 32 - 1, 0, 0, []⟩, 0, ⟨true, true, 0, 1, 2 ^ 32 - 1, 4, true, 0, 0⟩, by decide, by decide⟩
theorem v5_reject_unchanged_sat : ∃ (s : State) (now : Nat) (m : Ext), (recvExternal s now m).accepted = false :=
  ⟨⟨0, 0, 0, []⟩, 0, ⟨false, true, 0, 1, 0, 4, true, 0, 0⟩, by decide⟩
theorem v6_failure_after_accept_sat : ∃ (s : State) (now : Nat) (m : Ext), (recvExternal s now m).accepted = true ∧ (recvExternal s now m).exit ≠ 0 :=
  ⟨⟨0, 0, 0, []⟩, 0, ⟨true, true, 0, 1, 0, 256, true, 0, 0⟩, by decide, by decide⟩
theorem v7_plugins_by_op_sat : ∃ (s : State) (now : Nat) (m : Ext), (recvExternal s now m).state.plugins ≠ s.plugins :=
  ⟨⟨0, 0, 0, []⟩, 0, ⟨true, true, 0, 1, 0, 1, true, 5, 0⟩, by decide⟩
theorem v8_install_remove_sat : ∃ (s : State) (now : Nat) (m : Ext), (recvExternal s now m).accepted = true ∧ (recvExternal s now m).exit = 0 :=
  ⟨⟨0, 0, 0, []⟩, 0, ⟨true, true, 0, 1, 0, 4, true, 0, 0⟩, by decide, by decide⟩
theorem v9_internal_inert_sat : ∃ (s : State) (i : IntMsg), i.sender ∉ s.plugins ∨ i.op = 2 ∨ i.bounced = true ∨ i.short = true :=
  ⟨⟨0, 0, 0, []⟩, ⟨false, false, 0, 7, true, false⟩, by decide⟩
theorem v11_funds_sat : ∃ (s : State) (i : IntMsg) (p : Nat), Send.funds p ∈ (recvInternal s i).sends :=
  ⟨⟨0, 0, 0, [7]⟩, ⟨false, false, 0, 7, true, false⟩, 7, by decide⟩
theorem v12_exit_codes_sat : ∃ (s : State) (now : Nat) (m : Ext), m.headOk = true :=
  ⟨⟨0, 0, 0, []⟩, 0, ⟨true, true, 0, 1, 0, 4, true, 0, 0⟩, by decide⟩
theorem v15_sends_op0_sat : ∃ (s : State) (now : Nat) (m : Ext), (recvExternal s now m).accepted = true ∧ s.seqno + 1 < 2 ^ 32 ∧ m.op = 0 ∧ m.argsOk = true :=
  ⟨⟨0, 0, 0, []⟩, 0, ⟨true, true, 0, 1, 0, 0, true, 0, 0⟩, by decide, by decide, by decide, by decide⟩
theorem v17_destructed_sat : ∃ (s : State) (i : IntMsg) (p : Nat), Send.destructed p ∈ (recvInternal s i).sends :=
  ⟨⟨0, 0, 0, [7]⟩, ⟨false, false, 1, 7, true, true⟩, 7, by decide⟩
theorem v18_destruct_removes_sat : ∃ (s : State) (i : IntMsg), i.bounced = false ∧ i.short = false ∧ i.op = 1 ∧ i.sender ∈ s.plugins :=
  ⟨⟨0, 0, 0, [7]⟩, ⟨false, false, 1, 7, true, true⟩, by decide, by decide, by decide, by decide⟩
theorem a1_replay_after_action_failure_sat : ∃ (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List ASend), (transact s now m avail sends).2 ≠ 0 :=
  ⟨⟨0, 0, 0, []⟩, 0, ⟨true, true, 0, 1, 0, 4, true, 0, 0⟩, 0, [⟨0, 1, 0⟩], by decide⟩
theorem a2_ignore_errors_sat : ∃ (avail : Nat) (sends : List ASend), ∀ x ∈ sends, x.mode % 4 / 2 = 1 :=
  ⟨0, [⟨2, 0, 0⟩], by decide⟩
theorem a3_success_sat : ∃ (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List ASend), (transact s now m avail sends).2 = 0 :=
  ⟨⟨0, 0, 0, []⟩, 0, ⟨true, true, 0, 1, 0, 4, true, 0, 0⟩, 0, [], by decide⟩
theorem a6_all_then_plain_sat : ∃ (avail v w f g : Nat), f ≤ avail ∧ 0 < g :=
  ⟨0, 0, 0, 0, 1, by decide, by decide⟩
theorem a10_action_runs_sat : ∃ (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List ASend), (recvExternal s now m).exit = 0 ∧ (recvExternal s now m).accepted = true :=
  ⟨⟨0, 0, 0, []⟩, 0, ⟨true, true, 0, 1, 0, 4, true, 0, 0⟩, 0, [], by decide, by decide⟩

theorem kill_recvExternal_verdict_mut1 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_verdict_mut1 s now m).accepted = true ↔ (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) :=
  fun h => absurd (h ⟨0, 0, 0, []⟩ 0 ⟨true, true, 0, 1, 0, 4, true, 0, 0⟩) (by decide)
theorem kill_recvExternal_verdict_mut2 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_verdict_mut2 s now m).accepted = true ↔ (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) :=
  fun h => absurd (h ⟨0, 0, 0, []⟩ 0 ⟨true, true, 0, 0, 0, 4, true, 0, 0⟩) (by decide)
theorem kill_recvExternal_verdict_mut3 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_verdict_mut3 s now m).accepted = true ↔ (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) :=
  fun h => absurd (h ⟨0, 0, 0, []⟩ 0 ⟨true, true, 0, 1, 0, 4, true, 0, 0⟩) (by decide)
theorem kill_recvExternal_verdict_mut4 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_verdict_mut4 s now m).accepted = true ↔ (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) :=
  fun h => absurd (h ⟨0, 0, 0, []⟩ 0 ⟨true, true, 0, 1, 0, 4, true, 0, 0⟩) (by decide)
theorem kill_recvExternal_verdict_mut5 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_verdict_mut5 s now m).accepted = true ↔ (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) :=
  fun h => absurd (h ⟨0, 0, 0, []⟩ 0 ⟨true, true, 0, 1, 0, 4, true, 0, 0⟩) (by decide)
theorem kill_recvExternal_afterCommit_mut1 : ¬ ∀ (s : State) (now : Nat) (m : Ext), ((recvExternal_afterCommit_mut1 s now m).state.plugins ≠ s.plugins) → (recvExternal_afterCommit_mut1 s now m).exit = 0 ∧ (m.op = 1 ∨ m.op = 2 ∨ m.op = 3) :=
  fun h => absurd (h ⟨0, 0, 0, []⟩ 0 ⟨true, true, 0, 1, 0, 4, true, 0, 0⟩ (by decide)) (by decide)
theorem kill_recvExternal_afterCommit_mut2 : ¬ ∀ (s : State) (now : Nat) (m : Ext), ((recvExternal_afterCommit_mut2 s now m).accepted = true) → (s.seqno + 1 < 2 ^ 32) → (m.op = 0) → (m.argsOk = true) → (recvExternal_afterCommit_mut2 s now m).exit = 0 ∧ (recvExternal_afterCommit_mut2 s now m).sends = (List.range m.nsends).map Send.body :=
  fun h => absurd (h ⟨0, 0, 0, []⟩ 0 ⟨true, true, 0, 1, 0, 0, true, 0, 0⟩ (by decide) (by decide) (by decide) (by decide)) (by decide)
theorem kill_recvExternal_afterCommit_mut3 : ¬ ∀ (s : State) (now : Nat) (m : Ext), ((recvExternal_afterCommit_mut3 s now m).accepted = true) → ((recvExternal_afterCommit_mut3 s now m).exit = 0) → ((m.op = 1 ∨ m.op = 2) → m.plugin ∈ (recvExternal_afterCommit_mut3 s now m).state.plugins) ∧ (m.op = 3 → m.plugin ∉ (recvExternal_afterCommit_mut3 s now m).state.plugins) :=
  fun h => absurd (h ⟨0, 0, 0, [5]⟩ 0 ⟨true, true, 0, 1, 0, 3, true, 5, 0⟩ (by decide) (by decide)) (by decide)
theorem kill_recvExternal_afterCommit_bump_mut1 : ¬ ∀ (s : State) (now : Nat) (m : Ext), ((recvExternal_afterCommit_bump_mut1 s now m).accepted = true) → (s.seqno + 1 < 2 ^ 32) → (recvExternal_afterCommit_bump_mut1 s now m).state.seqno = s.seqno + 1 :=
  fun h => absurd (h ⟨0, 0, 0, []⟩ 0 ⟨true, true, 0, 1, 0, 4, true, 0, 0⟩ (by decide) (by decide)) (by decide)
theorem kill_recvExternal_afterCommit_bump_mut2 : ¬ ∀ (s : State) (now : Nat) (m : Ext), ((recvExternal_afterCommit_bump_mut2 s now m).accepted = true) → (s.seqno + 1 < 2 ^ 32) → (recvExternal_afterCommit_bump_mut2 s now m).state.seqno = s.seqno + 1 :=
  fun h => absurd (h ⟨0, 0, 0, []⟩ 0 ⟨true, true, 0, 1, 0, 4, true, 0, 0⟩ (by decide) (by decide)) (by decide)
theorem kill_recvExternal_mut1 : ¬ ∀ (s : State) (now : Nat) (m : Ext), ((recvExternal_mut1 s now m).accepted = true) → m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true :=
  fun h => absurd (h ⟨0, 0, 0, []⟩ 0 ⟨false, true, 0, 1, 0, 4, true, 0, 0⟩ (by decide)) (by decide)
theorem kill_recvExternal_mut2 : ¬ ∀ (s : State) (now : Nat) (m : Ext), ((recvExternal_mut2 s now m).accepted = true) → (s.seqno + 1 = 2 ^ 32) → recvExternal_mut2 s now m = ⟨5, true, [], s⟩ :=
  fun h => absurd (h ⟨2 ^ 32 - 1, 0, 0, []⟩ 0 ⟨true, true, 0, 1, 2 ^ 32 - 1, 4, true, 0, 0⟩ (by decide) (by decide)) (by decide)
theorem kill_recvExternal_mut3 : ¬ ∀ (s : State) (now : Nat) (m : Ext), ((recvExternal_mut3 s now m).accepted = true) → (s.seqno + 1 = 2 ^ 32) → recvExternal_mut3 s now m = ⟨5, true, [], s⟩ :=
  fun h => absurd (h ⟨2 ^ 32 - 1, 0, 0, []⟩ 0 ⟨true, true, 0, 1, 2 ^ 32 - 1, 4, true, 0, 0⟩ (by decide) (by decide)) (by decide)
theorem kill_recvExternal_mut4 : ¬ ∀ (s : State) (now : Nat) (m : Ext), ((recvExternal_mut4 s now m).accepted = true) → (s.seqno + 1 = 2 ^ 32) → recvExternal_mut4 s now m = ⟨5, true, [], s⟩ :=
  fun h => absurd (h ⟨2 ^ 32 - 1, 0, 0, []⟩ 0 ⟨true, true, 0, 1, 2 ^ 32 - 1, 4, true, 0, 0⟩ (by decide) (by decide)) (by decide)
theorem kill_recvExternal_mut5 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_mut5 s now m).accepted = true ↔ (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) :=
  fun h => absurd (h ⟨0, 0, 0, []⟩ 0 ⟨true, true, 0, 1, 0, 4, true, 0, 0⟩) (by decide)
theorem kill_recvExternal_mut6 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_mut6 s now m).accepted = true ↔ (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) :=
  fun h => absurd (h ⟨2 ^ 32 - 1, 0, 0, []⟩ 0 ⟨true, true, 0, 1, 2 ^ 32 - 1, 4, true, 0, 0⟩) (by decide)
theorem kill_recvInternal_mut1 : ¬ ∀ (s : State) (i : IntMsg), (i.sender ∉ s.plugins ∨ i.op = 2 ∨ i.bounced = true ∨ i.short = true) → recvInternal_mut1 s i = ⟨0, true, [], s⟩ :=
  fun h => absurd (h ⟨0, 0, 0, [7]⟩ ⟨true, false, 0, 7, true, false⟩ (by decide)) (by decide)
theorem kill_recvInternal_mut2 : ¬ ∀ (s : State) (i : IntMsg), (i.sender ∉ s.plugins ∨ i.op = 2 ∨ i.bounced = true ∨ i.short = true) → recvInternal_mut2 s i = ⟨0, true, [], s⟩ :=
  fun h => absurd (h ⟨0, 0, 0, [7]⟩ ⟨false, true, 0, 7, true, false⟩ (by decide)) (by decide)
theorem kill_recvInternal_mut3 : ¬ ∀ (s : State) (i : IntMsg), (i.sender ∉ s.plugins ∨ i.op = 2 ∨ i.bounced = true ∨ i.short = true) → recvInternal_mut3 s i = ⟨0, true, [], s⟩ :=
  fun h => absurd (h ⟨0, 0, 0, [7]⟩ ⟨false, false, 2, 7, true, false⟩ (by decide)) (by decide)
theorem kill_recvInternal_mut4 : ¬ ∀ (s : State) (i : IntMsg) (p : Nat), (Send.funds p ∈ (recvInternal_mut4 s i).sends) → p = i.sender ∧ i.sender ∈ s.plugins ∧ i.op = 0 ∧ i.enough = true :=
  fun h => absurd (h ⟨0, 0, 0, [7]⟩ ⟨false, false, 0, 7, false, false⟩ 7 (by decide)) (by decide)
theorem kill_recvInternal_mut5 : ¬ ∀ (s : State) (i : IntMsg), (recvInternal_mut5 s i).accepted = true :=
  fun h => absurd (h ⟨0, 0, 0, [7]⟩ ⟨false, false, 0, 7, true, false⟩) (by decide)
theorem kill_recvInternal_mut6 : ¬ ∀ (s : State) (i : IntMsg), (recvInternal_mut6 s i).accepted = true :=
  fun h => absurd (h ⟨0, 0, 0, [7]⟩ ⟨false, false, 0, 7, false, false⟩) (by decide)
theorem kill_recvInternal_mut7 : ¬ ∀ (s : State) (i : IntMsg), (recvInternal_mut7 s i).accepted = true :=
  fun h => absurd (h ⟨0, 0, 0, [7]⟩ ⟨false, false, 1, 7, true, false⟩) (by decide)
theorem kill_recvInternal_mut8 : ¬ ∀ (s : State) (i : IntMsg) (p : Nat), (Send.destructed p ∈ (recvInternal_mut8 s i).sends) → i.bounce = true :=
  fun h => absurd (h ⟨0, 0, 0, [7]⟩ ⟨false, false, 1, 7, true, false⟩ 7 (by decide)) (by decide)
theorem kill_recvInternal_mut9 : ¬ ∀ (s : State) (i : IntMsg), (i.bounced = false) → (i.short = false) → (i.op = 1) → (i.sender ∈ s.plugins) → i.sender ∉ (recvInternal_mut9 s i).state.plugins :=
  fun h => absurd (h ⟨0, 0, 0, [7]⟩ ⟨false, false, 1, 7, true, true⟩ (by decide) (by decide) (by decide) (by decide)) (by decide)
theorem kill_actionPhase_perform_mut1 : ¬ ∀ (avail v f : Nat), actionPhase_perform_mut1 avail [⟨128, v, f⟩] = 0 ↔ f ≤ avail :=
  fun h => absurd (h 1 0 1) (by decide)
theorem kill_actionPhase_perform_mut2 : ¬ ∀ (avail v f : Nat), actionPhase_perform_mut2 avail [⟨1, v, f⟩] = 0 ↔ v + f ≤ avail :=
  fun h => absurd (h 1 1 1) (by decide)
theorem kill_actionPhase_perform_mut3 : ¬ ∀ (avail v f : Nat), actionPhase_perform_mut3 avail [⟨1, v, f⟩] = 0 ↔ v + f ≤ avail :=
  fun h => absurd (h 2 1 1) (by decide)
theorem kill_actionPhase_perform_mut4 : ¬ ∀ (avail v f w g : Nat), actionPhase_perform_mut4 avail [⟨1, v, f⟩, ⟨1, w, g⟩] = 0 ↔ v + f ≤ avail ∧ w + g ≤ avail - v - f :=
  fun h => absurd (h 2 1 1 1 1) (by decide)
theorem kill_actionPhase_perform_mut5 : ¬ ∀ (avail v f w g : Nat), actionPhase_perform_mut5 avail [⟨1, v, f⟩, ⟨1, w, g⟩] = 0 ↔ v + f ≤ avail ∧ w + g ≤ avail - v - f :=
  fun h => absurd (h 2 1 1 1 1) (by decide)
theorem kill_actionPhase_perform_mut6 : ¬ ∀ (avail v f : Nat), actionPhase_perform_mut6 avail [⟨0, v, f⟩] = 0 ↔ f ≤ v ∧ v ≤ avail :=
  fun h => absurd (h 1 1 1) (by decide)
theorem kill_actionPhase_perform_mut7 : ¬ ∀ (avail v f : Nat), actionPhase_perform_mut7 avail [⟨0, v, f⟩] = 0 ↔ f ≤ v ∧ v ≤ avail :=
  fun h => absurd (h 1 1 0) (by decide)
theorem kill_actionPhase_perform_mut8 : ¬ ∀ (avail v f w g : Nat), actionPhase_perform_mut8 avail [⟨0, v, f⟩, ⟨0, w, g⟩] = 0 ↔ (f ≤ v ∧ v ≤ avail) ∧ (g ≤ w ∧ w ≤ avail - v) :=
  fun h => absurd (h 1 1 0 1 0) (by decide)
theorem kill_transact_mut1 : ¬ ∀ (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List ASend), ((recvExternal s now m).exit = 0) → ((recvExternal s now m).accepted = true) → (transact_mut1 s now m avail sends).2 = actionPhase avail sends :=
  fun h => absurd (h ⟨0, 0, 0, []⟩ 0 ⟨true, true, 0, 1, 0, 4, true, 0, 0⟩ 0 [⟨0, 1, 0⟩] (by decide) (by decide)) (by decide)

end WalletV4
