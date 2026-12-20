#!/usr/bin/env bash
# lang_rehearsal.sh [LANG...] — scripts/formal_task.py end to end for each implementation language:
# SPEC_LOCK -> DECOMPOSE -> DISCHARGE -> AUDIT -> COUPLE (10 s) -> CLOSE on the harness's examples, then
# the same task with the example's drift implementation (--impl-dir), which must reach CPP_BUGFIX. The drift
# task's COUPLE has an execution budget (DRIFT_RUNS), not a wall-clock one: a 10 s campaign missed the EVM
# drift once at 878 executions/s (finds so far at 4646 to 9204 executions, 23 runs), so its power must not depend on
# the host's load. The clean task keeps --fuzz-time 10 (a PASS there needs no detection power, and it keeps
# the time-bounded campaign path in the rehearsal).
#   cpp     examples/risk-limit        (impl, impl-buggy)
#   go      examples/risk-limit-go     (impl, impl-drift)
#   rust    examples/risk-limit-rust   (impl, impl-drift)
#   python  examples/risk-limit-py     (impl, impl-drift)
#   evm     examples/risk-limit-evm    (contract, contract-drift)
#   tron-tvm examples/token-faucet-tron-tvm (contract, contract-drift)
#   jvm     examples/risk-limit-jvm    (impl, impl-drift)
#   js      examples/risk-limit-js     (impl, impl-drift)  (not in the default list: name it)
# Checks per language: the closure's fuzz.lang is the task's, the implementation digests list the
# example's own files (not a C++ default), the evm / tron-tvm / jvm pins are recorded in the closure for those languages
# (go: the closure's fuzz.go record, its tree digest the one the environment record shows matching the pin, and the go
# pins line in closure.md), and the
# drift task's bugfix record names the language. Every example is copied first: the COUPLE corpus
# merge writes only to the copy. Exit 0 iff every language behaves as expected.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/scripts/lib.sh"
FT="python3 -I $ROOT/scripts/formal_task.py"
W="$FV_ROOT/work/lang-rehearsal"; TASKS="$FV_ROOT/tasks"
DRIFT_RUNS=100000   # over 10x the largest find so far (9204 executions, EVM)
# The pre-sign rehearsal (tests/presign_rehearsal.sh) sets FV_TEST_HOOK_REHEARSAL_KEY in its own environment: a task
# that closes then ends in REHEARSED (never a closure). Any other run must end CLOSED.
CLOSED_STATE=CLOSED; [ -n "${FV_TEST_HOOK_REHEARSAL_KEY:-}" ] && CLOSED_STATE=REHEARSED
ub() { grep -qs "^binding $2 $3\$" "$1/spec/coupling.pins" || echo "--unsigned-binding=$4"; }   # ub PROJECT LANG TARGET REASON: needed until the lock signs this binding
langs=("$@"); [ ${#langs[@]} -gt 0 ] || langs=(cpp go rust python evm tron-tvm)
# A --lang js run left by SIGKILL keeps read-only files (its Jazzer.js tree, bridge, oracle, wrappers): made writable first.
fails=0; [ ! -e "${W:?}" ] || chmod -R u+w -- "$W" 2>/dev/null; rm -rf "${W:?}"; mkdir -p "$W" "$TASKS"
# A run identifier first, so a reader can tell one run's log from another's.
echo "RUN $(date +%Y%m%dT%H%M%S)-$$ harness $(python3 -I "$ROOT/scripts/formal_task.py" harness | jq -c '{commit, dirty, changed, unlisted, extra}')"
for lang in "${langs[@]}"; do
  case "$lang" in
    cpp) ex=risk-limit; lean=risk-limit/lean; lock=risk-limit; fz=cpp/fuzz; good=cpp/impl; bad=cpp/impl-buggy; tgt=diff_risk; given=1 ;;
    go) ex=risk-limit-go; lean=risk-limit/lean; lock=risk-limit; fz=fuzz; good=impl; bad=impl-drift; tgt=diff_risk; given=0 ;;
    rust) ex=risk-limit-rust; lean=risk-limit/lean; lock=risk-limit; fz=fuzz; good=impl; bad=impl-drift; tgt=diff_risk; given=0 ;;
    python) ex=risk-limit-py; lean=risk-limit/lean; lock=risk-limit; fz=fuzz; good=impl; bad=impl-drift; tgt=diff_risk; given=0 ;;
    evm) ex=risk-limit-evm; lean=risk-limit/lean; lock=risk-limit; fz=fuzz; good=contract; bad=contract-drift; tgt=diff_risk; given=0 ;;
    tron-tvm) ex=token-faucet-tron-tvm; lean=token-faucet-tron-tvm/lean; lock=token-faucet; fz=fuzz; good=contract; bad=contract-drift; tgt=diff_faucet; given=0 ;;
    jvm) ex=risk-limit-jvm; lean=risk-limit/lean; lock=risk-limit; fz=fuzz; good=impl; bad=impl-drift; tgt=diff_risk; given=0 ;;
    js) ex=risk-limit-js; lean=risk-limit/lean; lock=risk-limit; fz=fuzz; good=impl; bad=impl-drift; tgt=diff_risk; given=0 ;;
    # TON-TVM wallets (--lang ton-tvm): the signed spec with its coupling pins, CLOSED; no drift task here (the
    # wallets' drifts are control c77's: a patched code whose hash is pinned in the control's own fv.toml).
    ton-v1r3|ton-v2r2|ton-v3r2|ton-v4r2|ton-v5r1|ton-hl3)
      w=${lang#ton-}; case "$w" in hl3) ex=highload-v3-ton-tvm; lock=highload-v3 ;; *) ex=wallet-$w-ton-tvm; lock=wallet-$w ;; esac
      lean=$ex/lean; fz=fuzz; good=contract; bad=""; tgt=diff_wallet; given=0 ;;
    *) echo "WRONG unknown language $lang"; fails=1; continue ;;
  esac
  fl=$lang; case "$lang" in ton-*) fl=ton-tvm ;; esac   # the --lang the task runs
  for kind in good bad; do
    [ "$kind" = bad ] && [ -z "$bad" ] && continue
    T="lang-$lang-$kind"; D="$W/$T"; [ ! -e "$TASKS/$T" ] || chmod -R u+w -- "$TASKS/$T" 2>/dev/null; rm -rf "${TASKS:?}/$T"; mkdir -p "$D"
    cp -r "$ROOT/examples/$lean" "$D/lean"; rm -rf "$D/lean/.lake"; cp -r "$ROOT/examples/$ex" "$D/ex"
    # A tree CLOSE can record (it refuses a project in no repository and without .source-commit): the copies committed.
    (cd "$D" && git init -q && git add -A && git -c user.name=rehearsal -c user.email=rehearsal@localhost commit -qm "$T") \
      || { echo "WRONG $T: cannot commit the copies"; fails=1; continue; }
    impl_args=(); [ "$kind" = bad ] && impl_args=(--impl-dir "$D/ex/$bad")
    [ "$kind" = good ] && [ "$given" = 1 ] && impl_args=(--impl-dir "$D/ex/$good")
    budget=(--fuzz-time 10); [ "$kind" = bad ] && budget=(--fuzz-runs "$DRIFT_RUNS")
    $FT init "$T" --project "$D/lean" --lock "$ROOT/locks/$lock.sha256" --cmake-dir "$D/ex/$fz" --target "$tgt" \
      --lang "$fl" "${impl_args[@]}" "${budget[@]}" > "$D/init.out" 2>&1 || { echo "WRONG $T: init failed: $(tail -2 "$D/init.out")"; fails=1; continue; }
    for step in spec-lock "decompose --by rehearsal" discharge audit couple "close $(ub "$D/lean" "$fl" "$tgt" lang-rehearsal)"; do
      $FT $step "$T" >> "$D/steps.out" 2>&1; rc=$?
      st=$(jq -r .state "$TASKS/$T/state.json")
      [ "$st" = CPP_BUGFIX ] || [ "$st" = "$CLOSED_STATE" ] || [ $rc -eq 0 ] || break
      [ "$st" = CPP_BUGFIX ] && break
    done
    st=$(jq -r .state "$TASKS/$T/state.json"); C="$TASKS/$T/closure.json"
    if [ "$kind" = good ]; then
      want_dir="$D/ex/$good"
      if [ "$st" = "$CLOSED_STATE" ] && jq -e --arg l "$fl" --arg d "$(cd "$want_dir" && pwd)" '.fuzz.lang == $l and .fuzz.verdict == "PASS"
           and .source_digests.impl.lang == $l and .source_digests.impl.dir == $d and (.source_digests.impl.files | length) > 0
           and (if ($l == "evm") then (.fuzz.evm | type) == "object" elif ($l == "tron-tvm") then (.fuzz.tron_tvm | type) == "object"
                elif ($l == "ton-tvm") then (.fuzz.ton_tvm | type) == "object" and (.fuzz.ton_tvm.coupling_pins.file_sha256 | type) == "string"
                elif ($l == "go") then .fuzz.evm == null and (.fuzz.go | type) == "object" and (.fuzz.go.toolchain | startswith("go1."))
                  and .fuzz.go.toolchain_tree_sha256 == .fuzz.env.trees.go.sha256 and .fuzz.env.trees.go.match == "yes"
                  and (.fuzz.go.go_mod_sum_sha256 | length) == 64 and (.fuzz.go | has("impl_archive_sha256") | not) and .fuzz.go.go_env.GOPROXY == "off"
                elif ($l == "jvm") then .fuzz.evm == null and .fuzz.tron_tvm == null and (.fuzz.jvm | type) == "object"
                  and (.fuzz.jvm.jdk_tree_sha256 | type) == "string" and (.fuzz.jvm.jazzer_tree_sha256 | type) == "string"
                  and (.fuzz.jvm.impl_classes_sha256 | type) == "string" and .fuzz.env.trees.jdk21.match == "yes" and .fuzz.env.trees.jazzer.match == "yes"
                elif ($l == "js") then (.fuzz.js | type) == "object" and .fuzz.evm == null
                else .fuzz.evm == null and .fuzz.tron_tvm == null end)
           and (if ($l == "evm" or $l == "tron-tvm") then .deployed_code.hash_given == false   # their fv.toml names no deployed hash (c176)
                elif $l == "ton-tvm" then .deployed_code.hash_given == true else has("deployed_code") | not end)' "$C" > /dev/null \
         && grep -q "language: \`$fl\`" "$TASKS/$T/closure.md" \
         && { [ "$fl" != go ] || grep -q '^- go pins: .*toolchain_tree_sha256 `' "$TASKS/$T/closure.md"; } \
         && { [ "$fl" != jvm ] || grep -q '^- jvm pins: .*jdk_tree_sha256 `[0-9a-f]\{64\}`' "$TASKS/$T/closure.md"; } \
         && { [ "$fl" != js ] || { jq -e --arg n "$FV_NODE_TREE_SHA256" --arg m "$FV_JAZZERJS_NODE_MODULES_SHA256" \
                '.fuzz.js.node_tree_sha256 == $n and .fuzz.js.node_modules_sha256 == $m and (.fuzz.js.package_lock_sha256 | type) == "string"
                 and (.fuzz.js.napi_bridge_sha256 | type) == "string" and (.fuzz.js.driver_sha256 | type) == "string"
                 and (.fuzz.js.oracle_sha256 | type) == "string" and (.fuzz.js.lean_runtime_sha256 | type) == "string"' "$C" > /dev/null \
                && grep -q "^- js pins: .*node_modules_sha256 \`$FV_JAZZERJS_NODE_MODULES_SHA256\`" "$TASKS/$T/closure.md"; }; }; then
        echo "OK    $lang: $CLOSED_STATE, closure fuzz.lang $fl, impl $(jq -r '.source_digests.impl.files | length' "$C") file(s) from $good$([ "$fl" = evm ] || [ "$fl" = tron-tvm ] || [ "$fl" = ton-tvm ] || [ "$fl" = go ] || [ "$fl" = js ] && echo ", $fl pins recorded")$([ "$fl" = jvm ] && echo ", closure fuzz.jvm: JDK and Jazzer trees, impl classes $(jq -r '.fuzz.jvm.impl_classes_sha256 // "none" | .[0:12]' "$C")")"
      else
        # The line names the language's own closure record and its type (closure fuzz.<lang> null, object, ...), and
        # whether closure.md names the language, so a red's reason can be read from it. C++, Rust and Python keep no
        # record of their own, which the line says instead of a type.
        case "$fl" in
          cpp|rust|python) rec="closure fuzz.${fl//-/_} not kept for this language" ;;
          *) rec="closure fuzz.${fl//-/_} $(jq -r --arg k "${fl//-/_}" '.fuzz[$k] | type' "$C" 2>/dev/null || echo unreadable)" ;;
        esac
        echo "WRONG $lang: state $st $(jq -c '{lang: .fuzz.lang, verdict: .fuzz.verdict, impl: .source_digests.impl.dir}' "$C" 2>/dev/null) $rec, closure.md language line $(grep -q "language: \`$fl\`" "$TASKS/$T/closure.md" 2>/dev/null && echo present || echo missing) $(tail -3 "$D/steps.out" | tr '\n' ' ' | cut -c1-300)"; fails=1
      fi
    else
      B=$(ls "$TASKS/$T"/cpp-bugfix-*.json 2>/dev/null | head -1)
      if [ "$st" = CPP_BUGFIX ] && [ -n "$B" ] && jq -e --arg l "$fl" '.lang == $l' "$B" > /dev/null \
         && jq -e --arg l "$fl" '.lang == $l and .verdict == "FAIL"' "$(jq -r .last_couple "$TASKS/$T/state.json")/fuzz.json" > /dev/null; then
        echo "OK    $lang: drift ($bad) -> CPP_BUGFIX: $(jq -r .detail "$B" | cut -c1-120)"
      else
        echo "WRONG $lang: drift task state $st (want CPP_BUGFIX) $(tail -3 "$D/steps.out" | tr '\n' ' ' | cut -c1-300)"; fails=1
      fi
    fi
  done
done
exit $fails
