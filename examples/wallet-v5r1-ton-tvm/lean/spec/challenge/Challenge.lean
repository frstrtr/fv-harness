import WalletV5R1Spec.Model
import Mutants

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


/-- An external is accepted exactly when its prefix, head and signature are good, the seqno, wallet id and validity
pass, and signatures are allowed (or no extension is installed). -/
theorem w13_accept_iff (s : State) (now : Nat) (r : Req) :
    (recvExternal s now r).accepted = true ↔
      (r.prefixOk = true ∧ r.headOk = true ∧ r.sigOk = true ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧
        now < r.validUntil ∧ (s.sigAllowed = true ∨ s.exts = [])) := by
  sorry

/-- Every signed internal and every extension message is accepted. -/
theorem w14_internal_accepted (s : State) (now : Nat) (r : Req) (sender : Nat) (a : Acts) :
    (recvSigned s now r).accepted = true ∧ (recvExtension s sender a).accepted = true := by
  sorry

/-- A good signed internal with no actions, room for the next seqno and signatures allowed advances the seqno. -/
theorem w15_signed_seqno (s : State) (now : Nat) (r : Req) (hh : r.headOk = true) (hg : r.sigOk = true)
    (hs : r.seqno = s.seqno) (hw : r.walletId = s.walletId) (hv : now < r.validUntil) (ha : s.sigAllowed = true)
    (hl : s.seqno + 1 < 2 ^ 32) (hc : r.acts = ⟨true, [], []⟩) : (recvSigned s now r).state.seqno = s.seqno + 1 := by
  sorry

/-- At the last seqno a signed internal changes nothing. -/
theorem w16_signed_limit (s : State) (now : Nat) (r : Req) (hl : s.seqno + 1 = 2 ^ 32) : (recvSigned s now r).state = s := by
  sorry

/-- An accepted external at the last seqno fails with exit 5 and changes nothing. -/
theorem w17_external_limit (s : State) (now : Nat) (r : Req) (h : (recvExternal s now r).accepted = true)
    (hl : s.seqno + 1 = 2 ^ 32) : recvExternal s now r = ⟨5, true, [], s⟩ := by
  sorry

/-- An accepted external with well-formed send actions of external modes and no extended action completes and sends
exactly them. -/
theorem w18_external_sends (s : State) (now : Nat) (r : Req) (h : (recvExternal s now r).accepted = true)
    (hl : s.seqno + 1 < 2 ^ 32) (hc : r.acts.c5ok = true) (hm : ∀ m ∈ r.acts.modes, 2 ≤ m % 4) (hx : r.acts.xs = []) :
    (recvExternal s now r).exit = 0 ∧ (recvExternal s now r).sends = r.acts.modes := by
  sorry

/-- An installed extension removing another installed extension, with signatures allowed, removes exactly it. -/
theorem w19_ext_remove (s : State) (sender a : Nat) (hs : sender ≠ 8) (he : sender ∈ s.exts) (ha : a ≠ 8)
    (hr : a ∈ s.exts) (hk : s.sigAllowed = true) :
    (step s (.extn sender ⟨true, [], [XAct.remove a]⟩)).exts = s.exts.filter (· ≠ a) := by
  sorry

/-- An installed extension can switch signatures to the other value. -/
theorem w20_setsig (s : State) (sender : Nat) (b : Bool) (hs : sender ≠ 8) (he : sender ∈ s.exts) (hb : b ≠ s.sigAllowed) :
    (step s (.extn sender ⟨true, [], [XAct.setSig b]⟩)).sigAllowed = b := by
  sorry


/-! ## Spec methods (spec-side, proved here)

