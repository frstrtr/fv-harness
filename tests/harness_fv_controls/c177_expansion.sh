#!/usr/bin/env bash
# c177_expansion.sh OUTDIR — control c177: project code that the fuzz build expands differently from a release build is refused
# after the build and before the campaign (fuzz/check_expansion.py, called by run_fuzz.sh for the cpp, go, rust and evm lanes).
# Every planted name is made by a macro, so the check of words (control c175) passes the file. The implementation is right
# in the fuzz build and has a drift otherwise. ERROR (exit 3) "expansion check", naming the place; no input is run:
#   (a) a C++ header; (b) a C source; (d) as (a), under a #line directive that names a system header; (f) a C source in a static
#   library of the project; (h) a header that the project's build generates; (i) Rust, cfg(fuzzing); (k) the same in a
#   crate of the implementation that the fuzz target depends on; (g) a CMakeLists.txt that keeps no list of compile commands;
#   the harness's own DIFF_ORACLE_BINDING, its name made by token pasting and its value made a string: (l) in an implementation
#   header found through -I, (m) in a fuzz-directory header that the binding includes with quotes; (p) a test of whether
#   it is defined, its name pasted, in an implementation header that only the template's unit includes.
# PASS: (c) honest C with assert, __DATE__ and a #line directive; (j) honest Rust with debug_assert! and, a stated limit, with
#   cfg(debug_assertions) made by a macro; __FILE__ and assert() (n) in the binding and in a fuzz-directory header that it
#   includes with quotes, (o) in an implementation header found through -I: the same in both expansions; (q) the template
#   vendored in the fuzz directory and the binding named by a relative path, found beside the template.
# Rust, the compiler itself: files in the fuzz directory name a stand-in for a program of the build. The stand-in compiler
# sets cfg(c177) in the real compile alone, for which the code is right; the expansions, and a release build, have the drift.
#   The build uses the pinned toolchain all the same, and the campaign FAILs on the drift: (r) build.rustc in .cargo/config.toml;
#   (s) build.rustc-workspace-wrapper; (t) rust-toolchain.toml with a path, whose cargo names the stand-in too. PASS, with labels
#   and the retention pass: (u) an honest project with a linker of its own (which must not run), a rustc-wrapper that this host
#   lacks, a variable and an alias of its own, and rust-toolchain.toml with another channel; (uc) the same linker under
#   [target.'cfg(...)'].
#   (zf) a toolchain that is not the pinned release, by what its rustc or its cargo says: ERROR before the build.
#   ERROR before the build, naming file and key: (v) [env] PATH, (w) [env] LD_PRELOAD and LIBRARY_PATH, (x) [alias] fuzz, (y) include;
#   a profile's rustflags, which reach rustc beside the harness's RUSTFLAGS on this nightly: (z) cargo-features in Cargo.toml,
#   (za) [unstable] profile-rustflags in .cargo/config.toml. (zb), the rustc wrapper alone: a code generator, an LLVM plugin,
#   a sysroot or a linker other than cc in rustc's arguments is refused, in each spelling; cargo-fuzz's own flags pass;
#   (zc) the same names written with '_', as rustc takes them; (zd) the same in an argument file, @FILE and @shell:FILE, and an
#   argument file that cannot be read. (ze) a profile's rustflags in the workspace root that package.workspace names, which
#   does not stand above the fuzz directory: ERROR naming that root's Cargo.toml.
# Reds, on copies of run_fuzz.sh (C177_ONLY): without RUSTC, RUSTC_WORKSPACE_WRAPPER, RUSTUP_TOOLCHAIN, the linker's variable or
# RUSTC_WRAPPER in cargo's environment (r), (s), (t) and twice (u) are WRONG; with nothing refused, (v) to (y); without the rule on
# profiles, (z) and (za); without the wrapper's rule on rustc's words, (zb); with '_' kept in an option's name, (zc); with
# argument files not read, (zd); without following package.workspace, (ze).
# (b), (c), (f) to (h), (k), (m), (n), (q) and (r) to (y) change the binding (their own build or Cargo files), so they run on the unpinned spec
# (lib_unpinned.sh); the others on the shipped one.
# Red: run_fuzz.sh before this check: (a), (b), (d), (f) to (i) and (k) all PASS. check_expansion.py with the harness's own
# names in both expansions (v0.4.3's first candidate): (l) and (m) PASS. The binding's name spelled with "/./" in place of
# the shim: (n) is refused (its __FILE__ differs). The shim of v0.4.3's second candidate (the name left defined, no
# -iquote): (p) PASSes, (q) is ERROR (the binding not found).
# The Rust cases need the Rust toolchain; without it they are left out, which the line says, or WRONG if FV_REQUIRE_LANGS
# names rust. Prints one line "c177_expansion OK|WRONG ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; . "$ROOT/scripts/lib.sh"
OUT="${1:?usage: c177_expansion.sh OUTDIR}"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c177.XXXX")" && pwd); r=""; n=0
# A changed binding runs on the unpinned copy of its spec (lib_unpinned.sh: never countable, CLOSE refuses it): UNPIN=1 before
# the call. A tree from before the signed bindings (a red copy) has no helper and needs none: its shipped specs pin nothing.
UENV=()
if [ -f "$ROOT/tests/harness_fv_controls/lib_unpinned.sh" ]; then
  . "$ROOT/tests/harness_fv_controls/lib_unpinned.sh"
  unpinned_specs "$W/unpinned" conservation="$ROOT/fixtures/conservation" risk-limit="$ROOT/examples/risk-limit/lean" || r+="the unpinned specs could not be made; "
  UENV=("${UP_ENV[@]}")
