"""Edge-case classes of wallet v4 r2 (labels only; fuzz/python/fv_sink.py)."""
from fv_sink import fv_class


def describe(k, before, op, after):
    k.field("seqno", before[0], 32)
    k.field("subwallet", before[1], 32)
    k.size("installed plugins", bin(before[2]).count("1"))
    k.outcome(f"{op[0]} {after[4][0]} exit {after[4][1]}" + (f" action {after[4][3]}" if after[4][3] else ""))


def _x(op, *ops):
    return op[0] == "x" and op[5] in ops


def _ap(op, after):
    """An op-0 external whose compute phase completed: the action phase ran over its sends."""
    return _x(op, 0) and after[4][0] == "accepted" and after[4][1] == 0


CLASSES = [
    fv_class("action phase failed (37): accepted, c4 discarded (the committed seqno too)", lambda before, op, after: _x(op, 0) and after[4][0] == "accepted" and after[4][3] == 37 and after[0] == before[0]),
    fv_class("a send that does not fit skipped (+2), the phase succeeds", lambda before, op, after: _ap(op, after) and after[4][3] == 0 and "skipped" in op[11]),
    fv_class("+128 then a later send", lambda before, op, after: _x(op, 0) and any(m & 128 for m, _, _ in op[7][:-1])),
    fv_class("fit boundary: the last send leaves exactly 0 of the model's balance", lambda before, op, after: _ap(op, after) and "fill" in op[11]),
    fv_class("fit boundary: the last send is GAS_MARGIN above what is left (fails)", lambda before, op, after: _ap(op, after) and "over" in op[11]),
    fv_class("fit boundary after at least one earlier +64 send (fill or over)", lambda before, op, after: _ap(op, after) and "after+64" in op[11]),
    fv_class("a value equal to its forward fee, or one less (no +1)", lambda before, op, after: _ap(op, after) and "fee" in op[11]),
    fv_class("fees paid separately (+1) on a send that fits", lambda before, op, after: _ap(op, after) and after[4][3] == 0 and any(m & 1 and not m & 128 for m, _, _ in op[7])),
    fv_class("seqno at 2^32-1 (accepted, exit 5)", lambda before, op, after: op[0] == "x" and before[0] == 2 ** 32 - 1 and after[4][:2] == ("accepted", 5)),
    fv_class("signed with another key", lambda before, op, after: op[0] == "x" and op[1] != before[3]),
    fv_class("install a recorded plugin (39 after the commit)", lambda before, op, after: _x(op, 1, 2) and after[4][:2] == ("accepted", 39)),
    fv_class("remove an absent plugin (39 after the commit)", lambda before, op, after: _x(op, 3) and after[4][:2] == ("accepted", 39)),
    fv_class("deploy and install a plugin", lambda before, op, after: _x(op, 1) and after[4][:2] == ("accepted", 0)),
    fv_class("a reference without its mode byte (9 after the commit)", lambda before, op, after: _x(op, 0) and op[8] == 2 and after[4][0] == "accepted"),
    fv_class("no op byte (9 after the commit)", lambda before, op, after: _x(op, 256) and after[4][0] == "accepted"),
    fv_class("funds request covered", lambda before, op, after: op[0] == "i" and op[2] == 0 and after[4][2] != ()),
    fv_class("funds request not covered (80)", lambda before, op, after: op[0] == "i" and after[4][1] == 80),
    fv_class("plugin removes itself", lambda before, op, after: op[0] == "i" and op[2] == 1 and before[2] != after[2]),
    fv_class("request from an address that is not a plugin", lambda before, op, after: op[0] == "i" and op[1] == 8 and not op[6]),
]
UNIVERSE = ["outcome: x accepted exit 0", "outcome: x accepted exit 0 action 37", "outcome: x accepted exit 5", "outcome: x accepted exit 9", "outcome: x accepted exit 39",
            "outcome: x rejected exit 9", "outcome: x rejected exit 33", "outcome: x rejected exit 34", "outcome: x rejected exit 35",
            "outcome: x rejected exit 36", "outcome: i accepted exit 0", "outcome: i accepted exit 80"]
