#!/usr/bin/env bash
# c184_ready_made.sh OUTDIR — control c184: a compiled file that lies ready in the project, and is run without being built from
# source here, is refused or named. The source has the drift in every case, the compiled file the right code.
# Python (fuzz/python/compiled_modules.py), an extension module risk.cpython-*.so in the implementation directory:
#   (a) beside risk.py: ERROR that names both files and the two remedies;
#   (b) the same, named in [python] shipped_modules of a fv.toml that is not signed: ERROR;
#   (c) the same under the owner's signature (spec/coupling.pins): PASS, and the line behind it and fuzz.json name it as shipped;
#   (l) risk/__init__.pyc, (m) risk/__init__.cpython-*.so in a directory beside risk.py, which run in its place: ERROR, both files named;
#   (n) risk.pyc without a source: PASS, named; beside risk.py, which runs then, the drift is found and nothing is named: FAIL;
#   (d) shipped_modules names a file that is not there: ERROR;  (e) a module without a source beside it: PASS, named, no word of CLOSE.
# C++ (check_expansion.py --ready-out), libledger.a or an object, beside ledger.cpp:
#   (f) a library in the implementation, linked by its own CMakeLists.txt; (g) an object in the fuzz directory; (h) a library that
#   CMake copies into the build directory: PASS, and the line behind it names the file, where it lies, and that CLOSE will ask;
#   (i) a library elsewhere, given by --cmake-arg: named, no word of CLOSE;
#   (j) a library that the build makes from ledger.cpp: no such line, ready_made is empty, and the drift is found: FAIL;
#   (k) the fixture as it is: PASS, ready_made is empty, no such line.
# What CLOSE does with the record: control c108 (h). Reds: the fuzz directory before this check: (a) to (i) PASS
# without a word; the signature not asked for: (b).
# Without the Python toolchain (a) to (e), (l) to (n) are left out, or WRONG if FV_REQUIRE_LANGS names python. Prints one line "c184_ready_made OK|WRONG ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; . "$ROOT/scripts/lib.sh"; . "$ROOT/tests/harness_fv_controls/lib_unpinned.sh"
OUT="${1:?usage: c184_ready_made.sh OUTDIR}"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c184.XXXX")" && pwd); r=""; ran=""
CE="$ROOT/fixtures/conservation_cpp"; PE="$ROOT/examples/risk-limit-py"; LINE="THIS PASS TAKES COMPILED FILES AS THEY ARE"
setup() { echo "c184_ready_made WRONG setup: $1 (see $W)"; exit 1; }
py="${FV_PY:-$FV_ROOT/py/venv/bin/python}"; havepy=0
if [ -x "$py" ] && "$py" -I -c 'import atheris' 2> /dev/null; then havepy=1
elif [[ " ${FV_REQUIRE_LANGS:-} " == *" python "* ]]; then echo "c184_ready_made WRONG no Python toolchain, but FV_REQUIRE_LANGS names it"; exit 1; fi

if [ $havepy = 1 ]; then
  suf=$("$py" -I -c 'import sysconfig as s; print(s.get_config_var("EXT_SUFFIX"))'); inc=$("$py" -I -c 'import sysconfig as s; print(s.get_paths()["include"])')
  cat > "$W/m.c" <<'C'
#include <Python.h>
static struct PyModuleDef d = {PyModuleDef_HEAD_INIT, "risk", 0, -1, 0, 0, 0, 0, 0};   /* step of the right code, in _right.py */
PyMODINIT_FUNC PyInit_risk(void) {
  PyObject *m = PyModule_Create(&d), *g = PyModule_GetDict(m);
  PyDict_SetItemString(g, "__builtins__", PyEval_GetBuiltins());
  PyObject *r = PyRun_String("from _right import step\n", Py_file_input, g, g);
  if (!r) return 0;
  Py_DECREF(r); return m; }
