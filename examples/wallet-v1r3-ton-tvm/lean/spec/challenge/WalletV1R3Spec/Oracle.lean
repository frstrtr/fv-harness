import WalletV1R3Spec.Model

/-! C oracle: arguments (sq, now, sig, mseq, shape, nmsgs), all 64-bit; shape 0 well formed, 1 a malformed head,
2 a malformed tail. -/

namespace WalletV1

private def go (sq now sig mseq shape nmsgs : UInt64) : Out :=
  recvExternal ⟨sq.toNat, 0⟩ now.toNat ⟨shape != 1, shape != 2, sig != 0, mseq.toNat, List.replicate nmsgs.toNat (0, 0)⟩

@[export fv_v1r3_exit]
def oracleExit (sq now sig mseq shape nmsgs : UInt64) : UInt64 := (go sq now sig mseq shape nmsgs).exit.toUInt64
@[export fv_v1r3_accepted]
def oracleAccepted (sq now sig mseq shape nmsgs : UInt64) : UInt64 := if (go sq now sig mseq shape nmsgs).accepted then 1 else 0
@[export fv_v1r3_seqno]
def oracleSeqno (sq now sig mseq shape nmsgs : UInt64) : UInt64 := (go sq now sig mseq shape nmsgs).state.seqno.toUInt64
@[export fv_v1r3_emits]
def oracleEmits (sq now sig mseq shape nmsgs : UInt64) : UInt64 := if (go sq now sig mseq shape nmsgs).actions = [] then 0 else 1

/-- An internal message (`recvInternal`), for the internal-message steps: its exit code and the seqno after it. -/
@[export fv_v1r3_internal_exit]
def oracleInternalExit (sq : UInt64) : UInt64 := (recvInternal { seqno := sq.toNat, pubkey := 0 }).exit.toUInt64

@[export fv_v1r3_internal_seqno]
def oracleInternalSeqno (sq : UInt64) : UInt64 := (recvInternal { seqno := sq.toNat, pubkey := 0 }).state.seqno.toUInt64

/-- The transaction (`transact`): the compute phase as `go`, then the action phase over up to four sends:
`n` of them, modes packed 8 bits each in `md` (lowest first), values `v0..v3`, forward fees `f0..f3`, with
`avail` the balance the action phase starts from. -/
private def sendsOf (n md v0 v1 v2 v3 f0 f1 f2 f3 : UInt64) : List Send :=
  (List.range (min n.toNat 4)).map (fun i =>
    ⟨md.toNat / 256 ^ i % 256, [v0, v1, v2, v3].getD i 0 |>.toNat, [f0, f1, f2, f3].getD i 0 |>.toNat⟩)

private def tx (sq now sig mseq shape nmsgs avail n md v0 v1 v2 v3 f0 f1 f2 f3 : UInt64) : Out × Nat :=
  transact ⟨sq.toNat, 0⟩ now.toNat
    ⟨shape != 1, shape != 2, sig != 0, mseq.toNat, List.replicate nmsgs.toNat (0, 0)⟩ avail.toNat
    (sendsOf n md v0 v1 v2 v3 f0 f1 f2 f3)

@[export fv_v1r3_tx_result]
def oracleTxResult (sq now sig mseq shape nmsgs avail n md v0 v1 v2 v3 f0 f1 f2 f3 : UInt64) : UInt64 :=
  (tx sq now sig mseq shape nmsgs avail n md v0 v1 v2 v3 f0 f1 f2 f3).2.toUInt64

@[export fv_v1r3_tx_seqno]
def oracleTxSeqno (sq now sig mseq shape nmsgs avail n md v0 v1 v2 v3 f0 f1 f2 f3 : UInt64) : UInt64 :=
  (tx sq now sig mseq shape nmsgs avail n md v0 v1 v2 v3 f0 f1 f2 f3).1.state.seqno.toUInt64

end WalletV1
