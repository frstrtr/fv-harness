#!/usr/bin/env python3
"""runner_modes.py ROOT [--check] [--git]: the scripts the control suite executes directly (control c166).

Reads tests/harness_fv_controls/run_controls.sh, every run_*_controls.sh and multihost_controls.sh, and lists each
"$ROOT/<path>.sh" or "$ROOT/<path>.py" that stands in command position: at the start of a (backslash-joined) line or
after ; & | ( { ! $( then do else if while until time exec, with only variable assignments, env, timeout, taskset,
setsid or nice before it. A script named after bash, python3, source or "." is not executed directly and is not
listed; the sourced libraries are exempt by name. Prints one line per script: PATH FILE:LINE (its first use).

--check  also each listed script must exist and be executable in ROOT: "NOTEXEC PATH FILE:LINE" or "MISSING ...".
--git    also each listed script must have mode 100755 in ROOT's git index (git ls-files -s): "MODE <mode> PATH ...".
Exit 0 when nothing is reported, 1 when a script is reported, 2 when the list is implausibly short or lacks a
runner it must hold (the parse found nothing to check), or git cannot be read with --git.
"""
import os, re, subprocess, sys

args = sys.argv[1:]
if not args or args[0].startswith("-"):
    sys.exit("usage: runner_modes.py ROOT [--check] [--git]")
root, check, git = args[0], "--check" in args[1:], "--git" in args[1:]
CT = "tests/harness_fv_controls/"
SCAN = [CT + "run_controls.sh"] + sorted(
    CT + f for f in os.listdir(os.path.join(root, CT))
    if re.fullmatch(r"(run_[a-z]+_controls|multihost_controls)\.sh", f) and f != "run_controls.sh")
EXEMPT = {"scripts/lib.sh", CT + "lib_classes.sh", CT + "lib_sig.sh"}
MUST = {CT + "run_fuzz_controls.sh", CT + "run_js_controls.sh", CT + "run_ton_controls.sh", "fuzz/run_fuzz.sh"}
MIN = 30
TOK = re.compile(r'"\$ROOT/([A-Za-z0-9_./-]+\.(?:sh|py))"')
ASSIGN = r'[A-Za-z_][A-Za-z0-9_]*=(?:"[^"]*"|\'[^\']*\'|\S*)'
PRE = re.compile(r'(?:^|[;&|({!]|\$\(|\b(?:then|do|else|if|while|until|time|exec)\b)\s*'
                 r'(?:(?:' + ASSIGN + r'\s+)|'
                 r'(?:env(?:\s+(?:-u\s+\S+|-i|--default-signal(?:=\S+)?|' + ASSIGN + r'))*\s+)|'
                 r'(?:timeout\s+(?:-[a-z]+\s+\S+\s+|--\S+\s+)*\S+\s+)|(?:taskset\s+-c\s+\S+\s+)|'
                 r'(?:setsid\s+(?:-w\s+)?)|(?:nice\s+(?:-n\s*\S+\s+)?))*$')

found = {}
for s in SCAN:
    try:
        raw = open(os.path.join(root, s), errors="replace").read().split("\n")
    except OSError as e:
        print(f"ERROR cannot read {s}: {e.strerror}")
        sys.exit(2)
    logical, buf, start = [], "", None
    for n, l in enumerate(raw, 1):
        if start is None:
            start = n
        if l.endswith("\\"):
            buf += l[:-1] + " "
            continue
        logical.append((start, buf + l))
        buf, start = "", None
    for n, line in logical:
        if line.lstrip().startswith("#"):
            continue
        for m in TOK.finditer(line):
            if PRE.search(line[:m.start()]):
                found.setdefault(m.group(1), f"{os.path.basename(s)}:{n}")
for p in EXEMPT:
    found.pop(p, None)

bad = 0
modes = {}
if git:
    r = subprocess.run(["git", "-C", root, "ls-files", "-s", "--", *sorted(found)], capture_output=True, text=True)
    if r.returncode:
        print(f"ERROR git ls-files -s failed in {root}: {r.stderr.strip()[:200]}")
        sys.exit(2)
    for l in r.stdout.splitlines():
        meta, path = l.split("\t", 1)
        modes[path] = meta.split()[0]
for p in sorted(found):
    print(p, found[p])
    full = os.path.join(root, p)
    if check and not os.path.isfile(full):
        print("MISSING", p, found[p]); bad = 1
    elif check and not os.access(full, os.X_OK):
        print("NOTEXEC", p, found[p]); bad = 1
    if git and modes.get(p) != "100755":
        print("MODE", modes.get(p, "untracked"), p, found[p]); bad = 1
if len(found) < MIN or not MUST <= set(found):
    print(f"ERROR the parse found {len(found)} scripts (want at least {MIN}); missing runners: "
          f"{' '.join(sorted(MUST - set(found))) or 'none'}")
    sys.exit(2)
sys.exit(bad)
