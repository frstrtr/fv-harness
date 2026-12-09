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


ARM = re.compile(r"(?:^[ \t]*|\bwith[ \t]*|\bfun[ \t]*)(\|)(?![|>])", re.M)


def pattern_mask(text: str, code: list[bool]) -> list[bool]:
    """True where a character is in a match-arm pattern: from an arm's `|` (code, at the start of a line or after `with`
    or `fun`; never part of `||` or of the pipeline `|>`) to that arm's own `=>`: the first `=>` in code before the next
    arm or blank line. An arm with no `=>` there (an alternative continued on the next line) is masked to the end of
    its line only. A mutation in a pattern (`| n + 1 =>` to `| n =>`) would not change the model's arithmetic but its
    patterns, and would not elaborate (overlapping or missing cases), so no site is taken there. Nothing else is
    masked: a `|` in a comment or a string, or a `|>` line, opens no mask (v0.4.2 before this masked from there to the
    next `=>` anywhere later, and dropped the sites between)."""
    mask = [False] * len(text)
    arms = [m.start(1) for m in ARM.finditer(text) if code[m.start(1)] and text[m.start(1) - 1:m.start(1)] != "|"]
    for n, i in enumerate(arms):
        lim = arms[n + 1] if n + 1 < len(arms) else len(text)
        blank = re.compile(r"\n[ \t]*\n").search(text, i, lim)
        if blank:
            lim = blank.start()
        j = text.find("=>", i, lim)
        while j >= 0 and not (code[j] and code[j + 1]):
            j = text.find("=>", j + 1, lim)
        if j < 0:
            j = text.find("\n", i, lim)
            j = lim if j < 0 else j
        for k in range(i, j):
            mask[k] = True
    return mask


def sites(body: str, hdr_end: int):
    mask = code_mask(body)
    pmask = pattern_mask(body, mask)
    out = []
    for pid, old, new in PATTERNS:
        for m in re.finditer(re.escape(old), body):
            i = m.start()
            if i < hdr_end or not all(mask[i:m.end()]) or any(pmask[i:m.end()]):
                continue
            if old in ("<", ">"):
                ctx = body[max(0, i - 1):i + 2]
                if NOT_CMP.search(ctx):
                    continue
            if old == "<" and body[i:i + 1] == "<" and body[i + 1:i + 2] == "=":
                continue
            if old in ("||", "&&") and (body[i + 2:i + 3] == old[0] or body[i - 1:i] == old[0]):
                continue   # part of the bitwise ||| or &&&, not a Boolean or / and
            if old[-1].isdigit() and re.match(r"[\w.#]", body[m.end():m.end() + 1]):
                continue   # the literal goes on (" + 10", " - 1_000", ":= 0x1f", " + 1.5", " + 1#8"): not the literal 1 or 0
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


OPEN, CLOSE = "([{⟨", ")]}⟩"


def group_end(text: str, mask: list[bool], i: int) -> int:
    """The end of the innermost bracket group around offset i (the block's end if there is none)."""
    depth = 0
    for j in range(i, len(text)):
        if not mask[j]:
            continue
        if text[j] in OPEN:
            depth += 1
        elif text[j] in CLOSE:
            if depth == 0:
                return j
            depth -= 1
    return len(text)


def bound_spans(block: str, name: str) -> list[tuple[int, int]]:
    """Where the short name `name` is a LOCAL name in this definition block: from each binder that introduces it to the
    end of its scope. Binders: the header's parameters (scope: the whole block), fun/λ, let/have, ∀/∃, for ... in, and
    a match arm's pattern (scope: the end of the enclosing bracket group, or the block). Conservative: a scope may be
    taken wider than Lean's; a global reference left unrenamed that way is caught by the checker (the copy must
    elaborate to the original with the substitution applied, and every caller must be copied)."""
    mask = code_mask(block)
    w = re.compile(rf"(?<![\w.']){re.escape(name)}(?![\w'!?])")
    spans = []
    ends = [x for x in (block.find(":="), block.find("\n  |"), block.find("\n|")) if x >= 0]
    hdr = min(ends) if ends else len(block)
    # the header's parameters: ( ... : T ), { ... : T }, [ ... : T ], ⦃ ... ⦄ before the first ":="
    for g in re.finditer(r"[({\[⦃]([^(){}\[\]⦃⦄:]*):", block[:hdr]):
        if mask[g.start()] and w.search(g.group(1)):
            return [(0, len(block))]
    intro = re.compile(r"(?<![\w.'])(fun|λ|let|have|∀|∃|for)(?![\w'!?])|(?<![|])\|(?![|>])")
    for m in intro.finditer(block):
        if not mask[m.start()]:
            continue
        kw = m.group(1)
        stop = {"fun": "=>", "λ": "=>", "let": ":=", "have": ":=", "∀": ",", "∃": ",", "for": " in ", None: "=>"}[kw]
        e = block.find(stop, m.end())
        if e < 0:
            continue
        if kw is None and "\n" in block[m.end():e]:
            continue   # a match arm's pattern is on its line
        pat = block[m.end():e]
        if w.search(pat):
            spans.append((m.start(), group_end(block, mask, m.start())))
    return spans


def free_refs(block: str, name: str, skip_def_name: bool = True) -> list[tuple[int, int, int]]:
    """The free references (code, outside every local scope of the same short name) to model function `name` in a
    block: (start, end, pattern index: 0 the name, 1 the dot form)."""
    mask = code_mask(block)
    short = name.rsplit(".", 1)[-1]
    bound = bound_spans(block, short)
    out = []
    for k, pat in enumerate(ref_patterns(name)):
        for m in pat.finditer(block):
            if not all(mask[m.start():m.end()]):
                continue
            if k == 0 and any(a <= m.start() < b for a, b in bound):
                continue
            out.append((m.start(), m.end(), k))
    return out


def rename(block: str, names: dict[str, str]) -> str:
    """Every free reference (code only) to a model function in `names` replaced by its new name (the definition's
    own name included: it is a reference to the copy). Local names that shadow it are left alone."""
    edits = []
    taken = set()
    for old in sorted(names, key=len, reverse=True):
        new = names[old]
        for a, b, k in free_refs(block, old):
            if any(x in taken for x in range(a, b)):
                continue
            edits.append((a, b, new if k == 0 else "." + new.rsplit(".", 1)[1]))
            taken.update(range(a, b))
    for a, b, rep in sorted(edits, reverse=True):
        block = block[:a] + rep + block[b:]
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
        refs[g] = {h for h in fns if h != g and free_refs(b, h)}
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
    mf = mu.get("model_file")
    # The model is a module of the locked challenge tree: a relative spec/challenge/<Module>.lean path, every part a
    # plain module name (no "..", no absolute path), and no symbolic link on the way (a decoy outside the tree).
    if not isinstance(mf, str) or not re.fullmatch(r"spec/challenge/[A-Z][A-Za-z0-9_]*(/[A-Z][A-Za-z0-9_]*)*\.lean", mf):
        raise SystemExit(f"spec_mutate: mutation.model_file {mf!r} is not spec/challenge/<Module>.lean")
    p = proj
    for part in mf.split("/"):
        p = p / part
        if p.is_symlink():
            raise SystemExit(f"spec_mutate: mutation.model_file {mf!r}: {part} is a symbolic link")
    if not p.is_file():
        raise SystemExit(f"spec_mutate: mutation.model_file {mf!r} is not a regular file")
    src = p.read_text()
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
