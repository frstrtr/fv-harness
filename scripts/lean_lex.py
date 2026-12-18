#!/usr/bin/env python3
"""lean_lex.py: the reading of Lean text for the two policy lints (scripts/spec_lint.py, scripts/solution_lint.sh).

The lints are an aid to the signer, not the security boundary (README, "Security model"): Lean's parser recovers from
errors in ways no reading short of Lean's own reproduces, so a text with no finding here may still be read otherwise
by Lean. Every such form the reviews found is a finding below; a check on Lean's own parser is a later release's item.

A lint that looks for words in Lean text must first remove comments, and only comments. Reading `--` or `/-` as a
comment where Lean reads a token, a name or a string hides the code after it from the lint, and Lean still runs it.
So this module reads a subset of Lean 4.36's lexical forms and makes the forms it knows Lean reads otherwise a
finding. It has no token table: Lean reads the longest token of its table at a token start (Basic 1027-1045), and a token may end
in a character that would start a string, a character, a raw string, a name part or a comment here (`×'`, `⊕'`,
`Σ'`, `]'`, `#'`, `\\/`, `//`, `<-`, `#check`, or one a library declares). Instead each of those forms may start only
where no token can end: after a line start, whitespace, a comment, `(`, `[`, `{` or `,`. The reading rests on the Lean
v4.36.0 sources (src/Lean/Parser/Basic.lean, "Basic"; src/Init/Meta/Defs.lean, "Defs") and on three reviews:

  line comment     `--` to the end of the line (Basic whitespace, 573-577)
  block comment    `/-`, the next character skipped (Basic 582-585: Lean skips the third character), then nested
                   `/-` and `-/` to the matching `-/` (finishCommentBlock, Basic 537-558); `/--` and `/-!` alike
  string           `"` to the next `"`; escapes only \\\\ \\" \\' \\r \\n \\t \\xHH \\uHHHH (Basic 657-674)
  raw string       `r"…"`, `r#"…"#` (any number of #), no escapes (Basic 736-790)
  character        `'`, then one character or one escape as above, then `'` (Basic 704-717)
  name part        `«` to the next `»`; after `»` the name goes on only with `.` and a name start (Basic 984-997)
  name             isIdFirst, then isIdRest characters (Defs 98-134, ported below: ASCII letters, digits, `_`,
                   `' ! ?`, Lean's letter-like ranges and subscripts), or a name part
  number           `0x`, `0b`, `0o` forms or decimal digits with `.` and an exponent; `_` between digits
  hash token       `#` and letters, digits or `_` (`#check`, `#print`, `#guard_expr`): a token of its own in Lean

Findings (fail closed: Lean's reading could differ, or Lean would not read the text at all):

  a C0 control character other than a line end, anywhere (tab and CR are lexical errors in Lean, NUL is no token;
    each is a space in the masked text); a Unicode separator or format character outside a string (U+00A0, U+200B,
    bidirectional controls)
  `--`, `/-`, a string, a raw string, a character literal or a name part that starts anywhere but after a line start,
    whitespace, a comment, `(`, `[`, `{` or `,` (after a name, a number, a symbol, `»`, `]`, `)` or `}` a token may
    end there, and Lean then reads no comment, string or character); so `]'` (`xs[i]'h`) is refused
  a hash token followed by anything but whitespace, a line end or `[`
  `/-/` (the skipped third character is a `/`)
  a block comment that does not end
  a string, raw string or name part that does not end on its line
  a string with an escape Lean 4.36 does not read (`\\q`, `\\u{41}`, `\\xZZ`, `\\/`), or with a `{` in it (an
    interpolated string, `s!"…{e}…"` or `dbg_trace "…{e}…"`, holds code with strings and comments of its own)
  a character literal that cannot be read, `''`
  `r#` with no raw string after it
  after a declaration keyword (def, theorem, abbrev, opaque, axiom, inductive, coinductive, structure, class), anything
    but a name (Lean reports the error and skips the raw text up to the next space, where a `"` or `/-` opens
    nothing); in the name's universe list `.{…}` anything but names and `,`
  (with --roots) an import outside Init, Std and the project's own modules, read over the whole header with `«»`
    removed (`import «Lean»`, an import across a line end or around a comment are imports like any other)

mask(text) -> (lines, findings): the lines of the text with comments blanked (each character a space, the line ends
kept, so line numbers stay right) and each control character a space; everything else is kept as it is, the inside
of strings, characters and name parts included (a lint reads them as code: a refused word in a string is a finding).
findings are (line, what). As a command: lean_lex.py FILE prints the masked text; lean_lex.py --findings
[--roots LAKEFILE|-] FILE prints one "LINE: WHAT" per finding, with the imports checked against LAKEFILE's own
modules when --roots is given ("-": Init and Std only). Exit 0; 2 when the file cannot be read as UTF-8 text."""
import sys
import unicodedata


