import WalletV5R1Spec.Model

/-! # Challenge: wallet v5 r1 statements (holes discharged in spec/solution). -/

namespace WalletV5

/-- W1: an accepted external was signed with the stored key, for this seqno and wallet id, not
expired, while signatures were usable. -/
theorem w1_auth (s : State) (now : Nat) (r : Req) (h : (recvExternal s now r).accepted = true) :
    r.prefixOk = true ∧ r.headOk = true ∧ r.sigOk = true ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧
    now < r.validUntil ∧ (s.sigAllowed = true ∨ s.exts = []) := by
  sorry

/-- W2: an accepted external increments the seqno (when it fits) even when its actions then fail, so
it is refused afterwards at any time. -/
theorem w2_no_replay (s : State) (now now' : Nat) (r : Req) (h : (recvExternal s now r).accepted = true)
    (hs : s.seqno + 1 < 2 ^ 32) :
    (recvExternal s now r).state.seqno = s.seqno + 1 ∧
    (recvExternal (recvExternal s now r).state now' r).accepted = false := by
  sorry

/-- W3: a refused external changes nothing and sends nothing. -/
theorem w3_reject_unchanged (s : State) (now : Nat) (r : Req) (h : (recvExternal s now r).accepted = false) :
    (recvExternal s now r).state = s ∧ (recvExternal s now r).sends = [] := by
  sorry

/-- W4: every message an external sends has the ignore-errors bit (+2) in its send mode. -/
theorem w4_external_modes (s : State) (now : Nat) (r : Req) :
    ∀ m ∈ (recvExternal s now r).sends, 2 ≤ m % 4 := by
  sorry

/-- W5: an accepted external whose actions fail sends nothing and keeps the extensions. -/
theorem w5_failure_after_accept (s : State) (now : Nat) (r : Req) (h : (recvExternal s now r).accepted = true)
    (he : (recvExternal s now r).exit ≠ 0) :
    (recvExternal s now r).sends = [] ∧ (recvExternal s now r).state.exts = s.exts := by
  sorry

/-- W6: a signed internal or an extension action that fails changes nothing and sends nothing. -/
theorem w6_internal_failure (s : State) (now : Nat) (r : Req) (sender : Nat) (a : Acts) :
    ((recvSigned s now r).exit ≠ 0 → (recvSigned s now r).state = s ∧ (recvSigned s now r).sends = []) ∧
    ((recvExtension s sender a).exit ≠ 0 → (recvExtension s sender a).state = s ∧ (recvExtension s sender a).sends = []) := by
  sorry

/-- W7: only an extension can disallow signatures: a signed request never leaves them disallowed
unless it changed nothing. -/
theorem w7_signature_by_extension_only (s : State) (now : Nat) (r : Req) :
    ((recvExternal s now r).state.sigAllowed = false → (recvExternal s now r).state = s) ∧
    ((recvSigned s now r).state.sigAllowed = false → (recvSigned s now r).state = s) := by
  sorry

/-- W8: an "extn" internal from an address that is not a recorded extension does nothing. -/
theorem w8_extension_auth (s : State) (sender : Nat) (a : Acts) (h : sender = 8 ∨ sender ∉ s.exts) :
    recvExtension s sender a = ⟨0, true, [], s⟩ := by
  sorry

/-- W9: signatures disallowed with extensions present lock out every signed request. -/
theorem w9_signature_lockout (s : State) (now : Nat) (r : Req) (hd : s.sigAllowed = false) (he : s.exts ≠ []) :
    (recvExternal s now r).accepted = false ∧ (recvSigned s now r).state = s := by
  sorry

/-- W10 no self-lockout: a wallet that can be controlled (signatures allowed, or an extension) stays so
after any external, signed internal or extension action. -/
theorem w10_live (s : State) (e : Ev) (h : live s) : live (step s e) := by
  sorry

/-- W11: no sequence of messages changes the key or the wallet id. -/
theorem w11_run_fixed (s : State) (evs : List Ev) : (run s evs).key = s.key ∧ (run s evs).walletId = s.walletId := by
  sorry

/-- W12: the exit code of each check of an external, in order. -/
theorem w12_exit_codes (s : State) (now : Nat) (r : Req) :
    (r.prefixOk = false → (recvExternal s now r).exit = 138) ∧
    (r.prefixOk = true → r.headOk = true → r.sigOk = false → (recvExternal s now r).exit = 135) ∧
    (r.prefixOk = true → r.headOk = true → r.sigOk = true → s.sigAllowed = false → s.exts ≠ [] →
      (recvExternal s now r).exit = 132) := by
  sorry

end WalletV5
