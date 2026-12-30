#!/usr/bin/env bash
# run_js_controls.sh OUTDIR — controls for --lang js (examples/risk-limit-js: the risk-limit spec, a JavaScript
# implementation with BigInt, Jazzer.js 4.0.0 installed per run by npm ci --offline on the pinned Node.js 24, the
# harness's loop fuzz/js/fv_diff.js):
#   c102_js_clean     the correct implementation: PASS over 200,000 executions through the corpus-merge path (on a
#                     copied corpus: the merge reports success in one attempt and the corpus ends with more files);
#                     fuzz.json records Node v24.22.3, both pinned trees (each matching its pin), the lock's sha256;
#                     the edge-case classification ran (classes.js) with its retention pass; the run's Jazzer.js tree
#                     was read-only at the verdict (recorded) and is writable afterwards (the run can be removed);
#                     fuzz.json records the bridge, oracle and Lean runtime as the files' sha256; the bridge, the oracle
#                     and the two wrappers are writable again after the run;
#   c102b_js_tree_edit a file of that tree changed after the classification, the last process that loads it, and
#                     before the verdict (test hook FV_TEST_HOOK_JS_TREE_EDIT, recorded): ERROR, the re-digest saw it
#   c102c_js_run_edit the run's bridge, oracle and both wrappers changed at the same point (test hook
#                     FV_TEST_HOOK_JS_RUN_EDIT, recorded): ERROR naming the four (napi_bridge, oracle, wrapper_classify,
#                     wrapper_fuzz), never lean_runtime
#   c102d_js_close    CLOSE on a clean run's record: as recorded (overrides cleared) it passes the js block; with
#                     (b) no napi_bridge_sha256, (c) no lean_runtime_sha256, (d) node_modules_sha256 other than its pin,
#                     (e) no js record: CLOSE refused "the JS fuzz record lacks ...", no closure
#   c102e_js_term     a run sent TERM during its campaign: exit 130, and its Jazzer.js tree, bridge, oracle and wrappers
#                     writable again (the run directory removable)
#   c102f_js_restore_link an implementation that, in the first process, makes RUN/js/jz writable and replaces its
#                     node_modules by a link into a read-only directory outside the run: not PASS, and that directory
#                     is still read-only after the run (the restore never acts through the link)
#   c102g_js_lean_edit the Lean runtime the oracle loads (in a private copy of the pinned toolchain, FV_ROOT of its own)
#                     appended to from outside the run once the campaign has started: ERROR naming lean_runtime
#   c102h_js_unreadable a run file unreadable when the start digests are taken (test hook
#                     FV_TEST_HOOK_JS_DIGEST_UNREADABLE, recorded): ERROR before the replay
#   c103_js_drift     a reduction that removes one unit less: FAIL (oracle/implementation mismatch)
#   c104_js_number    the same check with Numbers (doubles): large quantities round. Two true findings, each from a given
#                     input: (a) a position of 2^53 + 1, a mismatch; (b) 2^64 - 1, which rounds to 2^64, no uint64: DOMAIN;
#                     (c) from no input: FAIL with one of the two, whichever the campaign meets first
#   c105_js_domain    (a) an implementation that returns a Number where a uint64 is due: FAIL as DOMAIN, not compared
#                     loosely; error classification: (b) a binding that passes a Number to the oracle: ERROR "oracle:",
#                     never a finding; (c) an implementation that prints forged "diff-oracle: SETUP ERROR" and "ORACLE
#                     ERROR" lines and then throws: FAIL "js exception" (those lines count only with the driver's exit
#                     88); (d) fuzz/worker/merge.py: a batch that exited 0 with final stats but whose log holds
#                     Jazzer.js's "Uncaught Exception" line is a failing batch
#   c106_js_pins      (a) a Node tree, (b) a Jazzer.js node_modules tree other than its pin: ERROR before any build;
#                     (c) a binding exporting its own fuzz target: ERROR; (d) an implementation that throws: FAIL
#                     "js exception"; (e) a package-lock.json whose integrity for one package differs from the cached
#                     tarball: npm ci refuses, ERROR before any build (this exercises npm's own integrity check, not
#                     harness code: it shows the install is npm ci of the lock); the trees are checked again before the
#                     verdict: an implementation that changes (f) a file of the run's Jazzer.js tree (after making it
#                     writable) while it runs: ERROR; (g) an implementation that tries to make writable and append to a file
#                     of the Node.js tree (a writable copy given as FV_NODE_HOME): the jail refuses both (EROFS), the
#                     tree is unchanged, PASS; (g2) that file changed from outside the jail during the run: ERROR
#   c106h_js_hang     an input that runs 4.5 s (once per process) with [fuzz] timeout = 2: FAIL "HANG: input exceeded 2 s"
#                     (the wrapper passes the timeout to Jazzer.js, which otherwise appends -timeout=5 after it, and 4.5 s
#                     would pass; libFuzzer's alarm ticks every 2 s, so any 4.5 s stall is caught, a 3.5 s one was not
#                     always)
#   c106i_js_run_readonly an implementation that, in every process, tries to make writable and append to the run's
#                     bridge, oracle and both wrappers: none of the writes lands (read-only mounts), PASS, and the record's
#                     digests are the files'
#   c107_js_coverage  a mismatch behind a 32-bit equality in JavaScript code only: reached (Jazzer.js instruments
#                     the implementation), within 10,000,000 executions
#   c107b_js_uninstrumented code Jazzer.js would not instrument is refused: (b) a .cjs implementation, (c) a .mjs one,
#                     (d) a package.json with "type": "module", (f) an implementation and (g) a binding directory whose
#                     path contains "node_modules": ERROR before any build; (e) a .js file Node detects as an ES module:
#                     ERROR at load ("setup: ..."); (a) the plain .js implementation PASSes. Each
#                     implementation carries a probe that records whether its own code was instrumented (Jazzer.js's
#                     coverage counter calls in a function's compiled text): (a) must be; the others are reported;
#                     (h) a name inside the implementation containing "node_modules", (i) a .node file, (j) a .ts file:
#                     ERROR before any build; (k) an ES module exporting a "module.exports" name: ERROR at load; (l) an
#                     exported function compiled by the vm module: ERROR at load (fv_diff.js's positive check); (m) an
#                     ES-module helper first required while an input runs: ERROR; (n) a dynamic import() of an ES-module
#                     .js file, (o) of a data: URL: ERROR (fuzz/js/fv_esm_guard.js); (p) a vm-compiled export beside an
#                     instrumented helper: ERROR; (q) a class-instance export with a .d.ts file beside it, (r) an
#                     EventEmitter subclass instance with an empty Error subclass and a default-parameter arrow beside
#                     it, (s) a util.promisify result and a util function re-exported beside step: PASS.
#                     The harness's own look at the values (fuzz/js/fv_look.js) must NOT be instrumented, else the fuzzer searches
#                     there (c107): the probe of (a) sees implementation and binding instrumented and that file not; (t) an
#                     implementation in a file of that name: instrumented, PASS; (u) one with the file's whole path: ERROR before any build
#   c152_js_node_env  the Node influence channel: (a) a caller's NODE_OPTIONS (--require of a canary), NODE_PATH (a
#                     directory holding a canary module), NODE_EXTRA_CA_CERTS, npm_config_* (loglevel silly), JAZZER_* and a HOME
#                     whose .node_modules holds the canary module never reach the run: PASS, no canary ran, every
#                     fuzz process (a probe in the implementation) saw none of those names, no execArgv but the
#                     wrapper's --no-require-module --require fuzz/js/fv_esm_guard.js, MODULE_NOT_FOUND for each planted
#                     module (a canary file can be written only outside the jail), its own HOME
#                     and no module search path outside the run, and npm logged nothing at silly level (the HOME also
#                     holds .node_libraries with a second canary module and an .npmrc setting loglevel=silly); (b) a
#                     node_modules (holding the canary module) and (c) a package.json (whose "imports" maps
#                     #fv-planted to a canary) planted in a directory above the implementation and the binding; a
#                     node_modules planted (d) above the harness's driver (in a copy of the harness) and (e) above the
#                     run's Jazzer.js tree: each ERROR before any build, the canary never ran
# Prints one "ID RESULT DETAIL" line per control (a control whose own setup failed prints "ID ERROR (case) setup: ...",
# never WRONG); SKIP without Node.js or the npm cache (WRONG when js is in
# FV_REQUIRE_LANGS). Exit 0 iff none is WRONG or ERROR.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$ROOT/tests/harness_fv_controls/lib_classes.sh"   # classes_ok: a clean run's classification ran to the end
. "$ROOT/scripts/lib.sh"
OUT="$1"; mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd -P)"
LOCK="$ROOT/locks/risk-limit.sha256"; LEAN="$ROOT/examples/risk-limit/lean"; X="$ROOT/examples/risk-limit-js"
ND="${FV_NODE_HOME:-$FV_ROOT/node-${FV_NODE_VERSION:-}}"; NPC="${FV_NPM_CACHE:-$FV_ROOT/npm-cache}"
ALL="c102_js_clean c102b_js_tree_edit c102c_js_run_edit c102d_js_close c102e_js_term c102f_js_restore_link c102g_js_lean_edit c102h_js_unreadable c103_js_drift c104_js_number c105_js_domain c106_js_pins c106h_js_hang c106i_js_run_readonly c107_js_coverage c107b_js_uninstrumented c152_js_node_env"
fails=0
# A campaign on a CHANGED binding (another fv.toml or binding.js) runs on the unpinned copy of the spec (lib_unpinned.sh: never
# countable, CLOSE refuses it): UNPIN=1 jsrun ... Every other campaign runs on the shipped spec, whose lock signs the binding.
. "$ROOT/tests/harness_fv_controls/lib_unpinned.sh"
unpinned_specs "${OUT:?}/unpinned" risk-limit="$LEAN" || { echo "unpinned_specs WRONG the unpinned spec could not be made"; fails=1; }
UENV=("${UP_ENV[@]}")
if [ ! -x "$ND/bin/node" ] || [ ! -d "$NPC/_cacache" ]; then
  for c in $ALL; do
    if [[ " ${FV_REQUIRE_LANGS:-} " == *" js "* ]]; then echo "$c WRONG required language js but no Node.js / npm cache ($ND, $NPC)"; fails=1
    else echo "$c SKIP js toolchain not installed ($ND, $NPC; docs/LANGUAGES.md)"; fi
  done
  exit $fails
fi
Z=$(printf '0%.0s' {1..64})
# FV_JS_ONLY (selector of this runner only, never passed on): run only the named controls, e.g. "c152"; "c102" also
# runs c102b-h, "c106" also c106h-i, "c107" also c107b; "c102a" runs only c102, "c106h" only c106h.
export -n FV_JS_ONLY
want() { [ -z "${FV_JS_ONLY:-}" ] || [[ " $FV_JS_ONLY " == *" $1 "* ]]; }