# Defs 98-134 (Lean v4.36.0 src/Init/Meta/Defs.lean): Char.isAlpha and Char.isAlphanum are ASCII only.
def is_letter_like(c):
    v = ord(c)
    return ((0x3b1 <= v <= 0x3c9 and v != 0x3bb) or                      # lower Greek, but lambda
            (0x391 <= v <= 0x3a9 and v != 0x3a0 and v != 0x3a3) or       # upper Greek, but Pi and Sigma
            (0x3ca <= v <= 0x3fb) or                                     # Coptic letters
            (0x1f00 <= v <= 0x1ffe) or                                   # polytonic Greek
            (0x2100 <= v <= 0x214f) or                                   # letter-like block
            (0x1d49c <= v <= 0x1d59f) or                                 # script, double-struck, Fraktur
            (0x00c0 <= v <= 0x00ff and v != 0x00d7 and v != 0x00f7) or   # Latin-1 letters, but × and ÷
            (0x0100 <= v <= 0x017f))                                     # Latin Extended-A


def is_subscript_alnum(c):
    v = ord(c)
    return 0x2080 <= v <= 0x2089 or 0x2090 <= v <= 0x209c or 0x1d62 <= v <= 0x1d6a or v == 0x2c7c


def _ascii_alpha(c):
    return ("a" <= c <= "z") or ("A" <= c <= "Z")


def _ascii_digit(c):
    return "0" <= c <= "9"


def is_id_first(c):
    return _ascii_alpha(c) or c == "_" or is_letter_like(c)


def is_id_rest(c):
    return _ascii_alpha(c) or _ascii_digit(c) or c in "_'!?" or is_letter_like(c) or is_subscript_alnum(c)


_HEX = set("0123456789abcdefABCDEF")
# The characters after which no token of Lean can end, so a comment, string, character or name part surely starts
# (measured on the linted public trees: no honest text starts one elsewhere).
_START_OK = set("\n ([{,")
_WHERE = "only after a line start, a space, a comment, `(`, `[`, `{` or `,` does it surely start"


# The declaration keywords whose name Lean reads with declId: when the next token is not a name, Lean reports the error
# and skips the raw text up to the next whitespace (error recovery), so a `"`, `r"`, `[`, `/-` or `--` there opens no
# string or comment, and the text after it is read as commands (cases k7-k11 of control c170).
_DECL_STOP = set(" \n():{}|")
_DECL_KEYWORDS = {"def", "theorem", "abbrev", "opaque", "axiom", "inductive", "coinductive", "structure", "class"}


def _skip_ws_comments(text, j):
    """The index of the next character after spaces, line ends and comments from j (n at the end)."""
    n = len(text)
    while j < n:
        if text[j] in " \n": j += 1
        elif text.startswith("--", j):
            k = text.find("\n", j); j = n if k < 0 else k
        elif text.startswith("/-", j):
            depth, k = 1, j + 3
            while k < n and depth:
                if text.startswith("-/", k): depth -= 1; k += 2
                elif text.startswith("/-", k): depth += 1; k += 2
                else: k += 1
            j = k
        else: break
    return j


