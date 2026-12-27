#!/usr/bin/env bash
# c180_same_name.sh OUTDIR — control c180: one C function that serves the oracle's calls and the implementation's is ERROR
# before any input runs: the build can succeed, and the campaign would compare the function with itself. The check:
# fuzz/check_names.py, called by run_fuzz.sh in the cpp and go lanes and as the linker of the fuzz target in the rust and evm
# lanes; where the oracle is opened at run time, fuzz/python/fv_input.py and fuzz/fv_oracle_own.h.
# Planted, each through run_fuzz.sh, the drift of the lane's drift control behind the oracle's names ((g) and (o): one name
# is enough), so that the campaign passes whichever side's function is used: ERROR (exit 3), no input run:
#   both sides define the name:
#   (a) inline functions in the header that the binding includes: put into their callers, no name is left in the object, so
#       only the compiler's output before optimisation shows them; (b) the same, weak and never inlined;
#   (c) a static library that the link reads after the oracle's, the functions in an object of their own; (d) a shared
#       library; (e) ordinary functions and -z muldefs; (f) --wrap of the three names;
#   (g) Go: a package of the module exports a name of the oracle. Go's archive is read before the oracle's, so the link
#       itself fails (multiple definition), as (c) would in that order; C code, where the name could be weak, is refused in
#       a Go implementation (fuzz/go/check_sources.py);
#   (l) Rust: #[no_mangle] functions in the implementation; (o) Python: a library opened for the whole process, before the
#       oracle, defines a name: ERROR at the oracle's load;
#   one side defines it, and it serves both:
#   (q) the implementation's header redirects the binding's three calls: a macro, an asm label, #pragma redefine_extname;
#   (y) the same behind a macro of the binding that puts the three names together;
#   (r) a static library of the implementation calls the oracle's three functions, which its own link lacks; (s) a header of
#       the implementation does; (w) a Rust implementation does, through an extern block.
# Honest, PASS: (z) a macro of the binding puts the names together; (u) the binding declares three exports and calls one, and
#   the record lists the other two (not_used); (h) a C++ function of that name in a namespace (no C name), and the record's c_names; (i) a static and a
#   shared library with names of their own, a version script, and a C file with a static function of an export's name, which
#   it calls; (aa) a space, parentheses and a letter outside ASCII in the three paths, (ab) in Rust in --out; (l) again, the honest code in the --out of the refused run; (m) Rust with lto = "fat" in its Cargo.toml, which
#   the harness turns off (it could put one side's function into the other's caller), the record's c_names, and, from a classify
#   build without it, the labels and the retention pass; (v) Python: a
#   library opened for the whole process defines a function that the oracle exports and only the oracle calls, with another
#   result: the oracle's calls stay in its own library, so the honest implementation agrees with it.
# The checks alone: (j) link-line words that are refused and words that are not; (k) an archive with a member that nm cannot
#   read, no archive of the oracle, a list of inputs without it or in another form: exit 2, never "nothing in common"; a library that only the
#   loader names; without the linker's list: a package file is skipped and listed, bitcode is exit 2, a library that the link
#   line names outside the trees is read; (x) a shared library that leaves a call of its own function to the loader: refused.
#   (ac) a binding of several files: a macro of the implementation takes the call in one of them, or in one of two sources that compile a
#   function of the binding's header, static or not, or of a header beside a table of functions: refused, and eight honest forms pass, two more are refused with a message that says what to change; (ad) a binding that calls no export: refused; (ae) a
#   library that the loader lists by a relative path or with a line break: exit 2; (af) paths with a space, # or $ are read
#   from clang's, GNU ld's and lld's lists as they are, a backslash is refused if a list names the file. Run: (ag) a systemd unit with a
#   backslash in its name beside the code: PASS; (ah) a header in a directory with one: ERROR. Each refusal's message says what to do about that finding, and no more.
# The bridges' check alone (fv_oracle_own.h, Java/Kotlin and JavaScript): (p) the oracle's own function; a second definition
#   in the global scope and a function of a library that the oracle needs: refused.
# All but (h) change the binding or are followed by its check (c174), so they run on the unpinned spec (lib_unpinned.sh).
# Reds, on copies of the harness, each with the cases that must change: v0.4.4's code ((a) to (f), (l), (o), (q), (r), (s),
# (w) PASS); no reading of the sources; no comparison of the names; no look at the linker's trace, at the link line, at the
# loader's list; no rule on who calls the oracle, on names that the binding does not use, on a Rust extern block; the link of
# the Rust target not checked; lto left on; a reused --out not cleared; local functions counted everywhere; no look at the
# global scope; the shared oracle linked open, with and without the check that says so.
# (g) needs the Go toolchain, (l), (m), (w) and (ab) Rust's, (o) and (v) Python's with atheris; without it a case is left out, which
# the line says, or WRONG if FV_REQUIRE_LANGS names the language.
# Prints one line "c180_same_name OK|WRONG ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; . "$ROOT/scripts/lib.sh"
OUT="${1:?usage: c180_same_name.sh OUTDIR}"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c180.XXXX")" && pwd); r=""; n=0
. "$ROOT/tests/harness_fv_controls/lib_unpinned.sh"
# (v): an export of the oracle that only the oracle calls, from another module: within one the C compiler inlines the call
cp -r "$ROOT/examples/risk-limit/lean" "$W/helped"
python3 -I - "$W/helped/spec/challenge/RiskSpec" <<'P' || r+="(v) setup: the oracle has another form; "
import sys
for f, a, b in (("Model.lean", "\nend Risk\n", "\n@[noinline, export fv_risk_aux]\ndef oracleAux (pos : UInt64) : UInt64 := pos\n\nend Risk\n"),
                ("Oracle.lean", "  (step (ofU limit pos openQty) op.toNat q.toNat).pos.toUInt64\n", "  oracleAux (step (ofU limit pos openQty) op.toNat q.toNat).pos.toUInt64\n")):
    p = sys.argv[1] + "/" + f; s = open(p).read()
    assert s.count(a) == 1; open(p, "w").write(s.replace(a, b))
