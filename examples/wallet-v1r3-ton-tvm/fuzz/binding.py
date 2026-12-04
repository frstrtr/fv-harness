"""binding.py — the project-owned binding for the standard wallet v1r3 on the TON-TVM reference executor.

As examples/wallet-v3r2-ton-tvm, for wallet v1r3 (persistent data: seqno, public key; no subwallet).
Compared after every message: outcome kind, exact exit code, the action list exactly, the action phase's
result, the persistent data afterwards and the get-methods seqno and get_public_key.

Modelling assumptions (state them in the review note):
- sigOk is Ed25519 (PyNaCl) of the signed body's hash against the stored key, computed from the body sent;
- bodies: a 512-bit signature and a 32-bit seqno, then at most one (mode, message) pair (two are a malformed tail); or a malformed head (shape 1: the body ends before the seqno, nothing
  after it) or a malformed tail (shape 2: one bit after the last message);
- outbound messages from addr_none; values from 1 nanoton to above the balance, or aimed at the fit boundary;
  the action phase is modelled as for wallet v3 r2 (Model.transact: forward fees from the pinned config,
  +1, +2, +128; a send without +2 that does not fit fails the phase with 37 and the new c4 is discarded);
- steps: externals (also with a valid key's signature over a different cell, a malformed head, a bit after
  the last message, or a message reference without its mode byte) and internal messages from another
  account (1 TON, a 32-bit body), which the wallet must ignore;
- send modes 0..3, +128, +129, +130, +16, +18, +64, +66 (+16 changes nothing for an external; +64 takes the
  compute fees from the value, not modelled: see GAS64 and _band; a +64 send is never aimed at its own fee
  boundary); balance,
  fees and gas themselves are not compared;
- the whole stored c4 cell is compared (its hash against the cell the model's state serialises to), so
  trailing bits or references the code might store are seen, not only the fields read;
- every step starts from the model's state (the account re-created with the pinned code and the oracle's data).
"""
import fv_ton_tvm
from nacl.signing import SigningKey
from pytoniq_core import Address, Builder, Cell, CurrencyCollection, InternalMsgInfo, MessageAny

ORACLE_FUNCS = {**{f"fv_v1r3_{n}": 6 for n in ("exit", "accepted", "seqno", "emits")},
                **{f"fv_v1r3_internal_{n}": 1 for n in ("exit", "seqno")}, **{f"fv_v1r3_tx_{n}": 17 for n in ("result", "seqno")}}
IMPL_MODULE = None
U32 = (0, 1, 2, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFE, 0xFFFFFFFF)
SRC = None
T = None
KEYS = [SigningKey(bytes([i]) * 32) for i in range(1, 5)]  # generated keys only
GET_SEQNO, GET_PUBLIC_KEY = 85143, 78748
MODES = (0, 1, 2, 3, 0, 1, 2, 3, 128, 129, 130, 1, 16, 18, 64, 66)   # the action phase is modelled (transact)
VALUES = (10 ** 7, 10 ** 7, 10 ** 7, 10 ** 7, 1, 4 * 10 ** 11, 6 * 10 ** 11, 2 * 10 ** 12, "fill", "over", "fee", "fee-1")
# As wallet v3 r2's binding: "fill" / "over" (the last send only) aim at both sides of the fit boundary of the
# model's balance; "fee" / "fee-1" at a value equal to its forward fee and one less. The action phase starts
# from the deploy value less GAS_MARGIN (gas is not modelled; measured gas is far below it, and every value
# the generator makes is at least GAS_MARGIN from a boundary on the side that would change the outcome;
# a +64 send, whose value loses the compute fees, is never aimed at the fee boundary).
GAS_MARGIN = 10 ** 7   # gas, the external's import fee and the deploy's own fees: about 3-6 * 10^5 measured
AVAIL = fv_ton_tvm.DEPLOY_VALUE - GAS_MARGIN   # the balance the model's action phase starts from
INTERNAL_SRC = Address((0, b"\x22" * 32))
V1 = True


