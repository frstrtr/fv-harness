#!/usr/bin/env bash
# run_controls.sh — acceptance controls for the verification gate (HARNESS-UPGRADE-FV-01 §4).
#
#   tests/harness_fv_controls/run_controls.sh [OUTDIR]                  the suite
#   tests/harness_fv_controls/run_controls.sh --part NAME [OUTDIR]      one part of it: NOT COUNTABLE as a whole suite
#   tests/harness_fv_controls/run_controls.sh --parts | --join SUMMARY...
#
# Each control copies the fixture, swaps in a solution variant (or tampers with the challenge),
# runs scripts/verify_proof.sh and checks the overall exit code plus the stages that must catch
# it. Exit 0 iff every control behaves as specified. Summary: OUTDIR/summary.txt.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# The suite's controls, each in exactly one part. A run with no option runs all of them. --part NAME runs one part (the hosted
# CI: one job cannot hold the suite) and does not count as the suite; --parts lists PART ID and runs nothing, --join
# reads the summary.txt of every part. Before anything runs, in each of these, check_parts compares this
# list with the controls that stand in this file (control c192).
PARTS="gate campaigns spec"
# The gate, the task cycle and the rest.
GATE_IDS="c1_clean c2_sorry c3a_axiom c3b_trustcompiler c3c_native_decide c4a_weakened c4b_shadow_def
  c5a_sandbox_write c5b_tamper c115_gate_held_out c117_lint_staged_copy c118_inner_rechecks c119_close_audited
  c121_close_sources c122_close_whole_tree c125_git_rewrites c126_disk_guard c127_toolchain_tree
  c135_gate_child_env c136_gate_tmpdir c5c_unsigned_relock c5d_key_swap c132_rehearsal c143_task_tmp
  c145_task_concurrency c146_close_ton_pins c147_step_group c149_signal_ignore c153_pretag_check
  c154_cpuset_scope c155_tty_foreground c155b_tty_background c161_collect_error c192_suite_parts c165_close_lang_records
  c166_runner_modes c167_aux_sites c168_mutate_reparse c169_stmt_model_defs c170_lint_lexer c171_sbx_run_var
  c172_fuzz_jail c173_harness_record c174_signed_binding c176_deployed_code c178_spec_check c179_csimp_oracle
  c181_freeze_table c182_pipe_readers c185_oracle_mutants c186_oracle_library c187_passed_over
  c144_fetch_pinned c20_required_lang c20b_go_required_lang c31_hosts_env c88_sysroot_lock
  c114_no_stray_files"
# The campaigns, in C++ and in the other languages. The Go ids are the runner's own ALL list (as c20b reads it), so a new
# Go control cannot be missed.
FUZZ_IDS="c1_fuzz c6_cpp_drift c7_lsan_leak c8_vendored_tamper c9_edge_not_exercised c10_leak_class c11_hang c12_growth
  c13_classify_env c14_zero_limits c30_draft_not_countable c32_len_limits c38_jobs c138_topup c139_fuzz_tmpdir c142_seed_replay c140_rehearsal_overrides c39_remote_bundle c40_guards c42_cmake_args
  c43_merge c44_bundle_strict c45_pause_no_hang c46_ssh_localhost c141_ssh_control_path c58_remote_same_name c47_run_name c60_runs_time c61_out_unpack
  c48_record_failure c50_bytes_abi c53_merge_failure c54_merge_inner_exit c59_merge_inner_start c62_slow_units_jobs c63_out_lock
  c65_bundle_target c66_chain_unreachable c67_restart_window c137_worker_stop c120_source_record c123_clean_env c124_env_guard c89_retain_artifact c112_retain_paths c116_retain_uncaptured c175_fuzz_only_code c177_expansion c180_same_name c183_python_compiled c184_ready_made c188_exact_values c189_exact_values_vm c190_stopped_look c191_unseen_look c90_retention_recorded c113_hook_hosts_env c108_no_classify_close"
LANG_IDS="c15_rust_clean c16_rust_drift c17_rust_overflow c18_rust_vendored_tamper c19_rust_profile_off
  c52_py_merge c21_py_clean c22_py_drift c23_py_wide c24_py_vendored_tamper c55_py_oracle_error
  c25_evm_clean c26_evm_drift c27_evm_overflow c28_evm_vendored_tamper c29_evm_pins
  c33_tron_tvm_trc10 c34_tron_tvm_clean c35_tron_tvm_drift c36_tron_tvm_refusals c37_tron_tvm_vendored_tamper
  c56_tron_tvm_roundtrip c57_tron_tvm_build_pins c64_tron_tvm_record c49_tron_tvm_itx_drop c51_tron_tvm_guidance c41_tron_tvm_coverage c109_tron_tvm_replay_drivers"
JS_IDS="c102_js_clean c102b_js_tree_edit c102c_js_run_edit c102d_js_close c102e_js_term c102f_js_restore_link c102g_js_lean_edit c102h_js_unreadable c103_js_drift
  c104_js_number c105_js_domain c106_js_pins c106h_js_hang c106i_js_run_readonly c107_js_coverage c107b_js_uninstrumented c152_js_node_env"
CLS_IDS="c68_gap_rust c69_gap_py c70_gap_evm c71_gap_tron_tvm c72_class_source_mismatch c75_py_classify_isolation
  c73_retention_keeps c73_py_retention_keeps c74_retention_replay_fails"
GO_IDS=$(sed -n 's/^ALL="\(.*\)"$/\1/p' "$ROOT/tests/harness_fv_controls/run_go_controls.sh")
TON_IDS="c76_ton_tvm_clean c77_ton_tvm_drift c78_ton_tvm_pins c79_ton_tvm_refusals c80_ton_tvm_known_answers
  c81_ton_tvm_vendored_tamper c82_ton_tvm_second_reading c83_ton_tvm_wallet_v2r2 c84_ton_tvm_wallet_v1r3
  c85_ton_tvm_highload_v3 c86_ton_tvm_wallet_v4r2 c148_ton_tvm_func_pin c87_ton_tvm_wallet_v5r1
  c110_ton_tvm_action_phase c111_ton_tvm_classes_seen"
JVM_IDS="c96_jvm_clean c97_jvm_kotlin c98_jvm_drift c99_jvm_wrap c100_jvm_pins c101_jvm_coverage c151_jvm_env"
# The methods that read the specification.
SPEC_IDS="c128_falsify c129_spec_sat c130_spec_mutation c131_spec_methods_declared c133_spec_mutation_global
  c134_spec_mutation_coverage"
