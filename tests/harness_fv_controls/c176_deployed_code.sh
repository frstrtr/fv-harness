#!/usr/bin/env bash
# c176_deployed_code.sh OUTDIR C1DIR — control c176: the receipt of a contract says whether a deployed contract's code
# hash was given (scripts/formal_task.py deployed_code). C1DIR is run_controls.sh's c1_clean (a gate PASS of the
# conservation fixture under its signed lock); the campaign records are crafted, so no contract runtime is needed.
#   EVM and TRON-TVM, without expect_runtime_sha256: (a), (b) the task closes; closure.json "deployed_code" has
#   hash_given false, and closure.md, above its title, says "NO DEPLOYED BYTECODE HASH GIVEN" with the compiled hash;
#   with it: (c), (d) closed, hash_given true, the line says that the hash was not read from the chain;
#   (e) an EVM record whose expected hash is not the compiled one: refused; (f) C++: closed, no such field or line.
#   TON-TVM needs a signed lock with coupling pins: its two cases are in control c146, (d) and (e).
# Red: formal_task.py before this check: (a) to (d) close with no such field or line, and (e) closes.
# Prints one line "c176_deployed_code OK|WRONG|ERROR ...". The tasks are removed at the end.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; . "$ROOT/scripts/lib.sh"
OUT="${1:?usage: c176_deployed_code.sh OUTDIR C1DIR}"; C1="${2:?C1DIR}"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c176.XXXX")" && pwd); r=""
CLOSED_STATE=CLOSED; [ -n "${FV_TEST_HOOK_REHEARSAL_KEY:-}" ] && CLOSED_STATE=REHEARSED
L="$ROOT/locks/conservation.sha256"; LD=$(sha256sum < "$L" | cut -d' ' -f1); FT="$ROOT/scripts/formal_task.py"
ID="c176-$(basename "$W" | cut -d. -f2 | tr -c 'A-Za-z0-9\n' '-')"; TASKS=()
trap 'for t in "${TASKS[@]}"; do rm -rf "${FV_ROOT:?}/tasks/${t:?}"; done' EXIT
setup() { echo "c176_deployed_code ERROR setup: $1 (see $W)"; exit 2; }
[ "$(jq -r .verdict "$C1/run/verdict.json" 2>/dev/null)" = PASS ] || setup "no gate PASS in $C1/run"
P="$W/project"; cp -r "$C1/project" "$P" && rm -rf "${P:?}/.lake" && cp -r "$ROOT/fixtures/conservation_cpp/impl" "$ROOT/fixtures/conservation_cpp/fuzz" "$W/" || setup "the copies"
(cd "$P" && git init -q && git add -A && git -c user.name=c176 -c user.email=c176@localhost commit -qm c176) || setup "the project's repository"
python3 -I "$ROOT/scripts/source_digests.py" --impl-dir "$W/impl" --binding-dir "$W/fuzz" --exclude "$W/fuzz/corpus" > "$W/src.json" || setup "the source record"
H=$(python3 -I "$FT" harness | jq -c '{before: ., after: .} | {audit: ., couple: .}')   # as AUDIT and COUPLE leave it (c173)
A=$(printf 'a%.0s' $(seq 64)); B=$(printf 'b%.0s' $(seq 64))
ub() { grep -qs "^binding $2 $3\$" "$1/spec/coupling.pins" || echo "--unsigned-binding=$4"; }   # ub PROJECT LANG TARGET REASON: needed until the lock signs this binding
close() { # close KEY LANG EXPECTED_HASH : compiled hash A
  local t="$ID$1" d="$W/$1"; TASKS+=("$t"); mkdir -p "$d" "$FV_ROOT/tasks/$t"
  jq -n --arg l "$2" --arg e "$3" --arg g "$A" --arg d "$LD" --slurpfile s "$W/src.json" --arg ps "$(sha256sum < "$P/spec/coupling.pins" 2> /dev/null | cut -d' ' -f1)" '{lang: $l, verdict: "PASS", lock_digest: $d,
    source_digests: $s[0], corpus: ($s[0].binding_dir + "/corpus"), env: {overrides: []}, classes: {inputs: 10, retention: {complete: true, runs: 200000, retained: []}},
    rehearsal: ($ENV.FV_TEST_HOOK_REHEARSAL_KEY // null), binding_signature: (if $ps == "" then null else {file_sha256: $ps} end)}
    + ({runtime_sha256: $g, expect_runtime_sha256: $e} as $c | if $l == "evm" then {evm: $c} elif $l == "cpp" then {} else {tron_tvm: ($c + {java_tron_commit: "c176",
       chain_profile: {sha256: $g}, driver_config: "c176", classpath_manifest_sha256: $g, jdk_tree_sha256: $g, processes: {with_transactions: 1}})} end)' > "$d/fuzz.json"
  jq -n --arg t "$t" --arg p "$P" --arg l "$L" --arg d "$LD" --arg a "$C1/run" --arg c "$d" --arg w "$W" --arg g "$2" --argjson h "$H" '{harness: $h, task: $t, state: "CLOSE",
    project: $p, lock: $l, lock_digest: $d, lang: $g, cpp: {lang: $g, cmake_dir: ($w + "/fuzz"), impl_dir: ($w + "/impl"), target: "diff_transfer"},
    last_audit: $a, last_couple: $c, history: [], stubs: {}, rounds: 0}' > "$FV_ROOT/tasks/$t/state.json"
  python3 -I "$FT" close "$t" $(ub "$P" "$2" diff_transfer c176) > "$d/close.out" 2>&1; rc=$?; cp -r "$FV_ROOT/tasks/$t" "$d/task"; st=$(jq -r .state "$d/task/state.json" 2>/dev/null)
  head_=$(sed '/^# Closure report/,$d' "$d/task/closure.md" 2>/dev/null | grep '^DEPLOYED CODE: '); f=$(jq -c .deployed_code "$d/task/closure.json" 2>/dev/null); }