def _decl_name(text, j):
    """After a declaration keyword (its end at j): what is wrong with the name that follows, or "" when it is one."""
    n = len(text)
    k = _skip_ws_comments(text, j)
    if k >= n: return ""
    if not (is_id_first(text[k]) or text[k] == "«") or (text[k] == "r" and text[k + 1:k + 2] in ('"', "#")):
        what = "a raw string" if text[k] == "r" and is_id_first(text[k]) else f"`{text[k]}`"
        return f"{what} where Lean reads the declaration's name (Lean skips such text up to the next space: name the declaration)"
    while k < n:                                  # a dotted name: parts, each a name or «…», joined by `.`
        if text[k] == "«":
            e = text.find("»", k + 1)
            if e < 0: return ""                   # the unterminated part is a finding of its own
            k = e + 1
        elif is_id_first(text[k]):
            k += 1
            while k < n and is_id_rest(text[k]): k += 1
        else:
            break
        if text.startswith(".{", k):              # universe names: only names, `,` and spaces up to `}`
            e = k + 2
            while e < n and (is_id_rest(text[e]) or text[e] in ", "): e += 1
            if e >= n or text[e] != "}":
                return "a universe list `.{…}` with something other than names and `,` (Lean skips such text)"
            k = e + 1
            break
        if k < n and text[k] == "." and k + 1 < n and (is_id_first(text[k + 1]) or text[k + 1] == "«"):
            k += 1; continue
        break
    # Where Lean cannot read a name here (a keyword such as `fun`, `Type` or `_`), it skips the raw text up to whitespace
    # or one of `( ) : { } |` (skipUntilWsOrDelim, src/Lean/Parser/Command.lean 39-40). So the name must end there too:
    # then that skip ends before any `"`, `/-` or `--`, whatever the name is (cases x1-x4 of control c170).
    if k < n and text[k] not in _DECL_STOP:
        return f"`{text[k]}` right after the declaration's name (only whitespace or one of ( ) : {{ }} | may follow it)"
    return ""


def _escape(text, j, n):
    """The length of the escape at text[j] (just after a backslash), or 0 when Lean 4.36 does not read it."""
    if j >= n: return 0
    c = text[j]
    if c in "\\\"'rnt": return 1
    if c == "x": return 3 if j + 2 < n and text[j + 1] in _HEX and text[j + 2] in _HEX else 0
    if c == "u": return 5 if j + 4 < n and all(ch in _HEX for ch in text[j + 1:j + 5]) else 0
    return 0