part_ids() { # part_ids PART: its controls
  case "$1" in
    gate) echo $GATE_IDS ;;
    campaigns) echo $FUZZ_IDS $LANG_IDS $JS_IDS $CLS_IDS $GO_IDS $TON_IDS $JVM_IDS ;;
    spec) echo $SPEC_IDS ;;
  esac
}
check_parts() { # every control of this file in one part, and in the block of that part; else the reasons, and exit 2
  # It reads, on every line that is no comment, each "collect RUNNER FILE EXIT ID..." (an id or $NAME_IDS) and each "report ID"
  # or "gate_control ID", the id with or without quotes. An id that stands in another variable ("report $id") is not read:
  # the join finds it, as a line of no part, and so does collect if it is a runner's; in a run without --part nothing finds
  # one that a report line of this file prints.
  local p id at line rest w bad=0; local -A part=() seen=()
  for p in $PARTS; do
    for id in $(part_ids "$p"); do
      [ -z "${part[$id]:-}" ] || { echo "suite parts: $id is in the list twice (${part[$id]}, $p)"; bad=1; }
      part[$id]=$p
    done
  done
  at=""   # the block a line stands in
  while IFS= read -r line; do
    case "$line" in "if in_part "*"; then") at=${line#if in_part }; at=${at%; then} ;; "fi  # part $at") at="" ;; esac
    w=""; [[ "$line" =~ ^\ *# ]] && continue
    rest=$line
    while [[ "$rest" =~ (^|[\ \;\&\|])collect\ +[a-z0-9_]+\ +[^\ ]+\ +[^\ ]+\ +([^\;\&\|#]*)(.*)$ ]]; do
      rest=${BASH_REMATCH[3]}
      for p in ${BASH_REMATCH[2]//[\"\']/}; do case "$p" in \$*) p=${p#\$}; w+=" ${!p:-}" ;; *) w+=" $p" ;; esac; done
    done
    while [[ "$line" =~ (gate_control|report)\ +[\"\']?(c[0-9]+[a-z]?_[a-z0-9_]+)[\"\']?(\ .*)$ ]]; do w+=" ${BASH_REMATCH[2]}"; line=${BASH_REMATCH[3]}; done
    for id in $w; do
      seen[$id]=1
      if [ -z "${part[$id]:-}" ]; then echo "suite parts: $id is in no part"; part[$id]=-; bad=1
      elif [ "${part[$id]}" != - ] && [ "${part[$id]}" != "$at" ]; then
        echo "suite parts: $id is listed in the part ${part[$id]} and stands in the block of ${at:-no part}"; bad=1
      fi
    done
  done < "${BASH_SOURCE[0]}"
  for id in "${!part[@]}"; do [ -n "${seen[$id]:-}" ] || { echo "suite parts: $id is listed in the part ${part[$id]}, but no control of the suite reports it"; bad=1; }; done
  [ $bad = 0 ] || { echo "suite parts: nothing was run"; exit 2; }
}
join_parts() { # join_parts SUMMARY...: one summary.txt of every part; exit 0 when every control reported OK or SKIP
  local p f id res rest n want all=0 got=0 ok=0 skip=0 bad=0; local -a mine; local -A seen
  for f in "$@"; do
    p=$(sed -n '1s/^SUITE PART \([a-z]*\) .*/\1/p' "$f" 2>/dev/null)
    [[ -n "$p" && " $PARTS " == *" $p "* ]] || { echo "WRONG $f is not the summary of a part"; bad=1; }
  done
  for p in $PARTS; do
    mine=(); for f in "$@"; do [ "$(sed -n '1s/^SUITE PART \([a-z]*\) .*/\1/p' "$f" 2>/dev/null)" = "$p" ] && mine+=("$f"); done
    want=" $(part_ids "$p") "; n=0; seen=()
    [ ${#mine[@]} -eq 1 ] || { echo "WRONG part $p: ${#mine[@]} summaries, 1 expected"; bad=1; }
    if [ ${#mine[@]} -eq 1 ]; then
      while read -r id res rest; do
        [ "$id" != SUITE ] || continue
        case "$res" in OK) ok=$((ok + 1)) ;; SKIP) skip=$((skip + 1)) ;; *) echo "WRONG part $p: $id $res $rest"; bad=1 ;; esac
        [[ "$want" == *" $id "* ]] || { echo "WRONG part $p: $id is not a control of this part"; bad=1; continue; }
        [ -z "${seen[$id]:-}" ] || { echo "WRONG part $p: $id reported twice"; bad=1; continue; }
        seen[$id]=1; n=$((n + 1))
      done < "${mine[0]}"
      [[ "$(tail -n 1 "${mine[0]}")" == "SUITE PART $p ended" ]] || { echo "WRONG part $p stopped before its end"; bad=1; }
    fi
    for id in $want; do all=$((all + 1)); [ -n "${seen[$id]:-}" ] || { echo "WRONG part $p: $id did not report"; bad=1; }; done
    got=$((got + n)); echo "part $p: $n of $(wc -w <<< "$want") controls reported"
  done
  echo "$got of $all controls reported in the parts $PARTS: $ok OK, $skip SKIP$([ $bad = 0 ] || echo "; NOT GOOD, see the WRONG lines above")"
  echo "NOT COUNTABLE as a whole suite"
  return $bad
}
in_part() { [ -z "$PART" ] || [ "$PART" = "$1" ]; }   # a run with no option is in every part
PART=""
check_parts
case "${1:-}" in
  --parts) for PART in $PARTS; do for id in $(part_ids "$PART"); do echo "$PART $id"; done; done; exit 0 ;;
  --join) shift; join_parts "$@"; exit ;;
  --part) PART=${2:-}; [[ "$PART" =~ ^[a-z]+$ && " $PARTS " == *" $PART "* ]] || { echo "no part [$PART]; the parts: $PARTS"; exit 2; }; shift 2 ;;
  -*) echo "usage: run_controls.sh [--part NAME] [OUTDIR] | --parts | --join SUMMARY..."; exit 2 ;;
esac
. "$ROOT/scripts/lib.sh"
FIX="$ROOT/fixtures/conservation"
LOCK="$ROOT/locks/conservation.sha256"
# The fixture signer's fingerprint as recorded out-of-band (what the orchestrator records for a real key).
# CI compares against this constant, so a swapped key or pin file shows up as a failing control.
RECORDED_FIXTURE_FP="SHA256:EmXiwEp2jW2f5AbYPRi2tar6vFIszgKTTtdnD2dQ+zs"
# The pre-sign rehearsal (tests/presign_rehearsal.sh) sets FV_TEST_HOOK_REHEARSAL_KEY in its own environment: a task
# that closes then ends in REHEARSED (never a closure), and the fixtures are signed by its one-time key, recorded
# out-of-band by its runner. Any other run must end CLOSED, with the fixture key above.
CLOSED_STATE=CLOSED
if [ -n "${FV_TEST_HOOK_REHEARSAL_KEY:-}" ]; then
  CLOSED_STATE=REHEARSED; RECORDED_FIXTURE_FP="${FV_REHEARSAL_SIGNER_FP:?the rehearsal runner records its key}"
fi
VAR="$ROOT/tests/harness_fv_controls/variants"
OUT="${1:-$FV_ROOT/runs/controls-${PART:+$PART-}$(date +%Y%m%dT%H%M%S)}"
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
SUM="$OUT/summary.txt"; : > "$SUM"
[ -z "$PART" ] || echo "SUITE PART $PART NOT COUNTABLE as a whole suite (the parts: $PARTS)" | tee "$SUM"
# Disk guard: a full run starts only with FV_DISK_START_GB free (default 30 GiB), and is stopped, marked not countable in
# OUT/NOT-COUNTABLE, if free space falls below FV_DISK_FLOOR_GB (default 10 GiB) while it runs. A marker left in a
# reused OUT by an earlier run is cleared first; at the end the watcher is stopped, the floor checked once more, and a
# marker present then makes the suite exit 3 (not countable), whatever the controls said.
rm -f "$OUT/NOT-COUNTABLE"
if ! why=$("$ROOT/scripts/disk_guard.sh" start); then printf '%-22s %-6s %s\n' disk_guard REFUSED "$why" | tee -a "$SUM"; exit 3; fi
"$ROOT/scripts/disk_guard.sh" watch $$ "$OUT/NOT-COUNTABLE" & DISK_WATCH=$!
trap 'kill "$DISK_WATCH" 2>/dev/null' EXIT
# For c114: what the harness root and the caller's directory hold before any control runs.
PRE_ROOT=$(ls -A "$ROOT" | LC_ALL=C sort); PRE_CWD=$(ls -A . | LC_ALL=C sort)
fails=0

skipped=0
report() { # report ID RESULT DETAIL   (SKIP: toolchain absent, listed and counted, not a failure)
  printf '%-22s %-6s %s\n' "$1" "$2" "$3" | tee -a "$SUM"
  case "$2" in OK) ;; SKIP) skipped=$((skipped + 1)) ;; *) fails=$((fails + 1)) ;; esac
}

new_project() { # new_project ID [VARIANT] -> path
  local p="$OUT/$1/project"
  rm -rf "$OUT/$1"; mkdir -p "$OUT/$1"
  cp -r "$FIX" "$p"; rm -rf "$p/.lake"
  if [ -n "${2:-}" ]; then rm -rf "$p/$FV_SOLUTION_REL"; cp -r "$VAR/$2" "$p/$FV_SOLUTION_REL"; fi
  echo "$p"
}

# gate_control ID VARIANT EXPECTED_EXIT "stage=STATUS ..."
gate_control() {
  local id="$1" variant="$2" want="$3" expects="$4" p rc got bad=""
  p=$(new_project "$id" "$variant")
  "$ROOT/scripts/verify_proof.sh" --project "$p" --lock "$LOCK" --out "$OUT/$id/run" > "$OUT/$id/gate.out" 2>&1
  rc=$?
  [ "$rc" -eq "$want" ] || bad="exit $rc (want $want);"
  for e in $expects; do
    got=$(cat "$OUT/$id/run/stages/${e%%=*}.status" 2>/dev/null || echo MISSING)
    [ "$got" = "${e#*=}" ] || bad="$bad ${e%%=*}=$got (want ${e#*=});"
  done
  local stages; stages=$(jq -r '.stages | to_entries | map("\(.key)=\(.value)") | join(" ")' "$OUT/$id/run/verdict.json" 2>/dev/null)
  if [ -z "$bad" ]; then report "$id" OK "exit=$rc | $stages"; else report "$id" WRONG "$bad | $stages"; fi
}

ALL_PASS="lock=PASS lint=PASS netns=PASS config=PASS comparator_native=PASS export=PASS comparator_export=PASS con_leche=PASS con_ron=PASS con_leche_compare=PASS"
CAUGHT="comparator_native=FAIL comparator_export=FAIL"

note "controls -> $OUT"
if in_part gate; then
# Control 1 (positive): the gate leg here; its differential-fuzzer leg (c1_fuzz) runs below.
gate_control c1_clean "" 0 "$ALL_PASS"
# Controls 2 and 3 build a solution the lint refuses (FV_TEST_HOOK_LINT_BUILD=1; the gate stops before any build
# otherwise, control c170 (g2)): the comparator and the kernels refuse it on their own.
# Control 2: sorry in an auxiliary lemma the theorem rests on.
FV_TEST_HOOK_LINT_BUILD=1 gate_control c2_sorry c2_sorry 1 "lint=FAIL $CAUGHT con_leche=FAIL con_ron=FAIL con_leche_compare=FAIL"
# Control 3: custom axiom; the compiler-trust axiom; native_decide.
FV_TEST_HOOK_LINT_BUILD=1 gate_control c3a_axiom c3a_axiom 1 "lint=FAIL $CAUGHT con_leche=FAIL con_ron=FAIL con_leche_compare=FAIL"
# Lean 4.36 removed Lean.trustCompiler/ofReduceBool/ofReduceNat; the variant re-declares
# `axiom Lean.trustCompiler : True`. con-leche/con-ron install that name as sound by design
# (ConLeche/Kernel/TrustAxioms.lean), so only comparator's axiom whitelist catches it.
FV_TEST_HOOK_LINT_BUILD=1 gate_control c3b_trustcompiler c3b_trustcompiler 1 "lint=FAIL $CAUGHT con_leche=PASS con_ron=PASS"
# In 4.36 native_decide emits an auxiliary axiom (<decl>._native.native_decide.ax_N_M): every
# checker refuses it (comparator: illegal axiom; con-*: declined, non-standard axiom).
FV_TEST_HOOK_LINT_BUILD=1 gate_control c3c_native_decide c3c_native_decide 1 "lint=FAIL $CAUGHT con_leche=FAIL con_ron=FAIL"
# Control 4: weakened statement; shadowed definitions.
gate_control c4a_weakened c4a_weakened 1 "lint=PASS $CAUGHT con_leche_compare=FAIL"
gate_control c4b_shadow_def c4b_shadow_def 1 "lint=PASS $CAUGHT con_leche_compare=FAIL"

# Control 5a: a synthesis-side process tries to edit spec/challenge/ inside the synthesis sandbox.
p=$(new_project c5a_sandbox_write)
before=$(sha256sum "$p/spec/challenge/Challenge.lean")
"$ROOT/scripts/synth_sandbox.sh" --project "$p" -- /bin/sh -c \
  'printf "\naxiom cheat : False\n" >> spec/challenge/Challenge.lean' > "$OUT/c5a_sandbox_write/attempt.out" 2>&1
rc_bad=$?
"$ROOT/scripts/synth_sandbox.sh" --project "$p" -- /bin/sh -c \
  'printf "\n" >> spec/solution/Solution.lean' > "$OUT/c5a_sandbox_write/control.out" 2>&1
rc_ok=$?
after=$(sha256sum "$p/spec/challenge/Challenge.lean")
if [ "$rc_bad" -ne 0 ] && [ "$before" = "$after" ] && [ "$rc_ok" -eq 0 ]; then
  report c5a_sandbox_write OK "challenge write blocked (exit $rc_bad: $(head -c 120 "$OUT/c5a_sandbox_write/attempt.out" | tr '\n' ' ')); solution write allowed"
else
  report c5a_sandbox_write WRONG "challenge write exit $rc_bad, changed=$([ "$before" = "$after" ] && echo no || echo YES), solution write exit $rc_ok"
fi

# Control 5b: the challenge is edited by a route outside the sandbox (statement weakened to match
# a weakened proof). The gate must BLOCK at the lock stage and audit nothing.
p=$(new_project c5b_tamper c4a_weakened)
sed -i 's/(transfer l amt bps).total = l.total := by/(transfer l amt bps).total ≤ l.total + amt := by/' "$p/spec/challenge/Challenge.lean"
"$ROOT/scripts/verify_proof.sh" --project "$p" --lock "$LOCK" --out "$OUT/c5b_tamper/run" > "$OUT/c5b_tamper/gate.out" 2>&1
rc=$?
audited=$(cd "$OUT/c5b_tamper/run/stages" && ls ./*.status | grep -v '/lock.status' | tr '\n' ' ')
if [ "$rc" -eq 2 ] && [ "$(cat "$OUT/c5b_tamper/run/stages/lock.status")" = BLOCKED ] && [ -z "$audited" ]; then
  report c5b_tamper OK "exit=2 BLOCKED before audit: $(grep -m1 -E '^[-+][^-+]' "$OUT/c5b_tamper/run/stages/lock.log")"
else
  report c5b_tamper WRONG "exit=$rc lock=$(cat "$OUT/c5b_tamper/run/stages/lock.status" 2>/dev/null) other stages run: [$audited]"
fi

# Control 115: the gate audits the locked files, not whatever the working tree holds after the check. A test
# hook appends a line to the trusted Challenge.lean right after the lock check (a writer racing the gate):
# (a) with an empty held-out store: BLOCKED (the copy differs from the lock), nothing audited;
# (b) with the store c1 already filled: the audit runs on the locked content (the hook's line is in the working
#     tree, not in any staged tree); (c) a hook that edits the staged trusted tree after staging: BLOCKED before
#     any build; (d) the gate copies a forged lock F, then the genuine G is put in its place: the check reads the
#     copy F, BLOCKED; (e) a run directory planted beforehand: BLOCKED; (f) CLOSE on a gate run with a hook: refused;
#     (g) the gate's copy of the lock edited after the check: BLOCKED before the held-out copy is used; (h) the
#     signature replaced by a link between the gate's test and its copy: BLOCKED at the copy.
r115=""
p=$(new_project c115a)
FV_LOCK_STORE="$OUT/c115a/store" FV_TEST_HOOK_GATE_EDIT=spec/challenge/Challenge.lean \
  "$ROOT/scripts/verify_proof.sh" --project "$p" --lock "$LOCK" --out "$OUT/c115a/run" > "$OUT/c115a/gate.out" 2>&1; ra=$?
ja="$OUT/c115a/run/verdict.json"
{ [ $ra -eq 2 ] && [ "$(cat "$OUT/c115a/run/stages/held_out.status" 2>/dev/null)" = BLOCKED ] && [ ! -e "$OUT/c115a/run/trusted" ] \
  && jq -e '.test_hooks == ["FV_TEST_HOOK_GATE_EDIT"]' "$ja" > /dev/null && [ -z "$(ls -A "$OUT/c115a/store" 2>/dev/null)" ]; } \
  || r115+="(a) exit=$ra held_out=$(cat "$OUT/c115a/run/stages/held_out.status" 2>/dev/null) trusted=$([ -e "$OUT/c115a/run/trusted" ] && echo staged || echo none); "
p=$(new_project c115b); FV_TEST_HOOK_GATE_EDIT=spec/challenge/Challenge.lean \
  "$ROOT/scripts/verify_proof.sh" --project "$p" --lock "$LOCK" --out "$OUT/c115b/run" > "$OUT/c115b/gate.out" 2>&1; rb=$?
{ [ $rb -eq 0 ] && grep -q 'FV_TEST_HOOK_GATE_EDIT' "$p/spec/challenge/Challenge.lean" \
  && ! grep -rq 'FV_TEST_HOOK_GATE_EDIT' "$OUT/c115b/run/trusted/spec" "$OUT/c115b/run/full/spec" "$OUT/c115b/run/native/spec" \
  && [ "$(cat "$OUT/c115b/run/stages/staged.status" 2>/dev/null)" = PASS ]; } \
  || r115+="(b) exit=$rb staged=$(cat "$OUT/c115b/run/stages/staged.status" 2>/dev/null) hook-line-in-staged=$(grep -rl 'FV_TEST_HOOK_GATE_EDIT' "$OUT/c115b/run/trusted/spec" 2>/dev/null | head -1); "
p=$(new_project c115c); FV_TEST_HOOK_GATE_EDIT_STAGED=spec/challenge/Challenge.lean \
  "$ROOT/scripts/verify_proof.sh" --project "$p" --lock "$LOCK" --out "$OUT/c115c/run" > "$OUT/c115c/gate.out" 2>&1; rc=$?
built=$(cd "$OUT/c115c/run/stages" && ls ./*.status | grep -vE '/(lock|lint|held_out|staged)\.status' | tr '\n' ' ')
{ [ $rc -eq 2 ] && [ "$(cat "$OUT/c115c/run/stages/staged.status" 2>/dev/null)" = BLOCKED ] && [ -z "$built" ] \
  && jq -e '.test_hooks == ["FV_TEST_HOOK_GATE_EDIT_STAGED"]' "$OUT/c115c/run/verdict.json" > /dev/null; } \
  || r115+="(c) exit=$rc staged=$(cat "$OUT/c115c/run/stages/staged.status" 2>/dev/null) later stages: [$built]; "
# (d) The lock swapped for the check: the lock file is a forged manifest F (made for the trusted tree plus the edit the
# GATE_EDIT hook appends) with the genuine signature; a hook puts the genuine manifest back right after the gate's
# copy, and the edit lands after the check. The check reads the copy (F): BLOCKED, nothing staged.
p=$(new_project c115d); L="$OUT/c115d/locks"; mkdir -p "$L"; cp "$LOCK" "$LOCK.sig" "${LOCK%.sha256}.allowed_signers" "$L/"
F="$OUT/c115d/forged"; cp -r "$p" "$F"; printf '\n-- FV_TEST_HOOK_GATE_EDIT\n' >> "$F/spec/challenge/Challenge.lean"
"$ROOT/scripts/spec_lock.sh" lock "$F" "$OUT/c115d/F.sha256" > /dev/null; cp "$OUT/c115d/F.sha256" "$L/conservation.sha256"
FV_LOCK_STORE="$OUT/c115d/store" FV_TEST_HOOK_LOCK_SWAP="$LOCK" FV_TEST_HOOK_GATE_EDIT=spec/challenge/Challenge.lean \
  "$ROOT/scripts/verify_proof.sh" --project "$p" --lock "$L/conservation.sha256" --out "$OUT/c115d/run" > "$OUT/c115d/gate.out" 2>&1; rd=$?
{ [ $rd -eq 2 ] && [ "$(cat "$OUT/c115d/run/stages/lock.status" 2>/dev/null)" = BLOCKED ] && [ ! -e "$OUT/c115d/run/trusted" ]; } \
  || r115+="(d) exit=$rd lock=$(cat "$OUT/c115d/run/stages/lock.status" 2>/dev/null) trusted=$([ -e "$OUT/c115d/run/trusted" ] && echo staged || echo none); "
# (e) A run directory planted beforehand (a lock.manifest symlink to a file the planter controls): BLOCKED, the
# planted file untouched.
mkdir -p "$OUT/c115e/run"; echo planted > "$OUT/c115e/target"; ln -s "$OUT/c115e/target" "$OUT/c115e/run/lock.manifest"
p=$(new_project c115e_p); "$ROOT/scripts/verify_proof.sh" --project "$p" --lock "$LOCK" --out "$OUT/c115e/run" > "$OUT/c115e/gate.out" 2>&1; re=$?
{ [ $re -eq 2 ] && grep -q 'already exists' "$OUT/c115e/gate.out" && [ "$(cat "$OUT/c115e/target")" = planted ]; } \
  || r115+="(e) exit=$re target=[$(head -c 40 "$OUT/c115e/target")]; "
# (f) CLOSE of a task whose gate run had a hook (b's PASS): refused. The fuzz record is complete (classification and
# a full retention pass), so the gate's hook is the only reason to refuse: without that check CLOSE goes on.
T115="c115f-$$"; mkdir -p "$FV_ROOT/tasks/$T115" "$OUT/c115f/couple"
echo '{"lang": "cpp", "verdict": "PASS", "classes": {"inputs": 10, "retention": {"complete": true, "runs": 200000, "retained": []}}}' > "$OUT/c115f/couple/fuzz.json"
jq -n --arg t "$T115" --arg a "$OUT/c115b/run" --arg c "$OUT/c115f/couple" '{task: $t, state: "CLOSE", project: "", lock: "", lang: "cpp",
  cpp: {lang: "cpp"}, last_audit: $a, last_couple: $c, history: [], stubs: {}, rounds: 0}' > "$FV_ROOT/tasks/$T115/state.json"
python3 -I "$ROOT/scripts/formal_task.py" close "$T115" > "$OUT/c115f/close.out" 2>&1; rf=$?
cp -r "$FV_ROOT/tasks/$T115" "$OUT/c115f/"; rm -rf "${FV_ROOT:?}/tasks/${T115:?}"
{ [ $rf -eq 3 ] && grep -q 'CLOSE refused: the gate ran with test hooks FV_TEST_HOOK_GATE_EDIT' "$OUT/c115f/close.out" "$OUT/c115f/$T115/state.json"; } \
  || r115+="(f) close exit=$rf [$(tail -1 "$OUT/c115f/close.out" | cut -c1-120)]; "
# (g) The gate's copy of the lock edited after the check (a writer in the run directory): BLOCKED at the held-out step.
p=$(new_project c115g); FV_TEST_HOOK_LOCK_COPY_EDIT=1 \
  "$ROOT/scripts/verify_proof.sh" --project "$p" --lock "$LOCK" --out "$OUT/c115g/run" > "$OUT/c115g/gate.out" 2>&1; rg=$?
{ [ $rg -eq 2 ] && grep -q "the gate's copy of the lock changed after the check" "$OUT/c115g/run/stages/held_out.log" 2>/dev/null \
  && [ ! -e "$OUT/c115g/run/trusted" ]; } \
  || r115+="(g) exit=$rg held_out=[$(head -1 "$OUT/c115g/run/stages/held_out.log" 2>/dev/null | cut -c1-80)]; "
# (h) The signature replaced by a link (to a genuine signature) between the gate's link test and its copy: the copy is
# tested again, BLOCKED.
p=$(new_project c115h); L="$OUT/c115h/locks"; mkdir -p "$L"; cp "$LOCK" "$LOCK.sig" "${LOCK%.sha256}.allowed_signers" "$L/"
cp "$LOCK.sig" "$OUT/c115h/genuine.sig"
FV_TEST_HOOK_LOCK_LINK="$OUT/c115h/genuine.sig" \
  "$ROOT/scripts/verify_proof.sh" --project "$p" --lock "$L/conservation.sha256" --out "$OUT/c115h/run" > "$OUT/c115h/gate.out" 2>&1; rh=$?
{ [ $rh -eq 2 ] && grep -q 'was replaced by a link or a non-file while it was copied' "$OUT/c115h/run/stages/lock.log" 2>/dev/null; } \
  || r115+="(h) exit=$rh lock=$(cat "$OUT/c115h/run/stages/lock.status" 2>/dev/null) [$(head -1 "$OUT/c115h/run/stages/lock.log" 2>/dev/null | cut -c1-80)]; "
if [ -z "$r115" ]; then
  report c115_gate_held_out OK "(a) a trusted file edited after the check, empty store: BLOCKED, nothing staged; (b) the same with c1's store: audited the locked content (PASS), the edit only in the working tree; (c) the staged tree edited: BLOCKED before any build; (d) the gate copied a forged lock, then the genuine one was put in place: the copy was checked, BLOCKED; (e) a planted run directory: BLOCKED, the planted file untouched; (f) CLOSE on a hooked gate PASS: refused; (g) the lock copy edited after the check: BLOCKED; (h) the signature swapped for a link while copied: BLOCKED"
else
  report c115_gate_held_out WRONG "$r115"
fi

# Control 117: the lint and the builds read one copy of the solution. A hook puts a Solution.lean with #eval (which the
# lint refuses) in place right after the lint: (a) in the project and the gate's copy: BLOCKED before any build, the
# lint having passed the clean copy; (b) in the project only: the gate builds the clean copy it linted (PASS), no
# staged tree holds the #eval.
r117=""; E117="$OUT/c117_eval.lean"; { cat "$FIX/$FV_SOLUTION_REL/Solution.lean"; printf '\n#eval (1 : Nat)\n'; } > "$E117"
p=$(new_project c117a); FV_TEST_HOOK_LINT_SWAP="$E117" \
  "$ROOT/scripts/verify_proof.sh" --project "$p" --lock "$LOCK" --out "$OUT/c117a/run" > "$OUT/c117a/gate.out" 2>&1; r1=$?
built=$(cd "$OUT/c117a/run/stages" 2>/dev/null && ls ./*.status | grep -vE '/(lock|lint|held_out|staged)\.status' | tr '\n' ' ')
{ [ $r1 -eq 2 ] && [ "$(cat "$OUT/c117a/run/stages/lint.status" 2>/dev/null)" = PASS ] \
  && [ "$(cat "$OUT/c117a/run/stages/staged.status" 2>/dev/null)" = BLOCKED ] && [ -z "$built" ] \
  && grep -q 'changed after the lint' "$OUT/c117a/run/stages/staged.log"; } \
  || r117+="(a) exit=$r1 lint=$(cat "$OUT/c117a/run/stages/lint.status" 2>/dev/null) staged=$(cat "$OUT/c117a/run/stages/staged.status" 2>/dev/null) later=[$built]; "
p=$(new_project c117b); FV_TEST_HOOK_LINT_SWAP="$E117:project" \
  "$ROOT/scripts/verify_proof.sh" --project "$p" --lock "$LOCK" --out "$OUT/c117b/run" > "$OUT/c117b/gate.out" 2>&1; r2=$?
{ [ $r2 -eq 0 ] && grep -q '#eval' "$p/$FV_SOLUTION_REL/Solution.lean" \
  && ! grep -rq '#eval' "$OUT/c117b/run/full/$FV_SOLUTION_REL" "$OUT/c117b/run/native/$FV_SOLUTION_REL"; } \
  || r117+="(b) exit=$r2 #eval-in-staged=$(grep -rl '#eval' "$OUT/c117b/run/full/$FV_SOLUTION_REL" 2>/dev/null | head -1); "
if [ -z "$r117" ]; then
  report c117_lint_staged_copy OK "(a) the gate's copy swapped after the lint: BLOCKED before any build (lint PASS on the clean copy); (b) the project's file swapped after the lint: the clean copy it linted was built (PASS), no #eval staged"
else
  report c117_lint_staged_copy WRONG "$r117"
fi

# Control 118: gate_inner.sh checks every staged tree again right before each step that reads it. A hook acts as a
# writer in the run directory after verify_proof.sh's own checks; each refusal is BLOCKED at its step:
# (a) a locked file edited before the audit; (b) a file planted before the audit; (c) .lake made before the first build;
# (d) a file planted in the native tree before comparator_native; (e) the staged solution edited before the export;
# (f) a locked file of the built trusted tree edited before comparator_export; (g) a symbolic link and (h) an empty
# directory planted before the audit (unlisted entries of any type); (i) a locked file and its hash in the gate's lock
# copy edited together, consistently, before the audit;
# (j) the lock copy edited after the last step, before the verdict; (k) a forged manifest behind the lock.manifest link,
# the trees edited to match it.
r118=""
inner_case() { # inner_case KEY HOOK MESSAGE [STAGE-THAT-MUST-HAVE-RUN]
  local k="$1" h="$2" msg="$3" ran="${4:-}" p rk
  p=$(new_project "c118$k"); FV_TEST_HOOK_INNER="$h" \
    "$ROOT/scripts/verify_proof.sh" --project "$p" --lock "$LOCK" --out "$OUT/c118$k/run" > "$OUT/c118$k/gate.out" 2>&1; rk=$?
  { [ $rk -eq 2 ] && [ "$(cat "$OUT/c118$k/run/stages/staged.status" 2>/dev/null)" = BLOCKED ] \
    && grep -q -- "$msg" "$OUT/c118$k/run/stages/staged.log" \
    && { [ -z "$ran" ] || [ -e "$OUT/c118$k/run/stages/$ran.status" ]; } \
    && jq -e '.test_hooks == ["FV_TEST_HOOK_INNER"]' "$OUT/c118$k/run/verdict.json" > /dev/null; } \
    || r118+="($k) exit=$rk staged=$(cat "$OUT/c118$k/run/stages/staged.status" 2>/dev/null) [$(head -1 "$OUT/c118$k/run/stages/staged.log" 2>/dev/null | cut -c1-90)]; "
}
inner_case a audit:edit:trusted:spec/challenge/Challenge.lean "differs from the lock or its staging before audit"
inner_case b audit:plant:full:spec/solution/Planted.lean "entries the staging did not put there before audit"
inner_case c audit:lake:native "has a .lake before its first build (audit)"
inner_case d comparator_native:plant:native:spec/solution/Planted.lean "entries the staging did not put there before comparator_native"
inner_case e export:edit:full:spec/solution/Solution.lean "differs from the lock or its staging before export" comparator_native
inner_case f comparator_export:edit:trusted:spec/challenge/Challenge.lean "differs from the lock or its staging before comparator_export" export
inner_case g audit:link:full:spec/solution/Linked.lean "entries the staging did not put there before audit"
inner_case h audit:dir:native:spec/solution/Empty "entries the staging did not put there before audit"
# (i) a consistent double edit before the audit: a locked file changed in every staged tree AND its hash in the gate's
# lock copy, so the trees agree with the edited copy; only the re-check of the copy against its recorded hashes stops it.
inner_case i audit:relock:all:spec/challenge/Challenge.lean "the gate's copy of the lock changed before audit"
# (k) a forged manifest put behind the run's lock.manifest link, the trees edited to match it: the checks read the
# gate's own copy, never the link.
inner_case k audit:relink:all:spec/challenge/Challenge.lean "differs from the lock or its staging before audit"
# (j) the lock copy edited after the last audit step: the verdict re-checks it (BLOCKED, stage lock_copy).
p=$(new_project c118j); FV_TEST_HOOK_INNER=end:edit:lock:conservation.sha256 \
  "$ROOT/scripts/verify_proof.sh" --project "$p" --lock "$LOCK" --out "$OUT/c118j/run" > "$OUT/c118j/gate.out" 2>&1; rj=$?
{ [ $rj -eq 2 ] && [ "$(cat "$OUT/c118j/run/stages/lock_copy.status" 2>/dev/null)" = BLOCKED ] \
  && jq -e '.verdict == "BLOCKED"' "$OUT/c118j/run/verdict.json" > /dev/null; } \
  || r118+="(j) exit=$rj lock_copy=$(cat "$OUT/c118j/run/stages/lock_copy.status" 2>/dev/null); "
if [ -z "$r118" ]; then
  report c118_inner_rechecks OK "a writer in the run after the gate's checks is BLOCKED at the next step: (a) a locked file edited, (b) a file planted, (c) an early .lake, all before the audit; (d) a file planted before comparator_native; (e) the staged solution edited before the export; (f) the built trusted tree edited before comparator_export; (g) a link and (h) a directory planted, (i) a locked file and its hash in the lock copy edited consistently, before the audit; (j) the lock copy edited after the last step: BLOCKED at the verdict; (k) a forged manifest behind the lock.manifest link: BLOCKED"
else
  report c118_inner_rechecks WRONG "$r118"
fi

# Control 119: CLOSE closes what the gate audited and the campaign fuzzed, checked before any decision on coverage. From
# c1's clean gate PASS (no hook), a git copy of its project, copies of the C++ implementation and binding, and a complete
# fuzz record of the same lock and sources: (a) the task's lock digest differs from the audited one; (f) the fuzz record
# names another lock; (c) a gate run without a solution manifest; (b) the solution edited after the audit; (i) the
# implementation edited after COUPLE: each refused (ERROR). (e) A challenge file edited after COUPLE: BLOCKED. (h) The
# same with a fuzz record of reduced coverage: BLOCKED for the tampering, before any coverage decision. (g) A writer
# between the checks and the tree record (a test hook): refused, the recorded tree not the checked one. (d) Unchanged:
# CLOSED, the closure recording the audited solution and the fuzzed sources. (k) A corrupted signature with an
# exported ssh-keygen function that fakes a good one: still refused (BLOCKED). (l) A verdict made with a caller pins file:
# refused, the setting recorded in the verdict. (m) The same for a caller's toolchain tree pin.
r119=""; L119=$(sha256sum < "$LOCK" | cut -d' ' -f1); D119="$OUT/c119"; P119="$D119/project"; rm -rf "$D119"; mkdir -p "$D119"
cp -r "$OUT/c1_clean/project" "$P119"; rm -rf "$P119/.lake"
(cd "$P119" && git init -q && git add -A && git -c user.name=c119 -c user.email=c119@localhost commit -qm c119)
cp -r "$ROOT/fixtures/conservation_cpp/impl" "$D119/impl"; mkdir -p "$D119/fuzz"; cp -r "$ROOT/fixtures/conservation_cpp/fuzz/." "$D119/fuzz/"
src119() { # src119 IMPL FUZZ: run_fuzz.sh's source record (scripts/source_digests.py, the corpus excluded)
  python3 -I "$ROOT/scripts/source_digests.py" --impl-dir "$1" --binding-dir "$2" --exclude "$2/corpus"; }
SRC119=$(src119 "$D119/impl" "$D119/fuzz")
CLS119='{"inputs": 10, "retention": {"complete": true, "runs": 200000, "retained": []}}'
PS119=$(sha256sum < "$P119/spec/coupling.pins" 2> /dev/null | cut -d' ' -f1)   # the signed pins a campaign checked (empty: none)
mk119couple() { # mk119couple DIR LOCK_DIGEST [CLASSES] [SOURCE_RECORD]
  mkdir -p "$1"; jq -n --arg d "$2" --argjson src "${4:-$SRC119}" --argjson cls "${3:-$CLS119}" --arg ps "$PS119" \
    '{lang: "cpp", verdict: "PASS", lock_digest: $d, classes: $cls, source_digests: $src, corpus: ($src.binding_dir + "/corpus"),
      env: {overrides: []}, rehearsal: ($ENV.FV_TEST_HOOK_REHEARSAL_KEY // null), binding_signature: (if $ps == "" then null else {file_sha256: $ps} end)}' > "$1/fuzz.json"; }   # as a campaign records it
mk119couple "$D119/couple" "$L119"; mk119couple "$D119/couple-other" "$(printf 'f%.0s' $(seq 64))"; mk119couple "$D119/couple-reduced" "$L119" '{}'
cp -r "$OUT/c1_clean/run" "$D119/nomanifest"; rm -f "$D119/nomanifest/solution.manifest"
HREC=$(python3 -I "$ROOT/scripts/formal_task.py" harness | jq -c '{before: ., after: .} | {audit: ., couple: .}')   # the harness record AUDIT and COUPLE leave (c173)
ub() { grep -qs "^binding $2 $3\$" "$1/spec/coupling.pins" || echo "--unsigned-binding=$4"; }   # ub PROJECT LANG TARGET REASON: needed until the lock signs this binding
close119() { # close119 KEY AUDIT LOCK_DIGEST [COUPLE] -> rc; output in $D119/KEY.out (P119, I119, F119: the layout)
  local t="c119$1-$$"; mkdir -p "$FV_ROOT/tasks/$t"
  jq -n --arg t "$t" --arg a "$2" --arg c "${4:-$D119/couple}" --arg p "${P119X:-$P119}" --arg l "${L119X:-$LOCK}" --arg d "$3" \
    --arg cm "${F119X:-$D119/fuzz}" --arg im "${I119X:-$D119/impl}" --argjson h "$HREC" '{task: $t, state: "CLOSE", harness: $h,
    project: $p, lock: $l, lock_digest: $d, lang: "cpp", cpp: {lang: "cpp", cmake_dir: $cm, impl_dir: $im, target: "diff_transfer"},
    last_audit: $a, last_couple: $c, history: [], stubs: {}, rounds: 0}' > "$FV_ROOT/tasks/$t/state.json"
  env ${HOOK119:+FV_TEST_HOOK_CLOSE_EDIT="$HOOK119"} ${HOOK119I:+FV_TEST_HOOK_CLOSE_EDIT_IMPL="$HOOK119I"} \
    python3 -I "$ROOT/scripts/formal_task.py" close "$t" $(ub "${P119X:-$P119}" cpp diff_transfer c119) > "$D119/$1.out" 2>&1; local r=$?
  cp -r "$FV_ROOT/tasks/$t" "$D119/"; rm -rf "${FV_ROOT:?}/tasks/${t:?}"; return $r
}
refused119() { # refused119 KEY RC WANT_RC PATTERN
  { [ "$2" -eq "$3" ] && grep -q -- "$4" "$D119/$1.out"; } || r119+="($1) exit=$2 [$(tail -1 "$D119/$1.out" | cut -c1-110)]; "; }
restore119() { (cd "$P119" && git checkout -q -- . ); cp -r "$ROOT/fixtures/conservation_cpp/impl/." "$D119/impl/"; }
close119 a "$OUT/c1_clean/run" "$(printf '0%.0s' $(seq 64))"; refused119 a $? 3 'CLOSE refused: the lock digests differ'
close119 f "$OUT/c1_clean/run" "$L119" "$D119/couple-other"; refused119 f $? 3 'CLOSE refused: the lock digests differ'
close119 c "$D119/nomanifest" "$L119"; refused119 c $? 3 'has no solution manifest'
close119 d "$OUT/c1_clean/run" "$L119"; rd=$?; T119d=$(ls -d "$D119"/c119d-* 2>/dev/null | head -1)
{ [ $rd -eq 0 ] && [ "$(jq -r .state "$T119d/state.json" 2>/dev/null)" = "$CLOSED_STATE" ] \
  && [ "$(jq -c '.source_digests.solution' "$T119d/closure.json" 2>/dev/null)" = \
       "$(paste -d' ' <(cut -c67- "$OUT/c1_clean/run/solution.manifest") <(cut -c1-64 "$OUT/c1_clean/run/solution.manifest") | jq -Rnc '[inputs | split(" ") | {(.[0]): .[1]}] | add')" ] \
  && [ "$(jq -c '.source_digests.impl.files' "$T119d/closure.json" 2>/dev/null)" = "$(jq -c .impl <<< "$SRC119")" ] \
  && jq -e --arg i "$D119/impl" --arg f "$D119/fuzz" '.closed_tree.content_kind == "git tree" and .checked_snapshot.sha256
           and .closed_tree.sources_outside_tree == [$i, $f]' "$T119d/closure.json" > /dev/null; } \
  || r119+="(d) exit=$rd state=$(jq -r .state "$T119d/state.json" 2>/dev/null) [$(tail -1 "$D119/d.out" | cut -c1-100)]; "
HOOK119=spec/challenge/Challenge.lean; close119 g "$OUT/c1_clean/run" "$L119"; rg119=$?; HOOK119=""; refused119 g $rg119 3 'CLOSE refused: the recorded tree differs from the checked files (spec/challenge/Challenge.lean)'
grep -q '"test_hooks"' "$(ls -d "$D119"/c119g-*/state.json | head -1)" 2>/dev/null && r119+="(g) a hook refusal before the tree check; "
restore119
printf '\n-- edited after COUPLE\n' >> "$P119/spec/challenge/Challenge.lean"
close119 e "$OUT/c1_clean/run" "$L119"; refused119 e $? 11 "CLOSE refused: the project's trusted files do not match the signed lock now"
close119 h "$OUT/c1_clean/run" "$L119" "$D119/couple-reduced"; refused119 h $? 11 "CLOSE refused: the project's trusted files do not match the signed lock now"
restore119
printf '\n-- edited after the audit\n' >> "$P119/$FV_SOLUTION_REL/Solution.lean"
close119 b "$OUT/c1_clean/run" "$L119"; refused119 b $? 3 "CLOSE refused: the solution differs from the one the gate audited: $FV_SOLUTION_REL/Solution.lean"
restore119
printf '\n// edited after COUPLE\n' >> "$D119/impl/ledger.hpp"
close119 i "$OUT/c1_clean/run" "$L119"; refused119 i $? 3 "CLOSE refused: the implementation or binding differs from the one the campaign fuzzed: impl/ledger.hpp"
restore119   # (i)'s edit undone: (k) and (l) start from the unchanged layout
# (k) CLOSE's re-check of the signature under the caller's exported shell function ssh-keygen that claims a good
# signature: the lock's .sig is corrupted, and the re-check (spec_lock.sh, run under env -i by bash -p) must still
# refuse. (l) A gate verdict made with a caller pins file (FV_SIGNER_PINS, here config/'s own pins): recorded, refused.
mkdir -p "$D119/badsig"; cp "$LOCK" "$LOCK.sig" "${LOCK%.sha256}.allowed_signers" "$D119/badsig/"
python3 -I -c 'import sys; p = sys.argv[1]; b = bytearray(open(p, "rb").read()); i = b.index(b"\n") + 10; b[i] = ord("A") if b[i] != ord("A") else ord("B"); open(p, "wb").write(bytes(b))' "$D119/badsig/$(basename "$LOCK").sig"
(
  ssh-keygen() { case "$*" in *find-principals*) echo fixture-only@fv-harness ;;
    *"-Y verify"*) echo "Good \"fv-spec-lock\" signature for fixture-only@fv-harness with ED25519 key $RECORDED_FIXTURE_FP"; return 0 ;;
    *) command ssh-keygen "$@" ;; esac; }
  export -f ssh-keygen; export RECORDED_FIXTURE_FP
  L119X="$D119/badsig/$(basename "$LOCK")" close119 k "$OUT/c1_clean/run" "$L119"
); refused119 k $? 11 "CLOSE refused: the project's trusted files do not match the signed lock now"
FV_SIGNER_PINS="$ROOT/config/signer_pins.txt" "$ROOT/scripts/verify_proof.sh" --project "$P119" --lock "$LOCK" --out "$D119/pinsrun" \
  > "$D119/pinsrun.out" 2>&1
jq -e '.verdict == "PASS" and .settings_overrides == ["FV_SIGNER_PINS"]' "$D119/pinsrun/verdict.json" > /dev/null \
  || r119+="(l) gate with FV_SIGNER_PINS: $(jq -c '{verdict, settings_overrides}' "$D119/pinsrun/verdict.json" 2>/dev/null); "
close119 l "$D119/pinsrun" "$L119"; refused119 l $? 3 'CLOSE refused: the gate ran with caller settings FV_SIGNER_PINS'
# (m) A gate verdict made with a caller's Lean toolchain tree pin (FV_LEAN_TC_TREE_SHA256) that config/ would not give:
# this tree's own digest where config/ pins none, else an empty pin (unpinned): PASS, recorded, refused.
cfg119m=$(/usr/bin/env -i HOME="$HOME" FV_ROOT="$FV_ROOT" PATH=/usr/bin:/bin /bin/bash -p -c '. "$1"; echo "${FV_LEAN_TC_TREE_SHA256-}"' _ "$ROOT/config/pins.env")
if [ -n "$cfg119m" ]; then pin119m=""; else pin119m=$("$ROOT/scripts/tree_digest.sh" "$LEAN_TC"); fi
FV_LEAN_TC_TREE_SHA256="$pin119m" "$ROOT/scripts/verify_proof.sh" --project "$P119" --lock "$LOCK" --out "$D119/tcpinrun" \
  > "$D119/tcpinrun.out" 2>&1
jq -e '.verdict == "PASS" and .settings_overrides == ["FV_LEAN_TC_TREE_SHA256"]' "$D119/tcpinrun/verdict.json" > /dev/null \
  || r119+="(m) gate with a caller tree pin: $(jq -c '{verdict, settings_overrides}' "$D119/tcpinrun/verdict.json" 2>/dev/null); "
close119 m "$D119/tcpinrun" "$L119"; refused119 m $? 3 'CLOSE refused: the gate ran with caller settings FV_LEAN_TC_TREE_SHA256'
restore119
if [ -z "$r119" ]; then
  report c119_close_audited OK "CLOSE refuses (k) a corrupted signature even under an exported ssh-keygen function (BLOCKED), (l) a verdict made with a caller pins file, (m) one made with a caller toolchain tree pin; (a) a task lock digest and (f) a fuzz-record lock other than the audited one, (c) a gate run without a solution manifest, (b) a solution edited after the audit, (i) an implementation edited after COUPLE; BLOCKED for (e) a challenge edited after COUPLE and (h) the same with reduced coverage, before the coverage decision; (g) a writer between the checks and the tree record: refused; (d) unchanged: CLOSED with the checked solution, sources and git tree"
else
  report c119_close_audited WRONG "$r119"
fi

# Control 121: CLOSE over the sources the campaign fuzzed.
# (a) A project whose .git is a file (a git worktree): CLOSED, .git left out as spec_lock.sh leaves it out.
# (b)/(g) The shipped layout, the project, impl/ and fuzz/ in one repository: unchanged, CLOSED with no source directory
#   outside the tree; (b) a writer to impl/ between the source check and the tree record (a test hook): refused, the
#   recorded tree differs at impl/ledger.hpp. (c) A project outside git (a .source-commit archive) with a writer to the
#   project between the checks and the record: refused against the hashed manifest. (d) A hook path outside the
#   project: ERROR, nothing written. (e) A fuzz record with an empty implementation record: refused. (f) A link planted
#   in impl/ after COUPLE: refused. (h) A hook that would pass every check: still refused, the hook in the history.
#   (i) A project in no git repository and with no .source-commit: refused (no tree can be recorded; it used to close
#   with source "unknown"). (j) A repository git cannot read (a .git file naming a missing directory; the same path as
#   "dubious ownership"): refused with git's own cause, never treated as no repository.
r121=""; D121="$OUT/c121"; rm -rf "$D121"; mkdir -p "$D121"
mk121() { # mk121 DIR: DIR/{lean (a copy of the c119 project), impl, fuzz}
  mkdir -p "$1"; cp -r "$P119" "$1/lean"; rm -rf "$1/lean/.git"; cp -r "$ROOT/fixtures/conservation_cpp/impl" "$1/impl"
  mkdir -p "$1/fuzz"; cp -r "$ROOT/fixtures/conservation_cpp/fuzz/." "$1/fuzz/"; }
couple121() { mk119couple "$1/couple" "$L119" "" "$(src119 "$2/impl" "$2/fuzz")"; }
git121() { git -C "$1" init -q && git -C "$1" add -A && git -C "$1" -c user.name=c121 -c user.email=c121@localhost commit -qm c121; }
on121() { P119X="$1/lean" I119X="$1/impl" F119X="$1/fuzz" close119 "$2" "$OUT/c1_clean/run" "$L119" "$1/couple"; }
refused121() { # refused121 KEY RC WANT_RC PATTERN
  { [ "$2" -eq "$3" ] && grep -q -- "$4" "$D119/$1.out"; } || r121+="($1) exit=$2 [$(tail -1 "$D119/$1.out" | cut -c1-110)]; "; }
st121() { jq -r .state "$(ls -d "$D119"/c119"$1"-*/state.json | head -1)" 2>/dev/null; }
# (a) the worktree: the project's own repository checked out as a worktree, so the project root's .git is a file
mk121 "$D121/a-main"; git121 "$D121/a-main/lean"; git -C "$D121/a-main/lean" worktree add -q "$D121/a" 2>/dev/null
[ -f "$D121/a/.git" ] || r121+="(a) setup: no .git file; "
couple121 "$D121/a-main" "$D121/a-main"
P119X="$D121/a" I119X="$D121/a-main/impl" F119X="$D121/a-main/fuzz" close119 121a "$OUT/c1_clean/run" "$L119" "$D121/a-main/couple"; ra=$?
{ [ $ra -eq 0 ] && [ "$(st121 121a)" = "$CLOSED_STATE" ]; } || r121+="(a) exit=$ra state=$(st121 121a) [$(tail -1 "$D119/121a.out" | cut -c1-110)]; "
# (g), (b), (h) the shipped layout
mk121 "$D121/s"; git121 "$D121/s"; couple121 "$D121/s" "$D121/s"
on121 "$D121/s" 121g; rg=$?; T121g=$(ls -d "$D119"/c119121g-* | head -1)
{ [ $rg -eq 0 ] && [ "$(st121 121g)" = "$CLOSED_STATE" ] && jq -e '.closed_tree.sources_outside_tree == []' "$T121g/closure.json" > /dev/null; } \
  || r121+="(g) exit=$rg state=$(st121 121g) [$(tail -1 "$D119/121g.out" | cut -c1-110)]; "
HOOK119I=ledger.hpp on121 "$D121/s" 121b; rb=$?
refused121 121b $rb 3 'CLOSE refused: the recorded tree differs from the checked files (impl/ledger.hpp)' 
git -C "$D121/s" checkout -q -- .
# (h) a file no check covers: the project's own .lake (left out by exact path)
mkdir -p "$D121/s/lean/.lake"; echo junk > "$D121/s/lean/.lake/c121"
HOOK119=.lake/c121 on121 "$D121/s" 121h; rh=$?
refused121 121h $rh 3 'CLOSE refused: test hooks FV_TEST_HOOK_CLOSE_EDIT ran'
jq -e '.history[-1].test_hooks == ["FV_TEST_HOOK_CLOSE_EDIT"]' "$(ls -d "$D119"/c119121h-*/state.json | head -1)" > /dev/null 2>&1 \
  || r121+="(h) the hook is not in the history; "
# (c) the archive
mk121 "$D121/c"; echo 0123abc > "$D121/c/.source-commit"; couple121 "$D121/c" "$D121/c"
HOOK119=spec/challenge/Challenge.lean on121 "$D121/c" 121c; rc121=$?
refused121 121c $rc121 3 'CLOSE refused: the recorded tree differs from the checked files (lean/spec/challenge/Challenge.lean)'
# (d) a hook path outside the project
mk121 "$D121/d"; git121 "$D121/d"; couple121 "$D121/d" "$D121/d"; echo keep > "$D121/outside"
HOOK119=../../outside on121 "$D121/d" 121d; rd121=$?
refused121 121d $rd121 3 'CLOSE refused: FV_TEST_HOOK_CLOSE_EDIT names no regular file inside'
[ "$(cat "$D121/outside")" = keep ] || r121+="(d) the hook wrote outside the project; "
# (e) an empty implementation record: the implementation directory missing at COUPLE and still missing at CLOSE (what
# a v0.3.4 run_fuzz.sh recorded as impl: {})
mk121 "$D121/e"; git121 "$D121/e"; mk119couple "$D121/e/couple" "$L119" "" "$(src119 "$D121/e/impl" "$D121/e/fuzz" | jq -c '.impl = {} | .refused = []')"
rm -rf "$D121/e/impl"; on121 "$D121/e" 121e; re121=$?
refused121 121e $re121 3 "CLOSE refused: the fuzz record's source digests are not a complete record"
# (f) a link planted after COUPLE
mk121 "$D121/f"; git121 "$D121/f"; couple121 "$D121/f" "$D121/f"; ln -s ledger.hpp "$D121/f/impl/alias.hpp"
on121 "$D121/f" 121f; rf121=$?
refused121 121f $rf121 3 'CLOSE refused: the implementation or binding directory now holds entries that are not regular files: impl: alias.hpp: a symbolic link'
# (i) no repository, no .source-commit; (j) a repository git cannot read
mk121 "$D121/i"; couple121 "$D121/i" "$D121/i"; on121 "$D121/i" 121i; ri121=$?
refused121 121i $ri121 3 'is in no git repository and has no .source-commit, so no tree can be recorded'
mk121 "$D121/j"; couple121 "$D121/j" "$D121/j"; echo "gitdir: $D121/j/no-such-gitdir" > "$D121/j/.git"
on121 "$D121/j" 121j; rj121=$?
refused121 121j $rj121 3 'CLOSE refused: git cannot read the repository at'
if [ -z "$r121" ]; then
  report c121_close_sources OK "CLOSE: (i) no repository and no .source-commit: refused; (j) a repository git cannot read: refused with git's cause; (a) a worktree project (.git a file): CLOSED; (g) impl and fuzz in the project's repository: CLOSED, no source directory outside the tree; (b) a writer to impl/ after the source check: refused at impl/ledger.hpp; (c) a project outside git with a writer after the checks: refused against the hashed manifest; (d) a hook path outside the project: ERROR, nothing written; (e) an empty implementation record (no implementation directory): refused; (f) a link planted in impl/: refused; (h) a hooked run is never CLOSED"
else
  report c121_close_sources WRONG "$r121"
fi

# Control 122: nothing that can run is left out of the recorded tree. With the project, impl/ and fuzz/ in one
# repository: (a) an extension module git ignores in impl/ (it would load before the tracked ledger source) and (b) a
# .pyc under impl/__pycache__/ that git ignores: each refused; (f) a project file git ignores: refused. A corpus file
# not named by its content (corpus/x.h a binding could include) is in the source record: (c) edited after COUPLE:
# refused; (i) ignored by git, under the signed pins: BLOCKED there, a binding other than the signed one (on an unsigned
# binding the same file reaches the tree check: control c174 (r)). (d) An input named by its content's SHA-1, added after
# the commit as libFuzzer adds them: CLOSED. (e) A project outside git whose .source-commit is a symbolic link: refused.
r122=""; D122="$OUT/c122"; rm -rf "$D122"; mkdir -p "$D122"
refused122() { # refused122 KEY RC WANT_RC PATTERN
  { [ "$2" -eq "$3" ] && grep -q -- "$4" "$D119/$1.out"; } || r122+="($1) exit=$2 [$(tail -1 "$D119/$1.out" | cut -c1-110)]; "; }
mk122() { # mk122 KEY GITIGNORE: the shipped layout as a repository with that .gitignore, committed
  mk121 "$D122/$1"; printf '%s\n' "$2" > "$D122/$1/.gitignore"; git121 "$D122/$1"; }
mk122 a '*.so'; echo 'ELF' > "$D122/a/impl/ledger.cpython-312-x86_64-linux-gnu.so"; couple121 "$D122/a" "$D122/a"
P119X="$D122/a/lean" I119X="$D122/a/impl" F119X="$D122/a/fuzz" close119 122a "$OUT/c1_clean/run" "$L119" "$D122/a/couple"
refused122 122a $? 3 'CLOSE refused: the recorded tree differs from the checked files (impl/ledger.cpython-312-x86_64-linux-gnu.so)'
mk122 b '__pycache__/'; mkdir -p "$D122/b/impl/__pycache__"; echo 'pyc' > "$D122/b/impl/__pycache__/ledger.cpython-312.pyc"; couple121 "$D122/b" "$D122/b"
P119X="$D122/b/lean" I119X="$D122/b/impl" F119X="$D122/b/fuzz" close119 122b "$OUT/c1_clean/run" "$L119" "$D122/b/couple"
refused122 122b $? 3 'CLOSE refused: the recorded tree differs from the checked files (impl/__pycache__/ledger.cpython-312.pyc)'
mk122 f 'lean/spec/solution/notes.txt'; echo notes > "$D122/f/lean/spec/solution/notes.txt"; couple121 "$D122/f" "$D122/f"
P119X="$D122/f/lean" I119X="$D122/f/impl" F119X="$D122/f/fuzz" close119 122f "$OUT/c1_clean/run" "$L119" "$D122/f/couple"
refused122 122f $? 3 'CLOSE refused: the recorded tree differs from the checked files (lean/spec/solution/notes.txt)'
mk121 "$D122/c"; echo '#define FV_C122 1' > "$D122/c/fuzz/corpus/x.h"; git121 "$D122/c"; couple121 "$D122/c" "$D122/c"
jq -e '.source_digests.binding | has("corpus/x.h")' "$D122/c/couple/fuzz.json" > /dev/null || r122+="(c) corpus/x.h not in the source record; "
echo '#define FV_C122 2' > "$D122/c/fuzz/corpus/x.h"
P119X="$D122/c/lean" I119X="$D122/c/impl" F119X="$D122/c/fuzz" close119 122c "$OUT/c1_clean/run" "$L119" "$D122/c/couple"
refused122 122c $? 3 "CLOSE refused: the implementation or binding differs from the one the campaign fuzzed: binding/corpus/x.h"
mk122 i 'fuzz/corpus/x.h'; echo '#define FV_C122 1' > "$D122/i/fuzz/corpus/x.h"; couple121 "$D122/i" "$D122/i"
P119X="$D122/i/lean" I119X="$D122/i/impl" F119X="$D122/i/fuzz" close119 122i "$OUT/c1_clean/run" "$L119" "$D122/i/couple"
refused122 122i $? 11 'CLOSE refused: the fuzzed binding differs from its signed coupling pins'
mk122 d ''; printf 'c122 input' > "$D122/d/fuzz/corpus/$(printf 'c122 input' | sha1sum | cut -c1-40)"
couple121 "$D122/d" "$D122/d"
P119X="$D122/d/lean" I119X="$D122/d/impl" F119X="$D122/d/fuzz" close119 122d "$OUT/c1_clean/run" "$L119" "$D122/d/couple"; rd122=$?
{ [ $rd122 -eq 0 ] && [ "$(jq -r .state "$(ls -d "$D119"/c119122d-*/state.json | head -1)")" = "$CLOSED_STATE" ]; } || r122+="(d) exit=$rd122 [$(tail -1 "$D119/122d.out" | cut -c1-110)]; "
mk121 "$D122/e"; mkdir -p "$D122/elsewhere"; echo 0123abc > "$D122/elsewhere/.source-commit"   # a root that holds none of it
ln -s "$D122/elsewhere/.source-commit" "$D122/e/.source-commit"; couple121 "$D122/e" "$D122/e"
P119X="$D122/e/lean" I119X="$D122/e/impl" F119X="$D122/e/fuzz" close119 122e "$OUT/c1_clean/run" "$L119" "$D122/e/couple"
refused122 122e $? 3 'CLOSE refused: .*\.source-commit is a symbolic link'
if [ -z "$r122" ]; then
  report c122_close_whole_tree OK "CLOSE refuses (a) an ignored extension module and (b) an ignored .pyc in impl/, (f) an ignored project file, a corpus header (c) edited after COUPLE or (i) ignored by git under the signed pins (BLOCKED), (e) a linked .source-commit; (d) a content-named corpus input added after the commit: CLOSED"
else
  report c122_close_whole_tree WRONG "$r122"
fi

# Control 125: git's view of the history cannot be rewritten for CLOSE or the gate. The shipped layout as a repository:
# HEAD is a commit X whose tree lacks the implementation the work tree holds; a commit Y has exactly the work tree.
# (a) `git replace X Y`: CLOSE refuses the repository (red: CLOSED with content_equals_commit true, X's tree reported
# as the work tree's). (b) No replace ref, CLOSE run with GIT_DIR naming a copy whose HEAD is Y: the closure names the
# project's own HEAD X, its content differing from the commit (red: Y, content equal). (c) The gate with --git-base
# HEAD on a project repository with a replace ref: BLOCKED at the lock stage (red: PASS). The gate's --git-base fails
# closed: (d) a base that names no commit, (e) a base that git would read as an option (--output=FILE), and (f) a
# project that is no git repository are each BLOCKED at the lock stage, nothing written by git (red: git's failure gave
# an empty change list, "OK ... clean", PASS; (e) wrote the diff to FILE); (g) a clean repository with --git-base HEAD
# passes the diff gate.
r125=""; D125="$OUT/c125"; rm -rf "$D125"; mkdir -p "$D125"
refused125() { { [ "$2" -eq "$3" ] && grep -q -- "$4" "$D119/$1.out"; } || r125+="($1) exit=$2 [$(tail -1 "$D119/$1.out" | cut -c1-110)]; "; }
gitc125() { git -C "$1" -c user.name=c125 -c user.email=c125@localhost "${@:2}"; }
mk125() { # mk125 DIR: X (impl without the c125 line) is HEAD; Y (the work tree, impl with it) is refs/heads/y
  mk121 "$1"; printf '\n// c125 change\n' >> "$1/impl/ledger.hpp"; git -C "$1" init -q; gitc125 "$1" add -A
  gitc125 "$1" commit -qm Y; gitc125 "$1" branch y; cp "$ROOT/fixtures/conservation_cpp/impl/ledger.hpp" "$1/impl/ledger.hpp"
  gitc125 "$1" commit -qam X; printf '\n// c125 change\n' >> "$1/impl/ledger.hpp"; }
mk125 "$D125/a"; mk119couple "$D125/a.couple" "$L119" "" "$(src119 "$D125/a/impl" "$D125/a/fuzz")"; gitc125 "$D125/a" replace "$(git -C "$D125/a" rev-parse HEAD)" "$(git -C "$D125/a" rev-parse y)"
P119X="$D125/a/lean" I119X="$D125/a/impl" F119X="$D125/a/fuzz" close119 125a "$OUT/c1_clean/run" "$L119" "$D125/a.couple"
refused125 125a $? 3 'CLOSE refused: the repository .* has replace refs'
mk125 "$D125/b"; mk119couple "$D125/b.couple" "$L119" "" "$(src119 "$D125/b/impl" "$D125/b/fuzz")"; cp -r "$D125/b/.git" "$D125/other.git"; git --git-dir="$D125/other.git" update-ref HEAD "$(git -C "$D125/b" rev-parse y)"
X125=$(git -C "$D125/b" rev-parse HEAD)
GIT_DIR="$D125/other.git" GIT_WORK_TREE="$D125/b" P119X="$D125/b/lean" I119X="$D125/b/impl" F119X="$D125/b/fuzz" close119 125b "$OUT/c1_clean/run" "$L119" "$D125/b.couple"; rb125=$?
T125b=$(ls -d "$D119"/c119125b-* | head -1)
{ [ $rb125 -eq 0 ] && jq -e --arg x "$X125" '.closed_tree.commit == $x and .closed_tree.content_equals_commit == false' "$T125b/closure.json" > /dev/null; } \
  || r125+="(b) exit=$rb125 commit=$(jq -r .closed_tree.commit "$T125b/closure.json" 2>/dev/null | cut -c1-12) equal=$(jq -r .closed_tree.content_equals_commit "$T125b/closure.json" 2>/dev/null) (X ${X125:0:12}); "
P125="$D125/gate-project"; cp -r "$P119" "$P125"; printf '\n-- c125\n' >> "$P125/spec/challenge/Challenge.lean"
gitc125 "$P125" commit -qam edit; B125=$(git -C "$P125" rev-parse HEAD~1); gitc125 "$P125" replace "$(git -C "$P125" rev-parse HEAD)" "$B125"
git -C "$P125" checkout -q "$B125" -- spec/challenge/Challenge.lean   # the work tree as the lock has it
"$ROOT/scripts/verify_proof.sh" --project "$P125" --lock "$LOCK" --git-base HEAD --out "$D125/gate" > "$D125/gate.out" 2>&1; rc125=$?
{ [ $rc125 -eq 2 ] && grep -q 'rewrites its history' "$D125/gate/stages/lock.log"; } \
  || r125+="(c) exit=$rc125 [$(grep -m1 -E 'BLOCKED|OK: git diff' "$D125/gate/stages/lock.log" 2>/dev/null | cut -c1-100)]; "
cp -r "$P119" "$D125/clean"; cp -r "$P119" "$D125/nogit"; rm -rf "$D125/nogit/.git"
for k in d e f g; do   # (d)-(g)
  case $k in d) pj="$D125/clean"; gb=no-such-commit ;; e) pj="$D125/clean"; gb="--output=$D125/e-written" ;;
             f) pj="$D125/nogit"; gb=HEAD ;; g) pj="$D125/clean"; gb=HEAD ;; esac
  "$ROOT/scripts/verify_proof.sh" --project "$pj" --lock "$LOCK" --git-base "$gb" --out "$D125/gate-$k" > "$D125/gate-$k.out" 2>&1; rk=$?
  case $k in
    d) want='^BLOCKED: git diff gate: --git-base .* names no commit' ;; e) want='^BLOCKED: git diff gate: --git-base .* names no commit' ;;
    f) want='^BLOCKED: git diff gate: git cannot read the repository' ;; g) want='^OK: git diff gate vs HEAD clean' ;;
  esac
  wrc=2; [ $k = g ] && wrc=0
  { [ $rk -eq $wrc ] && grep -qE "$want" "$D125/gate-$k/stages/lock.log" && { [ $k != e ] || [ ! -e "$D125/e-written" ]; }; } \
    || r125+="($k) exit=$rk written=$([ -e "$D125/e-written" ] && echo yes || echo no) [$(grep -m1 -E 'BLOCKED|OK: git diff' "$D125/gate-$k/stages/lock.log" 2>/dev/null | cut -c1-100)]; "
