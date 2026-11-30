#!/usr/bin/env python3
"""spec_mutate.py — method (b): the mutants of a spec's model functions, generated deterministically.

    spec_mutate.py PROJECT

reads comparator.json's "mutation" section:
    {"module": "Mutants", "imports": ["RiskSpec.Model"], "model_file": "spec/challenge/RiskSpec/Model.lean",
     "namespace": "Risk", "functions": ["step"]}
and prints the Lean module spec/challenge/<module>.lean: for each function, one definition `<fn>_mut<K>` per
mutation site of its body, in order. The spec owner commits that file (it is locked with the spec), and proves in
the Challenge, for each mutant, `theorem kill_<fn>_mut<K> : ¬ S'` where S' is one listed theorem's statement with the
model function replaced by the mutant (for a helper given as {"name": h, "via": c} or {"via": [c1, c2]}, the kill
is `kill_<c>_<h>_mut<K>` or `kill_<c2>_<c1>_<h>_mut<K>`, about the copy of the outermost caller that reaches the
mutant); or lists the mutant in mutation.equivalent with a reason (signed with the
lock). The gate regenerates the file and requires it byte for byte, so no mutant can be dropped.

Mutation patterns, each applied at one site at a time, outside comments and strings:
    le-lt    ≤ -> <        lt-le    < -> ≤        ge-gt    ≥ -> >        gt-ge    > -> ≥
    and-or   && -> ||      or-and   || -> &&      ne-eq    != -> ==      eq-ne    == -> !=
    true-false   = true -> = false              drop-plus1   " + 1" removed     drop-minus1  " - 1" removed
    plus-minus   " + " -> " - "   minus-plus " - " -> " + "   min-max   min -> max   max-min   max -> min
    one-zero     ":= 1" -> ":= 0" (a stored constant)        zero-one  ":= 0" -> ":= 1"
    neq-eq       ≠ -> =          false-true  = false -> = true   bfalse-btrue / btrue-bfalse  ", false," <-> ", true,"
The definition's header (up to its first ":=") is never mutated. A mutant must still elaborate; the gate builds them.
"""
import json
import pathlib
import re
import sys

PATTERNS = [
    ("le-lt", "≤", "<"), ("lt-le", "<", "≤"), ("ge-gt", "≥", ">"), ("gt-ge", ">", "≥"),
    ("and-or", "&&", "||"), ("or-and", "||", "&&"), ("ne-eq", "!=", "=="), ("eq-ne", "==", "!="),
    ("true-false", "= true", "= false"), ("drop-plus1", " + 1", ""), ("drop-minus1", " - 1", ""),
    ("plus-minus", " + ", " - "), ("minus-plus", " - ", " + "), ("min-max", "min ", "max "), ("max-min", "max ", "min "),
    ("one-zero", ":= 1", ":= 0"), ("zero-one", ":= 0", ":= 1"),
    ("neq-eq", "≠", "="), ("false-true", "= false", "= true"), ("bfalse-btrue", ", false,", ", true,"),
    ("btrue-bfalse", ", true,", ", false,"),
]
# A "<" or ">" that is part of another token is not a comparison.
NOT_CMP = re.compile(r"<\||<;>|<\$>|<\*>|<\||->|=>|>>|\|>|<-|<<|<=|>=|\$>")
TOP = re.compile(r"^(?:(?:def|theorem|lemma|structure|inductive|abbrev|instance|end|namespace|section|open|private|noncomputable|partial|protected|mutual)\b|@\[|/--|/-!)")


def code_mask(text: str) -> list[bool]:
    """True for characters that are code (not in a comment or a string literal)."""
    mask = [True] * len(text)
    i, n, depth = 0, len(text), 0
    while i < n:
        if depth == 0 and text.startswith("--", i):
            j = text.find("\n", i)
            j = n if j < 0 else j
            for k in range(i, j):
                mask[k] = False
            i = j
        elif text.startswith("/-", i):
            depth += 1
            mask[i] = mask[i + 1] = False
            i += 2
        elif depth > 0 and text.startswith("-/", i):
            depth -= 1
            mask[i] = mask[i + 1] = False
            i += 2
        elif depth > 0:
            mask[i] = False
            i += 1
        elif text[i] == '"':
            j = i + 1
            while j < n and text[j] != '"':
                j += 2 if text[j] == "\\" else 1
            for k in range(i, min(j + 1, n)):
                mask[k] = False
            i = j + 1
        else:
            i += 1
    return mask


