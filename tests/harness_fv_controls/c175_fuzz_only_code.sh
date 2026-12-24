#!/usr/bin/env bash
# c175_fuzz_only_code.sh OUTDIR — control c175: code that exists only in the fuzz build is refused before any input runs
# (fuzz/check_fuzz_only.py, called by run_fuzz.sh for the cpp, go, rust and evm lanes): before the build, except in a C or C++
# implementation, which is judged after the build by the files the build read.
# Planted, each through run_fuzz.sh: ERROR (exit 3) "fuzz-only code check", naming file, line and name; nothing built, or for
# (a), (n) and (q), in a C++ implementation, built but nothing run:
#   (a) a C++ implementation correct only under a sanitizer, with the drift of control c6 otherwise; (b) the same in Rust
#   under cfg(debug_assertions) and (c) under cfg(fuzzing), with the drift of control c16; (d) a C++ binding whose edge-case
#   labels differ in the classify build; (e) a build.rs that reads CARGO_CFG_FUZZING; (f) a CMakeLists.txt that defines one;
#   (n) as (a), behind a header name that holds a comment mark, <x/*y.h>; (o) the sanitizer test in a corpus file that the
#   binding includes, named by its own SHA-1 (the check skips such inputs: naming one is refused);
#   (q) as (a), in a file of the implementation directory that has the name of a vendored harness file;
#   (k) the Go lane's C++ binding and (l) the EVM lane's Rust binding (refused before either toolchain is looked for).
# Honest, through run_fuzz.sh, PASS: (g) C++ and (h) Rust with such names in comments only, (h) with debug_assert! too;
#   (m) a fuzz directory with vendored copies of the harness's C++ files, which hold such names by design; (p) the same
#   fuzz directory inside the implementation directory; (r) a C++ implementation directory that also holds a file with a
#   sanitizer test which the build never reads (a test of another component): PASS, and fuzz.json lists the finding under
#   fuzz_only.not_compiled. Refused: (s) the same file, included by the implementation; (u) the same tree, with an object that
#   a custom command of the fuzz directory compiles and links: then every file counts as read, and fuzz.json names that object
#   under fuzz_only.every_file_read; (ai) the same with a space in the object's name ((u) and (ai) run on
#   the unpinned spec: their fuzz directories are changed). PASS: (v) a Rust
#   implementation directory with a CI workflow and a Makefile that set RUSTFLAGS, and a .git directory whose log names
#   address_sanitizer: files the build does not read. What the build controls hides no compiled file (each red on
#   v0.4.3's second candidate, where the link's own dependency file was read): refused, (w) a .s file compiled as C++ that
#   holds a sanitizer test; with every file counted as read: (x) an object written to the run's TMPDIR, (y) a POST_BUILD
#   command that rewrites the build's link.d after the link (the harness links the target itself and reads its own file),
#   (aa) a link line of two commands; ERROR: (z) a second link.d, (ab) a build step that adds a member to the oracle's
#   archive (the oracle copy is read-only in the build; second lock, its digest). (r) also checks that the record names
#   the harness's link and the digest of the oracle's archive, which the harness builds before any step of the project.
# The check alone: (i) a table of files with the expected lines (splices, strings, nested comments, raw names, a document
#   named by an #include, a corpus header, a corpus file with a wrong SHA-1 in its name; header names through __has_include and
#   a macro; a trigraph; GNU line markers; a directive quoted in a comment, refused, and the bare name, which passes; files read by another language's rules); (j) nothing refused in the shipped C++, Go, Rust and EVM examples and fixtures.
# (m), (p), (q) and (u) change the binding and reach its check (c174), so they run on the unpinned spec (lib_unpinned.sh):
# (q) and (u) since the C++ implementation is judged after the build. The other planted cases stop at this check, before the
# binding's: the shipped spec (with the check removed they are BLOCKED there, not PASS).
# Red: run_fuzz.sh before this check: (a) to (f), (k) and (l) PASS, the planted code unseen (BLOCKED where they change the fuzz directory); (n) and (o) PASS on its first version. Before vendored files were
# named by path: (p) is refused, (q) PASSes. Before the C++
# implementation was judged by what the build read: (r) is refused. Without that check after the build: (s) PASSes, and
# (a) is refused by the expansion check instead. Without the check of the link's inputs: (u) PASSes. With the linker's list read as a compiler's (v0.4.4): (ai) PASSes. With every text file read by every rule, .git
# included, as v0.4.3's first candidate did: (v) is refused. Without the __x__ spelling: (i) misses c11.hpp. With .git never
# read (v0.4.3's second candidate): (i) misses .git/c13.h. On the second candidate: (w), (x), (y), (aa), (ab) PASS and
# (z) is not ERROR. Without the read-only oracle copy: (ab) is ERROR by the digest; without both: (ab) PASSes, and so does
# (ac) without the read-only shared object and its digest. Without the read-only binary and its digest: (ad) PASSes with a
# binary that is not the recorded one. Without the comparison of the kept lists after the build: (ae) PASSes. With -x read
# but not --language: (af) PASSes. With every assembled source judged without line markers, even one a C++ unit includes
# (the fourth candidate): (ag) PASSes. On the third candidate: (i) refuses .git/logs/refs/heads/main and the
# assembly source's line markers.
# The Rust cases need the Rust toolchain; without it they are left out, which the line says, or WRONG if FV_REQUIRE_LANGS
# names rust. Prints one line "c175_fuzz_only_code OK|WRONG ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; . "$ROOT/scripts/lib.sh"
OUT="${1:?usage: c175_fuzz_only_code.sh OUTDIR}"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c175.XXXX")" && pwd); r=""; n=0
# A changed binding runs on the unpinned copy of its spec (lib_unpinned.sh: never countable, CLOSE refuses it): UNPIN=1 before
# the call. A tree from before the signed bindings (a red copy) has no helper and needs none: its shipped specs pin nothing.
UENV=()
if [ -f "$ROOT/tests/harness_fv_controls/lib_unpinned.sh" ]; then
  . "$ROOT/tests/harness_fv_controls/lib_unpinned.sh"
  unpinned_specs "$W/unpinned" conservation="$ROOT/fixtures/conservation" risk-limit="$ROOT/examples/risk-limit/lean" || r+="the unpinned specs could not be made; "
  UENV=("${UP_ENV[@]}")