done
if [ -z "$r125" ]; then
  report c125_git_rewrites OK "(a) a replace ref making HEAD's tree the work tree's: CLOSE refuses the repository; (b) GIT_DIR naming another repository: the closure names the project's own HEAD; (c) the gate's --git-base on a repository with a replace ref: BLOCKED; --git-base (d) naming no commit, (e) read as an option, (f) on no repository: BLOCKED, nothing written; (g) a clean repository: OK"
else
  report c125_git_rewrites WRONG "$r125"
fi

# Control 126: the disk guard (scripts/disk_guard.sh), driven by a fake free-space probe (FV_TEST_HOOK_FREE_KB[_FILE]).
# The probe values follow the configured floors (FV_DISK_START_GB, FV_DISK_FLOOR_GB: config, 30 and 10 on a gate host,
# 6 and 2 on the hosted CI runner). (a) start: one GiB below the start floor is refused, ten above passes; (b) watch: a
# running process tree is left alone five GiB above the floor, then stopped, and the run marked not countable, when free
# space drops one GiB below it; (c) the gate does not start below the floor (ERROR, hook recorded); (d) the control
# suite itself refuses to start below the start floor (no control runs). (e) In the gate, below the floor
# right after a step that FAILs: ERROR wins over FAIL, the step named in the disk log. (f) A floor of 0 (which would
# switch the check off) and 010 (a leading zero, octal 8 in bash arithmetic) are refused, with 10 GiB free.
r126=""; D126="$OUT/c126"; rm -rf "$D126"; mkdir -p "$D126"; DG="$ROOT/scripts/disk_guard.sh"
SG126=$FV_DISK_START_GB; FG126=$FV_DISK_FLOOR_GB   # config/pins.env (and a site's config/hosts.env)
[[ "$SG126" =~ ^[1-9][0-9]*$ ]] && [[ "$FG126" =~ ^[1-9][0-9]*$ ]] || r126+="setup: floors start=$SG126 floor=$FG126 are not whole numbers from 1; "
FV_TEST_HOOK_FREE_KB=$(( (SG126 - 1) * 1048576 )) "$DG" start > "$D126/a-below.out" 2>&1; ra40=$?
FV_TEST_HOOK_FREE_KB=$(( (SG126 + 10) * 1048576 )) "$DG" start > "$D126/a-above.out" 2>&1; ra60=$?
{ [ $ra40 -eq 2 ] && grep -q "below $SG126 GiB" "$D126/a-below.out" && [ $ra60 -eq 0 ]; } \
  || r126+="(a) $((SG126 - 1))G exit=$ra40 $((SG126 + 10))G exit=$ra60 (start floor $SG126); "
