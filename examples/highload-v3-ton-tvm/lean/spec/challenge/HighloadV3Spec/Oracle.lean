import HighloadV3Spec.Model

/-!
# C oracle for the differential fuzzer

The query sets are passed as 64-bit masks over the generator's domain: shift 0..3 and bit 0..14 or
1023, at index `shift * 16 + (bit if bit < 15, 15 for 1023)`. Arguments: subwallet, old mask, queries
mask, last clean time, timeout, now, signature verdict, head ok, inner ok, and the message's subwallet,
shift, bit, created_at, timeout and message kind (the send mode is not needed: `fv_hl3_sends` says
whether the message is sent; the binding expects mode | 2).
-/

namespace HighloadV3

def idx (q : Q) : Nat := q.1 * 16 + (if q.2 = 1023 then 15 else q.2)

def ofMask (m : Nat) : List Q :=
  (List.range 64).filter (fun i => m.testBit i) |>.map (fun i => (i / 16, if i % 16 = 15 then 1023 else i % 16))

def toMask (l : List Q) : Nat := l.foldl (fun a q => a ||| (1 <<< idx q)) 0

private def go (sw om qm lc to now sig ho io msw sh bt ca mto kd : UInt64) : Out :=
  recvExternal ⟨0, sw.toNat, ofMask om.toNat, ofMask qm.toNat, lc.toNat, to.toNat⟩ now.toNat
    ⟨ho != 0, sig != 0, io != 0, msw.toNat, sh.toNat, bt.toNat, ca.toNat, mto.toNat, 0, kd.toNat⟩

@[export fv_hl3_exit]
def oracleExit (sw om qm lc to now sig ho io msw sh bt ca mto kd : UInt64) : UInt64 :=
  (go sw om qm lc to now sig ho io msw sh bt ca mto kd).exit.toUInt64
@[export fv_hl3_accepted]
def oracleAccepted (sw om qm lc to now sig ho io msw sh bt ca mto kd : UInt64) : UInt64 :=
  if (go sw om qm lc to now sig ho io msw sh bt ca mto kd).accepted then 1 else 0
@[export fv_hl3_old]
def oracleOld (sw om qm lc to now sig ho io msw sh bt ca mto kd : UInt64) : UInt64 :=
  (toMask (go sw om qm lc to now sig ho io msw sh bt ca mto kd).state.old).toUInt64
@[export fv_hl3_queries]
def oracleQueries (sw om qm lc to now sig ho io msw sh bt ca mto kd : UInt64) : UInt64 :=
  (toMask (go sw om qm lc to now sig ho io msw sh bt ca mto kd).state.queries).toUInt64
@[export fv_hl3_last_clean]
def oracleLastClean (sw om qm lc to now sig ho io msw sh bt ca mto kd : UInt64) : UInt64 :=
  (go sw om qm lc to now sig ho io msw sh bt ca mto kd).state.lastClean.toUInt64
@[export fv_hl3_sends]
def oracleSends (sw om qm lc to now sig ho io msw sh bt ca mto kd : UInt64) : UInt64 :=
  if (go sw om qm lc to now sig ho io msw sh bt ca mto kd).sends = [] then 0 else 1

end HighloadV3