P
unpinned_specs "$W/unpinned" conservation="$ROOT/fixtures/conservation" risk-limit="$ROOT/examples/risk-limit/lean" helped="$W/helped" || r+="the unpinned specs could not be made; "
CPP="$ROOT/fixtures/conservation_cpp"; GO="$ROOT/examples/risk-limit-go"; DRIFT="$ROOT/tests/harness_fv_controls/variants/c6_drift/ledger.hpp"
run() { # run KEY LANG IMPL FUZZ_DIR [SPEC]: sets rc and j; with C180_ONLY="KEY..." (the reds) other keys are left out
  [ -z "${C180_ONLY:-}" ] || [[ " $C180_ONLY " == *" ${1%% *} "* ]] || { rc=out; return; }
  local s=conservation t=diff_transfer; [ "$2" = cpp ] || { s=${5:-risk-limit}; t=diff_risk; }
  env "${UP_ENV[@]}" "$ROOT/fuzz/run_fuzz.sh" --lean-project "$(up_lean $s)" --lock "$(up_lock $s)" --target $t --lang "$2" --cmake-dir "$4" \
    --impl-dir "$3" --corpus "$W/$1-corpus" --no-merge --out "$W/$1" --runs 2000 > "$W/$1.out" 2>&1
  rc=$?; j="$W/$1/fuzz.json"; n=$((n + 1)); }
said() { jq -r '"\(.verdict) [\(.detail | .[0:200])]"' "$j" 2>/dev/null || tail -1 "$W/$1.out" | cut -c1-200; }
refused() { # refused KEY TEXT : TEXT in the check's findings
  [ $rc = out ] || { [ $rc -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | startswith("C name check: "))' "$j" > /dev/null 2>&1 \
      && sed -n '/^C name check (exit 1):$/,$p' "$W/$1/fuzz.log" | grep -F -- "$2" > /dev/null && [ ! -s "$W/$1/campaign.log" ]; } \
    || r+="($1) exit $rc, $(said "$1"), want ERROR with [$2]; "
  [ $rc = out ] || fixed "$1"; }
fixed() { # fixed KEY : the message says what to do about this finding, and no more
  local want="" x got; case "$1" in a|b|c|d|l) want=" Rename the spec's export" ;; f) want=" Take that option out" ;; e) want=$' Rename the spec\'s export\n Take that option out' ;; r|s|w) want=" Only the binding may call" ;; esac
  got=$(jq -r .detail "$j" 2>/dev/null | grep -oE " (Rename the spec's export|Take that option out|Only the binding may call)" | LC_ALL=C sort -u)
  [ "$got" = "$want" ] || r+="($1) the message's advice is [$got], want [$want]; "; }
passed() { [ $rc = out ] || { [ $rc -eq 0 ] && [ "$(jq -r .verdict "$j" 2>/dev/null)" = PASS ]; } || r+="($1) exit $rc, $(said "$1"), want PASS; "; }

# The implementation's three C functions with the drift, each with the words $1 before it, under names that begin with $2.
functions() {
  local f; for f in a b fee; do
    echo "extern \"C\" $1 uint64_t $2$f(uint64_t a, uint64_t b, uint64_t fee, uint64_t amt, uint64_t bps) { return c180::ledger::transfer({a, b, fee}, amt, bps).$f; }"
  done; }
declared() { local f; for f in a b fee; do echo "extern \"C\" uint64_t $1$f(uint64_t a, uint64_t b, uint64_t fee, uint64_t amt, uint64_t bps);"; done; }
model() { echo '#include <cstdint>'; echo 'namespace c180 {'; grep -v '^#' "${1:-$DRIFT}"; echo '}'; }   # as c180::ledger
calls() { # calls PREFIX : ledger::transfer through the three names
  echo 'namespace ledger { struct Ledger { uint64_t a, b, fee; };'
  echo 'inline Ledger transfer(const Ledger& l, uint64_t amt, uint64_t bps) {'
  echo "  return {$1a(l.a, l.b, l.fee, amt, bps), $1b(l.a, l.b, l.fee, amt, bps), $1fee(l.a, l.b, l.fee, amt, bps)}; } }"; }
X=fv_oracle_transfer_
grep -q "$X" "$CPP/fuzz/binding.hpp" && grep -q DRIFT "$DRIFT" || r+="setup: the fixture has other names; "
planted() { # planted KEY PREFIX [MODEL] : IMPL with the header (declarations only) and sep.cpp (the functions)
  mkdir -p "$W/$1-impl"; { echo '#pragma once'; echo '#include <cstdint>'; declared "$2"; calls "$2"; } > "$W/$1-impl/ledger.hpp"
  { model "${3:-$DRIFT}"; functions "" "$2"; } > "$W/$1-impl/sep.cpp"; cp -r "$CPP/fuzz" "$W/$1-fuzz"; }
linked() { sed -i "s|^  INCLUDE_DIRS \"\${IMPL_DIR}\")|  INCLUDE_DIRS \"\${IMPL_DIR}\" $2)|" "$W/$1-fuzz/CMakeLists.txt"
  grep -qF -- "$2)" "$W/$1-fuzz/CMakeLists.txt" || r+="($1) setup: the CMakeLists.txt has another form; "; }
before() { sed -i "s|^add_diff_fuzzer(|$2\n&|" "$W/$1-fuzz/CMakeLists.txt"; }

