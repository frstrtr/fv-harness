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
Everything else is passed over: `*`, `/`, `%`, `^`, the bit operators, every other number, a match's arms, an `if` on a flag,
`!`, a unary `-`, `^^`, `bif`, `∣`, a call of a library function.
`--passed` counts these places for each function (the gate prints them as SPEC-MUT-PASSED-OVER). They are not in the module:
the locked file would change. The definition's header (up to its first ":=") is never mutated. A mutant must still elaborate; the gate builds them.
An `&&` or `||` that shares its expression with another `&&` or `||` (same bracket group, same depth, same
separators) is not mutated: swapping it as text can change how the chain parses (`a && b && c` with its first `&&`
swapped reads `a || (b && c)`). Such sites are listed in the header line `-- unmutated: ...` (for every model
function) and counted in the coverage; the gate counts them with the function's mutants of their kind. Written with
parentheses (`(a && b) && c`), each operator is a site of its own.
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
TOP = re.compile(r"^(?:(?:def|theorem|lemma|structure|inductive|abbrev|instance|end|namespace|section|open|private|noncomputable|partial|protected|mutual|nonrec|unsafe|set_option|example|opaque|class|axiom|universe)\b|@\[|/--|/-!)"
                 r"|^[ \t]+(?:def|theorem|lemma|structure|inductive|abbrev|instance|namespace|section|mutual|nonrec|noncomputable|private|protected|partial|unsafe|example|opaque|class|axiom)\b")   # an indented one too (not `@[`, `/--`, `open`: a where-helper's or a term's)
# What may stand before a declaration's keyword, on its line (shared by DECL, TOPDECL and def_block): indentation,
# one-line `set_option ... in` / `open ... in`, a doc comment closed on the line, attributes, modifiers.
HEAD = r"^[ \t]*(?:(?:set_option[ \t]+[\w.]+[ \t]+\S+|open[ \t]+[^\n]+?)[ \t]+in\s+)*(?:/--[^\n]*?-/\s*)?(?:@\[[^\]]*\]\s*)*(?:(?:private|protected|noncomputable|partial|unsafe|nonrec)\s+)*"


def _prime(text: str, i: int) -> bool:
    """Whether the `'` at i is a name's prime: it follows a name (a run of name characters that starts with a letter or
    `_`). After a number (`1'"'`), after `!` (`!'"'`) or after anything else it can open a character literal."""
    j = i
    while j > 0 and (text[j - 1].isalnum() or text[j - 1] in "_'.!?"):
        j -= 1
    run = text[j:i]
    return bool(run) and (run[0].isalpha() or run[0] == "_")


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
        elif text[i] == "'" and not _prime(text, i) \
                and re.match(r"'(?:\\(?:[nrt\\'\"]|x[0-9a-fA-F]{2}|u[0-9a-fA-F]{4})|[^\\'\n])'", text[i:i + 9]):
            j = text.index("'", i + 2 if text[i + 1] != "\\" else i + 3)   # a character literal ('(', '"', '\n'): not code
            for k in range(i, j + 1):
                mask[k] = False
            i = j + 1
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
        dm = re.match(rf"{HEAD}(def|abbrev)\s+{re.escape(name)}(?![\w.'!?])", l) if start is None else None
        if dm and code_mask(l)[dm.start(1)]:   # the keyword is code (the line may open with a doc comment)
            start = off
            sidx = idx
        elif start is not None and idx > sidx and TOP.match(l):
            return start, off
        off += len(l)
    if start is None:
        raise SystemExit(f"spec_mutate: no top-level `def {name}` (or abbrev) in the model file")
    return start, off



# A Boolean `&&` or `||` that shares its expression with another `&&` or `||` (the same bracket group, the same depth,
# between the same separators): swapping it as text can change how the chain parses (`&&` binds tighter than `||`:
# `a && b && c` with its first `&&` swapped reads `a || (b && c)`), so the mutant would not be the function with that
# one operator changed. Such a site is not mutated; it is listed in the `-- unmutated:` header line. Parenthesized, each
# operator is a site of its own: `(a && b) && c`.
SEP = re.compile(r",|;|:=|=>|\||(?<![\w'.])(?:then|else|if|do|with|fun|return|let|have|match)(?![\w'!?])")   # whole words: fun' is a name
UNMUTATED: list[str] = []


