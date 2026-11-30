import WalletV3Spec.Model
import Mutants

/-!
# Challenge: theorem statements only (S1–S8 for wallet v3 r2)

Every theorem here is a hole (`sorry`) that `spec/solution/` must discharge under the same name
and the same statement.
-/

namespace WalletV3

/-- S1 authorisation: an external message is accepted only if its signature verifies against the
stored public key. -/
theorem s1_auth (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true) :
    m.sigOk = true := by
  sorry

/-- S2 seqno: an accepted message that completes carries the stored seqno and leaves seqno + 1; a
message with any other seqno (a replay included) is not accepted.

Scope: the action phase is assumed to succeed (outbound messages carry 0.01 TON from a funded account;
send modes above 3 always carry +2, ignore errors); balance, fees and gas are not modelled. -/
theorem s2_seqno (s : State) (now : Nat) (m : Ext) :
    ((recvExternal s now m).exit = 0 → (recvExternal s now m).accepted = true →
        m.seqno = s.seqno ∧ (recvExternal s now m).state.seqno = s.seqno + 1) ∧
    (m.seqno ≠ s.seqno → (recvExternal s now m).accepted = false) := by
  sorry

/-- S3 gas after checks: the wallet accepts (buys gas) exactly when the body's head parsed and every
check passed. -/
theorem s3_accept_iff (s : State) (now : Nat) (m : Ext) :
    (recvExternal s now m).accepted = true ↔
      (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) := by
  sorry

/-- S4 subwallet: a message for another subwallet is not accepted. -/
theorem s4_subwallet (s : State) (now : Nat) (m : Ext) (h : m.subwallet ≠ s.subwallet) :
    (recvExternal s now m).accepted = false := by
  sorry

/-- S5 expiry: a well-formed message whose expiry is not after now is refused with exit code 35. -/
theorem s5_expiry (s : State) (now : Nat) (m : Ext) (hh : m.headOk = true) (h : m.validUntil ≤ now) :
    (recvExternal s now m).accepted = false ∧ (recvExternal s now m).exit = 35 := by
  sorry

/-- S6 send modes: a message that completes emits exactly its outbound messages, in order, each
with its mode; any other outcome emits nothing. -/
theorem s6_sends (s : State) (now : Nat) (m : Ext) :
    ((recvExternal s now m).exit = 0 → (recvExternal s now m).accepted = true →
        (recvExternal s now m).actions = m.msgs) ∧
    ((recvExternal s now m).exit ≠ 0 → (recvExternal s now m).actions = []) := by
  sorry

/-- The oracle's two-case report is exact: the actions are the message's list or nothing. -/
theorem emits_all_or_nothing (s : State) (now : Nat) (m : Ext) :
    (recvExternal s now m).actions = m.msgs ∨ (recvExternal s now m).actions = [] := by
  sorry

/-- S7 get-methods: after any message the getters return the stored values; the public key and the
subwallet id never change. -/
theorem s7_getters (s : State) (now : Nat) (m : Ext) :
    getPublicKey (recvExternal s now m).state = s.pubkey ∧
    (recvExternal s now m).state.subwallet = s.subwallet ∧
    getSeqno (recvExternal s now m).state = (recvExternal s now m).state.seqno := by
  sorry

/-- S8 no state change on reject: a message that is not accepted, or accepted but failing, leaves
the persistent data unchanged and emits nothing.

Scope: the action phase is assumed to succeed (outbound messages carry 0.01 TON from a funded account;
send modes above 3 always carry +2, ignore errors); balance, fees and gas are not modelled. -/
theorem s8_reject_unchanged (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).exit ≠ 0) :
    (recvExternal s now m).state = s ∧ (recvExternal s now m).actions = [] := by
  sorry

/-- The exact exit code of each refusal, in the order the wallet checks. -/
theorem exit_codes (s : State) (now : Nat) (m : Ext) (hh : m.headOk = true) :
    (now < m.validUntil → m.seqno ≠ s.seqno → (recvExternal s now m).exit = 33) ∧
    (now < m.validUntil → m.seqno = s.seqno → m.subwallet ≠ s.subwallet → (recvExternal s now m).exit = 34) ∧
    (now < m.validUntil → m.seqno = s.seqno → m.subwallet = s.subwallet → m.sigOk = false →
        (recvExternal s now m).exit = 35) := by
  sorry

