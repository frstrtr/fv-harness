"""check_names.py — no C name of the Lean oracle is also a C name of anything else in the fuzz binary.

The campaign calls the oracle and the implementation as two C functions. If both sides define one name, the link can
succeed and use one function for both calls (an inline or weak function; a name in a shared library, on either side), and
the campaign then compares a function with itself. Called by run_fuzz.sh after its own link and before any input runs.

  check_names.py exports --oracle-archive A...
      the exported C names of the archives, one per line (not the names Lean makes itself), for the link's --trace-symbol
  check_names.py compare --oracle-archive A... --lean DIR --binary BIN [--link-txt F --link-dir D]
                 [--link-deps F --trace F | --tree DIR...] [--commands F --binding DIR... --impl DIR] [--sysroot DIR]
                 [--starts] [--impl-archive A] --json OUT
  check_names.py rustlink --oracle-archive LIB.so --lean DIR --crate NAME --impl DIR --json OUT --findings F -- LINKER ARGS...
  check_names.py shared --oracle-archive LIB.so
      every function that the shared oracle exports is bound inside it: its own calls take no other library's function; so is
      an exported constant (Lean makes a definition without parameters a variable, which -Bsymbolic-functions leaves open)

compare reads, in five ways that do not rest on one another:
  1. the link line: an option that lets two definitions pass or that renames a symbol is refused;
  2. the names (nm): every external name that the oracle's archives define, against those of every other file of the
     link (--link-deps, the linker's own list; without it every object, archive and library below the --tree directories);
  3. the same against every library that the loader maps with the binary (its own list, nothing of the binary runs);
  4. the linker's own report (--trace) of where it met a definition of each exported name;
  5. what each C and C++ source of the link defines, from the compiler's output before any optimisation (--commands): an
     inline function that the compiler puts into all its callers leaves no name in the object, so 2 and 4 cannot see it,
     and the binding's call of the oracle has become the implementation's code. A function local to its file (static) counts
     only where the binding is compiled: elsewhere no call of the binding can take it.
Two more questions, for a function that serves both calls though it is defined once:
  6. who calls the oracle: a reference to an exported name may come from the oracle and from the binding alone, by the
     linker's report for each object and library, and by the compiler's output for the headers that the binding includes
     (each function there says which file it stands in). Else the implementation's own call has reached the oracle, as when
     the library it needs was not linked;
  7. whether the binding calls the oracle: every exported name that the binding's files use must be used, under that name, by
     what they compile to. A header of the implementation can redirect it (a macro, an asm label, a pragma). A name that
     they only declare is no finding; the record lists every export that the binding does not use (not_used). It is asked for
     each file of the binding by itself, and a function of its headers must use the same exports in every source that
     compiles it: a redirect may take the calls of one file and leave another's. A name that a
     macro of the binding may put together (##) and that the target does not use is a finding, since this cannot be told.
With --starts (C, C++ and Go; the other languages load the library of fuzz/oracle_shared.py):
  8. whether fv_oracle_init, which the project's CMakeLists.txt describes, starts the module of every export that the binding
     calls, itself or through another module's initializer: a constant of a module that nothing starts is 0 (control c186).
With --impl-archive (Go's archive, made by the harness): 4 is asked for the names that it defines, too.
Lean's own files (--lean) are left out of 2 and 3: the gate's stage spec_code compares the exports with them.

rustlink is the linker of the Rust fuzz target (rustc's -C linker, set by check_expansion.py's rustc mode): it runs LINKER with
the oracle's exports traced and the inputs listed, then makes readings 1 to 4 while rustc's object files are still there;
the oracle is the shared library here. For 6 the implementation, which the binding may include into its own crate, must not
declare an exported name as an external function (its sources are read). Reading 5 is not needed: Rust emits an exported function also where it inlines it,
and no optimisation at link time is let through. Findings go to F, and the link fails.

Not seen: a library that the implementation opens while it runs (dlopen); in 7, what takes some of the calls
in one function or file of the binding and not all: a C++ overload, a macro that is defined between two of them.

Exit 0: nothing in common; 1: findings, one a line; 2: the check could not be made (never read as "nothing").
"""
import argparse
import collections
import json
import os
import re
import shlex
import struct
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from check_expansion import Failed, depfile_files, inside, language_x, link_paths, no_backslash, plain, run   # noqa: E402
from check_fuzz_only import c_code, rust_code   # noqa: E402

NOT_STARTED = "not started: the oracle's module "
# A file that begins with `module` gets runtime_initialize_ and meta_initialize_ beside initialize_, which calls both.
LEANS_OWN = re.compile(r"(?:l_|lp_|lean_|(?:runtime_|meta_)?initialize_|_)")
# Long options of the linkers; GNU ld takes one dash or two, and any abbreviation that is not ambiguous.
REFUSED = {"wrap": "renames a symbol", "defsym": "defines a symbol", "allow-multiple-definition": "lets two definitions pass",
           "script": "a linker script can define symbols", "default-script": "a linker script can define symbols",
           "just-symbols": "takes symbols from a file that is not linked"}


