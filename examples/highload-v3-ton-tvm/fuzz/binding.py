"""binding.py — the project-owned binding for highload wallet v3 on the TON-TVM reference executor.

As examples/wallet-v3r2-ton-tvm, for highload wallet v3 (persistent data: public key, subwallet id,
the dictionaries of processed query ids `old_queries` and `queries` (13-bit shift -> a 1023-bit cell,
one bit per bit number), the last clean time and the timeout). Compared after every external: the
outcome kind, the exact exit code, the action list exactly, the action phase's result, the persistent
data afterwards (decoded field by field; the dictionaries as sets of (shift, bit)), and the
get-methods get_public_key, get_subwallet_id, get_last_clean_time, get_timeout and processed? (on the
step's query, without clean-up) run on the state afterwards.

Modelling assumptions (state them in the review note):
- sigOk is Ed25519 (PyNaCl) of the inner cell's hash against the stored key, computed from the message
  actually sent;
- the generator's domain: shifts 0..3, bit numbers 0..14 and 1023 (the bit a 1023-bit cell lacks);
  stored query sets use bit numbers 0..14 only (the contract never stores 1023). A stored dictionary
  outside that domain is reported as such and compared, so it can only mismatch;
- the body is a reference to the inner cell and a 512-bit signature (shape 0), or with one bit after
  the signature (shape 1: malformed body), or the inner cell with one bit after its last field (shape 2);
- the message to send: a well-formed internal message from addr_none with 0.01 TON (kind 0), an
  external-out message (1), an internal message with a source address (2), one with a state-init (3),
  one with the bounced flag (4); send modes 0..3;
- every step starts from the model's state (the account re-created with the pinned code and the
  oracle's data).
"""
import fv_ton_tvm
from nacl.signing import SigningKey
from pytoniq_core import (Address, Builder, Cell, CurrencyCollection, ExternalOutMsgInfo, HashMap, InternalMsgInfo,
                          MessageAny, StateInit)

ORACLE_FUNCS = {f"fv_hl3_{n}": 15 for n in ("exit", "accepted", "old", "queries", "last_clean", "sends")}
IMPL_MODULE = None
T = None
KEYS = [SigningKey(bytes([i]) * 32) for i in range(1, 4)]  # generated keys only
GET_PUBLIC_KEY, GET_SUBWALLET, GET_LAST_CLEAN, GET_TIMEOUT, PROCESSED = 78748, 81467, 80822, 105070, 117746
BITS = tuple(range(15)) + (1023,)
STORED = sum(1 << (sh * 16 + b) for sh in range(4) for b in range(15))   # the mask bits a stored set may use
TIMEOUTS = (1, 60, 3600, 2 ** 22 - 1)


def warm_up():
    global T
    T = fv_ton_tvm.get()
    T.deploy(_data((0, 0, 0, 0, 60, 0)))


def _pick_u32(inp):
    return (0, 1, 0x7FFFFFFF, 0xFFFFFFFF)[inp.byte() % 4] if inp.bool() else inp.raw_u64() & 0xFFFFFFFF


def _pick_mask(inp):
    c = inp.byte() % 4
    if c == 0:
        return 0
    if c == 1:
        sh, b = inp.byte() % 4, inp.byte() % 15
        return 1 << (sh * 16 + b)
    return inp.raw_u64() & STORED


def _dict(mask):
    hm = HashMap(13, value_serializer=lambda v, b: b.store_ref(v))
    for sh in range(4):
        v = sum(1 << (1022 - b) for b in range(15) if mask >> (sh * 16 + b) & 1)
        if v:
            hm.set_int_key(sh, Builder().store_uint(v, 1023).end_cell())
    return hm.serialize()


def _data(s):
    sw, om, qm, lc, to, key = s[:6]
    return (Builder().store_bytes(bytes(KEYS[key].verify_key)).store_uint(sw, 32).store_dict(_dict(om))
            .store_dict(_dict(qm)).store_uint(lc, 64).store_uint(to, 22).end_cell())


