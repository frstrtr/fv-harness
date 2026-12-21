#!/usr/bin/python3 -I
"""check_fuzz_only.py [--exclude DIR]... [--vendored FILE]... [--read-set FILE --if-read DIR... --not-read-out FILE] DIR...
    -- refuses code that exists only in the fuzz build.

The fuzz build sets names that a production build does not. Code under such a name is fuzzed and never shipped, or
shipped and never fuzzed, so the campaign would say nothing about it. run_fuzz.sh runs this before any build of the
cpp, go, rust and evm lanes, over the fuzz directory (binding and build files) and the Rust implementation; and for C and
C++ once more after the build, over the implementation, judged by what the build read (below). Go implementations have a
check of their own (fuzz/go/check_sources.py).

What the C and C++ build read (--read-set FILE, written by check_expansion.py): every file that the harness's own
preprocessing of the kept compile commands read (clang -E -MD, outside the project's build code), and every file CMake read
while it configured. A finding in a file under an --if-read DIR that is not in the set is not refused: it is written to
--not-read-out ("not compiled"), for the record. An implementation directory may hold a whole source tree, of which the
build compiles a part. The set says when every file counts as read instead (an object or archive in the link that no kept
compile command made; no dependency file of the link; no CMake list): then nothing is left out.

Refused, outside comments:
  C, C++, CMake  __has_feature / __has_extension of a sanitizer, or such a feature's name alone (address_sanitizer, ...,
                 also spelled __address_sanitizer__);
                 __SANITIZE_*; FUZZING_BUILD_MODE_*; the harness's own FV_CLASSIFY_BUILD, FV_CLASSES_HEADER and
                 DIFF_ORACLE_BINDING;
  Rust, TOML     fuzzing, sanitize, debug_assertions, overflow_checks, ub_checks and fv_classify in a cfg, cfg! or
  (and cargo's   cfg_attr condition, in --cfg and in cargo's rustc-cfg=; CARGO_CFG_ of one of them; RUSTFLAGS. In another
  .cargo/config) text file only the cfg conditions: the build does not take its flags from such a file.
                 debug_assert! stays allowed. One exception: the declaration rustc-check-cfg=cfg(fv_classify).
Refused too, because the compiler and this check would read the file differently:
  C, C++         a <...> header name that holds /*, //, a quote or a backslash; the trigraph ??/ (a backslash in C++14);
                 a GNU line marker (# 1 "file"), which could hide code from check_expansion.py (#line stays allowed);
  any file       the name of a corpus file that this check skips: code has no reason to include a corpus input.

Every source is read (C, C++, Rust, TOML, CMake files), except: files under --exclude (the corpus) named by the SHA-1 of
their content, the rule of scripts/source_digests.py; the harness files check_vendored.sh matched (--vendored, each by its
path). Any other file (documents, CI files, Makefiles, anything under a .git directory) is read only when a file read names
it. With --read-set, the sources of the kept compile commands are read by the C rules as well, whatever their suffix. Comments are skipped by the rules of the language that a file's suffix names.
A file that a C or Rust file names is read by that language's rules as well. In any other file a comment counts as text.
C and C++ are searched a second time with their comments: a name after #, %: or ??= on the same line is refused there too, so
a comment may name address_sanitizer but not quote the whole directive.

This is a check of words. It does not see a name made by token pasting or passed through a macro argument (check_expansion.py
does in C and C++, and in Rust except debug_assertions), a name of the project's own that its build files define, or a test at run time (a sanitizer's
symbol, the program's name, an environment variable). It does not read files outside the DIRs: dependency crates, headers vendored elsewhere.

Prints one line per finding (path:line: name: why) and exits 1 if there is any, 0 if none, 2 on a usage error or a file
that cannot be read. Read-only.
"""
import argparse
import hashlib
import importlib.util
import json
import os
import re
import sys

sys.dont_write_bytecode = True   # no __pycache__ in the harness (control c173)
_spec = importlib.util.spec_from_file_location(
    "source_digests", os.path.join(os.path.dirname(os.path.realpath(__file__)), "../scripts/source_digests.py"))
