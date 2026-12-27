#!/usr/bin/env python3
"""oracle_shared.py MODE ...: the oracle's shared library, made by the harness from its own archives of the locked spec.

The languages that load the oracle as a library (Python, TRON-TVM, TON-TVM, JVM, JavaScript, Rust, EVM) get this one, not the one that
the project's CMakeLists.txt describes: a name there that is a valid name of the wrong thing (INIT_MODULES names the model's
module and not the oracle's) leaves the constants of the oracle's module at 0, and nothing says so. No name comes from the
project: the exports are those of the archives, the modules that are started are those in which the exports stand, and each
export that takes a ByteArray and gives one gets its wrapper by its type in the compiled spec. Control c186.

  modules  --oracle-archive A...                     the modules in which the exports stand, one on a line
  why      --types F                                 one line about a reader that did not end well, from what it wrote to F
  reader   --oracle-archive A...                     a Lean program that prints the type class of each export (run it with
                                                     LEAN_SYSROOT, and LEAN_PATH on the compiled spec; its output is --types below)
  link     --oracle-archive A... --types F --lean DIR --project-library SO --work DIR --out SO
           links the library. Exit 1 and one line for each name that the project's own library (lean_oracle_shared) has and this
           one lacks: C code of the project belongs to the binding or the implementation, not into the oracle's library.
  start    --out SO                                  loads the library and starts it, before any campaign does

Exit 0; 1: a finding, named; 2: it cannot be done (a harness error).
"""
import argparse
import ctypes
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from check_names import LEANS_OWN, exported, names, oracle_names, starters   # noqa: E402
from check_expansion import Failed   # noqa: E402

READER = """import Lean
open Lean Meta

/-- Whether a type is ByteArray: by unfolding, or as the compiler represents it (a subtype or a structure with that one field). -/
def bytes (t : Expr) : MetaM Bool := do
  if (← withTransparency .all (whnf t)).isConstOf ``ByteArray then return true
  try return (← Compiler.LCNF.toMonoType (← Compiler.LCNF.toLCNFType t)).isConstOf ``ByteArray catch _ => return false

def main : IO Unit := do
  initSearchPath (← findSysroot)
  let mods : Array Name := #[%s]
  let env ← importModules (mods.map ({ module := · })) {}
  let ctx : Core.Context := { fileName := "<exports>", fileMap := default }
  let act : MetaM Unit := do
    for m in mods do
      let some i := env.getModuleIdx? m | throwError "no module {m}"
      for n in env.header.moduleData[i.toNat]!.constNames do
        let some e := getExportNameFor? env n | continue
        let some c := env.find? n | continue
        let kind ← match (← withTransparency .all (whnf c.type)) with
          | .forallE x d b _ => withLocalDeclD x d fun v => do   -- the result's type may speak of the argument
            pure (if (← bytes d) && (← bytes (b.instantiate1 v)) then "BYTES" else "OTHER")
          | _ => pure "OTHER"
        IO.println s!"{kind} {e}"
  let _ ← (act.run').toIO ctx { env }
  IO.println "END"
"""

WRAPPER = """lean_object* %(n)s(lean_obj_arg input);
/* takes one reference to a (a ByteArray); the export consumes it */
int fv_bytes_obj_%(n)s(lean_object* a, uint8_t* out, size_t expect, size_t* got) {
  lean_object* r = %(n)s(a);  /* the function owns and releases a */
  /* a scalar (boxed) result is not an object: check that first; then a ByteArray of 1-byte elements */
  if (lean_is_scalar(r) || !lean_is_sarray(r) || lean_sarray_elem_size(r) != 1) {
    if (!lean_is_scalar(r)) lean_dec(r);
    *got = 0; return 2;
  }
  size_t m = lean_sarray_size(r);
  *got = m;
  if (m != expect) { lean_dec(r); return 1; }
  if (m) memcpy(out, lean_sarray_cptr(r), m);
  lean_dec(r);
  return 0;
}
int fv_bytes_%(n)s(const uint8_t* in, size_t n, uint8_t* out, size_t expect, size_t* got) {
  lean_object* a = lean_alloc_sarray(1, n, n);
  if (n) memcpy(lean_sarray_cptr(a), in, n);
  return fv_bytes_obj_%(n)s(a, out, expect, got);
}
"""

ONE_LIBRARY = "The harness links every lean_lib of the project into one library: a definition may stand in one module only"
IDENT = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")


def modules(archives):
    """{module: its initializer's C name} for the modules in which the exports stand."""
    out = {}
    for init, module in starters(archives).values():
        out[module] = init
    return dict(sorted(out.items()))


def types(path, wanted):
    """The exports that take a ByteArray and give one, from the reader's output, which must speak of every export."""
    with open(path, encoding="utf-8") as f:
        lines = f.read().splitlines()
    said = dict(l.split(" ", 1)[::-1] for l in lines if l.startswith(("BYTES ", "OTHER ")))
    if "END" not in lines:
        raise Failed("the types of the exports cannot be read: the reader did not end")
    missing = sorted(set(wanted) - set(said))
    if missing:
        raise Failed(f"the types of the exports cannot be read: nothing about {missing[0]}")
    return sorted(n for n in wanted if said[n] == "BYTES")


