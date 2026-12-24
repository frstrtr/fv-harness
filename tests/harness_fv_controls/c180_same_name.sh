#!/usr/bin/env bash
# c180_same_name.sh OUTDIR — control c180: a C name that the oracle exports and the implementation defines too is ERROR
# before any input runs: the build can succeed and use one function for both calls, and the campaign would compare it with
# itself. The check: fuzz/check_names.py, called by run_fuzz.sh in the cpp and go lanes and as the linker of the fuzz target
# in the rust and evm lanes; where the oracle is opened at run time, fuzz/python/fv_input.py and fuzz/fv_oracle_own.h.
# Planted, each through run_fuzz.sh, the drift of the lane's drift control behind the oracle's names ((g) and (o): one name
# is enough), so that the campaign passes whichever side's function is used: ERROR (exit 3), no input run:
#   (a) inline functions in the header that the binding includes: put into their callers, no name is left in the object, so
#       only the compiler's output before optimisation shows them; (b) the same, weak and never inlined;
#   (c) a static library that the link reads after the oracle's, the functions in an object of their own; (d) a shared
#       library; (e) ordinary functions and -z muldefs; (f) --wrap of the three names;
#   (g) Go: a package of the module exports a name of the oracle. Go's archive is read before the oracle's, so the link
#       itself fails (multiple definition), as (c) would in that order; C code, where the name could be weak, is refused in
#       a Go implementation (fuzz/go/check_sources.py);
#   (l) Rust: #[no_mangle] functions in the implementation; (o) Python: a library opened for the whole process, before the
#       oracle, defines a name: ERROR at the oracle's load.
# Honest, PASS: (h) a C++ function of that name in a namespace (no C name), and the record's c_names; (i) a static and a
#   shared library with names of their own, and a version script; (m) Rust with lto = "fat" in its Cargo.toml, which the
#   harness turns off (it could put one side's function into the other's caller), and the record's c_names.
# The check alone: (j) link-line words that are refused and words that are not; (k) an archive with a member that nm cannot
#   read, no archive of the oracle, a list of inputs without it: exit 2, never "nothing in common".
# The bridges' check alone (fv_oracle_own.h, Java/Kotlin and JavaScript): (p) the oracle's own function; a second definition
#   in the global scope and a function of a library that the oracle needs: refused.
# All but (h) change the binding or are followed by its check (c174), so they run on the unpinned spec (lib_unpinned.sh).
# Reds: v0.4.4's code: (a) to (f), (l) and (o) PASS. Without the reading of the sources: (a) PASSes; without the comparison
# of the names, the linker's trace or the look at the link line: the cases that rest on it alone; with the link of the Rust
# target not checked: (l) PASSes; with lto left on: (m) is refused; without the look at the global scope: (o) PASSes.
# (g) needs the Go toolchain, (l) and (m) Rust's, (o) Python's with atheris; without it a case is left out, which the line
# says, or WRONG if FV_REQUIRE_LANGS names the language.
# Prints one line "c180_same_name OK|WRONG ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; . "$ROOT/scripts/lib.sh"
OUT="${1:?usage: c180_same_name.sh OUTDIR}"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c180.XXXX")" && pwd); r=""; n=0
. "$ROOT/tests/harness_fv_controls/lib_unpinned.sh"
unpinned_specs "$W/unpinned" conservation="$ROOT/fixtures/conservation" risk-limit="$ROOT/examples/risk-limit/lean" || r+="the unpinned specs could not be made; "
CPP="$ROOT/fixtures/conservation_cpp"; GO="$ROOT/examples/risk-limit-go"; DRIFT="$ROOT/tests/harness_fv_controls/variants/c6_drift/ledger.hpp"
run() { # run KEY LANG IMPL FUZZ_DIR : sets rc and j
  local s=conservation t=diff_transfer; [ "$2" = cpp ] || { s=risk-limit; t=diff_risk; }
  env "${UP_ENV[@]}" "$ROOT/fuzz/run_fuzz.sh" --lean-project "$(up_lean $s)" --lock "$(up_lock $s)" --target $t --lang "$2" --cmake-dir "$4" \
    --impl-dir "$3" --corpus "$W/$1-corpus" --no-merge --out "$W/$1" --runs 2000 > "$W/$1.out" 2>&1
  rc=$?; j="$W/$1/fuzz.json"; n=$((n + 1)); }
