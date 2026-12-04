"""Edge-case classes of wallet v2r2 (labels only; fuzz/python/fv_sink.py)."""
from fv_sink import fv_class


def _ap(op, after):
    """An external whose compute phase completed: the action phase ran."""
    return op[5] == 0 and after[2][0] == "accepted" and after[2][1] == 0


def describe(k, before, op, after):
    k.field("seqno", before[0], 32)
    k.size("outbound messages", len(op[3]))
    k.outcome(f"{after[2][0]} exit {after[2][1]}" + (f" action {after[2][3]}" if after[2][3] else ""))


CLASSES = [
    fv_class("seqno at 2^32-1 (accepted, store fails)", lambda before, op, after: before[0] == 2 ** 32 - 1 and after[2][1] == 5),
    fv_class("accepted, failed, state unchanged (the same message replays)", lambda before, op, after: after[2][0] == "accepted" and after[2][1] != 0 and after[0] == before[0]),
    fv_class("signed with another key", lambda before, op, after: op[5] == 0 and op[0] != before[1]),
    fv_class("signature over a different cell", lambda before, op, after: op[5] == 0 and op[6] == 1),
    fv_class("replay of the previous seqno", lambda before, op, after: op[5] == 0 and op[2] == (before[0] - 1) % 2 ** 32),
    fv_class("malformed head", lambda before, op, after: op[5] == 0 and op[4] == 1),
    fv_class("malformed tail", lambda before, op, after: op[5] == 0 and op[4] == 2),
    fv_class("a message reference without its mode", lambda before, op, after: op[5] == 0 and op[4] == 3),
    fv_class("send mode above 3", lambda before, op, after: op[5] == 0 and any(m > 3 for m, _, _ in op[3])),
    fv_class("action phase failed (37): accepted, c4 discarded", lambda before, op, after: after[2][0] == "accepted" and after[2][3] == 37 and after[0] == before[0]),
    fv_class("a send that does not fit skipped (+2), the phase succeeds", lambda before, op, after: _ap(op, after) and after[2][3] == 0 and "skipped" in op[7]),
    fv_class("+128 then a later send", lambda before, op, after: op[5] == 0 and any(m & 128 for m, _, _ in op[3][:-1])),
    fv_class("fit boundary: the last send leaves exactly 0 of the model's balance", lambda before, op, after: _ap(op, after) and "fill" in op[7]),
    fv_class("fit boundary: the last send is GAS_MARGIN above what is left (fails)", lambda before, op, after: _ap(op, after) and "over" in op[7]),
    fv_class("fit boundary after at least one earlier +64 send (fill or over)", lambda before, op, after: _ap(op, after) and "after+64" in op[7]),
    fv_class("a value equal to its forward fee, or one less (no +1)", lambda before, op, after: _ap(op, after) and "fee" in op[7]),
    fv_class("fees paid separately (+1) on a send that fits", lambda before, op, after: _ap(op, after) and after[2][3] == 0 and any(m & 1 and not m & 128 for m, _, _ in op[3])),
    fv_class("internal message (ignored)", lambda before, op, after: op[5] == 1),
    fv_class("expires exactly now (exit 35)", lambda before, op, after: op[5] == 0 and op[4] != 1 and op[1] == 0),
    fv_class("expired (exit 35)", lambda before, op, after: op[5] == 0 and after[2][:2] == ("rejected", 35)),
    fv_class("four outbound messages", lambda before, op, after: op[5] == 0 and len(op[3]) == 4),
]
UNIVERSE = ["outcome: accepted exit 0", "outcome: accepted exit 0 action 37", "outcome: accepted exit 5", "outcome: accepted exit 9", "outcome: rejected exit 9",
            "outcome: rejected exit 33", "outcome: rejected exit 34", "outcome: rejected exit 35"]