BR_OPEN, BR_CLOSE = "([{⟨⦃‹", ")]}⟩⦄›"   # every bracket kind: an anonymous constructor ⟨i, j⟩ is a group too


def reparses(body: str, i: int, mask: list[bool]) -> bool:
    depth, d = [0] * (len(body) + 1), 0
    for k, ch in enumerate(body):
        depth[k] = d
        if mask[k] and ch in BR_OPEN:
            d += 1; depth[k] = d
        elif mask[k] and ch in BR_CLOSE:
            depth[k] = d; d -= 1
    di = depth[i]
    def same(k): return 0 <= k < len(body) and depth[k] == di and mask[k]
    def sep_at(k):
        if body[k] == "\n":   # the end of a `let` or `have` line: what follows is another expression, unless the
            # line ends in an operator or the next line is indented deeper (the value goes on)
            ls = body.rfind("\n", 0, k) + 1
            line = body[ls:k]
            m0 = re.match(r"([ \t]*)(?:let|have)\b", line)
            if m0 is None or re.search(r"(?:&&|\|\||\^\^|[-+*/%<>=≤≥≠∧∨→←↔,(\[{⟨]|:=|=>|\$|<\||\|>)[ \t]*$", line):
                return False
            ne = body.find("\n", k + 1); nxt = body[k + 1:ne if ne >= 0 else len(body)]
            return len(nxt) - len(nxt.lstrip(" \t")) <= len(m0.group(1))
        m = SEP.match(body, k)
        if m is None: return False
        if body[k] == "|":   # a match-arm bar only: not part of `||` or `|>` (either of its two characters)
            return body[k + 1:k + 2] not in ("|", ">") and body[k - 1:k] != "|"
        return True
    a = i
    # an opening bracket carries the depth inside it, so the operator's own one has depth di (a sibling group's too, but
    # the scan meets the own one first)
    while a > 0 and not (mask[a - 1] and depth[a - 1] <= di and body[a - 1] in BR_OPEN) and not (same(a - 1) and sep_at(a - 1)):
        a -= 1
    b = i + 2
    while b < len(body) and not (mask[b] and depth[b] < di) and not (same(b) and body[b] in BR_CLOSE) and not (same(b) and sep_at(b)):
        b += 1
    # the other operators of the chain: && (35), || (30) and ^^ (Boolean xor, 33), not the bitwise &&&, |||, ^^^
    for m in re.finditer(r"&&|\|\||\^\^", body[a:b]):
        k = a + m.start()
        if k == i or not same(k) or not all(mask[k:k + 2]):
            continue
        if body[k + 2:k + 3] == body[k] or body[k - 1:k] == body[k]:
            continue   # &&&, ||| or ^^^
        return True
    return False

ARM = re.compile(r"(?:^[ \t]*|\bwith[ \t]*|\bfun[ \t]*)(\|)(?![|>])", re.M)


def pattern_mask(text: str, code: list[bool]) -> list[bool]:
    """True where a character is in a match-arm pattern: from an arm's `|` (code, at the start of a line or after `with`
    or `fun`, or a lone `|` outside brackets on any line; never part of `||` or of the pipeline `|>`) to that arm's own
    `=>`: the first `=>` in code before the next
    arm or blank line. An arm with no `=>` there (an alternative continued on the next line) is masked to the end of
    its line only. A mutation in a pattern (`| n + 1 =>` to `| n =>`) would not change the model's arithmetic but its
    patterns, and would not elaborate (overlapping or missing cases), so no site is taken there. Nothing else is
    masked: a `|` in a comment or a string, or a `|>` line, opens no mask (v0.4.2 before this masked from there to the
    next `=>` anywhere later, and dropped the sites between)."""
    mask = [False] * len(text)
    arms = [m.start(1) for m in ARM.finditer(text) if code[m.start(1)] and text[m.start(1) - 1:m.start(1)] != "|"]
    # an arm on another arm's or the definition's line: a lone `|` outside brackets (no operator is a lone `|`)
    depth = 0
    for i, ch in enumerate(text):
        if not code[i]:
            continue
        if ch in BR_OPEN:
            depth += 1
        elif ch in BR_CLOSE:
            depth = max(0, depth - 1)
        elif ch == "|" and depth == 0 and text[i - 1:i] not in ("|", "<") and text[i + 1:i + 2] not in ("|", ">"):
            # an arm only with its `=>` (code) on its line: a tactic's `first | a | b` or `rcases ... with x | y` is none
            if arrow_on_line(text, code, i):
                arms.append(i)
    arms = sorted(set(arms))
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