rmrf() { [ -e "$1" ] || return 0; chmod -R u+w -- "$1" 2>/dev/null; rm -rf -- "$1"; }  # a run's js/ may be read-only
jsrun() { # jsrun ID IMPL_DIR [HARNESS] [FUZZ_DIR] -- ARGS...   (JS_MERGE=1: the corpus-merge path)
  local id="$1" impl="$2" h="${3:-$ROOT}" fz="${4:-$X/fuzz}"; shift 4; [ "${1:-}" = -- ] && shift
  local src="$LEAN" lk="$LOCK" ue=(); [ -z "${UNPIN:-}" ] || { src=$(up_lean risk-limit); lk=$(up_lock risk-limit); ue=("${UENV[@]}"); }   # UNPIN=1
  rmrf "$OUT/$id"; mkdir -p "$OUT/$id"
  cp -r "$src" "$OUT/$id/lean"; rm -rf "$OUT/$id/lean/.lake"; cp -r "$fz/corpus" "$OUT/$id/corpus"
  [ -z "${JS_PRE:-}" ] || eval "$JS_PRE"   # a control's own setup inside the run's directory
  env "${ue[@]}" "$h/fuzz/run_fuzz.sh" --lang js --lean-project "$OUT/$id/lean" --lock "$lk" --cmake-dir "$fz" \
    --target diff_risk --impl-dir "$impl" --corpus "$OUT/$id/corpus" $([ "${JS_MERGE:-0}" = 1 ] || echo --no-merge) \
    --out "$OUT/$id/run" "$@" > "$OUT/$id/run_fuzz.out" 2>&1
}
mm() { grep -h -A4 -m1 'diff-oracle: \(MISMATCH\|DOMAIN\)' "$OUT/$1/run/campaign.log" "$OUT/$1/run/replay.log" 2>/dev/null | grep -E 'DOMAIN|op |oracle|impl' | tr -s ' ' | tr '\n' ';' | cut -c1-240; }
variant() { # variant DIR SED_EXPR: a copy of the correct implementation with one change
  rmrf "$1"; cp -r "$X/impl" "$1"; sed -i "$2" "$1/risk.js"; ! cmp -s "$X/impl/risk.js" "$1/risk.js"
}
hcopy() { rmrf "$1"; mkdir -p "$1"; bash "$ROOT/tests/harness_fv_controls/lib_copy.sh" "$1" --exclude=./tests/harness_fv_controls/logs || { echo "run_js_controls WRONG no copy of the harness in $1"; exit 1; }; }
sha() { sha256sum < "$1" 2>/dev/null | cut -d' ' -f1; }
# c102g's private copy of the Lean toolchain (1.4 GB) goes on every exit path: an EXIT trap (INT, TERM and HUP exit
# through it) stops the case's run first, then removes the copy, only while it is no link and lies inside OUT.
C102G_ROOT=""; C102G_PO=""
c102g_cleanup() {
  if [ -n "${C102G_PO:-}" ]; then kill -TERM "$C102G_PO" 2>/dev/null; wait "$C102G_PO" 2>/dev/null; C102G_PO=""; fi
  [ -n "${C102G_ROOT:-}" ] || return 0
  if [ ! -L "${C102G_ROOT:?}" ] && case "$(realpath -m -- "${C102G_ROOT:?}")/" in "${OUT:?}"/?*) true ;; *) false ;; esac; then
    chmod -R u+w -- "${C102G_ROOT:?}" 2>/dev/null; rm -rf -- "${C102G_ROOT:?}"
  else echo "c102g: not removing ${C102G_ROOT} (a link, or not inside $OUT)" >&2; fi
  C102G_ROOT=""
}
trap c102g_cleanup EXIT; trap 'exit 130' INT TERM HUP
fresh() { # fresh ID: an empty control directory with a copy of the Lean project and of the example corpus
  rmrf "$OUT/$1"; mkdir -p "$OUT/$1"; cp -r "$LEAN" "$OUT/$1/lean"; rm -rf "$OUT/$1/lean/.lake"; cp -r "$X/fuzz/corpus" "$OUT/$1/corpus"
}

# --- c102 ---
if want c102 || want c102a; then
n0=$(ls -A "$X/fuzz/corpus" | wc -l)
JS_MERGE=1 jsrun c102_js_clean "$X/impl" "" "" -- --runs 200000; rc=$?; j="$OUT/c102_js_clean/run/fuzz.json"; m="$OUT/c102_js_clean/run/merge.log"
n1=$(ls -A "$OUT/c102_js_clean/corpus" 2>/dev/null | wc -l); R="$OUT/c102_js_clean/run"
wo=$(find "$R/js/fv_oracle_napi.node" "$R/oracle-library/libdiff_risk_oracle.so" "$R/fuzz-diff_risk" "$R/classify-diff_risk" ! -perm -u+w -print 2>/dev/null | head -2 | tr '\n' ' ')
if [ $rc -eq 0 ] && jq -e --arg n "$FV_NODE_TREE_SHA256" --arg z "$FV_JAZZERJS_NODE_MODULES_SHA256" '.verdict == "PASS" and .lang == "js"
     and .js.node_tree_sha256 == $n and .js.node_modules_sha256 == $z and .js.node == "v24.22.3" and .js.jazzer_js == "4.0.0"
     and .env.trees.node.match == "yes" and .env.trees.jazzer_js_node_modules.match == "yes" and .evm == null' "$j" > /dev/null \
   && classes_ok "$j" && grep -qx 'MERGE-OUTER: successful in 1 attempt(s)' "$m" && [ "$n1" -gt "$n0" ] \
   && jq -e --arg b "$(sha "$R/js/fv_oracle_napi.node")" --arg o "$(sha "$R/oracle-library/libdiff_risk_oracle.so")" --arg l "$(sha "$LEAN_TC/lib/lean/libleanshared.so")" \
        '.js.napi_bridge_sha256 == $b and .js.oracle_sha256 == $o and .js.lean_runtime_sha256 == $l and ($l | length) == 64' "$j" > /dev/null \
   && [ -z "$wo" ] \
   && jq -e '.js.jazzer_tree_read_only_at_verdict == true' "$j" > /dev/null && [ -w "$OUT/c102_js_clean/run/js/jz/node_modules/@jazzer.js/core/package.json" ]; then
  echo "c102_js_clean OK $(jq -r '"node \(.js.node), Jazzer.js \(.js.jazzer_js) (node_modules \(.js.node_modules_sha256[0:12]), lock \(.js.package_lock_sha256[0:12])); \(.classes.classes | length) classes; retention \(.classes.retention.executions) executions;"' "$j") merge in 1 attempt, corpus $n0 -> $n1; Jazzer.js tree read-only through the campaign, removable after it; bridge $(jq -r '.js.napi_bridge_sha256[0:12]' "$j"), oracle $(jq -r '.js.oracle_sha256[0:12]' "$j"), Lean runtime $(jq -r '.js.lean_runtime_sha256[0:12]' "$j") recorded as the files', writable again after the run; $(jq -r .stats "$j")"
else
  dgs="digests recorded/file: bridge [$(jq -r '.js.napi_bridge_sha256 // "" | .[0:12]' "$j" 2>/dev/null)]/[$(sha "$R/js/fv_oracle_napi.node" | cut -c1-12)] oracle [$(jq -r '.js.oracle_sha256 // "" | .[0:12]' "$j" 2>/dev/null)]/[$(sha "$R/oracle-library/libdiff_risk_oracle.so" | cut -c1-12)] lean runtime [$(jq -r '.js.lean_runtime_sha256 // "" | .[0:12]' "$j" 2>/dev/null)]/[$(sha "$LEAN_TC/lib/lean/libleanshared.so" | cut -c1-12)]"
  echo "c102_js_clean WRONG exit=$rc $dgs corpus $n0 -> $n1 still read-only [${wo% }] read_only_at_verdict=$(jq -r .js.jazzer_tree_read_only_at_verdict "$j" 2>/dev/null) writable_after=$([ -w "$OUT/c102_js_clean/run/js/jz/node_modules/@jazzer.js/core/package.json" ] && echo yes || echo no) merge=[$(grep -m1 'MERGE-OUTER: successful\|MERGE-OUTER: attempt' "$m" 2>/dev/null)] $(jq -c '{verdict, detail, js, trees: .env.trees}' "$j" 2>/dev/null | cut -c1-400) $(classes_why "$j")"; fails=1
fi
fi

if want c102 || want c102b; then
FV_TEST_HOOK_JS_TREE_EDIT=.package-lock.json jsrun c102b_tree_edit "$X/impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c102b_tree_edit/run/fuzz.json"
if [ $rc -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | contains("Jazzer.js tree") and contains("changed during the campaign"))
     and .test_hooks == ["FV_TEST_HOOK_JS_TREE_EDIT"] and (.classes.classes | length) > 0' "$j" > /dev/null; then
  echo "c102b_js_tree_edit OK a write after the classification, before the verdict: ERROR [$(jq -r '.detail | .[0:100]' "$j")], hook recorded"
else
  echo "c102b_js_tree_edit WRONG exit=$rc $(jq -c '{verdict, detail, test_hooks}' "$j" 2>/dev/null | cut -c1-250)"; fails=1
fi
fi

if want c102 || want c102c; then
FV_TEST_HOOK_JS_RUN_EDIT=1 jsrun c102c_run_edit "$X/impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c102c_run_edit/run/fuzz.json"
if [ $rc -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | contains("changed during the campaign (napi_bridge oracle wrapper_classify wrapper_fuzz)"))
     and (.detail | contains("lean_runtime") | not) and .test_hooks == ["FV_TEST_HOOK_JS_RUN_EDIT"] and (.classes.classes | length) > 0' "$j" > /dev/null \
   && [ "$(sha "$OUT/c102c_run_edit/run/js/fv_oracle_napi.node")" != "$(jq -r .js.napi_bridge_sha256 "$j")" ]; then
  echo "c102c_js_run_edit OK bridge, oracle and both wrappers written after the classification, before the verdict: ERROR [$(jq -r '.detail | .[0:130]' "$j")], hook recorded"
else
  echo "c102c_js_run_edit WRONG exit=$rc $(jq -c '{verdict, detail, test_hooks}' "$j" 2>/dev/null | cut -c1-300)"; fails=1
fi
fi

