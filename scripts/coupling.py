#!/usr/bin/env python3
"""The signed binding: spec/coupling.pins in the locked project, so the spec owner's signature covers the binding.

One implementation for fuzz/run_fuzz.sh (COUPLE, before any build), formal_task.py CLOSE (again, from the signed bytes) and
scripts/coupling_pins.sh (which prints a section). The file holds one section per binding, since one spec may serve
several languages. "#" starts a comment line:

  binding LANG TARGET           starts a section; LANG TARGET is unique in the file
  file PATH SHA256              a file of the fuzz directory (binding, classes, fv.toml, build files, named seeds)
  cmake_arg NAME VALUE          a CMake definition the campaign is given; an absolute path in VALUE is written {KIND:SHA256},
                                its content's digest, so the pin does not depend on where the host keeps it
  KEY VALUE, cache_file F SHA   what a TON-TVM campaign couples to (code_hash, emulator_sha256, ...)

Every file of the binding record (source_digests.py "binding") must be pinned, and nothing else may be: the record leaves
out corpus files named by their content. A file that the spec lock itself lists is signed already and needs no line.

States: "signed" (all of it); "partial" (some of it, "uncovered" names the rest): a TON-TVM file from before the sections,
or a CMake definition from the site's own FV_CMAKE_ARGS with no line; "none" (no file, or no section for this binding);
"mismatch" ("problems" says where): never coupled and never closed, whatever reason is given.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import pathlib
import re
import sys

PINS = "spec/coupling.pins"
SHA = re.compile(r"[0-9a-f]{64}")
OLD_FILES = ("binding.py", "classes.py", "fv.toml")   # what a TON-TVM pin file without sections names


def cmake_pins(args: list) -> list[tuple[str, str, str]]:
    """[(NAME, VALUE with paths as digests, source)] of fuzz.json's cmake_args."""
    out = []
    for c in args or []:
        m = re.fullmatch(r"-D([A-Za-z_][A-Za-z0-9_]*)(?::[A-Z]+)?=(\S*)", c["arg"])
        name, val = (m.group(1), m.group(2)) if m else (c["arg"], "")
        dig = {p["path"]: "{%s:%s}" % (p["kind"], p["sha256"]) for p in c.get("paths") or []}
        out.append((name, ";".join(dig.get(v, v) for v in val.split(";")) or "{empty}", c.get("source", "")))
    return out


def describe(arg: str) -> dict:
    """A --cmake-arg as fuzz/run_fuzz.sh records it: each absolute path in the value with the digest of its content."""
    if not re.fullmatch(r"-D[A-Za-z_][A-Za-z0-9_]*(?::[A-Z]+)?=\S*", arg):
        raise SystemExit(f"coupling: '{arg}' is not one -DNAME=VALUE")
    paths = []
    for v in arg.split("=", 1)[1].split(";"):
        p = pathlib.Path(v)
        if v.startswith("/") and p.is_file():
            paths.append({"path": v, "kind": "file", "sha256": hashlib.sha256(p.read_bytes()).hexdigest()})
        elif v.startswith("/") and p.is_dir():   # as: find . -type f | LC_ALL=C sort | xargs sha256sum | sha256sum
            names = sorted(os.fsencode(os.path.relpath(os.path.join(d, f), v)) for d, _, fs in os.walk(v) for f in fs
                           if not os.path.islink(os.path.join(d, f)) and os.path.isfile(os.path.join(d, f)))
            text = b"".join(hashlib.sha256((p / os.fsdecode(n)).read_bytes()).hexdigest().encode() + b"  ./" + n + b"\n" for n in names)
            paths.append({"path": v, "kind": "dir_manifest", "sha256": hashlib.sha256(text).hexdigest()})
        elif v.startswith("/"):
            raise SystemExit(f"coupling: {v} in '{arg}' does not exist")
    return {"arg": arg, "source": "cli", "paths": paths}


def content_named(p: str) -> bool:
    """A corpus file named by the SHA-1 of its content (source_digests.content_named, the same rule)."""
    try:
        sha1 = hashlib.sha1(pathlib.Path(p).read_bytes()).hexdigest()
    except OSError:
        return False
    n = os.path.basename(p)
    return n == sha1 or (n.endswith("-" + sha1) and re.fullmatch(r"[a-z0-9][a-z0-9-]*-", n[:-40]) is not None)