srcd = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(srcd)

C_EXT = {".c", ".cc", ".cpp", ".cxx", ".c++", ".h", ".hh", ".hpp", ".hxx", ".h++", ".inl", ".ipp", ".tpp", ".inc"}
DOC_EXT = {".md", ".rst", ".adoc"}
# __has_feature takes each name with or without double underscores around it (__address_sanitizer__).
SANITIZER = r"(?:__)?(?:address|hwaddress|kernel_address|undefined_behavior|coverage|memory|thread|leak|dataflow)_sanitizer(?:__)?"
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
# Where the compiler reads <...> as one header name: after these words, and after ( since a macro can stand for the word.
HEADER_WORDS = {"include", "include_next", "import", "embed", "__has_include", "__has_include_next", "__has_embed"}
HEADER_NAME, TRIGRAPH = "a <...> name with a comment mark, a quote or a backslash", "??/"
LINE_MARKER, MARKS = 'a line marker (# 1 "file")', re.compile(r'\s*(?:#|%:|\?\?=)\s*[0-9]+\s*"')
BREAK = r"[\s\"'<>()/\\,;:=]+"   # what a file name in a text is cut out by
HEX40 = re.compile(r"(?<![0-9a-f])[0-9a-f]{40}(?![0-9a-f])")


def blank(text):
    """text with everything but its line ends replaced by spaces, so positions keep their line."""
    return re.sub(r"[^\n]", " ", text)


def marked(s):
    """s with each line splice (backslash, newline), which the compiler removes first, replaced by a mark. A carriage
    return alone ends a line for clang."""
    return re.sub(r"\\[ \t\f\v]*\n", "\0", s.replace("\0", " ").replace("\r", "\n"))


def c_code(s):
    """(C or C++ source without its comments and line splices, with every line kept; what it refuses to read: [(line, name)])"""
    s = marked(s)
    tok = re.compile(r'(?P<raw>(?:u8|[uUL])?R"(?P<d>[^()\\\s"]{0,16})\(.*?\)(?P=d)")'
                     r"|(?P<num>\.?[0-9](?:[eEpP][+-]|'[0-9A-Za-z_]|[0-9A-Za-z_.])*)"
                     r"|(?P<id>[A-Za-z_\0][A-Za-z0-9_\0]*)"
                     r'|(?P<str>"(?:\\.|[^"\\\n])*"?|' r"'(?:\\.|[^'\\\n])*'?)"
                     r"|(?P<line>/\0*/[^\n]*)|(?P<block>/\0*\*.*?(?:\*\0*/|\Z))|(?P<header><[^>\n]*>?)|(?P<other>[^\s\0])", re.S)
    out, odd, at, prev = [], [], 0, ""
    i = 0
    while m := tok.search(s, i):
        t, i = m.group(0), m.end()
        out.append(s[at:m.start()])
        if m.group("line") or m.group("block"):
            out.append(keep(t))
        elif m.group("header") and not (prev in HEADER_WORDS or prev == "("):
            i = m.start() + 1; out.append("<"); prev = "<"   # an operator: what follows is read as usual
        else:
            if m.group("header") and re.search(r"/\*|//|[\"'\\]", t.replace("\0", "")):
                odd.append((1 + s.count("\n", 0, m.start()) + s.count("\0", 0, m.start()), HEADER_NAME))
            out.append(t); prev = t.replace("\0", "") or prev   # a splice alone is no token
        at = i
    out.append(s[at:])
    odd += [(1 + s.count("\n", 0, x.start()) + s.count("\0", 0, x.start()), TRIGRAPH) for x in re.finditer(r"\?\0*\?\0*/", s)]
    return splices("".join(out)), odd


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
    if name in (HEADER_NAME, TRIGRAPH):
        return "the compiler and this check can read what follows differently"
    if name == LINE_MARKER:
        return "it can name another file as the source of the code that follows"
    if name.startswith("corpus file "):
        return "the check does not read corpus inputs, and code has no reason to name one"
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