def linker_words(args):
    """(the words that the compiler driver passes to the linker, the driver's own words)."""
    link, own, i = [], [], 0
    while i < len(args):
        w = args[i]
        if w == "-Xlinker" and i + 1 < len(args):
            link.append(args[i + 1]); i += 2; continue
        if w.startswith("-Wl,"):
            link += w[4:].split(",")
        else:
            own.append(w)
        i += 1
    return link, own


def option_findings(args):
    out, (link, own) = [], linker_words(args)
    say = lambda w, why: out.append(f"the link line has {w[:80]}: {why}")
    for w in args:
        if w.startswith("@") or re.search(r"(?:^-Wl,|,)@", w):
            say(w, "options from a file")
    for w, nxt in zip(link, link[1:] + [""]):
        if not w.startswith("-"):
            continue
        name = w.lstrip("-").split("=", 1)[0]
        for r, why in REFUSED.items():
            if name == r or (len(name) >= 3 and r.startswith(name) and w[1:2] != "z"):
                say(w, why); break
        else:
            if w in ("-z", "--z") and nxt == "muldefs" or w == "-zmuldefs":
                say("-z muldefs", REFUSED["allow-multiple-definition"])
            elif re.match(r"-d?T(?!text|data|bss|rodata|ldata)", w):
                say(w, REFUSED["script"])
            elif w.startswith("-R") and w != "-R" and os.path.isfile(w[2:]) or w == "-R" and os.path.isfile(nxt):
                say(w, REFUSED["just-symbols"])
    for w, nxt in zip(own, own[1:] + [""]):   # words of the compiler driver that reach the linker without -Wl
        if re.match(r"-T(?!text|data|bss)", w):
            say(w, REFUSED["script"])
        elif w == "-zmuldefs" or w == "-z" and nxt == "muldefs":
            say("-z muldefs", REFUSED["allow-multiple-definition"])
        elif w.startswith("--ld-path") or re.match(r"-fuse-ld=.*/", w):
            say(w, "a linker of the project's own choice")
        elif w in ("-flto", "-flto=full", "-flto=thin", "-flto=auto") or w.startswith("-flto="):
            say(w, "the names of an object made for link-time optimisation cannot be read")
    return out


def lists_of_names(args, cwd):
    """The files of the options that take a list of names, which defines none (the linker's list of inputs names them)."""
    link, _ = linker_words(args); out = set()
    for w, nxt in zip(link, link[1:] + [""]):
        m = re.fullmatch(r"--?(?:version-script|dynamic-list|retain-symbols-file)(?:=(.*))?", w)
        if m:
            out.add(os.path.realpath(os.path.join(cwd, nxt if m.group(1) is None else m.group(1))))
    return out


def kind(path):
    """"elf", "elf-shared", "archive" or None (no object code). LLVM bitcode, whose names nm cannot read, is refused."""
    with open(path, "rb") as f:
        h = f.read(64)
    if h[:4] in (b"BC\xc0\xde", b"\xde\xc0\x17\x0b"):
        raise Failed(f"{path} is LLVM bitcode (made for link-time optimisation?), whose names cannot be read")
    if h[:4] == b"\x7fELF" and len(h) == 64:
        return "elf-shared" if struct.unpack("<H" if h[5] == 1 else ">H", h[16:18])[0] == 3 else "elf"
    return "archive" if h[:8] in (b"!<arch>\n", b"!<thin>\n") else None


def machine(head):
    return struct.unpack("<H" if head[5] == 1 else ">H", head[18:20])[0] if head[:4] == b"\x7fELF" and len(head) >= 20 else None


def foreign(path, host):
    """Whether a file found in a tree is no object code of the machine host: an ELF file for another one, or an archive with
    no member that is an ELF file for host or bitcode (a Debian package, a fixture)."""
    with open(path, "rb") as f:
        h = f.read(64)
        if h[:4] == b"\x7fELF":
            return machine(h) != host
        if h[:8] != b"!<arch>\n":
            return False   # a thin archive names files that are read here themselves
        at, size = 8, os.fstat(f.fileno()).st_size
        while at + 60 <= size:
            f.seek(at); m = f.read(60)
            try:
                n = int(m[48:58])
            except ValueError:
                return False   # a broken archive: nm says so
            h = f.read(min(n, 300))
            if m[:3] == b"#1/":   # a long name in front of the member (BSD)
                h = h[int(m[3:16]):]
            if machine(h) == host or h[:4] in (b"BC\xc0\xde", b"\xde\xc0\x17\x0b"):
                return False
            at += 60 + n + n % 2
    return True


def named(words, cwd):
    """The files that a link line names: by their path, or as -lNAME in a directory given with -L. Without the linker's own
    list of inputs (a system library, which has no -L here, is in the loader's list or is the system's own)."""
    todo, dirs, libs, files = iter(words), [], [], []
    for w in todo:
        if w == "-o":
            next(todo, "")
        elif w[:2] in ("-L", "-l"):
            (dirs if w[1] == "L" else libs).append(w[2:] or next(todo, ""))
        elif not w.startswith("-"):
            files.append(w)
    for x in libs:
        files += [os.path.join(d, n) for d in dirs for n in ([x[1:]] if x.startswith(":") else [f"lib{x}.so", f"lib{x}.a"])]
    return {os.path.realpath(os.path.join(cwd, f)) for f in files if os.path.isfile(os.path.join(cwd, f))}


