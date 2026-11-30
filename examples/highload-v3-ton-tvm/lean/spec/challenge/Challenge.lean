import HighloadV3Spec.Model
import Mutants

/-! # Challenge: highload wallet v3 statements (holes discharged in spec/solution). -/

namespace HighloadV3

/-- H1: an external is accepted only with a valid signature. -/
theorem h1_auth (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true) :
    m.sigOk = true := by
  sorry

/-- H2 no replay: a query already recorded (after the clean-up) is never accepted. -/
theorem h2_no_replay (s : State) (now : Nat) (m : Ext)
    (h : (m.shift, m.bit) ∈ (clean s now).old ∨ (m.shift, m.bit) ∈ (clean s now).queries) :
    (recvExternal s now m).accepted = false := by
  sorry

/-- H3 the query is recorded: every accepted external, even one whose message is then refused (37),
leaves its query in `queries`. -/
theorem h3_recorded (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true) :
    (m.shift, m.bit) ∈ (recvExternal s now m).state.queries := by
  sorry

/-- H4 the checks come first: an accepted external passed the subwallet, timeout and created_at checks. -/
theorem h4_checks (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true) :
    m.headOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧
    now < m.createdAt + s.timeout ∧ m.createdAt ≤ now := by
  sorry

/-- H5 at most one message, and only a well-formed one, with the ignore-errors bit set. -/
theorem h5_one_send (s : State) (now : Nat) (m : Ext) :
    (recvExternal s now m).sends = [] ∨
    ((recvExternal s now m).sends = [m.mode ||| 2] ∧ m.kind ≠ 1 ∧ m.kind ≠ 2 ∧ m.kind ≠ 3 ∧ m.kind ≠ 4) := by
  sorry

/-- H6 the key, the subwallet id and the timeout never change. -/
theorem h6_fixed (s : State) (now : Nat) (m : Ext) :
    (recvExternal s now m).state.pubkey = s.pubkey ∧ (recvExternal s now m).state.subwallet = s.subwallet ∧
    (recvExternal s now m).state.timeout = s.timeout := by
  sorry

/-- H7 a refused external changes nothing and sends nothing. -/
theorem h7_reject_unchanged (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = false) :
    (recvExternal s now m).state = s ∧ (recvExternal s now m).sends = [] := by
  sorry

/-- H8 the clean-up as stored: an accepted external stores the cleaned sets plus its query. -/
theorem h8_cleanup (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true) :
    (recvExternal s now m).state.old = (clean s now).old ∧
    (recvExternal s now m).state.lastClean = (clean s now).lastClean ∧
    (recvExternal s now m).state.queries = (m.shift, m.bit) :: (clean s now).queries := by
  sorry

/-- H9 the refused-after-accept path: a message that is not a valid internal message to send is
refused with 37 after the commit, the query stays recorded and nothing is sent. -/
theorem h9_refused_after_accept (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true)
    (hk : m.kind = 1 ∨ m.kind = 2 ∨ m.kind = 3) :
    (recvExternal s now m).exit = 37 ∧ (recvExternal s now m).sends = [] := by
  sorry

/-- H10 the exit code of each check, in order (for a well-formed body and a valid signature). -/
theorem h10_exit_codes (s : State) (now : Nat) (m : Ext) (hh : m.headOk = true) (hs : m.sigOk = true) (hi : m.innerOk = true) :
    (m.subwallet ≠ s.subwallet → (recvExternal s now m).exit = 34) ∧
    (m.subwallet = s.subwallet → m.timeout ≠ s.timeout → (recvExternal s now m).exit = 38) ∧
    (m.subwallet = s.subwallet → m.timeout = s.timeout → m.createdAt + s.timeout ≤ now → (recvExternal s now m).exit = 35) := by
  sorry

/-- H11 no sequence of externals changes the key, the subwallet id or the timeout. -/
theorem h11_run_fixed (s : State) (evs : List (Nat × Ext)) :
    (run s evs).pubkey = s.pubkey ∧ (run s evs).subwallet = s.subwallet ∧ (run s evs).timeout = s.timeout := by
  sorry


/-- An external is accepted exactly when every check passes and the query is new. -/
theorem h12_accept_iff (s : State) (now : Nat) (m : Ext) :
    (recvExternal s now m).accepted = true ↔
      (m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧
        now < m.createdAt + s.timeout ∧ m.createdAt ≤ now ∧ (m.shift, m.bit) ∉ (clean s now).old ∧
        (m.shift, m.bit) ∉ (clean s now).queries ∧ m.bit ≠ 1023) := by
  sorry