def arrow_on_line(text: str, code: list[bool], i: int) -> bool:
    """Whether a code `=>` follows position i on its line (a match arm's `|` has one; a tactic's `first | a | b` not)."""
    nl = text.find("\n", i)
    nl = len(text) if nl < 0 else nl
    return any(code[m.start()] and code[m.start() + 1] for m in re.finditer("=>", text[:nl]) if m.start() > i)


def header_end(block: str) -> int:
    """Where a definition's header ends: its first `:=` outside brackets (an argument's default `(d : T := v)` is
    inside), or its first equation arm (a `|` outside brackets, on its own line or on the definition's), whichever
    comes first (`def f : A → B | x => ...`
    has no `:=` before its arms; one later, as in `{ s with t := ... }`, belongs to an arm)."""
    mask = code_mask(block)
    depth = 0
    for i, ch in enumerate(block):
        if not mask[i]:
            continue
        if ch in BR_OPEN:
            depth += 1
        elif ch in BR_CLOSE:
            depth = max(0, depth - 1)
        elif depth == 0 and block.startswith(":=", i):
            return i
        elif depth == 0 and ch == "|" and not block.startswith("||", i) and not block.startswith("|>", i) \
                and not (i > 0 and block[i - 1] in "|<") and arrow_on_line(block, mask, i):
            return i   # an equation arm (its `=>` on its line), on its own line or on the definition's
    return len(block)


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
            if old in ("&&", "||") and reparses(body, i, mask):
                UNMUTATED.append((i, pid))
                continue
            out.append((i, pid, old, new))
    out.sort()
    return out


# The places that no pattern changes, by kind, for --passed. A reading of the text: a kind that is not listed here is not counted
# at all. Of the library's functions only the arithmetic and comparison ones are ("call": `x.div y`, `Nat.ble`).
PASSED = [("*", r"(?<![*<|/(])\*(?![*>)])"), ("/", r"(?<![/<|\\-])/(?![/\\-])"), ("%", r"%"), ("^", r"(?<!\^)\^(?!\^)"),
          ("bits", r"&&&|\|\|\||\^\^\^|<<<|>>>"), ("number", r"(?<![\w.#])\d\w*(?:\.\d\w*)?(?!\w)"), ("zero-or-one", r"(?<![\w.#])[01](?!\w|\.\d)"), ("!", r"(?<![\w!?)\]'\}])!(?=[\w(])"),
          ("unary-minus", r"(?:(?<=[(\[,=<>+*/%|&^:])|(?<=[(\[,=<>+*/%|&^:] )|(?<=\bthen )|(?<=\belse ))-(?=[\w(])"), ("^^", r"(?<!\^)\^\^(?!\^)"),
          ("bif", r"(?<![\w.])(?:bif|cond)(?![\w'])"), ("dvd", r"∣"), ("call", r"\.(?:div|mod|mul|sub|add|pow|ble|blt|beq|not|min|max)(?![\w'!?.])")]


def passed(body: str, hdr_end: int) -> dict:
    """What `sites` leaves alone in this definition: {kind: count}, the kinds with none left out. "arm": the arms of its matches
    and equations; "if": an `if` whose condition holds no site."""
    code, arms = code_mask(body), pattern_mask(body, code_mask(body))
    keep = list(UNMUTATED)
    taken = {i + k for i, _, old, _ in sites(body, hdr_end) for k in range(len(old))} | {i for i, _ in UNMUTATED[len(keep):]}
    UNMUTATED[:] = keep
    out = {}
    for kind, pat in PASSED:
        n = sum(1 for m in re.finditer(pat, body) if m.start() >= hdr_end and code[m.start()] and not arms[m.start()] and m.start() not in taken
                and not any(k in taken for k in range(m.start(), m.end())) and not (kind == "number" and m[0] in ("0", "1")))
        if n:
            out[kind] = n
    n = sum(1 for i in range(len(body)) if arms[i] and not (i and arms[i - 1]))
    if n:
        out["arm"] = n
    n = 0
    for m in re.finditer(r"(?<![\w.])if(?![\w'])", body):
        if m.start() >= hdr_end and code[m.start()]:
            t = next((t.start() for t in re.finditer(r"(?<![\w.])then(?![\w'])", body[m.end():]) if code[m.end() + t.start()]), len(body))
            n += not any(k in taken for k in range(m.end(), min(len(body), m.end() + t)))
    if n:
        out["if"] = n
    return out


