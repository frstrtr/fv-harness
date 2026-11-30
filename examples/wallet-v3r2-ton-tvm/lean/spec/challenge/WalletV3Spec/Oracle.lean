import WalletV3Spec.Model

/-!
# C oracle for the differential fuzzer

One exported function per observable. Arguments, all 64-bit: the stored seqno and subwallet id, the
time, the signature verdict (0 or 1), the message's subwallet id, expiry and seqno, and its shape
(0 well formed, 1 a malformed head, 2 a malformed tail). The message's
outbound list is not passed: `fv_w3_emits` says whether the wallet emits exactly that list (1) or
nothing (0), which `emits_all_or_nothing` proves are the only two cases.
-/

namespace WalletV3

private def go (sq sw now sig msw vu mseq shape : UInt64) : Out :=
  recvExternal ⟨sq.toNat, sw.toNat, 0⟩ now.toNat
    ⟨shape != 1, shape != 2, sig != 0, msw.toNat, vu.toNat, mseq.toNat, [(0, 0)]⟩

@[export fv_w3_exit]
def oracleExit (sq sw now sig msw vu mseq shape : UInt64) : UInt64 :=
  (go sq sw now sig msw vu mseq shape).exit.toUInt64

@[export fv_w3_accepted]
def oracleAccepted (sq sw now sig msw vu mseq shape : UInt64) : UInt64 :=
  if (go sq sw now sig msw vu mseq shape).accepted then 1 else 0

@[export fv_w3_seqno]
def oracleSeqno (sq sw now sig msw vu mseq shape : UInt64) : UInt64 :=
  (go sq sw now sig msw vu mseq shape).state.seqno.toUInt64

@[export fv_w3_emits]
def oracleEmits (sq sw now sig msw vu mseq shape : UInt64) : UInt64 :=
  if (go sq sw now sig msw vu mseq shape).actions = [] then 0 else 1

/-- An internal message (`recvInternal`), for the internal-message steps: its exit code and the seqno after it. -/
@[export fv_w3_internal_exit]
def oracleInternalExit (sq : UInt64) : UInt64 := (recvInternal { seqno := sq.toNat, subwallet := 0, pubkey := 0 }).exit.toUInt64

@[export fv_w3_internal_seqno]
def oracleInternalSeqno (sq : UInt64) : UInt64 := (recvInternal { seqno := sq.toNat, subwallet := 0, pubkey := 0 }).state.seqno.toUInt64

/-- The transaction (`transact`): the compute phase as `go`, then the action phase over up to four sends:
`n` of them, modes packed 8 bits each in `md` (lowest first), values `v0..v3`, forward fees `f0..f3`, with
`avail` the balance the action phase starts from. -/
private def sendsOf (n md v0 v1 v2 v3 f0 f1 f2 f3 : UInt64) : List Send :=
  (List.range (min n.toNat 4)).map (fun i =>
    ⟨md.toNat / 256 ^ i % 256, [v0, v1, v2, v3].getD i 0 |>.toNat, [f0, f1, f2, f3].getD i 0 |>.toNat⟩)

private def tx (sq sw now sig msw vu mseq shape avail n md v0 v1 v2 v3 f0 f1 f2 f3 : UInt64) : Out × Nat :=
  transact ⟨sq.toNat, sw.toNat, 0⟩ now.toNat
    ⟨shape != 1, shape != 2, sig != 0, msw.toNat, vu.toNat, mseq.toNat, [(0, 0)]⟩ avail.toNat
    (sendsOf n md v0 v1 v2 v3 f0 f1 f2 f3)

@[export fv_w3_tx_result]
def oracleTxResult (sq sw now sig msw vu mseq shape avail n md v0 v1 v2 v3 f0 f1 f2 f3 : UInt64) : UInt64 :=
  (tx sq sw now sig msw vu mseq shape avail n md v0 v1 v2 v3 f0 f1 f2 f3).2.toUInt64

@[export fv_w3_tx_seqno]
def oracleTxSeqno (sq sw now sig msw vu mseq shape avail n md v0 v1 v2 v3 f0 f1 f2 f3 : UInt64) : UInt64 :=
  (tx sq sw now sig msw vu mseq shape avail n md v0 v1 v2 v3 f0 f1 f2 f3).1.state.seqno.toUInt64

end WalletV3