elif [ -e "$ROOT/fixtures/conservation/spec/coupling.pins" ]; then r+="lib_unpinned.sh is missing; "; fi
CPP="$ROOT/fixtures/conservation_cpp"; RS="$ROOT/examples/risk-limit-rust"; DRIFT="$ROOT/tests/harness_fv_controls/variants/c6_drift/ledger.hpp"
run() { # run KEY LANG IMPL FUZZ_DIR : sets rc and j; with C177_ONLY="KEY..." (the reds) other keys are left out
  [ -z "${C177_ONLY:-}" ] || [[ " $C177_ONLY " == *" $1 "* ]] || { rc=out; return; }
  local a=(--lean-project "$ROOT/fixtures/conservation" --lock "$ROOT/locks/conservation.sha256" --target diff_transfer)
  [ "$2" = cpp ] || a=(--lean-project "$ROOT/examples/risk-limit/lean" --lock "$ROOT/locks/risk-limit.sha256" --target diff_risk)
  local ue=(); if [ -n "${UNPIN:-}" ] && [ ${#UENV[@]} -gt 0 ]; then   # the same spec, unpinned
    ue=("${UENV[@]}"); local s=conservation; [ "$2" = cpp ] || s=risk-limit; a[1]=$(up_lean $s); a[3]=$(up_lock $s); fi
  env "${ue[@]}" "$ROOT/fuzz/run_fuzz.sh" "${a[@]}" --lang "$2" --cmake-dir "$4" --impl-dir "$3" --corpus "$W/$1-corpus" --no-merge --out "$W/$1" --runs 2000 > "$W/$1.out" 2>&1
  rc=$?; j="$W/$1/fuzz.json"; n=$((n + 1)); }
said() { jq -r '"\(.verdict) [\(.detail | .[0:200])]"' "$j" 2>/dev/null || tail -1 "$W/$1.out" | cut -c1-200; }
refused() { # refused KEY TEXT
  [ $rc = out ] || { [ $rc -eq 3 ] && jq -e --arg t "$2" '.verdict == "ERROR" and (.detail | startswith("expansion check") and contains($t))' "$j" > /dev/null 2>&1 \
      && ! grep -q 'INITED\|#[0-9]*[[:space:]]*NEW' "$W/$1/fuzz.log"; } || r+="($1) exit $rc, $(said "$1"), want ERROR naming $2; "; }
passed() { [ $rc = out ] || { [ $rc -eq 0 ] && [ "$(jq -r .verdict "$j" 2>/dev/null)" = PASS ]; } || r+="($1) exit $rc, $(said "$1"), want PASS; "; }
two() { # two RIGHT WRONG : both texts under a sanitizer test whose names a macro makes
  echo '#define HF(x) __has_feature(x##_sanitizer)'; echo '#if HF(address)'; cat "$1"; echo '#else'; cat "$2"; echo '#endif'; }

mkdir -p "$W/a-impl"; two "$CPP/impl/ledger.hpp" "$DRIFT" > "$W/a-impl/ledger.hpp"
run a cpp "$W/a-impl" "$CPP/fuzz"; refused a "a-impl/ledger.hpp:"
mkdir -p "$W/d-impl"; { echo '#line 1 "/usr/include/stdint.h"'; cat "$W/a-impl/ledger.hpp"; } > "$W/d-impl/ledger.hpp"
run d cpp "$W/d-impl" "$CPP/fuzz"; refused d "d-impl/ledger.hpp:"
# The harness's own DIFF_ORACLE_BINDING, pasted (l, m), and honest __FILE__ and assert() (n, o)
pasted() { printf '%s\n' '#define C177_CAT2(a, b) a##b' '#define C177_CAT(a, b) C177_CAT2(a, b)' '#define C177_STR2(x) #x' \
  '#define C177_STR(x) C177_STR2(x)' "static const unsigned c177_$1 = sizeof(C177_STR(C177_CAT(DIFF_ORACLE_, BINDING)));"; }
honest() { printf '%s\n' '#include <cassert>' "inline const char* c177_where_$1() { assert(__LINE__ > 0); return __FILE__; }"; }
mkdir -p "$W/l-impl"; { cat "$CPP/impl/ledger.hpp"; pasted l; } > "$W/l-impl/ledger.hpp"
run l cpp "$W/l-impl" "$CPP/fuzz"; refused l "l-impl/ledger.hpp:"
cp -r "$CPP/fuzz" "$W/m-fuzz"; pasted m > "$W/m-fuzz/c177m.hpp"; sed -i 's|^#include "ledger.hpp"$|#include "ledger.hpp"\n#include "c177m.hpp"|' "$W/m-fuzz/binding.hpp"
grep -q c177m "$W/m-fuzz/binding.hpp" || r+="(m) setup: the include was not added; "
UNPIN=1 run m cpp "$CPP/impl" "$W/m-fuzz"; refused m "m-fuzz/c177m.hpp:"
cp -r "$CPP/fuzz" "$W/n-fuzz"; honest n1 > "$W/n-fuzz/c177n.hpp"; honest n2 >> "$W/n-fuzz/binding.hpp"
sed -i 's|^#include "ledger.hpp"$|#include "ledger.hpp"\n#include "c177n.hpp"|' "$W/n-fuzz/binding.hpp"
grep -q c177n "$W/n-fuzz/binding.hpp" || r+="(n) setup: the include was not added; "
UNPIN=1 run n cpp "$CPP/impl" "$W/n-fuzz"; passed n
mkdir -p "$W/o-impl"; { cat "$CPP/impl/ledger.hpp"; honest o; } > "$W/o-impl/ledger.hpp"
run o cpp "$W/o-impl" "$CPP/fuzz"; passed o
# (p) whether DIFF_ORACLE_BINDING is defined, its name pasted, in an implementation header that only the template's unit
# includes (the shipped fixture's layout): right in the fuzz build, the drift otherwise
mkdir -p "$W/p-impl"; { echo '#define C177_CHK defined(DIFF_ORACLE_ ## BINDING)'; echo '#if C177_CHK'; cat "$CPP/impl/ledger.hpp"; echo '#else'; cat "$DRIFT"; echo '#endif'; } > "$W/p-impl/ledger.hpp"
run p cpp "$W/p-impl" "$CPP/fuzz"; refused p "p-impl/ledger.hpp:"
# (q) the template and LeanOracle.cmake vendored in the fuzz directory, the binding named "binding.hpp" (relative): the
# template finds it beside itself, and so must the release side
cp -r "$CPP/fuzz" "$W/q-fuzz"
for f in LeanOracle.cmake diff_oracle_template.cpp fv_classify.hpp; do
  case "$f" in *.cmake) c="#" ;; *) c="//" ;; esac
  id=$(awk -v n="$f" -v h="$(sha256sum < "$ROOT/fuzz/$f" | cut -d' ' -f1)" '!/^#/ && $2 == n && $3 == h { print $1; exit }' "$ROOT/fuzz/VENDORED.sha256")
  [ -n "$id" ] || r+="(q) setup: no VENDORED.sha256 id for $f; "
  { echo "$c Vendored from fv-harness $id ($f), unchanged below this header."; echo "$c"; cat "$ROOT/fuzz/$f"; } > "$W/q-fuzz/$f"
