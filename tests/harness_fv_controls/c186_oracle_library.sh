#!/usr/bin/env bash
# c186_oracle_library.sh OUTDIR — control c186: a name in the project's CMakeLists.txt that exists and is the wrong one does not
# change what the oracle says. The languages that load the oracle get the library that the harness links itself
# (fuzz/oracle_shared.py); in C, C++ and Go, where the project's CMakeLists.txt names the modules to start, fuzz/check_names.py
# asks whether fv_oracle_init starts each module whose exports the binding calls.
# The oracle here has a constant that Lean computes when its module starts (the sum of 0 to 9, 45) and adds it to a field. If
# INIT_MODULES names the model's module, the oracle's is not started and the constant is 0, without a word.
# Python, the harness's library, with the false name:
#   (a) the implementation that adds 45: PASS, and the one that adds nothing: FAIL (v0.4.6: the other way round);
#   (b) ByteArray exports without BYTES: of that type itself, behind an abbreviation, behind a definition, and one that gives a
#       subtype of it: PASS, each called at every step;
#   (c) BYTES names an export of another type, (d) the project's CMakeLists.txt adds C code to the oracle's library: ERROR that
#       names the function, no input run;
#   (e) the types alone: only the four of (b) are said to be of that type.
# C++:
#   (f) the false name: ERROR that names the module and INIT_MODULES, no input run; (g) the right name: PASS;
#   (h) two modules with exports, the binding calls those of one and only this one is started: PASS.
# Go, if the toolchain is there:
#   (i) a C library of the project defines the function that the binding calls, and the link reads it before Go's archive:
#       ERROR that names the function (the campaign would not test the Go code); (k) a target that the harness cannot link itself: ERROR.
# The start alone, on a toy archive:
#   (j) a module that starts: started; one whose start fails: exit 1 that names the module.
# Every campaign is a draft: nothing here is evidence about the example.
# Red, one at a time: the project's own library used, as before (a), (b); only the model's module started (a); a wrapper for every
# export or for none (b), (e); by the name of the type only (b), (e); the two libraries not compared (c), (d); no question about
# the start (f), or about every export (h); the linker's trace not read for the Go code (i); the build's own binary taken for Go (k); the result of a module's start not
# looked at (j).
# Prints one line "c186_oracle_library OK|WRONG ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; . "$ROOT/scripts/lib.sh"
OUT="${1:?usage: c186_oracle_library.sh OUTDIR}"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c186.XXXX")" && pwd); why=""; left=""
[ -n "$W" ] && [ -d "$W" ] || { echo "c186_oracle_library WRONG no directory below $OUT"; exit 1; }
R="$ROOT/examples/risk-limit"; O="spec/challenge/RiskSpec/Oracle.lean"
edit() { # edit FILE OLD NEW: OLD stands there once
  python3 -I - "$@" <<'P' || why+="setup: ${1##*/} has another form; "
import sys
f, a, b = sys.argv[1:]; s = open(f).read()
assert s.count(a) == 1, a
open(f, "w").write(s.replace(a, b))
P
}
spec() { # spec NAME: the example's project without its build and without the signature of its binding
  cp -r "$R/lean" "$W/$1" && rm -rf -- "${W:?}/${1:?}/.lake" && rm -f -- "${W:?}/${1:?}/spec/coupling.pins" || why+="setup: $1 cannot be copied; "
}
fuzzdir() { cp -r "$1" "$W/$2" && rm -rf -- "${W:?}/${2:?}/corpus" || why+="setup: $2 cannot be copied; "; }   # fuzzdir FROM NAME
lock() { "$ROOT/scripts/spec_lock.sh" lock "$W/$1" "$W/$1.sha256" > "$W/$1.lock" 2>&1 || why+="setup: $1 cannot be locked; "; }
spec plain; spec sum; edit "$W/sum/$O" '@[export fv_risk_last]' '@[noinline] def tableSum (n : Nat) : UInt64 := (List.range n).foldl (fun s i => s + i.toUInt64) 0
def sum10 : UInt64 := tableSum 10

@[export fv_risk_last]'
edit "$W/sum/$O" '.last.toUInt64' '.last.toUInt64 + sum10'
cp -r "$W/sum" "$W/bytes"; edit "$W/bytes/$O" 'end Risk' 'abbrev Short := ByteArray
def Named := ByteArray

