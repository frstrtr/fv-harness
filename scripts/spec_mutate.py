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
        if start is None and re.match(rf"^(?:@\[[^\]]*\]\s*)?(?:(?:private|protected|noncomputable|partial)\s+)*(?:def|abbrev)\s+{re.escape(name)}(?![\w.'!?])", l):
            start = off
            sidx = idx
        elif start is not None and idx > sidx and TOP.match(l):
            return start, off
        off += len(l)
    if start is None:
        raise SystemExit(f"spec_mutate: no top-level `def {name}` (or abbrev) in the model file")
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


DECL = re.compile(r"^(?:@\[[^\]]*\]\s*)?(?:(?:private|protected|noncomputable|partial)\s+)*(def|abbrev)\s+([^\s:(\[{]+)", re.M)


def ref_patterns(name: str) -> list[re.Pattern]:
    """How a model function is referred to: its name as a word; for `T.m`, also the dot form `x.m`."""
    pats = [re.compile(rf"(?<![\w.']){re.escape(name)}(?![\w'!?])")]
    if "." in name:
        pats.append(re.compile(rf"(?<=[\w')\]}}])\.{re.escape(name.rsplit('.', 1)[1])}(?![\w'!?])"))
    return pats


def rename(block: str, names: dict[str, str]) -> str:
    """Every reference (code only) to a name in `names` replaced by its new name; the longest names first."""
    for old in sorted(names, key=len, reverse=True):
        new = names[old]
        for k, pat in enumerate(ref_patterns(old)):
            mask = code_mask(block)
            rep = new if k == 0 else "." + new.rsplit(".", 1)[1]
            out, last = [], 0
            for m in pat.finditer(block):
                if all(mask[m.start():m.end()]):
                    out += [block[last:m.start()], rep]
                    last = m.end()
            block = "".join(out) + block[last:]
    return block


def model_functions(src: str) -> list[str]:
    """The model file's top-level def/abbrev names, in file order."""
    mask = code_mask(src)
    return [m.group(2) for m in DECL.finditer(src) if mask[m.start()]]


def callers(src: str, fns: list[str], f: str) -> list[str]:
    """Every model function that reaches f through calls (transitively), in file order."""
    blocks = {g: src[slice(*def_block(src, g))] for g in fns}
    refs = {}
    for g, b in blocks.items():
        mask = code_mask(b)
        refs[g] = {h for h in fns if h != g and any(all(mask[m.start():m.end()]) for p in ref_patterns(h) for m in p.finditer(b))}
    out, todo = set(), {f}
    while todo:
        x = todo.pop()
        for g in fns:
            if x in refs[g] and g not in out and g != f:
                out.add(g); todo.add(g)
    return [g for g in fns if g in out]


def main() -> int:
    proj = pathlib.Path(sys.argv[1])
    cfg = json.loads((proj / "comparator.json").read_text())
    mu = cfg.get("mutation")
    if not mu:
        raise SystemExit("spec_mutate: comparator.json has no mutation section")
    src = (proj / mu["model_file"]).read_text()
    ns = mu["namespace"]
    allf = model_functions(src)
    body, index = [], []
    for entry in mu["functions"]:
        # An entry is a model function, or {"name": f, "via": ...} (before v0.4.0's global substitution: the callers
        # to lift through). Each mutant of f now replaces f in the WHOLE model: every model function that reaches f
        # through calls gets a copy calling the mutant (<g>_<f>_mut<K>), and the kill is about the statement with all
        # of them replaced. A declared "via" must lie in that set (it changes nothing else).
        fn, via = (entry, None) if isinstance(entry, str) else (entry["name"], entry.get("via"))
        if fn not in allf:
            raise SystemExit(f"spec_mutate: {fn} is not a top-level def of the model file")
        cl = callers(src, allf, fn)
        bad = [c for c in ([via] if isinstance(via, str) else list(via or [])) if c not in cl]
        if bad:
            raise SystemExit(f"spec_mutate: via {bad} of {fn} do not call it")
        s, e = def_block(src, fn)
        block = src[s:e].rstrip() + "\n"
        hdr_end = block.find(":=")
        line0 = src[:s].count("\n") + 1
        cblocks = {c: src[slice(*def_block(src, c))].rstrip() + "\n" for c in cl}
        for k, (i, pid, old, new) in enumerate(sites(block, hdr_end), 1):
            mname = f"{fn}_mut{k}"
            tag = f"{fn.rsplit('.', 1)[-1]}_mut{k}"
            names = {fn: mname, **{c: f"{c}_{tag}" for c in cl}}
            mut = rename(block[:i] + new + block[i + len(old):], {fn: mname})
            ln = line0 + block[:i].count("\n")
            snippet = block[block.rfind("\n", 0, i) + 1:block.find("\n", i)].strip()
            body += [f"/-- mutant {k} of `{fn}`: {pid} at {mu['model_file']}:{ln}: `{snippet}` -/", mut]
            for c in cl:
                body += [f"/-- `{c}` with `{fn}` replaced by mutant {k} (global substitution) -/", rename(cblocks[c], names)]
            index.append(f"-- mutant: {ns}.{mname} " + ",".join(f"{ns}.{o}>{ns}.{n}" for o, n in names.items()))
    # Coverage: the mutation sites of EVERY model function (declared or not). The gate FAILs a declared function with
    # none and an undeclared one with any, and records the functions with none.
    def nsites(g):
        bl = src[slice(*def_block(src, g))]
        return len(sites(bl, bl.find(":=")))
    cov = " ".join(f"{g}:{nsites(g)}" for g in allf)
    declared = [e if isinstance(e, str) else e["name"] for e in mu["functions"]]
    out = [f"-- Generated by scripts/spec_mutate.py from {mu['model_file']}: do not edit (the gate regenerates and compares).",
           f"-- coverage: {cov}", f"-- declared: {' '.join(declared)}",
           *index, *[f"import {m}" for m in mu["imports"]], "", f"namespace {ns}", "", *body, f"end {ns}", ""]
    sys.stdout.write("\n".join(out))
    return 0


if __name__ == "__main__":
    sys.exit(main())
