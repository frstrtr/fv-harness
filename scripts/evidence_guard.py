#!/usr/bin/env python3
"""evidence_guard.py PATH... — refuse pre-sign rehearsal material in evidence, a PR body or a release copy.

Nothing from the pre-sign rehearsal (tests/presign_rehearsal.sh: locks signed by a one-time key) is countable, so
nothing from it may be kept as evidence: every evidence copy, PR body and release copy is checked with this first.
Each PATH is a file or a directory (walked; links are not followed). Refused, with the file and the reason:
  - a JSON document whose top level has a "rehearsal" value other than null (a rehearsal's closure.json, verdict.json
    or fuzz.json), or a state.json in state REHEARSED;
  - a line that starts with "REHEARSAL — NOT COUNTABLE" (the first line of a rehearsal's closure.md);
  - a line that starts with "PRESIGN-REHEARSAL " (the runner's banner, the first line of each of its logs);
  - a file under a directory named presign-rehearsal.* (the runner's root).
Exit 0: nothing found; 1: refused (each finding printed); 2: usage or a path that does not exist.
"""
import json
import os
import pathlib
import sys

MARKS = ("REHEARSAL — NOT COUNTABLE", "PRESIGN-REHEARSAL ")


def check_file(p: pathlib.Path) -> list[str]:
    found = []
    if any(part.startswith("presign-rehearsal.") for part in p.parts):
        found.append("inside a pre-sign rehearsal root")
    try:
        data = p.read_bytes()
    except OSError as e:
        return found + [f"unreadable ({e.strerror})"]
    text = data.decode("utf-8", "replace")
    for n, line in enumerate(text.splitlines(), 1):
        if line.lstrip("﻿").startswith(MARKS):
            found.append(f"line {n}: {line[:80]}")
            break
    if text.lstrip()[:1] in "{[":
        try:
            doc = json.loads(text)
        except ValueError:
            doc = None
        if isinstance(doc, dict):
            if doc.get("rehearsal") is not None:
                found.append(f"JSON \"rehearsal\": {json.dumps(doc['rehearsal'])[:80]}")
            if doc.get("state") == "REHEARSED":
                found.append("state REHEARSED")
    return found


def main(argv: list[str]) -> int:
    if not argv:
        print(__doc__.strip().splitlines()[0], file=sys.stderr)
        return 2
    bad = 0
    for a in argv:
        root = pathlib.Path(a)
        if not root.exists() and not root.is_symlink():
            print(f"evidence_guard: no such path: {a}", file=sys.stderr)
            return 2
        files = [root] if not root.is_dir() or root.is_symlink() else \
            [pathlib.Path(d) / f for d, _, fs in os.walk(root) for f in sorted(fs)]
        for f in files:
            if f.is_symlink() or not f.is_file():
                continue
            for why in check_file(f):
                print(f"REFUSED {f}: {why}")
                bad += 1
    if bad:
        print(f"evidence_guard: {bad} finding(s): pre-sign rehearsal material is never evidence")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