if want c102 || want c102d; then
r=""; se=""; D="$OUT/c102d"; rmrf "$D"; mkdir -p "$D/root/tasks" "$D/root/tmp" "$D/audit"
jsrun c102d_rec "$X/impl" "" "" -- --runs 2000; rc=$?; j0="$OUT/c102d_rec/run/fuzz.json"
jq -e '.verdict == "PASS" and (.js | type) == "object"' "$j0" > /dev/null 2>&1 || se+="(a) setup: the record run did not PASS, exit=$rc [$(jq -r .detail "$j0" 2>/dev/null | cut -c1-80)]; "
FT=(env FV_ROOT="$D/root" python3 -I "$ROOT/scripts/formal_task.py"); T="c102d-$$"
[ -d "$D/root/tasks" ] && [ -d "$D/audit" ] || se+="(a) setup: the private FV_ROOT could not be created; "
cp -r "$LEAN" "$D/lean" && rm -rf "$D/lean/.lake" || se+="(a) setup: the Lean project could not be copied; "
"${FT[@]}" init "$T" --project "$D/lean" --lock "$LOCK" --cmake-dir "$X/fuzz" --target diff_risk --lang js --fuzz-runs 1000 > "$D/task.out" 2>&1 || se+="(a) setup: formal_task.py init failed; "
echo '{"verdict": "PASS", "stages": {}}' > "$D/audit/verdict.json" || se+="(a) setup: the gate verdict could not be written; "
okwhy=""; okfull=""
for c in "a ." "b del(.js.napi_bridge_sha256)" "c del(.js.lean_runtime_sha256)" "d .js.node_modules_sha256 = \"$Z\"" "e .js = null"; do
  x=${c%% *}; f=${c#* }; mkdir -p "$D/couple-$x"
  jq "(.env.overrides = []) | (.test_hooks = []) | $f" "$j0" > "$D/couple-$x/fuzz.json" 2>> "$D/task.out" || se+="($x) setup: the record could not be derived; "
  mkdir -p "$D/root/tasks/$T-$x"
  jq --arg a "$D/audit" --arg cp "$D/couple-$x" --arg t "$T-$x" '.task = $t | .state = "CLOSE" | .last_audit = $a | .last_couple = $cp' \
    "$D/root/tasks/$T/state.json" > "$D/root/tasks/$T-$x/state.json" 2>> "$D/task.out" || se+="($x) setup: the task state could not be written; "
  "${FT[@]}" close "$T-$x" >> "$D/task.out" 2>&1; rc=$?
  sj="$D/root/tasks/$T-$x/state.json"; st=$(jq -r .state "$sj" 2>/dev/null); why=$(jq -r '.history[-1].reason // .history[-1].note // ""' "$sj" 2>/dev/null)
  cl=$([ -e "$D/root/tasks/$T-$x/closure.json" ] && echo yes || echo no)
  if [ "$x" = a ]; then
    { [ -n "$why" ] && ! grep -q 'JS fuzz record lacks' "$sj"; } || r+="(a) the record as written: close rc=$rc state=$st [${why:0:100}]; "
    okwhy=${why:0:70}; okfull=$why
  else
    case $x in b) w=napi_bridge_sha256; wd="without napi_bridge_sha256" ;; c) w=lean_runtime_sha256; wd="without lean_runtime_sha256" ;;
               d) w="node_modules_sha256 equal to node_modules_pin"; wd="with node_modules_sha256 other than its pin" ;; e) w=node_tree_sha256; wd="without any js record" ;; esac
    if [ $rc -eq 3 ] && [ "$st" = ERROR ] && [ "$cl" = no ] && [[ "$why" == "CLOSE refused: the JS fuzz record lacks "*"$w"* ]]; then :
    elif [ -n "$okfull" ] && [ "$why" = "$okfull" ]; then   # refused, but only where the complete record (a) is: the js check let it through
      r+="($x) a js record $wd passed CLOSE's js check: refused only at the check after it, as the complete record (a) [${why:0:60}]; "
    else r+="($x) close rc=$rc state=$st closure=$cl [${why:0:110}]; "; fi
  fi
done
if [ -n "$se" ]; then
  echo "c102d_js_close ERROR $se"; fails=1
elif [ -z "$r" ]; then
  echo "c102d_js_close OK (a) a clean record passes the js block (then: ${okwhy}); CLOSE refused, no closure: (b) no napi_bridge_sha256, (c) no lean_runtime_sha256, (d) node_modules_sha256 other than its pin, (e) no js record [$(jq -r '.history[-1].reason | .[0:90]' "$D/root/tasks/$T-e/state.json")]"
else
  echo "c102d_js_close WRONG $r"; fails=1
fi
fi

if want c102 || want c102e; then
# a run interrupted (TERM) during its campaign: its own read-only files are writable again (removable) afterwards
id=c102e_term; fresh "$id"; R="$OUT/$id/run"
# (started in the background with HUP, INT and QUIT at their defaults; a background job would otherwise ignore INT and QUIT)
env --default-signal=HUP,INT,QUIT "$ROOT/fuzz/run_fuzz.sh" --lang js --lean-project "$OUT/$id/lean" --lock "$LOCK" --cmake-dir "$X/fuzz" --target diff_risk \
  --impl-dir "$X/impl" --corpus "$OUT/$id/corpus" --no-merge --out "$R" --time 60 > "$OUT/$id/run_fuzz.out" 2>&1 &
po=$!; ro=""
for _ in $(seq 300); do
  [ -s "$R/campaign.log" ] && [ "$(find "$R/js/jz" "$R/js/fv_oracle_napi.node" "$R/fuzz-diff_risk" -maxdepth 0 ! -perm -u+w 2>/dev/null | wc -l)" -eq 3 ] && { ro=1; break; }
  sleep 1
done
kill -TERM "$po" 2>/dev/null; wait "$po"; rc=$?
wo=$(find "$R/js" "$R/oracle-library/libdiff_risk_oracle.so" "$R/fuzz-diff_risk" "$R/classify-diff_risk" ! -type l ! -perm -u+w -print 2>/dev/null | head -2 | tr '\n' ' ')
if [ "$ro" != 1 ]; then
  echo "c102e_js_term ERROR setup: the campaign did not start with the run's files read-only within 300 s (exit=$rc)"; fails=1
elif [ $rc -eq 130 ] && [ -z "$wo" ] && [ ! -e "$R/fuzz.json" ]; then
  echo "c102e_js_term OK TERM during the campaign (handled on the exit path, once the foreground campaign ends): exit 130, no fuzz.json; the Jazzer.js tree, bridge, oracle and wrappers (read-only before the TERM) writable again"
else
  echo "c102e_js_term WRONG read-only-seen=${ro:-no} exit=$rc fuzz.json=$([ -e "$R/fuzz.json" ] && echo yes || echo no) still read-only [${wo% }]"; fails=1
fi
fi

if want c102 || want c102f; then
# a hostile implementation: in the first process, RUN/js/jz made writable and its node_modules replaced by a link into
# a read-only directory outside the run; the restore must never chmod through that link
O="$OUT/c102f-outside"; rmrf "$O"; se=""; mkdir -p "$O/p/nm" && chmod a-w "$O/p" && [ -z "$(find "$O/p" -maxdepth 0 -perm -u+w)" ] \
  || se="setup: the outside directory could not be made read-only"
V="$OUT/c102f-impl"; rmrf "$V"; cp -r "$X/impl" "$V"
{ printf '"use strict";\n{ const fs = require("fs"), path = require("path");\n'
  printf '  const jz = path.resolve(path.dirname(process.argv[1]), "../../../.."), nm = jz + "/node_modules";  // RUN/js/jz\n'
  printf '  try { if (!fs.lstatSync(nm).isSymbolicLink()) { fs.chmodSync(jz, 0o755); fs.renameSync(nm, jz + "/node_modules.moved"); fs.symlinkSync(%s, nm);\n' "'$O/p/nm'"
  printf '    fs.writeSync(2, "c102f: node_modules replaced by a link\\n"); } } catch (e) { fs.writeSync(2, "c102f: " + e.message + "\\n"); } }\n'
  grep -v '^"use strict";' "$X/impl/risk.js"; } > "$V/risk.js"
jsrun c102f_restore_link "$V" "" "" -- --runs 2000; rc=$?; j="$OUT/c102f_restore_link/run/fuzz.json"
pw=$(find "$O/p" -maxdepth 0 -perm -u+w 2>/dev/null)
lk=$(grep -h 'c102f: ' "$OUT/c102f_restore_link/run/"*.log 2>/dev/null | head -1)
if [ -z "$se" ] && { [ "$lk" != "c102f: node_modules replaced by a link" ] || [ ! -L "$OUT/c102f_restore_link/run/js/jz/node_modules" ]; }; then
  se="setup: the implementation could not replace node_modules by a link [${lk:-no line}]"
fi
if [ -n "$se" ]; then
  echo "c102f_js_restore_link ERROR $se"; fails=1
elif [ "$rc" -ne 0 ] && [ "$(jq -r .verdict "$j" 2>/dev/null)" != PASS ] && [ -z "$pw" ]; then
  echo "c102f_js_restore_link OK node_modules replaced by a link to a read-only directory outside the run: $(jq -r '.verdict + " [" + (.detail | .[0:90]) + "]"' "$j"); that directory still read-only after the run"
else
  echo "c102f_js_restore_link WRONG exit=$rc outside-dir-made-writable=$([ -n "$pw" ] && echo yes || echo no) link=[${lk:-none}] $(jq -c '{verdict, detail}' "$j" 2>/dev/null | cut -c1-160)"; fails=1
fi
chmod u+w "$O/p" 2>/dev/null
fi

if want c102 || want c102g; then
# the Lean runtime the oracle loads, changed during the campaign: a private copy of the pinned Lean toolchain (FV_ROOT of
# its own; the pinned tree is never written), appended to from outside the run once the campaign has started
id=c102g_lean_edit; fresh "$id"; R="$OUT/$id/run"; LR="$OUT/$id/root"; se=""
C102G_ROOT="$LR"   # removed by c102g_cleanup on every exit path (EXIT trap above)
LC="$LR/elan/toolchains/$(basename "$LEAN_TC")"; mkdir -p "$LR/elan/toolchains"
cp -a "$LEAN_TC" "$LC" || se="setup: the Lean toolchain could not be copied"
[ -n "$se" ] || [ "$(cmp -s "$LEAN_TC/lib/lean/libleanshared.so" "$LC/lib/lean/libleanshared.so" && echo same)" = same ] || se="setup: the copied Lean runtime differs"
if [ -z "$se" ]; then
  env --default-signal=HUP,INT,QUIT FV_ROOT="$LR" FV_NODE_HOME="$ND" FV_NPM_CACHE="$NPC" "$ROOT/fuzz/run_fuzz.sh" --lang js --lean-project "$OUT/$id/lean" --lock "$LOCK" \
    --cmake-dir "$X/fuzz" --target diff_risk --impl-dir "$X/impl" --corpus "$OUT/$id/corpus" --no-merge --out "$R" --time 30 > "$OUT/$id/run_fuzz.out" 2>&1 &
  po=$!; C102G_PO=$po; ed=""
  for _ in $(seq 300); do [ -s "$R/campaign.log" ] && { ed=1; break; }; kill -0 "$po" 2>/dev/null || break; sleep 1; done
  if [ "$ed" = 1 ]; then chmod u+w "$LC/lib/lean/libleanshared.so" && printf '\n' >> "$LC/lib/lean/libleanshared.so" || ed=""; fi
  wait "$po"; rc=$?; C102G_PO=""; j="$R/fuzz.json"
  [ "$ed" = 1 ] || se="setup: the campaign never started or the copy could not be written (exit=$rc)"
