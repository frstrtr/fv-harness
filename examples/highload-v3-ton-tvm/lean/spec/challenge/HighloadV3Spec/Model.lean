/-!
# Reference model: highload wallet v3

Read from ton-blockchain/highload-wallet-contract-v3 at 3d284374 (`contracts/highload-wallet-v3.func`;
code cell hash 11acad79…8525). Persistent data: public key, subwallet id, two sets of processed query
ids (`old`, `queries`; a query id is (shift, bit)), the last clean time and the timeout.

An external message: a reference to the signed inner cell and a 512-bit signature over its hash. In
order:
1. the body must be exactly that (else exit 9, nothing accepted);
2. the clean-up (in memory): if `lastClean < now - timeout`, then `old := queries`, `queries := ∅`, and
   if also `lastClean < now - 2*timeout`, `old := ∅`; `lastClean := now`;
3. the signature (33); the inner cell must parse exactly (else 9); subwallet id (34); timeout (38);
   `now - timeout < createdAt ≤ now` (35); the query must not be in `old` nor in `queries` (36);
   reading bit 1023 of a shift that is present fails (9, a 1023-bit cell), and building the cell for
   bit 1023 of a new shift overflows (8); all before the accept;
4. accept; the query is added to `queries`; the new data is stored and **committed**;
5. then the message to send is checked: an external-out header, a source address other than addr_none
   or a state-init fail with 37, after the commit: the query stays recorded, nothing is sent; a bounced
   flag ends the transaction successfully with nothing sent; otherwise it is sent with mode | 2.
Every failure before the accept changes nothing.
-/

namespace HighloadV3

abbrev Q := Nat × Nat

structure State where
  pubkey : Nat
  subwallet : Nat
  old : List Q
  queries : List Q
  lastClean : Nat
  timeout : Nat
  deriving Repr, DecidableEq

/-- The message to send: well formed (0), an external-out header (1), a source address (2), a
state-init (3), the bounced flag (4). -/
structure Ext where
  headOk : Bool
  sigOk : Bool
  innerOk : Bool
  subwallet : Nat
  shift : Nat
  bit : Nat
  createdAt : Nat
  timeout : Nat
  mode : Nat
  kind : Nat
  deriving Repr, DecidableEq

structure Out where
  exit : Nat
  accepted : Bool
  sends : List Nat
  state : State
  deriving Repr, DecidableEq

def hasShift (l : List Q) (sh : Nat) : Bool := l.any (fun q => q.1 == sh)

def clean (s : State) (now : Nat) : State :=
  if s.lastClean + s.timeout < now then
    { s with old := if s.lastClean + 2 * s.timeout < now then [] else s.queries, queries := [], lastClean := now }
  else s

/-- The query (shift, bit). -/
def q (m : Ext) : Q := (m.shift, m.bit)

/-- Reading bit 1023 of a shift present in `old` (a 1023-bit cell) fails. -/
def edgeOld (s : State) (now : Nat) (m : Ext) : Bool := m.bit == 1023 && hasShift (clean s now).old m.shift
/-- The query was processed (in `old`). -/
def seenOld (s : State) (now : Nat) (m : Ext) : Bool := decide (q m ∈ (clean s now).old)
/-- Reading bit 1023 of a shift present in `queries` fails. -/
def edgeNew (s : State) (now : Nat) (m : Ext) : Bool := m.bit == 1023 && hasShift (clean s now).queries m.shift
/-- The query was processed (in `queries`). -/
def seenNew (s : State) (now : Nat) (m : Ext) : Bool := decide (q m ∈ (clean s now).queries)
/-- The state stored by an accepted external: cleaned, with the query added. -/
def stored (s : State) (now : Nat) (m : Ext) : State := { clean s now with queries := q m :: (clean s now).queries }

/-- The exit code of the first check that fails before the accept, or none. -/
def verdict (s : State) (now : Nat) (m : Ext) : Option Nat :=
  if m.headOk = false then some 9
  else if m.sigOk = false then some 33
  else if m.innerOk = false then some 9
  else if m.subwallet ≠ s.subwallet then some 34
  else if m.timeout ≠ s.timeout then some 38
  else if m.createdAt + s.timeout ≤ now then some 35
  else if now < m.createdAt then some 35
  else if edgeOld s now m = true then some 9
  else if seenOld s now m = true then some 36
  else if edgeNew s now m = true then some 9
  else if seenNew s now m = true then some 36
  else if m.bit = 1023 then some 8
  else none

/-- After the accept and the commit: the message check (37), a bounced message (nothing sent), or the send. -/
def afterCommit (m : Ext) : Nat × List Nat :=
  if m.kind = 1 ∨ m.kind = 2 ∨ m.kind = 3 then (37, [])
  else if m.kind = 4 then (0, [])
  else (0, [m.mode ||| 2])

def recvExternal (s : State) (now : Nat) (m : Ext) : Out :=
  match verdict s now m with
  | some e => ⟨e, false, [], s⟩
  | none => ⟨(afterCommit m).1, true, (afterCommit m).2, stored s now m⟩

def run (s : State) (evs : List (Nat × Ext)) : State :=
  evs.foldl (fun t e => (recvExternal t e.1 e.2).state) s

end HighloadV3