C
  mkdir "$W/py-impl"; cp "$PE/impl-drift/risk.py" "$W/py-impl/risk.py"; cp "$PE/impl/risk.py" "$W/py-impl/_right.py"
  clang -shared -fPIC -I"$inc" -o "$W/py-impl/risk$suf" "$W/m.c" > "$W/m.log" 2>&1 || setup "the extension module was not built: $(tail -1 "$W/m.log" | cut -c1-160)"
  cp -r "$W/py-impl" "$W/py-alone"; rm "$W/py-alone/risk.py"
  cp -r "$PE/fuzz" "$W/py-fuzz"; printf '[python]\nshipped_modules = ["risk%s"]\n' "$suf" > "$W/py-fuzz/fv.toml"
  cp -r "$PE/fuzz" "$W/py-stale"; printf '[python]\nshipped_modules = ["gone%s"]\n' "$suf" > "$W/py-stale/fv.toml"
  cp -r "$ROOT/examples/risk-limit/lean" "$W/signed"; rm -rf -- "${W:?}/signed/.lake"
  "$ROOT/scripts/coupling_pins.sh" --lang python --target diff_risk --fuzz-dir "$W/py-fuzz" > "$W/signed/spec/coupling.pins" 2> "$W/pins.err" || setup "coupling_pins.sh: $(tail -1 "$W/pins.err")"
fi
UP_KEEP=" signed " unpinned_specs "$W/unpinned" conservation="$ROOT/fixtures/conservation" risk="$ROOT/examples/risk-limit/lean" $([ $havepy = 0 ] || echo "signed=$W/signed") || setup "the specs"
run() { # run CASE LANG SPEC TARGET IMPL FUZZ_DIR [ARGS...]: exit in x, the verdict's text in v
  local k=$1 l=$2 s=$3 t=$4 i=$5 f=$6; shift 6; ran+="$k "
  env FV_NO_CLASSIFY=1 "${UP_ENV[@]}" "$ROOT/fuzz/run_fuzz.sh" --lang "$l" --lean-project "$(up_lean "$s")" --lock "$(up_lock "$s")" --target "$t" --cmake-dir "$f" --impl-dir "$i" \
    --corpus "$W/$k-corpus" --no-merge --out "$W/$k" --runs 20000 "$@" > "$W/$k.out" 2>&1; x=$?
  j="$W/$k/fuzz.json"; v="$(jq -r '"\(.verdict) [\(.detail)]"' "$j" 2> /dev/null || tail -1 "$W/$k.out")"; said=$(grep -F "$LINE" "$W/$k.out" | tail -1); }