def warm_up():
    global T
    T = fv_ton_tvm.get()
    T.deploy(_data((0, 0)))


def _pick_u32(inp):
    return U32[inp.byte() % len(U32)] if inp.bool() else inp.raw_u64() & 0xFFFFFFFF


def _pubkey_int(key):
    return int.from_bytes(bytes(KEYS[key].verify_key), "big")


def _data(s):
    return Builder().store_uint(s[0], 32).store_bytes(bytes(KEYS[s[1]].verify_key)).end_cell()


def initial_state(inp):
    """(seqno, index of the stored key)."""
    return (_pick_u32(inp), inp.byte() % len(KEYS))


def make_op(inp, s):
    """(signing key index, valid_until offset, seqno, ((mode, dest byte, value), ...), shape, kind, dishonest,
    the boundaries aimed at)."""
    seqno, key = s[:2]
    k = key if inp.byte() % 4 else inp.byte() % len(KEYS)
    vu = (0, 1, -1, 60, -60, 2 ** 31)[inp.byte() % 6]
    mseq = seqno if inp.byte() % 3 else (seqno + (inp.byte() % 3) - 1) % 2 ** 32
    n = inp.byte() % (3 if V1 else 5)
    msgs = tuple((MODES[inp.byte() % len(MODES)], inp.byte(), VALUES[inp.byte() % len(VALUES)]) for _ in range(n))
    shape = (0, 0, 0, 0, 0, 1, 2, 3)[inp.byte() % 8]
    if shape == 1:
        msgs = ()
    if shape == 3:  # one more message reference without its mode byte (a cell has at most four references)
        msgs = msgs[:3]
    msgs, aims = _values(msgs)
    kind = 1 if inp.byte() % 8 == 7 else 0        # 1: an internal message instead (the wallet must ignore it)
    dishonest = int(inp.byte() % 8 == 6)          # the stored key's signature over a different cell
    return (k, vu, mseq, msgs, shape, kind, dishonest, aims)


def _msg(dest, value):
    return MessageAny(InternalMsgInfo(True, True, False, SRC, Address((0, bytes([dest]) * 32)),
                                      CurrencyCollection(value), 0, 0, 0, 0), None, Cell.empty()).serialize()


def _fee(dest):
    return T.fwd_fee(_msg(dest, 0))  # the value is in the root cell, which the forward fee does not count


GAS64 = 2 * 10 ** 6
# An upper bound of the compute gas fees a +64 send leaves in the account. On an external, the emulator debits a +64
# send without +1 its value less the compute phase's gas fees, on every such send (crypto/block/transaction.cpp
# :2948-2965, ton v2026.10); the model debits the full value. The largest gas fee measured over the four wallets is
# 594334 (wallet v4 r2, an external that deploys a plugin), so this is more than three times it; control c110 (f)
# fails when a measured fee reaches half of it. It must stay well below the binding's 10^7 values: a bound at 10^7
# would credit a 10^7 +64 send its whole value and put sends that fail on both executors inside the band. HI_START:
# the most the emulator's action phase can start from (the external always pays some gas). _band keeps every send's
# fit decided the same way from the model's balance (AVAIL, full debits) and from the most the emulator can have
# (HI_START, each +64 send debited GAS64 less).
HI_START = fv_ton_tvm.DEPLOY_VALUE - 1
BAND_PASSES = 4


def _fit(avail, mode, dest, value, credit=0):
    """What is left after one send, or None if it does not fit (CREDIT: what a +64 send without +1 is not debited)."""
    fee = _fee(dest)
    if mode & 128:
        return 0 if fee <= avail else None
    if mode & 1:
        return avail - value - fee if value + fee <= avail else None
    debit = value - credit if mode & 64 else value   # a +64 send is never at its own fee boundary (_values)
    return avail - debit if fee <= value and debit <= avail else None