(a) The hypotheses of each statement hold together on an instance. (b) Each generated mutant (Mutants.lean,
scripts/spec_mutate.py) of `checkC5` (through `actions` and `recvExternal`), `xstep` (through `xrun`, `actions`,
`recvExtension` and `step`), `sverdict` and `signed` (through `recvExternal`), `recvExternal`, `recvSigned` and
`recvExtension` is ruled out by one statement: a kernel-checked counterexample to it with the function replaced by
the mutant. w13-w20 were added because mutants survived the first statements: a valid external rejected, internals
reported as not accepted, a good signed internal ignored or committed at the last seqno, an external committed at the
last seqno, valid send actions refused, an extension removal that keeps the wrong address, and setSig refused for an
extension.
-/
theorem w4_external_modes_sat : ∃ (s : State) (now : Nat) (r : Req) (m : Nat), m ∈ (recvExternal s now r).sends :=
  ⟨⟨true, 0, 0, 0, []⟩, 0, ⟨true, true, true, 0, 1, 0, ⟨true, [2], []⟩⟩, 2, by decide⟩
theorem w1_auth_sat : ∃ (s : State) (now : Nat) (r : Req), (recvExternal s now r).accepted = true :=
  ⟨⟨true, 0, 0, 0, []⟩, 0, ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩, by decide⟩