mkdir -p "$W/a-impl" "$W/b-impl" "$W/h-impl"
{ echo '#pragma once'; model; functions inline $X; calls $X; } > "$W/a-impl/ledger.hpp"
run a cpp "$W/a-impl" "$CPP/fuzz"; refused a "${X}a, an exported name of the oracle, is defined in what "
# (aa) a space, parentheses and a letter that is no ASCII in the paths of the implementation, the fuzz directory and --out: each
# program whose list is read here writes them in its own way
A=$'aa (1) \303\251'; cp -r "$CPP/impl" "$W/$A impl"; cp -r "$CPP/fuzz" "$W/$A fuzz"; run "$A" cpp "$W/$A impl" "$W/$A fuzz"; passed "$A"
cp -r "$CPP/impl" "$W/ag-impl"; echo '[Mount]' > "$W/ag-impl/dev-disk-by\\x2dlabel.mount"; run ag cpp "$W/ag-impl" "$CPP/fuzz"; passed ag
# (ah) in a long directory: the message still says what is wrong at its end, the path by its last parts
AH=$W/$(printf 'a-long-directory-name-%.0s' 1 2 3 4 5)/$(printf 'of-a-users-project-%.0s' 1 2 3 4 5)/ah-impl
mkdir -p "$AH/v\\x2d1"; cp "$CPP/impl/ledger.hpp" "$AH/v\\x2d1/"; echo '#include "v\x2d1/ledger.hpp"' > "$AH/ledger.hpp"; run ah cpp "$AH" "$CPP/fuzz"
[ $rc = out ] || { [ $rc = 3 ] && jq -e '.verdict == "ERROR" and (.detail | contains(".../v/x2d1/ledger.hpp, which is not there (a backslash in the path? clang writes it as /)"))' "$j" > /dev/null 2>&1; } || r+="(ah) exit $rc, $(said ah), want ERROR, a backslash; "
{ echo '#pragma once'; model; functions '__attribute__((weak, noinline))' $X; calls $X; } > "$W/b-impl/ledger.hpp"
run b cpp "$W/b-impl" "$CPP/fuzz"; refused b "the linker met a definition of the oracle's ${X}a in "
planted c $X; before c 'add_library(c180c STATIC "${IMPL_DIR}/sep.cpp")'; echo 'target_link_libraries(conservation_oracle PUBLIC c180c)' >> "$W/c-fuzz/CMakeLists.txt"
run c cpp "$W/c-impl" "$W/c-fuzz"; refused c "libc180c.a(sep.cpp.o)"
planted d $X; before d 'add_library(c180d SHARED "${IMPL_DIR}/sep.cpp")'; linked d 'LINK_LIBRARIES c180d'
run d cpp "$W/d-impl" "$W/d-fuzz"; refused d "libc180d.so"
planted e $X; linked e 'SOURCES "${IMPL_DIR}/sep.cpp" LINK_LIBRARIES -Wl,-z,muldefs'
run e cpp "$W/e-impl" "$W/e-fuzz"; refused e "the link line has -z muldefs: "
planted f $X; { model; functions "" "__wrap_$X"; } > "$W/f-impl/sep.cpp"
linked f "SOURCES \"\${IMPL_DIR}/sep.cpp\" LINK_LIBRARIES -Wl,--wrap=${X}a,--wrap=${X}b,--wrap=${X}fee"
run f cpp "$W/f-impl" "$W/f-fuzz"; refused f "the link line has --wrap=${X}a: "
{ cat "$CPP/impl/ledger.hpp"; echo "namespace ledger { inline uint64_t ${X}a(uint64_t x) { return x; } }"; } > "$W/h-impl/ledger.hpp"
# one definition, two callers: the binding's call redirected by the implementation's header; the implementation's call served by the oracle
planted q c180q_ ; { echo "#define ${X}a c180q_a"; echo "extern \"C\" uint64_t ${X}b(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t) __asm__(\"c180q_b\");"
  echo "#pragma redefine_extname ${X}fee c180q_fee"; } >> "$W/q-impl/ledger.hpp"; linked q 'SOURCES "${IMPL_DIR}/sep.cpp"'
run q cpp "$W/q-impl" "$W/q-fuzz"; for f in a b fee; do refused q "$X$f, an exported name of the oracle, is used in "; done
# the same calls, their names put together by a macro of the binding: redirected, then honest; then a binding that declares three and calls one
for k in y z; do cp -r "$CPP/fuzz" "$W/$k-fuzz"; sed -i "/^inline State oracle_step/,/^}/s/${X}\\([a-z]*\\)(/C180(\\1)(/; s/^namespace binding {/#define C180(f) ${X}##f\\n&/" "$W/$k-fuzz/binding.hpp"
  [ "$(grep -c 'C180(' "$W/$k-fuzz/binding.hpp")" = 4 ] || r+="($k) setup: the binding has another form; "; done
cp "$CPP/fuzz/CMakeLists.txt" "$W/y-fuzz/"; linked y 'SOURCES "${IMPL_DIR}/sep.cpp"'; cp -r "$W/q-impl" "$W/y-impl"
run y cpp "$W/y-impl" "$W/y-fuzz"; refused y "${X}a, an exported name of the oracle, may be put together by a macro in "
run z cpp "$CPP/impl" "$W/z-fuzz"; passed z
cp -r "$CPP/fuzz" "$W/u-fuzz"; python3 -I - "$W/u-fuzz/binding.hpp" $X <<'P' || r+="(u) setup: the binding has another form; "
import re, sys
p, x = sys.argv[1:]; s = open(p).read()
for f, own in (("b", "s.b"), ("fee", "s.fee")):
    s, n = re.subn(r"(,\s*)" + x + f + r"\(s\.a, s\.b, s\.fee, op\.amt, op\.bps\)", r"\1" + own, s); assert n == 1
a = "return x.a == y.a && x.b == y.b && x.fee == y.fee;"; assert s.count(a) == 1
open(p, "w").write(s.replace(a, "return x.a == y.a;"))
P
run u cpp "$CPP/impl" "$W/u-fuzz" ; passed u
[ $rc = out ] || jq -e --arg x $X '.c_names.not_used == [$x + "b", $x + "fee"]' "$j" > /dev/null 2>&1 || r+="(u) the record's not_used: $(jq -c .c_names.not_used "$j" 2>/dev/null); "
planted r c180r_; { echo '#include <cstdint>'; declared $X; for f in a b fee; do echo "extern \"C\" uint64_t c180r_$f(uint64_t a, uint64_t b, uint64_t fee, uint64_t amt, uint64_t bps) { return $X$f(a, b, fee, amt, bps); }"; done; } > "$W/r-impl/sep.cpp"
before r 'add_library(c180r STATIC "${IMPL_DIR}/sep.cpp")'; linked r 'LINK_LIBRARIES c180r'
run r cpp "$W/r-impl" "$W/r-fuzz"; refused r "libc180r.a(sep.cpp.o), which is not the binding's: "
mkdir "$W/s-impl"; { echo '#pragma once'; echo '#include <cstdint>'; declared $X; calls $X; } > "$W/s-impl/ledger.hpp"
run s cpp "$W/s-impl" "$CPP/fuzz"; refused s "${X}a, an exported name of the oracle, is called in $(realpath "$W/s-impl")/ledger.hpp, which is not the binding's: "
run h cpp "$W/h-impl" "$CPP/fuzz"; passed h
[ $rc = out ] || jq -e '.c_names | .common == 0 and .exports == 3 and .traced == 3 and .sources_read >= 1 and .files_compared > 1 and .link_line_read and .inputs == "the linker'"'"'s list"' "$j" > /dev/null 2>&1 \
  || r+="(h) the record's c_names: $(jq -c .c_names "$j" 2>/dev/null); "