def names(path):
    """The external names that a file defines, weak ones included, {name: archive member or ""}."""
    k = kind(path)
    p = subprocess.run(["nm", "-A", "--format=posix", "--defined-only"] + (["-D"] if k == "elf-shared" else ["-g"]) + ["--", path],
                       capture_output=True, text=True, errors="surrogateescape", env={"PATH": "/usr/bin:/bin", "LC_ALL": "C"})
    odd = [l for l in p.stderr.splitlines() if l.strip() and not l.endswith(": no symbols")]
    if p.returncode or odd:   # for an archive nm goes on past a member it cannot read, and exits 0
        raise Failed(f"nm cannot read {path}: {(odd or [f'exit {p.returncode}'])[0][:200]}")
    out = {}
    for l in p.stdout.splitlines():
        m = re.fullmatch(r"(.*?): (\S+) (\S)(?: .*)?", l)
        if not m:
            raise Failed(f"nm wrote a line this cannot read for {path}: {l[:120]!r}")
        member = re.search(r"\[(.*)\]$", m.group(1))
        out.setdefault(m.group(2).split("@")[0], member.group(1) if member else "")
    if "__gnu_lto_slim" in out or "__gnu_lto_v1" in out:
        raise Failed(f"{path} holds an object made for link-time optimisation, whose names cannot be read")
    return out


def loaded(binary):
    """The files that the loader maps with binary, from the loader's own list (--list: nothing of the binary runs)."""
    with open(binary, "rb") as f:
        d = f.read()
    if d[:6] != b"\x7fELF\x02\x01":
        raise Failed(f"{binary} is no 64-bit little-endian ELF file")
    off, size, count = struct.unpack("<Q", d[32:40])[0], *struct.unpack("<HH", d[54:58])
    interp = None
    for i in range(count):
        ty, _, at, _, _, n = struct.unpack("<IIQQQQ", d[off + i * size:off + i * size + 40])
        if ty == 3:
            interp = d[at:at + n].rstrip(b"\0").decode()
    if interp is None:
        return []   # a static binary: everything is in the link
    p = subprocess.run([interp, "--list", binary], capture_output=True, text=True, errors="surrogateescape", env={"PATH": "/usr/bin:/bin", "LC_ALL": "C"})
    if p.returncode or "not found" in p.stdout:
        raise Failed(f"the loader cannot list the libraries of {binary}: {(p.stderr or p.stdout).strip()[:200]}")
    out = []
    for l in p.stdout.split("\n"):
        m = re.fullmatch(r"\t(?:.*? => )?(/.*) \(0x[0-9a-f]+\)", l)
        if m and os.path.isfile(m.group(1)):
            out.append(m.group(1))
        elif l and not re.fullmatch(r"\tlinux-(?:vdso|gate)\.so\.1 \(0x[0-9a-f]+\)", l):
            raise Failed(f"the loader's list for {binary} has a line that names no library by its full path (a library without a SONAME, linked by "
                         f"a relative path, or a line break in a path?): {l.strip()[:200]!r}")
    return out


NAME = r'@(?:"([^"]*)"|([-\w.$]+))'
Unit = collections.namedtuple("Unit", "source object defines local uses files functions")


def unquoted(text):
    """A quoted text of the intermediate code: a byte that is no printable ASCII, a quote or a backslash is written as \\XX."""
    return os.fsdecode(re.sub(rb"\\([0-9A-Fa-f]{2})", lambda m: bytes([int(m.group(1), 16)]), os.fsencode(text)))


def names_in(pattern, ir):
    return {unquoted((m.group(1) or m.group(2)).removeprefix("\\01")) for m in re.finditer(pattern, ir, re.M)}


def users(ir, wanted):
    """({name of wanted: the files of the functions and variables that use it ("" for one that names none)}, {(file, function):
    the names of wanted that it uses}), from intermediate code with debug information."""
    files = {m.group(1): os.path.join(unquoted(m.group(3)), unquoted(m.group(2))) for m in re.finditer(r'^(!\d+) = !DIFile\(filename: "([^"]*)", directory: "([^"]*)"', ir, re.M)}
    subs = {m.group(1): files.get(m.group(2), "") for m in re.finditer(r"^(!\d+) = distinct !DISubprogram\([^\n]*?\bfile: (!\d+)", ir, re.M)}
    of_var = {m.group(1): files.get(m.group(2), "") for m in re.finditer(r"^(!\d+) = (?:distinct )?!DIGlobalVariable\([^\n]*?\bfile: (!\d+)", ir, re.M)}
    variables = {m.group(1): of_var.get(m.group(2), "") for m in re.finditer(r"^(!\d+) = !DIGlobalVariableExpression\(var: (!\d+)", ir, re.M)}
    out, functions, now, where = {}, {}, set(), ""
    for l in ir.split("\n"):
        if l.startswith("define "):
            m = re.search(r" !dbg (!\d+)", l); where = subs.get(m.group(1), "") if m else ""
            m = re.search(NAME + r"\(", l); now = functions.setdefault((where, m and (m.group(1) or m.group(2))), set()); continue
        if l == "}":
            where, now = "", set(); continue
        if l.startswith("declare ") or "@" not in l:
            continue
        at = where
        if l.startswith("@"):   # a variable: what it starts with, less the texts
            m = re.search(r", !dbg (!\d+)", l); at = variables.get(m.group(1), "") if m else ""
            l = re.sub(r'\bc"[^"]*"', "", l.partition(" = ")[2])
        for a, b in re.findall(NAME, l):
            n = unquoted((a or b).removeprefix("\\01"))
            if n in wanted:
                out.setdefault(n, set()).add(at); now.add(n)
    return out, functions


