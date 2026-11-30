"""binding.py — the project-owned binding for wallet v5 r1 (W5) on the TON-TVM reference executor.

As examples/wallet-v3r2-ton-tvm, for wallet v5 r1 (persistent data: signatures allowed, seqno, wallet
id, public key, the dictionary of extensions: address hash -> true). Each step is a signed external
("sign"), a signed internal ("sint"), an extension action ("extn") from one of eight extension
addresses or from another workchain, or another internal. Compared after every step: the outcome kind,
the exact exit code, the action list exactly (mode and message cell hash, in order), the action phase's
result, the persistent data afterwards (decoded field by field; the extensions as a set of the eight
addresses) and the get-methods is_signature_allowed, seqno, get_subwallet_id, get_public_key and
get_extensions (the dictionary cell's hash) run on the state afterwards.

Modelling assumptions (state them in the review note):
- sigOk is Ed25519 (PyNaCl) of the signed part's hash (the body without its last 512 bits) against the
  stored key, computed from the body sent;
- the wallet is in workchain 0; extensions: eight addresses in workchain 0; address 8 is in workchain -1;
- the c5 list: 0..3 send_msg actions (internal messages from addr_none, 0.01 TON each, modes 0..3), or
  one action that is not send_msg (reserve currency: c5ok false);
- extended actions: 0..3 of add, remove (an address of the eight or the other workchain), set
  signatures allowed (true/false) and an unsupported prefix, the first in the body, each next one in a
  reference;
- an external with the wrong prefix keeps its full length; a body without its fields (shape 2) lacks
  the seqno; a signed internal "too short" is only the prefix and one field;
- every step starts from the model's state (the account re-created with the pinned code and the
  oracle's data).
"""
import fv_ton_tvm
from nacl.signing import SigningKey
from pytoniq_core import Address, Builder, Cell, CurrencyCollection, HashMap, InternalMsgInfo, MessageAny

ORACLE_FUNCS = {f"fv_w5_{n}": 16 for n in ("exit", "accepted", "seqno", "sig", "exts", "sends")}
IMPL_MODULE = None
T = None
KEYS = [SigningKey(bytes([i]) * 32) for i in range(1, 4)]  # generated keys only
GET_SIG, GET_SEQNO, GET_WALLET_ID, GET_PUBLIC_KEY, GET_EXTENSIONS = 88459, 85143, 81467, 78748, 117729
U32 = (0, 1, 2, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFE, 0xFFFFFFFF)
EXT = [bytes([0x40 + p]) * 32 for p in range(8)]
SIGN, SINT, EXTN = 0x7369676E, 0x73696E74, 0x6578746E


def warm_up():
    global T
    T = fv_ton_tvm.get()
    T.deploy(_data((1, 0, 0, 0, 0)))


def _pick_u32(inp):
    return U32[inp.byte() % len(U32)] if inp.bool() else inp.raw_u64() & 0xFFFFFFFF


def _ext_dict(em):
    hm = HashMap(256, value_serializer=lambda v, b: b.store_int(-1, 1))
    for p in range(8):
        if em >> p & 1:
            hm.set_int_key(int.from_bytes(EXT[p], "big"), True)
    return hm.serialize()


def _data(s):
    sig, seqno, wid, em, key = s[:5]
    return (Builder().store_int(-1 if sig else 0, 1).store_uint(seqno, 32).store_uint(wid, 32)
            .store_bytes(bytes(KEYS[key].verify_key)).store_dict(_ext_dict(em)).end_cell())


def initial_state(inp):
    """(signatures allowed, seqno, wallet id, extension mask, index of the stored key)."""
    sig = int(inp.byte() % 4 != 3)
    c = inp.byte() % 3
    em = 0 if c == 0 else 1 << (inp.byte() % 8) if c == 1 else inp.byte()   # none, exactly one, any
    return (sig, _pick_u32(inp), _pick_u32(inp), em, inp.byte() % len(KEYS))


def _acts(inp, em):
    """(c5ok, ((mode, dest byte, value), ...), ((kind, arg), ...)); an add or remove names a recorded
    extension two times in three when there is one."""
    c5ok = int(inp.byte() % 8 != 7)
    sends = tuple(((3, 2, 1, 0, 3, 2, 1, 0, 18, 66, 130, 131)[inp.byte() % 12], inp.byte(), 10 ** 7 + inp.byte())   # above 3 only with +2
                  for _ in range(inp.byte() % 4))
    if any(m > 3 for m, _, _ in sends):  # a mode above 3 (e.g. +128, all the balance): every message then has +2, so a later
        sends = tuple((m | 2, d, x) for m, d, x in sends)  # send cannot fail the action phase (outside the model)
    present = [p for p in range(8) if em >> p & 1]
    xs = []
    for _ in range(inp.byte() % 4):
        kind = inp.byte() % 4
        if kind < 2:
            arg = present[inp.byte() % len(present)] if present and inp.byte() % 3 != 2 else inp.byte() % 9
        else:
            arg = inp.byte() % 2 if kind == 2 else 0
        xs.append((kind, arg))
    return (c5ok, sends, tuple(xs))


