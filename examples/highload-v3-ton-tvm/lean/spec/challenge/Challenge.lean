import HighloadV3Spec.Model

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

end HighloadV3
