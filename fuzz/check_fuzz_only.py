#!/usr/bin/python3 -I
"""check_fuzz_only.py [--exclude DIR]... [--vendored NAME]... DIR... -- refuses code that exists only in the fuzz build.

The fuzz build sets names that a production build does not. Code under such a name is fuzzed and never shipped, or
shipped and never fuzzed, so the campaign would say nothing about it. run_fuzz.sh runs this before any build of the
cpp, go, rust and evm lanes, over the implementation (cpp, rust) and the fuzz directory (binding and build files);
Go implementations have a check of their own (fuzz/go/check_sources.py).

Refused, outside comments:
  C, C++, CMake  __has_feature / __has_extension of a sanitizer, or such a feature's name alone (address_sanitizer, ...);
                 __SANITIZE_*; FUZZING_BUILD_MODE_*; the harness's own FV_CLASSIFY_BUILD, FV_CLASSES_HEADER and
                 DIFF_ORACLE_BINDING;
  Rust, TOML     fuzzing, sanitize, debug_assertions, overflow_checks, ub_checks and fv_classify in a cfg, cfg! or
                 cfg_attr condition, in --cfg and in cargo's rustc-cfg=; CARGO_CFG_ of one of them; RUSTFLAGS.
                 debug_assert! stays allowed. One exception: the declaration rustc-check-cfg=cfg(fv_classify).

Every file is read except: files under --exclude (the corpus) named by their SHA-1; the harness files check_vendored.sh
matched (--vendored, by name, directly in a DIR); and documents (.md, .rst, .adoc) that no file read names. Comments are skipped in files whose suffix names their
language; in any other file a comment counts as text.

This is a check of words. It does not see a name made by token pasting or passed through a macro argument, a name of
the project's own that its build files define, or a test at run time (a sanitizer's symbol, the program's name, an
environment variable). It does not read files outside the DIRs: dependency crates, headers vendored elsewhere.

Prints one line per finding (path:line: name: why) and exits 1 if there is any, 0 if none, 2 on a usage error or a file
that cannot be read. Read-only.
"""
import argparse
import os
import re
import sys

C_EXT = {".c", ".cc", ".cpp", ".cxx", ".c++", ".h", ".hh", ".hpp", ".hxx", ".h++", ".inl", ".ipp", ".tpp", ".inc"}
DOC_EXT = {".md", ".rst", ".adoc"}
SANITIZER = r"(?:address|hwaddress|kernel_address|undefined_behavior|coverage|memory|thread|leak|dataflow)_sanitizer"
# A name in C, C++ or CMake: not part of a longer name, but directly after CMake's -D too.
C_NAME = re.compile(r"(?:(?<![A-Za-z0-9_])|(?<=-D))(FUZZING_BUILD_MODE_\w*|__SANITIZE_\w+|" + SANITIZER
                    + r"|FV_CLASSIFY_BUILD|FV_CLASSES_HEADER|DIFF_ORACLE_BINDING)(?![A-Za-z0-9_])")
RS_NAMES = r"(?:fuzzing|sanitize|debug_assertions|overflow_checks|ub_checks|fv_classify)"
RS_CFG = re.compile(r"(?<![A-Za-z0-9_])cfg(?:_attr)?\s*!?\s*([(\[{])")
RS_IN_CFG = re.compile(r"(?<![A-Za-z0-9_])(" + RS_NAMES + r")(?![A-Za-z0-9_])")
RS_ELSEWHERE = re.compile(r"(?:--cfg[\s=\"',]+|rustc-cfg=)(?:r#)?(" + RS_NAMES + r")(?![A-Za-z0-9_])"
                          r"|(CARGO_CFG_" + RS_NAMES[3:-1].upper().replace("|", "|CARGO_CFG_") + r")(?![A-Za-z0-9_])"
                          r"|(?<![A-Za-z0-9])((?:CARGO_|CARGO_ENCODED_|CARGO_BUILD_)?RUSTFLAGS)(?![A-Za-z0-9_])")
DECLARED = "rustc-check-cfg=cfg(fv_classify)"
CLOSER = {"(": ")", "[": "]", "{": "}"}


def blank(text):
    """text with everything but its line ends replaced by spaces, so positions keep their line."""
    return re.sub(r"[^\n]", " ", text)


