/-!
# Reference model: wallet v5 r1 (W5)

Read from tonkeeper/w5 (`wallet-contract-v5`) at 88557ebc (`contracts/wallet_v5.fc`, MIT; code cell
hash 20834b7b…). Persistent data: whether signatures are allowed, seqno, wallet id, public key, the
set of extensions (address hashes in the wallet's workchain).

A signed request (an external with the prefix "sign", or an internal with the prefix "sint"): the
signature, then 135 for an external (an internal with a bad signature is ignored); 132 when signatures
are disallowed and there are extensions; seqno (133); wallet id (134); valid_until after now (136).
Then the seqno is incremented and signatures are allowed again; an external is accepted first and
**commits** that, so a later failure keeps it and sends nothing (an internal's failure changes
nothing). A seqno of 2^32 - 1 cannot be stored (exit 5).
An internal with the prefix "extn" from a recorded extension (in the wallet's workchain) runs actions
as an extension; from any other address, and any other internal, does nothing.
Actions: the c5 list, checked first (every entry a send_msg action, else 9; for an external every
send mode has the ignore-errors bit, else 137), then the extended actions in order: add an extension
(another workchain 145, already recorded 139), remove one (145, not recorded 140, the last one while
signatures are disallowed 144), set whether signatures are allowed (only an extension 146, the same
value 143, disallow with no extensions 142), anything else 141. The external's prefix is checked
first (138), and a body without its fields gives 9.
-/

namespace WalletV5

structure State where
  sigAllowed : Bool
  seqno : Nat
  walletId : Nat
  key : Nat
  exts : List Nat
  deriving Repr, DecidableEq

/-- An extended action; address 8 is in another workchain. -/
inductive XAct where
  | add (a : Nat)
  | remove (a : Nat)
  | setSig (allow : Bool)
  | unsupported
  deriving Repr, DecidableEq

/-- The actions of a request: the c5 list (`c5ok`: every entry a send_msg action; `modes`: the send
modes, in order) and the extended actions. -/
structure Acts where
  c5ok : Bool
  modes : List Nat
  xs : List XAct
  deriving Repr, DecidableEq

structure Req where
  prefixOk : Bool
  headOk : Bool
  sigOk : Bool
  walletId : Nat
  validUntil : Nat
  seqno : Nat
  acts : Acts
  deriving Repr, DecidableEq

structure Out where
  exit : Nat
  accepted : Bool
  sends : List Nat
  state : State
  deriving Repr, DecidableEq

def checkC5 (a : Acts) (external : Bool) : Option Nat :=
  if a.c5ok = false then some 9
  else if external = true ∧ a.modes.any (fun m => m % 4 < 2) then some 137
  else none

def xstep (s : State) (byExtension : Bool) : XAct → Except Nat State
  | .add a => if a = 8 then .error 145 else if a ∈ s.exts then .error 139 else .ok { s with exts := a :: s.exts }
  | .remove a =>
    if a = 8 then .error 145 else if a ∉ s.exts then .error 140
    else if s.exts.filter (· ≠ a) = [] ∧ s.sigAllowed = false then .error 144
    else .ok { s with exts := s.exts.filter (· ≠ a) }
  | .setSig b =>
    if byExtension = false then .error 146 else if b = s.sigAllowed then .error 143
    else if b = false ∧ s.exts = [] then .error 142 else .ok { s with sigAllowed := b }
  | .unsupported => .error 141

def xrun (s : State) (byExtension : Bool) : List XAct → Except Nat State
  | [] => .ok s
  | x :: xs => match xstep s byExtension x with
    | .error e => .error e
    | .ok t => xrun t byExtension xs

def actions (s : State) (external byExtension : Bool) (a : Acts) : Except Nat (State × List Nat) :=
  match checkC5 a external with
  | some e => .error e
  | none => match xrun s byExtension a.xs with
    | .error e => .error e
    | .ok t => .ok (t, a.modes)

/-- The checks after the signature, in order. -/
def sverdict (s : State) (now : Nat) (r : Req) : Option Nat :=
  if s.sigAllowed = false ∧ s.exts ≠ [] then some 132
  else if r.seqno ≠ s.seqno then some 133
  else if r.walletId ≠ s.walletId then some 134
  else if r.validUntil ≤ now then some 136
  else none

def signed (s : State) : State := { s with sigAllowed := true, seqno := s.seqno + 1 }

def recvExternal (s : State) (now : Nat) (r : Req) : Out :=
  if r.prefixOk = false then ⟨138, false, [], s⟩
  else if r.headOk = false then ⟨9, false, [], s⟩
  else if r.sigOk = false then ⟨135, false, [], s⟩
  else match sverdict s now r with
    | some e => ⟨e, false, [], s⟩
    | none =>
      if s.seqno + 1 < 2 ^ 32 then
        match actions (signed s) true false r.acts with
        | .error e => ⟨e, true, [], signed s⟩
        | .ok (t, ms) => ⟨0, true, ms, t⟩
      else ⟨5, true, [], s⟩

/-- A signed internal; `headOk` false: the body is shorter than the signed fields (ignored). -/
def recvSigned (s : State) (now : Nat) (r : Req) : Out :=
  if r.headOk = false ∨ r.sigOk = false then ⟨0, true, [], s⟩
  else match sverdict s now r with
    | some e => ⟨e, true, [], s⟩
    | none =>
      if s.seqno + 1 < 2 ^ 32 then
        match actions (signed s) false false r.acts with
        | .error e => ⟨e, true, [], s⟩
        | .ok (t, ms) => ⟨0, true, ms, t⟩
      else ⟨5, true, [], s⟩

/-- An "extn" internal from `sender` (8: another workchain). -/
def recvExtension (s : State) (sender : Nat) (a : Acts) : Out :=
  if sender = 8 ∨ sender ∉ s.exts then ⟨0, true, [], s⟩
  else match actions s false true a with
    | .error e => ⟨e, true, [], s⟩
    | .ok (t, ms) => ⟨0, true, ms, t⟩

inductive Ev where
  | ext (now : Nat) (r : Req)
  | sint (now : Nat) (r : Req)
  | extn (sender : Nat) (a : Acts)
  | other

def step (s : State) : Ev → State
  | .ext now r => (recvExternal s now r).state
  | .sint now r => (recvSigned s now r).state
  | .extn sender a => (recvExtension s sender a).state
  | .other => s

def run (s : State) (evs : List Ev) : State := evs.foldl step s

/-- The wallet can still be controlled: signatures are allowed, or there is an extension. -/
def live (s : State) : Prop := s.sigAllowed = true ∨ s.exts ≠ []

end WalletV5
