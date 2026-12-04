"""binding.py — the project-owned binding for wallet v4 r2 on the TON-TVM reference executor.

As examples/wallet-v3r2-ton-tvm, for wallet v4 r2 (persistent data: seqno, subwallet id, public key,
the dictionary of installed plugins: (workchain, address hash) -> nothing). Each step is an external
(ops 0-3, another op, no op) or an internal from one of the eight plugin addresses or from another
address ("plug" funds requests, "dstr" removals, another op, a short body). Compared after every step:
the outcome kind, the exact exit code, the action list exactly (mode and message cell hash, in order;
the messages the wallet builds itself are built here from the model's send kind, as the message layout
of block.tlb gives them), the action phase's result, the persistent data afterwards (decoded field by
field; the plugin dictionary as a set of the eight addresses), and the get-methods seqno,
get_subwallet_id, get_public_key and is_plugin_installed (on the step's plugin) run on the state
afterwards.

Modelling assumptions (state them in the review note):
- sigOk is Ed25519 (PyNaCl) of the signed cell's hash against the stored key, computed from the body
  sent;
- plugins: eight addresses, plugin p at workchain 0 (p < 4) or -1, hash of the state-init whose code is
  the byte p (so op 1 deploys exactly that address); internals also come from one other address;
- a funds request asks for 1 TON or for 10^5 TON; the account holds 1000 TON (DEPLOY_VALUE), so the
  first is covered and the second is not ("enough");
- internals are never bounced (the client sends only unbounced internal messages); the model's
  bounced branch is proved (V9) but not exercised here;
- op 0's sends: values from 1 nanoton to above the balance, or aimed at the fit boundary; the action phase is
  modelled as for wallet v3 r2 (Model.transact: forward fees from the pinned config, +1, +2, +128; a send
  without +2 that does not fit fails the phase with 37, and the new c4 is discarded, the seqno the code
  committed before its sends included); +16 changes nothing for an external, +64 takes the compute fees
  from the value (not modelled: see GAS64 and _band; a +64 send is never aimed at its own fee boundary); ops 1-3 send with mode 3;
- every step starts from the model's state (the account re-created with the pinned code and the
  oracle's data).
"""
import fv_ton_tvm
from nacl.signing import SigningKey
from pytoniq_core import Address, Builder, Cell, CurrencyCollection, HashMap, InternalMsgInfo, MessageAny, StateInit

ORACLE_FUNCS = {**{f"fv_v4_tx_{n}": 24 for n in ("result", "seqno", "plugins")},
                **{f"fv_v4_x_{n}": 13 for n in ("exit", "accepted", "seqno", "plugins", "send_kind", "send_count")},
                **{f"fv_v4_i_{n}": 9 for n in ("exit", "seqno", "plugins", "send_kind", "send_count")}}
IMPL_MODULE = None
T = None
KEYS = [SigningKey(bytes([i]) * 32) for i in range(1, 4)]  # generated keys only
GET_SEQNO, GET_SUBWALLET, GET_PUBLIC_KEY, IS_PLUGIN = 85143, 81467, 78748, 76407
U32 = (0, 1, 2, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFE, 0xFFFFFFFF)
INITS = [StateInit(code=Builder().store_uint(p, 8).end_cell(), data=Cell.empty()) for p in range(8)]
PLUGINS = [(0 if p < 4 else -1, INITS[p].serialize().hash) for p in range(8)]
OTHER = (0, b"\x77" * 32)
OPS = (0, 0, 0, 1, 2, 3, 7, 256)          # 256: no op byte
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

PLUG, DSTR = 0x706C7567, 0x64737472


def warm_up():
    global T
    T = fv_ton_tvm.get()
    T.deploy(_data((0, 0, 0, 0)))


def _pick_u32(inp):
    return U32[inp.byte() % len(U32)] if inp.bool() else inp.raw_u64() & 0xFFFFFFFF


def _key264(p):
    wc, h = PLUGINS[p]
    return (wc & 0xFF) << 256 | int.from_bytes(h, "big")


