"""Edge-case classes of wallet v5 r1 (labels only; fuzz/python/fv_sink.py)."""
from fv_sink import fv_class

KINDS = ("external", "signed internal", "extn", "other")


def describe(k, before, op, after):
    k.field("seqno", before[1], 32)
    k.field("wallet id", before[2], 32)
    k.size("extensions", bin(before[3]).count("1"))
    k.size("extended actions", len(op[6][2]))
    k.outcome(f"{KINDS[op[0]]} {after[5][0]} exit {after[5][1]}")


CLASSES = [
    fv_class("seqno at 2^32-1 (exit 5)", lambda before, op, after: before[1] == 2 ** 32 - 1 and after[5][1] == 5),
    fv_class("signatures disallowed, extensions present (132)", lambda before, op, after: after[5][1] == 132),
    fv_class("external send without ignore-errors (137 after the commit)", lambda before, op, after: op[0] == 0 and after[5][:2] == ("accepted", 137)),
    fv_class("c5 entry not send_msg", lambda before, op, after: not op[6][0] and after[5][0] == "accepted" and after[5][1] != 0),
    fv_class("extension disallows signatures", lambda before, op, after: op[0] == 2 and before[0] == 1 and after[0] == 0),
    fv_class("signed request re-allows signatures", lambda before, op, after: op[0] in (0, 1) and before[0] == 0 and after[0] == 1),
    fv_class("remove the last extension while signatures disallowed (144)", lambda before, op, after: after[5][1] == 144),
    fv_class("disallow signatures without extensions (142)", lambda before, op, after: after[5][1] == 142),
    fv_class("set signatures by a signed request (146)", lambda before, op, after: after[5][1] == 146),
    fv_class("extension in another workchain (145)", lambda before, op, after: after[5][1] == 145),
    fv_class("extn from an address that is not an extension", lambda before, op, after: op[0] == 2 and (op[7] == 8 or not before[3] >> op[7] & 1)),
    fv_class("signed internal with a bad signature (ignored)", lambda before, op, after: op[0] == 1 and op[1] != before[4] and op[5] == 0),
]
UNIVERSE = ["outcome: external accepted exit 0", "outcome: external accepted exit 137", "outcome: external accepted exit 9",
            "outcome: external accepted exit 139", "outcome: external accepted exit 140", "outcome: external accepted exit 146",
            "outcome: external rejected exit 132", "outcome: external rejected exit 133", "outcome: external rejected exit 134",
            "outcome: external rejected exit 135", "outcome: external rejected exit 136", "outcome: external rejected exit 138",
            "outcome: signed internal accepted exit 0", "outcome: extn accepted exit 0", "outcome: extn accepted exit 143"]