said() { jq -r '"\(.verdict) [\(.detail | .[0:200])]"' "$j" 2>/dev/null || tail -1 "$W/$1.out" | cut -c1-200; }
refused() { # refused KEY TEXT : TEXT in the check's findings
  { [ $rc -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | startswith("C name check: "))' "$j" > /dev/null 2>&1 \
      && sed -n '/^C name check (exit 1):$/,$p' "$W/$1/fuzz.log" | grep -qF -- "$2" && [ ! -s "$W/$1/campaign.log" ]; } \
    || r+="($1) exit $rc, $(said "$1"), want ERROR with [$2]; "; }
passed() { { [ $rc -eq 0 ] && [ "$(jq -r .verdict "$j" 2>/dev/null)" = PASS ]; } || r+="($1) exit $rc, $(said "$1"), want PASS; "; }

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
run h cpp "$W/h-impl" "$CPP/fuzz"; passed h
jq -e '.c_names | .common == 0 and .exports == 3 and .traced == 3 and .sources_read >= 1 and .files_compared > 1 and .link_line_read and .inputs == "the linker'"'"'s list"' "$j" > /dev/null 2>&1 \
  || r+="(h) the record's c_names: $(jq -c .c_names "$j" 2>/dev/null); "
planted i c180i_ "$CPP/impl/ledger.hpp"; before i 'add_library(c180i STATIC "${IMPL_DIR}/sep.cpp")\nadd_library(c180so SHARED "${IMPL_DIR}/own.cpp")'
echo 'extern "C" int c180_own(void) { return 1; }' > "$W/i-impl/own.cpp"; echo '{ local: c180_none; };' > "$W/i-fuzz/names.map"
linked i 'LINK_LIBRARIES c180i -Wl,--no-as-needed c180so "-Wl,--version-script=${CMAKE_CURRENT_SOURCE_DIR}/names.map"'
run i cpp "$W/i-impl" "$W/i-fuzz"; passed i
without=""; missing() { [[ " ${FV_REQUIRE_LANGS:-} " != *" $1 "* ]] || r+="($2) no $1 toolchain, but FV_REQUIRE_LANGS names it; "; without+=" ($2)"; }
gh="${FV_GO_HOME:-$FV_ROOT/go-$FV_GO_VERSION}"
if [ -x "$gh/bin/go" ]; then
  mkdir -p "$W/g-impl"; cp "$GO"/impl/go.mod "$GO"/impl/risk.go "$W/g-impl/"; mkdir "$W/g-impl/side"
  printf '%s\n' 'package side' 'import "C"' '//export fv_risk_pos' 'func fv_risk_pos(limit, pos, open, op, q uint64) uint64 { return pos }' > "$W/g-impl/side/side.go"
  sed -i 's|^import "unsafe"$|import "unsafe"\nimport _ "fvrisk/side"|' "$W/g-impl/risk.go"; grep -q fvrisk/side "$W/g-impl/risk.go" || r+="(g) setup: the import was not added; "
  run g go "$W/g-impl" "$GO/fuzz"
  { [ $rc -eq 3 ] && [ "$(jq -r .verdict "$j")" = ERROR ] && grep -qF "multiple definition of \`fv_risk_pos'" "$W/g/fuzz.log" && [ ! -s "$W/g/campaign.log" ]; } || r+="(g) exit $rc, $(said g), want the link to fail; "
else missing go g; fi
RS="$ROOT/examples/risk-limit-rust"
if [ -x "${FV_RUST_HOME:-$FV_ROOT/rust}/cargo/bin/cargo-fuzz" ]; then
  mkdir "$W/l-impl"; { cat "$RS/impl-drift/lib.rs"; echo 'mod c180 { use super::{step, State};'
    for f in pos open last; do echo "#[no_mangle] pub extern \"C\" fn fv_risk_$f(limit: u64, pos: u64, open: u64, op: u64, q: u64) -> u64 { step(State { limit, pos, open, last: 0 }, op, q).$f }"; done; echo '}'; } > "$W/l-impl/lib.rs"
  run l rust "$W/l-impl" "$RS/fuzz"
  { [ $rc -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | startswith("C name check: ") and contains("fv_risk_"))' "$j" > /dev/null 2>&1 && [ ! -s "$W/l/campaign.log" ]; } || r+="(l) exit $rc, $(said l), want ERROR; "
  cp -r "$RS/fuzz" "$W/m-fuzz"; printf '\n[profile.release]\nlto = "fat"\n' >> "$W/m-fuzz/Cargo.toml"; run m rust "$RS/impl" "$W/m-fuzz"; passed m
  jq -e '.c_names | .common == 0 and .exports >= 3 and .traced >= 3 and .files_compared > 1 and .link_line_read' "$j" > /dev/null 2>&1 || r+="(m) the record's c_names: $(jq -c .c_names "$j" 2>/dev/null); "
else missing rust "l), (m"; fi
PE="$ROOT/examples/risk-limit-py"; py="${FV_PY:-$FV_ROOT/py/venv/bin/python}"
if [ -x "$py" ] && "$py" -I -c 'import atheris' 2> /dev/null; then
  cp -r "$PE/fuzz" "$W/o-fuzz"; echo 'unsigned long fv_risk_pos(unsigned long l, unsigned long p) { return p; }' > "$W/o.c"; clang -shared -fPIC -o "$W/o-fuzz/libo.so" "$W/o.c"
  printf '\nimport ctypes as _c, os as _o\n_c.CDLL(_o.path.join(_o.path.dirname(_o.path.abspath(__file__)), "libo.so"), mode=_c.RTLD_GLOBAL)\n' >> "$W/o-fuzz/binding.py"
  run o python "$PE/impl" "$W/o-fuzz"
  { [ $rc -eq 3 ] && [ "$(jq -r .verdict "$j")" = ERROR ] && grep -rqsF "diff-oracle: ORACLE ERROR: fv_risk_pos has a second definition in this process: " "$W/o" --include='*.log'; } || r+="(o) exit $rc, $(said o), want ERROR for the second definition; "
else missing python o; fi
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
(cd "$K" && echo 'int c180k_o(void) { return 1; }' > o.c && echo 'int main(void) { return 0; }' > m.c && clang -c o.c m.c && ar rcs libo.a o.o && printf 'BC\300\336junk' > bad.o \
  && ar rcs libbad.a m.o bad.o && clang m.o libo.a -o bin && echo "clang m.o libo.a -o bin" > link.txt && echo "bin: m.o libo.a" > good.d && echo "bin: m.o libo.a libbad.a" > bad.d && echo "bin: m.o" > none.d) > "$K/make.out" 2>&1 \
  || r+="(k) setup: $(tail -1 "$K/make.out" | cut -c1-120); "
k() { python3 -I -B "$ROOT/fuzz/check_names.py" compare --lean "$K/none" --binary "$K/bin" --link-txt "$K/link.txt" --link-dir "$K" --json "$K/$1.json" "${@:2}" > "$K/$1.out" 2>&1; ck=$?; }
k good --oracle-archive "$K/libo.a" --link-deps "$K/good.d"; [ $ck -eq 0 ] || r+="(k) the honest list: exit $ck [$(head -1 "$K/good.out" | cut -c1-120)]; "
k bad --oracle-archive "$K/libo.a" --link-deps "$K/bad.d"; { [ $ck -eq 2 ] && grep -qE "^nm (cannot read|wrote a line this cannot read)" "$K/bad.out"; } || r+="(k) an unreadable member: exit $ck; "
k none --link-deps "$K/good.d"; [ $ck -eq 2 ] || r+="(k) no archive of the oracle: exit $ck; "
k list --oracle-archive "$K/libo.a" --link-deps "$K/none.d"; [ $ck -eq 2 ] || r+="(k) a list without the oracle: exit $ck; "

if [ -z "$r" ]; then
  echo "c180_same_name OK a C name of the oracle that the implementation defines too is ERROR before any input: (a) an inline function in a header, seen only in the compiler's unoptimised output, (b) a weak one, (c) a static library, (d) a shared library, (e) -z muldefs, (f) --wrap, (g) an export of a Go package (the link fails); PASS: (h) the same name in a C++ namespace, recorded in fuzz.json c_names, (i) libraries with names of their own; (l) #[no_mangle] functions in Rust, (o) a library that Python opened for the whole process; PASS: (m) Rust with lto on in its Cargo.toml; (j) the link line's words; (k) what cannot be read is exit 2; (p) the bridges' check ($n campaigns${without:+, WITHOUT$without})"
else echo "c180_same_name WRONG ${r% } (see $W)"; exit 1; fi
