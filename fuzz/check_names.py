"""check_names.py — no C name of the Lean oracle is also a C name of anything else in the fuzz binary.

The campaign calls the oracle and the implementation as two C functions. If both sides define one name, the link can
succeed and use one function for both calls (an inline or weak function; a name in a shared library, on either side), and
the campaign then compares a function with itself. Called by run_fuzz.sh after its own link and before any input runs.

  check_names.py exports --oracle-archive A...
      the exported C names of the archives, one per line (not the names Lean makes itself), for the link's --trace-symbol
  check_names.py compare --oracle-archive A... --lean DIR --binary BIN [--link-txt F --link-dir D]
                 [--link-deps F --trace F | --tree DIR...] [--commands F] [--sysroot DIR] --json OUT
  check_names.py rustlink --oracle-archive LIB.so --lean DIR --json OUT --findings F -- LINKER ARGS...

compare reads, in five ways that do not rest on one another:
  1. the link line: an option that lets two definitions pass or that renames a symbol is refused;
  2. the names (nm): every external name that the oracle's archives define, against those of every other file of the
     link (--link-deps, the linker's own list; without it every object, archive and library below the --tree directories);
  3. the same against every library that the loader maps with the binary (its own list, nothing of the binary runs);
  4. the linker's own report (--trace) of where it met a definition of each exported name;
  5. what each C and C++ source of the link defines, from the compiler's output before any optimisation (--commands): an
     inline function that the compiler puts into all its callers leaves no name in the object, so 2 and 4 cannot see it,
     and the binding's call of the oracle has become the implementation's code.
Lean's own files (--lean) are left out of 2 and 3: the gate's stage spec_code compares the exports with them.

rustlink is the linker of the Rust fuzz target (rustc's -C linker, set by check_expansion.py's rustc mode): it runs LINKER with
the oracle's exports traced and the inputs listed, then makes readings 1 to 4 while rustc's object files are still there;
the oracle is the shared library here. Reading 5 is not needed: Rust emits an exported function also where it inlines it,
and no optimisation at link time is let through. Findings go to F, and the link fails.

Not seen: a library that the implementation opens while it runs (dlopen).

Exit 0: nothing in common; 1: findings, one a line; 2: the check could not be made (never read as "nothing").
"""
import argparse
import json
import os
import re
import shlex
import struct
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from check_expansion import Failed, depfile_paths, language_x, plain, run   # noqa: E402

LEANS_OWN = re.compile(r"(?:l_|lp_|lean_|initialize_|_)")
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
    """"elf", "elf-shared", "archive" or None (no object code)."""
    with open(path, "rb") as f:
        h = f.read(64)
    if h[:4] == b"\x7fELF" and len(h) == 64:
        return "elf-shared" if struct.unpack("<H" if h[5] == 1 else ">H", h[16:18])[0] == 3 else "elf"
    return "archive" if h[:8] in (b"!<arch>\n", b"!<thin>\n") else None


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
    return [m.group(1) for m in re.finditer(r"^\s+(?:\S+ => )?(/\S.*?) \(0x[0-9a-f]+\)$", p.stdout, re.M)]


def bodies(commands, objects):
    """[(source, the C names it defines)] of the compile commands whose object is in the link (objects; None: every one
    that was made). The same command, asked for the compiler's intermediate code with no pass run: an inline function that
    is called is still there."""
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
        ir = run(plain(args) + ["-S", "-emit-llvm", "-Xclang", "-disable-llvm-passes", "-o", "-"], cwd).decode("utf-8", "replace")
        got = {m.group(1) or m.group(2) for m in re.finditer(r'^define\b[^@\n]*@(?:"([^"]*)"|([-\w.$]+))\(', ir, re.M)}
        got |= {m.group(1) or m.group(2) for m in re.finditer(r'^@(?:"([^"]*)"|([-\w.$]+)) = [^\n]*?\b(?:alias|ifunc)\b', ir, re.M)}
        out.append((os.path.realpath(os.path.join(cwd, src)), {n.removeprefix("\\01") for n in got}))
    if not out or not any(n for _, n in out):
        raise Failed("no source of the link could be read for the functions it defines")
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
    words = []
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
        files = depfile_paths(a.link_deps, a.link_dir)
        if not own & files:
            raise Failed("the linker's list of its inputs names no archive of the oracle")
    else:
        files = {os.path.realpath(os.path.join(d, x)) for t in a.tree for d, _, xs in os.walk(t) for x in xs
                 if os.path.isfile(os.path.join(d, x))}
    read, system = 0, ("/usr/", "/lib", *([os.path.realpath(a.sysroot) + os.sep] if a.sysroot else []))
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
        both = sorted(set(got) & set(oracle))
        for n in both[:20]:
            found.append(f"{n} is defined by the oracle, {oracle[n]}, and by {f}" + (f"({got[n]})" if got[n] else ""))
        if len(both) > 20:
            found.append(f"... and {len(both) - 20} more names of {f}")
    if not read:
        raise Failed("no other file of the link was found")
    traced = None
    if a.trace:
        with open(a.trace, encoding="utf-8", errors="surrogateescape") as f:
            said = re.findall(r"^(?:\S*ld\S*: )?(.+?)(?:\((.*?)\))?: (?:\w+ )?definition of (\S+)$", f.read(), re.M)
        want, seen = set(exported(oracle)), set()
        for path, member, n in said:
            if n not in want:
                continue
            seen.add(n)
            p = os.path.realpath(os.path.join(a.link_dir, path))
            if p not in own:
                found.append(f"the linker met a definition of the oracle's {n} in {p}" + (f"({member})" if member else ""))
        if not seen:
            raise Failed("the linker reports no definition of any exported name of the oracle")
        traced = len(seen)
    sources = None
    if a.commands:
        read_ = bodies(a.commands, files if a.link_deps else None); sources = len(read_)
        for src, got in read_:
            for n in sorted(got & set(oracle)):
                found.append(f"{n}, an exported name of the oracle, is defined in what {src} compiles (it or a header it includes)")
    with open(a.json, "w") as f:
        json.dump({"oracle_names": len(oracle), "exports": len(exported(oracle)), "files_compared": read,
                   "inputs": "the linker's list" if a.link_deps else "every file of the build", "link_line_read": bool(words), "traced": traced, "sources_read": sources,
                   "common": len(found)}, f)
    for l in dict.fromkeys(found):
        print(l)
        if a.findings:
            with open(a.findings, "a", encoding="utf-8", errors="replace") as f:
                f.write(l + "\n")
    return 1 if found else 0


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
    ap.add_argument("mode", choices=["exports", "compare", "rustlink"])
    ap.add_argument("--oracle-archive", action="append", default=[])
    ap.add_argument("--tree", action="append", default=[])
    for x in ("--lean", "--binary", "--link-txt", "--link-dir", "--link-deps", "--trace", "--commands", "--sysroot", "--json", "--findings"):
        ap.add_argument(x)
    a = ap.parse_args(argv)
    try:
        if a.mode == "exports":
            print("\n".join(exported(oracle_names(a.oracle_archive)))); return 0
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