def units(commands, objects, wanted):
    """One Unit for each compile command whose object is in the link (objects; None: every one that was made): the C names it
    defines, those of them that are local to it, who uses the wanted names, and the files that the compiler reads. The same
    command, asked for the compiler's intermediate code with no pass run: an inline function that is called is still there."""
    with open(commands, encoding="utf-8") as f:
        todo = json.load(f)
    out = []
    for c in todo:
        args, cwd, src = c.get("arguments") or shlex.split(c["command"]), c["directory"], c["file"]
        made = c.get("output") or next((args[i + 1] for i, x in enumerate(args[:-1]) if x == "-o"), None)
        made = made and os.path.realpath(os.path.join(cwd, made))
        if not made or (made not in objects if objects is not None else not os.path.exists(made)):
            continue
        if src.lower().endswith(".s") and not language_x(args):
            continue   # assembly: its names are all in the object
        ir = run(plain(args) + ["-g", "-S", "-emit-llvm", "-Xclang", "-disable-llvm-passes", "-o", "-"], cwd).decode("utf-8", "surrogateescape")
        got = names_in(r"^define\b[^@\n]*" + NAME + r"\(", ir) | names_in("^" + NAME + r" = [^\n]*?\b(?:alias|ifunc)\b", ir)
        local = names_in(r"^define (?:internal|private)\b[^@\n]*" + NAME + r"\(", ir)
        deps = depfile_files(run(plain(args) + ["-M"], cwd).decode("utf-8", "surrogateescape"), cwd)
        real = lambda f: os.path.realpath(os.path.join(cwd, f))
        uses, functions = users(ir, wanted)
        out.append(Unit(real(src), made, got, local, {n: {f and real(f) for f in fs} for n, fs in uses.items()}, deps,
                        {(f and real(f), g): ns for (f, g), ns in functions.items()}))
    if not out or not any(u.defines for u in out):
        raise Failed("no source of the link could be read for the functions it defines")
    return out


class Owner:
    """Whose a file is: the implementation's, the binding's (the fuzz directory, the harness's template), or neither's. Of two
    directories, one in the other, the inner one decides."""
    def __init__(self, a):
        self.impl = os.path.realpath(a.impl) if a.impl else None
        self.binding = [os.path.realpath(d) for d in a.binding]
        self.build = os.path.realpath(a.build) if a.build else None

    def of(self, path):
        fits = [(len(d), k == "binding", k) for k, ds in (("impl", [self.impl]), ("binding", self.binding), ("build", [self.build]))
                for d in ds if d and inside(path, [d])]
        return max(fits)[2] if fits else None


BEFORE = {"return", "else", "do", "case", "throw", "co_return", "co_yield", "co_await", "and", "or", "not", "xor", "sizeof"}   # and no scope's name


def scope_before(words, k):
    """Whether "::" stands before word k, and a scope's name before that: NAME::, or NAME<ARGUMENTS>:: with plain arguments."""
    if words[max(0, k - 2):k] != [":", ":"]:
        return False
    j = k - 3
    if j >= 0 and words[j] == ">":
        depth = 1
        while depth and j > 0:
            j -= 1; w = words[j]; depth += (w == ">") - (w == "<")
            if not re.fullmatch(r"\w+|[<>,:*&]", w) or w == "&" == words[j - 1] or w in BEFORE:
                return False
        j -= 1
    return j >= 0 and re.match(r"[A-Za-z_]", words[j]) is not None and words[j] not in BEFORE


def spelled(path, wanted):
    """(the wanted names that a C or C++ file uses, or may use, in its code; those of them that stand by themselves somewhere, not only
    as a member's or a scope's name (x.NAME, x->NAME, SCOPE::NAME, SCOPE<int>::NAME); those in its macros and conditions; [(a pattern,
    its text)] of the words that its macros put together with ##, a parameter standing for anything). A name
    that stands only where a function is declared, at the file's own level or in a namespace or an extern block, is not used."""
    with open(path, encoding="utf-8", errors="replace") as f:
        text, _ = c_code(f.read())
    text = re.sub(r"'(?:\\.|[^'\\\n])+'", "0", re.sub(r'"(?:\\.|[^"\\\n])*"', '""', re.sub(r"(?<=[0-9a-fA-F])'(?=[0-9a-fA-F])", "", text)))
    used, alone, macros, pasted, plain_ = set(), set(), set(), [], []
    for l in text.split("\n"):
        if l.lstrip().startswith("#"):   # a macro's body, a condition: any name there may be a use
            macros |= set(re.findall(r"[A-Za-z_]\w*", l)) & wanted
            m = re.match(r"\s*#\s*define\s+\w+\(([^)]*)\)", l); of = set(re.findall(r"\w+", m.group(1))) | {"__VA_ARGS__"} if m else set()
            for c in re.findall(r"\w+(?:\s*##\s*\w+)+", l):
                pasted.append(("".join(".*" if x in of else re.escape(x) for x in re.split(r"\s*##\s*", c)), c))
        else:
            plain_.append(l)
    words, code, before, parens = re.findall(r'[A-Za-z_]\w*|\d[\w.]*|""|[^\s\w]', "\n".join(plain_)), 0, [], 0
    open_ = []   # for each open brace: whether it holds code (not a namespace's or an extern block's)
    for k, w in enumerate(words):
        if w == "{":
            holds = not (before[:1] == ["extern"] and before[1:] == ['""'] or "namespace" in before and "(" not in before)
            open_.append(holds); code += holds; before, parens = [], 0
        elif w == "}":
            code -= open_.pop() if open_ else 0; before, parens = [], 0
        elif w == ";" and not parens:
            before = []
        else:
            if w in wanted and (code or parens or not before or "=" in before or "return" in before or words[k + 1:k + 2] != ["("]):
                used.add(w); p = words[max(0, k - 2):k]
                if not (p[-1:] == ["."] or p == ["-", ">"] or scope_before(words, k)):
                    alone.add(w)
            parens = max(0, parens + (w == "(") - (w == ")")); before.append(w)
    return used, alone, macros, pasted