bad() { r+="($1) exit $rc, state $st, field ${f:0:70}, line [${head_:0:90}] [$(tail -1 "$W/$1/close.out" | cut -c1-110)]; "; }
for k in "a evm" "b tron-tvm"; do set -- $k; close "$1" "$2" ""
  { [ $rc = 0 ] && [ "$st" = "$CLOSED_STATE" ] && jq -e --arg a "$A" '.hash_given == false and .compiled == $a' <<< "$f" > /dev/null \
    && [[ "$head_" == "DEPLOYED CODE: NO DEPLOYED BYTECODE HASH GIVEN: "*"$A"*"not about a contract on a chain"* ]]; } || bad "$1"; done
for k in "c evm" "d tron-tvm"; do set -- $k; close "$1" "$2" "$A"
  { [ $rc = 0 ] && [ "$st" = "$CLOSED_STATE" ] && jq -e '.hash_given == true' <<< "$f" > /dev/null \
    && [[ "$head_" == *"$A"*"equals the hash given in fv.toml"*"did not read that hash from the chain"* ]]; } || bad "$1"; done
close e evm "$B"; { [ $rc = 3 ] && [ "$st" = ERROR ] && [ ! -e "$W/e/task/closure.json" ] && grep -q 'is not the expect_runtime_sha256 it names' "$W/e/close.out"; } || bad e
close f cpp ""; { [ $rc = 0 ] && [ "$st" = "$CLOSED_STATE" ] && [ "$f" = null ] && [ -z "$head_" ]; } || bad f
if [ -z "$r" ]; then
  echo "c176_deployed_code OK (a) EVM, (b) TRON-TVM without expect_runtime_sha256: $CLOSED_STATE, closure.json hash_given false and closure.md says above its title that no deployed bytecode hash was given; (c), (d) with it: given, not read from the chain; (e) a record whose expected hash is not the compiled one: refused; (f) C++: no such line"
else echo "c176_deployed_code WRONG ${r% } (see $W)"; exit 1; fi
