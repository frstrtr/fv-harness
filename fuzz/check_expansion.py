#!/usr/bin/python3 -I
"""check_expansion.py -- refuses project code that the fuzz build expands differently from a release build.

The second half of check_fuzz_only.py, which is a check of words and cannot see a name made by token pasting or passed to
cfg through a macro argument. Here the compiler expands each source twice: with the command of the configured fuzz build,
and with that command minus the sanitizers, the coverage and the fuzzing names. Any difference in the project's own code is
refused. run_fuzz.sh calls it in the build jail, before the campaign starts. Control c177.

  check_expansion.py c --commands compile_commands.json --own DIR... [--vendored FILE]...
      Every command whose object the build made, with clang -E. Compared: the lines of files under an --own directory, whatever
      name a #line directive gives them; not the --vendored harness files, which hold sanitizer tests by design.
      (check_fuzz_only.py refuses the GNU line markers that could hide code from this.)
  check_expansion.py rustc --out DIR --own DIR... -- RUSTC ARGS...
      As cargo's RUSTC_WRAPPER: for a crate whose main source lies under an --own directory, rustc -Zunpretty=expanded, the whole
      crate; then, and for any other crate, the compiler as asked. DIR/compared names each crate, DIR/findings what differs.

Both expansions keep NDEBUG, the optimisation level, and Rust's debug assertions and overflow checks as the fuzz build sets
them, so debug_assert! and assert are no difference. cfg(debug_assertions) is refused by check_fuzz_only.py where it is
written out; made by a macro, neither check sees it. Not seen either: a test at run time, dependency crates, headers elsewhere.

Prints one line per finding and exits 1 if there is any, 0 if none, 2 if an expansion failed or nothing was compared.
"""
import argparse
import json
import os
import re
import shlex
import subprocess
import sys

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


def c_mode(a):
    own, vendored = [os.path.realpath(d) for d in a.own], {os.path.realpath(v) for v in a.vendored}
    try:
        with open(a.commands, encoding="utf-8") as f:
            commands = json.load(f)
    except (OSError, ValueError) as e:
        raise Failed(f"no list of compile commands from the configured build: {e}") from None
    found, seen, lines = [], 0, 0
    for c in commands:
        args, cwd, src = c.get("arguments") or shlex.split(c["command"]), c["directory"], c["file"]
        made = c.get("output") or next((args[i + 1] for i, x in enumerate(args[:-1]) if x == "-o"), None)
        if not made or not os.path.exists(os.path.join(cwd, made)) or src.endswith(".s"):   # .s is not preprocessed
            continue
        fuzz = plain(args)
        try:
            x, y = (own_lines(run(v + ["-E"], cwd), cwd, src, own, vendored) for v in (fuzz, without_sanitizers(fuzz)))
        except Failed as e:
            raise Failed(f"{os.path.basename(src)}: {e}") from None
        seen += 1; lines += len(x)
        found += [f for f in report(x, y) if f not in found]
    if not lines:
        raise Failed(f"no line of the project's own code in {seen} expanded source(s)")
    print("\n".join(found) if found else f"{seen} source(s) expanded twice, {lines} line(s) of the project's own code, no difference")
    return 1 if found else 0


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


def rustc_mode(a, command):
    args = command[1:]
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
    os.execvp(command[0], command)


def main():
    argv, command = sys.argv[1:], []
    if "--" in argv:
        k = argv.index("--"); argv, command = argv[:k], argv[k + 1:]
    ap = argparse.ArgumentParser(description="refuses project code that the fuzz build expands differently")
    ap.add_argument("mode", choices=["c", "rustc"])
    ap.add_argument("--commands")
    ap.add_argument("--out")
    ap.add_argument("--own", action="append", default=[])
    ap.add_argument("--vendored", action="append", default=[])
    a = ap.parse_args(argv)
    try:
        return c_mode(a) if a.mode == "c" else rustc_mode(a, command)
    except Failed as e:
        print(e, file=sys.stderr); return 2


if __name__ == "__main__":
    sys.exit(main())
