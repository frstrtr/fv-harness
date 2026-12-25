#!/usr/bin/python3 -I
"""check_expansion.py -- refuses project code that the fuzz build expands differently from a release build.

The second half of check_fuzz_only.py, which is a check of words and cannot see a name made by token pasting or passed to
cfg through a macro argument. Here the compiler expands each source twice: with the command of the configured fuzz build,
and with that command minus the sanitizers and the coverage (Rust: and the fuzzing cfgs). Any difference in the project's own
code is refused. run_fuzz.sh calls it in the build jail, before the campaign starts. Control c177.
In C and C++ the release side also goes without the harness's own -D names (DIFF_ORACLE_BINDING, FV_CLASSES_HEADER,
FV_CLASSIFY_BUILD; -D and -U, in both spellings). The template's unit (fuzz/diff_oracle_template.cpp, vendored or outside the
own directories) needs DIFF_ORACLE_BINDING to include the binding: there the release side names a header of the harness's own
(a shim) that undefines the name and includes the fuzz build's binding by the very same spelling (-iquote of the template's
directory: a quoted name is found where the template finds it). The binding, and every file it includes, has the same __FILE__
in both expansions and sees the name undefined, while any line that expands it, or tests whether it is defined, differs. Only __INCLUDE_LEVEL__ is
one deeper: code that tests the include depth would differ, a false refusal, never a hidden one. The labels-only classify
build is not expanded: a condition that a macro makes from FV_CLASSIFY_BUILD reaches only the labels, not the verdict.
C mode also writes the read set for check_fuzz_only.py (--read-out FILE): every kept command's source (also listed as
"sources", which are judged by the C rules whatever their suffix; a .s file is expanded when -x or --language names C or
C++, else only listed, and also as "assembled": its words are judged, not its line markers, unless a C or C++ unit's
preprocessing read it too), and every file that a C or C++ unit's preprocessing read ("preprocessed": judged by the C rules,
line markers included, whatever its suffix), every file that its own preprocessing read (clang -E -MD, in both expansions; wider than the build, for a
__has_include reads nothing), and every file CMake read while it configured (--cmake-list, a kept copy).
Every file counts as read instead ("every_file_read" names why) if the harness's own link of the fuzz target (link mode;
--link-deps, its dependency file) could not run (--link-why), or took an object, a member of an archive, or another input
under a directory the build could write (--writable), the build or an --own directory that no kept compile command made (a
source compiled by a custom command), other than the oracle's archive (--oracle-archive); or if CMake's list is missing.
Not seen: an object that a later build step overwrote after its kept command made it (its path counts as made).

  check_expansion.py c --commands compile_commands.json --own DIR... [--vendored FILE]...
      Every command whose object the build made, with clang -E. Compared: the lines of files under an --own directory, whatever
      name a #line directive gives them; not the --vendored harness files, which hold sanitizer tests by design.
      (check_fuzz_only.py refuses the GNU line markers that could hide code from this.)
      --ready-out FILE: the libraries and objects of the harness's own link that no kept command made (control c184).
  check_expansion.py link --link-txt FILE --link-dir DIR --out BIN --link-deps FILE
      Runs the one command of a kept link.txt in DIR, with the harness's own output and linker dependency file. Exit 3 and
      one line if it is not one plain command (every file then counts as read).
  check_expansion.py rustc --out DIR --own DIR... -- RUSTC ARGS...
      As cargo's RUSTC_WRAPPER: for a crate whose main source lies under an --own directory, rustc -Zunpretty=expanded, the whole
      crate; then, and for any other crate, the compiler as asked. DIR/compared names each crate, DIR/findings what differs.

Both expansions keep NDEBUG, the optimisation level, and Rust's debug assertions and overflow checks as the fuzz build sets
them, so debug_assert! and assert are no difference. cfg(debug_assertions) is refused by check_fuzz_only.py where it is
written out; made by a macro, neither check sees it. Not seen either: a test at run time, dependency crates, headers elsewhere.

Prints one line per finding and exits 1 if there is any, 0 if none, 2 if an expansion failed or nothing was compared.
"""
import argparse
import hashlib
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True   # no __pycache__ in the harness (control c173)
MARKER = re.compile(rb'# (\d+) "((?:[^"\\]|\\.)*)"((?: \d)*)')
FUZZ_CFG = ("fuzzing", "fuzzing_repro")
LIMIT = 600   # seconds for one expansion


