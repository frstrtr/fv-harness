#!/usr/bin/env bash
# c183_python_compiled.sh OUTDIR — control c183: a Python campaign runs the implementation's source, not a compiled file beside it.
# Python takes __pycache__/NAME.cpython-XY.pyc in the place of NAME.py if the compiled file says that it need not be checked, or
# if it names the source's time and size. The implementation given here is the drift variant of examples/risk-limit-py; beside it
# lies the right code, compiled, in each of the two forms. (a), (b) FAIL on the drift; (c) before that, a plain import in this Python
# runs the compiled file, so the cases ask what they say; (d) every wrapper in run_fuzz.sh that starts a Python driver has the option.
# Red: v0.4.5: (a) and (b) PASS.
# Needs the Python toolchain; without it the line says SKIP, or WRONG if FV_REQUIRE_LANGS names python. Prints one line
# "c183_python_compiled OK|WRONG|SKIP ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; . "$ROOT/scripts/lib.sh"
OUT="${1:?usage: c183_python_compiled.sh OUTDIR}"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c183.XXXX")" && pwd); r=""
PE="$ROOT/examples/risk-limit-py"; py="${FV_PY:-$FV_ROOT/py/venv/bin/python}"
if ! { [ -x "$py" ] && "$py" -I -c 'import atheris' 2> /dev/null; }; then
  [[ " ${FV_REQUIRE_LANGS:-} " != *" python "* ]] || { echo "c183_python_compiled WRONG no Python toolchain, but FV_REQUIRE_LANGS names it"; exit 1; }
  echo "c183_python_compiled SKIP no Python toolchain at $py"; exit 0
fi
for k in a:UNCHECKED_HASH b:TIMESTAMP; do
  m=${k#*:} k=${k%%:*}; I="$W/$k-impl"; mkdir "$I"; cp "$PE/impl-drift/risk.py" "$I/risk.py"
  "$py" -I -B - "$PE/impl/risk.py" "$I/risk.py" "$m" <<'P' > "$W/$k.make" 2>&1 || r+="($k) setup: $(tail -1 "$W/$k.make" | cut -c1-160); "
import importlib.util as u, os, py_compile, struct, sys
right, drift, mode = sys.argv[1:]
out = u.cache_from_source(drift)
py_compile.compile(right, cfile=out, dfile=drift, invalidation_mode=py_compile.PycInvalidationMode[mode], doraise=True)
if mode == "TIMESTAMP":   # the header: magic, flags, the source's time and size
    b, st = bytearray(open(out, "rb").read()), os.stat(drift)
    b[8:16] = struct.pack("<II", int(st.st_mtime) & 0xFFFFFFFF, st.st_size & 0xFFFFFFFF); open(out, "wb").write(b)
P
  got=$(cd / && "$py" -I -B -c 'import sys; sys.path.insert(0, sys.argv[1]); import risk; print(risk.step((9, 5, 0, 0), 3, 5)[1])' "$I" 2>&1)
  [ "$got" = 0 ] || r+="(c) setup: a plain import runs the source, not the compiled file ($k: $(tail -1 <<< "$got" | cut -c1-120)); "
  "$ROOT/fuzz/run_fuzz.sh" --lang python --lean-project "$ROOT/examples/risk-limit/lean" --lock "$ROOT/locks/risk-limit.sha256" --target diff_risk \
    --cmake-dir "$PE/fuzz" --impl-dir "$I" --corpus "$W/$k-corpus" --no-merge --out "$W/$k" --runs 200000 > "$W/$k.out" 2>&1; x=$?
  { [ $x -eq 1 ] && jq -e '.verdict == "FAIL" and (.detail | contains("mismatch"))' "$W/$k/fuzz.json" > /dev/null 2>&1; } \
    || r+="($k) exit $x, $(jq -r '"\(.verdict) [\(.detail | .[0:160])]"' "$W/$k/fuzz.json" 2>/dev/null || tail -1 "$W/$k.out" | cut -c1-160), want FAIL on the drift; "
done
w=$(grep -cE "printf '#!/bin/sh.*%q -B .*%q \"\\\$@\"" "$ROOT/fuzz/run_fuzz.sh"); o=$(grep -cE "printf '#!/bin/sh.*%q -B -X pycache_prefix=/dev/null/none (-I|-s -P) %q \"\\\$@\"" "$ROOT/fuzz/run_fuzz.sh")
[ "$w" -ge 8 ] && [ "$w" = "$o" ] || r+="(d) $o of the $w Python wrappers of run_fuzz.sh have the option; "
if [ -z "$r" ]; then echo "c183_python_compiled OK an implementation whose source has a drift, with the right code compiled beside it, FAILs on the drift: (a) a compiled file that is not to be checked, (b) one with the source's time and size; (c) a plain import runs each of them; (d) the $w wrappers of the Python drivers have the option"
else echo "c183_python_compiled WRONG $r(see $W)"; exit 1; fi