def mask(text):
    bad = []
    n, i, line = len(text), 0, 1
    buf = []
    prev = ["\n"]   # the last character read as code: "\n" at a line start, " " after a space or a comment

    def starts(what):
        """A comment, string, character or name part starts here: a finding unless no token can end before it."""
        p = prev[0]
        if p in _START_OK: return
        if what == "a character literal" and p == "]":
            find("`]'` (Lean reads the token `]'`, then a string or name, not a character: write `xs.get ⟨i, h⟩`, or prove the bound with a `have` and write `xs[i]`)")
        else:
            find(f"{what} right after `{p}` (Lean may read a token that ends there; {_WHERE}: put a space before it)")

    def find(what):
        bad.append((line, what))

    def put(s):
        if s: prev[0] = s[-1]
        # control characters other than a line end become spaces in the masked text (each is a finding already)
        buf.append("".join(" " if (ord(ch) < 0x20 and ch != "\n") or ord(ch) == 0x7f else ch for ch in s))

    def blank(s):
        prev[0] = " "
        buf.append("".join("\n" if ch == "\n" else " " for ch in s))

    # every C0 control character but the line end, anywhere (and DEL)
    for k, ch in enumerate(text):
        if (ord(ch) < 0x20 and ch != "\n") or ord(ch) == 0x7f:
            bad.append((text.count("\n", 0, k) + 1, f"a control character U+{ord(ch):04X} (only a line end is read)"))

    while i < n:
        c = text[i]
        two = text[i:i + 2]
        if two == "--" or two == "/-":
            starts(f"`{two}`")
            if two == "--":
                j = text.find("\n", i)
                j = n if j < 0 else j
                blank(text[i:j]); i = j; continue
            if text[i + 2:i + 3] == "/":
                find("`/-/` (Lean skips the third character of `/-`: write `/- /`)")
            depth, j = 1, i + 3            # Basic 582-585: the third character is skipped
            while j < n and depth:
                if text.startswith("-/", j): depth -= 1; j += 2
                elif text.startswith("/-", j): depth += 1; j += 2
                else: j += 1
            if depth or i + 3 > n:
                find("a block comment that does not end")
                j = n
            blank(text[i:j]); line += text.count("\n", i, j); i = j; continue
        if c == "\n" or c == " ":
            if c == "\n": line += 1
            put(c); i += 1; continue
        if c == '"':
            starts("a string")
            j = i + 1
            while j < n and text[j] != '"' and text[j] != "\n":
                if text[j] == "\\":
                    e = _escape(text, j + 1, n)
                    if not e:
                        find("a string escape Lean 4.36 does not read (only \\\\ \\\" \\' \\r \\n \\t \\xHH \\uHHHH)")
                        e = 1 if j + 1 < n and text[j + 1] != "\n" else 0
                    j += 1 + e
                else:
                    j += 1
            if j >= n or text[j] != '"':
                find("a string that does not end on its line")
                j = min(j, n)
                put(text[i:j]); i = j; continue
            s = text[i:j + 1]
            if "{" in s:
                find("a string with a `{` (an interpolated string holds code the lint cannot read: build the text outside the string)")
            put(s); i = j + 1; continue
        if c == "«":
            if not (prev[0] == "." and i >= 2 and is_id_rest(text[i - 2])):   # `x.«a»`: one name (Basic 993-997)
                starts("a «name» part")
            j = text.find("»", i + 1)
            k = text.find("\n", i + 1)
            if j < 0 or (0 <= k < j):
                find("a «name» part that does not end on its line")
                j = (k - 1) if k >= 0 else n - 1
            put(text[i:j + 1]); i = j + 1
            # Basic 993-997: after `»` the name goes on only with `.` and a name start or `«`
            while i + 1 < n and text[i] == "." and (is_id_first(text[i + 1]) or text[i + 1] == "«"):
                put("."); i += 1
                if text[i] == "«":
                    j = text.find("»", i + 1); k = text.find("\n", i + 1)
                    if j < 0 or (0 <= k < j):
                        find("a «name» part that does not end on its line")
                        j = (k - 1) if k >= 0 else n - 1
                    put(text[i:j + 1]); i = j + 1
                else:
                    j = i + 1
                    while j < n and is_id_rest(text[j]): j += 1
                    put(text[i:j]); i = j
            continue
        if c == "r" and text[i + 1:i + 2] in ('"', "#"):
            starts("a raw string")
            j = i + 1
            while j < n and text[j] == "#": j += 1
            if j < n and text[j] == '"':
                close = '"' + "#" * (j - i - 1)
                e = text.find(close, j + 1)
                k = text.find("\n", j + 1)
                if e < 0 or (0 <= k < e):
                    find("a raw string that does not end on its line")
                    k = n if k < 0 else k
                    put(text[i:k]); i = k; continue
                s = text[i:e + len(close)]
                if "{" in s:
                    find("a string with a `{` (an interpolated string holds code the lint cannot read: build the text outside the string)")
                put(s); i = e + len(close); continue
            find("`r#` with no raw string after it")
            put(text[i:j]); i = j; continue
        if is_id_first(c):
            j = i + 1
            while j < n and is_id_rest(text[j]): j += 1
            if text[i:j] in _DECL_KEYWORDS and (i == 0 or text[i - 1] != "."):
                w = _decl_name(text, j)
                if w: find(f"after `{text[i:j]}`: {w}")
            put(text[i:j]); i = j; continue
        if _ascii_digit(c):
            j = i + 1
            if c == "0" and text[j:j + 1] in ("x", "X", "b", "B", "o", "O"):
                digits = {"x": _HEX, "b": set("01"), "o": set("01234567")}[text[j].lower()]
                j += 1
                while j < n and (text[j] in digits or text[j] == "_"): j += 1
            else:
                while j < n and (_ascii_digit(text[j]) or text[j] == "_"): j += 1
                if j + 1 < n and text[j] == "." and _ascii_digit(text[j + 1]):
                    j += 1
                    while j < n and (_ascii_digit(text[j]) or text[j] == "_"): j += 1
                if j < n and text[j] in "eE":
                    k = j + 1
                    if k < n and text[k] in "+-": k += 1
                    if k < n and _ascii_digit(text[k]):
                        j = k
                        while j < n and (_ascii_digit(text[j]) or text[j] == "_"): j += 1
            put(text[i:j]); i = j; continue
        if c == "'":
            starts("a character literal")
            j = i + 1
            if j < n and text[j] == "'":
                find("`''` (no character literal Lean reads)")
                put(text[i:j + 1]); i = j + 1; continue
            if j < n and text[j] == "\\":
                e = _escape(text, j + 1, n)
                j = j + 1 + e if e else -1
            elif j < n and text[j] != "\n":
                j += 1
            else:
                j = -1
            if j > 0 and j < n and text[j] == "'":
                put(text[i:j + 1]); i = j + 1; continue
            find("a character literal that cannot be read")
            put(c); i += 1; continue
        if c == "#" and i + 1 < n and (_ascii_alpha(text[i + 1]) or text[i + 1] == "_"):
            # a hash token (`#check`, `#print`, `#guard_expr`): Lean ends it after its letters (no name starts at `#`),
            # so a `'` or `r#"` right after it starts a character or a raw string in Lean
            h0 = i; j = i + 1
            while j < n and (_ascii_alpha(text[j]) or _ascii_digit(text[j]) or text[j] == "_"): j += 1
            put(text[i:j]); i = j
            if i < n and text[i] not in " \n[":
                find(f"the hash token `{text[h0:i]}` followed by `{text[i]}` (Lean ends the token there: put a space after it)")
            continue
        if ord(c) > 0x7f and unicodedata.category(c)[0] in "ZC":
            find(f"a Unicode separator or format character U+{ord(c):04X} outside a string (Lean reads no such whitespace)")
        put(c); i += 1
    return "".join(buf).split("\n"), bad


