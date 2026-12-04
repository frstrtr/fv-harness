/-!
# Reference model: the standard wallet v3 (revision 2)

What the wallet does with one inbound message, read from its source (ton's `smartcont/wallet-v3-code.fif`,
code cell hash 84dafa44…d599). The persistent data is (seqno, subwallet id, public key). An external
message carries a signature, the subwallet id, an expiry time, a seqno and up to four outbound
messages, each with a send mode.

The Ed25519 check is not modelled: `sigOk` is the verdict of the signature check against the stored
public key over the hash of the signed body, as the binding computes it with the same algorithm. The
statements are about what the wallet does given that verdict.

The body is parsed first: a body shorter than the 512-bit signature plus the three 32-bit fields
fails with exit 9 (cell underflow) before any check. The checks then run in this order, each with its
own exit code: expiry (35), seqno (33), subwallet (34), signature (35). Only after all four does the wallet accept the message (buy gas). It then emits every
outbound message, in order, with its mode, and stores seqno + 1. The seqno is a 32-bit field: storing
2^32 fails after the message was accepted (exit 5), so nothing is emitted and nothing is stored. A
body whose tail is malformed (an outbound message reference without its 8-bit mode, or bits left
after the last message) fails after the accept with exit 9, likewise emitting and storing nothing.
-/

namespace WalletV3

/-- The wallet's persistent data. -/
structure State where
  seqno : Nat
  subwallet : Nat
  pubkey : Nat
  deriving Repr, DecidableEq

/-- An external message as the wallet reads it. `msgs` are the outbound messages, oldest first, each
as (send mode, message). -/
structure Ext where
  /-- The signature and the three 32-bit fields are all present. -/
  headOk : Bool
  /-- Every outbound message reference has its mode, and nothing follows the last one. -/
  tailOk : Bool
  sigOk : Bool
  subwallet : Nat
  validUntil : Nat
  seqno : Nat
  msgs : List (Nat × Nat)
  deriving Repr, DecidableEq

/-- What one message does: the exit code, whether the wallet accepted it (bought gas), the actions
it emitted, and the persistent data afterwards. -/
structure Out where
  exit : Nat
  accepted : Bool
  actions : List (Nat × Nat)
  state : State
  deriving Repr, DecidableEq

/-- An external message at time `now`. -/
def recvExternal (s : State) (now : Nat) (m : Ext) : Out :=
  if m.headOk = false then ⟨9, false, [], s⟩
  else if m.validUntil ≤ now then ⟨35, false, [], s⟩
  else if m.seqno ≠ s.seqno then ⟨33, false, [], s⟩
  else if m.subwallet ≠ s.subwallet then ⟨34, false, [], s⟩
  else if m.sigOk = false then ⟨35, false, [], s⟩
  else if m.tailOk = false then ⟨9, true, [], s⟩
  else if 2 ^ 32 ≤ s.seqno + 1 then ⟨5, true, [], s⟩
  else ⟨0, true, m.msgs, { s with seqno := s.seqno + 1 }⟩

/-- An internal message: the wallet does nothing with it. -/
def recvInternal (s : State) : Out := ⟨0, true, [], s⟩

/-- The get-methods `seqno` and `get_public_key`. -/
def getSeqno (s : State) : Nat := s.seqno
def getPublicKey (s : State) : Nat := s.pubkey

/-- A sequence of external messages, oldest first, each at its own time. -/
def run (s : State) (evs : List (Nat × Ext)) : State :=
  evs.foldl (fun t e => (recvExternal t e.1 e.2).state) s

end WalletV3

/-!
## The action phase (after the compute phase above)

Recorded on the pinned emulator before this model was written: the
action phase performs the sends the compute phase emitted, in order. A send needs, without +1, its
forward fee to fit inside its value and its value to fit the balance left; with +1 (pay fees separately),
value + fee must fit; with +128 it takes the whole balance left, which must cover its fee. A send that does
not fit fails the whole phase with result 37, unless it has +2 (ignore errors), in which case it is skipped.
When the phase fails, the compute phase's new persistent data is discarded (the state stays as it was), the
emitted list is still the compute phase's, and gas is paid. +16 changes nothing for an external. The model
debits a +64 send its full value; the emulator debits a +64 send without +1 its value less the compute phase's
gas fees (crypto/block/transaction.cpp :2948-2965, ton v2026.10). The binding makes no send whose fit depends
on that difference, and never puts a +64 send at its own fee boundary. The balance the phase starts from is
the account's less gas and the import fee.
-/

namespace WalletV3

/-- One send as the action phase sees it: its mode, its value and its forward fee (from the config's
message forward prices and the message's size). -/
structure Send where
  mode : Nat
  value : Nat
  fee : Nat
  deriving Repr, DecidableEq

/-- The balance left after this send, or none if it does not fit. -/
def perform (avail : Nat) (x : Send) : Option Nat :=
  if x.mode % 256 / 128 % 2 = 1 then (if x.fee ≤ avail then some 0 else none)
  else if x.mode % 2 = 1 then (if x.value + x.fee ≤ avail then some (avail - x.value - x.fee) else none)
  else if x.fee ≤ x.value ∧ x.value ≤ avail then some (avail - x.value) else none

/-- The action phase's result code: 0, or 37 when a send without +2 does not fit. -/
def actionPhase (avail : Nat) : List Send → Nat
  | [] => 0
  | x :: xs =>
    match perform avail x with
    | some a => actionPhase a xs
    | none => if x.mode % 4 / 2 = 1 then actionPhase avail xs else 37

/-- A transaction: the compute phase (`recvExternal`), then, when it completed, the action phase over the
sends it emitted (`sends` gives their values and fees, in the same order). On an action-phase failure the
new persistent data is discarded. Returns the outcome and the action phase's result code. -/
def transact (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List Send) : Out × Nat :=
  if (recvExternal s now m).exit = 0 ∧ (recvExternal s now m).accepted = true then
    (if actionPhase avail sends = 0 then (recvExternal s now m, 0)
     else ({ recvExternal s now m with state := s }, actionPhase avail sends))
  else (recvExternal s now m, 0)

end WalletV3
