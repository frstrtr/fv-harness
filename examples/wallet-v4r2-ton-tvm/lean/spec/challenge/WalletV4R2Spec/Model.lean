/-!
# Reference model: wallet v4 r2

Read from ton-blockchain/wallet-contract at 4111fd9e (`func/wallet-v4-code.fc`, which pins FunC 0.2.0;
code cell hash feb5ff68…d5c0). The source is described here, not copied. Persistent data: seqno,
subwallet id, public key, the set of installed plugins (addresses).

An external message: a 512-bit signature, then the subwallet id, valid_until and seqno (32 bits each),
then an op byte and its arguments. In order:
1. the three fields must be there (else 9); valid_until must be after now (36); seqno (33); subwallet
   id (34); the signature over the rest of the body (35);
2. accept; seqno + 1 is stored and **committed** (a seqno of 2^32 - 1 cannot be stored: exit 5,
   nothing changes);
3. the op byte: missing (9); 0: one send per reference, with the mode byte before it (a reference
   without its mode byte: 9; bits after the last reference are ignored); 1: deploy a plugin from a
   state-init and record it; 2: record a plugin and notify it; 3: remove a plugin and notify it
   (1 and 2 on a recorded plugin, 3 on one not recorded: 39; arguments that do not parse: 9); any
   other op: nothing more. A failure after the commit keeps the increment and sends nothing.

An internal message: bounced, a body shorter than 32 bits, an op other than "plug" or "dstr", or a
sender that is not a recorded plugin: nothing. From a recorded plugin, "plug" (request funds): when
the balance before the message covers the amount, it is sent to the plugin (mode 64), else exit 80
and nothing changes; "dstr": the plugin is removed and, if the message may bounce, answered (mode 64).
-/

namespace WalletV4

structure State where
  seqno : Nat
  subwallet : Nat
  key : Nat
  plugins : List Nat
  deriving Repr, DecidableEq

/-- An external. `op` 256: the op byte is missing; `argsOk`: the op's arguments parse (op 0: every
reference has its mode byte); `plugin`: the plugin address of ops 1–3; `nsends`: the references of op 0. -/
structure Ext where
  headOk : Bool
  sigOk : Bool
  subwallet : Nat
  validUntil : Nat
  seqno : Nat
  op : Nat
  argsOk : Bool
  plugin : Nat
  nsends : Nat
  deriving Repr, DecidableEq

/-- An internal. `op` 0: "plug", 1: "dstr", 2: another op; `enough`: the balance before the message
covers the requested amount; `bounce`: the message may bounce. -/
structure IntMsg where
  bounced : Bool
  short : Bool
  op : Nat
  sender : Nat
  enough : Bool
  bounce : Bool
  deriving Repr, DecidableEq

inductive Send where
  | body (i : Nat)
  | deploy (p : Nat)
  | notifyInstall (p : Nat)
  | notifyRemove (p : Nat)
  | funds (p : Nat)
  | destructed (p : Nat)
  deriving Repr, DecidableEq

structure Out where
  exit : Nat
  accepted : Bool
  sends : List Send
  state : State
  deriving Repr, DecidableEq

/-- The exit code of the first check before the accept that fails, or none. -/
def verdict (s : State) (now : Nat) (m : Ext) : Option Nat :=
  if m.headOk = false then some 9
  else if m.validUntil ≤ now then some 36
  else if m.seqno ≠ s.seqno then some 33
  else if m.subwallet ≠ s.subwallet then some 34
  else if m.sigOk = false then some 35
  else none

/-- The committed state: seqno + 1. -/
def bump (s : State) : State := { s with seqno := s.seqno + 1 }

/-- After the commit: the exit code, the sends and the state. -/
def afterCommit (s : State) (m : Ext) : Nat × List Send × State :=
  if m.op = 256 then (9, [], bump s)
  else if 4 ≤ m.op then (0, [], bump s)
  else if m.argsOk = false then (9, [], bump s)
  else if m.op = 0 then (0, (List.range m.nsends).map Send.body, bump s)
  else if m.op = 3 then
    (if m.plugin ∈ s.plugins then (0, [Send.notifyRemove m.plugin], { bump s with plugins := s.plugins.filter (· ≠ m.plugin) })
     else (39, [], bump s))
  else if m.plugin ∈ s.plugins then (39, [], bump s)
  else if m.op = 1 then (0, [Send.deploy m.plugin], { bump s with plugins := m.plugin :: s.plugins })
  else (0, [Send.notifyInstall m.plugin], { bump s with plugins := m.plugin :: s.plugins })

