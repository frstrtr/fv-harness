import WalletV5R1Spec.Model

/-!
# C oracle for the differential fuzzer

Every function takes: kind (0 external, 1 signed internal, 2 extension action, 3 any other internal), the state (signatures
allowed, seqno, wallet id, extension mask over the generator's eight addresses), now, the request's
prefix ok, head ok, signature verdict, wallet id, valid_until, seqno, the actions (c5 ok, the send
modes as count | mode i << (3 + 8 i), the extended actions as count | (kind | arg << 2) << (2 + 8 i)
with kind 0 add, 1 remove, 2 set signatures allowed, 3 unsupported) and the sender of an extension
action (8: another workchain). Results: exit code, accepted, seqno, signatures allowed, extension mask,
number of sends (the request's c5 list, in order, when it is sent).
-/

namespace WalletV5

def ofMask (m : Nat) : List Nat := (List.range 8).filter (fun i => m.testBit i)

def toMask (l : List Nat) : Nat := l.foldl (fun a p => a ||| (1 <<< p)) 0

def modesOf (e : Nat) : List Nat := (List.range (e % 8)).map (fun i => (e >>> (3 + 8 * i)) % 256)

def xOf (c : Nat) : XAct :=
  match c % 4 with
  | 0 => .add (c >>> 2)
  | 1 => .remove (c >>> 2)
  | 2 => .setSig (c >>> 2 != 0)
  | _ => .unsupported

def xsOf (e : Nat) : List XAct := (List.range (e % 4)).map (fun i => xOf ((e >>> (2 + 8 * i)) % 256))

private def go (k sg sq wid em now pre hd so rw vu rs c5 md xs snd : UInt64) : Out :=
  let s : State := ⟨sg != 0, sq.toNat, wid.toNat, 0, ofMask em.toNat⟩
  let a : Acts := ⟨c5 != 0, modesOf md.toNat, xsOf xs.toNat⟩
  let r : Req := ⟨pre != 0, hd != 0, so != 0, rw.toNat, vu.toNat, rs.toNat, a⟩
  if k = 0 then recvExternal s now.toNat r
  else if k = 1 then recvSigned s now.toNat r
  else if k = 2 then recvExtension s snd.toNat a
  else ⟨0, true, [], s⟩   -- any other internal (`Ev.other`)

@[export fv_w5_exit] def oExit (k sg sq wid em now pre hd so rw vu rs c5 md xs snd : UInt64) : UInt64 :=
  (go k sg sq wid em now pre hd so rw vu rs c5 md xs snd).exit.toUInt64
@[export fv_w5_accepted] def oAcc (k sg sq wid em now pre hd so rw vu rs c5 md xs snd : UInt64) : UInt64 :=
  if (go k sg sq wid em now pre hd so rw vu rs c5 md xs snd).accepted then 1 else 0
@[export fv_w5_seqno] def oSeq (k sg sq wid em now pre hd so rw vu rs c5 md xs snd : UInt64) : UInt64 :=
  (go k sg sq wid em now pre hd so rw vu rs c5 md xs snd).state.seqno.toUInt64
@[export fv_w5_sig] def oSig (k sg sq wid em now pre hd so rw vu rs c5 md xs snd : UInt64) : UInt64 :=
  if (go k sg sq wid em now pre hd so rw vu rs c5 md xs snd).state.sigAllowed then 1 else 0
@[export fv_w5_exts] def oExts (k sg sq wid em now pre hd so rw vu rs c5 md xs snd : UInt64) : UInt64 :=
  (toMask (go k sg sq wid em now pre hd so rw vu rs c5 md xs snd).state.exts).toUInt64
@[export fv_w5_sends] def oSends (k sg sq wid em now pre hd so rw vu rs c5 md xs snd : UInt64) : UInt64 :=
  (go k sg sq wid em now pre hd so rw vu rs c5 md xs snd).sends.length.toUInt64

end WalletV5