def source(starts, byte_exports):
    """The C text of the library's own part: fv_oracle_init, which says which module does not start, and the wrappers."""
    for n in (*starts.values(), *byte_exports):
        if not IDENT.fullmatch(n):
            raise Failed(f"{n!r} is no C identifier")
    s = ["/* Written by fuzz/oracle_shared.py. */", "#include <lean/lean.h>", "#include <stdint.h>", "#include <stdio.h>", "#include <string.h>"]
    s += [f"lean_object* {i}(uint8_t builtin);" for i in starts.values()]
    s += ["int fv_oracle_init(void) {", "  lean_object* r;"]
    for m, i in starts.items():
        said = re.sub(r"[^\w. ]", "?", m, flags=re.ASCII)
        s += [f"  r = {i}(1);", "  if (!lean_io_result_is_ok(r)) {",
              f'    fprintf(stderr, "diff-oracle: the oracle\'s module {said} does not start\\n");',
              "    lean_io_result_show_error(r); lean_dec_ref(r); return 1;", "  }", "  lean_dec_ref(r);"]
    s += ["  lean_io_mark_end_initialization();", "  return 0;", "}"]
    return "\n".join(s) + "\n" + "".join(WRAPPER % {"n": n} for n in byte_exports)


def link(a):
    oracle = oracle_names(a.oracle_archive)
    exports, starts = exported(oracle), modules(a.oracle_archive)
    text = source(starts, types(a.types, exports))
    src = os.path.join(a.work, "oracle.c")
    with open(src, "x", encoding="utf-8") as f:
        f.write(text)
    lib = os.path.join(a.lean, "lib", "lean")
    # Each export and each initializer is asked for by name, the rest comes from the archives as it is needed: two lean_lib
    # that share a module do not meet. -Bsymbolic-functions: the oracle's calls of its own functions stay in it.
    p = subprocess.run(["clang", "-shared", "-fPIC", "-O2", "-I", os.path.join(a.lean, "include"), src,
                        *(f"-Wl,-u,{n}" for n in (*exports, *starts.values())), "-Wl,--start-group", *a.oracle_archive, "-Wl,--end-group",
                        os.path.join(lib, "libleanshared.so"), f"-Wl,-rpath,{lib}", "-Wl,-Bsymbolic-functions", "-Wl,--no-undefined", "-o", a.out],
                       capture_output=True, text=True, errors="replace")
    sys.stderr.write(p.stdout + p.stderr)
    if p.returncode:
        said = (p.stderr or p.stdout).strip().splitlines() or [f"exit {p.returncode}"]
        why = next((m.group() for m in (re.search("(?:multiple definition|undefined reference).*", l) for l in said) if m), said[0])   # without the path before it
        raise Failed(f"the oracle's library cannot be linked: {why[:600]}" + (f". {ONE_LIBRARY}" if "multiple definition" in why else ""))
    made, theirs = names(a.out), names(a.project_library)
    lost = [n for n in (*exports, "fv_oracle_init") if n not in made]
    if lost:
        raise Failed(f"the oracle's library lacks {lost[0]}")
    more = sorted(n for n in theirs if not LEANS_OWN.match(n) and n not in made and not n.startswith("fv_bytes_obj_"))
    for n in more:
        if n.startswith("fv_bytes_"):
            print(f"{n}: BYTES names {n.removeprefix('fv_bytes_')}, which is no export of the spec that takes a ByteArray and gives one")
        else:
            print(f"{n}: no export of the spec. C code of the project belongs to the binding or the implementation, not into the oracle's library")
    return 1 if more else 0


def main():
    ap = argparse.ArgumentParser(description="the oracle's shared library, made by the harness", allow_abbrev=False)
    ap.add_argument("mode", choices=["modules", "reader", "why", "link", "start"])
    ap.add_argument("--oracle-archive", action="append", default=[])
    for x in ("--types", "--lean", "--project-library", "--work", "--out"):
        ap.add_argument(x)
    a = ap.parse_args()
    try:
        if a.mode == "modules":
            print("\n".join(modules(a.oracle_archive))); return 0
        if a.mode == "reader":
            print(READER % ", ".join("Name.anonymous" + "".join(f' |>.str "{p}"' for p in m.split(".")) for m in modules(a.oracle_archive))); return 0
        if a.mode == "why":
            with open(a.types, encoding="utf-8", errors="replace") as f:
                said = [l for l in f.read().splitlines() if l.strip()] or ["no output"]
            why = next((l for l in said if "already contains" in l), said[-1])
            print(why[:400] + (f". {ONE_LIBRARY}" if "already contains" in why else "")); return 0
        if a.mode == "start":
            sys.stdout.flush()
            if ctypes.CDLL(a.out).fv_oracle_init() != 0:
                print("the oracle does not start", file=sys.stderr); return 1
            print("started"); return 0
        return link(a)
    except (Failed, OSError, ValueError) as e:
        print(e, file=sys.stderr); return 2


if __name__ == "__main__":
    sys.exit(main())
