import WalletV4R2Spec.Model

/-!
# C oracle for the differential fuzzer

The plugin set is passed as an 8-bit mask over the generator's eight plugin addresses. Externals
(`fv_v4_x_*`): seqno, subwallet, plugin mask, now, head ok, signature verdict, and the message's
subwallet, valid_until, seqno, op (256: none), arguments ok, plugin, number of references. Internals
(`fv_v4_i_*`): seqno, subwallet, plugin mask, bounced, short, op (0 plug, 1 dstr, 2 other), sender
(8: not one of the eight), enough, bounce. Each returns the exit code, accepted, the new seqno, the new
plugin mask, and the sends as their kind (0 none, 1 body, 2 deploy, 3 notify install, 4 notify remove,
5 funds, 6 destructed) and count.
-/

namespace WalletV4

def ofMask (m : Nat) : List Nat := (List.range 8).filter (fun i => m.testBit i)

def toMask (l : List Nat) : Nat := l.foldl (fun a p => a ||| (1 <<< p)) 0

def kindOf : List Send → Nat
  | [] => 0
  | Send.body _ :: _ => 1
  | Send.deploy _ :: _ => 2
  | Send.notifyInstall _ :: _ => 3
  | Send.notifyRemove _ :: _ => 4
  | Send.funds _ :: _ => 5
  | Send.destructed _ :: _ => 6

private def x (sq sw pm now ho sig msw vu ms op ao pl ns : UInt64) : Out :=
  recvExternal ⟨sq.toNat, sw.toNat, 0, ofMask pm.toNat⟩ now.toNat
    ⟨ho != 0, sig != 0, msw.toNat, vu.toNat, ms.toNat, op.toNat, ao != 0, pl.toNat, ns.toNat⟩

private def i (sq sw pm bd sh op se en bo : UInt64) : Out :=
  recvInternal ⟨sq.toNat, sw.toNat, 0, ofMask pm.toNat⟩ ⟨bd != 0, sh != 0, op.toNat, se.toNat, en != 0, bo != 0⟩

@[export fv_v4_x_exit] def xExit (sq sw pm now ho sig msw vu ms op ao pl ns : UInt64) : UInt64 :=
  (x sq sw pm now ho sig msw vu ms op ao pl ns).exit.toUInt64
@[export fv_v4_x_accepted] def xAcc (sq sw pm now ho sig msw vu ms op ao pl ns : UInt64) : UInt64 :=
  if (x sq sw pm now ho sig msw vu ms op ao pl ns).accepted then 1 else 0
@[export fv_v4_x_seqno] def xSeq (sq sw pm now ho sig msw vu ms op ao pl ns : UInt64) : UInt64 :=
  (x sq sw pm now ho sig msw vu ms op ao pl ns).state.seqno.toUInt64
@[export fv_v4_x_plugins] def xPl (sq sw pm now ho sig msw vu ms op ao pl ns : UInt64) : UInt64 :=
  (toMask (x sq sw pm now ho sig msw vu ms op ao pl ns).state.plugins).toUInt64
@[export fv_v4_x_send_kind] def xSk (sq sw pm now ho sig msw vu ms op ao pl ns : UInt64) : UInt64 :=
  (kindOf (x sq sw pm now ho sig msw vu ms op ao pl ns).sends).toUInt64
@[export fv_v4_x_send_count] def xSc (sq sw pm now ho sig msw vu ms op ao pl ns : UInt64) : UInt64 :=
  (x sq sw pm now ho sig msw vu ms op ao pl ns).sends.length.toUInt64

@[export fv_v4_i_exit] def iExit (sq sw pm bd sh op se en bo : UInt64) : UInt64 :=
  (i sq sw pm bd sh op se en bo).exit.toUInt64
@[export fv_v4_i_seqno] def iSeq (sq sw pm bd sh op se en bo : UInt64) : UInt64 :=
  (i sq sw pm bd sh op se en bo).state.seqno.toUInt64
@[export fv_v4_i_plugins] def iPl (sq sw pm bd sh op se en bo : UInt64) : UInt64 :=
  (toMask (i sq sw pm bd sh op se en bo).state.plugins).toUInt64
@[export fv_v4_i_send_kind] def iSk (sq sw pm bd sh op se en bo : UInt64) : UInt64 :=
  (kindOf (i sq sw pm bd sh op se en bo).sends).toUInt64
@[export fv_v4_i_send_count] def iSc (sq sw pm bd sh op se en bo : UInt64) : UInt64 :=
  (i sq sw pm bd sh op se en bo).sends.length.toUInt64

/-- The transaction (`transact`) of an external: the compute phase as `x`, then the action phase over up to
four sends (op 0's: `n` of them, modes packed 8 bits each in `md`, values `v0..v3`, forward fees `f0..f3`),
with `avail` the balance the action phase starts from. -/
private def sendsOf (n md v0 v1 v2 v3 f0 f1 f2 f3 : UInt64) : List ASend :=
  (List.range (min n.toNat 4)).map (fun i =>
    ⟨md.toNat / 256 ^ i % 256, [v0, v1, v2, v3].getD i 0 |>.toNat, [f0, f1, f2, f3].getD i 0 |>.toNat⟩)

private def tx (sq sw pm now ho sig msw vu ms op ao pl ns avail n md v0 v1 v2 v3 f0 f1 f2 f3 : UInt64) : Out × Nat :=
  transact ⟨sq.toNat, sw.toNat, 0, ofMask pm.toNat⟩ now.toNat
    ⟨ho != 0, sig != 0, msw.toNat, vu.toNat, ms.toNat, op.toNat, ao != 0, pl.toNat, ns.toNat⟩ avail.toNat
    (sendsOf n md v0 v1 v2 v3 f0 f1 f2 f3)

@[export fv_v4_tx_result] def txResult (sq sw pm now ho sig msw vu ms op ao pl ns avail n md v0 v1 v2 v3 f0 f1 f2 f3 : UInt64) : UInt64 :=
  (tx sq sw pm now ho sig msw vu ms op ao pl ns avail n md v0 v1 v2 v3 f0 f1 f2 f3).2.toUInt64
@[export fv_v4_tx_seqno] def txSeq (sq sw pm now ho sig msw vu ms op ao pl ns avail n md v0 v1 v2 v3 f0 f1 f2 f3 : UInt64) : UInt64 :=
  (tx sq sw pm now ho sig msw vu ms op ao pl ns avail n md v0 v1 v2 v3 f0 f1 f2 f3).1.state.seqno.toUInt64
@[export fv_v4_tx_plugins] def txPl (sq sw pm now ho sig msw vu ms op ao pl ns avail n md v0 v1 v2 v3 f0 f1 f2 f3 : UInt64) : UInt64 :=
  (toMask (tx sq sw pm now ho sig msw vu ms op ao pl ns avail n md v0 v1 v2 v3 f0 f1 f2 f3).1.state.plugins).toUInt64

end WalletV4