# Functions that the compiler makes, or numbers, for one source at a time: their names say nothing about another source's.
MADE = re.compile(r"__cxx_global_|_GLOBAL__|__tls_init$|.*\$_|.*\.\d+$")


def callers(a, us, wanted):
    """Readings 6 and 7 for the compiled sources: (findings, the exports that the binding uses, the binding's objects)."""
    own, found, used, objects = Owner(a), [], set(), set()
    for u in us:
        side = own.of(u.source)
        if side == "binding":
            objects.add(u.object)
        for n, files in sorted((n, fs) for n, fs in u.uses.items() if n not in u.local):   # a function of its own
            for f in sorted(files):
                if (own.of(f) if f else side) in ("binding", "build"):
                    used.add(n)
                else:
                    found.append(f"{n}, an exported name of the oracle, is called in {f or u.source}, which is not the binding's: "
                                 "the oracle would serve the implementation's call too")
    if not objects:
        raise Failed("no source of the binding was found among those of the link")
    said, paste, ours, many = {}, [], [u for u in us if own.of(u.source) == "binding"], {}
    for u in ours:
        for (f, g), ns in u.functions.items():
            if f and own.of(f) == "binding" and g and not MADE.match(g):
                many.setdefault((f, g), []).append((ns, u.source))
    for (f, g), xs in sorted(many.items()):   # one function, compiled in several sources
        ns, src = xs[0]
        for other, src2 in xs[1:]:
            for n in sorted(ns ^ other):
                found.append(f"{n}, an exported name of the oracle, is used by a function of {f} as {src if n in ns else src2} compiles it, and "
                             f"not as {src2 if n in ns else src} does: a macro, an asm label or a pragma may redirect the call there (if a macro of "
                             "yours writes this function, once for each export, give the function another name in each source)")
    for f in sorted({f for u in ours for f in u.files if own.of(f) == "binding"}):
        code, alone, macros, pasted = spelled(f, wanted); with_ = [u for u in ours if f in u.files]
        for n in code | macros:
            said.setdefault(n, f)
        for n in sorted(alone & used):   # used somewhere: here too? A file with no function of its own (a list, included in one) has its user's
            if not any({f, ""} & u.uses.get(n, set()) or n in u.uses and not any(f == f2 for f2, _ in u.functions) for u in with_):
                found.append(f"{n}, an exported name of the oracle, is used in {f}, but not by what that file compiles to: a macro, an asm label "
                             "or a pragma may redirect the call there (if nothing calls the code that uses it, remove that code; if the file means something "
                             "else by this name, rename the spec's export)")
        paste += [(p, c, f) for p, c in pasted if not inside(f, [os.path.dirname(os.path.realpath(__file__))])]   # not the template's
    for n in sorted(wanted - used):
        if n in said:
            found.append(f"{n}, an exported name of the oracle, is used in {said[n]}, but not by the fuzz target under that name: a macro, "
                         "an asm label or a pragma may redirect the call (if nothing calls the code that uses it, remove that code; if the file "
                         "means something else by this name, rename the spec's export)")
            continue
        for p, c, f in paste:
            if re.fullmatch(p, n):
                found.append(f"{n}, an exported name of the oracle, may be put together by a macro in {f} ({c}), and the fuzz target does "
                             "not use it under that name: the call may be redirected, which cannot be told; write the name out")
                break
    if not used and not found:
        found.append("the binding calls no exported name of the oracle: there is nothing to compare")
    return found, used, objects


def rust_externs(impl, wanted):
    """The wanted names that a Rust file below impl declares as external functions: [(name, file)]."""
    out = []
    for d, _, xs in os.walk(impl):
        for x in sorted(xs):
            if not x.endswith(".rs"):
                continue
            path = os.path.join(d, x)
            with open(path, encoding="utf-8", errors="replace") as f:
                s = rust_code(f.read())
            got = set(re.findall(r'\blink_name\s*=\s*"([^"]*)"', s))
            for m in re.finditer(r'\bextern\s*(?:"[^"]*"\s*)?\{', s):
                depth, j = 1, m.end()
                while j < len(s) and depth:
                    depth += {"{": 1, "}": -1}.get(s[j], 0); j += 1
                got |= set(re.findall(r"\bfn\s+(?:r#)?(\w+)", s[m.end():j]))
            out += [(n, path) for n in sorted(got & wanted)]
    return out