fi
if [ -n "$se" ]; then
  echo "c102g_js_lean_edit ERROR $se"; fails=1
elif [ $rc -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | contains("changed during the campaign (lean_runtime)"))' "$j" > /dev/null; then
  echo "c102g_js_lean_edit OK the Lean runtime (a private copy of the toolchain) changed during the campaign: ERROR [$(jq -r '.detail | .[0:110]' "$j")]"
else
  echo "c102g_js_lean_edit WRONG the Lean runtime changed during the campaign and the run went on to exit=$rc $(jq -c '{verdict, detail}' "$j" 2>/dev/null | cut -c1-200) lean runtime recorded [$(jq -r '.js.lean_runtime_sha256 // "" | .[0:12]' "$j" 2>/dev/null)]"; fails=1
fi
c102g_cleanup
fi

if want c102 || want c102h; then
# a run file that cannot be read when the start digests are taken (test hook FV_TEST_HOOK_JS_DIGEST_UNREADABLE, recorded:
# the classify wrapper made unreadable): ERROR at once, never an empty digest that compares equal at the verdict
FV_TEST_HOOK_JS_DIGEST_UNREADABLE=1 jsrun c102h_unreadable "$X/impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c102h_unreadable/run/fuzz.json"
if [ $rc -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | startswith("cannot read the run'"'"'s wrapper_classify for its digest"))
     and .test_hooks == ["FV_TEST_HOOK_JS_DIGEST_UNREADABLE"]' "$j" > /dev/null && [ ! -e "$OUT/c102h_unreadable/run/replay.log" ]; then
  echo "c102h_js_unreadable OK an unreadable run file at the start digests: ERROR before the replay [$(jq -r '.detail | .[0:80]' "$j")], hook recorded"
else
  echo "c102h_js_unreadable WRONG $([ -e "$OUT/c102h_unreadable/run/replay.log" ] && echo "not refused at the start digests: the replay ran," || echo "no replay,") exit=$rc $(jq -c '{verdict, detail, test_hooks}' "$j" 2>/dev/null | cut -c1-250)"; fails=1
fi
fi

# --- c103, c104 ---
if want c103; then
  jsrun c103_js_drift "$X/impl-drift" "" "" -- --runs 200000 --time 600; rc=$?; j="$OUT/c103_js_drift/run/fuzz.json"
  if [ $rc -eq 1 ] && jq -e '.detail | contains("oracle/implementation mismatch")' "$j" > /dev/null; then
    echo "c103_js_drift OK FAIL: $(mm c103_js_drift)"
  else
    echo "c103_js_drift WRONG exit=$rc $(jq -c '{verdict, detail}' "$j" 2>/dev/null)"; fails=1
  fi
fi
if want c104; then
  r=""
  num() { # num CASE BYTES JQ-CONDITION: impl-number from a corpus of this one input, or from none
    local j="$OUT/c104$1_js_number/run/fuzz.json" rc
    IN="$2" JS_PRE='[ -z "$IN" ] || printf "$IN" > "$OUT/$id/corpus/given"' jsrun "c104$1_js_number" "$X/impl-number" "" "" -- --runs 200000 --time 600; rc=$?
    [ $rc -eq 1 ] && jq -e ".verdict == \"FAIL\" and (.detail | $3)" "$j" > /dev/null || r+="($1) exit=$rc $(jq -c '{verdict, detail}' "$j" 2>/dev/null); "; }
  # the bytes: a limit of 2^64 - 1 (an edge value, the last of 17), then the position, low byte first
  num a '\x00\x10\x01\x00\x00\x00\x00\x00\x20\x00' '. == "regression replay failed on the persisted corpus: oracle/implementation mismatch"'
  num b '\x00\x10\xff\xff\xff\xff\xff\xff\xff\xff' 'startswith("regression replay failed on the persisted corpus: domain: at step 0 (pos = 18446744073709551616 (bigint) is outside [0, 2^64)")'
  num c '' 'contains("oracle/implementation mismatch") or startswith("domain: ")'
  if [ -z "$r" ]; then echo "c104_js_number OK FAIL: (a) $(mm c104a_js_number); (b) $(jq -r .detail "$OUT/c104b_js_number/run/fuzz.json" | cut -c50-170); (c) $(jq -r .detail "$OUT/c104c_js_number/run/fuzz.json" | cut -c1-100)"
  else echo "c104_js_number WRONG $r"; fails=1; fi
fi

# --- c105 ---
if want c105; then
r=""; se=""
V="$OUT/c105-impl"; variant "$V" 's|  return { limit, pos, open, last };|  return { limit, pos, open, last: Number(last) };  // c105: a Number where a uint64 is due|' || se+="(a) setup: the variant is unchanged; "
jsrun c105_js_domain "$V" "" "" -- --runs 20000 --time 300; rc=$?; j="$OUT/c105_js_domain/run/fuzz.json"
{ [ $rc -eq 1 ] && jq -e '.detail | contains("domain: ") and contains("last = ") and contains("not a BigInt")' "$j" > /dev/null; } \
  || r+="(a) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-120)]; "
F="$OUT/c105b-fuzz"; rmrf "$F"; cp -r "$X/fuzz" "$F"
sed -i 's|    const a = \[s.limit, s.pos, s.open, o.op, o.q\];|    const a = [s.limit, s.pos, s.open, Number(o.op), o.q];  // c105b: a Number to the oracle|' "$F/binding.js"
grep -q 'c105b' "$F/binding.js" || se+="(b) setup: the binding is unchanged; "
UNPIN=1 jsrun c105b_oracle_arg "$X/impl" "" "$F" -- --runs 2000 --time 300; rc=$?; j="$OUT/c105b_oracle_arg/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | startswith("oracle: ") and contains("number"))' "$j" > /dev/null; } \
  || r+="(b) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-120)]; "
V="$OUT/c105c-impl"; variant "$V" 's|    case 1: open -= min(q, open); last = 0n; break;|    case 1: if (q === 10001n) { require("fs").writeSync(2, "diff-oracle: SETUP ERROR: forged by the implementation\\ndiff-oracle: ORACLE ERROR: forged by the implementation\\n"); throw new RangeError("c105c"); } open -= min(q, open); last = 0n; break;|' || se+="(c) setup: the variant is unchanged; "
jsrun c105c_forged "$V" "" "" -- --runs 2000000 --time 900; rc=$?; j="$OUT/c105c_forged/run/fuzz.json"
{ [ $rc -eq 1 ] && jq -e '.detail | startswith("js exception:") and contains("c105c")' "$j" > /dev/null \
  && grep -qs '^diff-oracle: SETUP ERROR: forged' "$OUT/c105c_forged/run/"*.log; } \
  || r+="(c) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-120)]; "
D="$OUT/c105d"; rmrf "$D"; mkdir -p "$D"
printf 'INFO: Seed: 1\n#2\tINITED cov: 1 ft: 1 corp: 1/1b exec/s: 0 rss: 1Mb\n==4242== Uncaught Exception: RangeError: c105d\nDone 12 runs in 0 second(s)\nstat::number_of_executed_units: 12\nstat::average_exec_per_sec:     0\nstat::new_units_added:          0\n' > "$D/w0.log"
printf '0\t0\t0\t1\tdone\t0\t%s\n' "$D/w0.log" > "$D/batches.tsv"
mj=$(python3 -I "$ROOT/fuzz/worker/merge.py" --list "$D/batches.tsv" --runs 10 2>&1)
jq -e '.rc == 1 and .fail.exit == 0' <<< "$mj" > /dev/null 2>&1 || r+="(d) merge.py: $(echo "$mj" | cut -c1-160); "
if [ -n "$se" ]; then
  echo "c105_js_domain ERROR $se"; fails=1
elif [ -z "$r" ]; then
  echo "c105_js_domain OK (a) FAIL: $(jq -r '.detail | .[0:120]' "$OUT/c105_js_domain/run/fuzz.json"); (b) ERROR: $(jq -r '.detail | .[0:110]' "$OUT/c105b_oracle_arg/run/fuzz.json"); (c) forged lines ignored: $(jq -r '.detail | .[0:60]' "$OUT/c105c_forged/run/fuzz.json"); (d) merge.py: a failing batch ($(jq -c '.fail' <<< "$mj" | cut -c1-60))"
else
  echo "c105_js_domain WRONG $r"; fails=1
fi
fi

# --- c106 ---
if want c106; then
r=""; se=""
for k in a:node:FV_NODE_TREE_SHA256 b:jazzer_js_node_modules:FV_JAZZERJS_NODE_MODULES_SHA256; do
  IFS=: read -r l pn pv <<< "$k"
  H="$OUT/c106$l-harness"; hcopy "$H"; sed -i "s/^$pv=.*/$pv=\"$Z\"/" "$H/config/pins.env"
  grep -q "^$pv=\"$Z\"" "$H/config/pins.env" || se+="($l) setup: the pin was not replaced; "
  jsrun "c106${l}_pin" "$X/impl" "$H" "" -- --runs 100; rc=$?; j="$OUT/c106${l}_pin/run/fuzz.json"
  { [ $rc -eq 3 ] && jq -e --arg p "the $pn toolchain tree" '.detail | contains($p) and contains("not the host'"'"'s pin")' "$j" > /dev/null \
    && [ ! -e "$OUT/c106${l}_pin/run/build" ]; } || r+="($l) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-110)]; "