/-- Bit 1023 of a shift's 1023-bit cell cannot be read: a message for bit 1023 that passes every earlier check exits
with 9 (cell underflow) when its shift is already stored, else with 8 (the explicit bit check). -/
theorem h13_bit1023 (s : State) (now : Nat) (m : Ext) (hh : m.headOk = true) (hs : m.sigOk = true) (hi : m.innerOk = true)
    (hw : m.subwallet = s.subwallet) (ht : m.timeout = s.timeout) (hc : now < m.createdAt + s.timeout)
    (hc2 : m.createdAt ≤ now) (hb : m.bit = 1023) :
    (recvExternal s now m).exit =
      (if (∃ x ∈ (clean s now).old, x.1 = m.shift) ∨ (∃ x ∈ (clean s now).queries, x.1 = m.shift) then 9 else 8) := by
  sorry

/-- The cleanup on an accepted external: when more than `timeout` has passed since the last cleanup, the queries become
the old ones (or both are dropped after more than twice the timeout) and the cleanup time is now; else nothing moves. -/
theorem h14_clean_rule (s : State) (now : Nat) (m : Ext) (h : (recvExternal s now m).accepted = true) :
    (recvExternal s now m).state.lastClean = (if s.lastClean + s.timeout < now then now else s.lastClean) ∧
    (recvExternal s now m).state.old =
      (if s.lastClean + s.timeout < now then (if s.lastClean + 2 * s.timeout < now then [] else s.queries) else s.old) := by
  sorry

/-! ## Spec methods (spec-side, proved here)

(a) The hypotheses of each statement hold together on an instance. (b) Each generated mutant (Mutants.lean,
scripts/spec_mutate.py) of `verdict`, `edgeOld` and `edgeNew` (through `verdict`), `clean` (through `stored`), all
through `recvExternal`, and of `recvExternal` itself is ruled out by one statement: a kernel-checked counterexample to it
with the function replaced by the mutant. h12_accept_iff was added because the mutants that reject a valid, new query
survived the first statements (which say only what an accepted message satisfies). afterCommit has no mutation site
under the generator's patterns (its only operator is the bitwise ||| of the send mode).
-/
theorem h1_auth_sat : ∃ (s : State) (now : Nat) (m : Ext), (recvExternal s now m).accepted = true :=
  ⟨⟨0, 0, [], [], 0, 10⟩, 5, ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩, by decide⟩
theorem h2_no_replay_sat : ∃ (s : State) (now : Nat) (m : Ext), (m.shift, m.bit) ∈ (clean s now).old ∨ (m.shift, m.bit) ∈ (clean s now).queries :=
  ⟨⟨0, 0, [], [(0, 0)], 0, 10⟩, 5, ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩, by decide⟩
theorem h3_recorded_sat : ∃ (s : State) (now : Nat) (m : Ext), (recvExternal s now m).accepted = true :=
  ⟨⟨0, 0, [], [], 0, 10⟩, 5, ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩, by decide⟩
theorem h4_checks_sat : ∃ (s : State) (now : Nat) (m : Ext), (recvExternal s now m).accepted = true :=
  ⟨⟨0, 0, [], [], 0, 10⟩, 5, ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩, by decide⟩
theorem h7_reject_unchanged_sat : ∃ (s : State) (now : Nat) (m : Ext), (recvExternal s now m).accepted = false :=
  ⟨⟨0, 0, [], [], 0, 10⟩, 5, ⟨true, false, true, 0, 0, 0, 1, 10, 0, 0⟩, by decide⟩
theorem h8_cleanup_sat : ∃ (s : State) (now : Nat) (m : Ext), (recvExternal s now m).accepted = true :=
  ⟨⟨0, 0, [], [], 0, 10⟩, 5, ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩, by decide⟩
theorem h9_refused_after_accept_sat : ∃ (s : State) (now : Nat) (m : Ext), (recvExternal s now m).accepted = true ∧ (m.kind = 1 ∨ m.kind = 2 ∨ m.kind = 3) :=
  ⟨⟨0, 0, [], [], 0, 10⟩, 5, ⟨true, true, true, 0, 0, 0, 1, 10, 0, 1⟩, by decide, by decide⟩