class Failed(Exception):
    pass


def inside(path, dirs):
    return any(path == d or path.startswith(d + os.sep) for d in dirs)


def run(args, cwd=None):
    env = dict(os.environ, SOURCE_DATE_EPOCH="0")   # __DATE__ and __TIME__ are the same in both runs
    try:
        p = subprocess.run(args, cwd=cwd, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=LIMIT)
    except (OSError, subprocess.TimeoutExpired) as e:
        raise Failed(f"cannot expand: {e}") from None
    if p.returncode:
        err = [x for x in p.stderr.decode("utf-8", "replace").splitlines() if "error" in x] or ["no message"]
        raise Failed(f"cannot expand (exit {p.returncode}): {err[0][:300]}")
    return p.stdout


def differing(fuzz, release):
    """The stretch between the first and the last difference, of each list."""
    a = 0
    while a < min(len(fuzz), len(release)) and fuzz[a][1:] == release[a][1:]:
        a += 1
    z = 0
    while z < min(len(fuzz), len(release)) - a and fuzz[-1 - z][1:] == release[-1 - z][1:]:
        z += 1
    return fuzz[a:len(fuzz) - z], release[a:len(release) - z]


def report(fuzz, release):
    """The findings of two expansions: [(place, ..., text)], compared without the place."""
    f, r = differing(fuzz, release)
    return [f"{x[0][0]}: only in the {name} build: {x[0][-1].strip()[:160]}" + (f" (and {len(x) - 1} more line(s))" if len(x) > 1 else "")
            for x, name in ((f, "fuzz"), (r, "release")) if x]


# ---- C and C++

def plain(args):
    """The command without its output, its dependency files and a precompiled header (the header itself is included too)."""
    out, i = [], 0
    while i < len(args):
        a = args[i]
        if a in ("-o", "-MF", "-MT", "-MQ", "-MJ"):
            i += 2; continue
        if a == "-Xclang" and args[i + 1:i + 2] == ["-include-pch"]:
            i += 4; continue
        if a not in ("-c", "-MD", "-MMD", "-MP"):
            out.append(a)
        i += 1
    return out


HARNESS_NAMES = ("DIFF_ORACLE_BINDING", "FV_CLASSES_HEADER", "FV_CLASSIFY_BUILD")
SHIMMED = ("DIFF_ORACLE_BINDING", "FV_CLASSES_HEADER")
TEMPLATE = "diff_oracle_template.cpp"


def release_c(args, template, shims):
    """The release side of a C or C++ command: without sanitizers and coverage, and without the harness's own -D/-U names;
    in the template's unit (template: the template's directory, as the command spells it) each header name in SHIMMED names
    a shim, written into the directory shims, that undefines the name and then includes the header the fuzz build names."""
    out, i = [], 0
    while i < len(args):
        a, i = args[i], i + 1
        if a in ("-D", "-U") and i < len(args):
            flag, body, i = a, args[i], i + 1
        elif a[:2] in ("-D", "-U") and len(a) > 2:
            flag, body = a[:2], a[2:]
        else:
            out.append(a); continue
        name, value = body.split("=", 1) if "=" in body else (body, None)
        if name not in HARNESS_NAMES:
            out += [flag, body]
        elif template and flag == "-D" and name in SHIMMED and value is not None:
            if not re.fullmatch(r'"[^"\\\n]+"|<[^>\\\n]+>', value):
                raise Failed(f"{name} is not a header name: {value[:120]}")
            shim = os.path.join(shims, f"{name}.{len(os.listdir(shims))}.h")
            with open(shim, "w", encoding="utf-8") as f:   # the name undefined, as in a release build, before the include
                f.write(f"#undef {name}\n#include {value}\n")
            out += ["-D", f'{name}="{shim}"']
        elif template and name not in SHIMMED:
            out += [flag, body]
    if template:   # a quoted name is searched beside the template first: the shim's include searches there too
        out[1:1] = ["-iquote", template]
    return without_sanitizers(out)


def language_x(args):
    """The language that -x names last before the source (-x c, -xc, --language c, --language=c), or None."""
    x = None
    for i, a in enumerate(args):
        if a in ("-x", "--language") and i + 1 < len(args):
            x = args[i + 1]
        elif a.startswith("--language="):
            x = a[len("--language="):]
        elif a.startswith("-x") and len(a) > 2:
            x = a[2:]
    return x if x not in (None, "none", "assembler") else None