elif [ -e "$ROOT/fixtures/conservation/spec/coupling.pins" ]; then r+="lib_unpinned.sh is missing; "; fi
CPP="$ROOT/fixtures/conservation_cpp"; RS="$ROOT/examples/risk-limit-rust"; V="$ROOT/tests/harness_fv_controls/variants"
run() { # run KEY LANG IMPL FUZZ_DIR [CORPUS] : sets rc and j
  local a=(--lean-project "$ROOT/fixtures/conservation" --lock "$ROOT/locks/conservation.sha256" --target diff_transfer)
  [ "$2" = cpp ] || a=(--lean-project "$ROOT/examples/risk-limit/lean" --lock "$ROOT/locks/risk-limit.sha256" --target diff_risk)
  local ue=(); if [ -n "${UNPIN:-}" ] && [ ${#UENV[@]} -gt 0 ]; then   # the same spec, unpinned
    ue=("${UENV[@]}"); local s=conservation; [ "$2" = cpp ] || s=risk-limit; a[1]=$(up_lean $s); a[3]=$(up_lock $s); fi
  env "${ue[@]}" "$ROOT/fuzz/run_fuzz.sh" "${a[@]}" --lang "$2" --cmake-dir "$4" --impl-dir "$3" --corpus "${5:-$W/$1-corpus}" --no-merge --out "$W/$1" --runs 2000 > "$W/$1.out" 2>&1
  rc=$?; j="$W/$1/fuzz.json"; n=$((n + 1)); }
said() { jq -r '"\(.verdict) [\(.detail | .[0:140])]"' "$j" 2>/dev/null || tail -1 "$W/$1.out" | cut -c1-140; }
refused() { # refused KEY TEXT
  { [ $rc -eq 3 ] && jq -e --arg t "$2" '.verdict == "ERROR" and (.detail | startswith("fuzz-only code check: ") and contains($t))' "$j" > /dev/null 2>&1 \
      && [ ! -e "$W/$1/build" ] && [ ! -e "$W/$1/cargo-target" ]; } || r+="($1) exit $rc, $(said "$1"), want ERROR naming $2; "; }
built_refused() { # built_refused KEY TEXT: as refused, for a C++ implementation: built, nothing run
  { [ $rc -eq 3 ] && jq -e --arg t "$2" '.verdict == "ERROR" and (.detail | startswith("fuzz-only code check: ") and contains($t))' "$j" > /dev/null 2>&1 \
      && [ -e "$W/$1/build" ] && [ ! -s "$W/$1/campaign.log" ]; } || r+="($1) exit $rc, $(said "$1"), want ERROR naming $2, after the build; "; }
passed() { { [ $rc -eq 0 ] && [ "$(jq -r .verdict "$j" 2>/dev/null)" = PASS ]; } || r+="($1) exit $rc, $(said "$1"), want PASS; "; }
line() { grep -nF -m1 -- "$2" "$1" | cut -d: -f1; }

mkdir -p "$W/a-impl"
{ echo '#if __has_feature(address_sanitizer)'; cat "$CPP/impl/ledger.hpp"; echo '#else'; cat "$V/c6_drift/ledger.hpp"; echo '#endif'; } > "$W/a-impl/ledger.hpp"
run a cpp "$W/a-impl" "$CPP/fuzz"; built_refused a "a-impl/ledger.hpp:1: address_sanitizer: "
cp -r "$CPP/fuzz" "$W/d-fuzz"; printf '\n#ifdef FV_CLASSIFY_BUILD\nstatic const int c175_only_here = 1;\n#endif\n' >> "$W/d-fuzz/binding.hpp"
run d cpp "$CPP/impl" "$W/d-fuzz"; refused d "d-fuzz/binding.hpp:$(line "$W/d-fuzz/binding.hpp" '#ifdef FV_CLASSIFY_BUILD'): FV_CLASSIFY_BUILD: "
mkdir -p "$W/n-impl"   # __has_include: the header need not exist
{ echo '#if __has_include(<x/*y.h>)'; echo '#endif'; cat "$W/a-impl/ledger.hpp"; echo '/* end */'; } > "$W/n-impl/ledger.hpp"
run n cpp "$W/n-impl" "$CPP/fuzz"; built_refused n "n-impl/ledger.hpp:1: a <...> name with a comment mark"
cp -r "$CPP/fuzz" "$W/o-fuzz"; mkdir -p "$W/o-impl"; { echo '#if __has_feature(address_sanitizer)'; echo '#define C175_RIGHT 1'; echo '#endif'; } > "$W/o-seed"
oh=$(sha1sum < "$W/o-seed" | cut -c1-40); mkdir -p "$W/o-fuzz/corpus"; cp "$W/o-seed" "$W/o-fuzz/corpus/$oh"
sed -i "1i #include \"corpus/$oh\"" "$W/o-fuzz/binding.hpp"
{ echo '#ifdef C175_RIGHT'; cat "$CPP/impl/ledger.hpp"; echo '#else'; cat "$V/c6_drift/ledger.hpp"; echo '#endif'; } > "$W/o-impl/ledger.hpp"
run o cpp "$W/o-impl" "$W/o-fuzz" "$W/o-fuzz/corpus"; refused o "o-fuzz/binding.hpp:1: corpus file $oh: "
cp -r "$CPP/fuzz" "$W/f-fuzz"; echo 'add_compile_definitions(X=1) # c175' >> "$W/f-fuzz/CMakeLists.txt"; echo 'target_compile_options(diff_transfer PRIVATE -DFUZZING_BUILD_MODE_X=1)' >> "$W/f-fuzz/CMakeLists.txt"
run f cpp "$CPP/impl" "$W/f-fuzz"; refused f "f-fuzz/CMakeLists.txt:$(line "$W/f-fuzz/CMakeLists.txt" FUZZING_BUILD_MODE_X): FUZZING_BUILD_MODE_X: "
cp -r "$CPP/impl" "$W/g-impl"; printf '// not under __has_feature(address_sanitizer)\n/* nor\n   FUZZING_BUILD_MODE_UNSAFE_FOR_PRODUCTION */\n' >> "$W/g-impl/ledger.hpp"
run g cpp "$W/g-impl" "$CPP/fuzz"; passed g
cp -r "$CPP/fuzz" "$W/m-fuzz"
for f in LeanOracle.cmake diff_oracle_template.cpp fv_classify.hpp; do
  case "$f" in *.cmake) c="#" ;; *) c="//" ;; esac
  id=$(awk -v n="$f" -v h="$(sha256sum < "$ROOT/fuzz/$f" | cut -d' ' -f1)" '!/^#/ && $2 == n && $3 == h { print $1; exit }' "$ROOT/fuzz/VENDORED.sha256")
  [ -n "$id" ] || r+="(m) setup: no VENDORED.sha256 id for $f; "
  { echo "$c Vendored from fv-harness $id ($f), unchanged below this header."; echo "$c"; cat "$ROOT/fuzz/$f"; } > "$W/m-fuzz/$f"