def _data(s):
    seqno, sw, pm, key = s[:4]
    hm = HashMap(264, value_serializer=lambda v, b: b)
    for p in range(8):
        if pm >> p & 1:
            hm.set_int_key(_key264(p), None)
    return (Builder().store_uint(seqno, 32).store_uint(sw, 32).store_bytes(bytes(KEYS[key].verify_key))
            .store_dict(hm.serialize()).end_cell())


def initial_state(inp):
    """(seqno, subwallet, plugin mask, index of the stored key)."""
    return (_pick_u32(inp), _pick_u32(inp), inp.byte() if inp.bool() else 0, inp.byte() % len(KEYS))


def make_op(inp, s):
    """("x", key, subwallet, valid_until offset, seqno, op, plugin, msgs, shape, amount, qid) or
    ("i", sender, op, enough, bounce, qid, short); a zero byte (also an exhausted input) picks the
    expected value, so short inputs reach the accept."""
    seqno, sw, pm, key = s[:4]
    if inp.byte() % 4 == 3:
        sender = inp.byte() % 9                      # 8: not a plugin address
        op = inp.byte() % 3
        return ("i", sender, op, int(inp.byte() % 4 != 3), int(inp.bool()), inp.raw_u64(), int(inp.byte() % 8 == 7))
    k = key if inp.byte() % 4 != 3 else inp.byte() % len(KEYS)
    msw = sw if inp.byte() % 6 != 5 else inp.raw_u64() & 0xFFFFFFFF
    vu = (60, 1, 2 ** 31, 0, -5)[inp.byte() % 5]
    mseq = seqno if inp.byte() % 4 != 3 else (seqno + (1, -1)[inp.byte() % 2]) % 2 ** 32
    op = OPS[inp.byte() % 8]
    plugin = inp.byte() % 8
    msgs = tuple((MODES[inp.byte() % len(MODES)], inp.byte(), VALUES[inp.byte() % len(VALUES)]) for _ in range(inp.byte() % 4))
    shape = (0, 0, 0, 0, 0, 1, 2, 3)[inp.byte() % 8]   # 1: no seqno field; 2: arguments cut short; 3: trailing bit
    msgs, aims = _values(msgs)
    return ("x", k, msw, vu, mseq, op, plugin, msgs, shape, 10 ** 7 + inp.byte(), inp.raw_u64(), aims)


def _addr(p):
    return Address(PLUGINS[p] if p < 8 else OTHER)


def _notice(p, grams, op, qid):
    """A message the wallet builds itself: internal, bounceable, from addr_none, to plugin p, carrying
    grams, no extra currencies, zero fees and times, no state-init, the body (op, query id) inline."""
    return (Builder().store_uint(0x18, 6).store_address(_addr(p)).store_coins(grams).store_uint(0, 107)
            .store_uint(op, 32).store_uint(qid, 64).end_cell())


def _deploy_body(p):
    return Builder().store_uint(p, 16).end_cell()


def _deploy(p, grams):
    """The deploy message of op 1: as _notice, with the state-init and the body each in a reference."""
    return (Builder().store_uint(0x18, 6).store_address(_addr(p)).store_coins(grams).store_uint(7, 108)
            .store_ref(INITS[p].serialize()).store_ref(_deploy_body(p)).end_cell())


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
    """(avail, n, packed modes, 4 values, 4 forward fees) for fv_v4_tx_*: the sends as the action phase sees them."""
    msgs = op[7]
    vals = [v for _, _, v in msgs] + [0] * (4 - len(msgs))
    fees = [T.fwd_fee(_msg(d, v)) for _, d, v in msgs] + [0] * (4 - len(msgs))  # the oracle's own reading
    md = sum(m << (8 * i) for i, (m, _, _) in enumerate(msgs))
    return (AVAIL, len(msgs), md, *vals, *fees)


def _msg(dest, value):
    return MessageAny(InternalMsgInfo(True, True, False, None, Address((0, bytes([dest]) * 32)),
                                      CurrencyCollection(value), 0, 0, 0, 0), None, Cell.empty()).serialize()


