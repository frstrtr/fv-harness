"""binding.py — the project-owned binding for the standard wallet v3 r2 on the TON-TVM reference executor.

The decode, compare and mismatch loop is the harness's (fuzz/python/fv_diff.py); the emulator, the
deployment and the decoding of each outcome are the harness's too (fuzz/ton-tvm/fv_ton_tvm.py). This
file says how a model state becomes the wallet's persistent data, how a request becomes an external
message, and which outcome the model implies. It is trusted and human-reviewed.

Compared after every message: the outcome kind (accepted: a transaction; rejected: the wallet did not
accept the external), the exact exit code, the action list exactly (each send with its mode and the
hash of its message cell, in order), the action phase's result, the persistent data afterwards
(seqno, subwallet id, public key), and the get-methods `seqno` and `get_public_key` run on the state
afterwards (statement S7: exit code 0 and the stored values). Gas is not compared.

Modelling assumptions (state them in the review note):
- the signature check is `sigOk`: Ed25519 (PyNaCl) of the signed body's hash against the stored key,
  computed here from the message actually sent, never from what the generator intended;
- message bodies are well formed (a 512-bit signature, three 32-bit fields, then 0..4 (mode, message)
  pairs and nothing else), or one of two malformed shapes: a head without its seqno field (shape 1),
  or one bit left after the last message (shape 2);
- outbound messages have source addr_none; their values are drawn from 1 nanoton to above the balance, or aimed
  at the fit boundary (see VALUES); the action phase is modelled (Model.transact): the sends in order, the
  forward fee of each from the pinned config's msg_forward_prices (Ton.fwd_fee, the oracle's own reading of the
  message cell), +1 (fees paid separately), +2 (a send that does not fit is skipped), +128 (all the balance);
  +16 changes nothing for an external; +64 takes the compute phase's fees from the value (measured on the
  pinned emulator; not modelled: see GAS64 and _band; a +64 send is never aimed at its own fee boundary). A send without
  +2 that does not fit fails the phase with 37 and the new c4 is discarded (the same message replays). The
  balance the phase starts from is the deploy value less GAS_MARGIN (gas is not modelled, and no value the
  generator makes lies within GAS_MARGIN of a boundary on the wrong side); balance, fees and gas themselves
  are not compared;
- steps: externals (also with a valid key's signature over a different cell, a malformed head, a bit after
  the last message, or a message reference without its mode byte) and internal messages from another
  account (1 TON, a 32-bit body), which the wallet must ignore;
- the whole stored c4 cell is compared (its hash against the cell the model's state serialises to), so
  trailing bits or references the code might store are seen, not only the fields read;
- every step starts from the model's state: the account is re-created with the pinned code and the
  oracle's persistent data before each message (deployments are not counted as the step's transaction).
"""
import fv_ton_tvm
from nacl.signing import SigningKey
from pytoniq_core import Address, Builder, Cell, CurrencyCollection, InternalMsgInfo, MessageAny

ORACLE_FUNCS = {**{f"fv_w3_{n}": 8 for n in ("exit", "accepted", "seqno", "emits")},
                **{f"fv_w3_internal_{n}": 1 for n in ("exit", "seqno")}, **{f"fv_w3_tx_{n}": 19 for n in ("result", "seqno")}}
IMPL_MODULE = None  # the implementation is the wallet's code, run by fv_ton_tvm

U32 = (0, 1, 2, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFE, 0xFFFFFFFF, 698983191)
MODES = (0, 1, 2, 3, 0, 1, 2, 3, 128, 129, 130, 1, 16, 18, 64, 66)   # the action phase is modelled (transact)
VALUES = (10 ** 7, 10 ** 7, 10 ** 7, 10 ** 7, 1, 4 * 10 ** 11, 6 * 10 ** 11, 2 * 10 ** 12, "fill", "over", "fee", "fee-1")
# "fill" / "over" (the last send only): the value that leaves exactly 0 of the model's balance, and one
# GAS_MARGIN above what is left (the fit boundary on both sides; the same outcome for any gas in (0, GAS_MARGIN)).
# "fee" / "fee-1": a value equal to its forward fee, and one less (the boundary of a send without +1).
# The action phase starts from the deploy balance minus the compute phase's gas, which the model does not know:
# it is told GAS_MARGIN less. Every sum the generator can make from VALUES (and their fees) is either at most
# 8 * 10^11 + 4 * 10^7 + fees or at least 10^12 (= DEPLOY_VALUE), so with gas below GAS_MARGIN the outcome is the
# same for any deduction in [0, GAS_MARGIN): gas, the import fee of the external and the deploy's fees, about
# 3-6 * 10^5 measured on the pinned emulator. Earlier +64 sends move these sums (GAS64): _band
# checks every send's fit at both ends of that range.
GAS_MARGIN = 10 ** 7   # gas, the external's import fee and the deploy's own fees: about 3-6 * 10^5 measured
AVAIL = fv_ton_tvm.DEPLOY_VALUE - GAS_MARGIN   # the balance the model's action phase starts from
INTERNAL_SRC = Address((0, b"\x22" * 32))
T = None
SRC = None  # outbound messages' source: addr_none, which the action phase fills in (any other address is refused, 35)
KEYS = [SigningKey(bytes([i]) * 32) for i in range(1, 5)]  # generated keys only; never a real wallet's