def make_op(inp, s):
    """(kind, key, wallet id, valid_until offset, seqno, shape, acts, sender); kind 0 external, 1 signed
    internal, 2 extension action, 3 another internal. A zero byte (also an exhausted input) picks the
    expected value, so short inputs reach the accept."""
    sig, seqno, wid, em, key = s[:5]
    kind = (0, 0, 0, 0, 1, 1, 2, 3)[inp.byte() % 8]
    k = key if inp.byte() % 4 != 3 else inp.byte() % len(KEYS)
    mwid = wid if inp.byte() % 6 != 5 else inp.raw_u64() & 0xFFFFFFFF
    vu = (60, 1, 2 ** 31, 0, -5)[inp.byte() % 5]
    mseq = seqno if inp.byte() % 4 != 3 else (seqno + (1, -1)[inp.byte() % 2]) % 2 ** 32
    shape = (0, 0, 0, 0, 0, 0, 1, 2)[inp.byte() % 8]   # 1: wrong prefix (external) / too short (internal); 2: no seqno
    present = [p for p in range(8) if em >> p & 1]
    sender = present[inp.byte() % len(present)] if present and inp.byte() % 3 != 2 else inp.byte() % 9
    return (kind, k, mwid, vu, mseq, shape, _acts(inp, em), sender)


def _msg(dest, value):
    return MessageAny(InternalMsgInfo(True, True, False, None, Address((0, bytes([dest]) * 32)),
                                      CurrencyCollection(value), 0, 0, 0, 0), None, Cell.empty()).serialize()


def _c5(acts):
    """The c5 out_list cell (prev reference first, then the action), or None for no list."""
    c5ok, sends, _ = acts
    if not c5ok:   # one action_reserve_currency: not send_msg
        return Builder().store_ref(Cell.empty()).store_uint(0x36E6B809, 32).store_uint(0, 8).store_coins(0).store_bit(0).end_cell()
    if not sends:
        return None
    cur = Cell.empty()
    for mode, dest, value in sends:
        cur = Builder().store_ref(cur).store_uint(0x0EC3C86D, 32).store_uint(mode, 8).store_ref(_msg(dest, value)).end_cell()
    return cur


def _xact(b, x):
    kind, arg = x
    if kind in (0, 1):
        b.store_uint(2 + kind, 8).store_address(Address((-1, bytes(32)) if arg == 8 else (0, EXT[arg])))
    elif kind == 2:
        b.store_uint(4, 8).store_int(-1 if arg else 0, 1)
    else:
        b.store_uint(0x05, 8)
    return b


def _store_acts(b, acts):
    _, _, xs = acts
    b.store_maybe_ref(_c5(acts)).store_int(-1 if xs else 0, 1)
    if xs:
        nxt = None
        for x in reversed(xs[1:]):
            cb = _xact(Builder(), x)
            if nxt is not None:
                cb.store_ref(nxt)
            nxt = cb.end_cell()
        _xact(b, xs[0])
        if nxt is not None:
            b.store_ref(nxt)
    return b


def _signed_body(s, op, prefix):
    kind, k, mwid, vu, mseq, shape, acts, _ = op
    until = min(max(T.now + vu, 0), 2 ** 32 - 1)
    sb = Builder().store_uint(prefix if not (kind == 0 and shape == 1) else 0x12345678, 32).store_uint(mwid, 32)
    if kind == 1 and shape == 1:   # too short for a signed internal: ignored
        return sb.end_cell(), until, 0
    sb.store_uint(until, 32)
    if shape != 2:
        sb.store_uint(mseq, 32)
        _store_acts(sb, acts)
    signed = sb.end_cell()
    sig = KEYS[k].sign(signed.hash).signature
    try:
        KEYS[s[4]].verify_key.verify(signed.hash, sig)
        ok = 1
    except Exception:
        ok = 0
    return Builder().store_cell(signed).store_bytes(sig).end_cell(), until, ok


def _body(s, op):
    kind = op[0]
    if kind == 0:
        return _signed_body(s, op, SIGN)
    if kind == 1:
        return _signed_body(s, op, SINT)
    if kind == 2:
        return _store_acts(Builder().store_uint(EXTN, 32).store_uint(0x1122334455667788, 64), op[6]).end_cell(), 0, 0
    return Builder().store_uint(0x0F0F0F0F, 32).end_cell(), 0, 0


def _enc(acts):
    c5ok, sends, xs = acts
    md = len(sends) | sum(m << (3 + 8 * i) for i, (m, _, _) in enumerate(sends))
    xe = len(xs) | sum((kd | a << 2) << (2 + 8 * i) for i, (kd, a) in enumerate(xs))
    return c5ok, md, xe


