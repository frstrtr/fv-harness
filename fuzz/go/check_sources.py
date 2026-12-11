#!/usr/bin/python3 -I
"""check_sources.py IMPL_DIR -- what --lang go refuses in a Go implementation directory (vendor/ included), before
any build. A first pass: the Go parser's preamble reading (fuzz/go/cgo_preamble.go) and the go command's own view
(go list) follow it in run_fuzz.sh. Each item is code the fuzz build would not instrument, or would build
differently from production:

  - C, C++, Objective-C, Fortran, SWIG and assembly sources and headers, and prebuilt .syso objects: cgo would compile or
    link them with no coverage, no comparison hooks and no sanitizer;
  - a cgo preamble (the // comment lines right before `import "C"`) holding anything but blank lines and
    `#include <name>` of a system header (a relative name: no leading /, no ..): C code there, a `#cgo` directive (flags,
    libraries, an include path outside the directory), a quoted include or an absolute or ../ include would bring in
    code the build does not instrument;
  - an `#include <name>` whose name is also a file in the including file's directory: the include resolves to that
    file (the package directory is searched before the system directories), and its C code would be compiled into
    the archive uninstrumented, whatever its suffix;
  - a block comment (/* ... */) anywhere in the comment group before `import "C"` (right above the // lines, on the
    import's own line above, or inside a // line): cgo reads the whole adjacent group as the preamble;
  - any import of "C" other than the exact line `import "C"`: a trailing comment or semicolon, `import` and "C" on
    different lines, a grouped or one-line parenthesised import, a named import, an import path written with escapes.
    Imports are read as Go tokens (comments and string literals skipped as the Go scanner skips them), so a `)` or
    "C" inside a comment neither ends nor enters a group: cgo would take such an import's preamble from a place this
    check does not read;
  - a build constraint naming `libfuzzer`: the fuzz build sets that tag, production does not, so such a file makes the
    fuzzed code differ from the shipped code.

Prints one line per refused item (path relative to IMPL_DIR: reason) and exits 1 if there is any. With none, prints
"cgo: PATH" for every file whose canonical `import "C"` and preamble it checked (run_fuzz.sh requires every cgo file
the go command reports to be one of them) and exits 0. Exit 2 on a usage error. Read-only.
"""
import os, re, sys

REFUSED_EXT = {".c", ".cc", ".cpp", ".cxx", ".c++", ".h", ".hh", ".hpp", ".hxx", ".h++", ".m", ".mm",
               ".s", ".S", ".sx", ".syso", ".f", ".F", ".for", ".f90", ".swig", ".swigcxx"}
CONSTRAINT = re.compile(r"^\s*//(go:build\s|\s*\+build\s)(.*)$")
LIBFUZZER = re.compile(r"(?<![A-Za-z0-9_.])libfuzzer(?![A-Za-z0-9_.])")
ALLOWED_PREAMBLE = re.compile(r"^\s*(#include\s*<([A-Za-z0-9_][A-Za-z0-9_.+-]*(/[A-Za-z0-9_][A-Za-z0-9_.+-]*)*)>\s*)?$")


class TokenError(Exception):
    pass


def tokens(src):
    """Go tokens of src as (kind, text, line), line counted from 0: kind "ident" (identifiers, keywords and numbers),
    "string" (an interpreted or raw string literal, text with its quotes), or the punctuation character itself.
    Comments, rune literals and white space are skipped. Raises TokenError on an unterminated comment or literal,
    only when the reader gets that far."""
    i, n, line = 0, len(src), 0
    while i < n:
        c = src[i]
        if c == "\n":
            line += 1; i += 1
        elif c.isspace():
            i += 1
        elif src.startswith("//", i):
            j = src.find("\n", i)
            i = n if j < 0 else j
        elif src.startswith("/*", i):
            j = src.find("*/", i + 2)
            if j < 0:
                raise TokenError(f"line {line + 1}: an unterminated block comment")
            line += src.count("\n", i, j); i = j + 2
        elif c == "`":
            j = src.find("`", i + 1)
            if j < 0:
                raise TokenError(f"line {line + 1}: an unterminated raw string")
            yield ("string", src[i:j + 1], line)
            line += src.count("\n", i, j); i = j + 1
        elif c in "\"'":
            j = i + 1
            while j < n and src[j] != c:
                if src[j] == "\n":
                    break
                j += 2 if src[j] == "\\" else 1
            if j >= n or src[j] != c:
                raise TokenError(f"line {line + 1}: an unterminated literal")
            if c == '"':
                yield ("string", src[i:j + 1], line)
            i = j + 1
        elif c.isalnum() or c == "_":
            j = i
            while j < n and (src[j].isalnum() or src[j] == "_"):
                j += 1
            yield ("ident", src[i:j], line); i = j
        else:
            yield (c, c, line); i += 1