theorem w2_no_replay_sat : ∃ (s : State) (now now' : Nat) (r : Req), (recvExternal s now r).accepted = true ∧ s.seqno + 1 < 2 ^ 32 :=
  ⟨⟨true, 0, 0, 0, []⟩, 0, 0, ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩, by decide, by decide⟩
theorem w3_reject_unchanged_sat : ∃ (s : State) (now : Nat) (r : Req), (recvExternal s now r).accepted = false :=
  ⟨⟨true, 0, 0, 0, []⟩, 0, ⟨false, true, true, 0, 1, 0, ⟨true, [], []⟩⟩, by decide⟩
theorem w5_failure_after_accept_sat : ∃ (s : State) (now : Nat) (r : Req), (recvExternal s now r).accepted = true ∧ (recvExternal s now r).exit ≠ 0 :=
  ⟨⟨true, 0, 0, 0, []⟩, 0, ⟨true, true, true, 0, 1, 0, ⟨false, [], []⟩⟩, by decide, by decide⟩
theorem w8_extension_auth_sat : ∃ (s : State) (sender : Nat) (a : Acts), sender = 8 ∨ sender ∉ s.exts :=
  ⟨⟨true, 0, 0, 0, []⟩, 8, ⟨true, [], []⟩, by decide⟩
theorem w9_signature_lockout_sat : ∃ (s : State) (now : Nat) (r : Req), s.sigAllowed = false ∧ s.exts ≠ [] :=
  ⟨⟨false, 0, 0, 0, [5]⟩, 0, ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩, by decide, by decide⟩
theorem w10_live_sat : ∃ (s : State) (e : Ev), live s :=
  ⟨⟨true, 0, 0, 0, []⟩, Ev.other, by unfold live; decide⟩
theorem w15_signed_seqno_sat : ∃ (s : State) (now : Nat) (r : Req), r.headOk = true ∧ r.sigOk = true ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧ now < r.validUntil ∧ s.sigAllowed = true ∧ s.seqno + 1 < 2 ^ 32 ∧ r.acts = ⟨true, [], []⟩ :=
  ⟨⟨true, 0, 0, 0, []⟩, 0, ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩, by decide, by decide, by decide, by decide, by decide, by decide, by decide, by decide⟩
theorem w16_signed_limit_sat : ∃ (s : State) (now : Nat) (r : Req), s.seqno + 1 = 2 ^ 32 :=
  ⟨⟨true, 2 ^ 32 - 1, 0, 0, []⟩, 0, ⟨true, true, true, 0, 1, 2 ^ 32 - 1, ⟨true, [], []⟩⟩, by decide⟩
theorem w17_external_limit_sat : ∃ (s : State) (now : Nat) (r : Req), (recvExternal s now r).accepted = true ∧ s.seqno + 1 = 2 ^ 32 :=
  ⟨⟨true, 2 ^ 32 - 1, 0, 0, []⟩, 0, ⟨true, true, true, 0, 1, 2 ^ 32 - 1, ⟨true, [], []⟩⟩, by decide, by decide⟩
theorem w18_external_sends_sat : ∃ (s : State) (now : Nat) (r : Req), (recvExternal s now r).accepted = true ∧ s.seqno + 1 < 2 ^ 32 ∧ r.acts.c5ok = true ∧ (∀ m ∈ r.acts.modes, 2 ≤ m % 4) ∧ r.acts.xs = [] :=
  ⟨⟨true, 0, 0, 0, []⟩, 0, ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩, by decide, by decide, by decide, by decide, by decide⟩
theorem w19_ext_remove_sat : ∃ (s : State) (sender a : Nat), sender ≠ 8 ∧ sender ∈ s.exts ∧ a ≠ 8 ∧ a ∈ s.exts ∧ s.sigAllowed = true :=
  ⟨⟨true, 0, 0, 0, [5, 6]⟩, 6, 5, by decide, by decide, by decide, by decide, by decide⟩
theorem w20_setsig_sat : ∃ (s : State) (sender : Nat) (b : Bool), sender ≠ 8 ∧ sender ∈ s.exts ∧ b ≠ s.sigAllowed :=
  ⟨⟨false, 0, 0, 0, [5]⟩, 5, true, by decide, by decide, by decide⟩

theorem kill_recvExternal_actions_checkC5_mut1 : ¬ ∀ (s : State) (now : Nat) (r : Req), ((recvExternal_actions_checkC5_mut1 s now r).accepted = true) → (s.seqno + 1 < 2 ^ 32) → (r.acts.c5ok = true) → (∀ m ∈ r.acts.modes, 2 ≤ m % 4) → (r.acts.xs = []) → (recvExternal_actions_checkC5_mut1 s now r).exit = 0 ∧ (recvExternal_actions_checkC5_mut1 s now r).sends = r.acts.modes :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩ (by decide) (by decide) (by decide) (by decide) (by decide)) (by decide)
theorem kill_recvExternal_actions_checkC5_mut2 : ¬ ∀ (s : State) (now : Nat) (r : Req), ∀ m ∈ (recvExternal_actions_checkC5_mut2 s now r).sends, 2 ≤ m % 4 :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 0, ⟨true, [0], []⟩⟩) (by decide)
theorem kill_recvExternal_actions_checkC5_mut3 : ¬ ∀ (s : State) (now : Nat) (r : Req), ((recvExternal_actions_checkC5_mut3 s now r).accepted = true) → (s.seqno + 1 < 2 ^ 32) → (r.acts.c5ok = true) → (∀ m ∈ r.acts.modes, 2 ≤ m % 4) → (r.acts.xs = []) → (recvExternal_actions_checkC5_mut3 s now r).exit = 0 ∧ (recvExternal_actions_checkC5_mut3 s now r).sends = r.acts.modes :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 0, ⟨true, [2], []⟩⟩ (by decide) (by decide) (by decide) (by decide) (by decide)) (by decide)
theorem kill_step_recvExtension_actions_xrun_xstep_mut1 : ¬ ∀ (s : State) (e : Ev), (live s) → live (step_recvExtension_actions_xrun_xstep_mut1 s e) :=
  fun h => absurd (h ⟨false, 0, 0, 0, [5]⟩ (Ev.extn 5 ⟨true, [], [XAct.remove 5]⟩) (by unfold live; decide)) (by unfold live; decide)
theorem kill_step_recvExtension_actions_xrun_xstep_mut2 : ¬ ∀ (s : State) (e : Ev), (live s) → live (step_recvExtension_actions_xrun_xstep_mut2 s e) :=
  fun h => absurd (h ⟨false, 0, 0, 0, [5]⟩ (Ev.extn 5 ⟨true, [], [XAct.remove 5]⟩) (by unfold live; decide)) (by unfold live; decide)