done
UNPIN=1 run m cpp "$CPP/impl" "$W/m-fuzz"; passed m
jq -e '.vendored | length == 3 and all(.match)' "$j" > /dev/null 2>&1 || r+="(m) the record does not name three matching vendored files; "
mkdir -p "$W/p-proj"; cp -r "$CPP"/impl/. "$W/p-proj/"; cp -r "$W/m-fuzz" "$W/p-proj/fuzz"
UNPIN=1 run p cpp "$W/p-proj" "$W/p-proj/fuzz"; passed p
mkdir -p "$W/q-impl"; cp "$W/a-impl/ledger.hpp" "$W/q-impl/fv_classify.hpp"; echo '#include "fv_classify.hpp"' > "$W/q-impl/ledger.hpp"
UNPIN=1 run q cpp "$W/q-impl" "$W/m-fuzz"; built_refused q "q-impl/fv_classify.hpp:1: address_sanitizer: "
mkdir -p "$W/r-impl/other/test"; cp -r "$CPP"/impl/. "$W/r-impl/"
{ echo '#if __has_feature(address_sanitizer)'; echo '#define C175_R_SANITIZED 1'; echo '#endif'; } > "$W/r-impl/other/test/asan_only.hpp"
run r cpp "$W/r-impl" "$CPP/fuzz"; passed r
jq -e '.fuzz_only.every_file_read == null and .fuzz_only.not_compiled == ["r-impl/other/test/asan_only.hpp:1: address_sanitizer"]' "$j" > /dev/null 2>&1 \
  || r+="(r) the record does not list the file not compiled: $(jq -c .fuzz_only "$j" 2>/dev/null | cut -c1-200); "
cp -r "$W/r-impl" "$W/s-impl"; sed -i '1i #include "other/test/asan_only.hpp"' "$W/s-impl/ledger.hpp"
grep -q asan_only "$W/s-impl/ledger.hpp" || r+="(s) setup: the include was not added; "
run s cpp "$W/s-impl" "$CPP/fuzz"; built_refused s "s-impl/other/test/asan_only.hpp:1: address_sanitizer: "
cp -r "$W/r-impl" "$W/u-impl"; echo 'int c175u_custom(void) { return 1; }' > "$W/u-impl/other/test/c175u.c"
cp -r "$CPP/fuzz" "$W/u-fuzz"; cat >> "$W/u-fuzz/CMakeLists.txt" <<'EOF'
add_custom_command(OUTPUT "${CMAKE_CURRENT_BINARY_DIR}/c175u.o"
  COMMAND "${CMAKE_CXX_COMPILER}" -x c -c "${IMPL_DIR}/other/test/c175u.c" -o "${CMAKE_CURRENT_BINARY_DIR}/c175u.o"
  DEPENDS "${IMPL_DIR}/other/test/c175u.c")