def _ext_body(s, op):
    _, k, msw, vu, mseq, opc, plugin, msgs, shape, amount, qid = op[:11]
    until = min(max(T.now + vu, 0), 2 ** 32 - 1)
    b = Builder().store_uint(msw, 32).store_uint(until, 32)
    cells = []
    if shape != 1:
        b.store_uint(mseq, 32)
        if opc != 256:
            b.store_uint(opc, 8)
            if opc == 0:
                for mode, dest, value in msgs:
                    m = _msg(dest, value)
                    b.store_uint(mode, 8).store_ref(m)
                    cells.append((mode, m.hash.hex()))
                if shape == 2:
                    b.store_ref(Cell.empty())                       # a reference without its mode byte
            elif opc == 1:
                b.store_int(PLUGINS[plugin][0], 8).store_coins(amount).store_ref(INITS[plugin].serialize())
                if shape != 2:
                    b.store_ref(_deploy_body(plugin))
            elif opc in (2, 3):
                wc, h = PLUGINS[plugin]
                b.store_int(wc, 8).store_bytes(h).store_coins(amount)
                if shape != 2:
                    b.store_uint(qid, 64)
        if shape == 3:
            b.store_uint(1, 1)
    signing = b.end_cell()
    sig = KEYS[k].sign(signing.hash).signature
    try:
        KEYS[s[3]].verify_key.verify(signing.hash, sig)
        ok = 1
    except Exception:
        ok = 0
    return Builder().store_bytes(sig).store_cell(signing).end_cell(), until, ok, tuple(cells)


def _args_ok(op):
    _, _, _, _, _, opc, _, _, shape, _, _ = op[:11]
    return int(not (shape == 2 and opc in (0, 1, 2, 3)))


def _int_body(op):
    _, sender, opc, enough, bounce, qid, short = op
    if short:
        return Builder().store_uint(0x5A, 8).end_cell()
    b = Builder().store_uint((PLUG, DSTR, 0x12345678)[opc], 32).store_uint(qid, 64)
    if opc == 0:
        b.store_coins(10 ** 9 if enough else 10 ** 14).store_bit(0)
    return b.end_cell()


def _expected_sends(op, kind, count, cells):
    if kind == 0:
        return ()
    if kind == 1:
        return tuple(("send", m, h) for m, h in cells[:count])
    if op[0] == "x":
        _, _, _, _, _, _, plugin, _, _, amount, qid = op[:11]
        cell = {2: lambda: _deploy(plugin, amount), 3: lambda: _notice(plugin, amount, 0x6E6F7465, qid),
                4: lambda: _notice(plugin, amount, DSTR, qid)}[kind]()
        return (("send", 3, cell.hash.hex()),) * count
    _, sender, _, _, _, qid, _ = op
    cell = _notice(sender, 10 ** 9, PLUG | 0x80000000, qid) if kind == 5 else _notice(sender, 0, DSTR | 0x80000000, qid)
    return (("send", 64, cell.hash.hex()),) * count


def _step_plugin(op):
    return op[6] if op[0] == "x" else op[1]