def c_code(s):
    """C or C++ source without its comments. Line splices (backslash, newline) are removed first, as the compiler does;
    each is replaced by a mark that keeps the line count."""
    s = re.sub(r"\\[ \t\r\f\v]*\n", "\0", s)
    tok = re.compile(r'(?P<raw>(?:u8|[uUL])?R"(?P<d>[^()\\\s"]{0,16})\(.*?\)(?P=d)")'
                     r"|(?P<num>\.?[0-9](?:[eEpP][+-]|'[0-9A-Za-z_]|[0-9A-Za-z_.])*)"
                     r"|(?P<id>[A-Za-z_\0][A-Za-z0-9_\0]*)"
                     r'|(?P<str>"(?:\\.|[^"\\\n])*"?|' r"'(?:\\.|[^'\\\n])*'?)"
                     r"|(?P<line>/\0*/[^\n]*)|(?P<block>/\0*\*.*?(?:\*\0*/|\Z))", re.S)
    return splices(tok.sub(lambda m: keep(m.group(0)) if m.group("line") or m.group("block") else m.group(0), s))


def keep(comment):
    return re.sub(r"[^\n\0]", " ", comment)


def splices(s):
    """Takes the splice marks out; each line end they stood for goes to the end of its line, so that a name split over two
    lines is whole and later lines keep their numbers."""
    return "\n".join(x.replace("\0", "") + "\n" * x.count("\0") for x in s.split("\n"))


def rust_code(s):
    """Rust source without its comments (block comments nest). Strings stay: a build script sets names in strings."""
    out, i, n = [], 0, len(s)
    raw = re.compile(r'(?:br|cr|r)(#*)"')
    word = re.compile(r"[^\W\d]\w*")
    while i < n:
        if s.startswith("//", i):
            j = s.find("\n", i); j = n if j < 0 else j
            out.append(blank(s[i:j])); i = j
        elif s.startswith("/*", i):
            depth, j = 1, i + 2
            while j < n and depth:
                if s.startswith("/*", j):
                    depth += 1; j += 2
                elif s.startswith("*/", j):
                    depth -= 1; j += 2
                else:
                    j += 1
            out.append(blank(s[i:j])); i = j
        elif m := raw.match(s, i):
            j = s.find('"' + m.group(1), m.end()); j = n if j < 0 else j + 1 + len(m.group(1))
            out.append(s[i:j]); i = j
        elif m := word.match(s, i):
            out.append(m.group(0)); i = m.end()
        elif s[i] == '"':
            j = i + 1
            while j < n and s[j] != '"':
                j += 2 if s[j] == "\\" else 1
            out.append(s[i:j + 1]); i = j + 1
        elif s[i] == "'":   # a character literal, or a lifetime
            if s.startswith("\\", i + 1):
                j = s.find("'", i + 3); j = n if j < 0 else j + 1
            else:
                j = i + 3 if s[i + 2:i + 3] == "'" else i + 1
            out.append(s[i:j]); i = j
        else:
            out.append(s[i]); i += 1
    return "".join(out)


def cmake_code(s):
    """A CMake file without its comments: # to the line's end, #[[ ]]; quoted and bracket arguments stay."""
    tok = re.compile(r'(?P<str>"(?:\\.|[^"\\])*"?)|(?P<bc>\#\[(?P<a>=*)\[.*?(?:\](?P=a)\]|\Z))|(?P<br>\[(?P<b>=*)\[.*?\](?P=b)\])'
                     r"|(?P<esc>\\.)|(?P<line>\#[^\n]*)", re.S)
    return tok.sub(lambda m: blank(m.group(0)) if m.group("bc") or m.group("line") else m.group(0), s)


def toml_code(s):
    tok = re.compile(r"(?P<str>'''.*?'''|\"\"\"(?:\\.|[^\\])*?\"\"\"|\"(?:\\.|[^\"\\\n])*\"|'[^'\n]*')|(?P<line>\#[^\n]*)", re.S)
    return tok.sub(lambda m: blank(m.group(0)) if m.group("line") else m.group(0), s)