def oracle_step(lib, s, op):
    sig, seqno, wid, em, key = s[:5]
    kind, k, mwid, vu, mseq, shape, acts, sender = op
    _, until, ok = _body(s, op)
    c5ok, md, xe = _enc(acts)
    args = (kind, sig, seqno, wid, em, T.now, int(not (kind == 0 and shape == 1)), int(shape != 2 and not (kind == 1 and shape == 1)),
            ok, mwid, until, mseq, c5ok, md, xe, sender)
    n = lib.fv_w5_sends(*args)
    sends = tuple(("send", m, _msg(d, v).hash.hex()) for m, d, v in acts[1][:n])
    out = ("accepted" if lib.fv_w5_accepted(*args) else "rejected", lib.fv_w5_exit(*args), sends, 0)
    nsig, nseq, nem = lib.fv_w5_sig(*args), lib.fv_w5_seqno(*args), lib.fv_w5_exts(*args)
    d = _ext_dict(nem)
    getters = ((0, (-1 if nsig else 0,)), (0, (nseq,)), (0, (wid,)), (0, (int.from_bytes(bytes(KEYS[key].verify_key), "big"),)),
               (0, (d.hash.hex() if d is not None else repr(None),)))
    return (nsig, nseq, wid, nem, key, out, getters, _data((nsig, nseq, wid, nem, key)).hash.hex())  # the whole c4, as stored


def _read_exts(sl):
    d = sl.load_dict(256, value_deserializer=lambda v: (v.remaining_bits, v.remaining_refs, v.preload_int(1) if v.remaining_bits else None)) or {}
    mask, rest = 0, []
    for h, v in d.items():
        p = next((i for i in range(8) if int.from_bytes(EXT[i], "big") == h), None)
        if p is None or v != (1, 0, -1):
            rest.append(f"{h:#x}:{v}")
        else:
            mask |= 1 << p
    return mask if not rest else f"{mask} and outside the eight: {rest[:2]}"


def impl_step(impl, s, op):
    T.set_data(_data(s))
    body = _body(s, op)[0]
    if op[0] == 0:
        o = T.external(body)
    else:
        src = Address((-1, bytes(32))) if op[0] == 2 and op[7] == 8 else Address((0, EXT[op[7]] if op[7] < 8 else bytes([0x77]) * 32))
        o = T.internal(src, 10 ** 9, body)
    d = T.data_cell().begin_parse()
    sig, seqno, wid, pk = d.load_int(1), d.load_uint(32), d.load_uint(32), d.load_bytes(32)
    em = _read_exts(d)
    if d.remaining_bits or d.remaining_refs:
        em = f"{em} and {d.remaining_bits} bits, {d.remaining_refs} refs after the extensions"
    key = next((i for i, kk in enumerate(KEYS) if bytes(kk.verify_key) == pk), -1)
    out = (o.kind, o.exit_code, tuple((a.kind, a.mode, a.cell_hash) for a in o.actions),
           o.action_result if o.kind == "accepted" and not o.action_skipped else 0)
    getters = (T.get_method(GET_SIG), T.get_method(GET_SEQNO), T.get_method(GET_WALLET_ID), T.get_method(GET_PUBLIC_KEY),
               T.get_method(GET_EXTENSIONS))
    return ({-1: 1, 0: 0}.get(sig, sig), seqno, wid, em, key, out, getters, T.data_cell().hash.hex())  # the whole stored c4 cell


def u64_values(s):
    return [("seqno", s[1]), ("wallet id", s[2])]


def same(a, b):
    return a == b


def show_state(s):
    sig, seqno, wid, em, key = s[:5]
    return (f"signatures={'allowed' if sig == 1 else 'disallowed' if sig == 0 else sig} seqno={seqno} wallet_id={wid} "
            f"extensions={em if isinstance(em, str) else [p for p in range(8) if em >> p & 1]} key={key}"
            + (f" | {s[5]} | getters {s[6]}" if len(s) > 5 else "") + (f" | c4 {s[7][:16]}" if len(s) > 7 else ""))


def show_op(op):
    kind, k, mwid, vu, mseq, shape, acts, sender = op
    c5ok, sends, xs = acts
    a = (f" c5={'not send_msg' if not c5ok else [m for m, _, _ in sends]}"
         f" ext={[('add', 'remove', 'set signatures', 'unsupported')[kd] + ('' if kd == 3 else f' {g}') for kd, g in xs]}")
    if kind == 3:
        return "another internal"
    if kind == 2:
        return f"extn from {'extension ' + str(sender) if sender < 8 else 'workchain -1'}" + a
    return (f"{('external', 'signed internal')[kind]} key={k} wallet_id={mwid} valid_until=now{vu:+d} seqno={mseq}"
            + ("" if shape == 0 else f" shape={shape}") + a)