theorem h13_bit1023_sat : ∃ (s : State) (now : Nat) (m : Ext), m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true ∧
    m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧ now < m.createdAt + s.timeout ∧ m.createdAt ≤ now ∧ m.bit = 1023 :=
  ⟨⟨0, 0, [], [], 0, 10⟩, 5, ⟨true, true, true, 0, 0, 1023, 1, 10, 0, 0⟩, by decide⟩
theorem h14_clean_rule_sat : ∃ (s : State) (now : Nat) (m : Ext), (recvExternal s now m).accepted = true :=
  ⟨⟨0, 0, [], [], 0, 10⟩, 5, ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩, by decide⟩
theorem h10_exit_codes_sat : ∃ (s : State) (now : Nat) (m : Ext), m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true :=
  ⟨⟨0, 0, [], [], 0, 10⟩, 5, ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩, by decide, by decide, by decide⟩

theorem kill_verdict_mut1 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_verdict_mut1 s now m).accepted = true ↔ (m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧ now < m.createdAt + s.timeout ∧ m.createdAt ≤ now ∧ (m.shift, m.bit) ∉ (clean s now).old ∧ (m.shift, m.bit) ∉ (clean s now).queries ∧ m.bit ≠ 1023) :=
  fun h => absurd (h ⟨0, 0, [], [], 0, 10⟩ 5 ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩) (by decide)
theorem kill_verdict_mut2 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_verdict_mut2 s now m).accepted = true ↔ (m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧ now < m.createdAt + s.timeout ∧ m.createdAt ≤ now ∧ (m.shift, m.bit) ∉ (clean s now).old ∧ (m.shift, m.bit) ∉ (clean s now).queries ∧ m.bit ≠ 1023) :=
  fun h => absurd (h ⟨0, 0, [], [], 0, 10⟩ 5 ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩) (by decide)
theorem kill_verdict_mut3 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_verdict_mut3 s now m).accepted = true ↔ (m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧ now < m.createdAt + s.timeout ∧ m.createdAt ≤ now ∧ (m.shift, m.bit) ∉ (clean s now).old ∧ (m.shift, m.bit) ∉ (clean s now).queries ∧ m.bit ≠ 1023) :=
  fun h => absurd (h ⟨0, 0, [], [], 0, 10⟩ 5 ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩) (by decide)
theorem kill_verdict_mut4 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_verdict_mut4 s now m).accepted = true ↔ (m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧ now < m.createdAt + s.timeout ∧ m.createdAt ≤ now ∧ (m.shift, m.bit) ∉ (clean s now).old ∧ (m.shift, m.bit) ∉ (clean s now).queries ∧ m.bit ≠ 1023) :=
  fun h => absurd (h ⟨0, 0, [], [], 0, 10⟩ 5 ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩) (by decide)
theorem kill_verdict_mut5 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_verdict_mut5 s now m).accepted = true ↔ (m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧ now < m.createdAt + s.timeout ∧ m.createdAt ≤ now ∧ (m.shift, m.bit) ∉ (clean s now).old ∧ (m.shift, m.bit) ∉ (clean s now).queries ∧ m.bit ≠ 1023) :=
  fun h => absurd (h ⟨0, 0, [], [], 0, 10⟩ 5 ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩) (by decide)
theorem kill_verdict_mut6 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_verdict_mut6 s now m).accepted = true ↔ (m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧ now < m.createdAt + s.timeout ∧ m.createdAt ≤ now ∧ (m.shift, m.bit) ∉ (clean s now).old ∧ (m.shift, m.bit) ∉ (clean s now).queries ∧ m.bit ≠ 1023) :=
  fun h => absurd (h ⟨0, 0, [], [], 0, 10⟩ 5 ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩) (by decide)
theorem kill_verdict_mut7 : ¬ ∀ (s : State) (now : Nat) (m : Ext), ((recvExternal_verdict_mut7 s now m).accepted = true) → m.headOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧ now < m.createdAt + s.timeout ∧ m.createdAt ≤ now :=
  fun h => absurd (h ⟨0, 0, [], [], 0, 10⟩ 10 ⟨true, true, true, 0, 0, 0, 0, 10, 0, 0⟩ (by decide)) (by decide)
theorem kill_verdict_mut8 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_verdict_mut8 s now m).accepted = true ↔ (m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧ now < m.createdAt + s.timeout ∧ m.createdAt ≤ now ∧ (m.shift, m.bit) ∉ (clean s now).old ∧ (m.shift, m.bit) ∉ (clean s now).queries ∧ m.bit ≠ 1023) :=
  fun h => absurd (h ⟨0, 0, [], [], 0, 10⟩ 5 ⟨true, true, true, 0, 0, 0, 5, 10, 0, 0⟩) (by decide)