/-- S9 malformed bodies: a body whose head does not parse is refused with exit 9 before any check;
one whose tail is malformed, after every check passed, is accepted and fails with exit 9, emitting
and storing nothing. -/
theorem s9_malformed (s : State) (now : Nat) (m : Ext) :
    (m.headOk = false → (recvExternal s now m).accepted = false ∧ (recvExternal s now m).exit = 9) ∧
    (m.headOk = true → now < m.validUntil → m.seqno = s.seqno → m.subwallet = s.subwallet → m.sigOk = true →
        m.tailOk = false →
        (recvExternal s now m).accepted = true ∧ (recvExternal s now m).exit = 9 ∧
        (recvExternal s now m).actions = [] ∧ (recvExternal s now m).state = s) := by
  sorry

/-- An internal message changes nothing and emits nothing. -/
theorem internal_inert (s : State) : (recvInternal s).state = s ∧ (recvInternal s).actions = [] := by
  sorry

/-- An internal message (a top-up; the body is not read) is accepted: exit code 0. -/
theorem internal_accepted (s : State) : (recvInternal s).exit = 0 ∧ (recvInternal s).accepted = true := by
  sorry

/-- The 32-bit seqno never wraps: a stored seqno below 2^32 stays below 2^32. -/
theorem seqno_fits (s : State) (now : Nat) (m : Ext) (h : s.seqno < 2 ^ 32) :
    (recvExternal s now m).state.seqno < 2 ^ 32 := by
  sorry

/-- No sequence of messages, of any length, changes the public key or the subwallet id, or moves the
seqno backwards.

Scope: the action phase is assumed to succeed (outbound messages carry 0.01 TON from a funded account;
send modes above 3 always carry +2, ignore errors); balance, fees and gas are not modelled. -/
theorem run_monotone (s : State) (evs : List (Nat × Ext)) :
    (run s evs).pubkey = s.pubkey ∧ (run s evs).subwallet = s.subwallet ∧ s.seqno ≤ (run s evs).seqno := by
  sorry

/-- Accepted at most once only when it completes: an accepted external that then fails (exit ≠ 0: the
seqno at 2^32 − 1, or a malformed tail) leaves the persistent data as it was, so the same signed
message is accepted again from that state (and pays for gas again: balance and gas are not modelled). -/
theorem replay_after_failure (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true)
    (he : (recvExternal s now m).exit ≠ 0) :
    (recvExternal s now m).state = s ∧ recvExternal (recvExternal s now m).state now m = recvExternal s now m := by
  sorry

/-! ### The action phase (`transact`, Model.lean) -/

/-- A1 replay after an action-phase failure: when the compute phase completes but the action phase fails,
the persistent data is unchanged, the message was accepted and emitted its list, and the same message from
that state has the same outcome, so it can be sent again (paying gas each time: not modelled). -/
theorem a1_replay_after_action_failure (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List Send)
    (h : (transact s now m avail sends).2 ≠ 0) :
    (transact s now m avail sends).1.state = s ∧ (transact s now m avail sends).1.accepted = true ∧
    (transact s now m avail sends).1.actions = m.msgs ∧
    transact (transact s now m avail sends).1.state now m avail sends = transact s now m avail sends := by
  sorry

/-- A2 ignore errors: an action phase whose every send carries +2 never fails. -/
theorem a2_ignore_errors (avail : Nat) (sends : List Send) (h : ∀ x ∈ sends, x.mode % 4 / 2 = 1) :
    actionPhase avail sends = 0 := by
  sorry

/-- A3 when the action phase succeeds, the transaction is the compute phase's outcome: S1-S9 apply. -/
theorem a3_success (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List Send)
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
theorem a10_action_runs (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List Send)
    (h0 : (recvExternal s now m).exit = 0) (ha : (recvExternal s now m).accepted = true) :
    (transact s now m avail sends).2 = actionPhase avail sends := by
  sorry

/-! ## Spec methods (spec-side, proved here)

(a) The hypotheses of each statement hold together on an instance. (b) Each generated mutant (Mutants.lean,
scripts/spec_mutate.py) of `recvExternal`, `perform` (through `actionPhase`) and `transact` is ruled out by one
statement: a kernel-checked counterexample to it with the function replaced by the mutant. a7–a10 were added
because the action-phase mutants of a +128 send's fit, the balance left after a send, and a compute phase that
skips the action phase survived the first statements.
-/

theorem s1_auth_sat : ∃ (s : State) (now : Nat) (m : Ext), (recvExternal s now m).accepted = true :=
  ⟨⟨0, 0, 0⟩, 0, ⟨true, true, true, 0, 1, 0, []⟩, by decide⟩