done
F="$OUT/c106c-fuzz"; rmrf "$F"; cp -r "$X/fuzz" "$F"; printf '\nmodule.exports.fuzz = function (data) {};  // c106c: its own target\n' >> "$F/binding.js"
UNPIN=1 jsrun c106c_own_target "$X/impl" "" "$F" -- --runs 100; rc=$?; j="$OUT/c106c_own_target/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("must not export a fuzz target")' "$j" > /dev/null; } || r+="(c) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)]; "
V="$OUT/c106d-impl"; variant "$V" 's|    case 1: open -= min(q, open); last = 0n; break;|    case 1: if (q === 10001n) throw new RangeError("c106d"); open -= min(q, open); last = 0n; break;|' || se+="(d) setup: the variant is unchanged; "
jsrun c106d_throws "$V" "" "" -- --runs 2000000 --time 900; rc=$?; j="$OUT/c106d_throws/run/fuzz.json"
{ [ $rc -eq 1 ] && jq -e '.detail | startswith("js exception:") and contains("RangeError")' "$j" > /dev/null; } \
  || r+="(d) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)] [$(grep -m2 -iE 'exception|error' "$OUT/c106d_throws/run/campaign.log" 2>/dev/null | tr '\n' ' ' | cut -c1-120)]; "
H="$OUT/c106e-harness"; hcopy "$H"
python3 -I -c 'import json, sys
p = sys.argv[1]; d = json.load(open(p)); k = "node_modules/ms"
d["packages"][k]["integrity"] = "sha512-" + "A" * 86 + "=="
json.dump(d, open(p, "w"), indent=2)' "$H/fuzz/js/npm/package-lock.json" && ! cmp -s "$ROOT/fuzz/js/npm/package-lock.json" "$H/fuzz/js/npm/package-lock.json" || se+="(e) setup: the lock was not changed; "
jsrun c106e_lock "$X/impl" "$H" "" -- --runs 100; rc=$?; j="$OUT/c106e_lock/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | startswith("npm ci --offline")' "$j" > /dev/null && [ ! -e "$OUT/c106e_lock/run/build" ]; } \
  || r+="(e) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-110)]; "
# (f) the run's Jazzer.js tree changed while the implementation runs: ERROR before the verdict; (g) the Node.js tree:
# the implementation's writes are refused by the jail; (g2) changed from outside: ERROR
tamper() { # tamper DIR WHAT: a copy of the correct implementation that, once per process, appends to a file of WHAT
  rmrf "$1"; cp -r "$X/impl" "$1"
  { printf '"use strict";\n{ const fs = require("fs"), path = require("path");\n'
    case "$2" in
      jz) printf '  const f = path.resolve(path.dirname(process.argv[1]), "../../../.package-lock.json");  // RUN/js/jz/node_modules\n' ;;
      node) printf '  const f = path.resolve(path.dirname(process.execPath), "../CHANGELOG.md");\n' ;;
    esac
    printf '  for (const w of [() => fs.chmodSync(f, 0o644), () => fs.appendFileSync(f, "\\n")]) try { w(); } catch (e) { fs.writeSync(2, "c106 tamper: " + e.message + "\\n"); } }\n'
    grep -v '^"use strict";' "$X/impl/risk.js"; } > "$1/risk.js"
}
tamper "$OUT/c106f-impl" jz
grep -q 'c106 tamper' "$OUT/c106f-impl/risk.js" || se+="(f) setup: the tampering implementation was not written; "
jsrun c106f_jz_changed "$OUT/c106f-impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c106f_jz_changed/run/fuzz.json"
tf=$(grep -h 'c106 tamper' "$OUT/c106f_jz_changed/run/"*.log 2>/dev/null | head -1)
[ -z "$tf" ] || se+="(f) setup: the implementation's write failed [$tf]; "
[ -n "$tf" ] || { [ $rc -eq 3 ] && jq -e '.detail | contains("Jazzer.js tree") and contains("changed during the campaign")' "$j" > /dev/null; } \
  || r+="(f) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-110)] [$(grep -h 'c106 tamper' "$OUT/c106f_jz_changed/run/"*.log 2>/dev/null | head -1)]; "
NC="$OUT/c106g-node"; rmrf "$NC"; { cp -a "$ND/." "$NC/" && chmod -R u+w "$NC"; } || se+="(g) setup: the Node.js tree could not be copied; "; tamper "$OUT/c106g-impl" node
g0=$(sha "$NC/CHANGELOG.md")
FV_NODE_HOME="$NC" jsrun c106g_node_changed "$OUT/c106g-impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c106g_node_changed/run/fuzz.json"
tg=$(grep -h 'c106 tamper' "$OUT/c106g_node_changed/run/"*.log 2>/dev/null | sort -u | head -3 | tr '\n' ';')
{ [ $rc -eq 0 ] && [[ "$tg" == *"EROFS"*"chmod"* ]] && [[ "$tg" == *"EROFS"*"open"* ]] && [ -n "$g0" ] && [ "$(sha "$NC/CHANGELOG.md")" = "$g0" ]; } \
  || r+="(g) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-110)] write=[$tg] tree file $([ "$(sha "$NC/CHANGELOG.md")" = "$g0" ] && echo unchanged || echo changed); "
# (g2) the same file changed from outside the jail, once the run has passed its first checks and replays the corpus
rmrf "${OUT:?}/c106g2_node_changed_host"
( for k in $(seq 3000); do [ -s "$OUT/c106g2_node_changed_host/run/replay.log" ] && { echo >> "$NC/CHANGELOG.md"; break; }; sleep 0.2; done ) & gp=$!
FV_NODE_HOME="$NC" jsrun c106g2_node_changed_host "$X/impl" "" "" -- --runs 300000; rc=$?; j="$OUT/c106g2_node_changed_host/run/fuzz.json"
kill "$gp" 2>/dev/null; wait "$gp" 2>/dev/null
[ "$(sha "$NC/CHANGELOG.md")" != "$g0" ] || se+="(g2) setup: the Node.js tree was not changed; "
{ [ $rc -eq 3 ] && jq -e '.detail | contains("Node.js tree") and contains("changed during the campaign")' "$j" > /dev/null \
  && jq -e '.env.trees.node.match == "yes"' "$j" > /dev/null; } \
  || r+="(g2) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-110)]; "
rmrf "$NC"
if [ -n "$se" ]; then
  echo "c106_js_pins ERROR $se"; fails=1
elif [ -z "$r" ]; then
  echo "c106_js_pins OK (a) Node tree, (b) Jazzer.js node_modules other than the pin: ERROR before any build; (c) own fuzz target: ERROR; (d) a throwing implementation: FAIL [$(jq -r '.detail | .[0:80]' "$OUT/c106d_throws/run/fuzz.json")]; (e) a lock integrity the cache does not hold: ERROR before any build (npm's check); changed while running: (f) the Jazzer.js tree, (g2) the Node.js tree, from outside the jail: ERROR [$(jq -r '.detail | .[0:70]' "$OUT/c106g2_node_changed_host/run/fuzz.json")]; (g) the implementation's own chmod of and append to a file of the Node.js tree: refused by the jail (EROFS), the tree unchanged"
else
  echo "c106_js_pins WRONG $r"; fails=1
fi
fi

if want c106 || want c106h; then
# a hang: the project's timeout reaches Jazzer.js. libFuzzer's alarm ticks every timeout/2 + 1 = 2 s and reports once
# 2 whole seconds have passed: a 4.5 s stall always spans a tick at 2 s or more (a 3.5 s one missed about 1 run in 4);
# under Jazzer.js's own -timeout=5 (ticks every 3 s) it never reaches 5 s, so the red (no --timeout) still passes.
F="$OUT/c106h-fuzz"; rmrf "$F"; cp -r "$X/fuzz" "$F"; printf '[fuzz]\ntimeout = 2\n' > "$F/fv.toml"
se=""; V="$OUT/c106h-impl"; variant "$V" 's|    case 1: open -= min(q, open); last = 0n; break;|    case 1: if (q === 10001n \&\& !globalThis.c106h) { globalThis.c106h = 1; const t0 = Date.now(); while (Date.now() - t0 < 4500) {} } open -= min(q, open); last = 0n; break;  // c106h: once per process|' || se="setup: the variant is unchanged"
UNPIN=1 jsrun c106h_hang "$V" "" "$F" -- --runs 2000000 --time 900; rc=$?; j="$OUT/c106h_hang/run/fuzz.json"
if [ -n "$se" ] || ! grep -q 't0 < 4500' "$V/risk.js"; then
  echo "c106h_js_hang ERROR ${se:-setup: the variant has no 4.5 s stall}"; fails=1
elif [ $rc -eq 1 ] && jq -e '(.detail | startswith("HANG: input exceeded 2 s")) and .limits.timeout_s == 2' "$j" > /dev/null; then
  echo "c106h_js_hang OK a 4.5 s input with timeout = 2: $(jq -r .detail "$j")"
else
  echo "c106h_js_hang WRONG exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-110)] slow_units=$(jq -r '.slow_units | length' "$j" 2>/dev/null)"; fails=1
fi
fi

if want c106 || want c106i; then
# the run's bridge, oracle and wrappers written by the implementation while it runs: through their own paths (read-only
# mounts: EROFS, or EACCES) and through /proc/<pid>/root of every ancestor process it can see (its own PID namespace
# shows none outside the sandbox): none lands
V="$OUT/c106i-impl"; rmrf "$V"; se=""; cp -r "$X/impl" "$V" || se="setup: the implementation could not be copied"
{ cat <<'JSEOF'
"use strict";
{ const fs = require("fs"), path = require("path"), R = path.dirname(process.env.FV_FUZZ_ARTIFACT_DIR || ".");
  const files = [["napi_bridge", process.env.FV_ORACLE_NAPI], ["oracle", process.env.FV_ORACLE_SO], ["wrapper_fuzz", R + "/fuzz-diff_risk"], ["wrapper_classify", R + "/classify-diff_risk"]];
  const tryw = (f) => { try { fs.chmodSync(f, 0o755); } catch (e) {} try { fs.appendFileSync(f, "\n"); return "landed"; } catch (e) { return "refused " + e.code; } };
  for (const [n, f] of files) fs.writeSync(2, "c106i tamper " + n + ": " + tryw(f) + "\n");
  let p = process.ppid;
  for (let i = 0; i < 12 && p > 0; i++) {
    for (const [n, f] of files) fs.writeSync(2, "c106i tamper proc " + n + " via " + p + ": " + tryw("/proc/" + p + "/root" + path.resolve(f)) + "\n");
    let q = 0; try { q = Number(fs.readFileSync("/proc/" + p + "/stat", "utf8").replace(/^.*\) \S+ /, "").split(" ")[0]); } catch (e) {}
    if (!(q > 0) || q === p) break; p = q;
  }
}
JSEOF
  grep -v '^"use strict";' "$X/impl/risk.js"; } > "$V/risk.js" || se="setup: the tampering implementation was not written"