theorem kill_verdict_mut9 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_verdict_mut9 s now m).accepted = true ↔ (m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧ now < m.createdAt + s.timeout ∧ m.createdAt ≤ now ∧ (m.shift, m.bit) ∉ (clean s now).old ∧ (m.shift, m.bit) ∉ (clean s now).queries ∧ m.bit ≠ 1023) :=
  fun h => absurd (h ⟨0, 0, [], [], 0, 10⟩ 5 ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩) (by decide)
theorem kill_verdict_mut10 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_verdict_mut10 s now m).accepted = true ↔ (m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧ now < m.createdAt + s.timeout ∧ m.createdAt ≤ now ∧ (m.shift, m.bit) ∉ (clean s now).old ∧ (m.shift, m.bit) ∉ (clean s now).queries ∧ m.bit ≠ 1023) :=
  fun h => absurd (h ⟨0, 0, [], [], 0, 10⟩ 5 ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩) (by decide)
theorem kill_verdict_mut11 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_verdict_mut11 s now m).accepted = true ↔ (m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧ now < m.createdAt + s.timeout ∧ m.createdAt ≤ now ∧ (m.shift, m.bit) ∉ (clean s now).old ∧ (m.shift, m.bit) ∉ (clean s now).queries ∧ m.bit ≠ 1023) :=
  fun h => absurd (h ⟨0, 0, [], [], 0, 10⟩ 5 ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩) (by decide)
theorem kill_verdict_mut12 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_verdict_mut12 s now m).accepted = true ↔ (m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧ now < m.createdAt + s.timeout ∧ m.createdAt ≤ now ∧ (m.shift, m.bit) ∉ (clean s now).old ∧ (m.shift, m.bit) ∉ (clean s now).queries ∧ m.bit ≠ 1023) :=
  fun h => absurd (h ⟨0, 0, [], [], 0, 10⟩ 5 ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩) (by decide)
theorem kill_edgeOld_mut1 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_edgeOld_mut1 s now m).accepted = true ↔ (m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧ now < m.createdAt + s.timeout ∧ m.createdAt ≤ now ∧ (m.shift, m.bit) ∉ (clean s now).old ∧ (m.shift, m.bit) ∉ (clean s now).queries ∧ m.bit ≠ 1023) :=
  fun h => absurd (h ⟨0, 0, [(0, 5)], [], 0, 10⟩ 5 ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩) (by decide)
theorem kill_edgeNew_mut1 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_edgeNew_mut1 s now m).accepted = true ↔ (m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧ now < m.createdAt + s.timeout ∧ m.createdAt ≤ now ∧ (m.shift, m.bit) ∉ (clean s now).old ∧ (m.shift, m.bit) ∉ (clean s now).queries ∧ m.bit ≠ 1023) :=
  fun h => absurd (h ⟨0, 0, [], [(0, 5)], 0, 10⟩ 5 ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩) (by decide)
theorem kill_edgeOld_mut2 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_edgeOld_mut2 s now m).accepted = true ↔ (m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧ now < m.createdAt + s.timeout ∧ m.createdAt ≤ now ∧ (m.shift, m.bit) ∉ (clean s now).old ∧ (m.shift, m.bit) ∉ (clean s now).queries ∧ m.bit ≠ 1023) :=
  fun h => absurd (h ⟨0, 0, [(0, 5)], [], 0, 10⟩ 5 ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩) (by decide)
theorem kill_edgeNew_mut2 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_edgeNew_mut2 s now m).accepted = true ↔ (m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧ now < m.createdAt + s.timeout ∧ m.createdAt ≤ now ∧ (m.shift, m.bit) ∉ (clean s now).old ∧ (m.shift, m.bit) ∉ (clean s now).queries ∧ m.bit ≠ 1023) :=
  fun h => absurd (h ⟨0, 0, [], [(0, 5)], 0, 10⟩ 5 ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩) (by decide)
theorem kill_recvExternal_mut1 : ¬ ∀ (s : State) (now : Nat) (m : Ext), ((recvExternal_mut1 s now m).accepted = true) → m.sigOk = true :=
  fun h => absurd (h ⟨0, 0, [], [], 0, 10⟩ 5 ⟨true, false, true, 0, 0, 0, 1, 10, 0, 0⟩ (by decide)) (by decide)