bad() { r+="($1) exit $x, $(cut -c1-220 <<< "$v"), said [$(cut -c30-300 <<< "$said")], ready_made $(jq -c '.ready_made' "$j" 2> /dev/null | cut -c1-200): want $2; "; }
has() { jq -e "$1" "$j" > /dev/null 2>&1; }
if [ $havepy = 1 ]; then
  run a python risk diff_risk "$W/py-impl" "$PE/fuzz"
  { [ $x = 3 ] && [[ "$v" == *"risk$suf has the place of risk.py"*"delete risk$suf"*"shipped_modules"* ]]; } || bad a "ERROR, both files and the two remedies named"
  run b python risk diff_risk "$W/py-impl" "$W/py-fuzz"; { [ $x = 3 ] && [[ "$v" == *"fv.toml is not signed with the spec"* ]]; } || bad b "ERROR, not signed"
  run c python signed diff_risk "$W/py-impl" "$W/py-fuzz"
  { [ $x = 0 ] && has '.binding_signature.state == "signed" and (.ready_made | length == 1 and .[0].kind == "shipped module" and .[0].in_place_of == "risk.py" and (.[0].sha256 | length == 64))' \
    && [[ "$said" == *"implementation/risk$suf (the owner names it as shipped, in the place of risk.py)" ]]; } || bad c "PASS that names the shipped module"
  run d python risk diff_risk "$W/py-alone" "$W/py-stale"; { [ $x = 3 ] && [[ "$v" == *"names 'gone$suf', which is no compiled module that has a source"* ]]; } || bad d "ERROR, a statement about no file"
  run e python risk diff_risk "$W/py-alone" "$PE/fuzz"; { [ $x = 0 ] && [[ "$said" == *"implementation/risk$suf (extension module)" ]]; } || bad e "PASS that names the module"
  comp() { "$py" -I -c 'import py_compile, sys; py_compile.compile(sys.argv[1], sys.argv[2], doraise=True)' "$PE/impl/risk.py" "$1" || setup "py_compile"; }
  for k in l m n n2; do mkdir "$W/$k-impl"; cp "$PE/impl-drift/risk.py" "$W/$k-impl/"; done; mkdir "$W/l-impl/risk" "$W/m-impl/risk"
  comp "$W/l-impl/risk/__init__.pyc"; cp "$W/py-impl/risk$suf" "$W/m-impl/risk/__init__$suf"; comp "$W/n-impl/risk.pyc"; rm "$W/n-impl/risk.py"; comp "$W/n2-impl/risk.pyc"
  for k in "l:.pyc" "m:$suf"; do run ${k%%:*} python risk diff_risk "$W/${k%%:*}-impl" "$PE/fuzz"
    { [ $x = 3 ] && [[ "$v" == *"risk/__init__${k#*:} has the place of risk.py"*"delete risk/__init__${k#*:}"* ]]; } || bad ${k%%:*} "ERROR, both files named"; done
  run n python risk diff_risk "$W/n-impl" "$PE/fuzz"; { [ $x = 0 ] && [[ "$said" == *"implementation/risk.pyc (compiled module)" ]]; } || bad n "PASS that names risk.pyc"
  run n2 python risk diff_risk "$W/n2-impl" "$PE/fuzz" --runs 200000; { [ $x = 1 ] && has '.ready_made == []' && [ -z "$said" ]; } || bad n2 "FAIL on the drift, no file named"
fi

# C++: a header that declares transfer, ledger.cpp with the drift, and the right code compiled.
mkdir "$W/cc"; python3 -I - "$CE/impl/ledger.hpp" "$ROOT/tests/harness_fv_controls/variants/c6_drift/ledger.hpp" "$W/cc" <<'P' || setup "the C++ sources"
import sys
r, d, o = open(sys.argv[1]).read(), open(sys.argv[2]).read(), sys.argv[3]
i, end = r.index("// Fee on x"), "}  // namespace ledger"
open(o + "/ledger.hpp", "w").write(r[:i] + "Ledger transfer(const Ledger& l, uint64_t amt, uint64_t bps);\n" + r[r.index(end):])
for n, s in (("ledger.cpp", d), ("right.cpp", r)):
    b = s[s.index("inline uint64_t fee_of"):s.index(end)].replace("inline uint64_t fee_of", "static uint64_t fee_of").replace("inline Ledger transfer", "Ledger transfer")
    open(o + "/" + n, "w").write('#include "ledger.hpp"\nnamespace ledger {\n' + b + end + "\n")
P
clang++ -std=c++17 -O2 -fPIC -I"$W/cc" -c -o "$W/right.o" "$W/cc/right.cpp" && ar rcs "$W/libledger.a" "$W/right.o" || setup "the ready library"
rm "$W/cc/right.cpp"; mkdir "$W/ext"; cp "$W/libledger.a" "$W/ext/libelsewhere.a"
cc() { # cc CASE: directories of its own
  cp -r "$W/cc" "$W/$1-impl"; cp -r "$CE/fuzz" "$W/$1-fuzz"; C="$W/$1-fuzz/CMakeLists.txt"; }