def binding_files(src: dict, project: str, locked: dict) -> dict:
    """{path: sha256} a section must pin: the binding record without the files the lock lists, and the implementation's if its
    directory lies inside the fuzz directory (the implementation is recorded, not signed). An implementation directory that
    is the fuzz directory, or that contains it, leaves nothing out. A campaign with its corpus
    elsewhere records every file of corpus/ here: the content-named ones are left out all the same."""
    base, impl, proj = (os.path.realpath(p) for p in (src["binding_dir"], src["impl_dir"], project))
    inside, out = impl.startswith(base + os.sep), {}
    for rel, h in (src.get("binding") or {}).items():
        p = os.path.join(base, rel)
        if inside and p.startswith(impl + os.sep):
            continue
        if p.startswith(proj + os.sep) and locked.get(os.path.relpath(p, proj)) == h:
            continue
        if rel.startswith("corpus/") and content_named(p):
            continue
        out[rel] = h
    return out


def all_locked(src: dict, project: str, locked: dict) -> bool:
    """The spec lock lists every file of the binding record, and there is one."""
    base, proj, rec = os.path.realpath(src["binding_dir"]), os.path.realpath(project), src.get("binding") or {}
    return bool(rec) and all(locked.get(os.path.relpath(os.path.join(base, rel), proj)) == h for rel, h in rec.items())


def parse(data: bytes) -> tuple[dict, list[str]]:
    """({(LANG, TARGET): [fields of each line]}, problems); a file without sections is under the key None."""
    sections, cur, bad = {}, None, []
    for n, line in enumerate(data.decode("utf-8", errors="replace").splitlines(), 1):
        f = line.split()
        if not f or f[0].startswith("#"):
            continue
        if f[0] == "binding":
            if len(f) != 3:
                bad.append(f"line {n}: 'binding' needs LANG and TARGET"); continue
            cur = (f[1], f[2])
            if cur in sections:
                bad.append(f"line {n}: the section {f[1]} {f[2]} twice")
            sections.setdefault(cur, [])
        else:
            sections.setdefault(cur, []).append(f)
    if None in sections and len(sections) > 1:
        bad.append("lines before the first 'binding' line")
    return sections, bad


def evaluate(data: bytes | None, lang: str, target: str, src: dict, project: str, locked: dict, cmake_args: list,
             facts: dict | None, cache: dict | None) -> dict:
    """facts: {key: value as used} of a TON-TVM campaign, cache its {name: sha256}; None at CLOSE, where those lines were
    checked by the campaign under this very file (CLOSE compares the file's digest)."""
    files, args = binding_files(src, project, locked), cmake_pins(cmake_args)
    res = {"state": "none", "section": f"{lang} {target}", "file_sha256": hashlib.sha256(data).hexdigest() if data is not None else None,
           "checked": [], "uncovered": [], "problems": []}
    everything = sorted(files) + [f"cmake_arg {n}" for n, _, _ in args]
    if data is None:
        # Only the lock can stand for a section. An empty list for any other reason (nothing recorded) is not a signature.
        if not args and lang != "ton-tvm" and all_locked(src, project, locked):
            res["state"] = "signed"
        else:
            res["uncovered"] = everything or sorted(src.get("binding") or {}) or ["no file recorded"]
        return res
    sections, bad = parse(data)
    old = lang == "ton-tvm" and None in sections
    lines = sections.get(None if old else (lang, target))
    if None in sections and lang != "ton-tvm":
        bad.append("lines outside a 'binding' section")
    if lines is None and not bad:
        res["uncovered"] = everything
        return res
    bad += [f"{k!r}: a file name with whitespace, which spec/coupling.pins cannot name; rename the file" for k in sorted(files) if spaced(k)]
    want, used = facts or {}, []   # used: facts that differ and unknown keys, after the files in the message
    seen, pinned, pargs, pcache = set(), {}, {}, {}
    for f in lines or []:
        key, vals = f[0], f[1:]
        name = key
        if key == "file" and not old:
            if len(vals) != 2 or not SHA.fullmatch(vals[1]):
                bad.append(f"'{' '.join(f)[:80]}': file needs PATH SHA256"); continue
            name = f"file {vals[0]}"; pinned[vals[0]] = vals[1]
        elif key == "cmake_arg" and not old:
            if len(vals) != 2:
                bad.append(f"'{' '.join(f)[:80]}': cmake_arg needs NAME VALUE"); continue
            name = f"cmake_arg {vals[0]}"; pargs[vals[0]] = vals[1]
        elif key == "cache_file" and lang == "ton-tvm":
            if len(vals) != 2 or not SHA.fullmatch(vals[1]):
                bad.append(f"cache_file '{vals[0] if vals else ''}' needs a sha256"); continue
            name = f"cache_file {vals[0]}"; pcache[vals[0]] = vals[1]
        elif old and key in OLD_FILES:
            if len(vals) != 1:
                bad.append(f"{key} has extra fields" if vals else f"{key} has no value"); continue
            pinned[key] = vals[0]
        elif lang == "ton-tvm" and (facts is None or key in want):
            if len(vals) != 1:
                bad.append(f"{key} has extra fields" if vals else f"{key} has no value"); continue
            if facts is not None and not want[key]:
                used.append(f"{key} could not be measured ({key.removesuffix('_sha256')} missing or unreadable)")
            elif facts is not None and vals[0] != want[key]:
                used.append(f"{key} pinned {vals[0][:20]}, used {want[key][:20]}")
        else:
            used.append(f"unknown key {key}"); continue
        if name in seen:
            bad.append(f"{name} twice")
        seen.add(name)
    need = {k: files[k] for k in OLD_FILES if k in files} if old else files
    for k, h in sorted(need.items()):
        if k not in pinned:
            bad.append(f"{k} not pinned")
        elif pinned[k] != h:
            bad.append(f"{k} pinned {pinned[k][:20]}, used {h[:20]}")
    bad += [f"{k} pinned, but the fuzz directory has no such file" for k in sorted(set(pinned) - set(need))]
    bad += used + [f"{k} not pinned" for k in want if k not in seen]
    left = sorted(set(files) - set(need))
    for n, v, source in args:
        if n in pargs:
            if pargs[n] != v:
                bad.append(f"cmake_arg {n} pinned {pargs[n][:40]}, used {v[:40]}")
        elif source == "site" or old:
            left.append(f"cmake_arg {n}")
        else:
            bad.append(f"cmake_arg {n} not pinned")
    bad += [f"cmake_arg {n} pinned, but not given" for n in sorted(set(pargs) - {n for n, _, _ in args})]
    if cache is not None and pcache != cache:
        bad.append(f"cache_file pins {json.dumps(pcache, sort_keys=True)[:80]} differ from the sources read {json.dumps(cache, sort_keys=True)[:80]}")
    res.update(state="mismatch" if bad else "partial" if left else "signed", checked=sorted(seen), uncovered=left, problems=bad)
    return res