theorem s4_subwallet_sat : ∃ (s : State) (now : Nat) (m : Ext), m.subwallet ≠ s.subwallet :=
  ⟨⟨0, 0, 0⟩, 0, ⟨true, true, true, 1, 1, 0, []⟩, by decide⟩
theorem s5_expiry_sat : ∃ (s : State) (now : Nat) (m : Ext), m.headOk = true ∧ m.validUntil ≤ now :=
  ⟨⟨0, 0, 0⟩, 0, ⟨true, true, true, 0, 0, 0, []⟩, by decide, by decide⟩
theorem s8_reject_unchanged_sat : ∃ (s : State) (now : Nat) (m : Ext), (recvExternal s now m).exit ≠ 0 :=
  ⟨⟨0, 0, 0⟩, 0, ⟨false, true, true, 0, 1, 0, []⟩, by decide⟩
theorem exit_codes_sat : ∃ (s : State) (now : Nat) (m : Ext), m.headOk = true :=
  ⟨⟨0, 0, 0⟩, 0, ⟨true, true, true, 0, 1, 0, []⟩, by decide⟩
theorem seqno_fits_sat : ∃ (s : State) (now : Nat) (m : Ext), s.seqno < 2 ^ 32 :=
  ⟨⟨0, 0, 0⟩, 0, ⟨true, true, true, 0, 1, 0, []⟩, by decide⟩
theorem replay_after_failure_sat : ∃ (s : State) (now : Nat) (m : Ext),
    (recvExternal s now m).accepted = true ∧ (recvExternal s now m).exit ≠ 0 :=
  ⟨⟨0, 0, 0⟩, 0, ⟨true, false, true, 0, 1, 0, []⟩, by decide, by decide⟩
theorem a1_replay_after_action_failure_sat : ∃ (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List Send),
    (transact s now m avail sends).2 ≠ 0 :=
  ⟨⟨0, 0, 0⟩, 0, ⟨true, true, true, 0, 1, 0, []⟩, 0, [⟨0, 1, 0⟩], by decide⟩
theorem a2_ignore_errors_sat : ∃ (avail : Nat) (sends : List Send), ∀ x ∈ sends, x.mode % 4 / 2 = 1 :=
  ⟨0, [⟨2, 0, 0⟩], by decide⟩
theorem a3_success_sat : ∃ (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List Send),
    (transact s now m avail sends).2 = 0 :=
  ⟨⟨0, 0, 0⟩, 0, ⟨true, true, true, 0, 1, 0, []⟩, 0, [], by decide⟩
theorem a6_all_then_plain_sat : ∃ (avail v w f g : Nat), f ≤ avail ∧ 0 < g := ⟨0, 0, 0, 0, 1, by decide, by decide⟩
theorem a10_action_runs_sat : ∃ (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List Send),
    (recvExternal s now m).exit = 0 ∧ (recvExternal s now m).accepted = true :=
  ⟨⟨0, 0, 0⟩, 0, ⟨true, true, true, 0, 1, 0, []⟩, 0, [], by decide, by decide⟩

theorem kill_recvExternal_mut1 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_mut1 s now m).accepted = true ↔ (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) :=
  fun h => absurd (h ⟨0, 0, 0⟩ 0 ⟨true, true, true, 0, 1, 0, []⟩) (by decide)
theorem kill_recvExternal_mut2 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_mut2 s now m).accepted = true ↔ (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) :=
  fun h => absurd (h ⟨0, 0, 0⟩ 0 ⟨false, true, true, 0, 1, 0, []⟩) (by decide)
theorem kill_recvExternal_mut3 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_mut3 s now m).accepted = true ↔ (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) :=
  fun h => absurd (h ⟨0, 0, 0⟩ 0 ⟨true, true, true, 0, 0, 0, []⟩) (by decide)
theorem kill_recvExternal_mut4 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_mut4 s now m).accepted = true ↔ (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) :=
  fun h => absurd (h ⟨0, 0, 0⟩ 0 ⟨true, true, true, 0, 0, 0, []⟩) (by decide)
theorem kill_recvExternal_mut5 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_mut5 s now m).accepted = true ↔ (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) :=
  fun h => absurd (h ⟨0, 0, 0⟩ 0 ⟨true, true, true, 0, 1, 0, []⟩) (by decide)
theorem kill_recvExternal_mut6 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_mut6 s now m).accepted = true ↔ (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) :=
  fun h => absurd (h ⟨0, 0, 0⟩ 0 ⟨true, true, true, 0, 1, 1, []⟩) (by decide)