theorem kill_recvExternal_mut2 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (recvExternal_mut2 s now m).accepted = true ↔ (m.headOk = true ∧ m.sigOk = true ∧ m.innerOk = true ∧ m.subwallet = s.subwallet ∧ m.timeout = s.timeout ∧ now < m.createdAt + s.timeout ∧ m.createdAt ≤ now ∧ (m.shift, m.bit) ∉ (clean s now).old ∧ (m.shift, m.bit) ∉ (clean s now).queries ∧ m.bit ≠ 1023) :=
  fun h => absurd (h ⟨0, 0, [], [], 0, 10⟩ 5 ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩) (by decide)

theorem kill_hasShift_mut1 : ¬ ∀ (s : State) (now : Nat) (m : Ext), (m.headOk = true) → (m.sigOk = true) → (m.innerOk = true) → (m.subwallet = s.subwallet) → (m.timeout = s.timeout) → (now < m.createdAt + s.timeout) → (m.createdAt ≤ now) → (m.bit = 1023) → (recvExternal_hasShift_mut1 s now m).exit = (if (∃ x ∈ (clean s now).old, x.1 = m.shift) ∨ (∃ x ∈ (clean s now).queries, x.1 = m.shift) then 9 else 8) :=
  fun h => absurd (h ⟨0, 0, [(0, 5)], [], 0, 10⟩ 5 ⟨true, true, true, 0, 0, 1023, 1, 10, 0, 0⟩ rfl rfl rfl rfl rfl (by decide) (by decide) rfl) (by decide)
theorem kill_clean_mut1 : ¬ ∀ (s : State) (now : Nat) (m : Ext), ((recvExternal_clean_mut1 s now m).accepted = true) → (recvExternal_clean_mut1 s now m).state.lastClean = (if s.lastClean + s.timeout < now then now else s.lastClean) ∧ (recvExternal_clean_mut1 s now m).state.old = (if s.lastClean + s.timeout < now then (if s.lastClean + 2 * s.timeout < now then [] else s.queries) else s.old) :=
  fun h => absurd (h ⟨0, 0, [], [], 10, 10⟩ 5 ⟨true, true, true, 0, 0, 0, 1, 10, 0, 0⟩ (by decide)) (by decide)
theorem kill_clean_mut2 : ¬ ∀ (s : State) (now : Nat) (m : Ext), ((recvExternal_clean_mut2 s now m).accepted = true) → (recvExternal_clean_mut2 s now m).state.lastClean = (if s.lastClean + s.timeout < now then now else s.lastClean) ∧ (recvExternal_clean_mut2 s now m).state.old = (if s.lastClean + s.timeout < now then (if s.lastClean + 2 * s.timeout < now then [] else s.queries) else s.old) :=
  fun h => absurd (h ⟨0, 0, [], [], 0, 10⟩ 10 ⟨true, true, true, 0, 0, 0, 5, 10, 0, 0⟩ (by decide)) (by decide)
theorem kill_clean_mut3 : ¬ ∀ (s : State) (now : Nat) (m : Ext), ((recvExternal_clean_mut3 s now m).accepted = true) → (recvExternal_clean_mut3 s now m).state.lastClean = (if s.lastClean + s.timeout < now then now else s.lastClean) ∧ (recvExternal_clean_mut3 s now m).state.old = (if s.lastClean + s.timeout < now then (if s.lastClean + 2 * s.timeout < now then [] else s.queries) else s.old) :=
  fun h => absurd (h ⟨0, 0, [], [(9, 9)], 10, 10⟩ 25 ⟨true, true, true, 0, 0, 0, 20, 10, 0, 0⟩ (by decide)) (by decide)
theorem kill_clean_mut4 : ¬ ∀ (s : State) (now : Nat) (m : Ext), ((recvExternal_clean_mut4 s now m).accepted = true) → (recvExternal_clean_mut4 s now m).state.lastClean = (if s.lastClean + s.timeout < now then now else s.lastClean) ∧ (recvExternal_clean_mut4 s now m).state.old = (if s.lastClean + s.timeout < now then (if s.lastClean + 2 * s.timeout < now then [] else s.queries) else s.old) :=
  fun h => absurd (h ⟨0, 0, [], [(9, 9)], 0, 10⟩ 20 ⟨true, true, true, 0, 0, 0, 15, 10, 0, 0⟩ (by decide)) (by decide)

end HighloadV3