def bound(lib):
    """Every function that the shared library defines and exports is bound inside it: no relocation is left for the loader to
    look one up by its name, in the process's global scope first."""
    def readelf(*args):
        p = subprocess.run(["readelf", "-W", *args, "--", lib], capture_output=True, text=True, errors="surrogateescape", env={"PATH": "/usr/bin:/bin", "LC_ALL": "C"})
        if p.returncode or p.stderr.strip():
            raise Failed(f"readelf cannot read {lib}: {(p.stderr.strip() or f'exit {p.returncode}')[:200]}")
        return p.stdout
    made = [(m.group(1), m.group(2).split("@")[0]) for m in re.finditer(r"^ *\d+: [0-9a-f]+ +\S+ (FUNC|IFUNC|OBJECT) +(?:GLOBAL|WEAK) +DEFAULT(?: +\[[^\]]*\])? +\d+ (\S+)", readelf("--dyn-syms"), re.M)]
    own = {n for t, n in made if t != "OBJECT" or not LEANS_OWN.match(n)}
    if not exported({n for t, n in made if t != "OBJECT"}):
        raise Failed(f"{lib} exports no function")
    left = {m.group(1).split("@")[0] for m in re.finditer(r"^[0-9a-f]{8,} +[0-9a-f]{8,} R_\S+ +[0-9a-f]+ +(\S+)", readelf("--relocs"), re.M)}
    return sorted(own & left), len(own)


def members(archive):
    """[(member, {name it defines: its nm type}, {names it asks for})] of an archive, in order: two members may have one name.
    One entry for a file that is no archive."""
    p = subprocess.run(["nm", "--format=posix", "-g", "--", archive], capture_output=True, text=True, errors="surrogateescape", env={"PATH": "/usr/bin:/bin", "LC_ALL": "C"})
    odd = [l for l in p.stderr.splitlines() if l.strip() and not l.endswith(": no symbols")]
    if p.returncode or odd:
        raise Failed(f"nm cannot read {archive}: {(odd or [f'exit {p.returncode}'])[0][:200]}")
    out = [] if kind(archive) == "archive" else [("", {}, set())]
    for l in p.stdout.splitlines():
        head = re.fullmatch(r".*\[(.*)\]:", l)
        if head:
            out.append((head.group(1), {}, set())); continue
        m = re.fullmatch(r"(\S+) (\S)(?: .*)?", l)
        if not m or not out:
            raise Failed(f"nm wrote a line this cannot read for {archive}: {l[:120]!r}")
        if m.group(2) in "Uwv":
            out[-1][2].add(m.group(1))
        else:
            out[-1][1][m.group(1)] = m.group(2)
    return out


def module_names(archives):
    """{C name of a module's initializer: the modules that define it}, read where Lean wrote it: in the C files of the spec's build."""
    out = {}
    for ir in {os.path.join(os.path.dirname(os.path.dirname(os.path.realpath(a))), "ir") for a in archives}:
        for d, _, fs in os.walk(ir):
            for f in fs:
                if f.endswith(".c"):
                    with open(os.path.join(d, f), encoding="utf-8", errors="replace") as c:
                        m = re.search(r"^(?:LEAN_EXPORT )?lean_object\* (initialize_\w+)\([^)]*\) *\{", c.read(), re.M | re.A)
                    if m:
                        out.setdefault(m.group(1), set()).add(os.path.relpath(os.path.join(d, f[:-2]), ir).replace(os.sep, "."))
    return out


def starters(archives):
    """{export: (C name of the initializer of the module in which it stands, that module's name)}. An export of two modules is
    refused: the linker would take one of them, and nothing here can know which one the project means."""
    out, mods = {}, module_names(archives)
    for a in archives:
        for member, defines, _ in members(a):
            mine = exported(defines)
            if not mine:
                continue
            init = [n for n in defines if n.startswith("initialize_")]
            if len(init) != 1:
                raise Failed(f"{os.path.basename(a)}({member}), which has the export {mine[0]}, has {len(init)} module initializers, not one")
            of = sorted(mods.get(init[0], ()))
            if len(of) != 1:
                raise Failed(f"{os.path.basename(a)}({member}), which has the export {mine[0]}: " + (f"the modules {' and '.join(of)} have one C name, {init[0]}" if of
                             else f"no C file of the spec's build defines its initializer {init[0]}"))
            for n in mine:
                if out.setdefault(n, (init[0], of[0]))[0] != init[0]:
                    raise Failed(f"two modules of the project export {n}: {out[n][1]} and {of[0]}. Give each export of the project a C name of its own")
    if not out:
        raise Failed("the oracle's archives export no function")
    return out