theorem kill_step_recvExtension_actions_xrun_xstep_mut3 : ¬ ∀ (s : State) (sender a : Nat), (sender ≠ 8) → (sender ∈ s.exts) → (a ≠ 8) → (a ∈ s.exts) → (s.sigAllowed = true) → (step_recvExtension_actions_xrun_xstep_mut3 s (.extn sender ⟨true, [], [XAct.remove a]⟩)).exts = s.exts.filter (· ≠ a) :=
  fun h => absurd (h ⟨true, 0, 0, 0, [5, 6]⟩ 6 5 (by decide) (by decide) (by decide) (by decide) (by decide)) (by decide)
theorem kill_step_recvExtension_actions_xrun_xstep_mut4 : ¬ ∀ (s : State) (sender : Nat) (b : Bool), (sender ≠ 8) → (sender ∈ s.exts) → (b ≠ s.sigAllowed) → (step_recvExtension_actions_xrun_xstep_mut4 s (.extn sender ⟨true, [], [XAct.setSig b]⟩)).sigAllowed = b :=
  fun h => absurd (h ⟨false, 0, 0, 0, [5]⟩ 5 true (by decide) (by decide) (by decide)) (by decide)
theorem kill_step_recvExtension_actions_xrun_xstep_mut5 : ¬ ∀ (s : State) (e : Ev), (live s) → live (step_recvExtension_actions_xrun_xstep_mut5 s e) :=
  fun h => absurd (h ⟨true, 0, 0, 0, [5]⟩ (Ev.extn 5 ⟨true, [], [XAct.remove 5, XAct.setSig false]⟩) (by unfold live; decide)) (by unfold live; decide)
theorem kill_recvExternal_sverdict_mut1 : ¬ ∀ (s : State) (now : Nat) (r : Req), (recvExternal_sverdict_mut1 s now r).accepted = true ↔ (r.prefixOk = true ∧ r.headOk = true ∧ r.sigOk = true ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧ now < r.validUntil ∧ (s.sigAllowed = true ∨ s.exts = [])) :=
  fun h => absurd (h ⟨true, 0, 0, 0, [5]⟩ 0 ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩) (by decide)
theorem kill_recvExternal_sverdict_mut2 : ¬ ∀ (s : State) (now : Nat) (r : Req), (recvExternal_sverdict_mut2 s now r).accepted = true ↔ (r.prefixOk = true ∧ r.headOk = true ∧ r.sigOk = true ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧ now < r.validUntil ∧ (s.sigAllowed = true ∨ s.exts = [])) :=
  fun h => absurd (h ⟨false, 0, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩) (by decide)
