#!/usr/bin/env bash
# run_go_controls.sh OUTDIR — controls for --lang go (examples/risk-limit-go: the risk-limit spec, a Go
# implementation exported through cgo and built as a libFuzzer-instrumented c-archive):
#   c91_go_clean     the correct Go implementation: PASS over 1,000,000 executions; fuzz.json records the toolchain
#                    (go1.27.4), its tree digest matching the pin (FV_GO_TREE_SHA256, .env.trees.go), the
#                    go.mod/go.sum digest, the go command's settings (this run's GOPATH, GOMODCACHE, GOCACHE; GOPROXY off;
#                    GOWORK off) and the package directories compiled, and no archive digest (it changes with the module
#                    directory's path); a complete classification; no leak report
#   c91b_go_close_record  CLOSE given c91's PASS record with (a) no go record, (b) an empty toolchain_tree_sha256 and
#                    (c) no package_dirs: each ERROR "the Go fuzz record lacks ...", no closure, and that refusal the
#                    task's last history entry (CLOSE stopped there)
#   c92_go_drift     (a) a reduction that removes one unit less: FAIL (oracle/implementation mismatch); (b) a Go panic
#                    the implementation does not recover (a reduction by 3 mod 7): FAIL "go panic: ...", the input kept
#                    as a crash-* reproducer
#   c92b_go_failure_modes  never PASS: (a) an endless loop: FAIL "HANG"; (b) concurrent map writes and (c) unbounded
#                    recursion: "go fatal error: concurrent map writes" / "go fatal error: stack overflow"; (d) a nil
#                    dereference: FAIL "go panic: runtime error: invalid memory address or nil pointer dereference"
#   c92c_go_exit     code that ends the process itself skips libFuzzer's report: (a) os.Exit(0) on an accepted order with
#                    q > 0, a campaign of one execution: ERROR, the retention replay's short count; (b) os.Exit(1) on a
#                    reduction past the position: ERROR "fuzzer exited 1"; (c) (a)'s implementation with the inputs its
#                    retention replay met as the persisted corpus: ERROR, the regression replay's short count
#   c93_go_wrap      the check adds before comparing (pos + open + q <= limit): Go integers wrap silently,
#                    so it is a mismatch (an order of 2^64 - 1 units accepted), FAIL
#   c94_go_pins      each ERROR, nothing downloaded or built from outside: (a) a Go toolchain tree that differs from the
#                    fixed pin (a copy with one file added, through FV_GO_HOME): ERROR before any build; (b1) an
#                    implementation importing a module that is not vendored, (b2) the same with GOPROXY / GOFLAGS=-mod=mod
#                    / GOTOOLCHAIN=auto (b1, b2: with -mod=vendor the go command stops on "inconsistent vendoring", before any
#                    lookup); (c) a go.mod asking for a newer Go, GOTOOLCHAIN=auto exported; (d) a requirement replaced by
#                    a directory outside the implementation directory (no vendor/); (e1) a .c file, (e2) a cgo preamble
#                    with C code, (e3) a file constrained to libfuzzer, (e4) a .syso object, and C code in a preamble
#                    behind (e5) a trailing comment, (e6) a semicolon, (e7) a parenthesised import, (e8) a block comment,
#                    (e9) an absolute include, (g1) a block comment above the // lines, (g2) a block comment with a //
#                    tail on the line above, (g3) `import` and "C" on separate lines and a grouped import whose earlier
#                    line holds ")" in a comment, (g4) an include whose name is also a file in the package directory:
#                    each refused before the build by the source check (fuzz/go/check_sources.py, "go source check"
#                    in the detail; the parser and go list layers behind it are shown by reds); (f) an archive that defines
#                    LLVMFuzzerCustomMutator, (f2) __lsan_is_turned_off, (f3) __sanitizer_report_error_summary,
#                    (f4) __msan_unpoison (called by libFuzzer on every input when defined), (f5) an exported name the
#                    binding does not declare: ERROR; (a2) a site file exporting another
#                    FV_GO_TREE_SHA256: PASS on the literal pin (it cannot be overridden)
#   c95_go_coverage  a mismatch behind a 64-bit equality in Go code only: found by the coverage- and
#                    comparison-guided campaign (the Go code is instrumented: -gcflags=all=-d=libfuzzer), within
#                    20,000,000 executions (35x the mean of the finds seen, 570,240; the slowest took 775,497); --time 3600 is only a hang guard (it
#                    would take a rate below 700 executions/s to reach it; the gate host runs about 30,000/s)
#   c150_go_caller_env  the caller's and the site's Go settings never reach the build. The implementation has a string
#                    variable that only a linker flag sets (-ldflags=-X=main.plantedLast=...), and then every step answers
#                    wrong. (a) GOFLAGS carrying that flag, GOPROXY, GOMODCACHE, GOPATH, GOCACHE, GOENV (a file carrying
#                    it too) and GOTOOLCHAIN=auto exported by the caller; (b) the caller's HOME holding a go/env file
#                    (.config/go/env) with that GOFLAGS, GOMODCACHE, GOPATH and GOPROXY; (c) a go.work in the parent
#                    directory of the implementation, and (d) one named by an exported GOWORK, each using another module
#                    only (honoured, the build would fail): each run PASSes, fuzz.json's go_env shows only the run's own
#                    settings, neither the record nor the build log carries any planted value, and the caller's Go
#                    directories stay empty. Through a harness copy whose site file (config/hosts.env) exports: (e)
#                    XDG_CONFIG_HOME (a name the clean re-exec does not stop; only the go command's env -i does): PASS,
#                    nothing written under it by Go; (f) GOFLAGS, GOEXPERIMENT, CGO_CFLAGS, GODEBUG and GOTRACEBACK:
#                    ERROR before any build, naming them
# Prints one "ID RESULT DETAIL" line per control: OK, WRONG (the gate misbehaved), ERROR setup (the control could not
# build its case: a variant, a copy; never counted as a finding either way), or SKIP without the Go toolchain (WRONG when go is in
# FV_REQUIRE_LANGS). Exit 0 iff every line is OK or SKIP (WRONG or ERROR: exit 1). FV_GO_CONTROLS (default: all)
# limits which controls run (an unselected control prints no line), and FV_GO_CASES which of c94's cases (both for
# reds only). A run with FV_GO_CASES set gives c94 no verdict: c94_go_pins is WRONG on the selected cases that fail,
# and ERROR when they all pass or when a name is not one of c94's cases. Without it every case runs ("cases: all").
set -uo pipefail
export -n FV_GO_CONTROLS
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$ROOT/tests/harness_fv_controls/lib_classes.sh"   # classes_ok / classes_why
. "$ROOT/scripts/lib.sh"
OUT=$(realpath -m -- "${1:?usage: run_go_controls.sh OUTDIR}"); [ "$OUT" != / ] || { echo "run_go_controls.sh: refusing OUTDIR /" >&2; exit 2; }
mkdir -p "$OUT" || exit 2
LOCK="$ROOT/locks/risk-limit.sha256"; LEAN="$ROOT/examples/risk-limit/lean"; G="$ROOT/examples/risk-limit-go"
GH="${FV_GO_HOME:-$FV_ROOT/go-$FV_GO_VERSION}"
ALL="c91_go_clean c91b_go_close_record c92_go_drift c92b_go_failure_modes c92c_go_exit c93_go_wrap c94_go_pins c95_go_coverage c150_go_caller_env"
only() { [ -z "${FV_GO_CONTROLS:-}" ] || [[ " $FV_GO_CONTROLS " == *" $1 "* ]]; }
# FV_GO_CASES (default: all) limits c94's cases, e.g. "a2 d" (for reds); unexported like FV_GO_CONTROLS.
export -n FV_GO_CASES
C94_CASES="a b c d e1 e2 e3 e4 e5 e6 e7 e8 e9 g1 g2 g3 g4 f f2 f3 f4 f5 a2"
SEL=$(tr -s ' \t' '  ' <<< "${FV_GO_CASES:-}" | sed 's/^ //; s/ $//'); SELBAD=""
if [ -n "$SEL" ]; then
  for k in $SEL; do [[ " $C94_CASES " == *" $k "* ]] || SELBAD+="$k "; done
  echo "cases: $SEL (a selected run: no verdict for c94_go_pins)"