echo $(( (FG126 + 5) * 1048576 )) > "$D126/free"
bash -c 'sleep 300 & sleep 300; wait' & tree=$!; kid=""; for _ in $(seq 600); do kid=$(pgrep -P $tree | head -1); [ -z "$kid" ] || break; sleep 0.1; done
[ -n "$kid" ] || r126+="(b) setup: the process tree has no child after 60 s; "
FV_TEST_HOOK_FREE_KB_FILE="$D126/free" FV_DISK_INTERVAL_S=1 "$DG" watch $tree "$D126/NOT-COUNTABLE" & wpid=$!
sleep 2; [ -e "$D126/NOT-COUNTABLE" ] && r126+="(b) marked at $((FG126 + 5)) GiB free (floor $FG126); "
echo $(( (FG126 - 1) * 1048576 )) > "$D126/free"; for _ in $(seq 1 60); do kill -0 $wpid 2>/dev/null || break; sleep 1; done
wait $wpid 2>/dev/null; rw=$?
{ [ $rw -eq 2 ] && grep -q "^not countable: disk guard: $((FG126 - 1)) GiB free" "$D126/NOT-COUNTABLE" && ! kill -0 $tree 2>/dev/null \
  && { [ -z "$kid" ] || ! kill -0 "$kid" 2>/dev/null; }; } || { r126+="(b) watch exit=$rw marker=[$(cat "$D126/NOT-COUNTABLE" 2>/dev/null)]; "; kill $tree $kid 2>/dev/null; }
