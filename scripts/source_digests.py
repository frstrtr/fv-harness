#!/usr/bin/env python3
"""The sources a fuzz campaign builds and runs, by sha256: one implementation for fuzz/run_fuzz.sh (which records
them in fuzz.json before the build and checks them again before the verdict) and for formal_task.py CLOSE (which
closes only when they are unchanged).

Rules:
- every regular file under the directory is recorded, whatever its name (a source in a subdirectory called build,
  target or __pycache__, a .pyc file, a file named like a generated directory);
- only exact paths are left out: the ones given with --exclude (the campaign's persisted corpus, which the campaign
  itself writes), and only when they lie inside the directory;
- anything that is neither a regular file nor a directory (a symbolic link, a FIFO, a socket, a device) is refused,
  and so is a directory that is itself a link, or a directory that cannot be read: the record would not say what was
  built.

CLI: source_digests.py --impl-dir DIR --binding-dir DIR [--exclude PATH]... prints
  {"impl_dir", "impl": {rel: sha256}, "binding_dir", "binding": {rel: sha256}, "excluded": [abs], "refused": [...]}
with the directories as physical paths; exit 0 when nothing is refused and both directories exist, else 2.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import stat
import sys


def physical(d: str) -> str:
    return os.path.realpath(d)


def source_list(d: str, exclude: list[str] | tuple = ()) -> tuple[dict, list]:
    """({relative path: sha256} of every regular file under d, [refusal reasons]). d must be a plain directory."""
    files, refused = {}, []
    if os.path.islink(d):
        return files, [f"{d}: the directory is a symbolic link"]
    if not os.path.isdir(d):
        return files, [f"{d}: not a directory"]
    root = physical(d)
    ex = {physical(e) for e in exclude}

    def err(e: OSError):
        refused.append(f"{e.filename}: cannot be read ({e.strerror})")

    for cur, dirs, names in os.walk(root, onerror=err):
        keep = []
        for x in sorted(dirs):
            p = os.path.join(cur, x)
            if p in ex:
                continue
            if os.path.islink(p):
                refused.append(f"{os.path.relpath(p, root)}: a symbolic link (to a directory)")
            else:
                keep.append(x)
        dirs[:] = keep
        for x in sorted(names):
            p = os.path.join(cur, x)
            if p in ex:
                continue
            rel = os.path.relpath(p, root)
            try:
                m = os.lstat(p).st_mode
            except OSError as e:
                refused.append(f"{rel}: cannot be read ({e.strerror})")
                continue
            if stat.S_ISLNK(m):
                refused.append(f"{rel}: a symbolic link")
            elif not stat.S_ISREG(m):
                refused.append(f"{rel}: not a regular file")
            else:
                try:
                    with open(p, "rb", opener=lambda f, fl: os.open(f, fl | os.O_NOFOLLOW)) as fh:
                        files[rel] = hashlib.sha256(fh.read()).hexdigest()
                except OSError as e:
                    refused.append(f"{rel}: cannot be read ({e.strerror})")
    return files, refused


def record(impl_dir: str, binding_dir: str, exclude: list[str]) -> dict:
    out = {"impl_dir": physical(impl_dir), "binding_dir": physical(binding_dir)}
    refused = []
    for side, d in (("impl", impl_dir), ("binding", binding_dir)):
        out[side], r = source_list(d, exclude)
        refused += [f"{side}: {x}" for x in r]
    roots = (out["impl_dir"], out["binding_dir"])
    out["excluded"] = sorted({physical(e) for e in exclude if any(physical(e).startswith(r + os.sep) for r in roots)})
    out["refused"] = refused
    return out


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--impl-dir", required=True)
    ap.add_argument("--binding-dir", required=True)
    ap.add_argument("--exclude", action="append", default=[])
    a = ap.parse_args()
    rec = record(a.impl_dir, a.binding_dir, a.exclude)
    print(json.dumps(rec, sort_keys=True))
    return 2 if rec["refused"] else 0


if __name__ == "__main__":
    sys.exit(main())