def _left(avail, msgs, skipped=None, credit=0):
    """The generator's own reading of the model's action phase (to aim at its boundaries; the oracle decides):
    what is left after these sends, None when one without +2 fails (a skipped +2 send is added to SKIPPED)."""
    for mode, dest, value in msgs:
        r = _fit(avail, mode, dest, value, credit)
        if r is not None:
            avail = r
        elif not mode & 2:
            return None
        elif skipped is not None:
            skipped.add("skipped")
    return avail


def _band(msgs):
    """The index of the first send whose fit differs between the model's balance and the most the emulator can
    have, or None."""
    lo, hi = AVAIL, HI_START
    for i, (mode, dest, value) in enumerate(msgs):
        a, b = _fit(lo, mode, dest, value), _fit(hi, mode, dest, value, GAS64)
        if (a is None) != (b is None):
            return i
        if a is not None:
            lo, hi = a, b
        elif not mode & 2:
            return None   # the phase fails here at both ends; later sends never run
    return None


def _k64(msgs):
    """The +64 sends without +1 that fit in the model's reading: each leaves up to GAS64 more in the account."""
    lo, k = AVAIL, 0
    for mode, dest, value in msgs:
        r = _fit(lo, mode, dest, value)
        if r is not None:
            lo, k = r, k + (1 if mode & 64 and not mode & 129 else 0)
        elif not mode & 2:
            break
    return k


def _values(msgs):
    """The sends with the boundary values resolved, and what the generator aimed at (labels for classes.py:
    "fill", "over", "fee" (no +1), "skipped": a +2 send that does not fit in its reading; "after+64": fill or
    over after an earlier +64 send; "moved": a value inside the band (_band) set to 10^7; "dropped": a send
    still inside the band after BAND_PASSES, removed with the sends after it)."""
    out, aims = [], set()
    for i, (mode, dest, v) in enumerate(msgs):
        if isinstance(v, str):
            fee, left = _fee(dest), (_left(AVAIL, out) if i == len(msgs) - 1 else None)
            if v in ("fee", "fee-1") and mode & 64:  # +64 on an external takes the compute fees from the value
                v = 10 ** 7                             # (not modelled): never at the fee boundary
            elif v in ("fee", "fee-1"):
                v = fee if v == "fee" else fee - 1
                if not mode & 129:
                    aims.add("fee")
            elif left is None or mode & 128 or left < fee:
                v = 10 ** 7
            else:
                aims.add(v)
                k = _k64(out)
                if k:
                    aims.add("after+64")
                v = (left - fee if mode & 1 else left) if v == "fill" else left + GAS_MARGIN + k * GAS64
        out.append((mode, dest, v))
    for _ in range(BAND_PASSES):
        i = _band(out)
        if i is None:
            break
        out[i] = (out[i][0], out[i][1], 10 ** 7)
        aims.add("moved")
        aims -= {"fill", "over", "after+64"}   # moved, or aimed from a balance that has changed
    i = _band(out)
    if i is not None:   # never run a send inside the band
        out = out[:i]
        aims = (aims - {"fill", "over", "after+64"}) | {"dropped"}
    _left(AVAIL, out, aims)
    return tuple(out), frozenset(aims)


def _sends(op):
    """(avail, n, packed modes, 4 values, 4 forward fees) for the oracle's tx_*: the sends as the action phase sees them."""
    msgs = op[3]
    vals = [v for _, _, v in msgs] + [0] * (4 - len(msgs))
    fees = [T.fwd_fee(_msg(d, v)) for _, d, v in msgs] + [0] * (4 - len(msgs))  # the oracle's own reading
    md = sum(m << (8 * i) for i, (m, _, _) in enumerate(msgs))
    return (AVAIL, len(msgs), md, *vals, *fees)