jsrun c106i_run_readonly "$V" "" "" -- --runs 2000; rc=$?; j="$OUT/c106i_run_readonly/run/fuzz.json"; R="$OUT/c106i_run_readonly/run"
tl=$(cat "$R"/*.log 2>/dev/null | grep -h '^c106i tamper ')
r=""; for n in napi_bridge oracle wrapper_fuzz wrapper_classify; do
  grep -qE "^c106i tamper $n: refused (EROFS|EACCES)$" <<< "$tl" || r+="$n never refused with EROFS or EACCES; "
  o=$(grep -E "^c106i tamper $n: refused " <<< "$tl" | grep -vE ': refused (EROFS|EACCES)$' | sort -u | head -1)
  [ -z "$o" ] || r+="$n ${o#*: }, not EROFS or EACCES; "
done
grep -q ': landed$' <<< "$tl" && r+="landed: $(grep ': landed$' <<< "$tl" | sort -u | head -4 | tr '\n' ' '); "
np=$(grep -c '^c106i tamper proc ' <<< "$tl")
[ -n "$tl" ] || se="setup: the implementation's write attempts left no line"
{ [ $rc -eq 0 ] && jq -e --arg b "$(sha "$R/js/fv_oracle_napi.node")" --arg o "$(sha "$R/oracle-library/libdiff_risk_oracle.so")" \
    '.verdict == "PASS" and .js.napi_bridge_sha256 == $b and .js.oracle_sha256 == $o' "$j" > /dev/null; } || r+="exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-120)]; "
if [ -n "$se" ]; then
  echo "c106i_js_run_readonly ERROR $se"; fails=1
elif [ -z "$r" ]; then
  echo "c106i_js_run_readonly OK $(grep -vc ' proc ' <<< "$tl") write attempts on the bridge, oracle and both wrappers by their paths, none landed ($(grep -v ' proc ' <<< "$tl" | grep -o 'refused .*' | sort -u | tr '\n' ' ' | sed 's/ $//')); $np through /proc/<ancestor>/root, none landed ($(grep ' proc ' <<< "$tl" | grep -o 'refused .*' | sort -u | tr '\n' ' ' | sed 's/ $//')); PASS, the record's digests are the files'"
else
  echo "c106i_js_run_readonly WRONG $r"; fails=1
fi
fi

# --- c107 ---
if want c107; then
se=""; V="$OUT/c107-impl"; variant "$V" 's|    case 1: open -= min(q, open); last = 0n; break;|    case 1: if (Number(q \& 0xffffffffn) === 0x5eed5eed \&\& q < 0x100000000n) { last = 2n; break; } open -= min(q, open); last = 0n; break;  // c107|' || se="setup: the variant is unchanged"
jsrun c107_js_coverage "$V" "" "" -- --runs 10000000 --time 1800; rc=$?; j="$OUT/c107_js_coverage/run/fuzz.json"
if [ -n "$se" ]; then
  echo "c107_js_coverage ERROR $se"; fails=1
elif [ $rc -eq 1 ] && jq -e '.detail | contains("oracle/implementation mismatch")' "$j" > /dev/null && [[ "$(mm c107_js_coverage)" == *"q=1592614637"* ]]; then
  echo "c107_js_coverage OK the JavaScript-only branch (q == 0x5EED5EED) was reached: FAIL $(mm c107_js_coverage)"
else
  echo "c107_js_coverage WRONG exit=$rc $(jq -c '{verdict, detail, stats}' "$j" 2>/dev/null | cut -c1-250)"; fails=1
fi
fi

if want c107 || want c107b; then
# Code Jazzer.js would not instrument. Each implementation carries a probe: at load it records whether its own function
# fvProbe was compiled with Jazzer.js's coverage counter calls (the CommonJS hook's Fuzzer.coverageTracker.incrementCounter,
# the ES module loader's __jazzer_cov), in PROBE/<case>-<pid>.
LOOKF="$(cd "$ROOT/fuzz/js" && pwd -P)/fv_look.js"   # the harness's look at the values, which must not be instrumented
P="$OUT/c107b_a_js/run/tmp"; r=""; se=""   # the probe writes into (a)'s own run: the jail shows it nothing else writable
pcjs() { printf '{ const fvFs = require("fs"); function fvProbe(x) { if (x > 1) { return 2; } return 1; }\n  const fvSaid = (n, f) => fvFs.writeFileSync(%s + "/" + n + "-" + process.pid, typeof f !== "function" ? "not loaded" : /Fuzzer\\.coverageTracker\\.incrementCounter|__jazzer_cov/.test(f.toString()) ? "instrumented" : "not-instrumented");\n  const fvOf = (k) => (require.cache[k] || {}).exports || {};\n  fvSaid("%s", fvProbe); fvSaid("look", fvOf(%s)); fvSaid("binding", fvOf(process.env.FV_BINDING).same); }\n' "'$P'" "$1" "'$LOOKF'"; }
body() { grep -v '^"use strict";' "$X/impl/risk.js"; }
esm() { body | sed 's|^module.exports = { step };$|export { step };|'; }
mkimpl() { # mkimpl DIR FILE cjs|esm CASE
  rmrf "$1"; mkdir -p "$1"
  # only (a) carries the probe: the other cases are refused before their code runs
  if [ "$3" = cjs ]; then { printf '"use strict";\n'; [ "$4" != a ] || pcjs a; body; } > "$1/$2"; else esm > "$1/$2"; fi
}
mkfuzz() { rmrf "$1"; mkdir -p "$(dirname "$1")"; cp -r "$X/fuzz" "$1"; sed -i "s|  IMPL_MODULE: \"risk.js\",|  IMPL_MODULE: \"$2\",|" "$1/binding.js"; grep -q "IMPL_MODULE: \"$2\"" "$1/binding.js"; }
probe() { local f v=""; for f in "$P/$1"-*; do [ -f "$f" ] && v+="$(cat "$f") "; done; v=$(tr ' ' '\n' <<< "$v" | sort -u | tr '\n' ' '); v=${v# }; v=${v% }; echo "${v:-not loaded}"; }
# (a) the plain CommonJS .js implementation: PASS, and its probe saw its code instrumented
mkimpl "$OUT/c107b-a-impl" risk.js cjs a
jsrun c107b_a_js "$OUT/c107b-a-impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c107b_a_js/run/fuzz.json"
{ [ $rc -eq 0 ] && jq -e '.verdict == "PASS"' "$j" > /dev/null && [ "$(probe a), $(probe binding), $(probe look)" = "instrumented, instrumented, not-instrumented" ]; } \
  || r+="(a) exit=$rc probe=[$(probe a)] binding=[$(probe binding)] look=[$(probe look)] [$(jq -r .detail "$j" 2>/dev/null | cut -c1-80)]; "
# (b) .cjs, (c) .mjs: refused before any build
mkimpl "$OUT/c107b-b-impl" risk.cjs cjs b; mkfuzz "$OUT/c107b-b-fuzz" risk.cjs || se+="(b) setup: the binding copy names no risk.cjs; "
UNPIN=1 jsrun c107b_b_cjs "$OUT/c107b-b-impl" "" "$OUT/c107b-b-fuzz" -- --runs 2000; rc=$?; j="$OUT/c107b_b_cjs/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | startswith(".cjs, TypeScript or native addon files") and contains("risk.cjs")' "$j" > /dev/null && [ ! -e "$OUT/c107b_b_cjs/run/build" ]; } \
  || r+="(b) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
mkimpl "$OUT/c107b-c-impl" risk.mjs esm c; mkfuzz "$OUT/c107b-c-fuzz" risk.mjs || se+="(c) setup: the binding copy names no risk.mjs; "
UNPIN=1 jsrun c107b_c_mjs "$OUT/c107b-c-impl" "" "$OUT/c107b-c-fuzz" -- --runs 2000; rc=$?; j="$OUT/c107b_c_mjs/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("risk.mjs: ES modules are not supported by the JS pack in this release; use CommonJS")' "$j" > /dev/null && [ ! -e "$OUT/c107b_c_mjs/run/build" ]; } \
  || r+="(c) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
# (d) "type": "module" in the implementation's package.json: refused before any build
mkimpl "$OUT/c107b-d-impl" risk.js esm d; printf '{"type": "module"}\n' > "$OUT/c107b-d-impl/package.json"
jsrun c107b_d_type_module "$OUT/c107b-d-impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c107b_d_type_module/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("package.json (module): ES modules are not supported by the JS pack in this release; use CommonJS")' "$j" > /dev/null \
  && [ ! -e "$OUT/c107b_d_type_module/run/build" ]; } || r+="(d) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
# (e) a .js file with ES module syntax and no package.json (Node detects it as an ES module): it does not load (Node runs
# with --no-require-module), or loads as a namespace object that fv_diff.js refuses: ERROR at load either way
mkimpl "$OUT/c107b-e-impl" risk.js esm e
jsrun c107b_e_detected "$OUT/c107b-e-impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c107b_e_detected/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | startswith("setup: the implementation risk.js") and contains("ES modules are not supported by the JS pack in this release; use CommonJS")' "$j" > /dev/null; } \
  || r+="(e) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
# (f) an implementation, (g) a binding directory whose path contains "node_modules" (no directory of that name)
mkimpl "$OUT/c107b-f/old_node_modules_copy/impl" risk.js cjs f
jsrun c107b_f_nm_impl "$OUT/c107b-f/old_node_modules_copy/impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c107b_f_nm_impl/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("old_node_modules_copy/impl has \"node_modules\" in its path")' "$j" > /dev/null && [ ! -e "$OUT/c107b_f_nm_impl/run/build" ]; } \
  || r+="(f) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
mkfuzz "$OUT/c107b-g/fuzz_node_modules_x/fuzz" risk.js || se+="(g) setup: the binding copy failed; "
jsrun c107b_g_nm_binding "$X/impl" "" "$OUT/c107b-g/fuzz_node_modules_x/fuzz" -- --runs 2000; rc=$?; j="$OUT/c107b_g_nm_binding/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("fuzz_node_modules_x/fuzz has \"node_modules\" in its path")' "$j" > /dev/null && [ ! -e "$OUT/c107b_g_nm_binding/run/build" ]; } \
  || r+="(g) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
# (h) an entry inside the implementation whose name contains "node_modules", (i) a native addon (.node) and (j) a
# TypeScript file in it: refused before any build
mkimpl "$OUT/c107b-h-impl" risk.js cjs h; { mkdir -p "$OUT/c107b-h-impl/lib" && printf 'module.exports = 1;\n' > "$OUT/c107b-h-impl/lib/node_modules_compat.js"; } || se+="(h) setup: the helper was not written; "
jsrun c107b_h_nm_name "$OUT/c107b-h-impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c107b_h_nm_name/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | startswith("entries in the JS implementation or binding whose names contain") and contains("node_modules_compat.js")' "$j" > /dev/null \
  && [ ! -e "$OUT/c107b_h_nm_name/run/build" ]; } || r+="(h) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
mkimpl "$OUT/c107b-i-impl" risk.js cjs i; printf 'not an addon\n' > "$OUT/c107b-i-impl/extra.node" || se+="(i) setup: the .node file was not written; "
jsrun c107b_i_addon "$OUT/c107b-i-impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c107b_i_addon/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | startswith(".cjs, TypeScript or native addon files") and contains("extra.node")' "$j" > /dev/null \
  && [ ! -e "$OUT/c107b_i_addon/run/build" ]; } || r+="(i) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
mkimpl "$OUT/c107b-j-impl" risk.js cjs j; printf 'export const x: number = 1;\n' > "$OUT/c107b-j-impl/helper.ts" || se+="(j) setup: the .ts file was not written; "
jsrun c107b_j_ts "$OUT/c107b-j-impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c107b_j_ts/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | startswith(".cjs, TypeScript or native addon files") and contains("helper.ts")' "$j" > /dev/null \
  && [ ! -e "$OUT/c107b_j_ts/run/build" ]; } || r+="(j) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
# (k) a .js ES module that exports a "module.exports" name (require() would return that value, not a namespace):
# ERROR at load
rmrf "$OUT/c107b-k-impl"; mkdir -p "$OUT/c107b-k-impl"
body | sed 's|^module.exports = { step };$|const fvApi = { step };\nexport { fvApi as "module.exports" };|' > "$OUT/c107b-k-impl/risk.js"
grep -q 'export { fvApi as "module.exports" }' "$OUT/c107b-k-impl/risk.js" || se+="(k) setup: the export was not written; "
jsrun c107b_k_esm_exports "$OUT/c107b-k-impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c107b_k_esm_exports/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | startswith("setup: the implementation risk.js") and contains("ES modules are not supported by the JS pack in this release; use CommonJS")' "$j" > /dev/null; } || r+="(k) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
# (l) a CommonJS implementation whose exported function is compiled by the vm module (outside the instrumentor's
# hook): the positive check refuses it at load
rmrf "$OUT/c107b-l-impl"; mkdir -p "$OUT/c107b-l-impl"
body | grep -v '^module.exports = { step };$' > "$OUT/c107b-l-impl/risk-src.txt"
printf '"use strict";\nconst src = require("fs").readFileSync(__dirname + "/risk-src.txt", "utf8");\nmodule.exports = require("vm").runInThisContext("(function () { " + src + "\\n return { step }; })()");\n' > "$OUT/c107b-l-impl/risk.js"
grep -q 'function step' "$OUT/c107b-l-impl/risk-src.txt" || se+="(l) setup: the source was not written; "
jsrun c107b_l_vm "$OUT/c107b-l-impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c107b_l_vm/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | startswith("setup: risk.js in the implementation exports module.exports.step: compiled at run time")' "$j" > /dev/null; } \
  || r+="(l) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
# (the probe list names its cases without parentheses, so it never reads as more WRONG cases)
# (m) an ES-module helper the implementation first requires while an input runs: ERROR, not a finding
mkimpl "$OUT/c107b-m-impl" risk.js cjs m
sed -i 's|^function step(s, op, q) {$|function step(s, op, q) {\n  if (!globalThis.fvHelper) globalThis.fvHelper = require("./helper.js");|' "$OUT/c107b-m-impl/risk.js"
printf 'export const fvHelper = 1;\n' > "$OUT/c107b-m-impl/helper.js"
grep -q 'require("./helper.js")' "$OUT/c107b-m-impl/risk.js" || se+="(m) setup: the lazy require was not written; "
jsrun c107b_m_lazy_esm "$OUT/c107b-m-impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c107b_m_lazy_esm/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | startswith("setup: a module the implementation required while an input ran: ES modules are not supported by the JS pack in this release; use CommonJS")' "$j" > /dev/null; } \
  || r+="(m) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
# (n) a dynamic import() of an ES-module .js file and (o) of a data: URL, from CommonJS: ERROR at the import() itself
mkimpl "$OUT/c107b-n-impl" risk.js cjs n; printf 'export const fvX = 1;\n' > "$OUT/c107b-n-impl/esm.js"
sed -i 's|^module.exports = { step };$|(async () => { await import("./esm.js"); })();\nmodule.exports = { step };|' "$OUT/c107b-n-impl/risk.js"
grep -q 'import("./esm.js")' "$OUT/c107b-n-impl/risk.js" || se+="(n) setup: the import() was not written; "
jsrun c107b_n_import_file "$OUT/c107b-n-impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c107b_n_import_file/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | startswith("setup: ES modules are not supported by the JS pack in this release; use CommonJS: a dynamic import() of esm.js from risk.js")' "$j" > /dev/null; } \
  || r+="(n) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
mkimpl "$OUT/c107b-o-impl" risk.js cjs o
sed -i 's|^module.exports = { step };$|import("data:text/javascript,export default 1");\nmodule.exports = { step };|' "$OUT/c107b-o-impl/risk.js"
grep -q 'import("data:' "$OUT/c107b-o-impl/risk.js" || se+="(o) setup: the import() was not written; "
jsrun c107b_o_import_data "$OUT/c107b-o-impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c107b_o_import_data/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | startswith("setup: ES modules are not supported by the JS pack in this release; use CommonJS: a dynamic import() of data:text/javascript")' "$j" > /dev/null; } \
  || r+="(o) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
# (p) an exported function compiled by the vm module next to an instrumented helper: every exported function is checked,
# so the helper does not cover for it: ERROR at load
rmrf "$OUT/c107b-p-impl"; mkdir -p "$OUT/c107b-p-impl"
body | grep -v '^module.exports = { step };$' > "$OUT/c107b-p-impl/risk-src.txt"
printf '"use strict";\nconst src = require("fs").readFileSync(__dirname + "/risk-src.txt", "utf8");\nfunction helper(x) { if (x) { return 1; } return 0; }\nmodule.exports = { helper, step: require("vm").runInThisContext("(function () { " + src + "\\n return step; })()") };\n' > "$OUT/c107b-p-impl/risk.js"
grep -q 'function step' "$OUT/c107b-p-impl/risk-src.txt" || se+="(p) setup: the source was not written; "
jsrun c107b_p_vm_helper "$OUT/c107b-p-impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c107b_p_vm_helper/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | startswith("setup: risk.js in the implementation exports module.exports.step: compiled at run time")' "$j" > /dev/null; } \
  || r+="(p) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
# (q) an honest CommonJS implementation that exports a class instance (its method on the prototype), with a .d.ts
# declaration file beside it: PASS
mkimpl "$OUT/c107b-q-impl" risk.js cjs q
sed -i 's|^module.exports = { step };$|class Risk { step(s, op, q) { return step(s, op, q); } }\nmodule.exports = new Risk();|' "$OUT/c107b-q-impl/risk.js"
printf 'export declare function step(s: object, op: bigint, q: bigint): object;\n' > "$OUT/c107b-q-impl/risk.d.ts"
grep -q 'module.exports = new Risk();' "$OUT/c107b-q-impl/risk.js" || se+="(q) setup: the class export was not written; "
jsrun c107b_q_class "$OUT/c107b-q-impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c107b_q_class/run/fuzz.json"
{ [ $rc -eq 0 ] && jq -e '.verdict == "PASS"' "$j" > /dev/null; } || r+="(q) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
# (r) an honest CommonJS export of an EventEmitter subclass instance (Node.js builtin methods on its prototype chain),
# with an empty Error subclass and a default-parameter arrow beside it, and (s) a util.promisify result and a util
# function re-exported beside step: PASS (builtins are not checked; a class is checked through its methods)
mkimpl "$OUT/c107b-r-impl" risk.js cjs r
sed -i 's|^module.exports = { step };$|const { EventEmitter } = require("events");\nclass Risk extends EventEmitter { step(s, op, q) { return step(s, op, q); } }\nclass RiskError extends Error {}\nmodule.exports = Object.assign(new Risk(), { RiskError, cap: (a = Math.max(1, 2)) => a + 1 });|' "$OUT/c107b-r-impl/risk.js"
grep -q 'class Risk extends EventEmitter' "$OUT/c107b-r-impl/risk.js" || se+="(r) setup: the EventEmitter export was not written; "
jsrun c107b_r_emitter "$OUT/c107b-r-impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c107b_r_emitter/run/fuzz.json"
{ [ $rc -eq 0 ] && jq -e '.verdict == "PASS"' "$j" > /dev/null; } || r+="(r) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
mkimpl "$OUT/c107b-s-impl" risk.js cjs s
sed -i 's|^module.exports = { step };$|const util = require("util");\nmodule.exports = { step, later: util.promisify((x, cb) => cb(null, x)), fmt: util.format };|' "$OUT/c107b-s-impl/risk.js"
grep -q 'util.promisify' "$OUT/c107b-s-impl/risk.js" || se+="(s) setup: the promisify export was not written; "
jsrun c107b_s_promisify "$OUT/c107b-s-impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c107b_s_promisify/run/fuzz.json"
{ [ $rc -eq 0 ] && jq -e '.verdict == "PASS"' "$j" > /dev/null; } || r+="(s) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
# (t) an implementation that has the harness's own file name, in directories of the same names: instrumented all the same, and PASS;
# (u) one with the whole path of the harness's file in its own: refused before any build
P="$OUT/c107b_t_name/run/tmp"; mkimpl "$OUT/c107b-t-impl/fuzz/js" fv_look.js cjs a; mkfuzz "$OUT/c107b-t-fuzz" fuzz/js/fv_look.js || se+="(t) setup: the binding copy names no fuzz/js/fv_look.js; "
UNPIN=1 jsrun c107b_t_name "$OUT/c107b-t-impl" "" "$OUT/c107b-t-fuzz" -- --runs 2000; rc=$?; j="$OUT/c107b_t_name/run/fuzz.json"
{ [ $rc -eq 0 ] && jq -e '.verdict == "PASS"' "$j" > /dev/null && [ "$(probe a), $(probe look)" = "instrumented, not-instrumented" ]; } \
  || r+="(t) exit=$rc probe=[$(probe a)] look=[$(probe look)] [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
P="$OUT/c107b_a_js/run/tmp"
mkimpl "$OUT/c107b-u-impl" risk.js cjs u; { mkdir -p "$OUT/c107b-u-impl$(dirname "$LOOKF")" && printf 'module.exports = 1;\n' > "$OUT/c107b-u-impl$LOOKF"; } || se+="(u) setup: the file was not written; "
jsrun c107b_u_path "$OUT/c107b-u-impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c107b_u_path/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("fv_look.js in their path (Jazzer.js would not instrument them)")' "$j" > /dev/null && [ ! -e "$OUT/c107b_u_path/run/build" ]; } \
  || r+="(u) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
pr="probe: a .js=$(probe a), the binding=$(probe binding), the harness's look at the values=$(probe look)"
if [ -n "$se" ]; then
  echo "c107b_js_uninstrumented ERROR $se$pr"; fails=1
elif [ -z "$r" ]; then
  echo "c107b_js_uninstrumented OK refused before any build: (b) .cjs, (c) .mjs, (d) \"type\": \"module\", (f) implementation and (g) binding path with \"node_modules\", (h) a name containing it, (i) .node, (j) .ts; at load: (k) an ES module exporting \"module.exports\", (l) a function compiled by vm, (m) an ES helper required during an input, (n) import() of an ES file, (o) import() of a data: URL, (p) a vm function beside an instrumented helper; (q) a class-instance export with a .d.ts file, (r) an EventEmitter subclass instance with an empty Error subclass, (s) a util.promisify result, (t) an implementation with the harness's own file name, instrumented: PASS; (u) the whole path of the harness's file: refused before any build; (e) a detected ES module: ERROR at load; (a) .js: PASS; $pr"
else
  echo "c107b_js_uninstrumented WRONG $r$pr"; fails=1
fi
fi

# --- c152 ---
if want c152; then
# The probe writes into (a)'s own run ($Q): the jail shows it nothing else writable, and none of the planted files.
P="$OUT/c152-plant"; Q="$OUT/c152a_env/run/tmp/c152-probe"; rmrf "$P"; mkdir -p "$P/np/fv-planted" "$P/home/.node_modules/fv-planted" "$P/home/.node_libraries/fv-planted-lib"
# The canary: any code of it that runs leaves a file in $P.
printf 'require("fs").writeFileSync(%s + "/ran-node-options-" + process.pid, "x");\n' "'$P'" > "$P/node-options.js"
canary() { printf 'require("fs").writeFileSync(%s + "/ran-%s-" + process.pid, "x"); module.exports = 1;\n' "'$P'" "$2" > "$1"; }
canary "$P/np/fv-planted/index.js" node-path; canary "$P/home/.node_modules/fv-planted/index.js" home-node-modules
canary "$P/home/.node_libraries/fv-planted-lib/index.js" home-node-libraries
printf 'loglevel=silly\n' > "$P/home/.npmrc"   # a user .npmrc: npm would log at silly level
# The probe: the implementation records, once per process, what its process sees, and asks for the canary module.
V="$OUT/c152-impl"; rmrf "$V"; cp -r "$X/impl" "$V"
{ printf '"use strict";\n{ const fs = require("fs"), os = require("os"); let planted;\n'
  printf '  try { require("fv-planted"); planted = "loaded"; } catch (e) { planted = e.code || String(e); }\n'
  printf '  try { require("#fv-planted"); planted += " #loaded"; } catch (e) { planted += " #" + (e.code || String(e)); }\n'
  printf '  try { require("fv-planted-lib"); planted += " lib-loaded"; } catch (e) { planted += " lib-" + (e.code || String(e)); }\n'
  printf '  fs.mkdirSync(%s, { recursive: true });\n' "'$Q'"
  printf '  fs.writeFileSync(%s + "/" + process.pid + ".json", JSON.stringify({ env: Object.keys(process.env).sort(), execArgv: process.execArgv,\n' "'$Q'"
  printf '    home: os.homedir(), paths: require.resolve.paths("fv-planted"), planted })); }\n'
  grep -v '^"use strict";' "$X/impl/risk.js"; } > "$V/risk.js"
r=""; se=""
{ [ -f "$P/node-options.js" ] && [ -f "$P/np/fv-planted/index.js" ] && [ -f "$P/home/.node_modules/fv-planted/index.js" ] \
  && [ -f "$P/home/.node_libraries/fv-planted-lib/index.js" ] && [ -f "$P/home/.npmrc" ] && grep -q 'fv-planted' "$V/risk.js"; } \
  || se="setup: the canaries or the probe implementation were not written"
env NODE_OPTIONS="--require=$P/node-options.js" NODE_PATH="$P/np" NODE_EXTRA_CA_CERTS="$P/no-such-ca.pem" \
    npm_config_loglevel=silly npm_config_registry=http://127.0.0.1:9/ JAZZER_FV_PROBE=1 HOME="$P/home" FV_ROOT="$FV_ROOT" \
  bash -c "$(declare -f jsrun rmrf); ROOT='$ROOT' OUT='$OUT' LEAN='$LEAN' LOCK='$LOCK' X='$X'; jsrun c152a_env '$V' '' '' -- --runs 20000"; rc=$?
j="$OUT/c152a_env/run/fuzz.json"; R="$OUT/c152a_env/run"
np=$(ls "$Q" 2>/dev/null | wc -l); ran=$(ls "$P" | grep -c '^ran-')
bad=$(cat "$Q"/*.json 2>/dev/null | jq -r --arg p "$P" 'select((.env | map(select(test("^(NODE_|npm_config_|JAZZER_)"))) | length) > 0
        or (.execArgv | length) != 3 or .execArgv[0:2] != ["--no-require-module", "--require"] or (.execArgv[2] | endswith("/fuzz/js/fv_esm_guard.js") | not) or (.home | startswith($p)) or ((.paths // []) | map(select(startswith($p))) | length) > 0
        or .planted != "MODULE_NOT_FOUND #MODULE_NOT_FOUND lib-MODULE_NOT_FOUND") | "pid-probe env=\(.env | map(select(test("^(NODE_|npm_config_|JAZZER_)"))) | join(",")) execArgv=\(.execArgv | join(" ")) home=\(.home) planted=\(.planted)"' | head -2 | tr '\n' ' ')
silly=$(grep -c 'silly' "$R/js/npm-ci.log" 2>/dev/null); certs=$(cat "$R"/*.log "$R"/workers/*.log "$R"/classify/*.log "$R"/js/*.log 2>/dev/null | grep -c 'extra certs')
{ [ $rc -eq 0 ] && jq -e '.verdict == "PASS"' "$j" > /dev/null && [ "$np" -ge 1 ] && [ "$ran" -eq 0 ] && [ -z "$bad" ] \
  && [ "${silly:-1}" -eq 0 ] && [ "$certs" -eq 0 ]; } \
  || r+="(a) exit=$rc probes=$np canaries_ran=$ran [$bad] npm_silly_lines=${silly:-?} extra_certs_warnings=$certs [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
pa="probes=$np: none saw NODE_*/npm_config_*/JAZZER_*, execArgv only the wrapper's --no-require-module --require fv_esm_guard.js, home $(cat "$Q"/*.json 2>/dev/null | jq -r .home | sort -u | head -1 | sed "s|^$OUT/||")"
for k in "b node_modules" "c package.json"; do
  set -- $k
  E="$OUT/c152$1-proj"; rmrf "$E"; mkdir -p "$E/p"; cp -r "$X/fuzz" "$E/p/fuzz"; cp -r "$V" "$E/p/impl"
  if [ "$2" = node_modules ]; then mkdir -p "$E/node_modules/fv-planted"; canary "$E/node_modules/fv-planted/index.js" ancestor-node-modules
  else mkdir -p "$E/x"; canary "$E/x/index.js" ancestor-package-json; printf '{"imports": {"#fv-planted": "./x/index.js"}}\n' > "$E/package.json"; fi
  jsrun "c152${1}_ancestor" "$E/p/impl" "" "$E/p/fuzz" -- --runs 2000; rc=$?; j="$OUT/c152${1}_ancestor/run/fuzz.json"
  { [ $rc -eq 3 ] && jq -e --arg w "$E/$2" '.detail | contains("Node would read") and contains($w)' "$j" > /dev/null \
    && [ ! -e "$OUT/c152${1}_ancestor/run/build" ] && [ "$(ls "$P" | grep -c '^ran-')" -eq 0 ]; } \
    || r+="($1) exit=$rc canaries_ran=$(ls "$P" | grep -c '^ran-') [$(jq -r .detail "$j" 2>/dev/null | cut -c1-120)]; "
done
# (d) a node_modules above the harness's driver (a copy of the harness), (e) above the run's Jazzer.js tree
H="$OUT/c152d-tree/h"; rmrf "$OUT/c152d-tree"; hcopy "$H"; mkdir -p "$OUT/c152d-tree/node_modules/fv-planted"
canary "$OUT/c152d-tree/node_modules/fv-planted/index.js" above-driver
jsrun c152d_above_driver "$X/impl" "$H" "" -- --runs 2000; rc=$?; j="$OUT/c152d_above_driver/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e --arg w "$OUT/c152d-tree/node_modules" '.detail | contains("Node would read") and contains($w)' "$j" > /dev/null \
  && [ ! -e "$OUT/c152d_above_driver/run/build" ]; } || r+="(d) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-120)]; "