def why(name):
    n = name.removeprefix("CARGO_CFG_").lower()
    if n in ("debug_assertions", "overflow_checks", "ub_checks"):
        return "the fuzz build has it on, a release build does not, so the two run different code"
    if name in ("FV_CLASSIFY_BUILD", "FV_CLASSES_HEADER") or n == "fv_classify":
        return "the harness sets it only in its classify build"
    if name == "DIFF_ORACLE_BINDING":
        return "only the harness's fuzz build sets it"
    if name.endswith("RUSTFLAGS"):
        return "the fuzz build's compiler flags differ from a release build's"
    if n == "fuzzing" or name.startswith("FUZZING_BUILD_MODE_"):
        return "it is set only for fuzzing"
    return "the fuzz build runs under sanitizers, a release build does not"


def find_c(s):
    return [(m.start(1), m.group(1)) for m in C_NAME.finditer(s)]


def find_rust(s):
    out = []
    for m in RS_CFG.finditer(s):
        if s[:m.end()].endswith(DECLARED[:-len("fv_classify)")]) and s.startswith("fv_classify)", m.end()):
            continue
        close, depth, j = CLOSER[m.group(1)], 1, m.end()
        while j < len(s) and depth:
            depth += (s[j] == m.group(1)) - (s[j] == close); j += 1
        group = s[m.end():j]
        if m.group(0).startswith("cfg_attr"):   # only the condition, up to the first comma at its level
            d = 0
            for k, c in enumerate(group):
                d += (c in "([{") - (c in ")]}")
                if c == "," and d == 0:
                    group = group[:k]; break
        out += [(m.end() + x.start(1), x.group(1)) for x in RS_IN_CFG.finditer(group)]
    out += [(m.start(), next(g for g in m.groups() if g)) for m in RS_ELSEWHERE.finditer(s)]
    return out


def check(path):
    with open(path, encoding="utf-8", errors="replace", newline="") as fh:
        s = fh.read().replace("\r\n", "\n")
    base, ext = os.path.basename(path), os.path.splitext(path)[1].lower()
    if ext in C_EXT:
        code = c_code(s); hits = find_c(code)
    elif ext == ".rs":
        code = rust_code(s); hits = find_rust(code)
    elif base == "CMakeLists.txt" or ext == ".cmake":
        code = cmake_code(s); hits = find_c(code)
    elif ext == ".toml":
        code = toml_code(s); hits = find_rust(code)
    else:
        code = s; hits = find_c(s) + find_rust(s)
    return s, sorted({(code.count("\n", 0, i) + 1, name) for i, name in hits})


def main():
    ap = argparse.ArgumentParser(description="refuses code that exists only in the fuzz build")
    ap.add_argument("--exclude", action="append", default=[])
    ap.add_argument("--vendored", action="append", default=[])
    ap.add_argument("dirs", nargs="+")
    a = ap.parse_args()
    ex = [os.path.realpath(e) for e in a.exclude]
    bad, unread, todo, docs = [], [], [], []
    for root in a.dirs:
        if not os.path.isdir(root):
            print(f"{root}: not a directory", file=sys.stderr); return 2
        root = os.path.realpath(root)
        for cur, dirs, names in os.walk(root, onerror=lambda e: unread.append(f"{e.filename}: {e.strerror}")):
            dirs.sort()
            corpus = any(cur == e or cur.startswith(e + os.sep) for e in ex)
            for f in sorted(names):
                if (cur == root and f in a.vendored) or (corpus and re.search(r"(?:^|-)[0-9a-f]{40}$", f)):
                    continue
                (docs if os.path.splitext(f)[1].lower() in DOC_EXT else todo).append((root, os.path.join(cur, f)))
    while todo:
        root, p = todo.pop(0)
        try:
            text, hits = check(p)
        except OSError as e:
            unread.append(f"{p}: {e.strerror}"); continue
        bad += [f"{os.path.join(os.path.basename(root), os.path.relpath(p, root))}:{n}: {name}: {why(name)}" for n, name in hits]
        named = [d for d in docs if os.path.basename(d[1]) in text]   # an #include or include! can name any file
        docs = [d for d in docs if d not in named]; todo += named
    if unread:
        print("cannot be read: " + "; ".join(unread[:3]), file=sys.stderr); return 2
    print("\n".join(bad), end="\n" if bad else "")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