theorem kill_recvExternal_sverdict_mut3 : ¬ ∀ (s : State) (now : Nat) (r : Req), (recvExternal_sverdict_mut3 s now r).accepted = true ↔ (r.prefixOk = true ∧ r.headOk = true ∧ r.sigOk = true ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧ now < r.validUntil ∧ (s.sigAllowed = true ∨ s.exts = [])) :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩) (by decide)
theorem kill_recvExternal_sverdict_mut4 : ¬ ∀ (s : State) (now : Nat) (r : Req), (recvExternal_sverdict_mut4 s now r).accepted = true ↔ (r.prefixOk = true ∧ r.headOk = true ∧ r.sigOk = true ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧ now < r.validUntil ∧ (s.sigAllowed = true ∨ s.exts = [])) :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩) (by decide)
theorem kill_recvExternal_sverdict_mut5 : ¬ ∀ (s : State) (now : Nat) (r : Req), (recvExternal_sverdict_mut5 s now r).accepted = true ↔ (r.prefixOk = true ∧ r.headOk = true ∧ r.sigOk = true ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧ now < r.validUntil ∧ (s.sigAllowed = true ∨ s.exts = [])) :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, true, true, 0, 0, 0, ⟨true, [], []⟩⟩) (by decide)
theorem kill_recvExternal_signed_mut1 : ¬ ∀ (s : State) (now : Nat) (r : Req), ((recvExternal_signed_mut1 s now r).state.sigAllowed = false → (recvExternal_signed_mut1 s now r).state = s) ∧ ((recvSigned s now r).state.sigAllowed = false → (recvSigned s now r).state = s) :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩) (by decide)
theorem kill_recvExternal_signed_mut2 : ¬ ∀ (s : State) (now now' : Nat) (r : Req), ((recvExternal_signed_mut2 s now r).accepted = true) → (s.seqno + 1 < 2 ^ 32) → (recvExternal_signed_mut2 s now r).state.seqno = s.seqno + 1 ∧ (recvExternal_signed_mut2 (recvExternal_signed_mut2 s now r).state now' r).accepted = false :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 0 ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩ (by decide) (by decide)) (by decide)
theorem kill_recvExternal_signed_mut3 : ¬ ∀ (s : State) (now now' : Nat) (r : Req), ((recvExternal_signed_mut3 s now r).accepted = true) → (s.seqno + 1 < 2 ^ 32) → (recvExternal_signed_mut3 s now r).state.seqno = s.seqno + 1 ∧ (recvExternal_signed_mut3 (recvExternal_signed_mut3 s now r).state now' r).accepted = false :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 0 ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩ (by decide) (by decide)) (by decide)
theorem kill_recvExternal_mut1 : ¬ ∀ (s : State) (now : Nat) (r : Req), (recvExternal_mut1 s now r).accepted = true ↔ (r.prefixOk = true ∧ r.headOk = true ∧ r.sigOk = true ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧ now < r.validUntil ∧ (s.sigAllowed = true ∨ s.exts = [])) :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩) (by decide)
theorem kill_recvExternal_mut2 : ¬ ∀ (s : State) (now : Nat) (r : Req), ((recvExternal_mut2 s now r).accepted = true) → r.prefixOk = true ∧ r.headOk = true ∧ r.sigOk = true ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧ now < r.validUntil ∧ (s.sigAllowed = true ∨ s.exts = []) :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨false, true, true, 0, 1, 0, ⟨true, [], []⟩⟩ (by decide)) (by decide)
theorem kill_recvExternal_mut3 : ¬ ∀ (s : State) (now : Nat) (r : Req), (recvExternal_mut3 s now r).accepted = true ↔ (r.prefixOk = true ∧ r.headOk = true ∧ r.sigOk = true ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧ now < r.validUntil ∧ (s.sigAllowed = true ∨ s.exts = [])) :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩) (by decide)
theorem kill_recvExternal_mut4 : ¬ ∀ (s : State) (now : Nat) (r : Req), ((recvExternal_mut4 s now r).accepted = true) → r.prefixOk = true ∧ r.headOk = true ∧ r.sigOk = true ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧ now < r.validUntil ∧ (s.sigAllowed = true ∨ s.exts = []) :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, false, true, 0, 1, 0, ⟨true, [], []⟩⟩ (by decide)) (by decide)
theorem kill_recvExternal_mut5 : ¬ ∀ (s : State) (now : Nat) (r : Req), (recvExternal_mut5 s now r).accepted = true ↔ (r.prefixOk = true ∧ r.headOk = true ∧ r.sigOk = true ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧ now < r.validUntil ∧ (s.sigAllowed = true ∨ s.exts = [])) :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩) (by decide)
theorem kill_recvExternal_mut6 : ¬ ∀ (s : State) (now : Nat) (r : Req), ((recvExternal_mut6 s now r).accepted = true) → r.prefixOk = true ∧ r.headOk = true ∧ r.sigOk = true ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧ now < r.validUntil ∧ (s.sigAllowed = true ∨ s.exts = []) :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, true, false, 0, 1, 0, ⟨true, [], []⟩⟩ (by decide)) (by decide)
theorem kill_recvExternal_mut7 : ¬ ∀ (s : State) (now : Nat) (r : Req), ((recvExternal_mut7 s now r).accepted = true) → r.prefixOk = true ∧ r.headOk = true ∧ r.sigOk = true ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧ now < r.validUntil ∧ (s.sigAllowed = true ∨ s.exts = []) :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 1, ⟨true, [], []⟩⟩ (by decide)) (by decide)
theorem kill_recvExternal_mut8 : ¬ ∀ (s : State) (now : Nat) (r : Req), ((recvExternal_mut8 s now r).accepted = true) → (s.seqno + 1 = 2 ^ 32) → recvExternal_mut8 s now r = ⟨5, true, [], s⟩ :=
  fun h => absurd (h ⟨true, 2 ^ 32 - 1, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 2 ^ 32 - 1, ⟨true, [], []⟩⟩ (by decide) (by decide)) (by decide)