def without_sanitizers(args):
    out = [a for a in args if not re.match(r"-f(?:no-)?sanitize[=-]", a)]
    left = [a for a in out if "-fsanitize" in a]
    if left:
        raise Failed(f"a sanitizer option that cannot be taken out: {left[0]}")
    return out


def own_lines(text, cwd, main, own, vendored):
    """[(place, file, line)] of the project's own files in the output of clang -E. Which file a line is from follows the
    entering and leaving marks; a #line directive gives a mark without either and changes nothing."""
    def mine(name):
        p = os.path.realpath(os.path.join(cwd, name))
        return next((os.path.join(os.path.basename(d), os.path.relpath(p, d)) for d in own if inside(p, [d])), None) if p not in vendored else None
    stack, out, at = [mine(main)], [], 0
    for x in text.split(b"\n"):
        m = MARKER.fullmatch(x)
        if m:
            at, flags = int(m.group(1)), m.group(3).split()
            if b"1" in flags:
                name = re.sub(rb"\\([0-7]{3}|.)", lambda e: bytes([int(e.group(1), 8)]) if len(e.group(1)) == 3 else e.group(1), m.group(2))
                stack.append(mine(os.fsdecode(name)))
            elif b"2" in flags:
                stack.pop()
                if not stack:
                    raise Failed("the marks of the preprocessor's output do not match")
            continue
        if stack[-1] and x.strip():
            out.append((f"{stack[-1]}:{at}", stack[-1], x.rstrip().decode("utf-8", "replace")))
        at += 1
    return out