def _body(s, op):
    k, vu, mseq, msgs, shape = op[:5]
    dishonest = op[6]
    until = min(max(T.now + vu, 0), 2 ** 32 - 1)
    b = Builder()
    if not (V1 and shape == 1):
        b.store_uint(mseq, 32)
    if not V1 and shape != 1:
        b.store_uint(until, 32)
    cells = []
    for mode, dest, value in msgs:
        m = _msg(dest, value)
        b.store_uint(mode, 8).store_ref(m)
        cells.append((mode, m.hash.hex()))
    if shape == 2:
        b.store_uint(1, 1)
    if shape == 3:  # a message reference without its mode byte
        b.store_ref(Cell.empty())
    signing = b.end_cell()
    sig = KEYS[k].sign(Builder().store_cell(signing).store_uint(1, 1).end_cell().hash if dishonest else signing.hash).signature
    try:
        KEYS[s[1]].verify_key.verify(signing.hash, sig)
        ok = 1
    except Exception:
        ok = 0
    return Builder().store_bytes(sig).store_cell(signing).end_cell(), until, ok, tuple(cells)


def oracle_step(lib, s, op):
    seqno, key = s[:2]
    _, _, mseq, msgs, shape, kind = op[:6]
    if kind == 1:  # an internal message: recvInternal
        new_seqno = lib.fv_v1r3_internal_seqno(seqno)
        out = ("accepted", lib.fv_v1r3_internal_exit(seqno), (), 0)
        return (new_seqno, key, out, ((0, (new_seqno,)), (0, (_pubkey_int(key),))), _data((new_seqno, key)).hash.hex())
    _, until, ok, cells = _body(s, op)
    nmsgs = len(msgs) + (1 if shape == 3 else 0)
    shape = 2 if shape == 3 else shape
    args = (seqno, T.now, ok, mseq, shape, nmsgs) if V1 else (seqno, T.now, ok, until, mseq, shape)
    acts = tuple(("send", m, h) for m, h in cells) if lib.fv_v1r3_emits(*args) else ()
    tx = args + _sends(op)                                    # the transaction: compute, then action phase
    out = ("accepted" if lib.fv_v1r3_accepted(*args) else "rejected", lib.fv_v1r3_exit(*args), acts, lib.fv_v1r3_tx_result(*tx))
    new_seqno = lib.fv_v1r3_tx_seqno(*tx)
    return (new_seqno, key, out, ((0, (new_seqno,)), (0, (_pubkey_int(key),))), _data((new_seqno, key)).hash.hex())


def impl_step(impl, s, op):
    T.set_data(_data(s))
    if op[5] == 1:  # an internal message from another account, 1 TON, a 32-bit body
        o = T.internal(INTERNAL_SRC, 10 ** 9, Builder().store_uint(op[2], 32).end_cell())
    else:
        o = T.external(_body(s, op)[0])
    d = T.data_cell().begin_parse()
    seqno, pk = d.load_uint(32), d.load_bytes(32)
    key = next((i for i, kk in enumerate(KEYS) if bytes(kk.verify_key) == pk), -1)
    out = (o.kind, o.exit_code, tuple((a.kind, a.mode, a.cell_hash) for a in o.actions),
           o.action_result if o.kind == "accepted" and not o.action_skipped else 0)
    return (seqno, key, out, (T.get_method(GET_SEQNO), T.get_method(GET_PUBLIC_KEY)), T.data_cell().hash.hex())  # the whole stored c4


def u64_values(s):
    return [("seqno", s[0])]


def same(a, b):
    return a == b


def show_state(s):
    return f"seqno={s[0]} key={s[1]}" + (f" | {s[2]} | getters {s[3]} | c4 {s[4][:16]}" if len(s) > 4 else "")


def show_op(op):
    k, vu, mseq, msgs, shape, kind, dishonest, aims = op
    if kind == 1:
        return f"internal from another account, 1 TON, body word {mseq}"
    return (f"external key={k}" + (" (signature over a different cell)" if dishonest else "") + ("" if V1 else f" valid_until=now{vu:+d}") + f" seqno={mseq} msgs={list(msgs)}"
            + ("" if shape == 0 else f" shape={shape}") + (f" aimed at {sorted(aims)}" if aims else ""))
