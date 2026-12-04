"""Edge-case classes of wallet v3 r2 (labels only; fuzz/python/fv_sink.py)."""
from fv_sink import fv_class


def _ap(op, after):
    """An external whose compute phase completed: the action phase ran."""
    return op[6] == 0 and after[3][0] == "accepted" and after[3][1] == 0


def describe(k, before, op, after):
    seqno, sub, key = before[0], before[1], before[2]
    msgs = op[4]  # by position, never a full unpack: a field added to the op must not break the labels
    k.field("seqno", seqno, 32)
    k.field("subwallet", sub, 32)
    k.arith("seqno+1", seqno, "+", 1, 32)
    k.size("outbound messages", len(msgs))
    k.outcome(f"{after[3][0]} exit {after[3][1]}" + (f" action {after[3][3]}" if after[3][3] else ""))


CLASSES = [
    fv_class("seqno at 2^32-1 (accepted, store fails)", lambda before, op, after: before[0] == 2 ** 32 - 1 and after[3][1] == 5),
    fv_class("accepted, failed, state unchanged (the same message replays)", lambda before, op, after: after[3][0] == "accepted" and after[3][1] != 0 and after[0] == before[0]),
    fv_class("expires exactly now", lambda before, op, after: op[2] == 0),
    fv_class("signed with another key", lambda before, op, after: op[0] != before[2]),
    fv_class("four outbound messages", lambda before, op, after: len(op[4]) == 4),
    fv_class("replay of the previous seqno", lambda before, op, after: op[3] == (before[0] - 1) % 2 ** 32),
    fv_class("malformed head (refused, exit 9)", lambda before, op, after: op[5] == 1),
    fv_class("malformed tail after accept (exit 9)", lambda before, op, after: op[5] == 2 and after[3][0] == "accepted"),
    fv_class("a message reference without its mode (exit 9)", lambda before, op, after: op[6] == 0 and op[5] == 3 and after[3][0] == "accepted"),
    fv_class("signature over a different cell", lambda before, op, after: op[6] == 0 and op[7] == 1),
    fv_class("send mode above 3", lambda before, op, after: op[6] == 0 and any(m > 3 for m, _, _ in op[4])),
    fv_class("action phase failed (37): accepted, c4 discarded", lambda before, op, after: after[3][0] == "accepted" and after[3][3] == 37 and after[0] == before[0]),
    fv_class("a send that does not fit skipped (+2), the phase succeeds", lambda before, op, after: _ap(op, after) and after[3][3] == 0 and "skipped" in op[8]),
    fv_class("+128 then a later send", lambda before, op, after: op[6] == 0 and any(m & 128 for m, _, _ in op[4][:-1])),
    fv_class("fit boundary: the last send leaves exactly 0 of the model's balance", lambda before, op, after: _ap(op, after) and "fill" in op[8]),
    fv_class("fit boundary: the last send is GAS_MARGIN above what is left (fails)", lambda before, op, after: _ap(op, after) and "over" in op[8]),
    fv_class("fit boundary after at least one earlier +64 send (fill or over)", lambda before, op, after: _ap(op, after) and "after+64" in op[8]),
    fv_class("a value equal to its forward fee, or one less (no +1)", lambda before, op, after: _ap(op, after) and "fee" in op[8]),
    fv_class("fees paid separately (+1) on a send that fits", lambda before, op, after: _ap(op, after) and after[3][3] == 0 and any(m & 1 and not m & 128 for m, _, _ in op[4])),
    fv_class("internal message (ignored)", lambda before, op, after: op[6] == 1),
]
UNIVERSE = ["outcome: accepted exit 0", "outcome: accepted exit 0 action 37", "outcome: accepted exit 5", "outcome: accepted exit 9", "outcome: rejected exit 9",
            "outcome: rejected exit 33",
            "outcome: rejected exit 34", "outcome: rejected exit 35"]