theorem kill_recvExternal_mut9 : ¬ ∀ (s : State) (now : Nat) (r : Req), ((recvExternal_mut9 s now r).accepted = true) → (s.seqno + 1 = 2 ^ 32) → recvExternal_mut9 s now r = ⟨5, true, [], s⟩ :=
  fun h => absurd (h ⟨true, 2 ^ 32 - 1, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 2 ^ 32 - 1, ⟨true, [], []⟩⟩ (by decide) (by decide)) (by decide)
theorem kill_recvExternal_mut10 : ¬ ∀ (s : State) (now : Nat) (r : Req), ((recvExternal_mut10 s now r).accepted = true) → (s.seqno + 1 = 2 ^ 32) → recvExternal_mut10 s now r = ⟨5, true, [], s⟩ :=
  fun h => absurd (h ⟨true, 2 ^ 32 - 1, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 2 ^ 32 - 1, ⟨true, [], []⟩⟩ (by decide) (by decide)) (by decide)
theorem kill_recvExternal_mut11 : ¬ ∀ (s : State) (now : Nat) (r : Req), (recvExternal_mut11 s now r).accepted = true ↔ (r.prefixOk = true ∧ r.headOk = true ∧ r.sigOk = true ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧ now < r.validUntil ∧ (s.sigAllowed = true ∨ s.exts = [])) :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 0, ⟨false, [], []⟩⟩) (by decide)
theorem kill_recvExternal_mut12 : ¬ ∀ (s : State) (now : Nat) (r : Req), (recvExternal_mut12 s now r).accepted = true ↔ (r.prefixOk = true ∧ r.headOk = true ∧ r.sigOk = true ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧ now < r.validUntil ∧ (s.sigAllowed = true ∨ s.exts = [])) :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩) (by decide)
theorem kill_recvExternal_mut13 : ¬ ∀ (s : State) (now : Nat) (r : Req), (recvExternal_mut13 s now r).accepted = true ↔ (r.prefixOk = true ∧ r.headOk = true ∧ r.sigOk = true ∧ r.seqno = s.seqno ∧ r.walletId = s.walletId ∧ now < r.validUntil ∧ (s.sigAllowed = true ∨ s.exts = [])) :=
  fun h => absurd (h ⟨true, 2 ^ 32 - 1, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 2 ^ 32 - 1, ⟨true, [], []⟩⟩) (by decide)
theorem kill_recvSigned_mut1 : ¬ ∀ (s : State) (now : Nat) (r : Req), (r.headOk = true) → (r.sigOk = true) → (r.seqno = s.seqno) → (r.walletId = s.walletId) → (now < r.validUntil) → (s.sigAllowed = true) → (s.seqno + 1 < 2 ^ 32) → (r.acts = ⟨true, [], []⟩) → (recvSigned_mut1 s now r).state.seqno = s.seqno + 1 :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩ (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)) (by decide)
theorem kill_recvSigned_mut2 : ¬ ∀ (s : State) (now : Nat) (r : Req), (r.headOk = true) → (r.sigOk = true) → (r.seqno = s.seqno) → (r.walletId = s.walletId) → (now < r.validUntil) → (s.sigAllowed = true) → (s.seqno + 1 < 2 ^ 32) → (r.acts = ⟨true, [], []⟩) → (recvSigned_mut2 s now r).state.seqno = s.seqno + 1 :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩ (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)) (by decide)
theorem kill_recvSigned_mut3 : ¬ ∀ (s : State) (now : Nat) (r : Req) (sender : Nat) (a : Acts), (recvSigned_mut3 s now r).accepted = true ∧ (recvExtension s sender a).accepted = true :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, false, true, 0, 1, 0, ⟨true, [], []⟩⟩ 0 ⟨true, [], []⟩) (by decide)
theorem kill_recvSigned_mut4 : ¬ ∀ (s : State) (now : Nat) (r : Req) (sender : Nat) (a : Acts), (recvSigned_mut4 s now r).accepted = true ∧ (recvExtension s sender a).accepted = true :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 1, ⟨true, [], []⟩⟩ 0 ⟨true, [], []⟩) (by decide)
theorem kill_recvSigned_mut5 : ¬ ∀ (s : State) (now : Nat) (r : Req), (s.seqno + 1 = 2 ^ 32) → (recvSigned_mut5 s now r).state = s :=
  fun h => absurd (h ⟨true, 2 ^ 32 - 1, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 2 ^ 32 - 1, ⟨true, [], []⟩⟩ (by decide)) (by decide)