planted i c180i_ "$CPP/impl/ledger.hpp"; before i 'enable_language(C)\nadd_library(c180i STATIC "${IMPL_DIR}/sep.cpp")\nadd_library(c180so SHARED "${IMPL_DIR}/own.cpp")'
echo 'extern "C" int c180_own(void) { return 1; }' > "$W/i-impl/own.cpp"; echo '{ local: c180_none; };' > "$W/i-fuzz/names.map"
printf '%s\n' '#include <stdint.h>' "static uint64_t ${X}a(uint64_t x) { return x + 1; }" "uint64_t c180_local(uint64_t x) { return ${X}a(x); }" > "$W/i-impl/local.c"
linked i 'SOURCES "${IMPL_DIR}/local.c" LINK_LIBRARIES c180i -Wl,--no-as-needed c180so "-Wl,--version-script=${CMAKE_CURRENT_SOURCE_DIR}/names.map"'
run i cpp "$W/i-impl" "$W/i-fuzz"; passed i
without=""; missing() { [[ " ${FV_REQUIRE_LANGS:-} " != *" $1 "* ]] || r+="($2) no $1 toolchain, but FV_REQUIRE_LANGS names it; "; without+=" ($2)"; }
gh="${FV_GO_HOME:-$FV_ROOT/go-$FV_GO_VERSION}"
if [ -x "$gh/bin/go" ]; then
  mkdir -p "$W/g-impl"; cp "$GO"/impl/go.mod "$GO"/impl/risk.go "$W/g-impl/"; mkdir "$W/g-impl/side"
  printf '%s\n' 'package side' 'import "C"' '//export fv_risk_pos' 'func fv_risk_pos(limit, pos, open, op, q uint64) uint64 { return pos }' > "$W/g-impl/side/side.go"
  sed -i 's|^import "unsafe"$|import "unsafe"\nimport _ "fvrisk/side"|' "$W/g-impl/risk.go"; grep -q fvrisk/side "$W/g-impl/risk.go" || r+="(g) setup: the import was not added; "
  run g go "$W/g-impl" "$GO/fuzz"
  [ $rc = out ] || { [ $rc -eq 3 ] && [ "$(jq -r .verdict "$j")" = ERROR ] && grep -qF "multiple definition of \`fv_risk_pos'" "$W/g/fuzz.log" && [ ! -s "$W/g/campaign.log" ]; } || r+="(g) exit $rc, $(said g), want the link to fail; "