def _pubkey_int(key):
    return int.from_bytes(bytes(KEYS[key].verify_key), "big")


def initial_state(inp):
    """(subwallet, old mask, queries mask, last clean time, timeout, index of the stored key)."""
    sw = _pick_u32(inp)
    to = TIMEOUTS[inp.byte() % 4]
    om, qm = _pick_mask(inp), _pick_mask(inp)
    lc = max(T.now - (0, to - 1, to, to + 1, 2 * to - 1, 2 * to, 2 * to + 1, -5)[inp.byte() % 8], 0)
    return (sw, om, qm, lc, to, inp.byte() % len(KEYS))


def make_op(inp, s):
    """(signing key, subwallet, timeout, shift, bit, created_at, mode, message kind, shape, dest byte, value)."""
    sw, om, qm, lc, to, key = s[:6]
    # a zero byte (also an exhausted input) picks the expected value, so short inputs reach the accept
    k = key if inp.byte() % 4 != 3 else inp.byte() % len(KEYS)
    msw = sw if inp.byte() % 6 != 5 else inp.raw_u64() & 0xFFFFFFFF
    mto = to if inp.byte() % 6 != 5 else (to + 1) % 2 ** 22
    present = [(i // 16, i % 16) for i in range(64) if (om | qm) >> i & 1]
    if present and inp.byte() % 3 == 2:
        sh, b = present[inp.byte() % len(present)]
    else:
        sh, b = inp.byte() % 4, BITS[inp.byte() % 16]
    ca = max(T.now - (0, 1, to - 1, to, to + 1, -1)[inp.byte() % 6], 0)
    mode = (0, 1, 2, 3, 0, 1, 2, 3, 16, 64, 128, 129)[inp.byte() % 12]   # the wallet always adds +2 (ignore errors)
    kind = (0, 0, 0, 0, 1, 2, 3, 4)[inp.byte() % 8]
    shape = (0, 0, 0, 0, 0, 0, 1, 2)[inp.byte() % 8]
    return (k, msw, mto, sh, b, ca, mode, kind, shape, inp.byte(), 10 ** 7 + inp.byte())


def _message(op):
    _, _, _, _, _, _, _, kind, _, dest, value = op
    to = Address((0, bytes([dest]) * 32))
    if kind == 1:
        return MessageAny(ExternalOutMsgInfo(Address((0, bytes(32))), None, 0, 0), None, Cell.empty()).serialize()
    src = Address((0, bytes([dest ^ 0xFF]) * 32)) if kind == 2 else None
    init = StateInit(code=Cell.empty(), data=Cell.empty()) if kind == 3 else None
    info = InternalMsgInfo(True, True, kind == 4, src, to, CurrencyCollection(value), 0, 0, 0, 0)
    return MessageAny(info, init, Cell.empty()).serialize()


def _body(s, op):
    k, msw, mto, sh, b, ca, mode, kind, shape, _, _ = op
    m = _message(op)
    ib = (Builder().store_uint(msw, 32).store_ref(m).store_uint(mode, 8).store_uint(sh, 13).store_uint(b, 10)
          .store_uint(ca, 64).store_uint(mto, 22))
    if shape == 2:
        ib.store_uint(1, 1)
    inner = ib.end_cell()
    sig = KEYS[k].sign(inner.hash).signature
    try:
        KEYS[s[5]].verify_key.verify(inner.hash, sig)
        ok = 1
    except Exception:
        ok = 0
    bb = Builder().store_ref(inner).store_bytes(sig)
    if shape == 1:
        bb.store_uint(1, 1)
    return bb.end_cell(), ok, m


def _qid(op):
    sh, b = op[3], op[4]
    return (sh << 10) | (b if b != 1023 else 0)


def oracle_step(lib, s, op):
    sw, om, qm, lc, to, key = s[:6]
    k, msw, mto, sh, b, ca, mode, kind, shape, _, _ = op
    _, ok, m = _body(s, op)
    args = (sw, om, qm, lc, to, T.now, ok, int(shape != 1), int(shape != 2), msw, sh, b, ca, mto, kind)
    acts = (("send", mode | 2, m.hash.hex()),) if lib.fv_hl3_sends(*args) else ()
    out = ("accepted" if lib.fv_hl3_accepted(*args) else "rejected", lib.fv_hl3_exit(*args), acts, 0)
    nom, nqm, nlc = lib.fv_hl3_old(*args), lib.fv_hl3_queries(*args), lib.fv_hl3_last_clean(*args)
    qi = _qid(op)
    qbit = 1 << ((qi >> 10) * 16 + (qi & 1023))
    getters = ((0, (_pubkey_int(key),)), (0, (sw,)), (0, (nlc,)), (0, (to,)), (0, (-1 if (nom | nqm) & qbit else 0,)))
    return (sw, nom, nqm, nlc, to, key, out, getters, _data((sw, nom, nqm, nlc, to, key)).hash.hex())  # the whole c4, as stored


def _read_dict(sl):
    """A query dictionary as the generator's mask, or a string naming what is outside its domain."""
    d = sl.load_dict(13, value_deserializer=lambda v: v.load_ref()) or {}
    mask = 0
    for sh, cell in sorted(d.items()):
        cs = cell.begin_parse()
        if cs.remaining_bits != 1023 or cs.remaining_refs != 0:
            return f"shift {sh}: a {cs.remaining_bits}-bit cell with {cs.remaining_refs} refs"
        v = cs.load_uint(1023)
        bits = [b for b in range(1023) if v >> (1022 - b) & 1]
        if sh > 3 or not bits or bits[-1] > 14:
            return f"shift {sh}: bits {bits[:4]} outside the domain"
        for b in bits:
            mask |= 1 << (sh * 16 + b)
    return mask


def impl_step(impl, s, op):
    T.set_data(_data(s))
    body, _, _ = _body(s, op)
    o = T.external(body)
    d = T.data_cell().begin_parse()
    pk, sw = d.load_bytes(32), d.load_uint(32)
    om, qm = _read_dict(d), _read_dict(d)
    lc, to = d.load_uint(64), d.load_uint(22)
    if d.remaining_bits or d.remaining_refs:
        to = f"{to} and {d.remaining_bits} bits, {d.remaining_refs} refs after the timeout"
    key = next((i for i, kk in enumerate(KEYS) if bytes(kk.verify_key) == pk), -1)
    out = (o.kind, o.exit_code, tuple((a.kind, a.mode, a.cell_hash) for a in o.actions),
           o.action_result if o.kind == "accepted" and not o.action_skipped else 0)
    getters = (T.get_method(GET_PUBLIC_KEY), T.get_method(GET_SUBWALLET), T.get_method(GET_LAST_CLEAN),
               T.get_method(GET_TIMEOUT), T.get_method(PROCESSED, stack=(_qid(op), 0)))
    return (sw, om, qm, lc, to, key, out, getters, T.data_cell().hash.hex())  # the whole stored c4 cell


def u64_values(s):
    return [("subwallet", s[0]), ("last clean", s[3]), ("timeout", s[4])]


def same(a, b):
    return a == b


def _set(m):
    return m if isinstance(m, str) else "{" + ",".join(f"{i // 16}:{i % 16}" for i in range(64) if m >> i & 1) + "}"


def show_state(s):
    sw, om, qm, lc, to, key = s[:6]
    return (f"subwallet={sw} old={_set(om)} queries={_set(qm)} last_clean=now{lc - T.now:+d} timeout={to} key={key}"
            + (f" | {s[6]} | getters {s[7]}" if len(s) > 6 else "") + (f" | c4 {s[8][:16]}" if len(s) > 8 else ""))


def show_op(op):
    k, msw, mto, sh, b, ca, mode, kind, shape, dest, value = op
    return (f"external key={k} subwallet={msw} timeout={mto} query=({sh},{b}) created_at=now{ca - T.now:+d} mode={mode}"
            f" message={('internal', 'external-out', 'with source', 'with state-init', 'bounced')[kind]}"
            + ("" if shape == 0 else f" shape={shape}"))