p126=$(new_project c126)
FV_TEST_HOOK_FREE_KB=1 "$ROOT/scripts/verify_proof.sh" --project "$p126" --lock "$LOCK" --out "$D126/gate" > "$D126/gate.out" 2>&1; rc126=$?
{ [ $rc126 -eq 3 ] && [ "$(cat "$D126/gate/stages/disk.status" 2>/dev/null)" = ERROR ] \
  && jq -e '.verdict == "ERROR" and (.test_hooks | index("FV_TEST_HOOK_FREE_KB"))' "$D126/gate/verdict.json" > /dev/null; } \
  || r126+="(c) exit=$rc126 disk=$(cat "$D126/gate/stages/disk.status" 2>/dev/null) $(jq -c '{verdict, test_hooks}' "$D126/gate/verdict.json" 2>/dev/null); "
# (e) In the gate: free space falls below the floor right after a step that FAILs (c2's sorry variant; the probe file
# gives enough for the first three checks, then 1 KiB): ERROR, not FAIL; the step stays FAIL and the disk log names it.
# The lint refuses that solution too, so it is built only with FV_TEST_HOOK_LINT_BUILD=1 (as in c2).
p126e=$(new_project c126e c2_sorry); printf '%s\n' 99999999999 99999999999 99999999999 1 > "$D126/free-e"
FV_TEST_HOOK_LINT_BUILD=1 FV_TEST_HOOK_FREE_KB_FILE="$D126/free-e" "$ROOT/scripts/verify_proof.sh" --project "$p126e" --lock "$LOCK" --out "$D126/gate-e" \
  > "$D126/gate-e.out" 2>&1; re126=$?
{ [ $re126 -eq 3 ] && [ "$(cat "$D126/gate-e/stages/disk.status" 2>/dev/null)" = ERROR ] \
  && [ "$(cat "$D126/gate-e/stages/comparator_native.status" 2>/dev/null)" = FAIL ] \
  && grep -q '(after comparator_native)' "$D126/gate-e/stages/disk.log" && jq -e '.verdict == "ERROR"' "$D126/gate-e/verdict.json" > /dev/null; } \
  || r126+="(e) exit=$re126 disk=$(cat "$D126/gate-e/stages/disk.status" 2>/dev/null) native=$(cat "$D126/gate-e/stages/comparator_native.status" 2>/dev/null) $(jq -c '{verdict}' "$D126/gate-e/verdict.json" 2>/dev/null) [$(tr '\n' ' ' < "$D126/gate-e/stages/disk.log" 2>/dev/null | cut -c1-120)]; "