else
  echo "cases: all"
fi
on() { [ -z "$SEL" ] || [[ " $SEL " == *" $1 "* ]]; }
fails=0
# A campaign on a CHANGED binding (here c92c (a)'s added class) runs on the unpinned copy of the spec (lib_unpinned.sh: never
# countable, CLOSE refuses it): UNPIN=1 gorun ... Every other campaign runs on the shipped spec, whose lock signs the binding.
. "$ROOT/tests/harness_fv_controls/lib_unpinned.sh"
unpinned_specs "${OUT:?}/unpinned" risk-limit="$LEAN" || { echo "unpinned_specs WRONG the unpinned spec could not be made"; fails=1; }
UENV=("${UP_ENV[@]}")
GSE=""   # gorun's setup failures, read (and cleared) by each control
if [ ! -x "$GH/bin/go" ]; then
  for c in $ALL; do
    only "$c" || continue
    if [[ " ${FV_REQUIRE_LANGS:-} " == *" go "* ]]; then echo "$c WRONG required language go (FV_REQUIRE_LANGS) but no toolchain at $GH"; fails=1
    else echo "$c SKIP go toolchain not installed ($GH; docs/LANGUAGES.md)"; fi
  done
  exit $fails
fi

gorun() { # gorun ID IMPL_DIR [NAME=VALUE...] -- ARGS...: one campaign, environment additions passed to run_fuzz.sh
  local id="$1" impl="$2"; shift 2
  local envs=(); while [ $# -gt 0 ] && [ "$1" != -- ]; do envs+=("$1"); shift; done; shift
  local src="$LEAN" lk="$LOCK"; [ -z "${UNPIN:-}" ] || { src=$(up_lean risk-limit); lk=$(up_lock risk-limit); envs=("${UENV[@]}" "${envs[@]}"); }   # UNPIN=1
  if ! { rm -rf "${OUT:?}/${id:?}" && mkdir -p "$OUT/$id" && cp -r "$src" "$OUT/$id/lean" && rm -rf "${OUT:?}/${id:?}/lean/.lake" \
          && cp -r "$G/fuzz/corpus" "$OUT/$id/corpus"; }; then
    GSE+="$id: the run directory (lean project, corpus) could not be set up; "; return 125
  fi
  # GORUN_TIMEOUT: an outer guard for a run whose per-input timeout is what is tested (the hang variant)
  ${GORUN_TIMEOUT:+timeout -k 60 "$GORUN_TIMEOUT"} env "${envs[@]}" "${GORUN_H:-$ROOT}/fuzz/run_fuzz.sh" --lang go --lean-project "$OUT/$id/lean" --lock "$lk" --cmake-dir "${GORUN_FZ:-$G/fuzz}" \
    --target diff_risk --impl-dir "$impl" --corpus "$OUT/$id/corpus" --no-merge --out "$OUT/$id/run" "$@" > "$OUT/$id/run_fuzz.out" 2>&1
}
mm() { grep -h -A4 -m1 'diff-oracle: MISMATCH' "$OUT/$1/run/campaign.log" "$OUT/$1/run/replay.log" 2>/dev/null | grep -E 'op |oracle|impl' | tr -s ' ' | tr '\n' ';' | cut -c1-200; }
execs() { # execs ID -> executions to the finding: final stats, else the last status line; "replay" if found there
  local r="$OUT/$1/run" n
  if grep -q 'diff-oracle: MISMATCH' "$r/replay.log" 2>/dev/null; then echo replay; return; fi
  n=$(grep -E '^stat::number_of_executed_units' "$r/campaign.log" 2>/dev/null | tail -1 | grep -oE '[0-9]+$')
  [ -n "$n" ] || n=$(grep -oE '^#[0-9]+' "$r/campaign.log" 2>/dev/null | tail -1 | tr -d '#')
  echo "${n:-unknown}"
}
variant() { # variant DIR SED_EXPR: a copy of the correct implementation with one change
  rm -rf "${1:?}"; cp -r "$G/impl" "$1"; sed -i "$2" "$1/risk.go"; ! cmp -s "$G/impl/risk.go" "$1/risk.go"
}
hcopy() { # hcopy DIR LINE...: a copy of this harness whose site file (config/hosts.env) ends with the given lines
  case "$(realpath -m -- "$1")/" in "$(realpath -m -- "$ROOT")"/*) echo "hcopy: $1 lies inside the harness root $ROOT (it would copy itself)" >&2; return 1 ;; esac
  rm -rf "${1:?}"; mkdir -p "$1" && bash "$ROOT/tests/harness_fv_controls/lib_copy.sh" "$1" --exclude=./tests/harness_fv_controls/logs || return 1
  local h="$1"; shift
  # The copy's site file may be read-only (a deployment's hosts.env is): it is this control's own copy, made writable.
  touch "$h/config/hosts.env" 2>/dev/null || [ -f "$h/config/hosts.env" ] || return 1
  chmod u+w "$h/config/hosts.env" && printf '%s\n' "$@" >> "$h/config/hosts.env"
}
verdict_of() { jq -r '"\(.verdict // "none") [\(.detail // "" | .[0:150])]"' "$1" 2>/dev/null || echo "no fuzz.json"; }
# The go command's settings in a PASS record must be the run's own (run_fuzz.sh refuses anything else; this checks the record).
go_env_own() { # go_env_own FUZZ_JSON
  jq -e '(.impl_dir) as $i | ($i + "/go.mod") as $m | (.env.tmpdir | sub("/tmp$"; "/go")) as $g
    | .go.go_env.GOPROXY == "off" and .go.go_env.GOWORK == "off" and .go.go_env.GOENV == "" and .go.go_env.GOFLAGS == ""
      and .go.go_env.GOTOOLCHAIN == "local" and .go.go_env.GOMOD == $m and .go.go_env.GOPATH == ($g + "/gopath")
      and .go.go_env.GOMODCACHE == ($g + "/modcache") and .go.go_env.GOCACHE == ($g + "/cache")' "$1" > /dev/null 2>&1
}

# --- c91 ---
if only c91_go_clean; then
gorun c91_go_clean "$G/impl" -- --runs 1000000; rc=$?; j="$OUT/c91_go_clean/run/fuzz.json"
lsan=$(cat "$OUT/c91_go_clean/run/replay.log" "$OUT/c91_go_clean/run/campaign.log" 2>/dev/null | grep -c LeakSanitizer)
if [ -n "$GSE" ]; then
  echo "c91_go_clean ERROR setup: $GSE"; fails=1; GSE=""
elif [ $rc -eq 0 ] && jq -e --arg t "$FV_GO_TREE_SHA256" --arg v "go$FV_GO_VERSION" '.verdict == "PASS" and .lang == "go"
     and .go.toolchain == $v and .go.toolchain_tree_sha256 == $t and .env.trees.go.sha256 == $t and .env.trees.go.match == "yes"
     and .env.tools.go == $v and (.go | has("impl_archive_sha256") | not) and (.go.go_mod_sum_sha256 | length) == 64
     and .go.package_dirs == ["."] and .go.runtime_env.GOTRACEBACK == "single" and (.go.build | contains("-mod=vendor"))
     and .evm == null and (.env.overrides | length) == 0' "$j" > /dev/null && go_env_own "$j" && [ "$lsan" -eq 0 ] \
   && classes_ok "$j"; then
  echo "c91_go_clean OK $(jq -r '"\(.go.toolchain); tree \(.go.toolchain_tree_sha256[0:12]) (pinned, match); go.mod/go.sum \(.go.go_mod_sum_sha256[0:12]), no archive digest recorded; GOMODCACHE, GOPATH, GOCACHE the run'"'"'s; classes \(.classes.classes | length); \(.stats)"' "$j") leak_reports=0"
else
  echo "c91_go_clean WRONG exit=$rc leak_reports=$lsan $(jq -c '{verdict, detail, go: (.go | if . then del(.go_env) else . end), tree: .env.trees.go}' "$j" 2>/dev/null | cut -c1-400) $(classes_why "$j")"; fails=1
fi
fi

# --- c91b: CLOSE's go block, on c91's record (a task under an FV_ROOT of this control's own) ---
if only c91b_go_close_record; then
J91="$OUT/c91_go_clean/run/fuzz.json"; R="$OUT/c91b"; r=""; se=""
rm -rf "${R:?}" && mkdir -p "$R/root/tasks" "$R/root/tmp" "$R/audit" || se+="its directories could not be made; "
if [ -n "$se" ]; then
  echo "c91b_go_close_record ERROR setup: $se"; fails=1
elif [ "$(jq -r .verdict "$J91" 2>/dev/null)" != PASS ]; then
  echo "c91b_go_close_record ERROR setup: c91's PASS record is missing ($J91): run c91 first"; fails=1
else
  FT=(env FV_ROOT="$R/root" python3 -I "$ROOT/scripts/formal_task.py"); T91="c91b-$$"
  cp -r "$LEAN" "$R/lean" && rm -rf "${R:?}/lean/.lake" || se+="the lean project copy failed; "
  "${FT[@]}" init "$T91" --project "$R/lean" --lock "$LOCK" --cmake-dir "$G/fuzz" --target diff_risk --lang go --fuzz-runs 1000 > "$R/task.out" 2>&1 \
    || se+="the task init failed: $(tail -1 "$R/task.out" | cut -c1-100); "
  echo '{"verdict": "PASS", "stages": {}}' > "$R/audit/verdict.json" || se+="the audit verdict could not be written; "
  for x in a b c; do
    [ -z "$se" ] || break
    case $x in a) f='.go = null' ;; b) f='.go.toolchain_tree_sha256 = ""' ;; c) f='del(.go.package_dirs)' ;; esac
    { mkdir -p "$R/couple-$x" "$R/root/tasks/$T91-$x" && jq "$f" "$J91" > "$R/couple-$x/fuzz.json" \
      && jq --arg a "$R/audit" --arg c "$R/couple-$x" --arg t "$T91-$x" '.task = $t | .state = "CLOSE" | .last_audit = $a | .last_couple = $c' \
           "$R/root/tasks/$T91/state.json" > "$R/root/tasks/$T91-$x/state.json"; } || { se+="($x) the record or task state could not be written; "; break; }
    "${FT[@]}" close "$T91-$x" >> "$R/task.out" 2>&1; rc=$?
    stt=$(jq -r .state "$R/root/tasks/$T91-$x/state.json" 2>/dev/null)
    # The Go refusal must be the LAST history entry: a block that records it and carries on ends with a later refusal.
    lst=$(jq -r '.history[-1].note // ""' "$R/root/tasks/$T91-$x/state.json" 2>/dev/null)
    [ $rc -eq 3 ] && [ "$stt" = ERROR ] && [ ! -e "$R/root/tasks/$T91-$x/closure.json" ] && [[ "$lst" == "CLOSE refused: the Go fuzz record lacks "* ]] \
      || r+="($x) close rc=$rc state=$stt closure=$([ -e "$R/root/tasks/$T91-$x/closure.json" ] && echo yes || echo no), last history entry [${lst:0:100}]; "
  done
  if [ -n "$se" ]; then
    echo "c91b_go_close_record ERROR setup: $se"; fails=1
  elif [ -z "$r" ]; then
    echo "c91b_go_close_record OK CLOSE on c91's record: (a) go null, (b) empty toolchain_tree_sha256, (c) no package_dirs: each ERROR, no closure, the Go refusal the last history entry ($(grep -o 'the Go fuzz record lacks[^"]*' "$R/root/tasks/$T91-b/state.json" | tail -1 | cut -c1-120))"
  else
    echo "c91b_go_close_record WRONG $r"; fails=1
  fi
fi
fi

# --- c92, c93 ---
for c in "c92_go_drift impl-drift" "c93_go_wrap impl-wrap"; do
  set -- $c
  only "$1" || continue
  GSE=""; FV_NO_CLASSIFY=1 gorun "$1" "$G/$2" -- --runs 200000 --time 600; rc=$?; j="$OUT/$1/run/fuzz.json"
  if [ -n "$GSE" ]; then echo "$1 ERROR setup: $GSE"; fails=1; continue; fi
  if [ $rc -eq 1 ] && jq -e '.verdict == "FAIL" and (.detail | contains("oracle/implementation mismatch"))' "$j" > /dev/null; then
    ok="$1 OK FAIL after $(execs "$1") executions (budget 200,000): $(mm "$1")"
  else
    ok=""; echo "$1 WRONG exit=$rc $(jq -c '{verdict, detail}' "$j" 2>/dev/null)"; fails=1
  fi
  if [ "$1" = c92_go_drift ] && [ -n "$ok" ]; then
    V="$OUT/c92b-impl"
    if ! variant "$V" 's|^\tdefault:$|\tdefault:\n\t\tif q%7 == 3 { // c92 (b): a panic the code does not recover\n\t\t\tpanic("c92b: reduce by 3 mod 7")\n\t\t}|'; then
      echo "$1 ERROR setup: (b) variant not made"; fails=1; continue
    fi
    FV_NO_CLASSIFY=1 gorun c92b_go_panic "$V" -- --runs 200000 --time 600; rc=$?; j="$OUT/c92b_go_panic/run/fuzz.json"
    if [ -n "$GSE" ]; then echo "$1 ERROR setup: (b) $GSE"; fails=1; continue; fi
    if [ $rc -eq 1 ] && jq -e '.verdict == "FAIL" and (.detail | startswith("go panic: c92b: reduce by 3 mod 7")) and (.artifact | startswith("crash-"))' "$j" > /dev/null \
       && [ -s "$OUT/c92b_go_panic/run/artifacts/$(jq -r .artifact "$j")" ]; then
      ok+="; (b) FAIL [$(jq -r .detail "$j")], reproducer $(jq -r .artifact "$j" | cut -c1-18)"
    else
      ok=""; echo "$1 WRONG (b) a Go panic: exit=$rc $(jq -c '{verdict, detail, artifact}' "$j" 2>/dev/null)"; fails=1
    fi
  fi
  [ -z "$ok" ] || echo "$ok"
done

# --- c92b: Go failure modes beyond the plain panic; each variant changes the reduce branch on one class of q ---
if only c92b_go_failure_modes; then
r=""; okl=""; se=""; GSE=""
fm() { # fm CASE ID SED_EXPR EXTRA_GO WANT_PREFIX: one failure-mode variant; never PASS, the detail WANT_PREFIX
  local c="$1" id="$2" V="$OUT/$2-impl" j
  variant "$V" "$3" || { se+="($c) variant not made; "; return; }
  [ -z "$4" ] || printf '%s\n' "$4" >> "$V/risk.go"
  GORUN_TIMEOUT=2400 FV_NO_CLASSIFY=1 gorun "$id" "$V" -- --runs 200000 --time 600
  j="$OUT/$id/run/fuzz.json"
  if [ "$(jq -r .verdict "$j" 2>/dev/null)" != PASS ] && jq -e --arg w "$5" '(.verdict == "FAIL" or .verdict == "ERROR") and (.detail | startswith($w))' "$j" > /dev/null 2>&1; then
    okl+="($c) $(verdict_of "$j"); "
  else
    r+="($c) $(verdict_of "$j"), want a detail starting [$5]; "
  fi
}
fm a c92b_hang 's|^\tdefault:$|\tdefault:\n\t\tif q%7 == 5 { // c92b (a): an endless loop\n\t\t\tfor {\n\t\t\t}\n\t\t}|' "" "HANG"
fm b c92b_map 's|^import "unsafe"$|import (\n\t"runtime"\n\t"sync"\n\t"unsafe"\n)|; s|^\tdefault:$|\tdefault:\n\t\tif q%7 == 4 { // c92b (b): concurrent map writes (several threads, whatever the lane'"'"'s CPU count)\n\t\t\truntime.GOMAXPROCS(4)\n\t\t\tm := map[uint64]uint64{}\n\t\t\tvar wg sync.WaitGroup\n\t\t\tfor g := 0; g < 4; g++ {\n\t\t\t\twg.Add(1)\n\t\t\t\tgo func() {\n\t\t\t\t\tdefer wg.Done()\n\t\t\t\t\tfor i := uint64(0); i < 1000000; i++ {\n\t\t\t\t\t\tm[i%64] = i\n\t\t\t\t\t}\n\t\t\t\t}()\n\t\t\t}\n\t\t\twg.Wait()\n\t\t}|' "" "go fatal error: concurrent map"
fm c c92b_stack 's|^import "unsafe"$|import (\n\t"runtime/debug"\n\t"unsafe"\n)|; s|^\tdefault:$|\tdefault:\n\t\tif q%7 == 6 { // c92b (c): unbounded recursion\n\t\t\tdebug.SetMaxStack(1 << 20)\n\t\t\ts.Pos += deep(0)\n\t\t}|' \
  $'\n// deep never returns (c92b (c)).\nfunc deep(n uint64) uint64 { return deep(n+1) + 1 }' "go fatal error: stack overflow"
fm d c92b_nil 's|^\tdefault:$|\tdefault:\n\t\tif q%7 == 2 { // c92b (d): a nil dereference\n\t\t\ts.Pos = nilState().Pos\n\t\t}|' \
  $'\n// nilState returns nil (c92b (d)).\nfunc nilState() *State { return nil }' "go panic: runtime error: invalid memory address or nil pointer dereference"
se+="$GSE"
if [ -n "$se" ]; then echo "c92b_go_failure_modes ERROR setup: ${se}${r:+ also: $r}"; fails=1
elif [ -z "$r" ]; then echo "c92b_go_failure_modes OK never PASS: $okl"; else echo "c92b_go_failure_modes WRONG ${r}rest: $(tr ';' ',' <<< "${okl:-none}")"; fails=1; fi
fi

# --- c92c: os.Exit in Go code (libFuzzer's exit report and reproducer never happen) ---
if only c92c_go_exit; then
r=""; okl=""; se=""; GSE=""
V="$OUT/c92c_exit0-impl"
variant "$V" 's|^import "unsafe"$|import (\n\t"os"\n\t"unsafe"\n)|; s|^\t\tif q <= s.Limit-s.Pos-s.Open {$|\t\tif q <= s.Limit-s.Pos-s.Open {\n\t\t\tif q > 0 { // c92c (a): exit 0 on an accepted order\n\t\t\t\tos.Exit(0)\n\t\t\t}|' || se+="(a) variant not made; "
# One campaign execution: the class-guided retention replay is the first to compare accepted orders. Its set holds one
# input per class, so a class of the case's own makes sure that one has an accepted order with q > 0 (without it the
# set held only zero-quantity accepted orders in one run of many).
FZ92="$OUT/c92c-fuzz/fuzz"; rm -rf "${OUT:?}/c92c-fuzz"; mkdir -p "$OUT/c92c-fuzz" && cp -r "$G/fuzz" "$FZ92" \
  && sed -i 's|^\( *\)FV_CLASS("zero-quantity order", op.op % 4 == 0 \&\& op.q == 0),$|&\n\1FV_CLASS("c92c: an accepted order, q above 0", op.op % 4 == 0 \&\& op.q > 0 \&\& after.last == 1),|' "$FZ92/classes.hpp" \
  && grep -q 'c92c: an accepted order' "$FZ92/classes.hpp" || se+="(a) the class was not added; "
UNPIN=1 GORUN_FZ="$FZ92" gorun c92c_exit0 "$V" -- --runs 1; rc=$?; j="$OUT/c92c_exit0/run/fuzz.json"
if [ $rc -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | startswith("the retention replay exited 0 before comparing every retained input"))' "$j" > /dev/null 2>&1; then
  okl+="(a) exit $rc, $(verdict_of "$j"); "; else r+="(a) exit=$rc $(verdict_of "$j"), want the retention replay's short count; "; fi
# (c) the regression replay: the inputs the retention replay met, now in the persisted corpus
V0="$V"; C92="$OUT/c92c_exit0/run/classify/retain-replay-set"
if [ -n "$(find "$C92" -maxdepth 1 -type f -print -quit 2>/dev/null)" ]; then
  { mkdir -p "$OUT/c92c-corpus" && rm -f -- "${OUT:?}"/c92c-corpus/* && cp -- "$C92"/* "$OUT/c92c-corpus/" \
    && rm -rf "${OUT:?}/c92c_replay" && mkdir -p "$OUT/c92c_replay" && cp -r "$LEAN" "$OUT/c92c_replay/lean" \
    && rm -rf "${OUT:?}/c92c_replay/lean/.lake" && cp -r "$OUT/c92c-corpus" "$OUT/c92c_replay/corpus"; } || se+="(c) its corpus or run directory could not be set up; "
  FV_NO_CLASSIFY=1 "$ROOT/fuzz/run_fuzz.sh" --lang go --lean-project "$OUT/c92c_replay/lean" --lock "$LOCK" --cmake-dir "$G/fuzz" --target diff_risk \
    --impl-dir "$V0" --corpus "$OUT/c92c_replay/corpus" --no-merge --out "$OUT/c92c_replay/run" --runs 1000 > "$OUT/c92c_replay/run_fuzz.out" 2>&1; rc=$?
  j="$OUT/c92c_replay/run/fuzz.json"
  if [ $rc -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | startswith("the regression replay exited 0 before running every input"))' "$j" > /dev/null 2>&1; then
    okl+="(c) exit $rc, $(verdict_of "$j"); "; else r+="(c) exit=$rc $(verdict_of "$j"), want the regression replay's short count; "; fi
else se+="(c) (a) left no retention replay set to seed the corpus; "; fi
V="$OUT/c92c_exit1-impl"
variant "$V" 's|^import "unsafe"$|import (\n\t"os"\n\t"unsafe"\n)|; s|^\tdefault:$|\tdefault:\n\t\tif q > s.Pos \&\& s.Pos > 0 { // c92c (b): exit 1 on a reduction past the position\n\t\t\tos.Exit(1)\n\t\t}|' || se+="(b) variant not made; "
FV_NO_CLASSIFY=1 gorun c92c_exit1 "$V" -- --runs 200000 --time 600; rc=$?; j="$OUT/c92c_exit1/run/fuzz.json"
if [ $rc -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail == "fuzzer exited 1" or (.detail | startswith("regression replay exited 1 without a finding")))' "$j" > /dev/null 2>&1; then
  okl+="(b) exit $rc, $(verdict_of "$j"); "; else r+="(b) exit=$rc $(verdict_of "$j"), want an exit 1 without a finding; "; fi
se+="$GSE"
if [ -n "$se" ]; then echo "c92c_go_exit ERROR setup: ${se}${r:+ also: $r}"; fails=1
elif [ -z "$r" ]; then echo "c92c_go_exit OK not PASS: $okl"; else echo "c92c_go_exit WRONG ${r}rest: $(tr ';' ',' <<< "${okl:-none}")"; fails=1; fi
fi

# --- c94 ---
if only c94_go_pins && [ -n "$SELBAD" ]; then
  echo "c94_go_pins ERROR FV_GO_CASES names what this control does not know: ${SELBAD% } (its cases: $C94_CASES)"; fails=1
elif only c94_go_pins; then
r=""; se=""; GSE=""
if on a; then
# (a) the pin is fixed (config/pins.env): a toolchain copy with one file added, named by FV_GO_HOME (an override, recorded)
TA="$OUT/c94a-go"; [ ! -e "$TA" ] || chmod -R u+w "$TA"; rm -rf "${TA:?}"
cp -a "$GH" "$TA" && chmod u+w "$TA" && echo "c94a: one file the pinned tree does not hold" > "$TA/fv-c94a-extra" || se+="(a) tree copy failed; "
gorun c94a_tree_pin "$G/impl" FV_NO_CLASSIFY=1 FV_GO_HOME="$TA" -- --runs 1000; rc=$?; j="$OUT/c94a_tree_pin/run/fuzz.json"
chmod -R u+w "$TA" && rm -rf "${TA:?}"
{ [ $rc -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | contains("the go toolchain tree") and contains("not the host'"'"'s pin"))' "$j" > /dev/null \
  && [ ! -e "$OUT/c94a_tree_pin/run/go" ] && [ ! -e "$OUT/c94a_tree_pin/run/build" ]; } \
  || r+="(a) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)] go-dir=$([ -e "$OUT/c94a_tree_pin/run/go" ] && echo present || echo absent); "
fi
if on b; then
V="$OUT/c94b-impl"; variant "$V" 's|^import "unsafe"$|import (\n\t"unsafe"\n\n\t"example.com/fvnotcached/x"\n)|; s|^func main() {}$|func main() { x.F() }|' || se+="(b) variant not made; "
printf 'module fvrisk\n\ngo 1.27\n\nrequire example.com/fvnotcached v1.0.0\n' > "$V/go.mod" || se+="(b) go.mod not written; "
gorun c94b_module "$V" FV_NO_CLASSIFY=1 -- --runs 1000; rc1=$?; j1="$OUT/c94b_module/run/fuzz.json"
# The caller's settings are dropped by run_fuzz.sh's clean environment, and the build's own is set whole; the proxy
# named here could not answer anyway (nothing listens on port 9, and the build has no network).
gorun c94b_module_env "$V" FV_NO_CLASSIFY=1 GOPROXY=http://127.0.0.1:9 GOFLAGS=-mod=mod GOTOOLCHAIN=auto "GONOSUMDB=*" -- --runs 1000; rc2=$?; j2="$OUT/c94b_module_env/run/fuzz.json"
for k in 1 2; do eval "rcx=\$rc$k jx=\$j$k"
  rd=$(dirname "$jx")
  { [ "$rcx" -eq 3 ] && jq -e '.detail | contains("Go build of") or contains("go list failed")' "$jx" > /dev/null \
    && grep -qE 'inconsistent vendoring|GOPROXY=off|module lookup disabled|cannot find module|missing go.sum entry' "$rd/fuzz.log" \
    && ! grep -q '127.0.0.1:9' "$rd/fuzz.log" && [ -z "$(find "$rd/go" -path '*fvnotcached*' 2>/dev/null | head -1)" ]; } \
    || r+="(b$k) exit=$rcx [$(jq -r .detail "$jx" 2>/dev/null | cut -c1-90)] log=[$(grep -m1 -iE 'proxy|module|download' "$rd/fuzz.log" 2>/dev/null | cut -c1-90)]; "
done
fi
if on c; then
V="$OUT/c94c-impl"; variant "$V" 's|^// Production|// c94c: newer Go requested. Production|' || se+="(c) variant not made; "
printf 'module fvrisk\n\ngo 1.99.0\n' > "$V/go.mod" || se+="(c) go.mod not written; "
gorun c94c_newer_go "$V" FV_NO_CLASSIFY=1 GOTOOLCHAIN=auto -- --runs 1000; rc=$?; j="$OUT/c94c_newer_go/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("Go build of") or contains("go env failed") or contains("go list failed")' "$j" > /dev/null \
  && grep -q 'requires go >= 1.99' "$OUT/c94c_newer_go/run/fuzz.log" && ! grep -qi 'downloading go1.99' "$OUT/c94c_newer_go/run/fuzz.log" \
  && [ -z "$(find "$OUT/c94c_newer_go/run/go" -path '*golang.org/toolchain*' 2>/dev/null | head -1)" ]; } \
  || r+="(c) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)] log=[$(grep -m1 -iE 'go >=|toolchain|download' "$OUT/c94c_newer_go/run/fuzz.log" 2>/dev/null | cut -c1-90)]; "
fi
if on d; then
# (d) a requirement replaced by a directory outside the implementation directory, not vendored
D94="$OUT/c94d"
{ rm -rf "${D94:?}" && mkdir -p "$D94/fvc94local" && printf 'module example.com/fvlocal\n\ngo 1.27\n' > "$D94/fvc94local/go.mod" \
  && printf 'package fvlocal\n\n// Marker is code from outside the implementation directory (c94 (d)).\nfunc Marker() uint64 { return 0 }\n' > "$D94/fvc94local/local.go"; } \
  || se+="(d) the outside module could not be written; "
variant "$D94/impl" 's|^import "unsafe"$|import (\n\t"unsafe"\n\n\t"example.com/fvlocal"\n)|; s|^func main() {}$|func main() { _ = fvlocal.Marker() }|' || se+="(d) variant not made; "
printf 'module fvrisk\n\ngo 1.27\n\nrequire example.com/fvlocal v0.0.0\n\nreplace example.com/fvlocal => ../fvc94local\n' > "$D94/impl/go.mod" || se+="(d) go.mod not written; "
gorun c94d_replace "$D94/impl" FV_NO_CLASSIFY=1 -- --runs 1000; rc=$?; j="$OUT/c94d_replace/run/fuzz.json"
{ [ $rc -eq 3 ] && { { jq -e '.verdict == "ERROR" and (.detail | contains("go list failed") or contains("Go build of"))' "$j" > /dev/null \
                       && grep -q 'inconsistent vendoring' "$OUT/c94d_replace/run/fuzz.log"; } \
                     || jq -e '.verdict == "ERROR" and (.detail | contains("outside the implementation directory"))' "$j" > /dev/null; }; } \
  || r+="(d) exit=$rc $(verdict_of "$j"), want inconsistent vendoring or a package outside; "
fi
# (e), (g) what the fuzz build would not instrument, or would build differently: refused before the build, by the
# source check (the first of three layers; the detail names the layer that refused)
e94() { # e94 CASE ID SED_EXPR [FILE CONTENT [ALSO]]: ALSO, "|"-separated texts the detail must contain as well
  local c="$1" id="$2" V="$OUT/$2-impl" j also="${6:-}" layer="go source check: "
  on "$c" || return 0
  variant "$V" "$3" || [ -n "${4:-}" ] || { se+="($c) variant not made; "; return; }
  [ -z "${4:-}" ] || printf '%s\n' "$5" > "$V/$4" || { se+="($c) $4 not written; "; return; }
  gorun "$id" "$V" FV_NO_CLASSIFY=1 -- --runs 1000; local rc=$?; j="$OUT/$id/run/fuzz.json"
  [ -z "$GSE" ] || { se+="($c) $GSE"; GSE=""; return; }
  { [ $rc -eq 3 ] && jq -e --arg also "$also" --arg layer "$layer" '.verdict == "ERROR" and (.detail | startswith($layer) and contains("not instrument"))
        and (.detail as $d | [$also | split("|")[] | select(. != "") | . as $t | $d | contains($t)] | all)' "$j" > /dev/null \
    && [ ! -e "$OUT/$id/run/go/impl.a" ]; } \
    || r+="($c) exit=$rc $(verdict_of "$j"), want the ${layer% }${also:+ naming [$also]}; "
}
e94 e1 c94e_cfile 's|^// Production|// c94 (e1). Production|' extra.c 'int fv_extra(void) { return 1; }'
e94 e2 c94e_preamble 's|^import "C"$|// static int fv_add(int a) { return a + 1; }\nimport "C"|'
e94 e3 c94e_tag 's|^// Production|// c94 (e3). Production|' tagged.go $'//go:build libfuzzer\n\npackage main\n\nfunc init() {}'
e94 e4 c94e_syso 's|^// Production|// c94 (e4). Production|' blob_amd64.syso 'not an object'
# preamble forms a line-based reading could miss (each builds, with C code in its preamble, when not refused)
e94 e5 c94e_trailing 's|^import "C"$|// static int fv_add(int a) { return a + 1; }\nimport "C" /* x */|'
e94 e6 c94e_semicolon 's|^import "C"$|// static int fv_add(int a) { return a + 1; }\nimport "C";|'
e94 e7 c94e_paren 's|^import "C"$|// static int fv_add(int a) { return a + 1; }\nimport ("C")|'
e94 e8 c94e_block 's|^import "C"$|/*\nstatic int fv_add(int a) { return a + 1; } // /*\n*/\nimport "C"|'
e94 e9 c94e_absinclude 's|^import "C"$|// #include </usr/include/stdint.h>\nimport "C"|'
# a block comment in the comment group cgo reads (cgo takes the whole adjacent group, // and /* */ mixed); each builds,
# with its C code, when not refused: (g1) a block comment above the // lines, (g2) one with a // tail right above
e94 g1 c94e_blockabove 's|^import "C"$|/* static int fv_evil(void) { return 1; }\n*/\n// #include <stdlib.h>\nimport "C"|'
e94 g2 c94e_blockline 's|^import "C"$|/* static int fv_evil(void) { return 1; } */ //;\nimport "C"|'
# (g3) two forms a line reading of the imports misses, each valid Go that cgo reads with C code in its preamble:
# `import` and "C" on separate lines (risk.go; no semicolon follows the keyword, cgo takes the declaration's doc
# comment), and a grouped import whose earlier line holds ")" in a comment (g3group.go; cgo takes the spec's doc
# comment). The source check must name both files.
e94 g3 c94e_splitimport 's|^import "C"$|// static int fv_add(int a) { return a + 1; }\nimport\n"C"|' g3group.go \
  $'package main\n\nimport (\n\t"unsafe" // see (docs)\n\t// static int fv_g3(int a) { return a + 1; }\n\t"C"\n)\n\nvar _ = unsafe.Sizeof(0)' \
  'risk.go:|g3group.go:|not the exact line import "C"|inside a grouped import'
# (g4) an include whose name is also a file in the package directory: it resolves to that file (the package directory
# is searched first), whose C code would be compiled uninstrumented (with the check removed, this case builds and PASSes)
e94 g4 c94e_shadowinclude 's|^import "C"$|// #include <fvshadow.x>\nimport "C"|' fvshadow.x \
  'static int fv_shadow(void) { return 1; }' \
  'risk.go:|#include <fvshadow.x> resolves to a file in the package directory|its C code would be compiled uninstrumented'
if on f; then
# (f) an archive that defines a libFuzzer hook (the fuzzer would use the Go code's own mutator)
V="$OUT/c94f-impl"; variant "$V" 's|^// Production|// c94 (f). Production|' || se+="(f) variant not made; "
printf '\n// LLVMFuzzerCustomMutator would replace libFuzzer'"'"'s mutator (c94 (f)).\n//\n//export LLVMFuzzerCustomMutator\nfunc LLVMFuzzerCustomMutator(data unsafe.Pointer, size, maxSize uint64, seed uint32) uint64 { return size }\n' >> "$V/risk.go" \
  || se+="(f) the hook not written; "
gorun c94f_hook "$V" FV_NO_CLASSIFY=1 -- --runs 1000; rc=$?; j="$OUT/c94f_hook/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("defines libFuzzer or sanitizer hooks") and contains("LLVMFuzzerCustomMutator")' "$j" > /dev/null; } || r+="(f) exit=$rc $(verdict_of "$j"); "
fi
if on f2; then
# (f2) a sanitizer hook (LeakSanitizer would be switched off for the whole fuzz process)
V="$OUT/c94f2-impl"; variant "$V" 's|^// Production|// c94 (f2). Production|' || se+="(f2) variant not made; "
printf '\n// __lsan_is_turned_off would switch LeakSanitizer off (c94 (f2)).\n//\n//export __lsan_is_turned_off\nfunc __lsan_is_turned_off() int32 { return 1 }\n' >> "$V/risk.go" \
  || se+="(f2) the hook not written; "
gorun c94f2_hook "$V" FV_NO_CLASSIFY=1 -- --runs 1000; rc=$?; j="$OUT/c94f2_hook/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("defines libFuzzer or sanitizer hooks") and contains("__lsan_is_turned_off")' "$j" > /dev/null; } || r+="(f2) exit=$rc $(verdict_of "$j"); "
fi
if on f3; then
# (f3) a weak sanitizer hook defined by the Go code (it would replace the sanitizer runtime's own)
V="$OUT/c94f3-impl"; variant "$V" 's|^// Production|// c94 (f3). Production|' || se+="(f3) variant not made; "
printf '\n// __sanitizer_report_error_summary would replace the sanitizer runtime'"'"'s weak hook (c94 (f3)).\n//\n//export __sanitizer_report_error_summary\nfunc __sanitizer_report_error_summary(s *C.char) {}\n' >> "$V/risk.go" \
  || se+="(f3) the hook not written; "
gorun c94f3_hook "$V" FV_NO_CLASSIFY=1 -- --runs 1000; rc=$?; j="$OUT/c94f3_hook/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("defines libFuzzer or sanitizer hooks") and contains("__sanitizer_report_error_summary")' "$j" > /dev/null; } || r+="(f3) exit=$rc $(verdict_of "$j"); "
fi
if on f4; then
# (f4) libFuzzer's weak __msan_unpoison, which libFuzzer calls on every input before the target sees it whenever it is
# defined (a hook that rewrote each input and put it back would hide inputs from the comparison)
V="$OUT/c94f4-impl"; variant "$V" 's|^// Production|// c94 (f4). Production|' || se+="(f4) variant not made; "
printf '\n// __msan_unpoison would be called by libFuzzer on every input (c94 (f4)).\n//\n//export __msan_unpoison\nfunc __msan_unpoison(p unsafe.Pointer, n C.size_t) {}\n' >> "$V/risk.go" \
  || se+="(f4) the hook not written; "
gorun c94f4_hook "$V" FV_NO_CLASSIFY=1 -- --runs 1000; rc=$?; j="$OUT/c94f4_hook/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("defines libFuzzer or sanitizer hooks") and contains("__msan_unpoison")' "$j" > /dev/null; } || r+="(f4) exit=$rc $(verdict_of "$j"); "
fi
if on f5; then
# (f5) a C name that is neither the binding's (binding.hpp declares FvRiskStep and the fv_risk_* functions) nor the
# cgo runtime's: the allowlist refuses it, whatever its name
V="$OUT/c94f5-impl"; variant "$V" 's|^// Production|// c94 (f5). Production|' || se+="(f5) variant not made; "
printf '\n// FvExtraName is exported, but the binding does not declare it (c94 (f5)).\n//\n//export FvExtraName\nfunc FvExtraName() int32 { return 0 }\n' >> "$V/risk.go" \
  || se+="(f5) the export not written; "
gorun c94f5_export "$V" FV_NO_CLASSIFY=1 -- --runs 1000; rc=$?; j="$OUT/c94f5_export/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("defines C names that are neither the binding") and contains("FvExtraName")' "$j" > /dev/null; } || r+="(f5) exit=$rc $(verdict_of "$j"); "
fi
if on a2; then
# (a2) the pin cannot be overridden: a site file exporting another FV_GO_TREE_SHA256 changes nothing (pins.env assigns
# the literal after the site file and the caller's exports); the run PASSes against the literal pin
if hcopy "$OUT/c94a2-harness" "export FV_GO_TREE_SHA256=$(printf '0%.0s' {1..64})"; then
  GORUN_H="$OUT/c94a2-harness" gorun c94a2_site_pin "$G/impl" FV_NO_CLASSIFY=1 -- --runs 1000; rc=$?; j="$OUT/c94a2_site_pin/run/fuzz.json"
  { [ $rc -eq 0 ] && jq -e --arg t "$FV_GO_TREE_SHA256" '.verdict == "PASS" and .env.trees.go.pinned == $t and .env.trees.go.match == "yes"
        and .env.values.FV_GO_TREE_SHA256 == $t and (.env.overrides | length) == 0' "$j" > /dev/null; } \
    || r+="(a2) exit=$rc $(verdict_of "$j") pinned=$(jq -r .env.trees.go.pinned "$j" 2>/dev/null | cut -c1-12); "
else se+="(a2) harness copy failed; "; fi
fi
se+="$GSE"
if [ -n "$se" ]; then
  echo "c94_go_pins ERROR setup: ${se}${r:+ also: $r}"; fails=1
elif [ -n "$SEL" ] && [ -n "$r" ]; then
  echo "c94_go_pins WRONG $r"; fails=1
elif [ -n "$SEL" ]; then
  echo "c94_go_pins ERROR only the cases [$SEL] were run (FV_GO_CASES) and they pass: no verdict without all cases"; fails=1
elif [ -z "$r" ]; then
  echo "c94_go_pins OK (d) a directory replacement outside: $(verdict_of "$OUT/c94d_replace/run/fuzz.json" | cut -c1-90); (e1)-(e9), (g1)-(g4) a .c file, C code in the preamble, a libfuzzer-only file, a .syso, and C code behind a trailing comment, a semicolon, a parenthesised import, a block comment, an absolute include, a block comment above the // lines or on the line above, import and \"C\" on separate lines and a group cut short by a commented \")\", an include that resolves to a package file: each refused before the build by the go source check; (f)-(f4) LLVMFuzzerCustomMutator, __lsan_is_turned_off, __sanitizer_report_error_summary, __msan_unpoison in the archive, (f5) an export the binding does not declare: ERROR; (a2) a site-file FV_GO_TREE_SHA256 changes nothing: PASS on the literal pin; (a) toolchain tree differs from the pin: ERROR before any build ($(jq -r '.detail | .[0:80]' "$OUT/c94a_tree_pin/run/fuzz.json")); (b) an import not vendored: ERROR, nothing downloaded, also with GOPROXY/GOFLAGS/GOTOOLCHAIN exported; (c) go 1.99.0 in go.mod with GOTOOLCHAIN=auto exported: ERROR ($(grep -m1 -oE 'requires go >= [0-9.]+[^)]*\)' "$OUT/c94c_newer_go/run/fuzz.log" | cut -c1-80)), no toolchain fetched"
else
  echo "c94_go_pins WRONG $r"; fails=1
fi
fi

# --- c95 ---
if only c95_go_coverage; then
V="$OUT/c95-impl"
if ! variant "$V" 's|^\tswitch op % 4 {$|\tif q == 0x5EED5EED5EED5EED \&\& op%4 == 1 { // c95: only Go code compares q with this\n\t\ts.Last = 2\n\t\treturn s\n\t}\n\tswitch op % 4 {|'; then
  echo "c95_go_coverage ERROR setup: variant not made"; fails=1
else
GSE=""; FV_NO_CLASSIFY=1 gorun c95_go_coverage "$V" -- --runs 20000000 --time 3600; rc=$?; j="$OUT/c95_go_coverage/run/fuzz.json"
m95=$(mm c95_go_coverage)   # captured first: under pipefail, "mm | grep -q" could read a match as a failure (SIGPIPE)
if [ -n "$GSE" ]; then
  echo "c95_go_coverage ERROR setup: $GSE"; fails=1
elif [ $rc -eq 1 ] && jq -e '.detail | contains("oracle/implementation mismatch")' "$j" > /dev/null && [[ "$m95" == *'q=6840227782638526189'* ]]; then
  echo "c95_go_coverage OK the Go-only branch (q == 0x5EED5EED5EED5EED) was reached after $(execs c95_go_coverage) executions (budget 20,000,000): FAIL $(mm c95_go_coverage)"
else
  echo "c95_go_coverage WRONG exit=$rc $(jq -c '{verdict, detail, stats}' "$j" 2>/dev/null | cut -c1-250)"; fails=1
fi
fi
fi

# --- c150 ---
if only c150_go_caller_env; then
r=""; ok=""; se=""; GSE=""
MARK=fvc150planted
GFL="-ldflags=-X=main.plantedLast=$MARK"
# The implementation with the planted variable: unset (the harness's build), it is the correct implementation.
P150="$OUT/c150-impl"
variant "$P150" 's|^\treturn s$|\tif plantedLast != "" { // c150: set only by -ldflags=-X=main.plantedLast=...\n\t\ts.Last = 7\n\t}\n\treturn s|' || se+="variant not made; "
printf '\n// plantedLast is empty unless the linker sets it (c150).\nvar plantedLast string\n' >> "$P150/risk.go" || se+="the planted variable not written; "
# Markers that no path of this control holds: FVC150 tokens (directories, files) and the planted value.
c150_dirs() { # c150_dirs C: the caller's Go directories, empty, and a module elsewhere for the go.work files
  { rm -rf "${1:?}" && mkdir -p "$1/FVC150modcache" "$1/FVC150gopath" "$1/FVC150gocache" "$1/home/.config/go" "$1/FVC150elsewhere" \
    && printf 'module elsewhere\n\ngo 1.27\n' > "$1/FVC150elsewhere/go.mod" && printf 'go 1.27\n\nuse ./FVC150elsewhere\n' > "$1/FVC150gowork.work"; } \
    || se+="the caller directories $(basename "$1") could not be made; "
}
c150_stray() { # c150_stray C: what Go wrote into the caller's Go directories (its module, build and telemetry places)
  find "$1/FVC150modcache" "$1/FVC150gopath" "$1/FVC150gocache" "$1/home/.config/go/telemetry" "$1/home/go" "$1/home/.cache/go-build" \
    "$1/FVC150xdg/go" -mindepth 0 2>/dev/null | grep -vxE "$1/FVC150(modcache|gopath|gocache)" | head -3 | tr '\n' ' '
}
c150_check() { # c150_check LABEL ID C EXIT: PASS, own settings, nothing planted recorded or used, the caller's Go directories empty
  local l="$1" id="$2" c="$3" rcx="$4" j="$OUT/$2/run/fuzz.json" rd="$OUT/$2/run" stray
  stray=$(c150_stray "$c")
  if [ "$rcx" -eq 0 ] && jq -e '.verdict == "PASS"' "$j" > /dev/null 2>&1 && go_env_own "$j" \
     && ! grep -qE "$MARK|FVC150|127\.0\.0\.1:9" "$j" && ! grep -qE "$MARK|FVC150|127\.0\.0\.1:9" "$rd/fuzz.log" && [ -z "$stray" ]; then
    ok+="($l) PASS; "
  else
    r+="($l) exit=$rcx [$(jq -r '.detail // ""' "$j" 2>/dev/null | cut -c1-110)] go_env=$(jq -c '.go.go_env | {GOFLAGS, GOPROXY, GOWORK, GOENV, GOPATH, GOMODCACHE}' "$j" 2>/dev/null | cut -c1-200) stray=[$stray]; "
  fi
}
# (a) exported by the caller
C="$OUT/c150a-caller"; c150_dirs "$C"
printf 'GOFLAGS=%s\n' "$GFL" > "$C/FVC150goenv" || se+="(a) the GOENV file not written; "
gorun c150a_exported "$P150" FV_NO_CLASSIFY=1 GOFLAGS="$GFL" GOPROXY=http://127.0.0.1:9 GOMODCACHE="$C/FVC150modcache" GOPATH="$C/FVC150gopath" \
  GOCACHE="$C/FVC150gocache" GOENV="$C/FVC150goenv" GOTOOLCHAIN=auto -- --runs 20000; rc=$?
c150_check a c150a_exported "$C" $rc
# (b) a go/env file under the caller's HOME (FV_ROOT given explicitly: the harness's tree is not under that HOME)
C="$OUT/c150b-caller"; c150_dirs "$C"
printf 'GOFLAGS=%s\nGOMODCACHE=%s\nGOPATH=%s\nGOPROXY=http://127.0.0.1:9\n' "$GFL" "$C/FVC150modcache" "$C/FVC150gopath" > "$C/home/.config/go/env" || se+="(b) the go/env file not written; "
gorun c150b_home_goenv "$P150" FV_NO_CLASSIFY=1 HOME="$C/home" FV_ROOT="$FV_ROOT" -- --runs 20000; rc=$?
c150_check b c150b_home_goenv "$C" $rc
# (c) a go.work in the implementation's parent directory
C="$OUT/c150c-caller"; c150_dirs "$C"; { rm -rf "${C:?}/impl" && cp -r "$P150" "$C/impl" && cp "$C/FVC150gowork.work" "$C/go.work"; } || se+="(c) the implementation or go.work copy failed; "
gorun c150c_parent_gowork "$C/impl" FV_NO_CLASSIFY=1 -- --runs 20000; rc=$?
c150_check c c150c_parent_gowork "$C" $rc
# (d) a go.work named by an exported GOWORK
C="$OUT/c150d-caller"; c150_dirs "$C"
gorun c150d_exported_gowork "$P150" FV_NO_CLASSIFY=1 GOWORK="$C/FVC150gowork.work" -- --runs 20000; rc=$?
c150_check d c150d_exported_gowork "$C" $rc
# (e) the site file exports XDG_CONFIG_HOME: the clean re-exec keeps a site export; only the go command's env -i keeps it
# from Go (which would write its telemetry there)
C="$OUT/c150e-caller"; c150_dirs "$C"; mkdir -p "$C/FVC150xdg" || se+="(e) the XDG directory not made; "
if hcopy "$OUT/c150e-harness" "export XDG_CONFIG_HOME=$C/FVC150xdg"; then
  GORUN_H="$OUT/c150e-harness" gorun c150e_site_xdg "$P150" FV_NO_CLASSIFY=1 -- --runs 20000; rc=$?
  c150_check e c150e_site_xdg "$C" $rc
else se+="(e) harness copy failed; "; fi
# (f) the site file exports Go settings: refused before any build, each named
C="$OUT/c150f-caller"; c150_dirs "$C"
if hcopy "$OUT/c150f-harness" "export GOFLAGS=$GFL" "export GOEXPERIMENT=fvc150planted" "export CGO_CFLAGS=-DFV_PLANT" \
     "export GODEBUG=panicnil=1" "export GOTRACEBACK=none"; then
  GORUN_H="$OUT/c150f-harness" gorun c150f_site_go "$P150" FV_NO_CLASSIFY=1 -- --runs 20000; rc=$?; j="$OUT/c150f_site_go/run/fuzz.json"
  if [ $rc -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | contains("exported in the gate'"'"'s environment") and contains("GODEBUG")
       and contains("GOTRACEBACK") and contains("GOFLAGS") and contains("GOEXPERIMENT") and contains("CGO_CFLAGS"))' "$j" > /dev/null \
     && [ ! -e "$OUT/c150f_site_go/run/go" ] && [ ! -e "$OUT/c150f_site_go/run/build" ]; then
    ok+="(f) ERROR before any build ($(jq -r '.detail | .[0:110]' "$j")); "
  else
    r+="(f) exit=$rc $(verdict_of "$j"); "
  fi
else se+="(f) harness copy failed; "; fi
se+="$GSE"
if [ -n "$se" ]; then
  echo "c150_go_caller_env ERROR setup: ${se}${r:+ also: $r}"; fails=1
elif [ -z "$r" ]; then
  echo "c150_go_caller_env OK ${ok}the planted linker flag never applied (it would answer every step wrong), go_env the run's own (GOFLAGS empty, GOPROXY off, GOWORK off, GOENV empty, GOPATH/GOMODCACHE/GOCACHE under the run), nothing planted in fuzz.json or fuzz.log, the caller's Go directories untouched"
else
  echo "c150_go_caller_env WRONG $r"; fails=1
fi
fi
exit $fails