DECL = re.compile(HEAD + r"(def|abbrev)\s+([^\s:(\[{]+)", re.M)
DEFDECL = re.compile(HEAD + r"(?:def|abbrev)\s+([^\s:(\[{]+)", re.M)   # --defs: the same, the name as group 1


TOP_DECLS: list[str] = []   # the model file's top-level declaration names (set by main)
IDENT = r"[A-Za-z_][\w'!?]*"
TOPDECL = re.compile(HEAD + r"(?:def|theorem|lemma|instance|abbrev|structure|inductive|class|opaque|axiom)\s+"
                     r"(?:\((?:priority|prio)[ \t]*:=[^)]*\)\s+)?([^\s:(\[{]+)", re.M)


def kw_pos(m: re.Match) -> int:
    """Where a declaration match's first group (its keyword or name, on the keyword's line) begins."""
    return m.start(1)


def top_decls(src: str, ns: str = "", pat: "re.Pattern | None" = None) -> list[str]:
    """The names of the model file's declarations (attributes and modifiers allowed before), each with the namespaces
    the file opens around it (`namespace f` ... `theorem pos` ... `end f` gives `f.pos`), up to `#exit` (Lean reads no
    further). With `ns`, the names under `ns` only, relative to it; without, every name in full."""
    mask = code_mask(src)
    ex = next((m.start() for m in re.finditer(r"^#exit\b", src, re.M) if mask[m.start()]), None)
    if ex is not None:
        src, mask = src[:ex], mask[:ex]
    out, stack = [], []
    blk = re.compile(r"^[ \t]*(?:(?:noncomputable|public|private)[ \t]+)*(namespace|section|mutual|end)\b[ \t]*([^\s]*)", re.M)
    decl = pat or TOPDECL
    # the keyword's position decides whether it is code (the line may open with a doc comment)
    events = sorted([(m.start(), "b", m) for m in blk.finditer(src) if mask[m.start()]] +
                    [(m.start(), "d", m) for m in decl.finditer(src) if mask[kw_pos(m)]], key=lambda e: e[0])
    for _, kind, m in events:
        if kind == "b":
            if m.group(1) == "namespace":
                stack.append(m.group(2).split("."))
            elif m.group(1) in ("section", "mutual"):   # also `noncomputable section`, `public section`
                stack.append([])
            elif stack:
                stack.pop()
            continue
        full = [c for part in stack for c in part] + m.group(1).split(".")
        n = ".".join(full)
        if not ns:
            out.append(n)
        elif n.startswith(ns + "."):
            out.append(n[len(ns) + 1:])
    return out


COMPILER_FORM = re.compile(r"match_\d+|_sunfold|_unsafe_rec|_redArg|_lambda_\d+|_spec_\d+|_closed_\d+|_cstage\d+|eq_\d+"
                           r"|eq_def|eq_unfold|_proof_\d+|_auxLemma_\d+|_sparseCasesOn_\d+|splitter")
NAMEQ = r"(?:«[^»\n]*»|[A-Za-z_][\w'!?]*)(?:\.(?:«[^»\n]*»|[A-Za-z_][\w'!?]*))*"   # a name, «quoted» parts too
HELPER = re.compile(rf"\blet\s+rec\s+({NAMEQ})|\bwhere\s+(?:@\[[^\]]*\]\s*)?({NAMEQ})")


def components(n: str) -> list[str]:
    """The components of a name as written (`a.«b.c»` is a, b.c), guillemets dropped."""
    return [c[1:-1] if c.startswith("«") else c for c in re.findall(r"«[^»]*»|[^.«]+", n)]


def helper_names(bl: str) -> list[str]:
    """The where- and let-rec helpers a definition's block declares, as written."""
    mask = code_mask(bl)
    out = [m.group(1) or m.group(2) for m in HELPER.finditer(bl) if mask[m.start()]]
    w = next((m.start() for m in re.finditer(r"\bwhere\b", bl) if mask[m.start()]), None)
    if w is not None:
        for m in re.finditer(rf"^[ \t]+(?:@\[[^\]]*\][ \t]*)?({NAMEQ})[ \t]*(?:\(|\{{|\[|⦃|:|$)", bl[w:], re.M):   # binders may follow on the next line
            if mask[w + m.start(1)]:
                out.append(m.group(1))
    return out