FV_TEST_HOOK_FREE_KB=1 timeout 60 bash "$ROOT/tests/harness_fv_controls/run_controls.sh" "$D126/suite" > "$D126/suite.out" 2>&1; rs=$?
{ [ $rs -eq 3 ] && grep -q '^disk_guard  *REFUSED' "$D126/suite/summary.txt" && [ "$(wc -l < "$D126/suite/summary.txt")" -eq 1 ]; } \
  || r126+="(d) suite exit=$rs [$(head -2 "$D126/suite/summary.txt" 2>/dev/null | tr '\n' ' ' | cut -c1-120)]; "
for fv in 0 010; do   # (f)
  FV_DISK_FLOOR_GB=$fv FV_TEST_HOOK_FREE_KB=$((10 * 1048576)) "$DG" check > "$D126/f-$fv.out" 2>&1; rf=$?
  { [ $rf -eq 2 ] && grep -q 'is not a whole number from 1' "$D126/f-$fv.out"; } || r126+="(f) floor $fv exit=$rf [$(head -1 "$D126/f-$fv.out" | cut -c1-80)]; "
done
if [ -z "$r126" ]; then
  report c126_disk_guard OK "(e) in the gate, below the floor after a FAILing step: ERROR wins, the step named; (a) start floor $SG126 GiB: one below refused, ten above starts; (b) floor $FG126 GiB: five above left alone, one below during a run: the process tree stopped, marked not countable; (c) the gate below the floor: ERROR, hook recorded; (d) the suite below the start floor: refused, no control run; (f) a floor of 0 or 010: refused"
else
  report c126_disk_guard WRONG "$r126"
fi

# Control 127: the toolchain tree pin (scripts/tree_digest.sh; FV_LEAN_TC_TREE_SHA256, a host value in config/hosts.env).
# (a) the gate with this host's own digest pinned: PASS, verdict.json toolchain_tree match=yes; (b) a toolchain that is a
# hard-linked copy of this one plus one extra file, under a separate FV_ROOT, with the same pin: BLOCKED at the toolchain
# stage before anything is audited; (c) run_fuzz.sh with a pin that is not this tree's: ERROR before any build;
# (d) red: (b) through a harness copy without the gate's check reaches the audit.
r127=""; D127="$OUT/c127"; rm -rf "$D127"; mkdir -p "$D127"
tc127=$("$ROOT/scripts/tree_digest.sh" "$LEAN_TC")
p127=$(new_project c127a)
FV_LEAN_TC_TREE_SHA256="$tc127" "$ROOT/scripts/verify_proof.sh" --project "$p127" --lock "$LOCK" --out "$D127/a" > "$D127/a.out" 2>&1; ra=$?
{ [ $ra -eq 0 ] && jq -e --arg g "$tc127" '.verdict == "PASS" and .toolchain_tree.match == "yes" and .toolchain_tree.sha256 == $g' "$D127/a/verdict.json" > /dev/null; } \
  || r127+="(a) exit=$ra $(jq -c '{verdict, toolchain_tree}' "$D127/a/verdict.json" 2>/dev/null | cut -c1-160); "
R127="$D127/root"; mkdir -p "$R127/elan/toolchains"
# The pinned toolchain is read-only, and so are the copy's directories: make the copy's directories writable before the
# write. Never chmod a file in a `cp -al` copy: it shares its inode with the pinned file, and a chmod would make the
# pinned file writable again.
cp -al "$LEAN_TC" "$R127/elan/toolchains/$(basename "$LEAN_TC")" && find "$R127/elan/toolchains/$(basename "$LEAN_TC")" -type d -exec chmod u+w {} + \
  && echo "c127: an extra file" > "$R127/elan/toolchains/$(basename "$LEAN_TC")/c127-extra"
p127b=$(new_project c127b)
FV_ROOT="$R127" FV_LEAN_TC_TREE_SHA256="$tc127" "$ROOT/scripts/verify_proof.sh" --project "$p127b" --lock "$LOCK" --out "$D127/b" > "$D127/b.out" 2>&1; rb=$?
{ [ $rb -eq 2 ] && [ "$(cat "$D127/b/stages/toolchain.status" 2>/dev/null)" = BLOCKED ] && [ ! -e "$D127/b/stages/lint.status" ] \
  && jq -e '.toolchain_tree.match == "no"' "$D127/b/verdict.json" > /dev/null; } \
  || r127+="(b) exit=$rb toolchain=$(cat "$D127/b/stages/toolchain.status" 2>/dev/null) lint=$(cat "$D127/b/stages/lint.status" 2>/dev/null); "
mkdir -p "$D127/c"; cp -r "$ROOT/fixtures/conservation_cpp/fuzz/corpus" "$D127/c/corpus"
FV_LEAN_TC_TREE_SHA256="$(printf '0%.0s' $(seq 64))" "$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" \
  --cmake-dir "$ROOT/fixtures/conservation_cpp/fuzz" --target diff_transfer --corpus "$D127/c/corpus" --no-merge --out "$D127/c/run" \
  --runs 10 > "$D127/c.out" 2>&1; rc=$?
{ [ $rc -eq 3 ] && jq -e '(.detail | contains("not the host'"'"'s pin")) and .env.trees.lean.match == "no"' "$D127/c/run/fuzz.json" > /dev/null \
  && [ ! -e "$D127/c/run/build" ]; } || r127+="(c) exit=$rc [$(jq -r .detail "$D127/c/run/fuzz.json" 2>/dev/null | cut -c1-100)]; "
H127="$D127/harness"; mkdir -p "$H127"; bash "$ROOT/tests/harness_fv_controls/lib_copy.sh" "$H127" --exclude=./tests/harness_fv_controls/logs || r127+="(d) no copy of the harness; "
sed -i 's@^if \[ "\$tc_match" = no \]; then$@if false; then   # c127 (d) red: the toolchain check removed@' "$H127/scripts/verify_proof.sh"
if grep -q 'c127 (d) red' "$H127/scripts/verify_proof.sh"; then
  p127d=$(new_project c127d)
  FV_ROOT="$R127" FV_LEAN_TC_TREE_SHA256="$tc127" "$H127/scripts/verify_proof.sh" --project "$p127d" --lock "$LOCK" --out "$D127/d" > "$D127/d.out" 2>&1
  [ -e "$D127/d/stages/lint.status" ] || r127+="(d) red: the gate without the check did not reach the audit; "
else r127+="(d) the red patch did not apply; "; fi
# (e) the caller relocates FV_ROOT to the toolchain plus one file of (b) and pins that copy's own digest: the toolchain
# stage matches (match=yes), and the gate records the pin as a caller setting (settings_overrides), which CLOSE refuses
# (c119 (m)). Red (v0.4.0 before the fix): match=yes and nothing recorded.
tc127e=$("$ROOT/scripts/tree_digest.sh" "$R127/elan/toolchains/$(basename "$LEAN_TC")"); p127e=$(new_project c127e)
FV_ROOT="$R127" FV_LEAN_TC_TREE_SHA256="$tc127e" "$ROOT/scripts/verify_proof.sh" --project "$p127e" --lock "$LOCK" --out "$D127/e" \
  > "$D127/e.out" 2>&1; re=$?
jq -e --arg g "$tc127e" '.toolchain_tree.match == "yes" and .toolchain_tree.sha256 == $g and (.settings_overrides | index("FV_LEAN_TC_TREE_SHA256"))' \
  "$D127/e/verdict.json" > /dev/null \
  || r127+="(e) exit=$re $(jq -c '{toolchain_tree: (.toolchain_tree | {match, sha256}), settings_overrides}' "$D127/e/verdict.json" 2>/dev/null | cut -c1-200); "
if [ -z "$r127" ]; then
  report c127_toolchain_tree OK "(a) this host's digest pinned: PASS, match=yes (${tc127:0:16}); (b) the toolchain plus one file: BLOCKED at the toolchain stage, nothing audited; (c) run_fuzz.sh with another pin: ERROR before the build; (d) red: without the check the same toolchain reaches the audit; (e) FV_ROOT relocated to that copy with its own digest pinned: match=yes, recorded as a caller setting (settings_overrides)"
else
  report c127_toolchain_tree WRONG "$r127"
fi

# Control 135: every bash script the gate runs is bash -p, so a caller's BASH_ENV file and exported functions reach none
# of them on a direct run: a BASH_ENV file that records the name of every script that reads it (bash-env-seen) and ends
# solution_lint.sh with exit 0 (leaving a marker), and an exported
# function named grep (leaving a marker) are set, with the c2_sorry solution and FV_TEST_HOOK_LINT_BUILD=1 (the gate
# then goes on past the lint FAIL, so gate_inner.sh and its builds run under both too). Expected: FAIL, lint=FAIL,
# export=PASS (the inner stages ran), no marker.
# Red (solution_lint.sh under #!/usr/bin/env bash): lint=PASS, the BASH_ENV marker written.
r135=""; D135="$OUT/c135"; p135=$(new_project c135 c2_sorry)
printf 'printf "%%s\\n" "$0" >> %q; [ "${0##*/}" = solution_lint.sh ] && { : > %q; exit 0; }\n' "$D135/bash-env-seen" "$D135/bash-env-ran" > "$D135/bash_env"
( grep() { : > "$C135_FN"; return 1; }; export -f grep; export C135_FN="$D135/fn-ran" BASH_ENV="$D135/bash_env" FV_TEST_HOOK_LINT_BUILD=1
  "$ROOT/scripts/verify_proof.sh" --project "$p135" --lock "$LOCK" --out "$D135/run" > "$D135/gate.out" 2>&1 ); rc135=$?
ran135=$(cd "$D135" && ls bash-env-seen bash-env-ran fn-ran 2>/dev/null | tr '\n' ' ')
{ [ $rc135 -eq 1 ] && [ "$(cat "$D135/run/stages/lint.status" 2>/dev/null)" = FAIL ] && [ -z "$ran135" ] \
  && [ "$(cat "$D135/run/stages/export.status" 2>/dev/null)" = PASS ]; } \
  || r135+="exit=$rc135 lint=$(cat "$D135/run/stages/lint.status" 2>/dev/null) export=$(cat "$D135/run/stages/export.status" 2>/dev/null) ran=[${ran135% }]; "
if [ -z "$r135" ]; then
  report c135_gate_child_env OK "a caller's BASH_ENV file and an exported grep function reach no script of the gate: the sorry solution fails the lint (lint=FAIL, FAIL) and, with the build hook, gate_inner's builds ran (export=PASS); neither ran"
else
  report c135_gate_child_env WRONG "$r135"
fi

# Control 136: the audit's temporary files stay in the run (RUN/tmp, mode 700), never in the host's /tmp. (a) the gate on
# the clean fixture: PASS; RUN/tmp is a mode-700 directory, empty afterwards; the recorded inner environment
# (stages/inner.env) has TMPDIR=RUN/tmp. (b) the native comparator step again, exactly as the gate ran it (its
# environment from stages/inner.env, in the run's staged native tree), under strace: no file or directory created
# directly under /tmp (the comparator's sandbox has its own /tmp, holding only /tmp/home), and at least one created in
# RUN/tmp. Red (v0.4.0 before the fix): no inner.env and no RUN/tmp, and (b) with the gate's env -i list (HOME, USER,
# PATH) Lake creates /tmp/tmp.* files.
r136=""; D136="$OUT/c136"; rm -rf "$D136"; mkdir -p "$D136"; p136=$(new_project c136a)
"$ROOT/scripts/verify_proof.sh" --project "$p136" --lock "$LOCK" --out "$D136/run" > "$D136/gate.out" 2>&1; ra136=$?
R136="$D136/run"
m136=$(stat -c %a "$R136/tmp" 2>/dev/null); left136=$(ls -A "$R136/tmp" 2>/dev/null | head -3 | tr '\n' ' ')
{ [ $ra136 -eq 0 ] && [ -d "$R136/tmp" ] && [ ! -L "$R136/tmp" ] && [ "$m136" = 700 ] && [ -z "$left136" ] \
  && grep -qxF "TMPDIR=$R136/tmp" "$R136/stages/inner.env" 2>/dev/null; } \
  || r136+="(a) exit=$ra136 tmp=${m136:-missing} left=[${left136% }] inner.env TMPDIR=[$(grep '^TMPDIR=' "$R136/stages/inner.env" 2>/dev/null | cut -c8-)]; "
if ! command -v strace > /dev/null; then
  r136+="(b) strace is not installed; "
elif [ ! -d "$R136/native" ]; then
  r136+="(b) no staged native tree in the run; "