theorem kill_recvSigned_mut6 : ¬ ∀ (s : State) (now : Nat) (r : Req), (s.seqno + 1 = 2 ^ 32) → (recvSigned_mut6 s now r).state = s :=
  fun h => absurd (h ⟨true, 2 ^ 32 - 1, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 2 ^ 32 - 1, ⟨true, [], []⟩⟩ (by decide)) (by decide)
theorem kill_recvSigned_mut7 : ¬ ∀ (s : State) (now : Nat) (r : Req), (s.seqno + 1 = 2 ^ 32) → (recvSigned_mut7 s now r).state = s :=
  fun h => absurd (h ⟨true, 2 ^ 32 - 1, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 2 ^ 32 - 1, ⟨true, [], []⟩⟩ (by decide)) (by decide)
theorem kill_recvSigned_mut8 : ¬ ∀ (s : State) (now : Nat) (r : Req) (sender : Nat) (a : Acts), (recvSigned_mut8 s now r).accepted = true ∧ (recvExtension s sender a).accepted = true :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 0, ⟨false, [], []⟩⟩ 0 ⟨true, [], []⟩) (by decide)
theorem kill_recvSigned_mut9 : ¬ ∀ (s : State) (now : Nat) (r : Req) (sender : Nat) (a : Acts), (recvSigned_mut9 s now r).accepted = true ∧ (recvExtension s sender a).accepted = true :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩ 0 ⟨true, [], []⟩) (by decide)
theorem kill_recvSigned_mut10 : ¬ ∀ (s : State) (now : Nat) (r : Req) (sender : Nat) (a : Acts), (recvSigned_mut10 s now r).accepted = true ∧ (recvExtension s sender a).accepted = true :=
  fun h => absurd (h ⟨true, 2 ^ 32 - 1, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 2 ^ 32 - 1, ⟨true, [], []⟩⟩ 0 ⟨true, [], []⟩) (by decide)
theorem kill_recvExtension_mut1 : ¬ ∀ (s : State) (now : Nat) (r : Req) (sender : Nat) (a : Acts), (recvSigned s now r).accepted = true ∧ (recvExtension_mut1 s sender a).accepted = true :=
  fun h => absurd (h ⟨true, 0, 0, 0, []⟩ 0 ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩ 9 ⟨true, [], []⟩) (by decide)
theorem kill_recvExtension_mut2 : ¬ ∀ (s : State) (now : Nat) (r : Req) (sender : Nat) (a : Acts), (recvSigned s now r).accepted = true ∧ (recvExtension_mut2 s sender a).accepted = true :=
  fun h => absurd (h ⟨true, 0, 0, 0, [5]⟩ 0 ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩ 5 ⟨false, [], []⟩) (by decide)
theorem kill_recvExtension_mut3 : ¬ ∀ (s : State) (now : Nat) (r : Req) (sender : Nat) (a : Acts), (recvSigned s now r).accepted = true ∧ (recvExtension_mut3 s sender a).accepted = true :=
  fun h => absurd (h ⟨true, 0, 0, 0, [5]⟩ 0 ⟨true, true, true, 0, 1, 0, ⟨true, [], []⟩⟩ 5 ⟨true, [], []⟩) (by decide)

end WalletV5