theorem kill_recvExternal_mut7 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_mut7 s now m).accepted = true ↔ (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) :=
  fun h => absurd (h ⟨0, 0, 0⟩ 0 ⟨true, true, true, 0, 1, 0, []⟩) (by decide)
theorem kill_recvExternal_mut8 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_mut8 s now m).accepted = true ↔ (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) :=
  fun h => absurd (h ⟨0, 0, 0⟩ 0 ⟨true, true, true, 1, 1, 0, []⟩) (by decide)
theorem kill_recvExternal_mut9 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_mut9 s now m).accepted = true ↔ (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) :=
  fun h => absurd (h ⟨0, 0, 0⟩ 0 ⟨true, true, true, 0, 1, 0, []⟩) (by decide)
theorem kill_recvExternal_mut10 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_mut10 s now m).accepted = true ↔ (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) :=
  fun h => absurd (h ⟨0, 0, 0⟩ 0 ⟨true, true, false, 0, 1, 0, []⟩) (by decide)
theorem kill_recvExternal_mut11 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (m.headOk = false → (recvExternal_mut11 s now m).accepted = false ∧ (recvExternal_mut11 s now m).exit = 9) ∧ (m.headOk = true → now < m.validUntil → m.seqno = s.seqno → m.subwallet = s.subwallet → m.sigOk = true → m.tailOk = false → (recvExternal_mut11 s now m).accepted = true ∧ (recvExternal_mut11 s now m).exit = 9 ∧ (recvExternal_mut11 s now m).actions = [] ∧ (recvExternal_mut11 s now m).state = s) :=
  fun h => absurd (h ⟨0, 0, 0⟩ 0 ⟨true, false, true, 0, 1, 0, []⟩) (by decide)
theorem kill_recvExternal_mut12 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (m.headOk = false → (recvExternal_mut12 s now m).accepted = false ∧ (recvExternal_mut12 s now m).exit = 9) ∧ (m.headOk = true → now < m.validUntil → m.seqno = s.seqno → m.subwallet = s.subwallet → m.sigOk = true → m.tailOk = false → (recvExternal_mut12 s now m).accepted = true ∧ (recvExternal_mut12 s now m).exit = 9 ∧ (recvExternal_mut12 s now m).actions = [] ∧ (recvExternal_mut12 s now m).state = s) :=
  fun h => absurd (h ⟨0, 0, 0⟩ 0 ⟨true, false, true, 0, 1, 0, []⟩) (by decide)
theorem kill_recvExternal_mut13 : ¬ ∀ (s : State) (now : Nat) (m : Ext), s.seqno < 2 ^ 32 → (recvExternal_mut13 s now m).state.seqno < 2 ^ 32 :=
  fun h => absurd (h ⟨2 ^ 32 - 1, 0, 0⟩ 0 ⟨true, true, true, 0, 1, 2 ^ 32 - 1, []⟩ (by decide)) (by decide)
theorem kill_recvExternal_mut14 : ¬ ∀ (s : State) (now : Nat) (m : Ext), s.seqno < 2 ^ 32 → (recvExternal_mut14 s now m).state.seqno < 2 ^ 32 :=
  fun h => absurd (h ⟨2 ^ 32 - 1, 0, 0⟩ 0 ⟨true, true, true, 0, 1, 2 ^ 32 - 1, []⟩ (by decide)) (by decide)
theorem kill_recvExternal_mut15 : ¬ ∀ (s : State) (now : Nat) (m : Ext), s.seqno < 2 ^ 32 → (recvExternal_mut15 s now m).state.seqno < 2 ^ 32 :=
  fun h => absurd (h ⟨2 ^ 32 - 1, 0, 0⟩ 0 ⟨true, true, true, 0, 1, 2 ^ 32 - 1, []⟩ (by decide)) (by decide)
theorem kill_recvExternal_mut16 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_mut16 s now m).accepted = true ↔ (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) :=
  fun h => absurd (h ⟨2 ^ 32 - 1, 0, 0⟩ 0 ⟨true, true, true, 0, 1, 2 ^ 32 - 1, []⟩) (by decide)
theorem kill_recvExternal_mut17 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_mut17 s now m).accepted = true ↔ (m.headOk = true ∧ now < m.validUntil ∧ m.seqno = s.seqno ∧ m.subwallet = s.subwallet ∧ m.sigOk = true) :=
  fun h => absurd (h ⟨0, 0, 0⟩ 0 ⟨true, true, true, 0, 1, 0, []⟩) (by decide)