def refuse_compiler_names(src: str, fns: list[str], decls: list[str]) -> None:
    """A declaration or a where/let-rec helper of the model named like a form Lean and its compiler make (`match_1`,
    `_sunfold`, ...) is refused: the mutant check tells those forms apart by name where it must. So is a «quoted» name
    in the model's code: the text reading (code_mask) does not follow one (a `--` or `"` inside it would hide the rest
    of its line)."""
    names = [(d, d) for d in decls]
    for g in fns:
        names += [(h, g) for h in helper_names(src[slice(*def_block(src, g))])]
    for n, where in names:
        bad = [c for c in components(n) if COMPILER_FORM.fullmatch(c)]
        if bad:
            raise SystemExit(f"spec_mutate: the name {n} (in {where}) has the component {bad[0]}, a form Lean and its "
                             f"compiler make for their own definitions (match_<n>, _sunfold, _unsafe_rec, ...): rename it")


def refuse_misread_text(src: str) -> None:
    """Text the generator's reading (code_mask) does not follow is refused, so that no comment or string it misreads
    can hide code (the checker counts each function's sites in Lean too, SITES): a «quoted» name, a raw string, a
    string with a brace in it (every interpolation, whatever its prefix), a character literal holding a quote, and a
    doc comment opened as `/--/` or `/-!/`."""
    def line(i: int) -> int:
        return src.count("\n", 0, i) + 1
    for pat, what in ((r"'(?:\"|\\\"|\\')'", "a character literal holding a quote"),
                      (r"/--/|/-!/", "a comment opened as /--/ or /-!/")):
        m = re.search(pat, src)
        if m:
            raise SystemExit(f"spec_mutate: {what} at line {line(m.start())} of the model file: the generator does not read "
                             f"it (it could hide the rest of its line): write it otherwise")
    mask = code_mask(src)
    # a string with a brace (s!"..{..}..", m!, f!, dbg_trace "{..}"): the reading does not follow interpolation braces
    for i, ch in enumerate(src):
        if ch == '"' and not mask[i] and (i == 0 or mask[i - 1]):
            j = i + 1
            while j < len(src) and not mask[j]:
                j += 1
            if "{" in src[i:j]:
                raise SystemExit(f"spec_mutate: an interpolated string at line {line(i)} of the model file: the generator "
                                 f"does not read interpolated strings (a quote inside its braces would hide the rest of its line): write it as a string")
    it = next((m.start() for m in re.finditer(r"(?<=[A-Za-z_])!\s*\"", src) if mask[m.start()]), None)
    if it is not None:
        raise SystemExit(f"spec_mutate: an interpolated string at line {line(it)} of the model file: the "
                         f"generator does not read interpolated strings (a quote inside its braces would hide the rest of its line): write it as a string")
    # a raw string literal (r"...", r#"..."#): the text reading does not follow one either
    r = next((m.start() for m in re.finditer(r"(?<![\w.'])r#*\"", src) if mask[m.start()]), None)
    if r is not None:
        raise SystemExit(f"spec_mutate: a raw string literal at line {line(r)} of the model file: the "
                         f"generator does not read raw strings (a quote inside one would hide the rest of its line): write it as a string")
    q = next((i for i, ch in enumerate(src) if ch == "«" and mask[i]), None)
    if q is not None:
        raise SystemExit(f"spec_mutate: a «quoted» name at line {line(q)} of the model file: the "
                         f"generator does not read quoted names (a -- or \" inside one would hide the rest of its line): rename it")


