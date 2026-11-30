"""ton_second_reading.py N — the second reading (tycho-vm) against the reference (libemulator) on wallet v3 r2.

N external messages from a fixed seed: valid ones, a wrong key, a wrong seqno, a wrong subwallet, an
expired one, the seqno at 2^32 - 1, 0..4 outbound messages with modes 0..3. Each runs on both
executors from the same account state; they must agree on whether the wallet accepted it and the exit
code, and when it completed, on the new persistent data (cell hash) and the action list (kind, mode,
message cell hash, in order). Also the get-methods seqno and get_public_key on the state afterwards.
Prints "SECOND-READING agree=<n> disagree=<n>" and the first disagreements; exit 0 iff all agree.
Environment: the client's FV_TON_TVM_* variables (the wallet v3 r2 code) and FV_TON_TVM_TYCHO.
"""
import os
import random
import sys

sys.path.insert(0, os.environ["FV_HARNESS_TON"])
import fv_ton_tvm  # noqa: E402
from nacl.signing import SigningKey  # noqa: E402
from pytoniq_core import Address, Builder, Cell, CurrencyCollection, InternalMsgInfo, MessageAny  # noqa: E402

N = int(sys.argv[1])
rng = random.Random(20261124)
KEYS = [SigningKey(bytes([i]) * 32) for i in range(1, 4)]
T = fv_ton_tvm.get()
agree = disagree = 0
shown = 0
for n in range(N):
    seqno = rng.choice([0, 1, 7, 2 ** 31, 2 ** 32 - 2, 2 ** 32 - 1, rng.getrandbits(32)])
    sub = rng.choice([0, 698983191, rng.getrandbits(32)])
    key = rng.randrange(3)
    T.set_data(Builder().store_uint(seqno, 32).store_uint(sub, 32).store_bytes(bytes(KEYS[key].verify_key)).end_cell())
    k = key if rng.random() < 0.8 else rng.randrange(3)
    msw = sub if rng.random() < 0.85 else rng.getrandbits(32)
    mseq = seqno if rng.random() < 0.8 else (seqno + rng.choice([-1, 1])) % 2 ** 32
    until = T.now + rng.choice([0, 1, 60, -5])
    b = Builder().store_uint(msw, 32).store_uint(until, 32).store_uint(mseq, 32)
    for i in range(rng.randrange(5)):
        m = MessageAny(InternalMsgInfo(True, True, False, None, Address((0, bytes([rng.randrange(256)]) * 32)),
                                       CurrencyCollection(10 ** 7 + i), 0, 0, 0, 0), None, Cell.empty()).serialize()
        b.store_uint(rng.randrange(4), 8).store_ref(m)
    sc = b.end_cell()
    body = Builder().store_bytes(KEYS[k].sign(sc.hash).signature).store_cell(sc).end_cell()
    second = fv_ton_tvm.second_reading(T, "external", body)   # before: the same account state
    ref = T.external(body)
    ref_acc = 1 if ref.kind == "accepted" else 0
    ref_view = (ref_acc, ref.exit_code)
    sec_view = (int(second.get("accepted", "-1")), int(second.get("exit", "-9999")))
    same = ref_view == sec_view
    if same and ref.kind == "accepted" and ref.exit_code == 0:
        ref_acts = ",".join(f"{a.kind}:{a.mode}:{a.cell_hash}" for a in ref.actions) or "-"
        same = second.get("c4") == T.data_cell().hash.hex() and second.get("actions") == ref_acts
    if same:  # the getters on the state afterwards
        for mid in (85143, 78748):
            rex, rst = T.get_method(mid)
            s2 = fv_ton_tvm.second_reading(T, "getter", mid)
            st2 = tuple(int(x) for x in s2.get("stack", "-").split(",")) if s2.get("stack", "-") != "-" else ()
            same = same and (rex, tuple(rst)) == (int(s2.get("exit", "-9999")), st2)
    agree += same
    disagree += not same
    if not same and shown < 5:
        shown += 1
        print(f"DISAGREE input {n}: seqno={seqno} sub={sub} key={key} msg(key={k}, sub={msw}, seqno={mseq}, until=now{until - T.now:+d}) "
              f"reference={ref_view} {ref.actions[:1]} second={second}")
print(f"SECOND-READING agree={agree} disagree={disagree}")
sys.exit(0 if disagree == 0 else 1)