def quoted(s):
    """The second pass over C and C++, comments included: a name after a directive mark (#, %: or ??=) on one line. The first
    pass could take code for a comment; this one cannot, so a comment that quotes a whole directive is refused as well."""
    return [(n, m.group(1)) for n, x in lines(marked(s)) if (d := re.search(r"#|%:|\?\?=", x)) for m in C_NAME.finditer(x, d.end())]


def find_rust(s, flags=True):
    """flags: also the compiler's flags (RUSTFLAGS, --cfg, rustc-cfg=, CARGO_CFG_), which only Rust sources, TOML files and
    cargo's configuration pass to the build; another text file that names them is not read by the build."""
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
    if flags:
        out += [(m.start(), next(g for g in m.groups() if g)) for m in RS_ELSEWHERE.finditer(s)]
    return out


def language(path):
    base, ext = os.path.basename(path), os.path.splitext(path)[1].lower()
    cargo = os.path.basename(os.path.dirname(path)) == ".cargo" and base in ("config", "config.toml")
    return "c" if ext in C_EXT else "rust" if ext == ".rs" else "toml" if ext == ".toml" or cargo \
        else "cmake" if base == "CMakeLists.txt" or ext == ".cmake" else "text"


def check(s, lang):
    """[(line, name)] of the text s read by the rules of lang."""
    odd = []
    if lang in ("c", "asm"):   # asm: a source assembled without preprocessing, whose line markers are comments
        code, odd = c_code(s); hits = find_c(code); odd += quoted(s)
        if lang == "c":
            odd += [(n, LINE_MARKER) for n, x in [*enumerate(code.split("\n"), 1), *lines(marked(s))] if MARKS.match(x)]
    elif lang == "rust":
        code = rust_code(s); hits = find_rust(code)
    elif lang == "cmake":
        code = cmake_code(s); hits = find_c(code)
    elif lang == "toml":
        code = toml_code(s); hits = find_rust(code)
    else:
        code = splices(marked(s)); hits = find_c(code) + find_rust(code, flags=False)
    return odd + [(code.count("\n", 0, i) + 1, name) for i, name in hits]


def lines(flat):
    """(line number, line) of a text whose splices are marks: the pieces of one logical line are joined."""
    n = 1
    for x in flat.split("\n"):
        yield n, x.replace("\0", "")
        n += 1 + x.count("\0")


def read(path):
    with open(path, encoding="utf-8", errors="replace", newline="") as fh:
        return fh.read().replace("\r\n", "\n")


def read_set(path):
    """The read set that check_expansion.py wrote (--read-out): the real paths (or None, and the reason every file counts),
    the sources of the kept compile commands, which are judged by the C rules whatever their suffix, and those of them that
    are assembled without preprocessing (their words are judged, not their line markers: the assembler reads them as comments),
    unless a C or C++ unit's preprocessing read them; every file that such preprocessing read is judged by the C rules."""
    try:
        with open(path, encoding="utf-8") as f:
            r = json.load(f)
        c, s = set(r["sources"]) | set(r["preprocessed"]), set(r["assembled"]) - set(r["preprocessed"])
        return ((None, r["every_file_read"]) if r["every_file_read"] else (set(r["read"]), "")) + (c, s)
    except (OSError, ValueError, KeyError, TypeError) as e:
        return None, f"the read set cannot be read ({e})", set(), set()