def def_block(src: str, name: str) -> tuple[int, int]:
    """Start and end offsets of the top-level `def name` block."""
    lines = src.splitlines(keepends=True)
    start = None
    off = 0
    for idx, l in enumerate(lines):
        if start is None and re.match(rf"^def {re.escape(name)}\b", l):
            start = off
            sidx = idx
        elif start is not None and idx > sidx and TOP.match(l):
            return start, off
        off += len(l)
    if start is None:
        raise SystemExit(f"spec_mutate: no top-level `def {name}` in the model file")
    return start, off


def sites(body: str, hdr_end: int):
    mask = code_mask(body)
    out = []
    for pid, old, new in PATTERNS:
        for m in re.finditer(re.escape(old), body):
            i = m.start()
            if i < hdr_end or not all(mask[i:m.end()]):
                continue
            if old in ("<", ">"):
                ctx = body[max(0, i - 1):i + 2]
                if NOT_CMP.search(ctx):
                    continue
            if old == "<" and body[i:i + 1] == "<" and body[i + 1:i + 2] == "=":
                continue
            if old in ("||", "&&") and (body[i + 2:i + 3] == old[0] or body[i - 1:i] == old[0]):
                continue   # part of the bitwise ||| or &&&, not a Boolean or / and
            out.append((i, pid, old, new))
    out.sort()
    return out


def main() -> int:
    proj = pathlib.Path(sys.argv[1])
    cfg = json.loads((proj / "comparator.json").read_text())
    mu = cfg.get("mutation")
    if not mu:
        raise SystemExit("spec_mutate: comparator.json has no mutation section")
    src = (proj / mu["model_file"]).read_text()
    ns = mu["namespace"]
    body, index = [], []
    for entry in mu["functions"]:
        # An entry is a function the statements mention, or {"name": helper, "via": caller}: a helper the statements
        # reach only through `caller`. Each helper mutant is then lifted: a copy of `caller` that calls the mutant,
        # named <caller>_<helper>_mut<K>, and the kill is about that copy (the statements mention `caller`).
        fn, via = (entry, None) if isinstance(entry, str) else (entry["name"], entry.get("via"))
        chain = [via] if isinstance(via, str) else list(via or [])   # callers, innermost first
        s, e = def_block(src, fn)
        block = src[s:e].rstrip() + "\n"
        hdr_end = block.find(":=")
        line0 = src[:s].count("\n") + 1
        names = []
        cblocks = []
        for c in chain:
            vs, ve = def_block(src, c)
            cblocks.append(src[vs:ve].rstrip() + "\n")
        for k, (i, pid, old, new) in enumerate(sites(block, hdr_end), 1):
            mname = f"{fn}_mut{k}"
            mut = block[:i] + new + block[i + len(old):]
            mut = re.sub(rf"\b{re.escape(fn)}\b", mname, mut)
            ln = line0 + block[:i].count("\n")
            snippet = block[block.rfind("\n", 0, i) + 1:block.find("\n", i)].strip()
            body += [f"/-- mutant {k} of `{fn}`: {pid} at {mu['model_file']}:{ln}: `{snippet}` -/", mut]
            prev, pname = fn, mname   # lift through each caller in turn: <caller>_<previous lifted name>
            for c, cb in zip(chain, cblocks):
                lname = f"{c}_{pname}"
                lifted = re.sub(rf"\b{re.escape(c)}\b", lname, re.sub(rf"\b{re.escape(prev)}\b", pname, cb))
                body += [f"/-- `{c}` calling `{pname}` (mutant {k} of `{fn}`) -/", lifted]
                prev, pname = c, lname
            names.append(f"{ns}.{pname}")
        if names:
            index.append(f"-- mutants: {ns}.{chain[-1] if chain else fn} {','.join(names)}")
    out = [f"-- Generated by scripts/spec_mutate.py from {mu['model_file']}: do not edit (the gate regenerates and compares).",
           *index, *[f"import {m}" for m in mu["imports"]], "", f"namespace {ns}", "", *body, f"end {ns}", ""]
    sys.stdout.write("\n".join(out))
    return 0


if __name__ == "__main__":
    sys.exit(main())