def imports(src):
    """The import specs of a Go file, read as cgo's parser reads them: a list of (path_literal, keyword_line,
    literal_line, grouped) for the import declarations after the package clause. Reading stops at the first token
    that is neither an import declaration nor a semicolon (the parser's imports-only mode stops there too)."""
    out = []
    ts = tokens(src.lstrip("﻿"))
    t = next(ts, None)
    if t is None or t[1] != "package":
        return out
    next(ts, None)  # the package name
    for t in ts:
        if t[0] == ";":
            continue
        if t != ("ident", "import", t[2]):
            break
        kw = t[2]
        t = next(ts, None)
        if t is not None and t[0] == "(":
            for u in ts:
                if u[0] == ")":
                    break
                if u[0] == "string":
                    out.append((u[1], kw, u[2], True))
            continue
        if t is not None and t[0] in ("ident", "."):  # a named, dot or blank import
            t = next(ts, None)
        if t is not None and t[0] == "string":
            out.append((t[1], kw, t[2], False))
    return out


def preamble(lines, i):
    """The preamble cgo would read for an import on line i, as text without the markers: the // comment lines right
    before it. None when the comment group holds a block comment anywhere (refused): a non-blank line right above the
    // lines that holds /* or */, or a // line that does (cgo's preamble is the whole adjacent comment group, // and
    /* */ mixed, so a block comment above or inside it would be read as C)."""
    j = i - 1
    out = []
    while j >= 0 and lines[j].lstrip().startswith("//"):
        if "/*" in lines[j] or "*/" in lines[j]:
            return None
        out.insert(0, lines[j].lstrip()[2:])
        j -= 1
    if j >= 0 and lines[j].strip() and ("/*" in lines[j] or "*/" in lines[j]):
        return None
    return out


def check(root):
    bad, cgo = [], []
    for d, dirs, files in os.walk(root):
        dirs.sort()
        for f in sorted(files):
            p = os.path.join(d, f); rel = os.path.relpath(p, root)
            ext = os.path.splitext(f)[1]
            if ext in REFUSED_EXT:
                bad.append(f"{rel}: a {ext} file (the go command would build or link it uninstrumented)")
                continue
            if ext != ".go":
                continue
            try:
                src = open(p, encoding="utf-8", errors="replace").read()
            except OSError as e:
                bad.append(f"{rel}: unreadable ({e})"); continue
            lines = src.split("\n")
            for n, l in enumerate(lines):
                m = CONSTRAINT.match(l)
                if m and LIBFUZZER.search(m.group(2)):
                    bad.append(f"{rel}:{n + 1}: a build constraint naming libfuzzer ({l.strip()[:80]})")
            try:
                specs = imports(src)
            except TokenError as e:
                bad.append(f"{rel}: its imports cannot be read as Go tokens ({e})"); continue
            for lit, kw, ln, grouped in specs:
                if "\\" in lit:
                    bad.append(f"{rel}:{ln + 1}: an import path written with escapes ({lit[:80]})"); continue
                if lit[1:-1] != "C":
                    continue
                if grouped:
                    bad.append(f"{rel}:{ln + 1}: import \"C\" inside a grouped import"); continue
                if kw != ln or lines[ln].strip() != 'import "C"':
                    shown = lines[kw].strip() if kw == ln else f"{lines[kw].strip()} ... {lines[ln].strip()}"
                    bad.append(f"{rel}:{kw + 1}: an import of \"C\" that is not the exact line import \"C\" ({shown[:80]})")
                    continue
                pre = preamble(lines, ln)
                if pre is None:
                    bad.append(f"{rel}:{ln + 1}: a block-comment cgo preamble"); continue
                extra = [x.strip() for x in pre if not ALLOWED_PREAMBLE.match(x) or ".." in x]
                if extra:
                    bad.append(f"{rel}:{ln + 1}: a cgo preamble with more than system includes ({extra[0][:80]})"); continue
                shadow = [m.group(2) for m in map(ALLOWED_PREAMBLE.match, pre)
                          if m.group(2) and os.path.lexists(os.path.join(d, m.group(2)))]
                if shadow:
                    bad.append(f"{rel}:{ln + 1}: #include <{shadow[0][:60]}> resolves to a file in the package directory "
                               "(its C code would be compiled uninstrumented)"); continue
                cgo.append(rel)
    return bad, cgo


if __name__ == "__main__":
    if len(sys.argv) != 2 or not os.path.isdir(sys.argv[1]):
        print("usage: check_sources.py IMPL_DIR", file=sys.stderr); sys.exit(2)
    b, c = check(sys.argv[1])
    for x in b:
        print(x)
    if b:
        sys.exit(1)
    for x in c:
        print(f"cgo: {x}")