def refuse_andor_forms(src: str, fns: list[str]) -> None:
    """The && and || sites are the only ones the generator may leave unmutated (listed, counted), so the checker's
    per-kind count (SITES) must not meet an and/or that Lean has and the text does not: refused are a prefix `and`/`or`
    (`and x y`, `Bool.or`, `x.and y`), an && or || without a space on each side, and an && or || in a structure or
    class declaration (a field default Lean puts into a function) or in a definition's header (an argument's default
    Lean puts into a caller, a type a match motive copies)."""
    mask = code_mask(src)
    def line(i: int) -> int:
        return src.count("\n", 0, i) + 1
    def refuse(i: int, what: str) -> None:
        raise SystemExit(f"spec_mutate: {what} at line {line(i)} of the model file: the generator reads && and || "
                         f"between spaced operands in a definition's body only: write it so")
    for m in re.finditer(r"(?<![\w'])(?:and|or)(?![\w'!?])", src):
        if mask[m.start()]:
            refuse(m.start(), f"a prefix `{m.group(0)}`")
    for m in re.finditer(r"(?<![&|])(&&|\|\|)(?![&|])", src):
        i = m.start()
        if mask[i] and not ((i == 0 or src[i - 1].isspace()) and (i + 2 >= len(src) or src[i + 2].isspace())):
            refuse(i, f"an unspaced {m.group(1)}")
    for m in re.finditer(r"(?m)^[ \t]*(?:(?:private|protected)[ \t]+)?(structure|class)\b", src):
        if not mask[m.start(1)]:
            continue
        nxt = next((t.start() for t in TOP.finditer(src, m.end()) if True), None)
        e = next((k.start() for k in re.finditer(r"(?m)^\S", src[m.end():]) if mask[m.end() + k.start()]), len(src) - m.end()) + m.end()
        blk_mask = mask[m.start():e]
        for k in re.finditer(r"(?<![&|])(&&|\|\|)(?![&|])", src[m.start():e]):
            if blk_mask[k.start()]:
                refuse(m.start() + k.start(), f"an {k.group(1)} in a {m.group(1)} declaration")
    for g in fns:
        a, b = def_block(src, g)
        bl = src[a:b]
        h = header_end(bl)
        bm = code_mask(bl)
        for k in re.finditer(r"(?<![&|])(&&|\|\|)(?![&|])", bl[:h]):
            if bm[k.start()]:
                refuse(a + k.start(), f"an {k.group(1)} in the header of {g}")


def ref_patterns(name: str) -> list[re.Pattern]:
    """How a model function is referred to: its name as a word; for `T.m`, also the dot form `x.m`. Followed by
    `.<rest>`, it is a reference to the function (to its copy's helper, such as `f.go` of a where clause) unless
    `<name>.<rest>` is a top-level declaration of the model file of its own (a model function `def f.helper`, a theorem
    `f.lemma`, an instance): those are left as they are."""
    subs = sorted({g[len(name) + 1:] for g in TOP_DECLS if g.startswith(name + ".")}, key=len, reverse=True)
    tail = "".join(rf"(?!\.{re.escape(r)}(?![\w'!?]))" for r in subs)
    pats = [re.compile(rf"(?<![\w.']){re.escape(name)}(?![\w'!?]){tail}")]
    if "." in name:
        pats.append(re.compile(rf"(?<=[\w')\]}}])\.{re.escape(name.rsplit('.', 1)[1])}(?![\w'!?]){tail}"))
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


def refuse_unread_defs(src: str) -> None:
    """Every `def` or `abbrev` keyword in the model's code (comments and strings aside) must be one the declaration head
    reads (DECL): a definition the generator does not read would have its sites neither mutated nor listed (a doc
    comment over two lines closed before `def` on the same line, for one). Refused, fail closed."""
    mask = code_mask(src)
    read = {m.start(1) for m in DECL.finditer(src) if mask[m.start(1)]}
    for m in re.finditer(r"(?<![\w.'«])(def|abbrev)(?![\w'!?»])", src):
        if mask[m.start()] and m.start() not in read:
            ln = src.count("\n", 0, m.start()) + 1
            raise SystemExit(f"spec_mutate: the `{m.group(1)}` at line {ln} of the model file is not one the generator reads as a "
                             f"declaration (only indentation, a one-line `set_option`/`open ... in`, a doc comment closed on an "
                             f"earlier part of the line or above, attributes and modifiers may stand before it): reformat it")