def recvExternal (s : State) (now : Nat) (m : Ext) : Out :=
  match verdict s now m with
  | some e => ⟨e, false, [], s⟩
  | none =>
    if s.seqno + 1 < 2 ^ 32 then ⟨(afterCommit s m).1, true, (afterCommit s m).2.1, (afterCommit s m).2.2⟩
    else ⟨5, true, [], s⟩

def recvInternal (s : State) (i : IntMsg) : Out :=
  if i.bounced = true ∨ i.short = true ∨ i.op = 2 ∨ i.sender ∉ s.plugins then ⟨0, true, [], s⟩
  else if i.op = 0 then (if i.enough = true then ⟨0, true, [Send.funds i.sender], s⟩ else ⟨80, true, [], s⟩)
  else ⟨0, true, (if i.bounce = true then [Send.destructed i.sender] else []), { s with plugins := s.plugins.filter (· ≠ i.sender) }⟩

/-- An event: an external at a time, or an internal. -/
inductive Ev where
  | ext (now : Nat) (m : Ext)
  | int (i : IntMsg)

def step (s : State) : Ev → State
  | .ext now m => (recvExternal s now m).state
  | .int i => (recvInternal s i).state

def run (s : State) (evs : List Ev) : State := evs.foldl step s

end WalletV4

/-!
## The action phase (after the compute phase above)

Recorded on the pinned emulator before this model was written: the
action phase performs the sends the compute phase emitted, in order. A send needs, without +1, its
forward fee to fit inside its value and its value to fit the balance left; with +1 (pay fees separately),
value + fee must fit; with +128 it takes the whole balance left, which must cover its fee. A send that does
not fit fails the whole phase with result 37, unless it has +2 (ignore errors), in which case it is skipped.
When the phase fails, the compute phase's new persistent data is discarded (the state stays as it was), the
emitted list is still the compute phase's, and gas is paid. Wallet v4 r2 commits the incremented seqno
before its sends: an action-phase failure discards it all the same (measured on the pinned emulator). +16
changes nothing for an external. The model debits a +64 send its full value; the emulator debits a +64 send
without +1 its value less the compute phase's gas fees (crypto/block/transaction.cpp :2948-2965, ton
v2026.10). The binding makes no send whose fit depends on that difference, and never puts a +64 send at its
own fee boundary. The balance the phase starts from is the account's less gas and the import fee.
-/

namespace WalletV4

/-- One send as the action phase sees it: its mode, its value and its forward fee (from the config's
message forward prices and the message's size). -/
structure ASend where
  mode : Nat
  value : Nat
  fee : Nat
  deriving Repr, DecidableEq

/-- The balance left after this send, or none if it does not fit. -/
def perform (avail : Nat) (x : ASend) : Option Nat :=
  if x.mode % 256 / 128 % 2 = 1 then (if x.fee ≤ avail then some 0 else none)
  else if x.mode % 2 = 1 then (if x.value + x.fee ≤ avail then some (avail - x.value - x.fee) else none)
  else if x.fee ≤ x.value ∧ x.value ≤ avail then some (avail - x.value) else none

/-- The action phase's result code: 0, or 37 when a send without +2 does not fit. -/
def actionPhase (avail : Nat) : List ASend → Nat
  | [] => 0
  | x :: xs =>
    match perform avail x with
    | some a => actionPhase a xs
    | none => if x.mode % 4 / 2 = 1 then actionPhase avail xs else 37

/-- A transaction: the compute phase (`recvExternal`), then, when it completed, the action phase over the
sends it emitted (`sends` gives their values and fees, in the same order). On an action-phase failure the
new persistent data is discarded. Returns the outcome and the action phase's result code. -/
def transact (s : State) (now : Nat) (m : Ext) (avail : Nat) (sends : List ASend) : Out × Nat :=
  if (recvExternal s now m).exit = 0 ∧ (recvExternal s now m).accepted = true then
    (if actionPhase avail sends = 0 then (recvExternal s now m, 0)
     else ({ recvExternal s now m with state := s }, actionPhase avail sends))
  else (recvExternal s now m, 0)

end WalletV4