named() { [ $x = 0 ] && has "(.ready_made | length == 1) and .ready_made[0].where == \"$1\" and .ready_made[0].kind == \"$2\" and (.ready_made[0].sha256 | length == 64)" && [[ "$said" == *"$3"* ]]; }
ASK="CLOSE will ask for --reduced-coverage"
cc f; cp "$W/libledger.a" "$W/f-impl/"; printf 'add_library(ledger STATIC IMPORTED GLOBAL)\nset_target_properties(ledger PROPERTIES IMPORTED_LOCATION "${CMAKE_CURRENT_SOURCE_DIR}/libledger.a")\n' > "$W/f-impl/CMakeLists.txt"
printf 'add_subdirectory("${IMPL_DIR}" impl)\ntarget_link_libraries(diff_transfer PRIVATE ledger)\n' >> "$C"; run f cpp conservation diff_transfer "$W/f-impl" "$W/f-fuzz"
{ named implementation library "implementation/libledger.a (library)" && [[ "$said" == *"$ASK"* ]]; } || bad f "PASS that names the implementation's library, and CLOSE"
cc g; cp "$W/right.o" "$W/g-fuzz/"; echo 'target_link_libraries(diff_transfer PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/right.o")' >> "$C"; run g cpp conservation diff_transfer "$W/g-impl" "$W/g-fuzz"
{ named binding "object file" "binding/right.o (object file)" && [[ "$said" == *"$ASK"* ]]; } || bad g "PASS that names the binding's object, and CLOSE"
cc h; cp "$W/libledger.a" "$W/h-impl/"; printf 'configure_file("${IMPL_DIR}/libledger.a" "${CMAKE_CURRENT_BINARY_DIR}/libmade.a" COPYONLY)\ntarget_link_libraries(diff_transfer PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/libmade.a")\n' >> "$C"
run h cpp conservation diff_transfer "$W/h-impl" "$W/h-fuzz"; { named build library "build/libmade.a (library)" && [[ "$said" == *"$ASK"* ]]; } || bad h "PASS that names the copy in the build directory, and CLOSE"
cc i; echo 'target_link_libraries(diff_transfer PRIVATE "${C184_LIB}")' >> "$C"; run i cpp conservation diff_transfer "$W/i-impl" "$W/i-fuzz" --cmake-arg "-DC184_LIB=$W/ext/libelsewhere.a"
{ named elsewhere library "/ext/libelsewhere.a (library)" && [[ "$said" != *"CLOSE"* ]]; } || bad i "PASS that names the library elsewhere, no word of CLOSE"
cc j; printf 'add_library(ledger STATIC "${IMPL_DIR}/ledger.cpp")\ntarget_link_libraries(diff_transfer PRIVATE ledger)\n' >> "$C"; run j cpp conservation diff_transfer "$W/j-impl" "$W/j-fuzz" --runs 200000
{ [ $x = 1 ] && has '.ready_made == []' && [ -z "$said" ]; } || bad j "FAIL on the drift, no file named"
run k cpp conservation diff_transfer "$CE/impl" "$CE/fuzz"; { [ $x = 0 ] && has '.ready_made == []' && [ -z "$said" ]; } || bad k "PASS, no file named"
if [ -z "$r" ]; then echo "c184_ready_made OK $([ $havepy = 1 ] && echo "a Python extension module beside a source with a drift: (a) ERROR with both remedies, (b) named as shipped without a signature: ERROR, (c) with it: PASS that says so, (d) a statement about no file: ERROR; (e) one without a source: named; (l) a compiled __init__ (.pyc), (m) (.so) in a directory beside the source: ERROR; (n) a .pyc file alone: named, beside its source: the source runs, and the drift is found" || echo "(no Python toolchain: a to e, l to n left out)"); C++, compiled files that no command built: PASS that names (f) the implementation's library, (g) the binding's object, (h) a copy in the build directory, each with the question at CLOSE, (i) a library elsewhere, without it; (j) a library built here: the drift is found, nothing named; (k) the fixture: nothing named"
else echo "c184_ready_made WRONG ${r}(cases run: ${ran}see $W)"; exit 1; fi