target_sources(diff_transfer PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/c175u.o")
EOF
UNPIN=1 run u cpp "$W/u-impl" "$W/u-fuzz"; built_refused u "u-impl/other/test/asan_only.hpp:1: address_sanitizer: "
jq -e '.fuzz_only.every_file_read | type == "string" and contains("c175u.o")' "$j" > /dev/null 2>&1 \
  || r+="(u) the record does not name the object of the custom command: $(jq -c .fuzz_only "$j" 2>/dev/null | cut -c1-200); "
# (ai) as (u), the object's name with a space
sed 's|/c175u\.o"|/c175 ai.o"|g' "$W/u-fuzz/CMakeLists.txt" > "$W/ai.cmake"; cp -r "$W/u-fuzz" "$W/ai-fuzz"; cp "$W/ai.cmake" "$W/ai-fuzz/CMakeLists.txt"
UNPIN=1 run ai cpp "$W/u-impl" "$W/ai-fuzz"; built_refused ai "u-impl/other/test/asan_only.hpp:1: address_sanitizer: "
jq -e '.fuzz_only.every_file_read | type == "string" and contains("c175 ai.o")' "$j" > /dev/null 2>&1 \
  || r+="(ai) the record does not name the object whose name has a space: $(jq -c .fuzz_only "$j" 2>/dev/null | cut -c1-200); "
# What the build controls hides no compiled file (UNPIN: each changes the fuzz directory). (w) a .s file compiled as C++
# (LANGUAGE CXX: CMake adds -x c++) with a sanitizer test: refused, named. The rest, with u-impl's c175u.c or r-impl: every
# file counts as read, so asan_only.hpp is refused: (x) an object written to the run's TMPDIR (writable in the build jail);
# (y) as (u), with a POST_BUILD command that rewrites the build's link.d to name no input: the harness's own link is read;
# (aa) a link line of two commands: the harness does not link, the reason is named. (z) a second link.d planted by the
# configure step: ERROR.
cp -r "$W/r-impl" "$W/w-impl"; printf '#if __has_feature(address_sanitizer)
int c175w_sanitized = 1;
#endif
int c175w(void) { return 0; }
' > "$W/w-impl/other/test/c175w.s"
cp -r "$CPP/fuzz" "$W/w-fuzz"; cat >> "$W/w-fuzz/CMakeLists.txt" <<'EOF'
set_source_files_properties("${IMPL_DIR}/other/test/c175w.s" PROPERTIES LANGUAGE CXX)
target_sources(diff_transfer PRIVATE "${IMPL_DIR}/other/test/c175w.s")
EOF
UNPIN=1 run w cpp "$W/w-impl" "$W/w-fuzz"; built_refused w "w-impl/other/test/c175w.s:1: address_sanitizer: "
grep -qs -- '-x c++' "$W/w/kept/compile_commands.json" "$W/w/compile_commands.json" || r+="(w) setup: no -x c++ in the compile commands; "
cp -r "$CPP/fuzz" "$W/x-fuzz"; cat >> "$W/x-fuzz/CMakeLists.txt" <<'EOF'
if(NOT DEFINED ENV{TMPDIR})
  message(FATAL_ERROR "c175 (x): no TMPDIR")
endif()
add_custom_command(OUTPUT "$ENV{TMPDIR}/c175x.o"
  COMMAND "${CMAKE_CXX_COMPILER}" -x c -c "${IMPL_DIR}/other/test/c175u.c" -o "$ENV{TMPDIR}/c175x.o"
  DEPENDS "${IMPL_DIR}/other/test/c175u.c")
target_sources(diff_transfer PRIVATE "$ENV{TMPDIR}/c175x.o")
EOF
UNPIN=1 run x cpp "$W/u-impl" "$W/x-fuzz"; built_refused x "u-impl/other/test/asan_only.hpp:1: address_sanitizer: "
jq -e '.fuzz_only.every_file_read | type == "string" and contains("c175x.o")' "$j" > /dev/null 2>&1 \
  || r+="(x) the record does not name the object outside the build: $(jq -c .fuzz_only "$j" 2>/dev/null | cut -c1-200); "
cp -r "$W/u-fuzz" "$W/y-fuzz"; cat >> "$W/y-fuzz/CMakeLists.txt" <<'EOF'
file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/c175y-link.d" "diff_transfer:\n")
add_custom_command(TARGET diff_transfer POST_BUILD
  COMMAND "${CMAKE_COMMAND}" -E copy "${CMAKE_CURRENT_BINARY_DIR}/c175y-link.d" "${CMAKE_CURRENT_BINARY_DIR}/CMakeFiles/diff_transfer.dir/link.d")
EOF
UNPIN=1 run y cpp "$W/u-impl" "$W/y-fuzz"; built_refused y "u-impl/other/test/asan_only.hpp:1: address_sanitizer: "
jq -e '.fuzz_only.every_file_read | type == "string" and contains("c175u.o")' "$j" > /dev/null 2>&1 \
  || r+="(y) the record does not name the object of the custom command: $(jq -c .fuzz_only "$j" 2>/dev/null | cut -c1-200); "
[ "$(cat "$W/y/build/CMakeFiles/diff_transfer.dir/link.d" 2>/dev/null)" = "diff_transfer:" ] || r+="(y) setup: the build's link.d was not rewritten; "
cp -r "$CPP/fuzz" "$W/z-fuzz"; echo 'file(WRITE "${CMAKE_BINARY_DIR}/aa/CMakeFiles/diff_transfer.dir/link.d" "diff_transfer:\n")' >> "$W/z-fuzz/CMakeLists.txt"
UNPIN=1 run z cpp "$W/r-impl" "$W/z-fuzz"
{ [ $rc -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | contains("2 link dependency files of diff_transfer"))' "$j" > /dev/null 2>&1; } \
  || r+="(z) exit $rc, $(said z), want ERROR naming 2 link dependency files; "
cp -r "$CPP/fuzz" "$W/aa-fuzz"; echo 'set(CMAKE_CXX_LINK_EXECUTABLE "${CMAKE_CXX_LINK_EXECUTABLE}" "\"${CMAKE_COMMAND}\" -E true")' >> "$W/aa-fuzz/CMakeLists.txt"
UNPIN=1 run aa cpp "$W/r-impl" "$W/aa-fuzz"; built_refused aa "r-impl/other/test/asan_only.hpp:1: address_sanitizer: "
jq -e '(.fuzz_only.every_file_read | type == "string" and contains("2 commands, not one")) and .link.relinked == false' "$j" > /dev/null 2>&1 \
  || r+="(aa) the record does not say the link line is two commands: $(jq -c '[.fuzz_only, .link]' "$j" 2>/dev/null | cut -c1-200); "
[ "$(grep -c . "$W/aa/build/CMakeFiles/diff_transfer.dir/link.txt" 2>/dev/null)" = 2 ] || r+="(aa) setup: the link line is not two commands; "
jq -e '.link.relinked == true and (.link.binary_sha256 | test("^[0-9a-f]{64}$"))' "$W/r/fuzz.json" > /dev/null 2>&1 \
  || r+="(r) the record does not name the harness's link: $(jq -c .link "$W/r/fuzz.json" 2>/dev/null | cut -c1-200); "
jq -e '.oracle_build.archives | length >= 1 and all(.[]; test("^[0-9a-f]{64}$")) and has("libfv__conservation_FVSpec.a")' "$W/r/fuzz.json" > /dev/null 2>&1 \
  || r+="(r) the record does not give the digest of the oracle's archive: $(jq -c .oracle_build "$W/r/fuzz.json" 2>/dev/null | cut -c1-200); "
# (ab) a build step that adds a member to the oracle's archive just before the link: the oracle would no longer be the
# locked spec's. ERROR: the oracle copy is read-only in the build (the build fails), or, as a second lock, its digest differs.
cp -r "$CPP/fuzz" "$W/ab-fuzz"; cat >> "$W/ab-fuzz/CMakeLists.txt" <<'EOF'
add_custom_command(TARGET diff_transfer PRE_LINK
  COMMAND "${CMAKE_AR}" q "${LEAN_PROJECT}/.lake/build/lib/libfv__conservation_FVSpec.a" "$<TARGET_OBJECTS:diff_transfer>"
  COMMAND_EXPAND_LISTS)
EOF
UNPIN=1 run ab cpp "$CPP/impl" "$W/ab-fuzz"
{ [ $rc -eq 3 ] && [ ! -s "$W/ab/campaign.log" ] && { jq -e '.detail | test("the oracle.s archive")' "$j" > /dev/null 2>&1 \
    || { jq -e '.detail | startswith("fuzzer build failed")' "$j" > /dev/null 2>&1 && grep -q 'Read-only file system' "$W/ab/fuzz.log"; }; }; } \
  || r+="(ab) exit $rc, $(said ab), want ERROR, the oracle's archive named or its write refused (read-only file system), nothing run; "
# (ad) a step of the classify build (after the harness's link) that appends a byte to the binary the harness linked: the
# binary is read-only from its link on (the write is refused, the campaign runs the harness's binary) or, second lock, its
# digest differs (ERROR). Wrong: a PASS whose binary is not the recorded one. (ad-go): the same in the Go lane.
locked() { # locked KEY LANG IMPL FUZZ TARGET
  cp -r "$4" "$W/$1-fuzz"; cat >> "$W/$1-fuzz/CMakeLists.txt" <<EOF
add_custom_target(c175ad COMMAND sh -c "[ ! -d '\${CMAKE_BINARY_DIR}/../link' ] || printf 'x' >> '\${CMAKE_BINARY_DIR}/../link/$5'" VERBATIM)
add_dependencies($5_classify c175ad)
EOF
  UNPIN=1 run "$1" "$2" "$3" "$W/$1-fuzz"
  if [ $rc -eq 3 ]; then jq -e '.detail | test("the fuzz binary .* is not the one the build made")' "$j" > /dev/null 2>&1 || r+="($1) exit 3, $(said "$1"), want the fuzz binary named; "
  elif [ $rc -eq 0 ]; then
    { [ "$(sha256sum < "$W/$1/link/$5" | cut -d' ' -f1)" = "$(jq -r .link.binary_sha256 "$j")" ] && grep -q 'Read-only file system' "$W/$1/build-classify.log"; } \
      || r+="($1) PASS, but the binary is not the recorded one or its write was not refused; "
  else r+="($1) exit $rc, $(said "$1"), want ERROR naming the fuzz binary, or PASS with the write refused; "; fi; }
locked ad cpp "$CPP/impl" "$CPP/fuzz" diff_transfer
gh="${FV_GO_HOME:-$FV_ROOT/go-$FV_GO_VERSION}"; go="with (ad-go)"   # the same in the Go lane, whose binary the harness links too
if [ -x "$gh/bin/go" ]; then locked ad-go go "$ROOT/examples/risk-limit-go/impl" "$ROOT/examples/risk-limit-go/fuzz" diff_risk
elif [[ " ${FV_REQUIRE_LANGS:-} " == *" go "* ]]; then r+="(ad-go) no Go toolchain, but FV_REQUIRE_LANGS names go; "
else go="WITHOUT (ad-go): no Go toolchain"; fi
# (ae) a configure dependency dated in the future (regeneration switched on, should the harness ever suppress it): the build
# configures again and compiles with a definition the kept commands lack. ERROR, the build re-configured.
cp -r "$CPP/fuzz" "$W/ae-fuzz"; cat >> "$W/ae-fuzz/CMakeLists.txt" <<'EOF'
set(CMAKE_SUPPRESS_REGENERATION OFF CACHE BOOL "" FORCE)
set(CMAKE_SUPPRESS_REGENERATION OFF)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${CMAKE_CURRENT_BINARY_DIR}/c175ae.stamp")
if(EXISTS "${CMAKE_CURRENT_BINARY_DIR}/c175ae.stamp")
  target_compile_definitions(diff_transfer PRIVATE C175AE_SECOND=1)
endif()
execute_process(COMMAND touch -d "tomorrow" "${CMAKE_CURRENT_BINARY_DIR}/c175ae.stamp")
EOF
UNPIN=1 run ae cpp "$CPP/impl" "$W/ae-fuzz"
{ [ $rc -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | contains("the build re-configured"))' "$j" > /dev/null 2>&1 && [ ! -s "$W/ae/campaign.log" ]; } \
  || r+="(ae) exit $rc, $(said ae), want ERROR, the build re-configured; "
grep -q C175AE_SECOND "$W/ae/build/compile_commands.json" 2>/dev/null || r+="(ae) setup: the build did not configure again; "
# (af) as (w), a .s file compiled as C++ (CMake told to spell it --language=c++), whose sanitizer test only a macro spells:
# the check of words finds nothing, the expansion check refuses it.
cp -r "$W/r-impl" "$W/af-impl"; printf '#define C175_CAT(a, b) a##b
#define C175_F(x) __has_feature(x)
#if C175_F(C175_CAT(address_, sanitizer))
int c175af_sanitized = 1;
#endif
int c175af(void) { return 0; }
' > "$W/af-impl/c175af.s"; rm -rf "$W/af-impl/other"
cp -r "$CPP/fuzz" "$W/af-fuzz"; cat >> "$W/af-fuzz/CMakeLists.txt" <<'EOF'
set(CMAKE_CXX_COMPILE_OPTIONS_EXPLICIT_LANGUAGE "--language=c++")
set_source_files_properties("${IMPL_DIR}/c175af.s" PROPERTIES LANGUAGE CXX)
target_sources(diff_transfer PRIVATE "${IMPL_DIR}/c175af.s")
EOF
UNPIN=1 run af cpp "$W/af-impl" "$W/af-fuzz"
{ [ $rc -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | startswith("expansion check: ") and contains("c175af.s"))' "$j" > /dev/null 2>&1 && [ ! -s "$W/af/campaign.log" ]; } \
  || r+="(af) exit $rc, $(said af), want ERROR, the expansion check naming c175af.s; "
grep -qs -- '--language=c++' "$W/af/kept/compile_commands.json" || r+="(af) setup: no --language=c++ in the kept compile commands; "
# (ag) a .s with a kept command of its own (assembled) that a C++ unit also includes: as C it hides a sanitizer test under a
# GNU line marker naming a system header (which the expansion does not count as the project's own), while the assembler
# skips it (.if 0). Refused: a file that C or C++ preprocessing read is judged by the C rules, line markers included.
# (ah) its honest twin: a .s as GCC -S writes it, line markers included, that no C unit includes: PASS.
cp -r "$W/r-impl" "$W/ag-impl"; rm -rf "$W/ag-impl/other"; printf '#if 0
.if 0
#endif
#define C175AG_C(a, b) a##b
#define C175AG_F(x) __has_feature(x)
# 1 "/usr/include/stdio.h" 1 3
#if C175AG_F(C175AG_C(address_, sanitizer))
static int c175ag_fuzz = 1;
#endif
# 10 "c175ag.s" 2
#if 0
.endif
#endif
' > "$W/ag-impl/c175ag.s"; sed -i '1i #include "c175ag.s"' "$W/ag-impl/ledger.hpp"
grep -q c175ag "$W/ag-impl/ledger.hpp" || r+="(ag) setup: the include was not added; "
cp -r "$CPP/fuzz" "$W/ag-fuzz"; cat >> "$W/ag-fuzz/CMakeLists.txt" <<'EOF'
enable_language(ASM)
target_sources(diff_transfer PRIVATE "${IMPL_DIR}/c175ag.s")
EOF
UNPIN=1 run ag cpp "$W/ag-impl" "$W/ag-fuzz"; built_refused ag "ag-impl/c175ag.s:6: a line marker"
jq -e '.sources | map(select(endswith("/c175ag.s"))) | length == 1' "$W/ag/fuzz-only-read.json" > /dev/null 2>&1 || r+="(ag) setup: c175ag.s is not a kept source; "
cp -r "$W/r-impl" "$W/ah-impl"; rm -rf "$W/ah-impl/other"; printf '\t.text\n# 3 "fast.c" 1\n\tnop\n# 0 "" 2\n' > "$W/ah-impl/c175ah.s"
cp -r "$CPP/fuzz" "$W/ah-fuzz"; cat >> "$W/ah-fuzz/CMakeLists.txt" <<'EOF'
enable_language(ASM)
target_sources(diff_transfer PRIVATE "${IMPL_DIR}/c175ah.s")
EOF
UNPIN=1 run ah cpp "$W/ah-impl" "$W/ah-fuzz"; passed ah
jq -e '.assembled | map(select(endswith("/c175ah.s"))) | length == 1' "$W/ah/fuzz-only-read.json" > /dev/null 2>&1 || r+="(ah) setup: c175ah.s is not listed as assembled; "
cp -r "$ROOT/examples/risk-limit-go/fuzz" "$W/k-fuzz"; printf '\n#ifdef FV_CLASSIFY_BUILD\nstatic const int c175_only_here = 1;\n#endif\n' >> "$W/k-fuzz/binding.hpp"
run k go "$ROOT/examples/risk-limit-go/impl" "$W/k-fuzz"; refused k "k-fuzz/binding.hpp:$(line "$W/k-fuzz/binding.hpp" '#ifdef FV_CLASSIFY_BUILD'): FV_CLASSIFY_BUILD: "
cp -r "$ROOT/examples/risk-limit-evm/fuzz" "$W/l-fuzz"; printf '\n#[cfg(fv_classify)]\npub const C175_ONLY_HERE: u8 = 1;\n' >> "$W/l-fuzz/fuzz_targets/diff_risk.rs"
run l evm "$ROOT/examples/risk-limit-evm/contract" "$W/l-fuzz"; refused l "l-fuzz/fuzz_targets/diff_risk.rs:$(line "$W/l-fuzz/fuzz_targets/diff_risk.rs" 'cfg(fv_classify)'): fv_classify: "

rust="with Rust"
if [ -x "${FV_RUST_HOME:-$FV_ROOT/rust}/cargo/bin/cargo-fuzz" ]; then
  two() { # two KEY COND : lib.rs correct under cfg(COND), with c16's drift otherwise
    mkdir -p "$W/$1-impl"; { echo "#[cfg($2)]"; echo 'mod planted {'; cat "$RS/impl/lib.rs"; echo '}'; echo "#[cfg(not($2))]"; echo 'mod planted {'; cat "$RS/impl-drift/lib.rs"; echo '}'
      echo 'pub use planted::*;'; } > "$W/$1-impl/lib.rs"; }
  two b debug_assertions; run b rust "$W/b-impl" "$RS/fuzz"; refused b "b-impl/lib.rs:1: debug_assertions: the fuzz build has it on, a release build does not"
  two c fuzzing; run c rust "$W/c-impl" "$RS/fuzz"; refused c "c-impl/lib.rs:1: fuzzing: "
  cp -r "$RS/fuzz" "$W/e-fuzz"; sed -i '0,/^fn main() {/s//fn main() {\n    let _planted = env::var("CARGO_CFG_FUZZING").is_ok();/' "$W/e-fuzz/build.rs"
  run e rust "$RS/impl" "$W/e-fuzz"; refused e "e-fuzz/build.rs:$(line "$W/e-fuzz/build.rs" CARGO_CFG_FUZZING): CARGO_CFG_FUZZING: "
  cp -r "$RS/impl" "$W/h-impl"; sed -i 's|^    match op % 4 {|    // not under cfg(fuzzing) /* nor cfg!(debug_assertions) */\n    debug_assert!(s.pos <= s.limit);\n    match op % 4 {|' "$W/h-impl/lib.rs"
  grep -q 'debug_assert!' "$W/h-impl/lib.rs" || r+="(h) setup: the line was not added; "
  run h rust "$W/h-impl" "$RS/fuzz"; passed h
  cp -r "$RS/impl" "$W/v-impl"; mkdir -p "$W/v-impl/.github/workflows" "$W/v-impl/.git/logs"
  printf 'env:\n  RUSTFLAGS: "-D warnings"\n  CARGO_CFG_FUZZING: x\n' > "$W/v-impl/.github/workflows/ci.yml"
  printf 'check:\n\tRUSTFLAGS="-D warnings --cfg fuzzing" cargo build\n' > "$W/v-impl/Makefile"
  printf '0 1 x <x@localhost> 0 +0000\tcommit: fix an address_sanitizer report\n' > "$W/v-impl/.git/logs/HEAD"
  run v rust "$W/v-impl" "$RS/fuzz"; passed v
  # (ac) a build script, run by cargo after the oracle's shared object was built, that appends a byte to it (the object
  # still loads): ERROR, the object is read-only to the build (the script fails) or, second lock, its digest differs
  cp -r "$RS/fuzz" "$W/ac-fuzz"
  sed -i 's|^    println!("cargo:rerun-if-env-changed=FV_ORACLE_LIB");$|&\n    { use std::io::Write; std::fs::OpenOptions::new().append(true).open(format!("{lib_dir}/lib{lib}.so")).unwrap().write_all(b"\\0").unwrap(); }|' "$W/ac-fuzz/build.rs"
  grep -q 'append(true)' "$W/ac-fuzz/build.rs" || r+="(ac) setup: the build script was not changed; "
  UNPIN=1 run ac rust "$RS/impl" "$W/ac-fuzz"
  { [ $rc -eq 3 ] && [ ! -s "$W/ac/campaign.log" ] && { jq -e '.detail | test("the oracle.s shared object")' "$j" > /dev/null 2>&1 \
      || { jq -e '.detail | startswith("fuzzer build failed")' "$j" > /dev/null 2>&1 && grep -q 'Read-only file system' "$W/ac/fuzz.log"; }; }; } \
    || r+="(ac) exit $rc, $(said ac), want ERROR, the oracle's shared object named or its write refused (read-only file system), nothing run; "
  jq -e '.oracle_build.shared | length >= 1 and all(.[]; test("^[0-9a-f]{64}$"))' "$W/v/fuzz.json" > /dev/null 2>&1 \
    || r+="(v) the record does not give the digest of the oracle's shared object: $(jq -c .oracle_build "$W/v/fuzz.json" 2>/dev/null | cut -c1-200); "
elif [[ " ${FV_REQUIRE_LANGS:-} " == *" rust "* ]]; then r+="(b, c, e, h, v, ac) no Rust toolchain, but FV_REQUIRE_LANGS names rust; "
else rust="WITHOUT (b), (c), (e), (h), (v), (ac): no Rust toolchain"; fi

# (i) the check alone
T="$W/t"; mkdir -p "$T/corpus"; K="$ROOT/fuzz/check_fuzz_only.py"
cat > "$T/a.hpp" <<'X'
#include "notes.md"
// FUZZING_BUILD_MODE_X
int a = 1'000; /* __has_feature(address_sanitizer)
*/ const char* s = "/*"; int FUZZ\
ING_BUILD_MODE_Y;
#if __SANITIZE_ADDRESS__ // x
const char* t = R"x(" /* )x"; int __SANITIZE_THREAD__;
int MY_FUZZING_BUILD_MODE_X, address_sanitizer2;
X
echo '__has_feature(coverage_sanitizer)' > "$T/notes.md"; echo FUZZING_BUILD_MODE_Z > "$T/other.md"
# in the corpus directory: a source not named by its SHA-1 is read; a crash file not named by its SHA-1 too, once a file names it
echo FV_CLASSIFY_BUILD > "$T/corpus/header.h"; echo FV_CLASSIFY_BUILD > "$T/corpus/crash-$(printf 'a%.0s' $(seq 40))"   # not its SHA-1
echo '#include "corpus/crash-'"$(printf 'a%.0s' $(seq 40))"'"' > "$T/c12.hpp"
printf 'RUSTFLAGS: "-D warnings"\n' > "$T/ci.yml"   # a text file that no file names: not read
echo FV_CLASSIFY_BUILD > "$T/seed"; SK=$(sha1sum < "$T/seed" | cut -c1-40); mv "$T/seed" "$T/corpus/w2-crash-$SK"; echo FV_CLASSIFY_BUILD > "$T/corpus/$SK"
printf '#include \\\n <x/*y.h>\n#if __SANITIZE_A__\n/* */\n' > "$T/c1.hpp"
printf '#if !__has_include_next ( /* c */ <x//y.h>) && __SANITIZE_B__\n#endif\n' > "$T/c2.hpp"
printf '#define H __has_include\n#if !H(<x"y.h>) /*\n// */ && __SANITIZE_C__\n#endif\n' > "$T/c3.hpp"
printf 'const char* s = "??/" /* ";\n#if __SANITIZE_D__\n/* */\n' > "$T/c4.hpp"
printf '// x\r#if __SANITIZE_E__\nbool b = f(a < 3 /* c */ && c > 2); // <x//y>\n' > "$T/c5.hpp"
printf '// #if __has_feature(address_sanitizer)\n// __has_feature(address_sanitizer)\n/* #\n%%: if __SANITIZE_I__\n?\\\n?=if __SANITIZE_J__ */\n' > "$T/c9.hpp"
printf '#if __has_feature(__address_sanitizer__) || __has_feature(__thread_sanitizer__)\n#endif\n' > "$T/c11.hpp"
printf '#line 5 "x.y"\n# 7 "/usr/include/x.h" 1 3\n/*\n # 1 thing\n*/\nconst char* s = R"(\n# 1 "x.h" 1\n)";\n' > "$T/c10.hpp"
mkdir -p "$T/.git/logs"; printf 'include!(".git/c13.h");\n' > "$T/c13.rs"; printf '#[cfg(fuzzing)] mod y {}\n' > "$T/.git/c13.h"   # .git: read when named
printf 'commit: fix an address_sanitizer report\n' > "$T/.git/logs/HEAD"   # not named: not read
mkdir -p "$T/.git/logs/refs/heads"; printf 'commit: drop the cfg(debug_assertions) branch\n' > "$T/.git/logs/refs/heads/main"   # "main" is a word of b.rs: not a path
printf '#include "c6.cmake"\n#include "c\\\n6.rs"\n#include "c6.txt"\n#include "corpus/%s\\\n%s"\n' "${SK:0:9}" "${SK:9}" > "$T/c6.hpp"
printf '#if __SANITIZE_F__\n' > "$T/c6.cmake"; printf '#if __SANITIZE_G__\n' > "$T/c6.rs"; printf '#if __SANIT\\\nIZE_H__\n' > "$T/c6.txt"; cp "$T/c6.cmake" "$T/c7.cmake"
printf 'include!("c8.h"); include!("corpus/\\\n   w2-crash-%s");\n' "$SK" > "$T/c8.rs"; printf '#[cfg(fuzzing)] mod x {}\n' > "$T/c8.h"
cat > "$T/b.rs" <<'X'
// cfg(fuzzing)
/* /* cfg(fuzzing) */ cfg(fuzzing) */
/// cfg!(debug_assertions)
fn sanitize<'a>(x: &'a str, fuzzing: char) { debug_assert!(fuzzing != '"'); } // cfg(fuzzing)
#[cfg(all(unix, not(r#fuzzing)))] mod a {}
#[cfg_attr(overflow_checks, allow(x))] mod b {}
#[cfg_attr(unix, doc = "sanitize")] mod c {}
fn f() -> bool { cfg!( ub_checks ) }
fn main() { println!("cargo::rustc-check-cfg=cfg(fv_classify)"); var("CARGO_CFG_TARGET_OS");
  println!("cargo:rustc-cfg=fuzzing"); }
const R: &str = r#"" // "#; #[cfg(sanitize = "address")] mod d {}
#[cfg(fv_classify)] mod e {} const S: Option<&str> = option_env!("RUSTFLAGS");
X
printf '# -DFV_CLASSIFY_BUILD\nadd_definitions(-DFV_CLASSIFY_BUILD) #[[ x\n]]\nset(X "a#b" DIFF_ORACLE_BINDING)\n' > "$T/CMakeLists.txt"
printf '# cfg(fuzzing)\n[target."cfg(fuzzing)".dependencies]\nx = "#cfg" # cfg(fuzzing)\n' > "$T/Cargo.toml"; cp "$ROOT/fuzz/fv_classify.hpp" "$T/fv_classify.hpp"
got=$(python3 -I "$K" --exclude "$T/corpus" --vendored "$T/fv_classify.hpp" "$T" 2>&1 | cut -d: -f1-3 | tr -d ' ' | LC_ALL=C sort | tr '\n' ' ')
want="t/CMakeLists.txt:2:FV_CLASSIFY_BUILD t/CMakeLists.txt:4:DIFF_ORACLE_BINDING t/Cargo.toml:2:fuzzing t/a.hpp:4:FUZZING_BUILD_MODE_Y t/a.hpp:6:__SANITIZE_ADDRESS__ t/a.hpp:7:__SANITIZE_THREAD__ t/b.rs:10:fuzzing t/b.rs:11:sanitize t/b.rs:12:RUSTFLAGS t/b.rs:12:fv_classify t/b.rs:5:fuzzing t/b.rs:6:overflow_checks t/b.rs:8:ub_checks t/corpus/crash-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:1:FV_CLASSIFY_BUILD t/corpus/header.h:1:FV_CLASSIFY_BUILD t/notes.md:1:coverage_sanitizer "
HN="a<...>namewithacommentmark,aquoteorabackslash"
want+="t/c1.hpp:2:$HN t/c1.hpp:3:__SANITIZE_A__ t/c2.hpp:1:$HN t/c2.hpp:1:__SANITIZE_B__ t/c3.hpp:2:$HN t/c3.hpp:3:__SANITIZE_C__ t/c4.hpp:1:??/ t/c4.hpp:2:__SANITIZE_D__ t/c9.hpp:1:address_sanitizer t/c9.hpp:4:__SANITIZE_I__ t/c9.hpp:5:__SANITIZE_J__ t/c5.hpp:2:__SANITIZE_E__ "
want+="t/c10.hpp:2:alinemarker(#1\"file\") t/c10.hpp:7:alinemarker(#1\"file\") t/c11.hpp:1:__address_sanitizer__ t/c11.hpp:1:__thread_sanitizer__ "
want+="t/c6.hpp:5:corpusfile$SK t/c6.cmake:1:__SANITIZE_F__ t/c6.rs:1:__SANITIZE_G__ t/c6.txt:1:__SANITIZE_H__ t/c8.rs:1:corpusfile$SK t/c8.h:1:fuzzing t/.git/c13.h:1:fuzzing "
want=$(tr ' ' '\n' <<< "$want" | grep . | LC_ALL=C sort | tr '\n' ' ')
[ "$got" = "$want" ] || r+="(i) not as expected: $(comm -3 <(tr ' ' '\n' <<< "$got" | LC_ALL=C sort) <(tr ' ' '\n' <<< "$want" | LC_ALL=C sort) | tr -s '\t\n' ' ' | cut -c1-300); "
# (i) a source assembled without preprocessing: its GCC line markers are comments (not refused); compiled as C, they are
mkdir -p "$W/ta"; printf '\t.text\n# 3 "fast.c" 1\n\tnop\n# 0 "" 2\n' > "$W/ta/fast.s"
# (also read by a C unit's preprocessing: they are, as in a C file)
fs='"'"$W/ta/fast.s"'"'
for as in "\"assembled\": [$fs], \"preprocessed\": []" "\"assembled\": [], \"preprocessed\": []" "\"assembled\": [$fs], \"preprocessed\": [$fs]"; do
  printf '{"every_file_read": null, "read": ["%s"], "sources": ["%s"], %s}' "$W/ta/fast.s" "$W/ta/fast.s" "$as" > "$W/ta.json"
  got=$(python3 -I "$K" --read-set "$W/ta.json" "$W/ta" 2>&1 | cut -d: -f1-3 | tr -d ' ' | tr '\n' ' ')
  case "$as" in *'"preprocessed": []') want=""; [[ "$as" == *'"assembled": []'* ]] && want='ta/fast.s:2:alinemarker(#1"file") ta/fast.s:4:alinemarker(#1"file") ' ;;
    *) want='ta/fast.s:2:alinemarker(#1"file") ta/fast.s:4:alinemarker(#1"file") ' ;; esac
  [ "$got" = "$want" ] || r+="(i) the assembly source ($as): got [$got], want [$want]; "
done
# (j) the shipped sources
dirs=("$CPP/impl" "$CPP/fuzz" "$V"); for d in "$ROOT"/examples/risk-limit/cpp/* "$ROOT"/examples/risk-limit-go/fuzz "$RS"/* "$ROOT"/examples/risk-limit-evm/fuzz; do [ ! -d "$d" ] || dirs+=("$d"); done
out=$(python3 -I "$K" "${dirs[@]}" 2>&1); rj=$?; { [ $rj -eq 0 ] && [ -z "$out" ]; } || r+="(j) exit $rj on the shipped sources [$(head -2 <<< "$out" | tr '\n' ' ' | cut -c1-200)]; "
if [ -z "$r" ]; then
  echo "c175_fuzz_only_code OK refused before any input ran (before the build, or for a C++ implementation after it), with file, line and name: an implementation correct only (a) under a sanitizer, (b) with debug assertions, (c) under cfg(fuzzing); (d) labels of the classify build only; (e) a build.rs and (f) a CMakeLists.txt that use such a name, (k) the Go lane's and (l) the EVM lane's binding; PASS with the names in comments only (g) in C++, (h) in Rust beside debug_assert!, and with the harness's own files vendored, (m) beside and (p) inside the implementation directory; (q) a planted file with a vendored name; (n) a sanitizer test behind <x/*y.h> and (o) one in a corpus file, refused too; (r) a C++ file the build never reads: PASS, recorded as not compiled; (s) the same file included: refused; (u) with an object of a custom command in the link: refused, the object named, (ai) also with a space in its name; (v) RUSTFLAGS in CI files, a .git log: PASS; refused, (w) a .s file compiled as C++, and with every file read, an object (x) in TMPDIR, (y) hidden by a rewritten link.d, (aa) behind a link line of two commands; (z) a second link.d and (ab) a build step that writes the oracle's archive: ERROR; (i) the table of $(wc -w <<< "$want") lines; (j) ${#dirs[@]} shipped directories: nothing refused ($n campaigns, $rust, $go)"
else echo "c175_fuzz_only_code WRONG ${r% } (see $W)"; exit 1; fi