def warm_up():
    global T
    T = fv_ton_tvm.get()
    T.deploy(_data((0, 0, 0)))


GET_SEQNO, GET_PUBLIC_KEY = 85143, 78748  # method ids: crc16(name) | 0x10000


def _pubkey_int(key):
    return int.from_bytes(bytes(KEYS[key].verify_key), "big")


def _pick_u32(inp):
    return U32[inp.byte() % len(U32)] if inp.bool() else inp.raw_u64() & 0xFFFFFFFF


def _data(s):
    seqno, sub, key = s[:3]  # the oracle's state carries the outcome as a fourth field
    return Builder().store_uint(seqno, 32).store_uint(sub, 32).store_bytes(bytes(KEYS[key].verify_key)).end_cell()


def initial_state(inp):
    """(seqno, subwallet id, index of the stored key)."""
    return (_pick_u32(inp), _pick_u32(inp), inp.byte() % len(KEYS))


def make_op(inp, s):
    """(signing key index, subwallet, valid_until offset, seqno, ((mode, dest byte, value), ...), shape, kind,
    dishonest, the boundaries aimed at)."""
    seqno, sub, key = s[:3]  # the oracle's state carries the outcome as a fourth field
    k = key if inp.byte() % 4 else inp.byte() % len(KEYS)           # mostly the stored key
    msw = sub if inp.byte() % 4 else _pick_u32(inp)
    vu = (0, 1, -1, 60, -60, 2 ** 31)[inp.byte() % 6]                 # valid_until = now + vu (clamped to u32)
    mseq = seqno if inp.byte() % 3 else (seqno + (inp.byte() % 3) - 1) % 2 ** 32
    msgs = tuple((MODES[inp.byte() % len(MODES)], inp.byte(), VALUES[inp.byte() % len(VALUES)]) for _ in range(inp.byte() % 5))
    shape = (0, 0, 0, 0, 0, 1, 2, 3)[inp.byte() % 8]  # mostly well formed
    if shape == 1:  # a head without its seqno: nothing may follow, or the wallet reads the next bits as the seqno
        msgs = ()
    if shape == 3:  # one more message reference without its mode byte (a cell has at most four references)
        msgs = msgs[:3]
    msgs, aims = _values(msgs)
    kind = 1 if inp.byte() % 8 == 7 else 0        # 1: an internal message instead (the wallet must ignore it)
    dishonest = int(inp.byte() % 8 == 6)          # the stored key's signature over a different cell
    return (k, msw, vu, mseq, msgs, shape, kind, dishonest, aims)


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


def _body(s, op):
    k, msw, vu, mseq, msgs, shape = op[:6]
    dishonest = op[7]
    until = min(max(T.now + vu, 0), 2 ** 32 - 1)
    b = Builder().store_uint(msw, 32).store_uint(until, 32)
    if shape != 1:  # shape 1: the head ends before the seqno field
        b.store_uint(mseq, 32)
    cells = []
    for mode, dest, value in msgs:
        m = _msg(dest, value)
        b.store_uint(mode, 8).store_ref(m)
        cells.append((mode, m.hash.hex()))
    if shape == 2:  # shape 2: one bit after the last message
        b.store_uint(1, 1)
    if shape == 3:  # shape 3: a message reference without its mode byte
        b.store_ref(Cell.empty())
    signing = b.end_cell()
    sig = KEYS[k].sign(Builder().store_cell(signing).store_uint(1, 1).end_cell().hash if dishonest else signing.hash).signature
    stored = KEYS[s[2]].verify_key
    try:
        stored.verify(signing.hash, sig)
        ok = 1
    except Exception:
        ok = 0
    return Builder().store_bytes(sig).store_cell(signing).end_cell(), until, ok, tuple(cells)