def model_functions(src: str) -> list[str]:
    """The model file's top-level def/abbrev names, in file order."""
    mask = code_mask(src)
    return [m.group(2) for m in DECL.finditer(src) if mask[m.start(1)]]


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
    # `spec_mutate.py --decls PROJECT`: print the model file's declarations by full name (for the gate's checker), one
    # per line, and nothing else
    # `spec_mutate.py --defs PROJECT`: the same for the definitions (def, abbrev) the generator reads, by full name (the
    # checker compares them with the model module's definitions as Lean has them)
    # `spec_mutate.py --table PROJECT`: for every definition the generator reads (full name) and every kind, its number of
    # sites in the text, the unmutated ones included, as "<def>@<kind>@<n>" (the checker counts them in Lean too)
    # `spec_mutate.py --passed PROJECT`: for every definition the generator reads (as in the coverage) with a place that no
    # pattern changes, "<def>:<kind>=<n>,..." (PASSED, passed): what the mutants do not say anything about
    argv = [a for a in sys.argv[1:] if a not in ("--decls", "--defs", "--table", "--passed")]
    passed_only = "--passed" in sys.argv[1:]
    table_only = "--table" in sys.argv[1:]
    decls_only = "--decls" in sys.argv[1:]
    defs_only = "--defs" in sys.argv[1:]
    proj = pathlib.Path(argv[0])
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
    refuse_unread_defs(src)
    allf = model_functions(src)
    # the model's declarations, those under the namespace relative to it and the others (a root-level `f.pos`) in
    # full: Lean resolves `f.pos` inside the namespace to `<ns>.f.pos`, then to the root's `f.pos`
    TOP_DECLS[:] = [d[len(ns) + 1:] if d.startswith(ns + ".") else d for d in top_decls(src)]
    refuse_compiler_names(src, allf, TOP_DECLS)
    refuse_misread_text(src)
    refuse_andor_forms(src, allf)
    dup = sorted({g for g in allf if allf.count(g) > 1})
    if dup:
        raise SystemExit(f"spec_mutate: the model file declares {dup[0]} more than once (in different namespaces): the "
                         f"generator reads its definitions by their short names: rename one")
    if decls_only:   # full names (a root-level `g.go` stays `g.go`)
        sys.stdout.write("".join(d + "\n" for d in top_decls(src)))
        return 0
    if defs_only:
        sys.stdout.write("".join(d + "\n" for d in top_decls(src, pat=DEFDECL)))
        return 0
    if passed_only:
        for g in allf:
            bl = src[slice(*def_block(src, g))]
            left = passed(bl, header_end(bl))
            if left:
                sys.stdout.write(f"{g}:{','.join(f'{k}={n}' for k, n in left.items())}\n")
        return 0
    if table_only:
        full = top_decls(src, pat=DEFDECL)
        if len(full) != len(allf):
            raise SystemExit("spec_mutate: the definitions by full name and the model functions do not pair one for one")
        kinds = list(dict.fromkeys(pid for pid, _, _ in PATTERNS))
        for g, fg in zip(allf, full):
            bl = src[slice(*def_block(src, g))]
            UNMUTATED.clear()
            found = [pid for _, pid, _, _ in sites(bl, header_end(bl))] + [pid for _, pid in UNMUTATED]
            sys.stdout.write("".join(f"{fg}@{k}@{found.count(k)}\n" for k in kinds))
        UNMUTATED.clear()
        return 0
    body, index, unmut = [], [], []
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
        hdr_end = header_end(block)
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
    # Coverage: the mutation sites of EVERY model function (declared or not), the unmutated ones included (listed in
    # `-- unmutated:`). The gate FAILs a declared function with none and an undeclared one with any, records the
    # functions with no mutant, and counts a function's unmutated sites of a kind with its mutants of that kind.
    def nsites(g):
        s0, e0 = def_block(src, g)
        bl = src[s0:e0]
        UNMUTATED.clear()
        n = len(sites(bl, header_end(bl)))
        for (i, pid) in sorted(UNMUTATED):
            unmut.append(f"{g}:{pid}@{mu['model_file']}:{src[:s0].count(chr(10)) + 1 + bl[:i].count(chr(10))}")
        return n + len(UNMUTATED)
    cov = " ".join(f"{g}:{nsites(g)}" for g in allf)
    declared = [e if isinstance(e, str) else e["name"] for e in mu["functions"]]
    out = [f"-- Generated by scripts/spec_mutate.py from {mu['model_file']}: do not edit (the gate regenerates and compares).",
           f"-- coverage: {cov}", f"-- declared: {' '.join(declared)}",
           *([f"-- unmutated: {' '.join(unmut)} (would reparse: another && or || in the same expression; parenthesize to mutate it)"] if unmut else []),
           *index, *[f"import {m}" for m in mu["imports"]], "", f"namespace {ns}", "", *body, f"end {ns}", ""]
    sys.stdout.write("\n".join(out))
    return 0


if __name__ == "__main__":
    sys.exit(main())
