#!/usr/bin/env python3
"""compiled_modules.py --impl DIR --fv-toml FILE --signed yes|no: the compiled modules in a Python implementation.

Python runs risk.cpython-314-x86_64-linux-gnu.so (or risk.abi3.so, risk.so) in the place of risk.py beside it, and a directory risk/ with
a compiled __init__ (.so or .pyc) in the place of risk.py beside that directory. A campaign would then compare the compiled file, and the
source, which the reader of the PASS has before them, could say something else. Run with the campaign's own Python: which names it
loads depends on it. An extension module that another version of Python would load is only named.

- A compiled module that has a source's place is a finding, unless the binding says that it is what the project ships:
      [python]
      shipped_modules = ["risk.cpython-314-x86_64-linux-gnu.so"]     in fv.toml, a path in the implementation directory
  and fv.toml is signed with the spec (--signed, from spec/coupling.pins). Each entry must be such a file: one that is not there,
  or that stands for no source, is a finding too.
- Every other .so file is named, and every other .pyc file that Python would load. It loads none beside a .py file or an extension module of its name.

Prints a JSON list [{"file", "kind", "where", "sha256", "in_place_of"?}]; findings on stderr, one a line. Exit 0, 1 with a finding, 2 if it
cannot tell. It loads none of the files. Compiled files in __pycache__ are no question here: the campaign does not read them (control c183)."""
import argparse
import hashlib
import importlib.machinery
import json
import os
import sys
import tomllib


def look(impl, shipped, signed):
    natives = sorted(importlib.machinery.EXTENSION_SUFFIXES, key=len, reverse=True)
    suffixes = natives + importlib.machinery.BYTECODE_SUFFIXES
    out, bad, left = [], [], set(shipped)

    def stop(e):
        raise e
    for d, ds, fs in os.walk(impl, onerror=stop):
        ds[:] = sorted(x for x in ds if x != "__pycache__")
        for f in sorted(fs):
            s = next((x for x in suffixes if f.endswith(x) and len(f) > len(x)), None)
            if not s and not f.endswith(".so"):
                continue
            p = os.path.join(d, f); rel = os.path.relpath(p, impl); stem = f[:-len(s)] if s else ""; native = s in natives
            if s and not native and (stem + ".py" in fs or any(stem + x in fs for x in natives)):
                continue   # a .pyc file: Python takes the other one
            src = os.path.join(d, stem + ".py") if s else ""
            if stem == "__init__" and not os.path.isfile(src) and not os.path.samefile(d, impl):
                src = d + ".py"   # a package comes before a module of its name
            with open(p, "rb") as h:
                e = {"file": rel, "kind": "extension module" if f.endswith(".so") else "compiled module", "where": "implementation", "sha256": hashlib.file_digest(h, "sha256").hexdigest()}
            if src and os.path.isfile(src):
                e["in_place_of"] = os.path.relpath(src, impl)
                if rel not in shipped:
                    bad.append(f"{rel} has the place of {e['in_place_of']}: Python runs the compiled file, not the source: delete {rel}; or, if it is what the "
                               f"project ships, name it in [python] shipped_modules in the binding's fv.toml, which the owner signs with the spec")
                elif not signed:
                    bad.append(f"{rel} is named in [python] shipped_modules, but fv.toml is not signed with the spec (spec/coupling.pins): only the "
                               f"owner of the project can say that the compiled file is what it ships, and not {e['in_place_of']}")
                e["kind"] = "shipped module"; left.discard(rel)
            out.append(e)
    bad += [f"[python] shipped_modules names {x!r}, which is no compiled module that has a source's place" for x in sorted(left)]
    return out, bad


def main():
    ap = argparse.ArgumentParser()
    for k in ("--impl", "--fv-toml", "--signed"):
        ap.add_argument(k, required=True)
    a = ap.parse_args()
    shipped = []
    if os.path.exists(a.fv_toml):
        with open(a.fv_toml, "rb") as f:
            shipped = tomllib.load(f).get("python", {}).get("shipped_modules", [])
    if not isinstance(shipped, list) or not all(isinstance(x, str) for x in shipped):
        raise ValueError("[python] shipped_modules in fv.toml is not a list of file names")
    out, bad = look(a.impl, shipped, a.signed == "yes")
    print(json.dumps(out))
    print("\n".join(bad), file=sys.stderr)
    return 1 if bad else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, AttributeError) as e:
        print(f"the compiled modules of the implementation cannot be listed: {e}", file=sys.stderr)
        sys.exit(2)