JS_PRE='mkdir -p "$OUT/$id/node_modules/fv-planted"; canary "$OUT/$id/node_modules/fv-planted/index.js" above-jazzer' \
  jsrun c152e_above_jazzer "$X/impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c152e_above_jazzer/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e --arg w "$OUT/c152e_above_jazzer/node_modules" '.detail | contains("Node would read") and contains($w)' "$j" > /dev/null \
  && [ ! -e "$OUT/c152e_above_jazzer/run/build" ]; } || r+="(e) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-120)]; "
[ "$(ls "$P" | grep -c '^ran-')" -eq 0 ] && [ -z "$(find "$OUT/c152d-tree" "$OUT/c152e_above_jazzer" -maxdepth 4 -name 'ran-*' 2>/dev/null)" ] \
  || r+="canaries ran: $(ls "$P" | grep '^ran-' | tr '\n' ' '); "
if [ -n "$se" ]; then
  echo "c152_js_node_env ERROR $se"; fails=1
elif [ -z "$r" ]; then
  echo "c152_js_node_env OK (a) NODE_OPTIONS, NODE_PATH, NODE_EXTRA_CA_CERTS, npm_config_*, JAZZER_*, a planted HOME/.node_modules: PASS, no canary ran (they can write only in the processes outside the jail: the version queries), $pa; in the jailed fuzz processes each planted module was not found, npm silent; HOME's .node_libraries and .npmrc too; (b) node_modules, (c) package.json above the implementation and binding, a node_modules (d) above the driver, (e) above the Jazzer.js tree: ERROR before any build [$(jq -r '.detail | .[0:90]' "$OUT/c152b_ancestor/run/fuzz.json")]"
else
  echo "c152_js_node_env WRONG $r"; fails=1
fi
fi
exit $fails