def main():
    ap = argparse.ArgumentParser(description="refuses code that exists only in the fuzz build")
    ap.add_argument("--exclude", action="append", default=[])
    ap.add_argument("--vendored", action="append", default=[])
    ap.add_argument("--read-set")
    ap.add_argument("--if-read", action="append", default=[])
    ap.add_argument("--not-read-out")
    ap.add_argument("dirs", nargs="+")
    a = ap.parse_args()
    built, why_all, as_c, asm = read_set(a.read_set) if a.read_set else (None, "", set(), set())
    if_read = {os.path.realpath(d) for d in a.if_read}
    ex, vendored = [os.path.realpath(e) for e in a.exclude], {os.path.realpath(v) for v in a.vendored}
    roots = {os.path.realpath(d) for d in a.dirs}
    bad, unread, files, docs, skipped = [], [], [], [], set()   # skipped: the SHA-1 in each name
    git = []   # files under a directory named .git (and .git files): read only when a file read names them
    for root in a.dirs:
        if not os.path.isdir(root):
            print(f"{root}: not a directory", file=sys.stderr); return 2
        root = os.path.realpath(root)
        for cur, dirs, names in os.walk(root, onerror=lambda e: unread.append(f"{e.filename}: {e.strerror}")):
            # A DIR inside another one is read once, as itself.
            dirs[:] = sorted(d for d in dirs if os.path.join(cur, d) not in roots)
            corpus = any(cur == e or cur.startswith(e + os.sep) for e in ex)
            in_git = ".git" in os.path.relpath(cur, root).split(os.sep)
            for f in sorted(names):
                p = os.path.join(cur, f)
                if p in vendored:
                    continue
                if in_git or f == ".git":
                    git.append((root, p)); continue
                if corpus and re.search(r"(?:^|-)[0-9a-f]{40}$", f) and srcd.content_named(f, srcd.file_sha1(p) or ""):
                    skipped.add(f[-40:]); continue
                (docs if os.path.splitext(f)[1].lower() in DOC_EXT else files).append((root, p))
    # Sources first; any other text file (CI files, Makefiles, notes) only when a file read names it.
    todo, done, found, named = [(r, p, language(p)) for r, p in files if language(p) != "text"], set(), set(), {}   # named: {base name: the files}
    todo += [(r, p, "asm" if p in asm else "c") for r, p in files + docs + git if p in as_c]   # a kept compile command's source
    unread_by_build = set()   # where: files under an --if-read DIR that the build did not read
    for r, p in files + docs + git:
        named.setdefault(os.path.basename(p), []).append((r, p))
    # A file under .git is followed only when the naming line spells a path through .git to it (an #include, include!,
    # #[path] and the like), never on a bare word: every repository has HEAD, config, refs/heads/<branch> and logs.
    through = {}
    for r, p in git:
        parts = os.path.relpath(p, r).split(os.sep); k = len(parts) - 1 - parts[::-1].index(".git") if ".git" in parts else 0
        through[p] = "/".join([".git", *parts[k + 1:]]) if ".git" in parts else parts[-1]
    spaced = [b for b in named if re.search(BREAK, b)]
    while todo:
        root, p, lang = todo.pop(0)
        if (p, lang) in done:
            continue
        done.add((p, lang))
        try:
            s = read(p)
        except OSError as e:
            unread.append(f"{p}: {e.strerror}"); continue
        where = os.path.join(os.path.basename(root), os.path.relpath(p, root))
        if root in if_read and built is not None and p not in built:
            unread_by_build.add(where)
        found |= {(where, n, name) for n, name in check(s, lang)}
        # What the text names: an #include or include! can name any file, over line splices too (in Rust with the indentation
        # after them). Each splice becomes as many marks as it has line ends.
        flat = re.sub(r"\\[ \t\r\f\v]*\n\s*", lambda m: "\0" * m.group(0).count("\n"), s.replace("\0", " "))
        for n, x in lines(flat):
            found |= {(where, n, f"corpus file {h}") for h in HEX40.findall(x) if h in skipped}
            for b in (set(re.split(BREAK, x)) & named.keys()) | {b for b in spaced if b in x}:
                # read by its own rules, and by those of the language that names it (text is searched whole: nothing to add)
                todo += [(r, q, k) for r, q in named[b] if q not in through or through[q] in x
                         for k in {language(q), lang if lang in ("c", "rust") and language(q) != "text" else language(q)}]
    bad = [f"{w}:{n}: {name}: {why(name)}" for w, n, name in sorted(found) if w not in unread_by_build]
    if unread:
        print("cannot be read: " + "; ".join(unread[:3]), file=sys.stderr); return 2
    if a.not_read_out:
        with open(a.not_read_out, "w", encoding="utf-8") as f:
            if why_all:
                f.write(f"# every file counts as read: {why_all}\n")
            f.writelines(f"{w}:{n}: {name}\n" for w, n, name in sorted(found) if w in unread_by_build)
    print("\n".join(bad), end="\n" if bad else "")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