# Imports: an allow list. Init and Std (the toolchain's library without the compiler's own modules) and the modules of
# the project's own libraries (their names and roots in lakefile.toml); every other import (Lean, Lake, `«Lean»`, a
# module of another package) is a finding. The header is read from the masked text, so a comment or a line end inside
# it changes nothing, and `«»` is removed from names before they are compared.
_IMPORT_BASE = {"Init", "Std"}
_HEADER_TOKEN = None


_RESERVED_ROOTS = {"Init", "Std", "Lean", "Lake"}


def lib_roots(lib):
    """The first name parts of a [[lean_lib]]'s modules: its roots when it has them (else its name), and its globs."""
    names = list(lib.get("roots") or [lib.get("name")]) + list(lib.get("globs") or [])
    return {x.replace("«", "").replace("»", "").split(".")[0] for x in names if isinstance(x, str) and x}


def lake_roots(path):
    """The first name parts of the project's own modules (lib_roots of each [[lean_lib]] of lakefile.toml), without
    Init, Std, Lean and Lake: a library named or rooted there widens nothing (spec_lint refuses it)."""
    import tomllib
    try:
        with open(path, "rb") as fh: data = tomllib.load(fh)
    except (OSError, ValueError):
        return set()
    out = set()
    for lib in data.get("lean_lib", []) if isinstance(data.get("lean_lib"), list) else []:
        if isinstance(lib, dict): out |= lib_roots(lib)
    return out - _RESERVED_ROOTS


def import_findings(text, roots):
    """(line, what) for each header import outside Init, Std and roots."""
    import re
    global _HEADER_TOKEN
    if _HEADER_TOKEN is None: _HEADER_TOKEN = re.compile(r"(?:«[^»\n]*»|[^\s«])+")
    lines, _ = mask(text)
    m = "\n".join(lines)
    toks = [(t.group(0), m.count("\n", 0, t.start()) + 1) for t in _HEADER_TOKEN.finditer(m)]
    out, k = [], 0
    while k < len(toks) and toks[k][0] in ("module", "prelude"): k += 1
    while k < len(toks):
        j = k
        while j < len(toks) and toks[j][0] in ("public", "meta", "private"): j += 1
        if j >= len(toks) or toks[j][0] != "import": break
        j += 1
        if j < len(toks) and toks[j][0] == "all": j += 1
        if j >= len(toks): out.append((toks[j - 1][1], "an import with no module name")); break
        name, line = toks[j][0].replace("«", "").replace("»", ""), toks[j][1]
        if name.split(".")[0] not in _IMPORT_BASE | roots:
            own = ", ".join(sorted(roots)) or "none"
            out.append((line, f"import {name} (allowed: Init, Std and this project's own modules: {own})"))
        k = j + 1
    return out


def main():
    args = sys.argv[1:]
    findings = bool(args) and args[0] == "--findings"
    if findings: args = args[1:]
    roots = None
    if findings and len(args) >= 2 and args[0] == "--roots":
        roots = set() if args[1] == "-" else lake_roots(args[1]); args = args[2:]
    if len(args) != 1:
        print("usage: lean_lex.py [--findings [--roots LAKEFILE|-]] FILE", file=sys.stderr); return 2
    try:
        text = open(args[0], "rb").read().decode("utf-8")
    except (OSError, UnicodeDecodeError) as e:
        print(f"cannot be read as UTF-8 text ({type(e).__name__})", file=sys.stderr); return 2
    lines, bad = mask(text)
    if roots is not None: bad = bad + import_findings(text, roots)
    if findings:
        for no, what in sorted(bad): print(f"{no}: {what}")
    else:
        sys.stdout.write("\n".join(lines))
    return 0


if __name__ == "__main__":
    sys.exit(main())