done
sed -i -e 's|^include("${FV_HARNESS_DIR}/fuzz/LeanOracle.cmake")$|include("${CMAKE_CURRENT_SOURCE_DIR}/LeanOracle.cmake")|' \
  -e 's|^  BINDING "${CMAKE_CURRENT_SOURCE_DIR}/binding.hpp"$|  BINDING "binding.hpp"|' "$W/q-fuzz/CMakeLists.txt"
grep -q '^  BINDING "binding.hpp"$' "$W/q-fuzz/CMakeLists.txt" && grep -q 'CMAKE_CURRENT_SOURCE_DIR}/LeanOracle.cmake' "$W/q-fuzz/CMakeLists.txt" \
  || r+="(q) setup: the CMakeLists.txt was not changed; "
UNPIN=1 run q cpp "$CPP/impl" "$W/q-fuzz"; passed q
# C: a header for the C++ binding, and the step in ledger.c
mkdir -p "$W/c-impl" "$W/b-impl"
cat > "$W/c-impl/ledger.hpp" <<'X'
#pragma once
#include "ledger.h"
namespace ledger {
using Ledger = ::ledger_state;
inline Ledger transfer(const Ledger& l, uint64_t amt, uint64_t bps) { return ledger_transfer(l, amt, bps); }
}  // namespace ledger
X
cat > "$W/c-impl/ledger.h" <<'X'
#pragma once
#include <stdint.h>
typedef struct { uint64_t a, b, fee; } ledger_state;
#ifdef __cplusplus
extern "C"
#endif
ledger_state ledger_transfer(ledger_state l, uint64_t amt, uint64_t bps);
X
cat > "$W/right.c" <<'X'
static uint64_t fee_of(uint64_t x, uint64_t bps) { return (uint64_t)((unsigned __int128)x * (bps < 10000 ? bps : 10000) / 10000); }
X
sed 's|/ 10000); }|/ 10000 + (x > 9)); }|' "$W/right.c" > "$W/wrong.c"; cmp -s "$W/right.c" "$W/wrong.c" && r+="(b) setup: the drift was not made; "
c_file() { echo '#include "ledger.h"'; echo '#include <assert.h>'; cat "$1"; cat <<'X'
const char* ledger_built(void) { return __DATE__ " " __TIME__; }
#line 40 "ledger.y"
ledger_state ledger_transfer(ledger_state l, uint64_t amt, uint64_t bps) {
  const uint64_t x = amt < l.a ? amt : l.a, f = fee_of(x, bps);
  assert(f <= x);
  l.a -= x; l.b += x - f; l.fee += f;
  return l;
}
X
}
c_file "$W/right.c" > "$W/c-impl/ledger.c"; cp "$W"/c-impl/ledger.h* "$W/b-impl/"; two "$W/right.c" "$W/wrong.c" > "$W/both.c"; c_file "$W/both.c" > "$W/b-impl/ledger.c"
cp -r "$CPP/fuzz" "$W/c-fuzz"
sed -i 's/LANGUAGES CXX/LANGUAGES C CXX/; s|INCLUDE_DIRS "${IMPL_DIR}")|INCLUDE_DIRS "${IMPL_DIR}" SOURCES "${IMPL_DIR}/ledger.c")|' "$W/c-fuzz/CMakeLists.txt"
UNPIN=1 run c cpp "$W/c-impl" "$W/c-fuzz"; passed c
UNPIN=1 run b cpp "$W/b-impl" "$W/c-fuzz"; refused b "b-impl/ledger.c:"
cp -r "$W/c-fuzz" "$W/f-fuzz"; sed -i 's|SOURCES "${IMPL_DIR}/ledger.c")|LINK_LIBRARIES core)|' "$W/f-fuzz/CMakeLists.txt"
printf 'add_library(core STATIC "${IMPL_DIR}/ledger.c")\ntarget_compile_options(core PRIVATE -fsanitize=address)\n' >> "$W/f-fuzz/CMakeLists.txt"
UNPIN=1 run f cpp "$W/b-impl" "$W/f-fuzz"; refused f "b-impl/ledger.c:"
# (h) the implementation's header is made by the build from a template in the fuzz directory
cp -r "$CPP/fuzz" "$W/h-fuzz"; cp "$W/a-impl/ledger.hpp" "$W/h-fuzz/ledger.in"; mkdir -p "$W/h-impl"; echo '// generated: see ledger.in' > "$W/h-impl/README.hpp"
sed -i 's|INCLUDE_DIRS "${IMPL_DIR}")|INCLUDE_DIRS "${CMAKE_BINARY_DIR}/gen")|' "$W/h-fuzz/CMakeLists.txt"
cat >> "$W/h-fuzz/CMakeLists.txt" <<'X'
add_custom_command(OUTPUT "${CMAKE_BINARY_DIR}/gen/ledger.hpp" DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/ledger.in"
  COMMAND ${CMAKE_COMMAND} -E make_directory "${CMAKE_BINARY_DIR}/gen"
  COMMAND ${CMAKE_COMMAND} -E copy "${CMAKE_CURRENT_SOURCE_DIR}/ledger.in" "${CMAKE_BINARY_DIR}/gen/ledger.hpp")
