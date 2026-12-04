"""ton_known_answers.py FIFT FIFTLIB OUTDIR — known-answer probes for the TON-TVM executors.

Each probe is a small TON-TVM program, assembled by the pinned fift, run as get-method 0 on an account
with that code: on the reference (libemulator, through fuzz/ton-tvm/fv_ton_tvm.py) and, when
FV_TON_TVM_TYCHO is set, on the second reading (tycho-vm). The expected (exit code, stack) of each is
fixed by the TON-TVM specification, not by either executor. Prints one line per probe and executor and
"KNOWN-ANSWERS ok=<n> bad=<n>"; exit 0 iff none is bad.
Environment: the FV_TON_TVM_* variables of the client (emulator, config profile, time); run offline.
"""
import base64
import hashlib
import os
import subprocess
import sys

sys.path.insert(0, os.environ["FV_HARNESS_TON"])
import fv_ton_tvm  # noqa: E402
from nacl.signing import SigningKey  # noqa: E402
from pytoniq_core import Builder, Cell  # noqa: E402

FIFT, LIB, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
EMPTY_CELL_HASH = 0x96A296D224F285C67BEE93C30F8A309157F0DAA35DC5B87E410B78630A09CFC7

sk = SigningKey(bytes(range(100, 132)))
msg = hashlib.sha256(b"fv known answer").digest()
sig = sk.sign(msg).signature
bad = bytes([sig[0] ^ 1]) + sig[1:]
pk = int.from_bytes(bytes(sk.verify_key), "big")
h = int.from_bytes(msg, "big")

PROBES = [  # (name, Fift asm body run after DROPping the method id, expected exit, expected stack)
    ("add", "2 INT 3 INT ADD", 0, (5,)),
    ("negative", "0 INT 1 INT SUB", 0, (-1,)),
    ("overflow 2^256", "1 INT 256 INT LSHIFT", 4, None),
    ("floor division", "-7 INT 2 INT DIV", 0, (-4,)),
    ("floor modulo", "-7 INT 2 INT MOD", 0, (1,)),
    ("empty cell hash", "NEWC ENDC HASHCU", 0, (EMPTY_CELL_HASH,)),
    ("ed25519 valid", f"{h} INT x{{{sig.hex()}}} PUSHSLICE {pk} INT CHKSIGNU", 0, (-1,)),
    ("ed25519 flipped bit", f"{h} INT x{{{bad.hex()}}} PUSHSLICE {pk} INT CHKSIGNU", 0, (0,)),
    ("throw 42", "42 THROW", 42, None),
    ("depth", "1 INT 2 INT 3 INT DEPTH", 0, (1, 2, 3, 3)),
]


def assemble(name, body):
    src = os.path.join(OUT, f"probe-{len(os.listdir(OUT))}.fif")
    boc = src[:-4] + ".boc"
    with open(src, "w") as f:
        f.write(f'"Asm.fif" include\n<{{ DROP {body} }}>c 2 boc+>B "{boc}" B>file\n')
    r = subprocess.run([FIFT, "-I", LIB, "-s", src], capture_output=True, text=True)
    if r.returncode != 0 or not os.path.exists(boc):
        raise SystemExit(f"probe {name}: fift failed: {r.stderr[-300:]}")
    return Cell.one_from_boc(open(boc, "rb").read())


T = fv_ton_tvm.get()
empty = Builder().end_cell()
ok = badn = 0
tycho = os.environ.get("FV_TON_TVM_TYCHO")
ty = fv_ton_tvm.Tycho(tycho) if tycho else None
for name, body, want_exit, want_stack in PROBES:
    code = assemble(name, body)
    readings = [("reference", T.get_method(0, code=code, data=empty))]
    if ty:
        a = dict(kv.split("=", 1) for kv in ty.ask("code", code.to_boc().hex(), empty.to_boc().hex(), 0, T.now).split(" ") if "=" in kv)
        st = () if a.get("stack", "-") == "-" else tuple(int(x) if not x.startswith("cell:") else x for x in a["stack"].split(","))
        readings.append(("second", (int(a.get("exit", "-9999")), st)))
    for who, (ex, st) in readings:
        good = ex == want_exit and (want_stack is None or tuple(st) == want_stack)
        ok += good
        badn += not good
        print(f"{'OK ' if good else 'BAD'} {who:9} {name:20} exit={ex} stack={tuple(st)[:4]}"
              + ("" if good else f" (want exit={want_exit} stack={want_stack})"))
print(f"KNOWN-ANSWERS ok={ok} bad={badn}")
sys.exit(0 if badn == 0 else 1)
