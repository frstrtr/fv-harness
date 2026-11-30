"""ton_second_reading_all.py BINDING N SEED — the second reading (tycho-vm) against the reference (libemulator) on
any wallet example, through its own binding: N steps from a fixed seed, each an initial state and an operation drawn
by the binding's own generator (so malformed bodies, other keys, dishonest signatures and every shape it makes are
included); only externals are asked (the second reading has no internal-message path). Each runs on both executors
from the same account state: they must agree on whether the wallet accepted it and the exit code, and when it
completed, on the new persistent data (cell hash) and the action list (kind, mode, message cell hash, in order);
then the binding's integer get-methods on the state afterwards.
Prints "SECOND-READING <wallet> agree=<n> disagree=<n> externals=<n>"; exit 0 iff all agree and some ran.
Environment: the client's FV_TON_TVM_* variables for that wallet's code, FV_HARNESS_TON, FV_PYTHON_DIR
(fuzz/python, for fv_input), FV_TON_TVM_TYCHO.
FV_SR_RED_CODE (a code BoC; for the red run only): the second reading is asked on an account holding that code
instead, so the two readings must disagree. Unset, it changes nothing.
"""
import os
import random
import sys

sys.path.insert(0, os.environ["FV_HARNESS_TON"])
sys.path.insert(0, os.environ["FV_PYTHON_DIR"])
import fv_ton_tvm  # noqa: E402
from fv_input import Input, load  # noqa: E402
from pytoniq_core import Cell  # noqa: E402

B = load(sys.argv[1], "fv_binding")
N, rng = int(sys.argv[2]), random.Random(int(sys.argv[3]))
name = os.path.basename(os.path.dirname(os.path.dirname(os.path.abspath(sys.argv[1]))))
B.warm_up()
T = B.T


def external_body(s, op):
    """The external body the binding would send for op, or None for an internal step."""
    if hasattr(B, "_ext_body"):                      # wallet v4 r2: ("x", ...) externals, ("i", ...) internals
        return B._ext_body(s, op)[0] if op[0] == "x" else None
    if name == "wallet-v5r1-ton-tvm":                # kind 0 external, 1-3 internals
        return B._body(s, op)[0] if op[0] == 0 else None
    if name == "highload-v3-ton-tvm":
        return B._body(s, op)[0]
    kind = op[6] if name == "wallet-v3r2-ton-tvm" else op[5]   # v1 r3, v2 r2, v3 r2: kind 1 is an internal
    return B._body(s, op)[0] if kind == 0 else None


GETTERS = sorted(v for k, v in vars(B).items()
                 if k.startswith("GET_") and isinstance(v, int) and "EXTENSION" not in k)   # integer results only
red = os.environ.get("FV_SR_RED_CODE")
red_code = Cell.one_from_boc(open(red, "rb").read()) if red else None
agree = disagree = ext = shown = apf = 0
for n in range(N):
    inp = Input(rng.randbytes(256))
    s = B.initial_state(inp)
    op = B.make_op(inp, s)
    body = external_body(s, op)
    if body is None:
        continue
    ext += 1
    T.set_data(B._data(s))
    if red_code is not None:   # red only: the second reading sees an account with another code
        saved = (T.account, T.code, T.code_hash, T.address)
        T.code, T.code_hash = red_code, red_code.hash.hex()
        T.deploy(B._data(s))
        second = fv_ton_tvm.second_reading(T, "external", body)
        T.account, T.code, T.code_hash, T.address = saved
    else:
        second = fv_ton_tvm.second_reading(T, "external", body)   # before: the same account state
    ref = T.external(body)
    ref_view = (1 if ref.kind == "accepted" else 0, ref.exit_code)
    sec_view = (int(second.get("accepted", "-1")), int(second.get("exit", "-9999")))
    same = ref_view == sec_view
    if same and ref.kind == "accepted" and ref.exit_code == 0:
        acts = ",".join(f"{a.kind}:{a.mode}:{a.cell_hash}" for a in ref.actions) or "-"
        if ref.action_result and not ref.action_skipped:
            # The action phase failed: the reference discards the compute phase's c4 (it must still hold the state
            # before the message), while the second reading runs the compute phase only and reports that c4.
            apf += 1
            same = second.get("actions") == acts and T.data_cell().hash.hex() == B._data(s).hash.hex()
        else:
            same = second.get("c4") == T.data_cell().hash.hex() and second.get("actions") == acts
    if same:
        for mid in GETTERS:
            rex, rst = T.get_method(mid)
            s2 = fv_ton_tvm.second_reading(T, "getter", mid)
            st2 = tuple(int(x) for x in s2.get("stack", "-").split(",")) if s2.get("stack", "-") != "-" else ()
            same = same and (rex, tuple(rst)) == (int(s2.get("exit", "-9999")), st2)
    agree += same
    disagree += not same
    if not same and shown < 3:
        shown += 1
        print(f"DISAGREE step {n}: {B.show_op(op)[:160]} reference={ref_view} second={dict(list(second.items())[:4])}")
print(f"ACTION-PHASE-FAILED {apf} (compared: acceptance, exit, the action list, the reference's c4 unchanged; the "
      "second reading's compute-phase c4 is not comparable there)")
print(f"SECOND-READING {name} agree={agree} disagree={disagree} externals={ext}")
sys.exit(0 if disagree == 0 and ext > 0 else 1)