def not_started(archives, used, by):
    """{module: one of its exports} for the exports of used whose module is not started by fv_oracle_init, which the files of by define."""
    if not by:
        raise Failed("nothing in the link defines fv_oracle_init")
    asks = {}
    for a in archives:
        for _, defines, wants in members(a):
            for i in defines:
                if i.startswith("initialize_"):
                    asks.setdefault(i, {n for n in wants if n.startswith("initialize_")})
    todo, seen = [], set()
    for f in by:
        for _, defines, wants in members(f):
            if "fv_oracle_init" in defines:
                todo += [n for n in (*defines, *wants) if n.startswith("initialize_")]
    while todo:
        n = todo.pop()
        if n not in seen:
            seen.add(n); todo += asks.get(n, ())
    out = {}
    for n, (init, module) in sorted(starters(archives).items()):
        if n in used and init not in seen:
            out.setdefault(module, n)
    return out


def exported(oracle):
    return sorted(n for n in oracle if not LEANS_OWN.match(n))


def oracle_names(archives):
    if not archives:
        raise Failed("no archive of the oracle: the harness built none")
    out = {}
    for a in archives:
        for n, m in names(a).items():
            out.setdefault(n, f"{os.path.basename(a)}({m})")
    if not out:
        raise Failed("the oracle's archives define no name")
    return out


def compare(a):
    oracle, own = oracle_names(a.oracle_archive), {os.path.realpath(x) for x in a.oracle_archive}
    lean, binary = os.path.realpath(a.lean) + os.sep, os.path.realpath(a.binary)
    words, skipped = [], []
    if a.link_txt:   # none: a generator without one; the files are compared all the same, and the record says so
        try:
            with open(a.link_txt, encoding="utf-8", errors="surrogateescape") as f:
                words = [w for l in f.read().splitlines() if l.strip() for w in shlex.split(l)]
        except (OSError, ValueError) as e:
            raise Failed(f"the configured link line cannot be read: {e}") from None
        if not words:
            raise Failed("the configured link line is empty")
    found, lists = option_findings(words), lists_of_names(words, a.link_dir or ".")
    if a.link_deps:
        files = link_paths(a.link_deps, a.link_dir)
        if not own & files:
            raise Failed("the linker's list of its inputs names no archive of the oracle")
    else:
        files = {os.path.realpath(os.path.join(d, x)) for t in a.tree for d, _, xs in os.walk(t) for x in xs
                 if os.path.isfile(os.path.join(d, x))}
        with open(binary, "rb") as f:
            host = machine(f.read(64))
        skipped = sorted(f for f in files if kind_or_none(f) and foreign(f, host))
        files = files - set(skipped) | (said := named(words, a.link_dir or "."))
        skipped += sorted(f for f in said if not kind_or_none(f))
    starts, read, system = [], 0, ("/usr/", "/lib", *([os.path.realpath(a.sysroot) + os.sep] if a.sysroot else []))
    for f in sorted((files | {os.path.realpath(x) for x in loaded(binary)}) - own - {binary}):
        if f.startswith(lean):
            continue
        try:
            k = kind(f)
        except OSError as e:
            raise Failed(f"{f}, an input of the link, cannot be read: {e.strerror}") from None
        if k is None:
            if a.link_deps and f not in lists and not f.startswith(system):   # the system's libc.so is such a script
                found.append(f"{f}, an input of the link, is no object code: a linker script can define symbols")
            continue
        got = names(f); read += 1
        if "fv_oracle_init" in got:
            starts.append(f)
        both = sorted(set(got) & set(oracle))
        for n in both[:20]:
            found.append(f"{n} is defined by the oracle, {oracle[n]}, and by {f}" + (f"({got[n]})" if got[n] else ""))
        if len(both) > 20:
            found.append(f"... and {len(both) - 20} more names of {f}")
    if not read:
        raise Failed("no other file of the link was found")
    want, traced, sources, unused = set(exported(oracle)), None, None, None
    us = units(a.commands, files if a.link_deps else None, want) if a.commands else []
    callers_, objects = [], set()
    if a.commands:
        sources = len(us)
        side = Owner(a)
        for u in us:
            # a function local to its file can take the binding's call only where the binding is compiled
            for n in sorted((u.defines if side.of(u.source) == "binding" else u.defines - u.local) & set(oracle)):
                found.append(f"{n}, an exported name of the oracle, is defined in what {u.source} compiles (it or a header it includes)")
        callers_, used, objects = callers(a, us, want); unused = sorted(want - used)
        if a.starts:   # C, C++ and Go; the other lanes load the harness's own library, which starts every module that has an export
            linked = [x for x in a.oracle_archive if os.path.realpath(x) in files]   # another lean_lib may export the same names
            if not linked or not used <= set(exported(oracle_names(linked))):   # no linker's list, and the link line names one inside another word
                linked = a.oracle_archive
            found = [f"{NOT_STARTED}{m} is not started, and the binding calls its {n}: constants of that module would stay 0, and nothing would say so. "
                     f"Name {m} under INIT_MODULES in the fuzz directory's CMakeLists.txt" for m, n in not_started(linked, used, starts).items()] + found
    no_backslash(d for d in (*a.binding, a.impl, a.build) if d)   # after the lists are read
    if a.trace:
        with open(a.trace, encoding="utf-8", errors="surrogateescape") as f:
            said = re.findall(r"^(?:\S*ld\S*: )?(.+?)(?:\(([^()]*)\))?: (?:\w+ )?(definition of|reference to) (\S+)$", f.read(), re.M)
        seen, calls, impl, met = set(), 0, names(a.impl_archive) if a.impl_archive else {}, set()
        for path, member, what, n in said:
            if n in impl and what == "definition of":
                p = os.path.realpath(os.path.join(a.link_dir, path)); met.add(p)
                if p != os.path.realpath(a.impl_archive):
                    found.append(f"the linker met a definition of the implementation's {n} in {p}" + (f"({member})" if member else "")
                                 + f", which is not {os.path.basename(a.impl_archive)}, the archive that the harness built from its sources")
            if n not in want:
                continue
            p = os.path.realpath(os.path.join(a.link_dir, path))
            if what == "reference to":
                calls += 1
                if p not in own and p not in objects and not (a.crate and re.match(re.escape(a.crate) + r"[.-]", os.path.basename(p))):
                    callers_.append(f"{n}, an exported name of the oracle, is called by {p}" + (f"({member})" if member else "")
                                    + ", which is not the binding's: the oracle would serve the implementation's call too")
                continue
            seen.add(n)
            if p not in own:
                found.append(f"the linker met a definition of the oracle's {n} in {p}" + (f"({member})" if member else ""))
        if not seen:
            raise Failed("the linker reports no definition of any exported name of the oracle")
        if not calls and not found and not callers_:
            raise Failed("the linker reports no reference to any exported name of the oracle")
        if impl and os.path.realpath(a.impl_archive) not in met and not found:
            raise Failed(f"the linker takes nothing from {a.impl_archive}, the archive that the harness built from the implementation's sources")
        traced = len(seen)
    if a.crate:
        callers_ += [f"{n}, an exported name of the oracle, is declared as an external function in {f}: the oracle would serve the "
                     "implementation's call too" for n, f in rust_externs(a.impl, want)]
    found += callers_
    with open(a.json, "w") as f:
        json.dump({"oracle_names": len(oracle), "exports": len(exported(oracle)), "files_compared": read,
                   "inputs": "the linker's list" if a.link_deps else "every file of the build", "link_line_read": bool(words), "traced": traced, "sources_read": sources,
                   "not_used": unused, "skipped": skipped, "common": len(found)}, f)
    for l in dict.fromkeys(found):
        print(l)
        if a.findings:
            with open(a.findings, "a", encoding="utf-8", errors="replace") as f:
                f.write(l + "\n")
    return 1 if found else 0