def _sends(op):
    """(avail, n, packed modes, 4 values, 4 forward fees) for fv_w3_tx_*: the sends as the action phase sees them."""
    msgs = op[4]
    vals = [v for _, _, v in msgs] + [0] * (4 - len(msgs))
    fees = [T.fwd_fee(_msg(d, v)) for _, d, v in msgs] + [0] * (4 - len(msgs))  # the oracle's own reading
    md = sum(m << (8 * i) for i, (m, _, _) in enumerate(msgs))
    return (AVAIL, len(msgs), md, *vals, *fees)


def oracle_step(lib, s, op):
    seqno, sub, key = s[:3]  # the oracle's state carries the outcome as a fourth field
    _, msw, _, mseq, _, shape, kind = op[:7]
    if kind == 1:  # an internal message: recvInternal
        new_seqno = lib.fv_w3_internal_seqno(seqno)
        out = ("accepted", lib.fv_w3_internal_exit(seqno), (), 0)
        return (new_seqno, sub, key, out, ((0, (new_seqno,)), (0, (_pubkey_int(key),))), _data((new_seqno, sub, key)).hash.hex())
    _, until, ok, cells = _body(s, op)
    args = (seqno, sub, T.now, ok, msw, until, mseq, 2 if shape == 3 else shape)
    exit_code = lib.fv_w3_exit(*args)
    accepted = lib.fv_w3_accepted(*args)
    acts = tuple(("send", m, h) for m, h in cells) if lib.fv_w3_emits(*args) else ()
    tx = args + _sends(op)                                    # the transaction: compute, then action phase
    out = ("accepted" if accepted else "rejected", exit_code, acts, lib.fv_w3_tx_result(*tx))
    new_seqno = lib.fv_w3_tx_seqno(*tx)
    getters = ((0, (new_seqno,)), (0, (_pubkey_int(key),)))  # S7: the getters return the stored values
    return (new_seqno, sub, key, out, getters, _data((new_seqno, sub, key)).hash.hex())  # the whole c4 cell, as stored


def impl_step(impl, s, op):
    T.set_data(_data(s))
    if op[6] == 1:  # an internal message from another account, 1 TON, a 32-bit body
        o = T.internal(INTERNAL_SRC, 10 ** 9, Builder().store_uint(op[1], 32).end_cell())
    else:
        o = T.external(_body(s, op)[0])
    d = T.data_cell().begin_parse()
    seqno, sub, pk = d.load_uint(32), d.load_uint(32), d.load_bytes(32)
    key = next((i for i, k in enumerate(KEYS) if bytes(k.verify_key) == pk), -1)
    out = (o.kind, o.exit_code, tuple((a.kind, a.mode, a.cell_hash) for a in o.actions),
           o.action_result if o.kind == "accepted" and not o.action_skipped else 0)
    getters = (T.get_method(GET_SEQNO), T.get_method(GET_PUBLIC_KEY))
    return (seqno, sub, key, out, getters, T.data_cell().hash.hex())  # the whole stored c4 cell (trailing bits or refs differ)


def u64_values(s):
    return [("seqno", s[0]), ("subwallet", s[1])]


def same(a, b):
    return a == b


def show_state(s):
    return (f"seqno={s[0]} subwallet={s[1]} key={s[2]}" + (f" | {s[3]}" if len(s) > 3 else "") + (f" | getters {s[4]}" if len(s) > 4 else "")
            + (f" | c4 {s[5][:16]}" if len(s) > 5 else ""))


def show_op(op):
    k, msw, vu, mseq, msgs, shape, kind, dishonest, aims = op
    if kind == 1:
        return f"internal from another account, 1 TON, body word {msw}"
    return (f"external key={k}" + (" (signature over a different cell)" if dishonest else "")
            + f" subwallet={msw} valid_until=now{vu:+d} seqno={mseq} msgs={list(msgs)}"
            + ("" if shape == 0 else f" shape={('', 'head without seqno', 'a bit after the last message', 'a reference without its mode')[shape]}")
            + (f" aimed at {sorted(aims)}" if aims else ""))