def oracle_step(lib, s, op):
    seqno, sw, pm, key = s[:4]
    if op[0] == "x":
        _, k, msw, vu, mseq, opc, plugin, msgs, shape, _, _ = op[:11]
        _, until, ok, cells = _ext_body(s, op)
        args = (seqno, sw, pm, T.now, int(shape != 1), ok, msw, until, mseq, opc, _args_ok(op), plugin, len(msgs))
        f = "fv_v4_x_"
        acc = getattr(lib, f + "accepted")(*args)
        # ops 1-3 send with mode 3 (+2): their action phase cannot fail, so only op 0's sends are passed
        tx = args + (_sends(op) if opc == 0 else (AVAIL, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
    else:
        _, sender, opc, enough, bounce, _, short = op
        args = (seqno, sw, pm, 0, short, opc, sender, enough, bounce)
        f, cells, acc = "fv_v4_i_", (), 1
    kind, count = getattr(lib, f + "send_kind")(*args), getattr(lib, f + "send_count")(*args)
    if op[0] == "x":   # the transaction: compute, then action phase (a failure discards even the committed seqno)
        out = ("accepted" if acc else "rejected", lib.fv_v4_x_exit(*args), _expected_sends(op, kind, count, cells), lib.fv_v4_tx_result(*tx))
        nseq, npm = lib.fv_v4_tx_seqno(*tx), lib.fv_v4_tx_plugins(*tx)
    else:
        out = ("accepted" if acc else "rejected", getattr(lib, f + "exit")(*args), _expected_sends(op, kind, count, cells), 0)
        nseq, npm = getattr(lib, f + "seqno")(*args), getattr(lib, f + "plugins")(*args)
    p = _step_plugin(op)
    getters = ((0, (nseq,)), (0, (sw,)), (0, (int.from_bytes(bytes(KEYS[key].verify_key), "big"),)),
               (0, (-1 if p < 8 and npm >> p & 1 else 0,)))
    return (nseq, sw, npm, key, out, getters, _data((nseq, sw, npm, key)).hash.hex())  # the whole c4, as stored


def _read_plugins(sl):
    d = sl.load_dict(264, value_deserializer=lambda v: (v.remaining_bits, v.remaining_refs)) or {}
    mask, rest = 0, []
    for k, v in d.items():
        p = next((i for i in range(8) if _key264(i) == k), None)
        if p is None or v != (0, 0):
            rest.append(f"{k:#x}:{v}")
        else:
            mask |= 1 << p
    return mask if not rest else f"{mask} and outside the eight: {rest[:2]}"


def impl_step(impl, s, op):
    T.set_data(_data(s))
    if op[0] == "x":
        o = T.external(_ext_body(s, op)[0])
    else:
        o = T.internal(_addr(op[1]), 10 ** 9, _int_body(op), bounce=bool(op[4]))
    d = T.data_cell().begin_parse()
    seqno, sw, pk = d.load_uint(32), d.load_uint(32), d.load_bytes(32)
    pm = _read_plugins(d)
    if d.remaining_bits or d.remaining_refs:
        pm = f"{pm} and {d.remaining_bits} bits, {d.remaining_refs} refs after the plugins"
    key = next((i for i, kk in enumerate(KEYS) if bytes(kk.verify_key) == pk), -1)
    out = (o.kind, o.exit_code, tuple((a.kind, a.mode, a.cell_hash) for a in o.actions),
           o.action_result if o.kind == "accepted" and not o.action_skipped else 0)
    p = _step_plugin(op)
    wc, h = PLUGINS[p] if p < 8 else OTHER
    getters = (T.get_method(GET_SEQNO), T.get_method(GET_SUBWALLET), T.get_method(GET_PUBLIC_KEY),
               T.get_method(IS_PLUGIN, stack=(wc, int.from_bytes(h, "big"))))
    return (seqno, sw, pm, key, out, getters, T.data_cell().hash.hex())  # the whole stored c4 cell


def u64_values(s):
    return [("seqno", s[0]), ("subwallet", s[1])]


def same(a, b):
    return a == b


def show_state(s):
    seqno, sw, pm, key = s[:4]
    return (f"seqno={seqno} subwallet={sw} plugins={pm if isinstance(pm, str) else [p for p in range(8) if pm >> p & 1]} key={key}"
            + (f" | {s[4]} | getters {s[5]}" if len(s) > 4 else "") + (f" | c4 {s[6][:16]}" if len(s) > 6 else ""))


def show_op(op):
    if op[0] == "i":
        _, sender, opc, enough, bounce, qid, short = op
        return (f"internal from {'plugin ' + str(sender) if sender < 8 else 'another address'} "
                + ("short body" if short else ("plug" + (" (covered)" if enough else " (not covered)"), "dstr", "other op")[opc])
                + (" bounce" if bounce else ""))
    _, k, msw, vu, mseq, opc, plugin, msgs, shape, amount, qid, aims = op
    return (f"external key={k} subwallet={msw} valid_until=now{vu:+d} seqno={mseq} op={'none' if opc == 256 else opc}"
            + (f" msgs={list(msgs)}" if opc == 0 else f" plugin={plugin}" if opc in (1, 2, 3) else "")
            + ("" if shape == 0 else f" shape={shape}") + (f" aimed at {sorted(aims)}" if aims else ""))
