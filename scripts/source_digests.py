#!/usr/bin/env python3
"""The sources a fuzz campaign builds and runs, by sha256: one implementation for fuzz/run_fuzz.sh (which records
them in fuzz.json before the build and checks them again before the verdict) and for formal_task.py CLOSE (which
closes only when they are unchanged).

Rules:
- every regular file under the directory is recorded, whatever its name (a source in a subdirectory called build,
  target or __pycache__, a .pyc file, a file named like a generated directory);
- the corpus (--exclude: the campaign's persisted corpus, which the campaign itself writes) is left out only for its
  content-named files: a file named by the SHA-1 of its content, alone or after an artifact prefix (libFuzzer's or the harness's,
  e.g. `crash-`, `w2-crash-`, `mismatch-`, `retain-candidate-...`), is bound by its name (up to SHA-1 collisions). Any other
  corpus file (a seed, or a header a binding could include) is recorded like a source;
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
import re
import stat
import sys


def physical(d: str) -> str:
    return os.path.realpath(d)


def file_sha256(p: str) -> str | None:
    """sha256 of the regular file p, or None. Opened without following a link and without blocking (a FIFO put in its
    place after the lstat would otherwise hang the read), checked to be a regular file on the open descriptor, and
    hashed in chunks."""
    try:
        fd = os.open(p, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except OSError:
        return None
    try:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            return None
        os.set_blocking(fd, True)
        h = hashlib.sha256()
        while chunk := os.read(fd, 1 << 20):
            h.update(chunk)
        return h.hexdigest()
    except OSError:
        return None
    finally:
        os.close(fd)


def content_named(name: str, sha1: str) -> bool:
    """True iff name is the SHA-1 of the content, alone or after a lowercase artifact prefix ending in '-'."""
    return name == sha1 or (name.endswith("-" + sha1) and re.fullmatch(r"[a-z0-9][a-z0-9-]*-", name[:-40]) is not None)


def file_sha1(p: str) -> str | None:
    try:
        fd = os.open(p, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except OSError:
        return None
    try:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            return None
        os.set_blocking(fd, True)
        h = hashlib.sha1()
        while chunk := os.read(fd, 1 << 20):
            h.update(chunk)
        return h.hexdigest()
    except OSError:
        return None
    finally:
        os.close(fd)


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
        in_corpus = any(cur == e or cur.startswith(e + os.sep) for e in ex)
        keep = []
        for x in sorted(dirs):
            p = os.path.join(cur, x)
            if os.path.islink(p):
                refused.append(f"{os.path.relpath(p, root)}: a symbolic link (to a directory)")
            else:
                keep.append(x)
        dirs[:] = keep
        for x in sorted(names):
            p = os.path.join(cur, x)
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
                if in_corpus:
                    h1 = file_sha1(p)
                    if h1 is not None and content_named(x, h1):
                        continue   # bound by its name
                h = file_sha256(p)
                if h is None:
                    refused.append(f"{rel}: not a regular file when opened, or cannot be read")
                else:
                    files[rel] = h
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