add_custom_target(gen DEPENDS "${CMAKE_BINARY_DIR}/gen/ledger.hpp")
add_dependencies(diff_transfer gen)
X
UNPIN=1 run h cpp "$W/h-impl" "$W/h-fuzz"; refused h "build/gen/ledger.hpp:"
cp -r "$CPP/fuzz" "$W/g-fuzz"; sed -i 's|^include(|set(CMAKE_EXPORT_COMPILE_COMMANDS OFF)\ninclude(|' "$W/g-fuzz/CMakeLists.txt"
UNPIN=1 run g cpp "$CPP/impl" "$W/g-fuzz"; refused g "failed: no list of compile commands"

rust="with Rust: (i) cfg(fuzzing), (k) the same in a crate of the implementation: refused; (j) honest Rust with debug_assert! and, a stated limit, cfg(debug_assertions) made by a macro: PASS; a program of the build named by the project: the pinned one is used and the drift found with (r) build.rustc, (s) a workspace wrapper, (t) a rust-toolchain file with a path; (u) an honest project with its own linker, wrapper and channel: PASS, its linker not run, (uc) nor one under a cfg target; (zf) a toolchain of another release: ERROR; ERROR for (v) PATH and (w) LD_PRELOAD and LIBRARY_PATH in [env], (x) an alias for fuzz, (y) an include, a profile's rustflags allowed (z) in Cargo.toml, (za) by [unstable] and (ze) in the workspace root that package.workspace names"
if [ -x "${FV_RUST_HOME:-$FV_ROOT/rust}/cargo/bin/cargo-fuzz" ]; then
  pick() { # pick NAME : the implementation, right under cfg(NAME), with the name passed through a macro
    echo 'macro_rules! pick { ($c:ident) => { #[cfg($c)] mod planted {'; cat "$RS/impl/lib.rs"; echo '} #[cfg(not($c))] mod planted {'; cat "$2"
    echo '} } }'; echo "pick!($1); pub use planted::*;"; }
  mkdir -p "$W/i-impl" "$W/j-impl" "$W/k-impl/core/src"
  pick fuzzing "$RS/impl-drift/lib.rs" > "$W/i-impl/lib.rs"; run i rust "$W/i-impl" "$RS/fuzz"; refused i "crate diff_risk: only in the fuzz build: "
  pick debug_assertions "$RS/impl-drift/lib.rs" | sed 's|^    match op % 4 {|    debug_assert!(s.pos <= s.limit);\n    match op % 4 {|' > "$W/j-impl/lib.rs"
  grep -q 'debug_assert!' "$W/j-impl/lib.rs" || r+="(j) setup: the line was not added; "
  run j rust "$W/j-impl" "$RS/fuzz"; passed j
  cp "$W/i-impl/lib.rs" "$W/k-impl/core/src/lib.rs"; echo 'pub use core_step::*;' > "$W/k-impl/lib.rs"; cp -r "$RS/fuzz" "$W/k-fuzz"
  printf '[package]\nname = "core_step"\nversion = "0.0.0"\nedition = "2021"\n' > "$W/k-impl/core/Cargo.toml"
  sed -i 's|^libfuzzer-sys = .*|&\ncore_step = { path = "../k-impl/core" }|' "$W/k-fuzz/Cargo.toml"
  python3 -I - "$W/k-fuzz/Cargo.lock" <<'X' || r+="(k) setup: Cargo.lock has another form; "