theorem kill_recvExternal_mut18 : ¬ ∀ (s : State) (now : Nat) (m : Ext), ((recvExternal_mut18 s now m).exit = 0 → (recvExternal_mut18 s now m).accepted = true → m.seqno = s.seqno ∧ (recvExternal_mut18 s now m).state.seqno = s.seqno + 1) ∧ (m.seqno ≠ s.seqno → (recvExternal_mut18 s now m).accepted = false) :=
  fun h => absurd (h ⟨0, 0, 0⟩ 0 ⟨true, true, true, 0, 1, 0, []⟩) (by decide)
theorem kill_recvExternal_mut19 : ¬ ∀ (s : State) (now : Nat) (m : Ext), ((recvExternal_mut19 s now m).exit = 0 → (recvExternal_mut19 s now m).accepted = true → m.seqno = s.seqno ∧ (recvExternal_mut19 s now m).state.seqno = s.seqno + 1) ∧ (m.seqno ≠ s.seqno → (recvExternal_mut19 s now m).accepted = false) :=
  fun h => absurd (h ⟨0, 0, 0⟩ 0 ⟨true, true, true, 0, 1, 0, []⟩) (by decide)
theorem kill_perform_mut1 : ¬ ∀ (avail v f : Nat), actionPhase_perform_mut1 avail [⟨128, v, f⟩] = 0 ↔ f ≤ avail :=
  fun h => absurd (h 1 0 1) (by decide)
theorem kill_perform_mut2 : ¬ ∀ (avail v f : Nat), actionPhase_perform_mut2 avail [⟨1, v, f⟩] = 0 ↔ v + f ≤ avail :=
  fun h => absurd (h 1 1 1) (by decide)
theorem kill_perform_mut3 : ¬ ∀ (avail v f : Nat), actionPhase_perform_mut3 avail [⟨1, v, f⟩] = 0 ↔ v + f ≤ avail :=
  fun h => absurd (h 2 1 1) (by decide)
theorem kill_perform_mut4 : ¬ ∀ (avail v f w g : Nat), actionPhase_perform_mut4 avail [⟨1, v, f⟩, ⟨1, w, g⟩] = 0 ↔ v + f ≤ avail ∧ w + g ≤ avail - v - f :=
  fun h => absurd (h 2 1 1 1 1) (by decide)
theorem kill_perform_mut5 : ¬ ∀ (avail v f w g : Nat), actionPhase_perform_mut5 avail [⟨1, v, f⟩, ⟨1, w, g⟩] = 0 ↔ v + f ≤ avail ∧ w + g ≤ avail - v - f :=
  fun h => absurd (h 2 1 1 1 1) (by decide)
theorem kill_perform_mut6 : ¬ ∀ (avail v f : Nat), actionPhase_perform_mut6 avail [⟨0, v, f⟩] = 0 ↔ f ≤ v ∧ v ≤ avail :=
  fun h => absurd (h 1 1 1) (by decide)
theorem kill_perform_mut7 : ¬ ∀ (avail v f : Nat), actionPhase_perform_mut7 avail [⟨0, v, f⟩] = 0 ↔ f ≤ v ∧ v ≤ avail :=
  fun h => absurd (h 1 1 0) (by decide)
theorem kill_perform_mut8 : ¬ ∀ (avail v f w g : Nat), actionPhase_perform_mut8 avail [⟨0, v, f⟩, ⟨0, w, g⟩] = 0 ↔ (f ≤ v ∧ v ≤ avail) ∧ (g ≤ w ∧ w ≤ avail - v) :=
  fun h => absurd (h 1 1 0 1 0) (by decide)
theorem kill_transact_mut1 : ¬ ∀ (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List Send), (recvExternal s now m).exit = 0 → (recvExternal s now m).accepted = true → (transact_mut1 s now m avail sends).2 = actionPhase avail sends :=
  fun h => absurd (h ⟨0, 0, 0⟩ 0 ⟨true, true, true, 0, 1, 0, []⟩ 0 [⟨0, 1, 0⟩] (by decide) (by decide)) (by decide)

theorem kill_recvInternal_mut1 : ¬ ∀ (s : State), (recvInternal_mut1 s).exit = 0 ∧ (recvInternal_mut1 s).accepted = true :=
  fun h => absurd (h ⟨0, 0, 0⟩) (by decide)

end WalletV3
