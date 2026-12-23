#!/usr/bin/env python3
"""evidence_guard.py PATH... — refuse pre-sign rehearsal, development-run and draft-check material in evidence, a PR body or a release copy.

Nothing from the pre-sign rehearsal (tests/presign_rehearsal.sh: locks signed by a one-time key) is countable, so
nothing from it may be kept as evidence: every evidence copy, PR body and release copy is checked with this first.
Each PATH is a file or a directory (walked; links are not followed). Refused, with the file and the reason:
  - a JSON document whose top level has a "rehearsal" value other than null (a rehearsal's closure.json, verdict.json
    or fuzz.json), or a state.json in state REHEARSED;
  - a line that starts with "REHEARSAL — NOT COUNTABLE" (the first line of a rehearsal's closure.md);
  - a line that starts with "PRESIGN-REHEARSAL " (the runner's banner, the first line of each of its logs);
  - a file under a directory named presign-rehearsal.* (the runner's root);
  - an allowed_signers line for a rehearsal principal (rehearsal-ID@fv-harness), a signer-pins file that starts
    "# PRE-SIGN REHEARSAL", and every SSH signature (*.sig) in a directory that holds such a file: a rehearsal's
    locks copied elsewhere;
  - a development run's bundle (formal_task.py under FV_DEV_HARNESS): a JSON document with a "development" object that
    says "countable": false, a state.json in state NOT_COUNTABLE or with a "dev_harness" record, or a line that starts
    with "DEVELOPMENT RUN — NOT COUNTABLE";
  - a draft spec check (scripts/spec_check.sh: no lock, no signature): a file under a directory named
    draft-spec-check.* (its run directory), a line that starts with "DRAFT SPEC CHECK — NOT COUNTABLE" (the first line
    of each of its logs and of its output) or "DRAFT-SPEC-CHECK " (the output's last line), or its JSON files (a
    "development" object as above).
The last line of output says how many files were checked and how many entries were passed over (links and what is
not a regular file, each named in a "SKIPPED" line).
Exit 0: nothing found, and at least one file checked under every PATH; 1: refused (each finding printed; a file that
cannot be read is a finding); 2: usage, a path that does not exist, a PATH under which no file was checked (an empty
directory, links only: nothing was checked, which is never "passes"), a directory that cannot be listed, or any other
error that stopped the check.
"""
import json
import os
import re
import pathlib
import sys

MARKS = ("DEVELOPMENT RUN — NOT COUNTABLE", "DRAFT SPEC CHECK — NOT COUNTABLE", "DRAFT-SPEC-CHECK ", "REHEARSAL — NOT COUNTABLE", "PRESIGN-REHEARSAL ", "# PRE-SIGN REHEARSAL")
PRINCIPAL = re.compile(r"^\s*rehearsal-[A-Za-z0-9._-]+@fv-harness\s")


def check_file(p: pathlib.Path) -> list[str]:
    found = []
    if any(part.startswith("presign-rehearsal.") for part in p.parts):
        found.append("inside a pre-sign rehearsal root")
    if any(part.startswith("draft-spec-check.") for part in pathlib.Path(os.path.abspath(p)).parts):
        found.append("inside a draft spec check's run")
    try:
        data = p.read_bytes()
    except OSError as e:
        return found + [f"unreadable ({e.strerror})"]
    text = data.decode("utf-8", "replace")
    for n, line in enumerate(text.splitlines(), 1):
        if line.lstrip("﻿").startswith(MARKS):
            found.append(f"line {n}: {line[:80]}")
            break
        if PRINCIPAL.match(line):
            found.append(f"line {n}: an allowed signer of a pre-sign rehearsal ({line.split()[0][:60]})")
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
            dev = doc.get("development")
            if isinstance(dev, dict) and dev.get("countable") is False:
                found.append(f"JSON \"development\": {json.dumps(dev)[:80]}")
            if doc.get("state") == "NOT_COUNTABLE" or doc.get("dev_harness"):
                found.append("a development run's task state")
    return found


def main(argv: list[str]) -> int:
    if not argv:
        print(__doc__.strip().splitlines()[0], file=sys.stderr)
        return 2
    bad = checked = skipped = 0
    empty = []
    def stop(e):   # os.walk passes over a directory it cannot list unless told otherwise
        raise e
    for a in argv:
        root = pathlib.Path(a)
        if not root.exists() and not root.is_symlink():
            print(f"evidence_guard: no such path: {a}", file=sys.stderr)
            return 2
        files = [root] if not root.is_dir() or root.is_symlink() else \
            [pathlib.Path(d) / f for d, ds, fs in os.walk(root, onerror=stop)
             for f in sorted(fs) + sorted(x for x in ds if (pathlib.Path(d) / x).is_symlink())]   # a link to a directory: named, not entered
        reh_dirs = set()
        before = checked
        for f in files:
            if f.is_symlink() or not f.is_file():
                print(f"SKIPPED {f}: {'a link' if f.is_symlink() else 'not a regular file'}")
                skipped += 1
                continue
            checked += 1
            for why in check_file(f):
                print(f"REFUSED {f}: {why}")
                bad += 1
                if "an allowed signer of a pre-sign rehearsal" in why or "# PRE-SIGN REHEARSAL" in why:
                    reh_dirs.add(f.parent)
        for f in files:   # the signatures beside a rehearsal's signers: its lock signatures
            if f.parent in reh_dirs and f.name.endswith(".sig") and f.is_file() and not f.is_symlink():
                print(f"REFUSED {f}: a signature beside a pre-sign rehearsal's signers")
                bad += 1
        if checked == before:
            empty.append(a)
    print(f"evidence_guard: {checked} file(s) checked, {skipped} passed over (links, not regular files)")
    if bad:
        print(f"evidence_guard: {bad} finding(s): pre-sign rehearsal, development-run or draft-check material is never evidence")
        return 1
    if empty:
        print(f"evidence_guard: no file was checked under: {' '.join(empty)}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except Exception as e:   # a crash is "the check did not complete" (2), never "refused" (1)
        print(f"evidence_guard: error: {type(e).__name__}: {e}", file=sys.stderr)
        sys.exit(2)