def spaced(name: str) -> bool:
    return any(c.isspace() for c in name)


def section(lang: str, target: str, src: dict, project: str, locked: dict, cmake_args: list, facts: dict, cache: dict) -> str:
    odd = [k for k in sorted(binding_files(src, project, locked)) if spaced(k)]
    if odd:
        raise ValueError(f"the fuzz directory holds a file whose name has whitespace, which spec/coupling.pins cannot name: "
                         f"{odd[0]!r}" + (f" and {len(odd) - 1} more" if len(odd) > 1 else "") + "; rename it")
    out = [f"binding {lang} {target}"]
    out += [f"file {k} {h}" for k, h in sorted(binding_files(src, project, locked).items())]
    out += [f"cmake_arg {n} {v}" for n, v, _ in cmake_pins(cmake_args)]
    out += [f"{k} {v}" for k, v in facts.items()] + [f"cache_file {k} {v}" for k, v in cache.items()]
    return "\n".join(out) + "\n"


def locked_files(manifest: str) -> dict:
    return {l[66:]: l[:64] for l in pathlib.Path(manifest).read_text().splitlines() if len(l) > 66}


def main() -> int:
    ap = argparse.ArgumentParser(description="check spec/coupling.pins against a campaign, or print a section for it")
    ap.add_argument("mode", choices=("check", "section"))
    ap.add_argument("--pins", default=""); ap.add_argument("--lang", required=True); ap.add_argument("--target", required=True)
    ap.add_argument("--src", required=True, help="source_digests.py's record (a file)")
    ap.add_argument("--project", required=True); ap.add_argument("--lock", default="")
    ap.add_argument("--cmake-args", default="[]", help="fuzz.json's cmake_args"); ap.add_argument("--cmake-arg", action="append", default=[])
    ap.add_argument("--facts", default="{}"); ap.add_argument("--cache", default="{}")
    a = ap.parse_args()
    src, locked = json.loads(pathlib.Path(a.src).read_text()), locked_files(a.lock) if a.lock else {}
    rest = (a.project, locked, json.loads(a.cmake_args) + [describe(c) for c in a.cmake_arg], json.loads(a.facts), json.loads(a.cache))
    if a.mode == "section":
        try:
            sys.stdout.write(section(a.lang, a.target, src, *rest)); return 0
        except ValueError as e:
            print(f"coupling.py: {e}", file=sys.stderr); return 2
    print(json.dumps(evaluate(pathlib.Path(a.pins).read_bytes() if a.pins else None, a.lang, a.target, src, *rest), sort_keys=True))
    return 0


if __name__ == "__main__":
    sys.exit(main())