else missing go g; fi
RS="$ROOT/examples/risk-limit-rust"
if [ -x "${FV_RUST_HOME:-$FV_ROOT/rust}/cargo/bin/cargo-fuzz" ]; then
  mkdir "$W/l-impl"; { cat "$RS/impl-drift/lib.rs"; echo 'mod c180 { use super::{step, State};'
    for f in pos open last; do echo "#[no_mangle] pub extern \"C\" fn fv_risk_$f(limit: u64, pos: u64, open: u64, op: u64, q: u64) -> u64 { step(State { limit, pos, open, last: 0 }, op, q).$f }"; done; echo '}'; } > "$W/l-impl/lib.rs"
  run l rust "$W/l-impl" "$RS/fuzz"
  [ $rc = out ] || { [ $rc -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | startswith("C name check: ") and contains("fv_risk_"))' "$j" > /dev/null 2>&1 && [ ! -s "$W/l/campaign.log" ]; } || r+="(l) exit $rc, $(said l), want ERROR; "; [ $rc = out ] || fixed l
  run l rust "$RS/impl" "$RS/fuzz"; passed l   # honest, in the --out of the refused run
  mkdir "$W/w-impl"; { sed 's|^pub fn step(|fn stepped(|' "$RS/impl/lib.rs"; echo 'extern "C" { fn fv_risk_pos(limit: u64, pos: u64, open: u64, op: u64, q: u64) -> u64; }'
    echo 'pub fn step(s: State, op: u64, q: u64) -> State { State { pos: unsafe { fv_risk_pos(s.limit, s.pos, s.open, op, q) }, ..stepped(s, op, q) } }'; } > "$W/w-impl/lib.rs"
  A=$'ab (1) \303\251'; run "$A" rust "$RS/impl" "$RS/fuzz"; passed "$A"   # as (aa), in --out: Rust's linker is lld, with a list of its own form
  run w rust "$W/w-impl" "$RS/fuzz"
  [ $rc = out ] || { [ $rc -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | startswith("C name check: ") and contains("fv_risk_pos, an exported name of the oracle, is declared as an external function in "))' "$j" > /dev/null 2>&1 && [ ! -s "$W/w/campaign.log" ]; } || r+="(w) exit $rc, $(said w), want ERROR; "; [ $rc = out ] || fixed w
  cp -r "$RS/fuzz" "$W/m-fuzz"; printf '\n[profile.release]\nlto = "fat"\n' >> "$W/m-fuzz/Cargo.toml"; run m rust "$RS/impl" "$W/m-fuzz"; passed m
  [ $rc = out ] || jq -e '.c_names | .common == 0 and .exports >= 3 and .traced >= 3 and .files_compared > 1 and .link_line_read' "$j" > /dev/null 2>&1 || r+="(m) the record's c_names: $(jq -c .c_names "$j" 2>/dev/null); "
  # the classify build too is without lto: with it, it does not link, and the campaign has no labels and no retention pass
  [ $rc = out ] || jq -e '.classes | .error == null and .skipped == null and (.classes | length) > 0 and .retention.runs > 0 and .retention.skipped == null' "$j" > /dev/null 2>&1 || r+="(m) no labels or no retention pass: $(jq -c '.classes | [.error, .skipped, .retention]' "$j" 2>/dev/null | cut -c1-300), $W/m/build-classify.log: [$(grep -m1 'error' "$W/m/build-classify.log" 2>/dev/null | cut -c1-160)]; "
else missing rust "l), (m), (w), (ab"; fi
PE="$ROOT/examples/risk-limit-py"; py="${FV_PY:-$FV_ROOT/py/venv/bin/python}"
if [ -x "$py" ] && "$py" -I -c 'import atheris' 2> /dev/null; then
  cp -r "$PE/fuzz" "$W/o-fuzz"; echo 'unsigned long fv_risk_pos(unsigned long l, unsigned long p) { return p; }' > "$W/o.c"; clang -shared -fPIC -o "$W/o-fuzz/libo.so" "$W/o.c"
  printf '\nimport ctypes as _c, os as _o\n_c.CDLL(_o.path.join(_o.path.dirname(_o.path.abspath(__file__)), "libo.so"), mode=_c.RTLD_GLOBAL)\n' >> "$W/o-fuzz/binding.py"
  run o python "$PE/impl" "$W/o-fuzz"
  [ $rc = out ] || { [ $rc -eq 3 ] && [ "$(jq -r .verdict "$j")" = ERROR ] && grep -rqsF "diff-oracle: ORACLE ERROR: fv_risk_pos has a second definition in this process: " "$W/o" --include='*.log'; } || r+="(o) exit $rc, $(said o), want ERROR for the second definition; "
  cp -r "$PE/fuzz" "$W/v-fuzz"; echo 'unsigned long fv_risk_aux(unsigned long p) { return p + 1; }' > "$W/v.c"; clang -shared -fPIC -o "$W/v-fuzz/libo.so" "$W/v.c"
  printf '\nimport ctypes as _c, os as _o\n_c.CDLL(_o.path.join(_o.path.dirname(_o.path.abspath(__file__)), "libo.so"), mode=_c.RTLD_GLOBAL)\n' >> "$W/v-fuzz/binding.py"
  run v python "$PE/impl" "$W/v-fuzz" helped; passed v
  [ $rc = out ] || nm -D "$W/v/oracle-library/libdiff_risk_oracle.so" 2>/dev/null | grep ' T fv_risk_aux$' > /dev/null || r+="(v) setup: the oracle does not export the helper; "
else missing python "o), (v"; fi
# (p) the bridges' check
P="$W/p"; mkdir "$P"; (cd "$P" && echo 'int fv_x(void) { return 1; }' > o.c && echo 'int fv_y(void) { return 1; }' > y.c && clang -shared -fPIC -o liby.so y.c && clang -shared -fPIC -o libx.so o.c \
  && clang -shared -fPIC -o libo.so o.c -Wl,--no-as-needed -L. -ly "-Wl,-rpath,$P" && printf '%s\n' '#define _GNU_SOURCE' '#include "fv_oracle_own.h"' 'int main(int c, char** v) {' \
     '  if (c > 3) dlopen(v[3], RTLD_NOW | RTLD_GLOBAL);' '  void* l = dlopen(v[1], RTLD_NOW | RTLD_LOCAL); void* f = l ? dlsym(l, v[2]) : 0; return f ? fv_not_own(v[1], v[2], f) : 9; }' > m.c \
  && clang -I "$ROOT/fuzz" m.c -ldl -o m) > "$P/make.out" 2>&1 || r+="(p) setup: $(tail -1 "$P/make.out" | cut -c1-120); "
p() { "$P/m" "$P/libo.so" "${@:2}" > "$P/$1.out" 2>&1; echo $?; }
[ "$(p own fv_x)" = 0 ] || r+="(p) the oracle's own function is refused [$(head -1 "$P/own.out")]; "
{ [ "$(p twice fv_x "$P/libx.so")" = 1 ] && grep -q "fv_x has a second definition" "$P/twice.out"; } || r+="(p) a second definition in the global scope passes; "
{ [ "$(p needed fv_y)" = 1 ] && grep -q "fv_y is not the oracle's own" "$P/needed.out"; } || r+="(p) a function of a library that the oracle needs passes; "

# (j) the link line's words
jt=$(python3 -I -B - "$ROOT/fuzz" <<'P' 2>&1
import sys
sys.path.insert(0, sys.argv[1])
from check_names import option_findings as f
bad = ["-Wl,--wrap=x", "-Wl,--wrap,x", "-Xlinker --wrap -Xlinker x", "-Wl,-wrap=x", "-Wl,--wra=x", "-Wl,--defsym=a=b", "-Wl,--defsym,a=b", "-Wl,--defsy=a=b",
       "-Wl,-z,muldefs", "-Wl,-zmuldefs", "-z muldefs", "-zmuldefs", "-Xlinker -z -Xlinker muldefs", "-Wl,-z,now -Wl,-z,muldefs", "-z now -z muldefs",
       "-Wl,--allow-multiple-definition", "-Wl,-allow-multiple-definition", "-Wl,--allow-mult", "-Wl,-T,x.ld", "-Wl,-Tx.ld", "-T x.ld", "-Wl,--script=x.ld",
       "-Wl,-dT,x.ld", "-Wl,--just-symbols=x", "@words", "-Wl,@words", "-flto", "-flto=thin", "--ld-path=/x/ld", "-fuse-ld=/x/ld"]
good = ["-Wl,-rpath,/x", "-Wl,-z,relro -Wl,-z,now", "-z now", "-Wl,-z,defs", "-Wl,--whole-archive a.a -Wl,--no-whole-archive", "-Wl,-Ttext-segment=0x1000",
        "-Wl,--version-script=v.map", "-Wl,--dynamic-list=d", "-Wl,--gc-sections", "-Wl,-soname,x", "-Wl,--as-needed", "-fuse-ld=lld", "-Wl,--allow-shlib-undefined",
        "-Wl,--dependency-file=x", "-fsanitize=fuzzer,address,undefined", "-O2 -g -static-libgcc -lm", "-Wl,-rpath,$ORIGIN/wrap"]
print("; ".join([f"passes {w}" for w in bad if not f(["clang++", "a.o"] + w.split())] + [f"refuses {w}" for w in good if f(["clang++", "a.o"] + w.split())]))
P
)
[ -z "$jt" ] || r+="(j) $jt; "
# (k) what cannot be read is no "nothing in common"
K="$W/k"; mkdir "$K"; ck=0
deps() { local o=$1; shift; printf '%s:' "$o"; printf ' \\\n  %s' "$@"; echo; printf '\n%s:\n' "$@"; }   # as the linker writes its list
(cd "$K" && echo 'int c180k_o(void) { return 1; }' > o.c && echo 'int main(void) { return 0; }' > m.c && clang -c o.c m.c && ar rcs libo.a o.o && printf 'BC\300\336junk' > bad.o \
  && ar rcs libbad.a m.o bad.o && clang m.o libo.a -o bin && echo "clang m.o libo.a -o bin" > link.txt && deps bin m.o libo.a > good.d && deps bin m.o libo.a libbad.a > bad.d && deps bin m.o > none.d && echo "bin: m.o libo.a" > form.d) > "$K/make.out" 2>&1 \
  || r+="(k) setup: $(tail -1 "$K/make.out" | cut -c1-120); "
k() { python3 -I -B "$ROOT/fuzz/check_names.py" compare --lean "$K/none" --binary "$K/bin" --link-txt "$K/link.txt" --link-dir "$K" --json "$K/$1.json" "${@:2}" > "$K/$1.out" 2>&1; ck=$?; }
k good --oracle-archive "$K/libo.a" --link-deps "$K/good.d"; [ $ck -eq 0 ] || r+="(k) the honest list: exit $ck [$(head -1 "$K/good.out" | cut -c1-120)]; "
k bad --oracle-archive "$K/libo.a" --link-deps "$K/bad.d"; { [ $ck -eq 2 ] && grep -qE "^nm (cannot read|wrote a line this cannot read)" "$K/bad.out"; } || r+="(k) an unreadable member: exit $ck; "
k none --link-deps "$K/good.d"; [ $ck -eq 2 ] || r+="(k) no archive of the oracle: exit $ck; "
k list --oracle-archive "$K/libo.a" --link-deps "$K/none.d"; { [ $ck -eq 2 ] && grep -q "names no archive of the oracle" "$K/list.out"; } || r+="(k) a list without the oracle: exit $ck; "
k form --oracle-archive "$K/libo.a" --link-deps "$K/form.d"; { [ $ck -eq 2 ] && grep -q "has a form that this cannot read" "$K/form.out"; } || r+="(k) a list in another form: exit $ck; "
# reading 3 alone: a library that a library of the link needs, which the linker's list (written here) does not name
(cd "$K" && clang -shared -fPIC -o "libdeep 1.so" o.c && echo 'int c180k_own(void) { return 1; }' > own.c && clang -shared -fPIC -o libnear.so own.c -Wl,--no-as-needed -L. "-l:libdeep 1.so" "-Wl,-rpath,$K" \
  && clang m.o libo.a -Wl,--no-as-needed -L. -lnear "-Wl,-rpath,$K" -o deep && deps deep m.o libo.a libnear.so > deep.d) > "$K/deep.make" 2>&1 || r+="(k) setup: $(tail -1 "$K/deep.make" | cut -c1-120); "
k deep --oracle-archive "$K/libo.a" --link-deps "$K/deep.d" --binary "$K/deep"; { [ $ck -eq 1 ] && grep -q "libdeep 1.so" "$K/deep.out"; } || r+="(k) a library that only the loader maps: exit $ck; "
# the fallback, when the harness could not link: every file of the trees, and those that the link line names elsewhere
(cd "$K" && mkdir tree far other && cp m.o tree/ && printf '!<arch>\ndebian-binary   0           0     0     100644  4         `\n2.0\n' > tree/pkg.deb && ar rcs far/libfar.a o.o && printf 'BC\300\336junk' > other/lto.o \
  && echo "clang m.o libo.a -Lfar -lfar -o bin" > far.txt) > "$K/tree.out" 2>&1 || r+="(k) setup: $(tail -1 "$K/tree.out" | cut -c1-120); "
k tree --oracle-archive "$K/libo.a" --tree "$K/tree"; { [ $ck -eq 0 ] && jq -e '.skipped | length == 1 and (.[0] | endswith("/pkg.deb"))' "$K/tree.json" > /dev/null; } || r+="(k) a package in the tree: exit $ck [$(tail -1 "$K/tree.out" | cut -c1-120)], want 0 and its name in the record; "
k lto --oracle-archive "$K/libo.a" --tree "$K/tree" --tree "$K/other"; { [ $ck -eq 2 ] && grep -q "lto.o is LLVM bitcode" "$K/lto.out"; } || r+="(k) bitcode in the tree: exit $ck; "
k far --oracle-archive "$K/libo.a" --tree "$K/tree" --link-txt "$K/far.txt"; { [ $ck -eq 1 ] && grep -q "far/libfar.a(o.o)" "$K/far.out"; } || r+="(k) a library outside the trees: exit $ck; "
# (x) the shared oracle's own calls: bound inside it, or refused
(cd "$K" && echo 'int fv_h(int x) { return x + 1; } int fv_b(int x) { return fv_h(x); }' > s.c && clang -shared -fPIC -o open.so s.c && clang -shared -fPIC -Wl,-Bsymbolic-functions -o bound.so s.c \
  && printf 'int fv_c; int l_own; int fv_b(int x) { return fv_c + l_own + x; }' > v.c && clang -shared -fPIC -Wl,-Bsymbolic-functions -o const.so v.c) > "$K/shared.out" 2>&1 || r+="(x) setup: $(tail -1 "$K/shared.out" | cut -c1-120); "
x() { python3 -I -B "$ROOT/fuzz/check_names.py" shared --oracle-archive "$K/$1.so" > "$K/$1.said" 2>&1; echo $?; }
[ "$(x bound)" = 0 ] || r+="(x) a closed library is refused [$(tail -1 "$K/bound.said")]; "
{ [ "$(x open)" = 1 ] && grep -q '^fv_h$' "$K/open.said"; } || r+="(x) a library that leaves its own call to the loader passes; "
{ [ "$(x const)" = 1 ] && grep -q '^fv_c$' "$K/const.said"; } || r+="(x) an exported constant that is left to the loader passes [$(tail -1 "$K/const.said")]; "
# (ac) a redirect that takes the calls of one file of the binding, or of one of two sources that compile a function of its
# header, a static one too, or of a header beside a table of functions, and leaves the others; eight honest forms beside it; two
# honest forms that are refused, with what to do in the message; (ad) a binding that calls no export
S="$W/ac"; mkdir -p "$S/b" "$S/i"
(cd "$S" && echo 'int fv_x(int a) { return a; } int fv_y(int a) { return a; }' > o.c && clang -c o.c && ar rcs libo.a o.o
 echo 'extern "C" int fv_x(int); extern "C" int fv_y(int);' > b/decl.hpp
 printf '#pragma once\n#include "decl.hpp"\ninline int both(int a) { return fv_y(a); }\n' > b/both.hpp
 echo 'int main() { extern int f(int), g(int); return f(1) + g(2); }' > b/main.cpp
 printf 'fv_x(3),\nfv_x(4),\n' > b/calls.inc; echo 'extern "C" int im_x(int a) { return a; }' > i/im.cpp; : > i/none.hpp
 printf '#pragma once\nnamespace led { inline int fv_x(int a) { return a; } struct S { int fv_y; };\ntemplate <class, int> struct T { static int fv_x(int a) { return a; } }; }\n' > i/led.hpp
 echo 'static int cmp(int a) { return ORACLE(a); }' > b/made.hpp
 printf '#include "decl.hpp"\nstatic int one(int a) { auto h = [](int b) { return fv_x(b); }; return h(a) + fv_x(a); }\n' > b/st.hpp
 for f in x y; do printf 'extern "C" int im_x(int);\n#define fv_%s im_x\n' $f > i/red$f.hpp; done) > "$S/make.out" 2>&1 || r+="(ac) setup: $(tail -1 "$S/make.out" | cut -c1-120); "
ac() { # ac NAME WANT-EXIT TEXT A.CPP LINES OF B.CPP...: the check on the target made of main.cpp, a.cpp, b.cpp and the implementation's im.cpp
  local n=$1 w=$2 t=$3 s o=() c="" x; printf '%s\n' "$4" > "$S/b/a.cpp"; shift 4; printf '%s\n' "$@" > "$S/b/b.cpp"
  (cd "$S" || exit 9
   for s in b/main.cpp b/a.cpp b/b.cpp i/im.cpp; do
     x="$n-${s#*/}.o"; clang++ -Ib -Ii -c "$s" -o "$x" || exit 9; o+=("$x"); c+=",{\"directory\":\"$S\",\"file\":\"$s\",\"output\":\"$x\",\"arguments\":[\"clang++\",\"-Ib\",\"-Ii\",\"-c\",\"$s\",\"-o\",\"$x\"]}"; done
   echo "[${c#,}]" > "$n.json"; clang++ "${o[@]}" libo.a -o "$n" || exit 9; deps "$n" "${o[@]}" libo.a > "$n.d"; echo "clang++ ${o[*]} libo.a -o $n" > "$n.txt"
   python3 -I -B "$ROOT/fuzz/check_names.py" compare --oracle-archive libo.a --lean "$S/none" --binary "$n" --link-txt "$n.txt" --link-dir "$S" --link-deps "$n.d" \
     --commands "$n.json" --binding "$S/b" --impl "$S/i" --json "$n.rec") > "$S/$n.out" 2>&1; x=$?
  { [ $x = "$w" ] && grep -F -- "$t" "$S/$n.out" > /dev/null || [ "$x$w" = 00 ]; } || r+="(${n%%-*}) ${n#*-}: exit $x [$(tail -1 "$S/$n.out" | cut -c1-160)], want $w; "
}
A2='#include "both.hpp"
int f(int a) { return fv_x(a) + both(a); }'
ac ac-file 1 "fv_x, an exported name of the oracle, is used in $S/b/b.cpp, but not by what that file compiles to" "$A2" '#include "redx.hpp"' '#include "both.hpp"' 'int g(int a) { return fv_x(a) + both(a); }'
ac ac-header 1 "fv_y, an exported name of the oracle, is used by a function of $S/b/both.hpp as $S/b/a.cpp compiles it" "$A2" '#include "decl.hpp"' '#include "redy.hpp"' '#include "both.hpp"' 'int g(int a) { return fv_x(a) + both(a); }'
ac ac-honest 0 "" "$A2" '#include "none.hpp"' '#include "both.hpp"' 'int g(int a) { return fv_x(a) + both(a); }'
ac ac-list 0 "" "$A2" '#include "both.hpp"' 'int g(int a) { int t[] = {' '#include "calls.inc"' '0}; return t[a]; }'
ac ac-pointer 0 "" "$A2" '#include "both.hpp"' 'static int (*const p[])(int) = {fv_x, fv_y};' 'int g(int a) { return p[a & 1](a); }'
ac ac-lambda 0 "" "$A2" '#include "both.hpp"' 'int g(int a) { auto h = [](int b) { return fv_x(b); }; return h(a) + both(a); }'
ac ac-macro 0 "" "$A2" '#include "both.hpp"' '#define CALL(a) fv_x(a)' 'int g(int a) { return CALL(a) + both(a); }'
ac ac-scope 0 "" "$A2" '#include "led.hpp"' 'int g(int a) { led::S s{a}, *p = &s; return led::fv_x(a) + s.fv_y + p->fv_y; }'
ac ac-template 0 "" "$A2" '#include "led.hpp"' 'int g(int a) { return led::T<const led::S*, 3>::fv_x(a); }'
ac ac-compared 1 "fv_x, an exported name of the oracle, is used in $S/b/b.cpp, but not by what that file compiles to" "$A2" '#include "redx.hpp"' '#include "both.hpp"' 'int g(int a) { return (a < both(a)) > ::fv_x(a); }'
ac ac-made 1 "if a macro of yours writes this function, once for each export, give the function another name in each source" '#include "decl.hpp"
#define ORACLE fv_x
#include "made.hpp"
int f(int a) { return cmp(a); }' '#include "decl.hpp"' '#define ORACLE fv_y' '#include "made.hpp"' 'int g(int a) { return cmp(a); }'
ac ac-other 1 "if the file means something else by this name, rename the spec's export" 'extern "C" int fv_y(int);
int f(int a) { return fv_y(a); }' '#include "led.hpp"' 'int g(int a) { return led::fv_x(a); }'
ac ac-global 1 "fv_x, an exported name of the oracle, is used in $S/b/b.cpp, but not by what that file compiles to" "$A2" '#include "redx.hpp"' '#include "both.hpp"' 'int g(int a) { return ::fv_x(a) + both(a); }'
A3='#include "st.hpp"
int f(int a) { return one(a) + fv_y(a); }'
ac ac-static 1 "fv_x, an exported name of the oracle, is used by a function of $S/b/st.hpp as $S/b/a.cpp compiles it" "$A3" '#include "redx.hpp"' '#include "st.hpp"' 'int g(int a) { return one(a); }'
ac ac-staticsame 0 "" "$A3" 'static auto k = [](int a) { return a; };' '#include "st.hpp"' 'int g(int a) { return one(k(a)); }'
ac ac-table 1 "fv_y, an exported name of the oracle, is used in $S/b/both.hpp, but not by what that file compiles to" 'int f(int a) { return a; }' '#include "redy.hpp"' '#include "both.hpp"' '#undef fv_y' \
  'extern "C" int fv_y(int);' 'static int (*const p[])(int) = {fv_y};' 'int g(int a) { return p[a & 0](a) + both(a); }'
ac ad-none 1 "the binding calls no exported name of the oracle: there is nothing to compare" 'int f(int a) { return a; }' '#include "decl.hpp"' 'int g(int a) { return a; }'
# (ae) every line of the loader's list is understood: a library without a SONAME that is linked by a relative path, and one in a
# directory whose name has a line break, are exit 2 (before v0.4.6 they were passed over)
(cd "$K" && clang -shared -fPIC -o libplain.so own.c && clang m.o libo.a -Wl,--no-as-needed ./libplain.so -o rel && deps rel m.o libo.a > rel.d
 d=$'nl\nx'; mkdir "$d" && clang -shared -fPIC -Wl,-soname,libnl.so -o "$d/libnl.so" own.c && clang m.o libo.a -Wl,--no-as-needed "$d/libnl.so" "-Wl,-rpath,$K/$d" -o brk && deps brk m.o libo.a > brk.d) \
  > "$K/loader.make" 2>&1 || r+="(ae) setup: $(tail -1 "$K/loader.make" | cut -c1-120); "
for x in rel brk; do ck=0; (cd "$K" && k $x --oracle-archive "$K/libo.a" --link-deps "$K/$x.d" --binary "$K/$x"; exit $ck); ck=$?
  { [ $ck -eq 2 ] && grep -q "has a line that names no library by its full path" "$K/$x.out"; } || r+="(ae) $x: exit $ck [$(tail -1 "$K/$x.out" | cut -c1-120)], want 2; "; done
# (af) the lists that clang, GNU ld and lld write, of files under directories with a space, a # or a $, are read; a backslash,
# which clang and lld write as "/", is refused: where the list then names nothing, and beside a decoy that it would name
at=$(python3 -I -B - "$ROOT/fuzz" "$W/af" <<'P' 2>&1
import os, subprocess, sys
sys.path.insert(0, sys.argv[1])
from check_expansion import Failed, depfile_paths, link_paths, no_backslash
w = os.path.realpath(sys.argv[2]) if not os.makedirs(sys.argv[2]) else ""; os.chdir(w)
run = lambda *a: subprocess.run(a, check=True, stdout=subprocess.DEVNULL)
open("m.c", "w").write("int main(void) { return 0; }\n"); run("clang", "-c", "m.c"); want = {f"{w}/m.o"}
dirs = ["a b", "a#b", "a$b", " a", "a ", "a  b", "a:b", "a (1)", "a\u3000b", "a\u00a0b"]
for i, d in enumerate(dirs):
    os.mkdir(d); open(f"{d}/h.h", "w").write(f"int f{i};\n"); run("clang", "-xc", "-c", f"{d}/h.h", "-o", f"{d}/x.o"); want.add(f"{w}/{d}/x.o")
    open("u.c", "w").write('#include "h.h"\n'); run("clang", "-c", "u.c", "-I", d, "-MD", "-MF", "u.d", "-o", "u.o")
    got = depfile_paths("u.d", w)
    if got != {f"{w}/u.c", f"{w}/{d}/h.h"}: print("clang", repr(d), sorted(got))
for ld in ("bfd", "lld"):
    run("clang", f"-fuse-ld={ld}", "m.o", *(f"{d}/x.o" for d in dirs), "-Wl,--dependency-file=l.d", "-o", "bin")
    got = {p for p in link_paths("l.d", w) if p.startswith(w + "/")}
    if got != want: print(ld, "missed", sorted(want - got), "made up", sorted(got - want))
os.makedirs("s/a\\b"); open("s/a\\b/h.h", "w").write("int g;\n"); run("clang", "-c", "u.c", "-I", "s/a\\b", "-MD", "-MF", "u.d", "-o", "u.o")
def refused(what, f, *a):
    try: f(*a); print(what, "is not refused")
    except Failed as e:
        if "backslash" not in str(e): print(what, "is refused with", e)
refused("a list with a file that is not there", depfile_paths, "u.d", w)
os.makedirs("s/a/b"); open("s/a/b/h.h", "w").write("int h;\n")
if depfile_paths("u.d", w) != {f"{w}/u.c", f"{w}/s/a/b/h.h"}: print("setup: clang names no decoy")
refused("a directory with a backslash", no_backslash, ["s"]); no_backslash(["a b"])
os.mkdir("v"); open("v/dev-disk-by\\x2dlabel.mount", "w").close(); no_backslash(["v"])   # a systemd unit: no list has it
os.mkdir("t"); os.symlink("../a b", "t/l\\k"); run("clang", "-c", "u.c", "-I", "t/l\\k", "-MD", "-MF", "u.d", "-o", "u.o"); os.makedirs("s2/k"); open("s2/k/h.h", "w").close(); os.symlink("../s2", "t/l")   # t/l/k/h.h is there, and is s2/k/h.h
depfile_paths("u.d", w); refused("a link with a backslash", no_backslash, ["t"])
run("clang", "-fuse-ld=lld", "m.o", "a#b/x.o", "-Wl,--dependency-file=l.d", "-o", "bin"); link_paths("l.d", w); os.unlink("a#b/x.o")
refused("lld's list with a file that is not there", link_paths, "l.d", w)
P
)
[ -z "$at" ] || r+="(af) lists read wrongly: $(tr '\n' ' ' <<< "$at" | cut -c1-400); "

if [ -z "$r" ] && [ -n "${C180_ONLY:-}" ]; then echo "c180_same_name PART only the campaigns $C180_ONLY ran, and the checks alone (no verdict)"; exit 1
elif [ -z "$r" ]; then
  echo "c180_same_name OK one C function that would serve the oracle's calls and the implementation's is ERROR before any input: both define the name: (a) an inline function in a header, seen only in the compiler's unoptimised output, (b) a weak one, (c) a static library, (d) a shared library, (e) -z muldefs, (f) --wrap, (g) an export of a Go package (the link fails), (l) #[no_mangle] functions in Rust, (o) a library that Python opened for the whole process; one defines it: (q) a header that redirects the binding's calls by a macro, an asm label and a pragma, (y) also where a macro makes the names, the implementation's calls served by the oracle in (r) a library, (s) a header, (w) a Rust extern block; PASS: (z) names made by a macro, (u) a binding that declares three exports and calls one, (h) the same name in a C++ namespace, (i) libraries with names of their own and a static function of an export's name, (aa) paths with a space, parentheses and a letter outside ASCII, (ab) also in Rust, (l) honest code in the --out of the refused run, (m) Rust with lto on in its Cargo.toml, with its labels and retention pass, (v) a process-wide function named as an export that only the oracle calls; (j) the link line's words; (k) what cannot be read is exit 2, a library that only the loader names, and the fallback without the linker's list; (p) the bridges' check; (x) a shared oracle that leaves its own calls or an exported constant open is refused; (ac) a redirect in one file of the binding, or in one of two sources that compile a function of its header, is refused, five honest forms pass; (ad) a binding that calls no export is refused; (ae) a line of the loader's list that names no full path is exit 2; (af) odd paths are read from clang's, GNU ld's and lld's lists; each message has the advice for its finding ($n campaigns${without:+, WITHOUT$without})"
else echo "c180_same_name WRONG ${r% } (see $W)"; exit 1; fi