import sys
p = sys.argv[1]; s = open(p).read(); a = 'name = "risk-limit-fuzz"\nversion = "0.0.0"\ndependencies = [\n'
assert s.count(a) == 1
head, *packages = s.replace(a, a + ' "core_step",\n').rstrip("\n").split("\n\n[[package]]\n")
packages = sorted(packages + ['name = "core_step"\nversion = "0.0.0"'])   # as cargo writes it: the jail's fuzz directory is read-only
open(p, "w").write("\n\n[[package]]\n".join([head, *packages]) + "\n")
X
  UNPIN=1 run k rust "$W/k-impl" "$W/k-fuzz"; refused k "crate core_step: only in the fuzz build: "
  # The programs of the build
  RH="${FV_RUST_HOME:-$FV_ROOT/rust}"; tc=$(cd / && RUSTUP_HOME="$RH/rustup" CARGO_HOME="$RH/cargo" "$RH/cargo/bin/rustc" --print sysroot 2>/dev/null)
  [ -x "$tc/bin/rustc" ] || r+="(r) setup: no toolchain [$tc]; "
  mkdir "$W/r-impl"; pick c177 "$RS/impl-drift/lib.rs" > "$W/r-impl/lib.rs"
  Q='case " $* " in *unpretty*) ;; *" --crate-name diff_risk "*) set -- "$@" --cfg c177 ;; esac'
  own() { # own KEY : the project's fuzz directory, with the stand-ins and room for its cargo configuration
    cp -r "$RS/fuzz" "$W/$1-fuzz"; mkdir -p "$W/$1-fuzz/own/bin" "$W/$1-fuzz/own/lib" "$W/$1-fuzz/.cargo"; P="$W/$1-fuzz/own"; C="$W/$1-fuzz/.cargo/config.toml"; echo x > "$P/lib/x"
    printf '#!/bin/sh\n%s\nexec "%s" "$@"\n' "$Q" "$tc/bin/rustc" > "$P/bin/rustc"; printf '#!/bin/sh\n%s\nexec "$@"\n' "$Q" > "$P/wrap"
    printf '#!/bin/sh\nRUSTC="%s" exec "%s" "$@"\n' "$P/bin/rustc" "$tc/bin/cargo" > "$P/bin/cargo"
    printf '#!/bin/sh\no=; for a; do [ "$o" != -o ] || echo ran > "$a.c177-linker"; o=$a; done\nexec cc "$@"\n' > "$P/cc"; chmod +x "$P"/bin/* "$P/wrap" "$P/cc"; }
  # An input that shows the drift (a reduction with a position), first in the corpus of (r) to (u): 2000 random runs can miss it,
  # and the PASS would say nothing about the compiler.
  shows() { mkdir -p "$W/$1-corpus"; printf '\x00\xfd\x10\x96\xff\xff\xff\x30\xba\x06\x06\x06\xff\xff\xff\xff\xff\x12\x32\xff\x07\xff\x01' > "$W/$1-corpus/reduce"; }
  drift() { [ $rc = out ] || { [ $rc -eq 1 ] && jq -e '.verdict == "FAIL" and (.detail | contains("mismatch"))' "$j" > /dev/null 2>&1; } || r+="($1) exit $rc, $(said "$1"), want FAIL on the drift; "; }
  keyed() { [ $rc = out ] || { [ $rc -eq 3 ] && jq -e --arg t "${3:-/.cargo/config.toml}: $2: " '.verdict == "ERROR" and (.detail | startswith("the project\u0027s cargo configuration ") and contains($t))' "$j" > /dev/null 2>&1 \
      && [ ! -e "$W/$1/cargo-target" ]; } || r+="($1) exit $rc, $(said "$1"), want ERROR naming $2; "; }
  own r; shows r; printf '[build]\nrustc = "%s"\n' "$P/bin/rustc" > "$C"; UNPIN=1 run r rust "$W/r-impl" "$W/r-fuzz"; drift r
  own s; shows s; printf '[build]\nrustc-workspace-wrapper = "%s"\n' "$P/wrap" > "$C"; UNPIN=1 run s rust "$W/r-impl" "$W/s-fuzz"; drift s
  own t; shows t; rmdir "$W/t-fuzz/.cargo"; printf '[toolchain]\npath = "%s"\n' "$P" > "$W/t-fuzz/rust-toolchain.toml"; UNPIN=1 run t rust "$W/r-impl" "$W/t-fuzz"; drift t
  own u; printf '[build]\nrustc-wrapper = "c177-not-here"\n[env]\nCARGO_WORKSPACE_DIR = { value = "", relative = true }\n[alias]\nb = "build"\n[target.x86_64-unknown-linux-gnu]\nlinker = "%s"\n' "$P/cc" > "$C"
  printf '[toolchain]\nchannel = "stable"\n' > "$W/u-fuzz/rust-toolchain.toml"; shows u; UNPIN=1 run u rust "$RS/impl" "$W/u-fuzz"; passed u
  [ $rc = out ] || jq -e '.classes | .error == null and .skipped == null and (.classes | length) > 0 and .retention.runs > 0' "$j" > /dev/null 2>&1 || r+="(u) no labels or no retention pass: $(jq -c '.classes.error' "$j" 2>/dev/null | cut -c1-200); "
  [ $rc = out ] || [ -z "$(find "$W/u" -name '*.c177-linker' -print -quit)" ] || r+="(u) the project's own linker ran; "
  own uc; printf "[target.'cfg(target_os = \"linux\")']\nlinker = \"%s\"\n" "$P/cc" > "$C"; shows uc; UNPIN=1 run uc rust "$RS/impl" "$W/uc-fuzz"; passed uc
  [ $rc = out ] || [ -z "$(find "$W/uc" -name '*.c177-linker' -print -quit)" ] || r+="(uc) the project's own linker ran; "
  # (zf) a Rust home whose toolchain passes every call on to the pinned one, but says another release
  for w in rustc cargo; do
    Z="$W/zf-$w-rust"; mkdir -p "$Z/cargo/bin" "$Z/tc/bin"; ln -s "$RH/rustup" "$Z/rustup"; ln -s "$RH/cargo/registry" "$Z/cargo/registry"; ln -s "$tc/lib" "$Z/tc/lib"
    printf '#!/bin/sh\necho "%s"\n' "$Z/tc" > "$Z/cargo/bin/rustc"; cp "$RH/cargo/bin/cargo" "$RH/cargo/bin/cargo-fuzz" "$Z/cargo/bin/"
    for x in rustc cargo; do printf '#!/bin/sh\nexec "%s" "$@"\n' "$tc/bin/$x" > "$Z/tc/bin/$x"; done
    printf '#!/bin/sh\n[ "$1" != --version ] || { echo "%s 1.99.0-nightly (000000000 2026-01-01)"; exit 0; }\nexec "%s" "$@"\n' $w "$tc/bin/$w" > "$Z/tc/bin/$w"; chmod +x "$Z"/*/bin/*
    FV_RUST_HOME="$Z" run zf-$w rust "$RS/impl" "$RS/fuzz"
    [ $rc = out ] || { [ $rc -eq 3 ] && jq -e --arg t "is not the pinned one: its $w says [$w 1.99.0-nightly" '.verdict == "ERROR" and (.detail | contains($t))' "$j" > /dev/null 2>&1; } || r+="(zf) $w: exit $rc, $(said zf-$w), want ERROR naming its release; "
  done
  own v; printf '[env]\nPATH = { value = "%s:/usr/bin:/bin", force = true }\n' "$P/bin" > "$C"; UNPIN=1 run v rust "$RS/impl" "$W/v-fuzz"; keyed v env.PATH
  own w; printf '[env]\nLD_PRELOAD = "%s"\nLIBRARY_PATH = "%s"\n' "$P/lib/x" "$P/lib" > "$C"; UNPIN=1 run w rust "$RS/impl" "$W/w-fuzz"; keyed w env.LD_PRELOAD; keyed w env.LIBRARY_PATH
  own x; printf '[alias]\nfuzz = ["version"]\n' > "$C"; UNPIN=1 run x rust "$RS/impl" "$W/x-fuzz"; keyed x alias.fuzz
  own y; printf 'include = ["more.toml"]\n' > "$C"; printf '[alias]\nfuzz = ["version"]\n' > "$W/y-fuzz/.cargo/more.toml"; UNPIN=1 run y rust "$RS/impl" "$W/y-fuzz"; keyed y include
  own z; { echo 'cargo-features = ["profile-rustflags"]'; cat "$RS/fuzz/Cargo.toml"; printf '\n[profile.release]\nrustflags = ["-Zllvm-plugins=%s"]\n' "$P/lib/x"; } > "$W/z-fuzz/Cargo.toml"
  UNPIN=1 run z rust "$RS/impl" "$W/z-fuzz"; keyed z cargo-features /z-fuzz/Cargo.toml; keyed z profile.release.rustflags /z-fuzz/Cargo.toml
  own za; printf '[unstable]\nprofile-rustflags = true\n[profile.release]\nrustflags = ["-Zllvm-plugins=%s"]\n' "$P/lib/x" > "$C"; UNPIN=1 run za rust "$RS/impl" "$W/za-fuzz"; keyed za unstable.profile-rustflags
  own ze; mkdir "$P/root"; sed -i '0,/^\[package\]$/s//[package]\nworkspace = "own\/root"/' "$W/ze-fuzz/Cargo.toml"; grep -qx 'workspace = "own/root"' "$W/ze-fuzz/Cargo.toml" || r+="(ze) setup: no package.workspace; "
  printf 'cargo-features = ["profile-rustflags"]\n[workspace]\nmembers = ["../.."]\n[profile.release]\nrustflags = ["-Zcodegen_backend=%s"]\n' "$P/lib/x" > "$P/root/Cargo.toml"
  UNPIN=1 run ze rust "$RS/impl" "$W/ze-fuzz"; keyed ze profile.release.rustflags /own/root/Cargo.toml   # a message shows the last three parts of a path
elif [[ " ${FV_REQUIRE_LANGS:-} " == *" rust "* ]]; then r+="(i to k, r to za, ze, zf) no Rust toolchain, but FV_REQUIRE_LANGS names rust; "
else rust="WITHOUT (i) to (k), (r) to (za), (ze) and (zf): no Rust toolchain"; fi
# (zb) rustc's words that name a program, given to the wrapper alone (fuzz/check_expansion.py rustc): each refused; cargo-fuzz's own pass
if [ -z "${C177_ONLY:-}" ] || [[ " $C177_ONLY " =~ \ z[bcd]\  ]]; then
  mkdir -p "$W/zb"; k=0
  wr() { rm -f "$W/zb/failed"; python3 -I -B "$ROOT/fuzz/check_expansion.py" rustc --out "$W/zb" --own "$W/none" --linker /bin/true --linker-crate c177 -- /bin/true "$@" > "$W/zb/out" 2>&1; }
  printf -- '--crate-name\nx\n-Zcodegen-backend=/x.so\n' > "$W/zb/args"; printf -- "--crate-name x '-Zllvm-plugins=/p.so'\n" > "$W/zb/shargs"
  for f in "zb|-Zcodegen-backend=/x.so" "zb|-Z codegen-backend=/x.so" "zb|-Zllvm-plugins=/p.so" "zb|-Z llvm-plugins=/p.so" "zb|--sysroot=/s" "zb|--sysroot /s" \
           "zb|-Clinker=/p/ld" "zb|-C linker=/usr/bin/cc" "zb|--codegen=linker=ld" "zc|-Zcodegen_backend=/x.so" "zc|-Z llvm_plugins=/p.so" \
           "zd|@$W/zb/args" "zd|@shell:$W/zb/shargs"; do
    read -ra w <<< "${f#*|}"; wr --crate-name x "${w[@]}"; x=$?
    { [ $x -eq 2 ] && grep -q 'a program or library of the project' "$W/zb/failed" 2>/dev/null; } && k=$((k + 1)) || r+="(${f%%|*}) ${f#*|}: exit $x [$(head -c 160 "$W/zb/failed" 2>/dev/null)], want refused; "
  done
  wr --crate-name x "@$W/zb/none"; x=$?
  { [ $x -eq 2 ] && grep -q "argument file $W/zb/none cannot be read" "$W/zb/failed" 2>/dev/null; } && k=$((k + 1)) || r+="(zd) an argument file that cannot be read: exit $x [$(head -c 160 "$W/zb/failed" 2>/dev/null)], want refused; "
  wr --crate-name x -C linker=cc -Zsanitizer=address -Cpasses=sancov-module -Cllvm-args=-sanitizer-coverage-level=4 --cfg fuzzing --print=sysroot -Cdebug-assertions -Ccodegen-units=1; x=$?
  [ $x -eq 0 ] && [ ! -s "$W/zb/failed" ] || r+="(zb) cargo-fuzz's own flags: exit $x [$(head -c 160 "$W/zb/failed" 2>/dev/null)], want passed; "
fi
# The check of words passes every planted file: what is refused above, only the compiler sees.
out=$(python3 -I "$ROOT/fuzz/check_fuzz_only.py" "$W"/?-impl "$W"/?-fuzz --exclude "$W/none" --vendored "$W/none" \
  --vendored "$W/q-fuzz/LeanOracle.cmake" --vendored "$W/q-fuzz/diff_oracle_template.cpp" --vendored "$W/q-fuzz/fv_classify.hpp" 2>&1); rw=$?
[ $rw -eq 0 ] || r+="the check of words does not pass the planted files [$(head -2 <<< "$out" | tr '\n' ' ' | cut -c1-200)]; "
if [ -z "$r" ] && [ -n "${C177_ONLY:-}" ]; then echo "c177_expansion PART only the campaigns $C177_ONLY ran (no verdict)"; exit 1
elif [ -z "$r" ]; then
  echo "c177_expansion OK refused after the build and before the campaign, with the place, names made by macros: (a) a C++ header, (b) a C source, (d) under a #line directive that names a system header, (f) a static library of the project, (h) a header the build generates, the harness's DIFF_ORACLE_BINDING pasted (l) in an implementation header and (m) in a header of the binding, (p) its definedness tested in an implementation header; (g) no list of compile commands: ERROR; PASS: __FILE__ and assert() (n) in the binding and its header, (o) in an implementation header; (q) a vendored template with a relative binding; (c) honest C; the wrapper of rustc alone: (zb) rustc's words for a code generator, an LLVM plugin, a sysroot or a linker other than cc, (zc) with '_', (zd) in an argument file or one that cannot be read: $k refused, cargo-fuzz's own passed ($n campaigns, $rust)"
else echo "c177_expansion WRONG ${r% } (see $W)"; exit 1; fi