def kind_or_none(path):
    try:
        return kind(path)
    except OSError:
        return "?"   # not readable: compare says so


def rustlink(a, command):
    """Links, then compares. The exit status is the linker's own if that fails."""
    exports, tmp = exported(oracle_names(a.oracle_archive)), a.json + ".link"
    os.makedirs(tmp)
    a.link_txt, a.link_dir, a.link_deps, a.trace = f"{tmp}/link.txt", os.getcwd(), f"{tmp}/link.d", f"{tmp}/trace.txt"
    try:
        a.binary = command[len(command) - 1 - command[::-1].index("-o") + 1]
    except (ValueError, IndexError):
        raise Failed("rustc's link line names no output") from None
    with open(a.link_txt, "w", encoding="utf-8", errors="surrogateescape") as f:
        f.write(shlex.join(command[1:]) + "\n")
    p = subprocess.run(command + ["-Xlinker", f"--dependency-file={a.link_deps}"] + [w for n in exports for w in ("-Xlinker", f"--trace-symbol={n}")],
                       stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="surrogateescape")
    with open(a.trace, "w", encoding="utf-8", errors="surrogateescape") as f:
        f.write(p.stdout)
    if p.returncode:
        sys.stderr.write(p.stdout.encode("utf-8", "replace").decode()); return p.returncode
    return compare(a)


def main():
    argv, command = sys.argv[1:], []
    if "--" in argv:
        k = argv.index("--"); argv, command = argv[:k], argv[k + 1:]
    ap = argparse.ArgumentParser(description="compares the oracle's C names with those of the rest of the fuzz binary")
    ap.add_argument("mode", choices=["exports", "compare", "rustlink", "shared"])
    ap.add_argument("--oracle-archive", action="append", default=[])
    ap.add_argument("--tree", action="append", default=[])
    ap.add_argument("--binding", action="append", default=[])
    for x in ("--lean", "--binary", "--link-txt", "--link-dir", "--link-deps", "--trace", "--commands", "--sysroot", "--json", "--findings",
              "--impl", "--build", "--crate", "--impl-archive"):
        ap.add_argument(x)
    ap.add_argument("--starts", action="store_true", help="also: fv_oracle_init starts each module whose exports the binding calls")
    a = ap.parse_args(argv)
    try:
        if a.mode == "exports":
            print("\n".join(exported(oracle_names(a.oracle_archive)))); return 0
        if a.mode == "shared":
            left, n = bound(a.oracle_archive[0])
            print(", ".join(left[:5]) if left else f"{n} functions bound"); return 1 if left else 0
        if a.mode == "rustlink":
            return rustlink(a, command)
        return compare(a)
    except (Failed, OSError, ValueError, KeyError, struct.error) as e:
        print(e, file=sys.stderr)
        if a.findings:
            with open(a.findings, "a", encoding="utf-8", errors="replace") as f:
                f.write(f"the check failed: {e}\n")
        return 2


if __name__ == "__main__":
    sys.exit(main())
