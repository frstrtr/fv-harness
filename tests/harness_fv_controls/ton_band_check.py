"""ton_band_check.py BINDING N SEED — control c110 (f): a wallet binding's generator never makes a send whose fit
differs between the model's balance and the most the emulator can have (the binding's _band: earlier +64 sends
leave up to GAS64 each in the account, which the model does not know). N operations from a fixed seed through
the binding's own make_op; every send list _values returns must have no send inside the band. Then three fixed
lists: three +64 sends before an "over" send (its value is moved GAS64 per +64 send above GAS_MARGIN); two +64
sends whose sum meets the balance (inside the band before the guard, moved by it); and a list the guard cannot
fix within BAND_PASSES (the band send is dropped, never run). GAS64 rests on measured gas, so it is checked: the
first GAS_OPS generated operations, and accepted externals with as many sends as the wallet accepts from this
binding, run on the reference through the binding's impl_step; the largest compute-phase gas fee seen must stay
below GAS64 / 2. Prints one line
"BAND-CHECK <wallet> ops=<n> lists=<n> sends=<n> moved=<n> dropped=<n> after64=<n> large_in=<n> large_out=<n>
violations=<n> gas_max=<n> gas_runs=<n> heavy=<accepted>x<sends> gas_margin=<GAS64/gas_max> fixed=ok|<why>";
large_*: sends of at least 4 * 10^11 before and after the guard (what the guard costs in coverage).
Exit 0 iff no violation, all fixed lists behave, some lists were made, and gas_max < GAS64 / 2.
Environment: the client's FV_TON_TVM_* variables, FV_HARNESS_TON, FV_PYTHON_DIR (as ton_second_reading_all.py).
"""
import base64
import os
import random
import sys

sys.path.insert(0, os.environ["FV_HARNESS_TON"])
sys.path.insert(0, os.environ["FV_PYTHON_DIR"])
from fv_input import Input, load  # noqa: E402
from pytoniq_core import Cell, Transaction  # noqa: E402

B = load(sys.argv[1], "fv_binding")
N, rng = int(sys.argv[2]), random.Random(int(sys.argv[3]))
name = os.path.basename(os.path.dirname(os.path.dirname(os.path.abspath(sys.argv[1]))))
B.warm_up()
seen = []
orig = B._values


def record(msgs):
    out, aims = orig(msgs)
    seen.append((tuple(msgs), out, aims))
    return out, aims


B._values = record
for _ in range(N):
    inp = Input(rng.randbytes(256))
    B.make_op(inp, B.initial_state(inp))
B._values = orig
LARGE = 4 * 10 ** 11
viol = sum(1 for _, out, _ in seen if B._band(out) is not None)
moved = sum(1 for _, _, a in seen if "moved" in a)
dropped = sum(1 for _, _, a in seen if "dropped" in a)
after64 = sum(1 for _, _, a in seen if "after+64" in a)
large_in = sum(1 for m, _, _ in seen for x in m if isinstance(x[2], int) and x[2] >= LARGE)
large_out = sum(1 for _, o, _ in seen for x in o if x[2] >= LARGE)
sends = sum(len(o) for _, o, _ in seen)
why = []
# 1: the c83 class: three +64 sends (with +2) before an "over" send with +1
m1 = ((66, 255, 10 ** 7), (66, 1, 10 ** 7), (66, 0, 10 ** 7), (1, 129, "over"))
o1, a1 = B._values(m1)
left = B._left(B.AVAIL, o1[:3])
if not (len(o1) == 4 and "over" in a1 and "after+64" in a1 and o1[3][2] >= left + B.GAS_MARGIN + 3 * B.GAS64
        and B._band(o1) is None):
    why.append(f"(1) {o1} {sorted(a1)}")
# 2: two +64 sends meeting the balance: inside the band as made, outside after the guard
m2 = ((64, 1, 4 * 10 ** 11), (64, 2, 6 * 10 ** 11))
o2, a2 = B._values(m2)
if not (B._band(m2) is not None and B._band(o2) is None and "moved" in a2):
    why.append(f"(2) band(raw)={B._band(m2)} {o2} {sorted(a2)}")
# 3: a send the guard cannot move out of the band: dropped with the sends after it, never run
m3 = ((64, 1, B.AVAIL - 5 * 10 ** 6), (0, 2, 10 ** 7), (0, 3, 10 ** 7))
o3, a3 = B._values(m3)
if not (len(o3) == 1 and "dropped" in a3 and B._band(o3) is None):
    why.append(f"(3) {o3} {sorted(a3)}")
# Gas: every transaction a step sends (deployments setting the step's state excluded), its compute-phase gas fee.
GAS_OPS = 300
gas = []
run0 = B.T._run


def run_gas(msg, count=True):
    r = run0(msg, count)
    if count and r.get("success") and isinstance(r.get("transaction"), str):
        d = Transaction.deserialize(Cell.one_from_boc(base64.b64decode(r["transaction"])).begin_parse()).description
        g = getattr(getattr(d, "compute_ph", None), "gas_fees", None)
        gas.append(g if isinstance(g, int) else -1)   # -1: not readable, which fails the check below
    return r


B.T._run = run_gas
rng2 = random.Random(int(sys.argv[3]) + 1)
for _ in range(GAS_OPS):
    inp = Input(rng2.randbytes(256))
    st = B.initial_state(inp)
    B.impl_step(None, st, B.make_op(inp, st))
heavy, heavy_n = 0, 0   # accepted externals with the most sends the wallet accepts from this binding
B._values = lambda msgs: (tuple((2, 255, 2 * 10 ** 12) for _ in msgs), frozenset())   # +2: skipped later, all emitted
for _ in range(1500):
    inp = Input(rng2.randbytes(256))
    st = B.initial_state(inp)
    out = B.impl_step(None, st, B.make_op(inp, st))
    o = next((x for x in out if isinstance(x, tuple) and len(x) >= 3 and x[0] == "accepted" and x[1] == 0), None)
    if o is not None and len(o[2]) >= max(1, heavy_n):
        heavy, heavy_n = (heavy + 1 if len(o[2]) == heavy_n else 1), len(o[2])
B._values = orig
B.T._run = run0
gas_max = max(gas, default=-1)
if heavy == 0:
    why.append("(gas) no accepted external with a send among 1500 tries")
if min(gas, default=-1) < 0 or gas_max >= B.GAS64 // 2:
    why.append(f"(gas) largest gas fee {gas_max} is not below GAS64/2 = {B.GAS64 // 2} (or a gas fee was not readable)")
margin = f"{B.GAS64 / gas_max:.1f}" if gas_max > 0 else "-"
print(f"BAND-CHECK {name} ops={N} lists={len(seen)} sends={sends} moved={moved} dropped={dropped} after64={after64} "
      f"large_in={large_in} large_out={large_out} violations={viol} gas_max={gas_max} gas_runs={len(gas)} heavy={heavy}x{heavy_n} gas_margin={margin} fixed={'ok' if not why else '; '.join(why)[:400]}")
sys.exit(0 if viol == 0 and not why and seen else 1)
