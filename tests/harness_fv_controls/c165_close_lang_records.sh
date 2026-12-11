#!/usr/bin/env bash
# c165_close_lang_records.sh OUTDIR — control c165: CLOSE stops at a language's own record check, for Go, JVM and JS.
# One task (the conservation fixture, under an FV_ROOT of this control's own) is copied once per case with the
# language set and the state CLOSE; its audit verdict is PASS and its fuzz record is written here, so no campaign runs.
# For each language:
#   - a complete record passes that language's block and is refused at the check after it (the lock digests: the gate
#     verdict carries none). Its refusal is the reference: what CLOSE says once a language block let a record through;
#   - an incomplete record (Go: no package_dirs; JVM: no jni_bridge_sha256; JS: no napi_bridge_sha256) is refused BY
#     that language's block: exit 3, state ERROR, no closure.json or closure.md, and the LAST history entry is the
#     language's own refusal naming the missing field. A block that records the refusal and carries on ends with
#     another refusal last (or CLOSED): WRONG, with what it saw.
# Red: v0.4.2's first release candidate (the Go and JVM blocks without their `return 3`): (go) and (jvm) WRONG,
# (js) OK. Prints one line "c165_close_lang_records OK|WRONG|ERROR ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:?usage: c165_close_lang_records.sh OUTDIR}"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c165.XXXX")" && pwd)
H=$(printf 'c165%.0s' $(seq 16))   # 64 hex digits
R="$W/root"; mkdir -p "$R/tasks" "$R/tmp" "$W/audit" || { echo "c165_close_lang_records ERROR setup: its directories could not be made"; exit 2; }
FT=(env FV_ROOT="$R" python3 -I "$ROOT/scripts/formal_task.py"); T="c165-$$"
P="$W/p"; se=""
cp -r "$ROOT/fixtures/conservation" "$P" && rm -rf "${P:?}/.lake" && cp -r "$ROOT/fixtures/conservation_cpp" "$P-cpp" || se+="the fixture copy failed; "
[ -n "$se" ] || "${FT[@]}" init "$T" --project "$P" --lock "$ROOT/locks/conservation.sha256" --cmake-dir "$P-cpp/fuzz" --target diff_transfer \
  > "$W/init.out" 2>&1 || se+="init failed: $(tail -1 "$W/init.out" | cut -c1-120); "
echo '{"verdict": "PASS", "stages": {}}' > "$W/audit/verdict.json" || se+="the gate verdict could not be written; "
[ -z "$se" ] || { echo "c165_close_lang_records ERROR setup: $se"; exit 2; }
# The complete records: exactly what each block reads, as a clean run records it.
rec() { # rec LANG -> a complete fuzz record of LANG
  local base='{"verdict": "PASS", "draft": false, "test_hooks": [], "env": {"overrides": [], "trees": {}}}'
  case $1 in
    go)  jq -n --arg h "$H" "$base"' | .lang = "go" | .env.trees.go = {match: "yes", pinned: $h, sha256: $h}
           | .go = {toolchain: "go1.27.4", toolchain_tree_sha256: $h, go_mod_sum_sha256: $h, go_env: {GOPROXY: "off"}, package_dirs: ["impl"]}' ;;
    jvm) jq -n --arg h "$H" "$base"' | .lang = "jvm" | .jvm = {jdk_tree_sha256: $h, jazzer_tree_sha256: $h, impl_classes_sha256: $h,
           driver_classes_sha256: $h, binding_classes_sha256: $h, jni_bridge_sha256: $h, binding: "jni", kotlin_sources: false}' ;;
    js)  jq -n --arg h "$H" "$base"' | .lang = "js" | .js = {node_tree_sha256: $h, node_modules_sha256: $h, package_lock_sha256: $h,
           napi_bridge_sha256: $h, oracle_sha256: $h, lean_runtime_sha256: $h, driver_sha256: $h, node_tree_pin: $h, node_modules_pin: $h}' ;;
  esac; }
close_case() { # close_case NAME LANG JQ-EDIT LABEL: a task in CLOSE with that record; sets rc, st, why, cl, and inh (how
  # many history entries are LABEL's own refusal, "CLOSE refused: the LABEL fuzz record lacks ...")
  local n="$1" l="$2" f="$3" lb="$4" d="$W/couple-$1"
  mkdir -p "$d" "$R/tasks/$T-$n" && rec "$l" | jq "$f" > "$d/fuzz.json" \
    && jq --arg a "$W/audit" --arg c "$d" --arg t "$T-$n" --arg l "$l" '.task = $t | .state = "CLOSE" | .cpp.lang = $l | .last_audit = $a | .last_couple = $c' \
         "$R/tasks/$T/state.json" > "$R/tasks/$T-$n/state.json" || { se+="($n) the record or the task state could not be written; "; return 1; }
  "${FT[@]}" close "$T-$n" >> "$W/close.out" 2>&1; rc=$?
  local sj="$R/tasks/$T-$n/state.json"
  st=$(jq -r .state "$sj" 2>/dev/null); why=$(jq -r '.history[-1].note // ""' "$sj" 2>/dev/null)
  inh=$(jq -r --arg p "CLOSE refused: the $lb fuzz record lacks " '[.history[].note // "" | select(startswith($p))] | length' "$sj" 2>/dev/null)
  cl=$({ [ -e "$R/tasks/$T-$n/closure.json" ] || [ -e "$R/tasks/$T-$n/closure.md" ]; } && echo yes || echo no); }
r=""; okline=""
for c in "go:Go:package_dirs:del(.go.package_dirs)" "jvm:JVM:jni_bridge_sha256:del(.jvm.jni_bridge_sha256)" "js:JS:napi_bridge_sha256:del(.js.napi_bridge_sha256)"; do
  IFS=: read -r l name key edit <<< "$c"
  close_case "$l-full" "$l" . "$name" || break; ref=$why; refst=$st
  if [ $rc -ne 3 ] || [ "$refst" != ERROR ] || [[ "$ref" == *"fuzz record lacks"* ]] || [[ "$ref" != "CLOSE refused: the lock digests differ"* ]]; then
    se+="($l) setup: the complete $name record was not refused at the lock digests (rc=$rc state=$refst [${ref:0:100}]); "; continue; fi
  close_case "$l-part" "$l" "$edit" "$name" || break
  if [ $rc -eq 3 ] && [ "$st" = ERROR ] && [ "$cl" = no ] && [[ "$why" == "CLOSE refused: the $name fuzz record lacks "*"$key"* ]]; then
    okline+="($l) without $key: ERROR, no closure, last [${why:0:60}]; "
  elif [ "${inh:-0}" -ge 1 ] && { [ "$why" = "$ref" ] || [ "$st" = CLOSED ] || [ "$cl" = yes ]; }; then
    r+="($l) CLOSE carried on past the $name refusal (recorded $inh time(s), not last): a record without $key ended rc=$rc state=$st closure=$cl, last history entry [${why:0:90}] (the complete record's: [${ref:0:40}]); "
  else r+="($l) a record without $key: close rc=$rc state=$st closure=$cl [${why:0:110}]; "; fi
done
if [ -n "$se" ]; then echo "c165_close_lang_records ERROR setup: $se"; exit 2; fi
if [ -z "$r" ]; then
  echo "c165_close_lang_records OK a complete record passes each language's block (then refused at the lock digests); an incomplete one ends there: ${okline% }"
else echo "c165_close_lang_records WRONG ${r% }"; exit 1; fi
