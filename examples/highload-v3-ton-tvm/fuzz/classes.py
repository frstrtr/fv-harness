"""Edge-case classes of highload wallet v3 (labels only; fuzz/python/fv_sink.py)."""
from fv_sink import fv_class

NOW = 1795444548   # [ton-tvm] now in fv.toml


def describe(k, before, op, after):
    sw, om, qm, lc, to, key = before[:6]
    k.field("subwallet", sw, 32)
    k.field("timeout", to, 22)
    k.size("stored queries", bin(om | qm).count("1"))
    k.outcome(f"{after[6][0]} exit {after[6][1]}")


def _bit(m, op):
    return op[4] != 1023 and m >> (op[3] * 16 + op[4]) & 1


CLASSES = [
    fv_class("signed with another key", lambda before, op, after: op[0] != before[5]),
    fv_class("created_at exactly now - timeout (35)", lambda before, op, after: op[5] + before[4] == NOW),
    fv_class("clean-up: queries move to old", lambda before, op, after: NOW - 2 * before[4] <= before[3] < NOW - before[4]),
    fv_class("clean-up: both sets dropped", lambda before, op, after: before[3] < NOW - 2 * before[4]),
    fv_class("replay of a stored query", lambda before, op, after: _bit(before[1] | before[2], op)),
    fv_class("bit 1023 (no such bit in a 1023-bit cell)", lambda before, op, after: op[4] == 1023),
    fv_class("refused after the commit (37)", lambda before, op, after: after[6][:2] == ("accepted", 37)),
    fv_class("bounced message: accepted, nothing sent", lambda before, op, after: op[7] == 4 and after[6][0] == "accepted"),
]
UNIVERSE = ["outcome: accepted exit 0", "outcome: accepted exit 37", "outcome: rejected exit 8", "outcome: rejected exit 9",
            "outcome: rejected exit 33", "outcome: rejected exit 34", "outcome: rejected exit 35", "outcome: rejected exit 36",
            "outcome: rejected exit 38"]