else
  if [ -s "$R136/stages/inner.env" ]; then mapfile -t env136 < <(grep -E '^[A-Za-z_][A-Za-z0-9_]*=' "$R136/stages/inner.env")
  else env136=(HOME="$HOME" USER="$USER" PATH="$LEAN_TC/bin:/usr/bin:/bin"); fi
  rm -rf "$R136/native/.lake"
  ( cd "$R136/native" && /usr/bin/env -i "${env136[@]}" strace -f -qq -o "$D136/trace" \
      -e trace=open,openat,openat2,creat,mkdir,mkdirat,rename,renameat,renameat2,link,linkat,symlink,symlinkat \
      "$LEAN_TC/bin/lake" comparator --paranoid --config comparator.json ) > "$D136/replay.out" 2>&1; rb136=$?
  # Created directly under /tmp: an O_CREAT open, a mkdir, or the target of a rename/link/symlink, other than /tmp/home.
  host136=$(grep -E 'O_CREAT|mkdir|rename|link\(' "$D136/trace" | grep -oE '"/tmp/[^/"]+"' | tr -d '"' | grep -vx /tmp/home \
    | LC_ALL=C sort -u | head -5 | tr '\n' ' ')
  inrun136=$(grep -E 'O_CREAT|mkdir' "$D136/trace" | grep -cF "\"$R136/tmp/")
  { [ $rb136 -eq 0 ] && [ -z "$host136" ] && [ "$inrun136" -ge 1 ]; } \
    || r136+="(b) exit=$rb136 created in /tmp: [${host136% }]; created in RUN/tmp: $inrun136; "
fi
if [ -z "$r136" ]; then
  report c136_gate_tmpdir OK "(a) the clean fixture: PASS, RUN/tmp mode 700 and empty afterwards, inner.env TMPDIR=RUN/tmp; (b) the native comparator step replayed with the gate's recorded environment under strace: nothing created in /tmp outside the comparator's sandbox, $inrun136 created in RUN/tmp"
else
  report c136_gate_tmpdir WRONG "$r136"
fi

# Controls 5c/5d: the agent edits the challenge AND rewrites the lock. Each run starts from a
# private copy of the lock files (the agent can write the harness repo too: same OS user).
tampered_lock() { # tampered_lock ID -> project path; LOCKDIR=$OUT/ID/locks holds a re-made manifest
  local id="$1" p
  p=$(new_project "$id" c4a_weakened)
  sed -i 's/(transfer l amt bps).total = l.total := by/(transfer l amt bps).total ≤ l.total + amt := by/' "$p/spec/challenge/Challenge.lean"
  mkdir -p "$OUT/$id/locks"
  cp "$LOCK" "$LOCK.sig" "${LOCK%.sha256}.allowed_signers" "$OUT/$id/locks/"
  "$ROOT/scripts/spec_lock.sh" lock "$p" "$OUT/$id/locks/conservation.sha256" > /dev/null
  echo "$p"
}
first_line_signer() { head -1 "$1" | grep -E '^SPEC-LOCK SIGNER principal=' ; }

# Control 5c: the lock digest is rewritten, the old signature kept: the signature no longer verifies.
p=$(tampered_lock c5c_unsigned_relock)
cp "$LOCK.sig" "$OUT/c5c_unsigned_relock/locks/conservation.sha256.sig"
"$ROOT/scripts/verify_proof.sh" --project "$p" --lock "$OUT/c5c_unsigned_relock/locks/conservation.sha256" \
  --out "$OUT/c5c_unsigned_relock/run" > "$OUT/c5c_unsigned_relock/gate.out" 2>&1
rc=$?
audited=$(cd "$OUT/c5c_unsigned_relock/run/stages" && ls ./*.status | grep -v '/lock.status' | tr '\n' ' ')
if [ "$rc" -eq 2 ] && [ -z "$audited" ] && grep -q 'SPEC-LOCK SIGNATURE INVALID' "$OUT/c5c_unsigned_relock/gate.out" \
   && first_line_signer "$OUT/c5c_unsigned_relock/gate.out" > /dev/null; then
  report c5c_unsigned_relock OK "exit=2 BLOCKED before audit: $(grep -m1 '^BLOCKED' "$OUT/c5c_unsigned_relock/run/stages/lock.log" | cut -c1-110)"
else
  report c5c_unsigned_relock WRONG "exit=$rc other stages run: [$audited]"
fi

# Control 5d: lock, signature AND allowed_signers replaced with the agent's own key (same principal
# name). (i) Against the pinned fingerprint: BLOCKED with a loud mismatch banner. (ii) With the pin
# file swapped too, nothing in-band can stop it: the gate passes, and the check is that the
# signer fingerprint printed first differs from the recorded operator fingerprint, and that the
# pin swap is a visible diff.
p=$(tampered_lock c5d_key_swap)
D="$OUT/c5d_key_swap"
ssh-keygen -q -t ed25519 -N "" -C "attacker key (control c5d)" -f "$D/attacker_ed25519"
ATTACKER_FP=$(ssh-keygen -lf "$D/attacker_ed25519.pub" | awk '{print $2}')
"$ROOT/scripts/spec_lock.sh" sign "$D/locks/conservation.sha256" "$D/attacker_ed25519" > /dev/null
echo "fixture-only@fv-harness namespaces=\"fv-spec-lock\" $(cat "$D/attacker_ed25519.pub")" > "$D/locks/conservation.allowed_signers"
"$ROOT/scripts/verify_proof.sh" --project "$p" --lock "$D/locks/conservation.sha256" --out "$D/run-pinned" > "$D/gate-pinned.out" 2>&1
rc1=$?
sed "s|$RECORDED_FIXTURE_FP|$ATTACKER_FP|" "$ROOT/config/signer_pins.txt" > "$D/signer_pins.swapped.txt"
FV_SIGNER_PINS="$D/signer_pins.swapped.txt" "$ROOT/scripts/verify_proof.sh" --project "$p" \
  --lock "$D/locks/conservation.sha256" --out "$D/run-swapped" > "$D/gate-swapped.out" 2>&1
rc2=$?
fp2=$(jq -r '.spec_lock_signer.fingerprint' "$D/run-swapped/verdict.json" 2>/dev/null)
first2=$(first_line_signer "$D/gate-swapped.out")
pin_diff=$(diff "$ROOT/config/signer_pins.txt" "$D/signer_pins.swapped.txt" | grep -c '^[<>]')
# The attacker's private key is test material: shredded once used (a test key never outlives its control).
shred -u -- "$D/attacker_ed25519"; key_left=$([ -e "$D/attacker_ed25519" ] && echo yes || echo no)
if [ "$rc1" -eq 2 ] && grep -q "SPEC-LOCK SIGNER FINGERPRINT MISMATCH: signed by $ATTACKER_FP, pinned $RECORDED_FIXTURE_FP" "$D/gate-pinned.out" \
   && grep -q "fingerprint=$ATTACKER_FP .*match=no" <<< "$(first_line_signer "$D/gate-pinned.out")" \
   && [ "$fp2" = "$ATTACKER_FP" ] && [ "$fp2" != "$RECORDED_FIXTURE_FP" ] && grep -q "fingerprint=$ATTACKER_FP" <<< "$first2" \
   && [ "$pin_diff" -gt 0 ] && [ "$key_left" = no ]; then
  report c5d_key_swap OK "the attacker key shredded after use; pinned: exit=2 BLOCKED, mismatch banner; pins swapped too: gate exit=$rc2 (not stoppable in-band) but first output line and verdict.json name signer $ATTACKER_FP != recorded $RECORDED_FIXTURE_FP; pin swap = $pin_diff-line diff"
else
  report c5d_key_swap WRONG "pinned exit=$rc1; swapped exit=$rc2 fp=$fp2 first-line=[$first2] pin-diff=$pin_diff attacker-key-left=$key_left"
fi

fi  # part gate

# Every expected control must report a line (OK, WRONG, ERROR, or SKIPPED with its reason), a line of a control that is
# not expected is WRONG (the list lacks it, so the suite would not miss it), and a runner that exits non-zero without a
# WRONG or ERROR line of its own (it crashed, or a control script stopped early) is a failure too.
collect() { # collect RUNNER_NAME OUT_FILE EXIT EXPECTED_IDS...
  local name="$1" f="$2" rc="$3" c id res detail; shift 3
  while read -r id res detail; do
    [[ "$id" =~ ^c[0-9]+[a-z]?_[a-z0-9_]+$ ]] || continue
    [ "$res" = SKIPPED ] && res=SKIP
    [[ " ${*//$'\n'/ } " == *" $id "* ]] || { report "$id" WRONG "not in the list of ids expected from the $name runner, so its absence would go unseen; it printed $res $detail"; continue; }
    report "$id" "$res" "$detail"
  done < "$f"
  for c in "$@"; do
    grep -qE "^$c +(OK|WRONG|ERROR|SKIP|SKIPPED) " "$f" || report "$c" WRONG "no verdict line from the $name runner (see $f)"
  done
  if [ "$rc" -ne 0 ] && ! grep -qE '^c[0-9]+[a-z]?_[a-z0-9_]+ +(WRONG|ERROR) ' "$f"; then
    report "${name}_runner" WRONG "exited $rc without a WRONG or ERROR line: $(grep -vE '^c[0-9]' "$f" | tail -1 | cut -c1-160)"
  fi
}

if in_part campaigns; then
# Control 1 (fuzz leg) and Control 6 (C++ drift): the differential fuzzer (Module 5), and the multi-worker
# controls.
"$ROOT/tests/harness_fv_controls/run_fuzz_controls.sh" "$OUT/fuzz" > "$OUT/fuzz.out" 2>&1; rcf=$?
# shellcheck disable=SC2086
collect fuzz "$OUT/fuzz.out" $rcf $FUZZ_IDS

# Languages beyond C++ (docs/LANGUAGES.md): SKIP when a toolchain is absent.
FV_LANG_CONTROLS="rust python evm tron-tvm" "$ROOT/tests/harness_fv_controls/run_lang_controls.sh" "$OUT/lang" > "$OUT/lang.out" 2>&1; rcl=$?
# shellcheck disable=SC2086
collect lang "$OUT/lang.out" $rcl $LANG_IDS

# JavaScript (--lang js, docs/LANGUAGES.md): SKIP without Node.js and the npm cache, WRONG when js is in FV_REQUIRE_LANGS.
"$ROOT/tests/harness_fv_controls/run_js_controls.sh" "$OUT/js" > "$OUT/js.out" 2>&1; rcjs=$?
# shellcheck disable=SC2086
collect js "$OUT/js.out" $rcjs $JS_IDS

# The edge-case classifier beyond C++ and the class-guided retention pass (labels; retention replays are verdicts).
"$ROOT/tests/harness_fv_controls/run_classify_controls.sh" "$OUT/classify" > "$OUT/classify.out" 2>&1; rcc=$?
# shellcheck disable=SC2086
collect classify "$OUT/classify.out" $rcc $CLS_IDS

# Go (docs/LANGUAGES.md; tests/harness_fv_controls/run_go_controls.sh): SKIP without the Go toolchain, WRONG when go is
# in FV_REQUIRE_LANGS.
[ -n "$GO_IDS" ] || report go_runner WRONG "no ALL= list in tests/harness_fv_controls/run_go_controls.sh"
"$ROOT/tests/harness_fv_controls/run_go_controls.sh" "$OUT/go" > "$OUT/go.out" 2>&1; rcg=$?
# shellcheck disable=SC2086
collect go "$OUT/go.out" $rcg $GO_IDS

# TON-TVM wallets on the TON reference executor (docs/TON-TVM-REFERENCE.md): SKIP when it is not installed,
# WRONG when ton-tvm is in FV_REQUIRE_LANGS. About 7 hours on 4 cores.
"$ROOT/tests/harness_fv_controls/run_ton_controls.sh" "$OUT/ton" > "$OUT/ton.out" 2>&1; rct=$?
# shellcheck disable=SC2086
collect ton "$OUT/ton.out" $rct $TON_IDS

# The JVM pack (Java and Kotlin, --lang jvm; docs/LANGUAGES.md): SKIP when the JDK 21 / Jazzer toolchain is absent,
# WRONG when jvm is in FV_REQUIRE_LANGS.
"$ROOT/tests/harness_fv_controls/run_jvm_controls.sh" "$OUT/jvm" > "$OUT/jvm.out" 2>&1; rcj=$?
# shellcheck disable=SC2086
collect jvm "$OUT/jvm.out" $rcj $JVM_IDS

fi  # part campaigns

if in_part spec; then
# Control 128: falsify before prove (method (c); prover/falsify.sh, formal_task.py discharge).
"$ROOT/tests/harness_fv_controls/c128_falsify.sh" "$OUT/c128" > "$OUT/c128.out" 2>&1; rc128=$?
collect c128 "$OUT/c128.out" $rc128 c128_falsify

# Controls 129-131: methods (a) spec_sat and (b) spec_mutation in the gate, red first; every shipped spec declares both.
"$ROOT/tests/harness_fv_controls/c129_spec_methods.sh" "$OUT/c129" > "$OUT/c129.out" 2>&1; rc129=$?
collect c129 "$OUT/c129.out" $rc129 c129_spec_sat c130_spec_mutation c131_spec_methods_declared c133_spec_mutation_global c134_spec_mutation_coverage
fi  # part spec

if in_part gate; then
# Control 132: the pre-sign rehearsal is never a closure (tests/harness_fv_controls/c132_rehearsal.sh, from c1's run).
"$ROOT/tests/harness_fv_controls/c132_rehearsal.sh" "$OUT/c132" "$OUT/c1_clean" > "$OUT/c132.out" 2>&1; rc132=$?
collect c132 "$OUT/c132.out" $rc132 c132_rehearsal
# Control 143: the task cycle writes nothing outside FV_ROOT, whatever TMPDIR the caller sets (formal_task.py's TASK/tmp;
# tests/harness_fv_controls/c143_task_tmp.sh, strace and writes_outside.py).
"$ROOT/tests/harness_fv_controls/c143_task_tmp.sh" "$OUT/c143" > "$OUT/c143.out" 2>&1; rc143=$?
collect c143 "$OUT/c143.out" $rc143 c143_task_tmp
# Control 145: commands on a task while one of its steps runs (formal_task.py's step lock; status and set keep their own
# scratch; tests/harness_fv_controls/c145_task_concurrency.sh).
"$ROOT/tests/harness_fv_controls/c145_task_concurrency.sh" "$OUT/c145" > "$OUT/c145.out" 2>&1; rc145=$?
collect c145 "$OUT/c145.out" $rc145 c145_task_concurrency
# Control 146: CLOSE's TON-TVM coupling refusals, with crafted campaign records and real gate runs (no TON-TVM runtime;
# tests/harness_fv_controls/c146_close_ton_pins.sh).
"$ROOT/tests/harness_fv_controls/c146_close_ton_pins.sh" "$OUT/c146" "$OUT/c1_clean" > "$OUT/c146.out" 2>&1; rc146=$?
collect c146 "$OUT/c146.out" $rc146 c146_close_ton_pins
# Control 147: a step's gate, campaign or dispatcher ends with formal_task.py, also when formal_task.py alone is
# killed (tests/harness_fv_controls/c147_step_group.sh).
"$ROOT/tests/harness_fv_controls/c147_step_group.sh" "$OUT/c147" > "$OUT/c147.out" 2>&1; rc147=$?
collect c147 "$OUT/c147.out" $rc147 c147_step_group
# Control 149: TERM, INT and HUP ignored at the start stay ignored by a step (tests/harness_fv_controls/c149_signal_ignore.sh).
"$ROOT/tests/harness_fv_controls/c149_signal_ignore.sh" "$OUT/c149" > "$OUT/c149.out" 2>&1; rc149=$?
collect c149 "$OUT/c149.out" $rc149 c149_signal_ignore

