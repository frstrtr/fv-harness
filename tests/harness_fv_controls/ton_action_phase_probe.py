"""ton_action_phase_probe.py — what the pinned libemulator does in the action phase (records, no verdict).

On wallet v3 r2 (the client's FV_TON_TVM_* variables), from a fresh account (DEPLOY_VALUE) each time, one
signed external per case, and for each: compute exit, action-phase result code, whether c4 changed, the
balance before and after, gas and forward fees, and the out messages' values. The cases:
  sends that fit; a value above the balance without and with +2; +128 then a later send without and with +2;
  +16 on a failing send; +1 (pay fees separately) at the fit boundary, and the same value without +1;
  a value equal to its forward fee and one less; +64 and 129; the real balance exactly and one above, with and
  without +1 (the gas measured on the same body shape first);
  the forward fee of a message against the config's msg_forward_prices (param 25, workchain 0).
With FV_PROBE_WALLET=v4r2 (and the v4 r2 code in the client's variables), the same cases on wallet v4 r2,
op 0, whose code commits the incremented seqno before the sends: does an action-phase failure still discard it?
Prints one JSON line per case.
"""
import base64
import json
import os
import sys

sys.path.insert(0, os.environ["FV_HARNESS_TON"])
import fv_ton_tvm  # noqa: E402
from nacl.signing import SigningKey  # noqa: E402
from pytoniq_core import Address, Builder, Cell, CurrencyCollection, InternalMsgInfo, MessageAny, Transaction  # noqa: E402

K = SigningKey(bytes([7]) * 32)
T = fv_ton_tvm.get()


V4 = os.environ.get("FV_PROBE_WALLET") == "v4r2"


def data(seqno):
    b = Builder().store_uint(seqno, 32).store_uint(0, 32).store_bytes(bytes(K.verify_key))
    return (b.store_bit(0) if V4 else b).end_cell()   # v4 r2: an empty plugin dictionary


def msg(value, dest=0x41):
    return MessageAny(InternalMsgInfo(True, True, False, None, Address((0, bytes([dest]) * 32)),
                                      CurrencyCollection(value), 0, 0, 0, 0), None, Cell.empty()).serialize()


def body(sends):
    b = Builder().store_uint(0, 32).store_uint(min(T.now + 60, 2 ** 32 - 1), 32).store_uint(0, 32)
    if V4:
        b.store_uint(0, 8)   # op 0: simple sends
    for mode, value in sends:
        b.store_uint(mode, 8).store_ref(msg(value))
    c = b.end_cell()
    return Builder().store_bytes(K.sign(c.hash).signature).store_cell(c).end_cell()


def balance():
    from pytoniq_core import ShardAccount
    return ShardAccount.deserialize(Cell.one_from_boc(base64.b64decode(T.account)).begin_parse()).account.storage.balance.grams


def case(name, sends):
    T.deploy(data(0))
    b0, c40 = balance(), T.data_cell().hash.hex()
    r = T._run(MessageAny(fv_ton_tvm.ExternalMsgInfo(None, T.address, 0), None, body(sends)))
    out = {"case": name, "wallet": "v4r2" if V4 else "v3r2", "sends": sends, "balance_before": b0}
    if not r.get("success"):
        out["emulation"] = str(r.get("error"))[:120]
        print(json.dumps(out)); return
    T._accept(r)
    tx = Transaction.deserialize(Cell.one_from_boc(base64.b64decode(r["transaction"])).begin_parse())
    d = tx.description
    cp, ap = getattr(d, "compute_ph", None), getattr(d, "action", None)
    out.update({"compute_exit": getattr(cp, "exit_code", None), "gas_fees": getattr(cp, "gas_fees", None),
                "action_result": getattr(ap, "result_code", None) if ap else None,
                "action_success": getattr(ap, "success", None) if ap else None,
                "total_fwd_fees": getattr(ap, "total_fwd_fees", None) if ap else None,
                "total_action_fees": getattr(ap, "total_action_fees", None) if ap else None,
                "msgs_created": getattr(ap, "msgs_created", None) if ap else None,
                "skipped": getattr(ap, "skipped_actions", None) if ap else None,
                "c4_changed": T.data_cell().hash.hex() != c40, "seqno_after": T.data_cell().begin_parse().load_uint(32),
                "balance_after": balance(),
                "out_values": [m.info.value.grams for m in (tx.out_msgs.values() if hasattr(tx.out_msgs, "values") else tx.out_msgs)] if getattr(tx, "out_msgs", None) else []})
    print(json.dumps(out, default=str))


B = 10 ** 12  # the deploy value; gas is paid first, so the action phase sees a little less
case("fits", [(0, 10 ** 7), (0, 10 ** 7)])
case("above balance, mode 0", [(0, 2 * B)])
case("above balance, mode 2", [(2, 2 * B)])
case("128 then mode 0", [(128, 10 ** 7), (0, 10 ** 7)])
case("128|2 then mode 2", [(130, 10 ** 7), (2, 10 ** 7)])
case("128 then mode 2", [(128, 10 ** 7), (2, 10 ** 7)])
case("+16 failing (16)", [(16, 2 * B)])
case("+16+2 failing (18)", [(18, 2 * B)])
case("+1 small", [(1, 10 ** 7)])
case("+1 at about the balance", [(1, B - 10 ** 7)])
case("0 at about the balance", [(0, B - 10 ** 7)])
case("0 value equal to fwd fee", [(0, 1)])
case("+1 value 1", [(1, 1)])
case("0 value = fwd fee", [(0, 66667)])
case("0 value = fwd fee - 1", [(0, 66666)])
case("+64 (inbound value 0)", [(64, 10 ** 7)])
case("+64+2 failing (66)", [(66, 2 * B)])
case("129 then mode 0", [(129, 10 ** 7), (0, 10 ** 7)])


def exact(name, mode, extra):
    """The real fit boundary: the balance the action phase sees (balance - gas of the same body shape), plus extra."""
    T.deploy(data(0))
    b0 = balance()
    r = T._run(MessageAny(fv_ton_tvm.ExternalMsgInfo(None, T.address, 0), None, body([(mode, 10 ** 7)])))
    tx = Transaction.deserialize(Cell.one_from_boc(base64.b64decode(r["transaction"])).begin_parse())
    avail = b0 - tx.description.compute_ph.gas_fees
    case(name, [(mode, avail - (66667 if mode & 1 else 0) + extra)])


exact("0 value = real balance", 0, 0)
exact("0 value = real balance + 1", 0, 1)
exact("+1 value + fee = real balance", 1, 0)
exact("+1 value + fee = real balance + 1", 1, 1)
