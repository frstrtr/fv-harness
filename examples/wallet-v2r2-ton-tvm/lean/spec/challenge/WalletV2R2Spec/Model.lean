/-!
# Reference model: the standard wallet v2 (revision 2)

Read from ton's `smartcont/new-wallet-v2.fif` (code cell hash fe9530d3…53f1). Persistent data: (seqno,
public key). An external message carries a signature, a seqno and an expiry time and up to four outbound messages, each with a
send mode. The body's head is parsed first (exit 9 if it is short); the checks run in this order: expiry (35), seqno (33), signature (34).
Only then does the wallet accept the message; it emits the messages in order and stores seqno + 1 (exit 5
at 2^32 - 1, after the accept). A malformed tail fails after the accept with exit 9. In every failure after
the accept nothing is emitted or stored. `sigOk` is the binding's Ed25519 verdict (as for wallet v3).
-/

namespace WalletV2

structure State where
  seqno : Nat
  pubkey : Nat
  deriving Repr, DecidableEq

structure Ext where
  headOk : Bool
  tailOk : Bool
  sigOk : Bool
  validUntil : Nat
  seqno : Nat
  msgs : List (Nat × Nat)
  deriving Repr, DecidableEq

structure Out where
  exit : Nat
  accepted : Bool
  actions : List (Nat × Nat)
  state : State
  deriving Repr, DecidableEq

def recvExternal (s : State) (now : Nat) (m : Ext) : Out :=
  if m.headOk = false then ⟨9, false, [], s⟩
  else if m.validUntil ≤ now then ⟨35, false, [], s⟩
  else if m.seqno ≠ s.seqno then ⟨33, false, [], s⟩
  else if m.sigOk = false then ⟨34, false, [], s⟩
  else if m.tailOk = false then ⟨9, true, [], s⟩
  else if 2 ^ 32 ≤ s.seqno + 1 then ⟨5, true, [], s⟩
  else ⟨0, true, m.msgs, { s with seqno := s.seqno + 1 }⟩

def recvInternal (s : State) : Out := ⟨0, true, [], s⟩
def getSeqno (s : State) : Nat := s.seqno
def getPublicKey (s : State) : Nat := s.pubkey

def run (s : State) (evs : List (Nat × Ext)) : State :=
  evs.foldl (fun t e => (recvExternal t e.1 e.2).state) s

end WalletV2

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

namespace WalletV2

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

end WalletV2