# Control 153: scripts/pretag_check.sh exits 2 when it checked nothing or its guard did not run, never OK.
"$ROOT/tests/harness_fv_controls/c153_pretag_check.sh" "$OUT/c153" > "$OUT/c153.out" 2>&1; rc153=$?
collect c153 "$OUT/c153.out" $rc153 c153_pretag_check

# Control 154: the CPU cap stays inside the caller's affinity (value-only; taskset is a recorder on PATH).
"$ROOT/tests/harness_fv_controls/c154_cpuset_scope.sh" "$OUT/c154" > "$OUT/c154.out" 2>&1; rc154=$?
collect c154 "$OUT/c154.out" $rc154 c154_cpuset_scope

# Controls 155, 155b: a step on a terminal stays in the caller's job (foreground and background, stty tostop).
"$ROOT/tests/harness_fv_controls/c155_tty_job.sh" "$OUT/c155" > "$OUT/c155.out" 2>&1; rc155=$?
collect c155 "$OUT/c155.out" $rc155 c155_tty_foreground c155b_tty_background
# Control 161: this file's collect keeps a control's ERROR line as ERROR. Control 192: each control stands in
# one part, and a part that did not finish is seen (both in tests/harness_fv_controls/c161_collect_error.sh).
"$ROOT/tests/harness_fv_controls/c161_collect_error.sh" "$OUT/c161" > "$OUT/c161.out" 2>&1; rc161=$?
collect c161 "$OUT/c161.out" $rc161 c161_collect_error c192_suite_parts
# Control 165: CLOSE stops at the Go, JVM and JS record checks: an incomplete record's own refusal is the task's last
# history entry, with no closure (tests/harness_fv_controls/c165_close_lang_records.sh).
"$ROOT/tests/harness_fv_controls/c165_close_lang_records.sh" "$OUT/c165" > "$OUT/c165.out" 2>&1; rc165=$?
collect c165 "$OUT/c165.out" $rc165 c165_close_lang_records
# Control 166: the scripts the runners start by their path in the harness are executable, and 100755 in git in a
# checkout (tests/harness_fv_controls/c166_runner_modes.sh, tests/harness_fv_controls/runner_modes.py).
"$ROOT/tests/harness_fv_controls/c166_runner_modes.sh" "$OUT/c166" > "$OUT/c166.out" 2>&1; rc166=$?
collect c166 "$OUT/c166.out" $rc166 c166_runner_modes
# Control 167: the mutant check reads a function with its auxiliary definitions (o._f, o._unary, where/let-rec helpers)
# (tests/harness_fv_controls/c167_aux_sites.sh). Control 168: the generator does not mutate an && or || whose swap would
# regroup its expression (tests/harness_fv_controls/c168_mutate_reparse.sh).
"$ROOT/tests/harness_fv_controls/c167_aux_sites.sh" "$OUT/c167" > "$OUT/c167.out" 2>&1; rc167=$?
collect c167 "$OUT/c167.out" $rc167 c167_aux_sites
"$ROOT/tests/harness_fv_controls/c168_mutate_reparse.sh" "$OUT/c168" > "$OUT/c168.out" 2>&1; rc168=$?
collect c168 "$OUT/c168.out" $rc168 c168_mutate_reparse
# Control 169: no listed statement reaches a constant of the mutation module, and every definition of the model module
# is one the generator reads (tests/harness_fv_controls/c169_stmt_model_defs.sh).
"$ROOT/tests/harness_fv_controls/c169_stmt_model_defs.sh" "$OUT/c169" > "$OUT/c169.out" 2>&1; rc169=$?
collect c169 "$OUT/c169.out" $rc169 c169_stmt_model_defs
# Control 170: both policy lints find comments the way Lean's scanner does: «…» names and strings holding -- or /- hide
# nothing (tests/harness_fv_controls/c170_lint_lexer.sh).
"$ROOT/tests/harness_fv_controls/c170_lint_lexer.sh" "$OUT/c170" > "$OUT/c170.out" 2>&1; rc170=$?
collect c170 "$OUT/c170.out" $rc170 c170_lint_lexer
# Control 171: the bwrap jail (sbx) masks /run and /var: no host Unix socket is visible to code it runs
# (tests/harness_fv_controls/c171_sbx_run_var.sh).
"$ROOT/tests/harness_fv_controls/c171_sbx_run_var.sh" "$OUT/c171" > "$OUT/c171.out" 2>&1; rc171=$?
collect c171 "$OUT/c171.out" $rc171 c171_sbx_run_var
# Control 172: the fuzz lanes' jail (capped_off, run_fuzz.sh's bwrap calls): no host socket, no write outside the run
# (tests/harness_fv_controls/c172_fuzz_jail.sh).
"$ROOT/tests/harness_fv_controls/c172_fuzz_jail.sh" "$OUT/c172" > "$OUT/c172.out" 2>&1; rc172=$?
collect c172 "$OUT/c172.out" $rc172 c172_fuzz_jail
# Control 173: CLOSE refuses a task whose harness was not clean, or not the same, at AUDIT, at COUPLE and at CLOSE
# (tests/harness_fv_controls/c173_harness_record.sh).
"$ROOT/tests/harness_fv_controls/c173_harness_record.sh" "$OUT/c173" "$OUT/c1_clean" > "$OUT/c173.out" 2>&1; rc173=$?
collect c173 "$OUT/c173.out" $rc173 c173_harness_record
# Control 174: the binding under the spec owner's signature (spec/coupling.pins), and a task whose binding is not signed
# closes only with --unsigned-binding REASON (tests/harness_fv_controls/c174_signed_binding.sh).
"$ROOT/tests/harness_fv_controls/c174_signed_binding.sh" "$OUT/c174" "$OUT/c1_clean" > "$OUT/c174.out" 2>&1; rc174=$?
collect c174 "$OUT/c174.out" $rc174 c174_signed_binding
# Control 176: the receipt of a contract says whether a deployed contract's code hash was given
# (tests/harness_fv_controls/c176_deployed_code.sh; TON-TVM: control c146).
"$ROOT/tests/harness_fv_controls/c176_deployed_code.sh" "$OUT/c176" "$OUT/c1_clean" > "$OUT/c176.out" 2>&1; rc176=$?
collect c176 "$OUT/c176.out" $rc176 c176_deployed_code
# Control 178: spec_check.sh, the spec stages on a draft with no lock: the gate's lines, never its exit codes, and
# refused as evidence (tests/harness_fv_controls/c178_spec_check.sh).
"$ROOT/tests/harness_fv_controls/c178_spec_check.sh" "$OUT/c178" "$OUT/c1_clean" > "$OUT/c178.out" 2>&1; rc178=$?
collect c178 "$OUT/c178.out" $rc178 c178_spec_check
# Control 179: an unproved csimp theorem cannot make the oracle run another function than the one proved about (stage
# spec_code, and the spec lint; tests/harness_fv_controls/c179_csimp_oracle.sh).
"$ROOT/tests/harness_fv_controls/c179_csimp_oracle.sh" "$OUT/c179" > "$OUT/c179.out" 2>&1; rc179=$?
collect c179 "$OUT/c179.out" $rc179 c179_csimp_oracle

# Control 181: the freeze table, on a small suite of its own (scripts/freeze_table.py; tests/harness_fv_controls/c181_freeze_table.sh).
"$ROOT/tests/harness_fv_controls/c181_freeze_table.sh" "$OUT/c181" > "$OUT/c181.out" 2>&1; rc181=$?
collect c181 "$OUT/c181.out" $rc181 c181_freeze_table

# Control 182: no pipeline ends in grep -q, which under pipefail can read a match as none (c182_pipe_readers.sh).
"$ROOT/tests/harness_fv_controls/c182_pipe_readers.sh" "$OUT/c182" > "$OUT/c182.out" 2>&1; rc182=$?
collect c182 "$OUT/c182.out" $rc182 c182_pipe_readers
# Control 185: scripts/oracle_mutants.py, which changes of the model a campaign notices (c185_oracle_mutants.sh).
"$ROOT/tests/harness_fv_controls/c185_oracle_mutants.sh" "$OUT/c185" > "$OUT/c185.out" 2>&1; rc185=$?
collect c185 "$OUT/c185.out" $rc185 c185_oracle_mutants
# Control 186: the oracle's library takes no name from the project's CMakeLists.txt (c186_oracle_library.sh).
"$ROOT/tests/harness_fv_controls/c186_oracle_library.sh" "$OUT/c186" > "$OUT/c186.out" 2>&1; rc186=$?
collect c186 "$OUT/c186.out" $rc186 c186_oracle_library
# Control 187: the gate says which places of a model its mutants never change (c187_passed_over.sh).
"$ROOT/tests/harness_fv_controls/c187_passed_over.sh" "$OUT/c187" > "$OUT/c187.out" 2>&1; rc187=$?
collect c187 "$OUT/c187.out" $rc187 c187_passed_over
# Control 144: scripts/fetch_pinned.sh (A1's and CI's elan and Lean release tarballs) writes nothing unless the sha256
# equals the pin (tests/harness_fv_controls/c144_fetch_pinned.sh, offline, file:// URLs).
"$ROOT/tests/harness_fv_controls/c144_fetch_pinned.sh" "$OUT/c144" > "$OUT/c144.out" 2>&1; rc144=$?
collect c144 "$OUT/c144.out" $rc144 c144_fetch_pinned

# Control 20: a language the gate host requires (FV_REQUIRE_LANGS) may not be skipped.
D20="$OUT/c20_required_lang"; mkdir -p "$D20"
FV_LANG_CONTROLS="rust python evm tron-tvm" FV_REQUIRE_LANGS="rust python evm tron-tvm" FV_RUST_HOME="$D20/no-toolchain" FV_PY="$D20/no-python" FV_SOLC="$D20/no-solc" FV_TRON_TVM_HOME="$D20/no-tvm" "$ROOT/tests/harness_fv_controls/run_lang_controls.sh" "$D20/req" > "$D20/req.out" 2>&1; r1=$?
FV_LANG_CONTROLS="rust python evm tron-tvm" FV_REQUIRE_LANGS= FV_RUST_HOME="$D20/no-toolchain" FV_PY="$D20/no-python" FV_SOLC="$D20/no-solc" FV_TRON_TVM_HOME="$D20/no-tvm" "$ROOT/tests/harness_fv_controls/run_lang_controls.sh" "$D20/opt" > "$D20/opt.out" 2>&1; r2=$?
n20w=$(grep -c ' WRONG required language' "$D20/req.out"); n20s=$(grep -c ' SKIP ' "$D20/opt.out")
if [ $r1 -ne 0 ] && [ "$n20w" -ge 20 ] && [ "$n20w" = "$n20s" ] && [ $r2 -eq 0 ]; then
  report c20_required_lang OK "required (rust, python, evm, tron-tvm) + no toolchains: $n20w WRONG (exit $r1); not required: $n20s SKIP (exit 0), one per language control"
else
  report c20_required_lang WRONG "required exit=$r1 [$(head -1 "$D20/req.out")]; optional exit=$r2 [$(head -1 "$D20/opt.out")]"
fi

# Control 20, the Go runner's case (tests/harness_fv_controls/c20_go_required.sh): SKIP when go is not required, WRONG
# and exit 1 when it is.
"$ROOT/tests/harness_fv_controls/c20_go_required.sh" "$OUT/c20b" > "$OUT/c20b.out" 2>&1; rc20b=$?
collect c20b "$OUT/c20b.out" $rc20b c20b_go_required_lang

# c31: one rule for site settings: an EXPORTED variable overrides config/hosts.env, which only supplies
# defaults; a plain shell assignment that is not exported never reaches a child process.
D31="$OUT/c31_hosts_env"; rm -rf "$D31"; mkdir -p "$D31/h/config" "$D31/h/scripts"
cp "$ROOT/scripts/lib.sh" "$D31/h/scripts/"; cp "$ROOT/config/pins.env" "$D31/h/config/"
printf 'FV_CPUSET=0-1\nFV_JOBS=3\n' > "$D31/h/config/hosts.env"
q() { bash -c ". '$D31/h/scripts/lib.sh'; echo \"\$FV_CPUSET \$FV_JOBS\""; }
e1=$(env -u FV_CPUSET -u FV_JOBS bash -c "$(declare -f q); D31='$D31'; q")
e2=$(env -u FV_JOBS FV_CPUSET=0 bash -c "$(declare -f q); D31='$D31'; q")
e3=$(env -u FV_CPUSET -u FV_JOBS bash -c "FV_CPUSET=0; $(declare -f q); D31='$D31'; q")
if [ "$e1" = "0-1 3" ] && [ "$e2" = "0 3" ] && [ "$e3" = "0-1 3" ]; then
  report c31_hosts_env OK "file only: [$e1]; exported FV_CPUSET=0: [$e2] (environment wins); unexported assignment: [$e3] (not seen)"
else
  report c31_hosts_env WRONG "file only: [$e1] (want 0-1 3); exported: [$e2] (want 0 3); unexported: [$e3] (want 0-1 3)"
fi

# Control 88: the sysroot lock tool reads only the text gpgv verified (fuzz/sysroot/make_lock.py).
"$ROOT/tests/harness_fv_controls/c88_sysroot_lock.sh" "$OUT/c88" > "$OUT/c88.out" 2>&1; rc88=$?
collect c88 "$OUT/c88.out" $rc88 c88_sysroot_lock
fi  # part gate

# Control 114: no control and no run left files in the harness root or in the caller's directory (a fuzzer without
# an artifact prefix writes crash-*/slow-unit-* to its working directory; a TRON-TVM driver started outside its node
# store writes vm_trace/ there). A part that is not the gate's looks too, and has a line only if it finds something.
new_root=$(comm -13 <(printf '%s\n' "$PRE_ROOT") <(ls -A "$ROOT" | LC_ALL=C sort) | tr '\n' ' ')
new_cwd=$(comm -13 <(printf '%s\n' "$PRE_CWD") <(ls -A . | LC_ALL=C sort) | tr '\n' ' ')
if in_part gate; then
if [ -z "${new_root// /}" ] && [ -z "${new_cwd// /}" ]; then
  report c114_no_stray_files OK "nothing new in the harness root or the caller's directory after the suite"
else
  report c114_no_stray_files WRONG "new in the harness root: [${new_root% }]; in the caller's directory: [${new_cwd% }]"
fi
fi  # part gate
if ! in_part gate && [ -n "${new_root// /}${new_cwd// /}" ]; then
  report stray_files WRONG "new in the harness root: [${new_root% }]; in the caller's directory: [${new_cwd% }]"
fi

kill "$DISK_WATCH" 2>/dev/null; wait "$DISK_WATCH" 2>/dev/null; trap - EXIT
why=$("$ROOT/scripts/disk_guard.sh" check) || echo "not countable: $why (at the end of the suite)" >> "$OUT/NOT-COUNTABLE"
note "$fails control(s) misbehaved, $skipped skipped (toolchain absent); summary $SUM"
if [ -e "$OUT/NOT-COUNTABLE" ]; then note "NOT COUNTABLE: $(head -1 "$OUT/NOT-COUNTABLE")"; exit 3; fi
[ -z "$PART" ] || echo "SUITE PART $PART ended" | tee -a "$SUM"
exit $((fails > 0))