def make_words(text):
    """The words of a Makefile rule as clang and lld write them: a backslash before a line end joins the lines; a space in a
    word has a backslash before it, and each backslash that stood before the space is doubled; a # has one more backslash
    before it; any other backslash is itself; $$ is $."""
    words, cur, i, text = [], "", 0, text.replace("\\\r\n", " ").replace("\\\n", " ")
    while i < len(text):
        k = i
        while text[k:k + 1] == "\\":
            k += 1
        n, c = k - i, text[k:k + 1]
        if c == " " and n % 2:
            cur += "\\" * (n // 2) + " "; i = k + 1; continue
        if c == "#" and n:
            cur += "\\" * (n - 1) + "#"; i = k + 1; continue
        cur += "\\" * n
        if c == "$" and text[k + 1:k + 2] == "$":
            cur += "$"; i = k + 2; continue
        if not c or c in " \t\r\n":   # no other space: clang and lld write one of another kind as it is
            if cur:
                words.append(cur)
            cur = ""
        else:
            cur += c
        i = k + 1
    return words + ([cur] if cur else [])


LISTED = set()   # what the lists of clang and lld named, as they wrote it and with links resolved


def listed_paths(words, cwd):
    out = {os.path.join(cwd, w) for w in words}
    LISTED.update(os.path.normpath(p) for p in out)
    out = {os.path.realpath(p) for p in out}
    LISTED.update(out)
    return out


def depfile_paths(path, cwd):
    with open(path, encoding="utf-8", errors="surrogateescape") as f:
        return depfile_files(f.read(), cwd)


def depfile_files(text, cwd):
    """The files that clang's Makefile rule names. clang and lld write a backslash in a path as "/": such a list names another
    file, or none."""
    out = listed_paths([w for w in make_words(text) if not w.endswith(":")], cwd)
    for p in sorted(out):
        if not os.path.exists(p):
            raise Failed(f"clang lists {p}, which is not there (a backslash in the path? clang writes it as /)")
    return out


def no_backslash(dirs):
    """No file of the project with a backslash in its path is in the lists of clang and lld that were read: they write it as "/",
    so they name another file, or none. A file in no list (a systemd unit, dev-disk-by\\x2dlabel.mount) was not read by either."""
    def read(p):
        p = os.path.normpath(p.replace("\\", "/"))
        return p in LISTED or any(x.startswith(p + "/") for x in LISTED)
    for top in {t for d in dirs for t in (os.path.abspath(d), os.path.realpath(d))}:
        for d, ds, fs in os.walk(top):
            for p in [os.path.join(d, x) for x in ds + fs if "\\" in x] + ([top] if d == top and "\\" in top else []):
                if read(p):
                    raise Failed(f"{p}: a name with a backslash, which the lists of the compiler and the linker write as /; they name it: rename it")


def link_paths(path, cwd):
    """The inputs in a linker's --dependency-file, one a line: first the rule's, each with two spaces before it (GNU ld) or
    one (lld) and " \\" behind all but the last, then each again as "PATH:". GNU ld writes a path as it is, lld as clang does (make_words);
    the spaces before the first say which linker it was."""
    with open(path, encoding="utf-8", errors="surrogateescape") as f:
        lines = f.read().split("\n")
    i, listed = 0, []
    while i < len(lines) and lines[i].endswith(" \\"):
        i += 1
        m = re.fullmatch(r"  ?(.+?)(?: \\)?", lines[i]) if i < len(lines) else None
        listed.append(m.group(1) if m else "")
    if not listed or "" in listed or {l for l in lines[i + 1:] if l} != {p + ":" for p in listed}:
        raise Failed("the linker's list of its inputs has a form that this cannot read")
    gnu = lines[1].startswith("  ")
    if any(l.startswith("  ") != gnu for l in lines[1:len(listed) + 1]):
        raise Failed("the linker's list of its inputs has a form that this cannot read")
    if gnu:
        return {os.path.realpath(os.path.join(cwd, p)) for p in listed}
    out = listed_paths([" ".join(make_words(p)) for p in listed], cwd)
    for p in sorted(out):
        if not os.path.exists(p):
            raise Failed(f"lld lists {p}, which is not there (a backslash in the path? lld writes it as /)")
    return out


def archive_members(path):
    """(name, sha256 of the content) of each member of a GNU or BSD ar archive; a thin archive's members are
    (real path, None): their content lies outside the archive."""
    with open(path, "rb") as f:
        data = f.read()
    thin = data.startswith(b"!<thin>\n")
    if not (thin or data.startswith(b"!<arch>\n")):
        raise Failed(f"{path}: not an ar archive")
    out, i, names = [], 8, b""
    while i + 60 <= len(data):
        h = data[i:i + 60]; name, size = h[:16].rstrip(b" "), int(h[48:58])
        special = name in (b"/", b"//", b"/SYM64/", b"__.SYMDEF", b"__.SYMDEF SORTED")
        i += 60
        body = data[i:i + size] if special or not thin else b""
        i += (size + (size & 1)) if special or not thin else 0
        if name == b"//":
            names = body
        if special:
            continue
        if name.startswith(b"/") and name[1:].isdigit():
            k = int(name[1:]); name = names[k:names.index(b"\n", k)]
        elif name.startswith(b"#1/"):   # BSD: the name leads the content
            n = int(name[3:]); name, body = body[:n].rstrip(b"\0"), body[n:]
        name = name.rstrip(b"/").decode("utf-8", "surrogateescape")
        out.append((os.path.realpath(os.path.join(os.path.dirname(path), name)), None) if thin
                   else (name, hashlib.sha256(body).hexdigest()))
    return out


def sha256(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def all_read_because(a, own, made):
    """Why every file counts as read, or "" if the harness's own link (--link-deps, its dependency file; --link-dir, where it
    ran) took, from the directories the build could write (--writable) and the own ones, only what kept compile commands
    made and the oracle archive (--oracle-archive)."""
    if a.link_why:
        return a.link_why
    if not a.link_deps or not os.path.isfile(a.link_deps) or not a.link_dir:
        return "the harness's link of the fuzz target wrote no dependency file"
    mine = [os.path.realpath(d) for d in a.writable] + [os.path.realpath(a.build)] + own
    made_sums = {sha256(m) for m in made}
    oracle = {os.path.realpath(o) for o in a.oracle_archive}   # checked against their digests by run_fuzz.sh first
    rel = lambda p: next((os.path.join(os.path.basename(d), os.path.relpath(p, d)) for d in mine if inside(p, [d])), p)
    try:
        inputs = link_paths(a.link_deps, a.link_dir)
    except (Failed, OSError) as e:
        return str(e)
    for p in sorted(inputs):
        if not inside(p, mine) or p in made or p in oracle:
            continue
        if p.endswith(".a") and os.path.isfile(p):
            for name, digest in archive_members(p):
                if (digest is None and name not in made) or (digest is not None and digest not in made_sums):
                    return f"{rel(p)}: member {os.path.basename(name)} was made by no kept compile command"
            continue
        if not os.path.exists(p):
            return f"{rel(p)}: an input of the link that is not there any more"
        return f"{rel(p)}: an input of the link that no kept compile command made"
    return ""


KIND = {b"!<arch>\n": "library", b"!<thin>\n": "library"}   # by the first eight bytes; an ELF file by its type


def ready_made(a, own, made):
    """The inputs of the harness's own link that no kept compile command made, apart from the oracle's archives, what the harness
    built (--harness-made), and the libraries of the system and the toolchains (--toolchain); None if the link's list is not known."""
    if a.link_why or not a.link_deps or not os.path.isfile(a.link_deps) or not a.link_dir:
        return None
    given = [os.path.realpath(d) for d in ["/lib", "/lib32", "/lib64", "/usr/lib", "/usr/lib32", "/usr/lib64", *a.toolchain] if d]
    ours = {os.path.realpath(p) for p in a.oracle_archive + a.harness_made}
    where = [(os.path.realpath(d), w) for d, w in [*((d, "build") for d in [a.build, *a.writable] if d), *zip(own, ("implementation", "binding"))]]
    made_sums, out = {sha256(m) for m in made if os.path.isfile(m)}, []
    for p in sorted(link_paths(a.link_deps, a.link_dir)):
        if p in made or p in ours or inside(p, given):
            continue
        if not os.path.isfile(p):
            raise Failed(f"{p}: an input of the link that is not there any more")
        with open(p, "rb") as f:
            h = f.read(18)
        if h[:8] in KIND and all(n in made if s is None else s in made_sums for n, s in archive_members(p)):
            continue
        d, w = max(((d, w) for d, w in where if inside(p, [d])), key=lambda x: len(x[0]), default=("", "elsewhere"))
        kind = KIND.get(h[:8]) or ({b"\1\0": "object file", b"\3\0": "shared library"}.get(h[16:18]) if h[:4] == b"\x7fELF" else None) or "input of the link"
        out.append({"file": os.path.relpath(p, d) if d else p, "kind": kind, "where": w, "sha256": sha256(p)})
    return out


def c_mode(a):
    own, vendored = [os.path.realpath(d) for d in a.own], {os.path.realpath(v) for v in a.vendored}
    try:
        with open(a.commands, encoding="utf-8") as f:
            commands = json.load(f)
    except (OSError, ValueError) as e:
        raise Failed(f"no list of compile commands from the configured build: {e}") from None
    found, seen, lines, read, made, sources = [], 0, 0, set(), set(), set()
    if a.read_out and not (a.build and a.cmake_list):
        raise Failed("--read-out needs --build and --cmake-list")
    tmp = tempfile.mkdtemp(prefix="read-", dir=os.path.dirname(os.path.abspath(a.read_out))) if a.read_out else None
    shims = tempfile.mkdtemp(prefix="shim-")   # the jail's own /tmp: the kept lists lie in a directory it cannot write
    try:
        return c_compare(a, commands, own, vendored, found, seen, lines, read, made, sources, tmp, shims, set(), set())
    finally:
        shutil.rmtree(shims, ignore_errors=True)


def c_compare(a, commands, own, vendored, found, seen, lines, read, made, sources, tmp, shims, assembled, preprocessed):
    for c in commands:
        args, cwd, src = c.get("arguments") or shlex.split(c["command"]), c["directory"], c["file"]
        made_ = c.get("output") or next((args[i + 1] for i, x in enumerate(args[:-1]) if x == "-o"), None)
        if not made_ or not os.path.exists(os.path.join(cwd, made_)):
            continue
        rs = os.path.realpath(os.path.join(cwd, src))
        sources.add(rs)   # every kept command's source: read, and judged by the C rules whatever its suffix
        if src.lower().endswith(".s") and not src.endswith(".S") and not language_x(args):   # assembly: not preprocessed
            made.add(os.path.realpath(os.path.join(cwd, made_))); read.add(rs)
            assembled.add(rs); continue
        fuzz = plain(args)
        try:
            tpl = os.path.basename(src) == TEMPLATE and (rs in vendored or not inside(rs, own))
            release = release_c(fuzz, os.path.dirname(os.path.join(cwd, src)) if tpl else None, shims)
            x, y = (own_lines(run(v + ["-E"], cwd), cwd, src, own, vendored) for v in (fuzz, release))
        except Failed as e:
            raise Failed(f"{os.path.basename(src)}: {e}") from None
        made.add(os.path.realpath(os.path.join(cwd, made_)))
        if tmp:
            for k, v in enumerate((fuzz, release)):
                d = os.path.join(tmp, f"{seen}.{k}.d")
                try:
                    run(v + ["-E", "-o", os.devnull, "-MD", "-MF", d, "-MT", "x"], cwd)
                    p = depfile_paths(d, cwd); read |= p; preprocessed |= p; os.unlink(d)
                except (Failed, OSError) as e:
                    raise Failed(f"{os.path.basename(src)}: the files read: {e}") from None
            read.add(os.path.realpath(os.path.join(cwd, src)))
        seen += 1; lines += len(x)
        found += [f for f in report(x, y) if f not in found]
    if not a.link_why and a.link_dir and a.link_deps and os.path.isfile(a.link_deps):
        link_paths(a.link_deps, a.link_dir)
    no_backslash([*own, *([a.build] if a.build else [])])   # after the lists are read, the linker's too
    if not lines:
        raise Failed(f"no line of the project's own code in {seen} expanded source(s)")
    if a.ready_out:
        with open(a.ready_out, "w", encoding="utf-8") as f:
            json.dump(ready_made(a, own, made), f)
    if tmp:
        os.rmdir(tmp)
        why = all_read_because(a, own, made)
        try:
            with open(a.cmake_list, encoding="utf-8", errors="surrogateescape") as f:
                m = re.search(r"set\(CMAKE_MAKEFILE_DEPENDS\s(.*?)\)", f.read(), re.S)
        except OSError:
            m = None
        if m:
            read |= {os.path.realpath(os.path.join(a.build, x)) for x in re.findall(r'"([^"]*)"', m.group(1))}
        elif not why:
            why = "no list of the files CMake read"
        with open(a.read_out, "w", encoding="utf-8") as f:
            json.dump({"every_file_read": why or None, "read": sorted(read), "sources": sorted(sources),
                       "assembled": sorted(assembled - preprocessed), "preprocessed": sorted(preprocessed)}, f)
    print("\n".join(found) if found else f"{seen} source(s) expanded twice, {lines} line(s) of the project's own code, no difference")
    return 1 if found else 0


# ---- The harness's own link (C and C++)

SHELL_WORDS = {";", "&&", "||", "|", "&", ">", ">>", "<", "2>", "2>&1", "(", ")"}


def link_mode(a):
    """Runs the link line that CMake configured (a copy of the target's link.txt, kept where the build cannot write) in
    --link-dir, with the harness's own output (--out) and dependency file (--link-deps). Exit 0: linked; 3 and one line:
    the line is not one command this can run, or the link that it runs fails (a linker without --dependency-file, an option
    that writes beside the build, which is read-only here), so the build's own binary is used and every file counts as
    read. A line that names $ORIGIN (a run path found from where the output lies) is not run here, for the same reason."""
    try:
        with open(a.link_txt, encoding="utf-8", errors="surrogateescape") as f:
            todo = [x for x in f.read().splitlines() if x.strip()]
    except OSError as e:
        print(f"the configured link line cannot be read: {e.strerror}"); return 3
    if len(todo) != 1:
        print(f"the configured link of the fuzz target is {len(todo)} commands, not one"); return 3
    try:
        args = shlex.split(todo[0])
    except ValueError as e:
        print(f"the configured link line cannot be split into words: {e}"); return 3
    if not args or any(w in SHELL_WORDS or "`" in w or "$(" in w for w in args):
        print("the configured link line is not one plain command"); return 3
    if any("$ORIGIN" in w or "${ORIGIN}" in w for w in args):
        print("the configured link line names $ORIGIN, which the binary resolves from where it lies"); return 3
    out, i = [], 0
    while i < len(args):
        w = args[i]
        if w == "-o" and i + 1 < len(args):
            i += 2; continue
        if w == "-Xlinker" and args[i + 1:i + 2] and args[i + 1].startswith("--dependency-file"):
            i += 2 + (args[i + 1] == "--dependency-file"); continue
        if w.startswith("-Wl,--dependency-file"):
            i += 1; continue
        out.append(w); i += 1
    out += ["-o", a.out, "-Xlinker", f"--dependency-file={a.link_deps}"]
    if a.trace_names:   # where the linker meets a definition of each of these names: read by check_names.py
        with open(a.trace_names, encoding="utf-8") as f:
            out += [w for n in f.read().split() for w in ("-Xlinker", f"--trace-symbol={n}")]
    p = subprocess.run(out, cwd=a.link_dir, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                       text=True, errors="surrogateescape")
    if a.trace_out:
        with open(a.trace_out, "w", encoding="utf-8", errors="surrogateescape") as f:
            f.write(p.stdout)
    sys.stderr.write(p.stdout.encode("utf-8", "replace").decode())
    if p.returncode or not os.path.isfile(a.out) or not os.path.isfile(a.link_deps):
        print(f"the configured link line fails where the harness links it (exit {p.returncode}"
              f"{'' if p.returncode else ', no output or no dependency file'})"); return 3
    return 0


# ---- Rust

def release_flags(args):
    """rustc's arguments without the fuzzing names, the sanitizers and the coverage pass that cargo-fuzz adds."""
    out, i = [], 0
    while i < len(args):
        a, n = args[i], 1
        if a in ("--cfg", "-C", "-Z", "--codegen") and i + 1 < len(args):
            n = 2
        flag, value = (a, args[i + 1]) if n == 2 else ("--cfg", a[6:]) if a.startswith("--cfg=") else (a[:2], a[2:])
        drop = value in FUZZ_CFG if flag == "--cfg" else value.startswith("sanitizer") if flag == "-Z" \
            else bool(re.match(r"passes=|llvm-args=-sanitizer-coverage", value)) if flag in ("-C", "--codegen") else False
        if not drop:
            out += args[i:i + n]
        i += n
    left = [x for x in out if re.search(r"-Zsanitizer|^sanitizer=|sanitizer-coverage|sancov", x)]
    if left:
        raise Failed(f"a sanitizer option that cannot be taken out: {left[0]}")
    return out


def option_name(v):
    """A -C or -Z option as rustc looks it up: '_' in its name is '-' (control c177 (zc))."""
    name, eq, value = v.partition("=")
    return name.replace("_", "-") + eq + value


def codegen_flags(args):
    """The values of rustc's -C options, each name as rustc looks it up."""
    return [option_name(args[i + 1] if x in ("-C", "--codegen") else x[2:] if x.startswith("-C") else x[10:]) for i, x in enumerate(args)
            if x in ("-C", "--codegen") and i + 1 < len(args) or x.startswith("-C") and len(x) > 2 or x.startswith("--codegen=")]


def argument_files(args):
    """rustc's arguments with each @FILE (one argument a line) and @shell:FILE (words as a shell splits them) put in its place,
    as rustc does before it reads an option (control c177 (zd)). A file that cannot be read is Failed."""
    out = []
    for x in args:
        if not x.startswith("@"):
            out.append(x)
            continue
        shell = x.startswith("@shell:")
        path = x[7:] if shell else x[1:]
        try:
            with open(path, encoding="utf-8") as f:
                text = f.read()
        except (OSError, ValueError) as e:
            raise Failed(f"rustc's argument file {path} cannot be read: {e}")
        out += shlex.split(text) if shell else text.splitlines()
    return out


def crate_types(args):
    return [t for i, x in enumerate(args) for t in ((args[i + 1] if x == "--crate-type" and i + 1 < len(args) else
                                                    x[13:] if x.startswith("--crate-type=") else "").split(","))]


def program_flags(args):
    """rustc's arguments that name a program or library of the compile or the link (control c177 (zb)): a code generator, an
    LLVM pass plugin, another sysroot, or a linker other than cc, which run_fuzz.sh gives cargo. The expansions run none of
    them, so they could compile what the check did not see."""
    out = [f"-C {v}" for v in codegen_flags(args) if v.startswith("linker=") and v != "linker=cc"]
    for i, x in enumerate(args):
        z = option_name(args[i + 1] if x == "-Z" and i + 1 < len(args) else x[2:] if x.startswith("-Z") else "")
        if re.match(r"(?:codegen-backend|llvm-plugins)(?:=|$)", z):
            out.append(f"-Z {z}")
        if x == "--sysroot" or x.startswith("--sysroot="):
            out.append(x if "=" in x else f"--sysroot {args[i + 1] if i + 1 < len(args) else ''}")
    return out


def rustc_mode(a, command):
    try:
        args = argument_files(command[1:])
    except Failed as e:
        with open(os.path.join(a.out, "failed"), "a", encoding="utf-8") as f:
            f.write(f"{e}\n")
        return 2
    named = program_flags(args)
    if named:
        with open(os.path.join(a.out, "failed"), "a", encoding="utf-8") as f:
            f.write(f"rustc was given a program or library of the project's own choice ({named[0]}): the check would not see what it compiles\n")
        return 2
    own = [os.path.realpath(d) for d in a.own]
    src = next((x for x in args if x.endswith(".rs") and not x.startswith("-") and inside(os.path.realpath(x), own)), None)
    if src:
        name = next((args[i + 1] for i, x in enumerate(args[:-1]) if x == "--crate-name"), os.path.basename(src))
        found = None
        try:
            release = release_flags(args)
            if release != args:   # a build script gets none of the flags
                x, y = ([(f"crate {name}", t) for t in run([command[0]] + v + ["-Zunpretty=expanded"]).decode("utf-8", "replace").splitlines()]
                        for v in (args, release))
                if not x:
                    raise Failed("the expansion is empty")
                found = report(x, y)
        except Failed as e:
            with open(os.path.join(a.out, "failed"), "a", encoding="utf-8") as f:
                f.write(f"crate {name}: {e}\n")
            print(f"crate {name}: {e}", file=sys.stderr); return 2
        if found is not None:
            with open(os.path.join(a.out, "findings" if found else "compared"), "a", encoding="utf-8") as f:
                f.write("\n".join(found) + "\n" if found else f"crate {name}: {len(x)} line(s) expanded twice, no difference\n")
        if found:
            print("\n".join(found), file=sys.stderr); return 1
    if a.linker:
        # The fuzz target's own crate is linked by check_names.py (rustlink); no crate leaves its code to the linker's or
        # rustc's link-time optimisation, which could put one side's function into the other's caller and drop its name.
        flags = codegen_flags(args)
        lto = [v for v in flags if re.match(r"(?:lto|linker-plugin-lto)(?:=|$)", v) and v.split("=", 1)[-1] not in ("off", "no", "n", "false")]
        if lto:
            with open(os.path.join(a.out, "failed"), "a", encoding="utf-8") as f:
                f.write(f"link-time optimisation is on (-C {lto[0]}): the C names of the two sides could not be told apart\n")
            return 2
        if a.linker_crate in [args[i + 1] for i, x in enumerate(args[:-1]) if x == "--crate-name"] and "bin" in crate_types(args):
            os.environ["FV_REAL_LINKER"] = next((v[7:] for v in reversed(flags) if v.startswith("linker=")), "cc")
            command = command + ["-C", f"linker={a.linker}"]
    os.execvp(command[0], command)


def main():
    argv, command = sys.argv[1:], []
    if "--" in argv:
        k = argv.index("--"); argv, command = argv[:k], argv[k + 1:]
    ap = argparse.ArgumentParser(description="refuses project code that the fuzz build expands differently")
    ap.add_argument("mode", choices=["c", "rustc", "link"])
    ap.add_argument("--commands")
    ap.add_argument("--out")
    ap.add_argument("--own", action="append", default=[])
    ap.add_argument("--vendored", action="append", default=[])
    ap.add_argument("--read-out")
    ap.add_argument("--build")
    ap.add_argument("--link-deps")
    ap.add_argument("--link-dir")
    ap.add_argument("--link-why", default="")
    ap.add_argument("--link-txt")
    ap.add_argument("--trace-names")
    ap.add_argument("--trace-out")
    ap.add_argument("--linker")
    ap.add_argument("--linker-crate")
    ap.add_argument("--cmake-list")
    ap.add_argument("--writable", action="append", default=[])
    ap.add_argument("--oracle-archive", action="append", default=[])
    ap.add_argument("--ready-out")
    ap.add_argument("--harness-made", action="append", default=[])
    ap.add_argument("--toolchain", action="append", default=[])
    a = ap.parse_args(argv)
    try:
        if a.mode == "link":
            return link_mode(a)
        return c_mode(a) if a.mode == "c" else rustc_mode(a, command)
    except Failed as e:
        print(e, file=sys.stderr); return 2


if __name__ == "__main__":
    sys.exit(main())