/-- The four ways: the type itself, an abbreviation, a definition, and a subtype as the result. Each adds one byte. -/
@[export fv_risk_plain] def plain (b : ByteArray) : ByteArray := b.push 1
@[export fv_risk_short] def short (b : Short) : Short := b.push 2
@[export fv_risk_named] def named (b : Named) : Named := ByteArray.push b 3
@[export fv_risk_sub] def sub (b : ByteArray) : {r : ByteArray // r = b.push 4} := ⟨b.push 4, rfl⟩
/-- Not of that type, though one side is. -/
@[export fv_risk_size] def size (b : ByteArray) : UInt64 := b.size.toUInt64

end Risk'
cp -r "$W/sum" "$W/two"; edit "$W/two/$O" '@[export fv_risk_pos]' '@[export fv_risk_pos2]'; edit "$W/two/$O" 'def oraclePos ' 'def oraclePos2 '
cat > "$W/two/spec/challenge/RiskSpec/Pos.lean" <<'E'
import RiskSpec.Model

namespace Risk

@[export fv_risk_pos]
def oraclePos (limit pos openQty op q : UInt64) : UInt64 :=
  (step ⟨limit.toNat, pos.toNat, openQty.toNat, 0⟩ op.toNat q.toNat).pos.toUInt64

end Risk
E
edit "$W/two/spec/challenge/RiskSpec.lean" 'import RiskSpec.Oracle' 'import RiskSpec.Oracle
import RiskSpec.Pos'
for s in plain sum bytes two; do lock $s; done
wrong_name() { edit "$W/$1/CMakeLists.txt" 'INIT_MODULES RiskSpec.Oracle)' "INIT_MODULES ${2:-RiskSpec.Model})"; }
run() { # run KEY LANG SPEC IMPL FUZZ_DIR: a draft of 2000 inputs; sets rc and j
  mkdir "$W/$1-corpus"
  FV_NO_CLASSIFY=1 "$ROOT/fuzz/run_fuzz.sh" --draft --no-merge --lang "$2" --lean-project "$W/$3" --lock "$W/$3.sha256" --cmake-dir "$5" --target diff_risk --impl-dir "$4" \
    --corpus "$W/$1-corpus" --runs 2000 --out "$W/$1" > "$W/$1.out" 2>&1
  rc=$?; j="$W/$1/fuzz.json"; }
said() { jq -r '"\(.verdict) [\(.detail | .[0:300])]"' "$W/$1/fuzz.json" 2>/dev/null || tail -1 "$W/$1.out" | cut -c1-200; }
want() { # want KEY EXIT TEXT: TEXT in the verdict's detail; an ERROR came before any input
  [ $rc -eq "$2" ] && jq -e --arg t "$3" '.detail | contains($t)' "$j" > /dev/null 2>&1 && { [ "$2" != 3 ] || [ ! -s "$W/$1/campaign.log" ]; } || why+="($1) exit $rc, $(said "$1"), want exit $2 with [$3]; "; }

P="$ROOT/examples/risk-limit-py"; py="${FV_PY:-$FV_ROOT/py/venv/bin/python}"
if [ -x "$py" ] && "$py" -I -c 'import atheris' 2> /dev/null; then
  cp -r "$P/impl" "$W/plus"; printf '\n\n_step = step\n\n\ndef step(s, op, q):\n    r = list(_step(s, op, q))\n    r[3] += 45\n    return tuple(r)\n' >> "$W/plus/risk.py"
  fuzzdir "$P/fuzz" false; wrong_name false
  run a python sum "$W/plus" "$W/false"; want a 0 "no mismatch"
  run a-zero python sum "$P/impl" "$W/false"; want a-zero 1 "oracle/implementation mismatch"
  cp -r "$W/false" "$W/b-fuzz"
  edit "$W/b-fuzz/binding.py" 'IMPL_MODULE = "risk"' 'BYTES_IN_ORDER = ("fv_risk_plain", "fv_risk_short", "fv_risk_named", "fv_risk_sub")
ORACLE_BYTES = {n: 4 for n in BYTES_IN_ORDER}
IMPL_MODULE = "risk"'
  edit "$W/b-fuzz/binding.py" '    limit, pos, open_, _ = s
    o, q = op
' '    limit, pos, open_, _ = s
    o, q = op
    for i, n in enumerate(BYTES_IN_ORDER):
        if lib.bytes_oracle.call(n, b"abc") != b"abc" + bytes([i + 1]):
            return (0, 0, 0, 0)
'
  run b python bytes "$W/plus" "$W/b-fuzz"; want b 0 "no mismatch"
  t=$(LC_ALL=C sort "$W/b/oracle-library/types.txt" 2>/dev/null | tr '\n' ' ')
  [ "$t" = "BYTES fv_risk_named BYTES fv_risk_plain BYTES fv_risk_short BYTES fv_risk_sub END OTHER fv_risk_last OTHER fv_risk_open OTHER fv_risk_pos OTHER fv_risk_size " ] || why+="(e) the types: [$t]; "
  cp -r "$W/b-fuzz" "$W/c-fuzz"; edit "$W/c-fuzz/CMakeLists.txt" 'ORACLE risk_oracle_static)' 'ORACLE risk_oracle_static BYTES fv_risk_plain fv_risk_size)'
  run c python bytes "$W/plus" "$W/c-fuzz"; want c 3 "BYTES names fv_risk_size, which is no export of the spec that takes a ByteArray and gives one"
  cp -r "$W/false" "$W/d-fuzz"; echo 'unsigned long own_helper(void) { return 1; }' > "$W/d-fuzz/own.c"; echo 'target_sources(diff_risk_oracle PRIVATE own.c)' >> "$W/d-fuzz/CMakeLists.txt"
  run d python sum "$W/plus" "$W/d-fuzz"; want d 3 "own_helper: no export of the spec. C code of the project belongs to the binding or the implementation"
elif [[ " ${FV_REQUIRE_LANGS:-} " == *" python "* ]]; then why+="Python with atheris is required and not there; "
else left+=" (a) to (e): no Python with atheris;"; fi

cp -r "$R/cpp/impl" "$W/cplus"; edit "$W/cplus/risk.hpp" '  return s;' '  s.last += 45;
  return s;'
for k in f h; do fuzzdir "$R/cpp/fuzz" $k-fuzz; done
wrong_name f-fuzz
run f cpp sum "$W/cplus" "$W/f-fuzz"; want f 3 "the oracle's module RiskSpec.Oracle is not started, and the binding calls its fv_risk_"
[[ "$(said f)" == *"Name RiskSpec.Oracle under INIT_MODULES"* ]] || why+="(f) the message does not say what to change: $(said f); "
run g cpp sum "$W/cplus" "$R/cpp/fuzz"; want g 0 "no mismatch"
# (h) the binding compares one field with the oracle and takes the others from the implementation
python3 -I - "$W/h-fuzz/binding.hpp" <<'P' || why+="setup: binding.hpp has another form; "
import re, sys
f = sys.argv[1]; s = open(f).read()
s, n = re.subn(r"^uint64_t fv_risk_(?:open|last)\([^;]*;\n", "", s, flags=re.M)
i = s.index("inline State oracle_step("); e = s.index("\n}\n", i) + 3
s = s[:i] + """inline State impl_step(const State& s, const Op& o);
inline State oracle_step(const State& s, const Op& o) {
  State r = impl_step(s, o);
  r.pos = fv_risk_pos(s.limit, s.pos, s.open, o.op, o.q);
  return r;
}
""" + s[e:]
assert n == 2
open(f, "w").write(s)
P
wrong_name h-fuzz RiskSpec.Pos
run h cpp two "$W/cplus" "$W/h-fuzz"; want h 0 "no mismatch"

G="$ROOT/examples/risk-limit-go"; gh="${FV_GO_HOME:-$FV_ROOT/go-$FV_GO_VERSION}"
if [ -x "$gh/bin/go" ]; then
  fuzzdir "$G/fuzz" i-fuzz
  cat > "$W/i-fuzz/step.c" <<'E'
#include <stdint.h>
void FvRiskStep(uint64_t l, uint64_t p, uint64_t o, uint64_t last, uint64_t op, uint64_t q, uint64_t* r) {
  uint64_t n = q < o ? q : o, k = op % 4;
  r[0] = l; r[1] = p; r[2] = o; r[3] = 0; (void)last;
  if (k == 0) { if (q <= l - p - o) { r[2] = o + q; r[3] = 1; } }
  else if (k == 1) r[2] = o - n;
  else if (k == 2) { r[1] = p + n; r[2] = o - n; }
  else r[1] = p - (q < p ? q : p);
}
E
  edit "$W/i-fuzz/CMakeLists.txt" 'add_diff_fuzzer(diff_risk' 'add_library(step SHARED step.c)
add_diff_fuzzer(diff_risk'
  edit "$W/i-fuzz/CMakeLists.txt" '"${GO_IMPL_ARCHIVE}" pthread)' 'step "${GO_IMPL_ARCHIVE}" pthread)'
  run i go plain "$G/impl-drift" "$W/i-fuzz"; want i 3 "a definition of the implementation's FvRiskStep in "
  fuzzdir "$G/fuzz" k-fuzz; echo 'target_link_options(diff_risk PRIVATE "LINKER:-rpath,\$ORIGIN")' >> "$W/k-fuzz/CMakeLists.txt"
  run k go plain "$G/impl" "$W/k-fuzz"; want k 3 "the harness cannot link the fuzz target itself, so it cannot tell whether the campaign would test the Go code: the configured link line names"
elif [[ " ${FV_REQUIRE_LANGS:-} " == *" go "* ]]; then why+="Go's toolchain is required and not there; "
else left+=" (i), (k): no Go;"; fi

# (j) a toy archive as the build of a spec leaves it: PROJECT/.lake/build/lib/*.a, the C files below ir/
for k in starts fails; do
  T="$W/j-$k/.lake/build"; mkdir -p "$T/lib" "$T/ir/Toy" "$W/j-$k/work"
  [ $k = starts ] && v='lean_io_result_mk_ok(lean_box(0))' || v='lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string("no such table")))'
  cat > "$T/ir/Toy/Oracle.c" <<E
#include <lean/lean.h>
void lean_initialize_runtime_module(void);
LEAN_EXPORT lean_object* initialize_toy_Toy_Oracle(uint8_t b) { (void)b; lean_initialize_runtime_module(); return $v; }
LEAN_EXPORT uint64_t fv_toy(uint64_t x) { return x; }
E
  echo 'unsigned long fv_toy(unsigned long x) { return x; } int fv_oracle_init(void) { return 0; }' > "$W/j-$k/p.c"; printf 'OTHER fv_toy\nEND\n' > "$W/j-$k/types.txt"
  { clang -fPIC -c -I "$LEAN_TC/include" "$T/ir/Toy/Oracle.c" -o "$W/j-$k/Oracle.c.o" && ar rcs "$T/lib/libtoy_Toy.a" "$W/j-$k/Oracle.c.o" && clang -shared -fPIC -o "$W/j-$k/p.so" "$W/j-$k/p.c" \
    && python3 -I -B "$ROOT/fuzz/oracle_shared.py" link --oracle-archive "$T/lib/libtoy_Toy.a" --types "$W/j-$k/types.txt" --lean "$LEAN_TC" --project-library "$W/j-$k/p.so" --work "$W/j-$k/work" --out "$W/j-$k/o.so"; } \
    > "$W/j-$k/link.out" 2>&1 || why+="(j) setup: $k: $(tail -1 "$W/j-$k/link.out" | cut -c1-200); "
  python3 -I -B "$ROOT/fuzz/oracle_shared.py" start --out "$W/j-$k/o.so" > "$W/j-$k/start.out" 2>&1; x=$?
  if [ $k = starts ]; then [ $x = 0 ] || why+="(j) a module that starts: exit $x [$(tail -1 "$W/j-$k/start.out" | cut -c1-160)]; "
  else { [ $x = 1 ] && grep -F "the oracle's module Toy.Oracle does not start" "$W/j-$k/start.out" > /dev/null; } || why+="(j) a module whose start fails: exit $x [$(tail -1 "$W/j-$k/start.out" | cut -c1-160)]; "; fi
done

if [ -n "$why" ]; then echo "c186_oracle_library WRONG $why(see $W)"; exit 1; fi
echo "c186_oracle_library OK with INIT_MODULES naming the model's module and a constant that the oracle's module computes: (a) Python: the right implementation PASS, the wrong one FAIL; (b), (e) four ByteArray exports without BYTES; ERROR before any input: (c) BYTES names an export of another type, (d) C code of the project in the oracle's library, (f) C++ with the false name, with its cure, (i) Go: another definition of the implementation's function, (k) Go: a target that the harness cannot link; (g) C++ with the right name, (h) a module that the binding does not use is not asked for: PASS; (j) a module that does not start is named${left:+; NOT RUN:$left}"
