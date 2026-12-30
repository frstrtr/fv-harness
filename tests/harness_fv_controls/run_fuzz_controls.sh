#!/usr/bin/env bash
# run_fuzz_controls.sh OUTDIR — the differential-fuzzer legs of the acceptance controls.
#
#   c1_fuzz       correct implementation, 10^6 runs (local budget): PASS, no mismatch
#   c6_cpp_drift  fee rounded half up instead of down: FAIL (the fixture corpus reaches it at replay), reproducer written
#   c7_lsan_leak  production code leaks a buffer per call (results unchanged): LeakSanitizer must
#                 report it with a ledger.hpp frame. Proves the Lean-runtime exemption
#                 (ScopedDisabler in LLVMFuzzerInitialize) does not hide production leaks.
#   c8_vendored_tamper  the fuzz directory vendors the harness's template with its comparison
#                 disabled (one line): COUPLE must FAIL before building, naming the file; an
#                 untampered vendored pair must pass the same check.
#   c9_edge_not_exercised  the fixture binding's generator never produces a fee rate above the cap;
#                 the edge-case classifier must list that domain class as NOT EXERCISED while the
#                 verdict stays PASS (classes are labels only). c1_fuzz, with the normal generator,
#                 must show the same class exercised.
#   c10_leak_class  production code leaks only when the amount exceeds the balance: FAIL as LEAK,
#                 the finding tagged with that domain class.
#   c11_hang      production code loops forever on one fee rate: FAIL as "HANG: input exceeded 2 s"
#                 (fv.toml timeout = 2) well within a 60 s campaign, reproducer kept.
#   c12_growth    production code keeps a reachable cache that grows 1 MiB per call (not a leak):
#                 FAIL as OOM under fv.toml rss_limit_mb = 256.
#   c13_classify_env  c6's drift variant with FV_CLASSIFY, FV_CLASSIFY_RENDER and FV_CLASSIFY_TIME_IMPL
#                 exported by the caller: must still FAIL as a mismatch; the verdict binary must not
#                 contain the classify build (nm: no fv_classify_build_marker), the classify binary must.
#   c14_zero_limits   fv.toml timeout / rss_limit_mb / malloc_limit_mb = 0 (libFuzzer: "no limit"):
#                 each must be refused with ERROR (exit 3) before anything is built.
#   c32_len_limits  fv.toml [fuzz] max_len / len_control: max_len = 0 and len_control = -1 are each
#                 ERROR before any build; max_len = 300 with len_control = 0 reaches the campaign
#                 (libFuzzer status lines show "lim: 300") and is recorded in fuzz.json .limits, while a
#                 run without them (c1) records null.
#   c38_jobs        --jobs 4: (a) the correct implementation, 40,000 executions in total: PASS, fuzz.json
#                 counts the sum of the 4 workers' executed units; (b) an implementation that drifts only
#                 in worker 2 (FV_FUZZ_WORKER=2): FAIL naming worker 2, the other workers passing.
#   c138_topup     --runs counts post-replay executions; a local worker whose corpus replay is longer than
#                 counted runs further batches until its share is done: (a) --jobs 4 --runs 40000 with a
#                 correct implementation whose workers each add an input to the shared corpus before
#                 libFuzzer lists it (variants/c138_corpus_grow); (b) one worker, --runs 20000, with a correct
#                 implementation that adds an input in every campaign process, the top-up batches too
#                 (variants/c138_corpus_grow_each: each batch replays one more input than counted). Each:
#                 the first batch falls short of its share (the case happens), then PASS with >= R post-replay
#                 executions and a worker with two batches or more, distinct batch logs (batch 0's never
#                 campaign.log), topup_batches >= 1 in fuzz.json. Red (before the fix): each ERROR, not
#                 countable. (c) --runs 100000000 --time 5, one worker: batch 0 stops on time, short; no top-up
#                 may run (ERROR, not countable, the detail naming --time, one batch); the run is bounded by
#                 timeout 150 here (red: v0.3.5's first top-up ran on without a time limit). Its wall time is logged.
#   c139_fuzz_tmpdir  a campaign with a merge: libFuzzer's merge control file is in the run's own RUN/tmp (mode
#                 700, exported as TMPDIR to every child, empty afterwards), never the host's /tmp; fuzz.json records
#                 .env.tmpdir. Red (v0.3.5 and earlier): the control file in /tmp.
#   c142_seed_replay  a single-process campaign runs with the seed it records and passes: (a) a clean --runs 5000
#                 campaign: PASS, fuzz.json .seed is a whole number in [1, 10^9], and the batch line and libFuzzer's
#                 "INFO: Seed:" line name the same seed (libFuzzer prints the -seed it was given); (b) c6's drift from an
#                 empty corpus (--runs 200000): FAIL with a reproducer and its seed recorded the same way. Both
#                 campaigns run under setarch -R where it exists. Observation only, never pass or fail: each campaign
#                 replayed by hand with its seed, same -runs, limits and corpus, also under setarch -R; a replay is not
#                 guaranteed bit-exact (libFuzzer's feedback can depend on addresses). Red (v0.4.0 at 45d0086): no
#                 .seed, libFuzzer seeds from its clock.
#   c140_rehearsal_overrides  the pre-sign rehearsal's own variables: (a) FV_REHEARSAL_* with
#                 FV_TEST_HOOK_REHEARSAL_KEY set (a rehearsal run, recorded as one): PASS, no override recorded;
#                 (b) FV_REHEARSAL_X without the key: recorded in .env.overrides (which CLOSE refuses); (c)
#                 tests/presign_rehearsal.sh with a LINK_DIRS entry that is a symlink whose target is not listed
#                 (tron-tvm -> tvm), and one pointing out of FV_ROOT: each refused before anything is created.
#                 Red (v0.4.0 at 0af67fe): (a) the three names recorded as overrides; (c) the run goes on with a
#                 dangling link.
#   c39_remote_bundle  workers from a hash-pinned bundle (--remote local:K): (a) correct implementation,
#                 1 local + 2 bundle workers: PASS, total executions include the bundle workers, fuzz.json
#                 records the bundle sha256 and the worker's glibc / libstdc++; (b) a drift only in bundle
#                 worker 2: FAIL naming it; (c) the worker runner refuses a bundle with a changed file
#                 (BLOCKED, exit 2); (d) a bundle that is not this run's build (changed file, re-made
#                 manifest): the gate refuses it before any worker starts, BLOCKED. (e) this run's bundle with one
#                 more member, bundle/../c39-escape, second in a member list of more than 128 KiB (3000 empty
#                 files after it), SIGPIPE at its default action: BLOCKED "has members outside bundle/", nothing
#                 extracted. Red: fuzz/run_fuzz.sh of 971616d, whose `! tar -tf | grep -q` under pipefail read the
#                 found '..' as absent (tar ends by SIGPIPE, 141): the list check passes and the bundle goes on to
#                 extraction, where GNU tar refuses the member (ERROR "cannot read bundle", exit 3; red-v042.txt).
#   c40_guards     the shared-host guards (fuzz/worker/fv_guard.sh), driven by fake readings on this host:
#                 the start gate (NTP, unparsable or stale head); a stale head, failing endpoint, NTP lost,
#                 busy or vanished inference, low memory and high load each END the running batch and,
#                 once cleared, a new batch starts; no RESUME while a reading is still bad; a decoy
#                 "java" is never stopped (tests/harness_fv_controls/c40_guards.sh, on the c39 bundle).
#   c43_merge .. c47_run_name  batch verdicts, bundle strictness, a pause longer than the timeout, the
#                 ssh transport against a test-only localhost sshd, run names
#                 (tests/harness_fv_controls/multihost_controls.sh, on the c39 bundle).
#   c42_cmake_args  extra project CMake definitions: a non -D argument, one with whitespace and one that
#                 names a harness-owned variable (CMAKE_CXX_FLAGS) are each ERROR before any build; a
#                 site default (FV_CMAKE_ARGS) plus a command-line -D reach the build and are recorded in
#                 fuzz.json with their source and the sha256 of the path they name.
#   c48_record_failure  the fuzz.json record is part of the verdict: with the writer's jq failing, a run
#                 that would PASS and one that would FAIL each end ERROR (exit 3), never 0 or 1
#                 (tests/harness_fv_controls/c48_record_failure.sh).
#   c50_bytes_abi  the ByteArray oracle ABI (LeanOracle.cmake BYTES): no memory growth over 2 x 100,000
#                 calls, one reference consumed, a wrong length is ERROR, no change without BYTES; with red
#                 wrappers for a leak and a double release (tests/harness_fv_controls/c50_bytes_abi.sh).
#   c53_merge_failure  an implementation that is wrong only inside libFuzzer's corpus-merge inner
#                 process (-merge_inner=1; fee one unit high on odd amounts): the campaign and replay pass,
#                 the merge meets the mismatch; libFuzzer alone would retry without it and report success.
#                 The run must FAIL (exit 1) naming the merge, with the mismatch recorded in fuzz.json and
#                 the reproducer kept in the corpus. This control runs WITH the merge, into a copy.
#   c54_merge_inner_exit  the inner merge process exits 1 on odd amounts (no finding): ERROR (exit 3),
#                 never PASS.
#   c62_slow_units_jobs  --jobs 2 with an implementation that is correct but slow on its first input in each
#                 process: PASS, the workers' slow units (w<w>-slow-unit-*) recorded in fuzz.json slow_units,
#                 never counted as failing artifacts (the retention replay's own, retain-slow-unit-*, likewise).
#   c63_out_lock   a second run on an --out another run is using is refused at once (ERROR, "another run
#                 holds"), and the first run's verdict and record are intact.
#   c66_chain_unreachable  a chain node that does not answer PAUSEs the campaign and is retried; only past
#                 FV_GUARD_UNREACHABLE_MAX is the worker BLOCKED (tests/harness_fv_controls/c66_chain_unreachable.sh).
#   c67_restart_window  the lease's restart window: a silent node during its scheduled restart resumes after
#                 the short wait, every other pause after the long one (tests/harness_fv_controls/c67_restart_window.sh).
#   c137_worker_stop  a stop ends the worker without a new batch, and a running batch is signalled until it ends:
#                 (a) guard.stop while the guard sleeps and the worker has just seen OUT/paused go (as when the
#                 guard ends): BLOCKED "stop requested" within 30 s, no batch 1; (b), (c) on a bundle whose
#                 worker processes sleep 8 s before libFuzzer's SIGINT handler exists (variants/c137_slow_start):
#                 a stop as batch 0 starts, by the worker (test hook) and by the controls' stop_worker, ends it
#                 within 30 s (tests/harness_fv_controls/c137_worker_stop.sh).
#   c65_bundle_target  the gate checks a worker bundle against the worker's glibc / GLIBCXX target before
#                 shipping: (a) an implementation calling a glibc 2.42 function, built without the sysroot,
#                 for a worker declared 2.39: BLOCKED, no worker started; (b) the fixture built with the
#                 pinned 2.39 sysroot: PASS, its bundle needs glibc <= 2.39 and no GLIBCXX; (c) the 2.42
#                 caller with the sysroot: ERROR (it does not compile); (d) an ssh worker with no declared
#                 target: ERROR before any ssh connection; (e) a target that is not a version
#                 ("latest"), (f) objdump failing on the bundle, (g) a bundle with no GLIBC_ symbol version
#                 (objdump reads nothing): ERROR before shipping. SKIPPED without
#                 FV_BUILD_SYSROOT on the host.
#   c89_retain_artifact  an input on which the retention generation stops (a trap in the binding, reached
#                 only there) is replayed by the verdict binary: FAIL with the reproducer kept.
#   c112_retain_paths  the retention replay set whatever the path: (a) an --out holding a space: c89's stop is still
#                 replayed, FAIL; (b) a reused --out: an earlier run's stop is neither listed nor replayed, PASS.
#   c116_retain_uncaptured  a generation that stops on an input it could not leave behind (a test hook: its artifact
#                 directory unwritable, the recording off) is ERROR "not captured", never PASS: (a) a trap,
#                 (b) an AddressSanitizer report, (c) a LeakSanitizer report; test_hooks are exactly that hook and
#                 the unpinned spec's (lib_unpinned.sh).
#   c120_source_record  (f) the oracle copy is checked against the lock: a writer between the lock check and the copy
#                 is BLOCKED before any build. And the sources fuzz.json records and checks again before the verdict: (a) a source in a build/
#                 subdirectory of the implementation, a .pyc file and a file named build, and a source in a target/
#                 subdirectory of the binding, are all recorded, and of the corpus only the files not named by their
#                 content (the seeds); (b) a symbolic link in the implementation: ERROR
#                 before the build; (c) a missing implementation directory: ERROR; (d) a writer after the build (a
#                 test hook): ERROR at the re-check, hook recorded; (e) the same with SRC_CHECKED=1 inherited from the
#                 caller: still ERROR.
#   c123_clean_env  the caller's environment reaches neither the build nor the verdict: (a) a leaking implementation
#                 run with ASAN_OPTIONS=detect_leaks=0:halt_on_error=0, a clang++ shim first on PATH and an exported
#                 shell function: FAIL as LEAK, the shim never ran, fuzz.json records the clean PATH and the tools;
#                 (b) --impl-dir given through a symbolic link, and (c) no --impl-dir: the directory CMake built from
#                 is the physical one the record names; (d) a binding directory with 3000 files: recorded, PASS.
#   c175_fuzz_only_code  an implementation, binding or build file with code under a name that only the fuzz build sets (a
#                 sanitizer test, cfg(fuzzing), cfg(debug_assertions), the classify build) is ERROR before any build; the
#                 same names in comments, and debug_assert!, PASS (tests/harness_fv_controls/c175_fuzz_only_code.sh).
#   c177_expansion  the same with names made by macros, which a check of words cannot see: the compiler expands the project's
#                 code as the fuzz build and as a release build do, and a difference is ERROR before the campaign
#                 (tests/harness_fv_controls/c177_expansion.sh).
#   c180_same_name  an implementation that defines a C name of the oracle, in a form that builds without an error, is ERROR
#                 before the campaign, which would compare one function with itself (tests/harness_fv_controls/c180_same_name.sh).
#   c183_python_compiled  a Python campaign runs the implementation's source, not a compiled file in __pycache__ beside it
#                 (tests/harness_fv_controls/c183_python_compiled.sh).
#   c184_ready_made  a compiled file that lies ready in the project: a Python extension module beside its source is ERROR unless
#                 the owner signed it as shipped; a library or an object of a C++ link is named behind the PASS
#                 (tests/harness_fv_controls/c184_ready_made.sh).
#   c188_exact_values  a type of the implementation with a loose `==`, under a binding whose `same` uses it: ERROR in C++, Python and
#                 Rust; equal values in other bytes pass; what cannot be judged is named (tests/harness_fv_controls/c188_exact_values.sh).
#   c189_exact_values_vm  the same for the JVM and JavaScript, and a value in a table beside the state (tests/harness_fv_controls/c189_exact_values_vm.sh).
#   c190_stopped_look  a process that dies while the driver asks the binding for a text: ERROR that says which state was printed;
#                 anywhere else the finding it was (tests/harness_fv_controls/c190_stopped_look.sh).
#   c191_unseen_look  the driver's look at the values does not guide the fuzzer: with it and without it the fuzzer sees the same of the
#                 same inputs (C++, Go, Rust), or finds the same corpus from the same seed (tests/harness_fv_controls/c191_unseen_look.sh).
#   c124_env_guard  the clean environment cannot be faked: one run with an exported shell function named env (it
#                 prints nothing, so the environment looks clean), a BASH_ENV file, env and bash shims first on PATH,
#                 LC_ALL=C.UTF-8, CC=/nonexistent/cc and ASAN_OPTIONS=detect_leaks=0: none of the three ran, the build
#                 used the system compiler (PASS), fuzz.json records the clean PATH, and the caller's FV_PY is an
#                 override in the record. (b) TMOUT=0.000001 and (c) FUNCNEST=1 (bash -p still imports both: a read
#                 that times out, a function call that aborts) with LC_ALL=C.UTF-8, CC=/nonexistent/cc and
#                 ASAN_OPTIONS: still re-executed, PASS with the clean PATH. (d) The internal first argument
#                 --fv-clean-child passed by the caller with its own environment: ERROR (exit 3), "not the clean one".
#                 (h) FV_* names outside [A-Z0-9_] (FV_lower, FV_A-B), which the record cannot hold: ERROR (exit 3)
#                 before any build, naming the count; (i) the same through formal_task's COUPLE command
#                 (fuzz_env_cmd): ERROR. Red: PASS, neither name in the record.
#                 (e) FV_SOLC_VERSION (a value config/ sets) given as config/'s own value, a newline and more: ERROR
#                 (exit 3) before any build, naming it (a line-by-line comparison would see config/'s value and record
#                 no override). (f) With
#                 SSH_AUTH_SOCK set by the caller, an implementation that traps when it sees SSH_AUTH_SOCK or the
#                 private carrier name RUN_FUZZ_SSH_AUTH_SOCK: PASS (neither reached it), ssh_agent recorded, and no
#                 override but the unpinned spec's FV_SIGNER_PINS (its binding is changed: lib_unpinned.sh). (g) The ssh worker path still gets the socket: --remote ssh:C124:1 whose ssh arguments
#                 (FV_WORKER_SSH_C124: -F /dev/null and a ProxyCommand that records the SSH_AUTH_SOCK it sees, then
#                 fails; a worker target that any bundle meets) make the worker connection fail (ERROR), and the ProxyCommand saw the caller's socket.
#   c90_retention_recorded  (a) a generation stopped by its time guard is in classes.error; (b) FV_NO_CLASSIFY=1
#                 is recorded (no classification, no retention), never silent.
#   c113_hook_hosts_env  a test hook set in config/hosts.env without export is recorded in fuzz.json test_hooks.
#   c108_no_classify_close  CLOSE reads coverage from the record, and a refusal for reduced coverage keeps the task
#                 in CLOSE (exit 11): (a) the FV_NO_CLASSIFY=1 campaign (c90 (b)) is refused, then closed with
#                 --reduced-coverage REASON on the same task (the reason right after the signer in closure.json,
#                 at the head of closure.md, whose coverage section says "not classified"); (b) the same through
#                 run; (c) the retention time guard (c90 (a)) and (d) a retention budget at or below its corpus
#                 (retain_runs = 10) are refused (their campaigns changed fv.toml, so ran on the unpinned spec: the
#                 task gets c90 (b)'s record with that campaign's classification); (e) a record with a test hook is ERROR even with the flag;
#                 (f) a target that the harness could not link itself is refused; (g) the campaign says itself when its PASS is of less
#                 than a full one; (h) a library of the project that nothing built here is refused, then closed with the reason and
#                 named in closure.json and closure.md.
#   c59_merge_inner_start  the inner merge process exits at start, before any input (no input to blame;
#                 libFuzzer exits 0 having merged nothing): ERROR "did not complete in one attempt".
#   c30_draft_not_countable  a draft (an UNSIGNED spec_lock.sh manifest) can be validated with
#                 run_fuzz.sh --draft but never counts: (a) the --draft run is stamped "DRAFT (unsigned, not
#                 countable)" first in fuzz.log and fuzz.json, its verdict reads "DRAFT PASS", and the
#                 persisted corpus is not merged into; (b) the same manifest without --draft is BLOCKED;
#                 (c) a task with that manifest stops at SPEC_LOCK (BLOCKED); (d) CLOSE given a draft
#                 fuzz.json refuses (ERROR, no closure.json).
#
# Prints one "ID RESULT DETAIL" line per control; exit 0 iff all behave as specified. Controls
# never write to the persisted corpus (--no-merge; the corpus is copied into OUTDIR first).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$ROOT/tests/harness_fv_controls/lib_classes.sh"   # classes_ok: a clean run's classification ran to the end
. "$ROOT/scripts/lib.sh"
OUT="$1"; mkdir -p "$OUT"
# The pre-sign rehearsal (tests/presign_rehearsal.sh) sets FV_TEST_HOOK_REHEARSAL_KEY in its own environment: a task
# that closes then ends in REHEARSED (never a closure), whose bundle starts with the rehearsal key (closure.json) and
# two lines (closure.md). Any other run must end CLOSED.
CLOSED_STATE=CLOSED; RH=0; [ -n "${FV_TEST_HOOK_REHEARSAL_KEY:-}" ] && { CLOSED_STATE=REHEARSED; RH=1; }
FIX="$ROOT/fixtures/conservation"; LOCK="$ROOT/locks/conservation.sha256"
CPP="$ROOT/fixtures/conservation_cpp/fuzz"
fails=0
# A campaign on a CHANGED binding (another fv.toml or binding, a --cmake-arg, extra files) runs on the unpinned copy of the spec
# (lib_unpinned.sh: never countable, CLOSE refuses it): UNPIN=1 campaign ..., or UFIX, ULOCK and env "${UENV[@]}" where
# run_fuzz.sh is called directly. Every other campaign runs on the shipped spec, whose lock signs the binding.
. "$ROOT/tests/harness_fv_controls/lib_unpinned.sh"
unpinned_specs "${OUT:?}/unpinned" conservation="$FIX" || { echo "unpinned_specs WRONG the unpinned spec could not be made"; fails=1; }
UFIX=$(up_lean conservation); ULOCK=$(up_lock conservation); UENV=("${UP_ENV[@]}")
UHOOK='"FV_TEST_HOOK_EPHEMERAL_KEY"'   # the hook every such run records (jq text), next to the control's own

campaign() { # campaign ID ARGS...  (CMAKE_DIR overrides the fuzz directory; UNPIN=1: the unpinned spec, above)
  local id="$1" sp=(--lean-project "$FIX" --lock "$LOCK") ue=(); shift
  [ -z "${UNPIN:-}" ] || { sp=(--lean-project "$UFIX" --lock "$ULOCK"); ue=("${UENV[@]}"); }
  rm -rf "$OUT/$id"; mkdir -p "$OUT/$id"
  cp -r "$CPP/corpus" "$OUT/$id/corpus"
  env "${ue[@]}" "$ROOT/fuzz/run_fuzz.sh" "${sp[@]}" --cmake-dir "${CMAKE_DIR:-$CPP}" \
    --target diff_transfer --corpus "$OUT/$id/corpus" --no-merge --out "$OUT/$id/run" "$@" \
    > "$OUT/$id/run_fuzz.out" 2>&1
}

campaign c1_fuzz --runs 1000000
rc=$?
j="$OUT/c1_fuzz/run/fuzz.json"
lsan=$(cat "$OUT/c1_fuzz/run/replay.log" "$OUT/c1_fuzz/run/campaign.log" 2>/dev/null | grep -c 'LeakSanitizer')
if [ $rc -eq 0 ] && [ "$(jq -r .verdict "$j")" = PASS ] && [ "$lsan" -eq 0 ] && classes_ok "$j"; then
  echo "c1_fuzz OK $(jq -r '"runs=\(.runs) seconds=\(.campaign_seconds) \(.stats)"' "$j") leak_reports=0"
else
  echo "c1_fuzz WRONG exit=$rc leak_reports=$lsan $(jq -c '{verdict,detail,mismatch}' "$j" 2>/dev/null) $(classes_why "$j")"; fails=1
fi

campaign c6_cpp_drift --time 10 --impl-dir "$ROOT/tests/harness_fv_controls/variants/c6_drift"
rc=$?
j="$OUT/c6_cpp_drift/run/fuzz.json"
mm=$(jq -r .mismatch "$j" 2>/dev/null)
t=$(sed -n 's/.*(\([0-9.]*\) s after start).*/\1/p' <<< "$mm")
repro=$(ls "$OUT/c6_cpp_drift/run/artifacts/" 2>/dev/null | head -1)
if [ $rc -eq 1 ] && [ -n "$t" ] && [ -n "$repro" ]; then
  echo "c6_cpp_drift OK FAIL after ${t}s (found at the corpus replay or the campaign; no time limit asserted); reproducer $repro; $(grep -A4 'diff-oracle: MISMATCH' "$OUT/c6_cpp_drift/run/campaign.log" | grep -E 'oracle|impl' | tr -s ' ' | tr '\n' ';')"
else
  echo "c6_cpp_drift WRONG exit=$rc mismatch=[$mm] reproducer=[$repro]"; fails=1
fi
campaign c7_lsan_leak --time 10 --impl-dir "$ROOT/tests/harness_fv_controls/variants/c7_leak"
rc=$?
j="$OUT/c7_lsan_leak/run/fuzz.json"
log="$OUT/c7_lsan_leak/run/campaign.log"; [ -s "$log" ] || log="$OUT/c7_lsan_leak/run/replay.log"
if [ $rc -eq 1 ] && grep -q 'ERROR: LeakSanitizer: detected memory leaks' "$log" && grep -q 'ledger.hpp' "$log"; then
  echo "c7_lsan_leak OK leak reported: $(grep -m1 -E 'leak of [0-9]+ byte' "$log" | sed 's/^ *//'); $(grep -m1 -oE 'ledger::transfer.*ledger\.hpp:[0-9]+:[0-9]+' "$log" | sed 's|(.*) .*/|() at |')"
else
  echo "c7_lsan_leak WRONG exit=$rc verdict=$(jq -r .verdict "$j" 2>/dev/null): production leak not reported"; fails=1
fi

# Control 8: a tampered vendored copy of the harness template in the fuzz directory.
# The fuzz directory lives outside $OUT/c8_vendored_tamper, which campaign() recreates.
V="$OUT/c8_fuzzdir"; rm -rf "$V"; mkdir -p "$V"
cp -r "$CPP"/. "$V"/
# Each copy cites a pinned id whose body equals the harness's current file (fuzz/VENDORED.sha256).
pin_missing=""
for f in LeanOracle.cmake diff_oracle_template.cpp fv_classify.hpp; do
  case "$f" in *.cmake) c="#" ;; *) c="//" ;; esac
  rel=$(awk -v n="$f" -v h="$(sha256sum < "$ROOT/fuzz/$f" | cut -d' ' -f1)" '!/^#/ && $2 == n && $3 == h { print $1; exit }' "$ROOT/fuzz/VENDORED.sha256")
  [ -n "$rel" ] || pin_missing+="$f "
  { echo "$c Vendored from fv-harness ${rel:-UNPINNED} ($f), unchanged below this header."; echo "$c"; cat "$ROOT/fuzz/$f"; } > "$V/$f"
done
[ -z "$pin_missing" ] || echo "c8 setup: no VENDORED.sha256 pin for the current body of: $pin_missing" >&2
"$ROOT/fuzz/check_vendored.sh" "$V" > "$OUT/c8_untampered.json" 2>/dev/null; rc0=$?
sed -i 's/  if (rc != 0) {/  if (false \&\& rc != 0) {/' "$V/diff_oracle_template.cpp"
grep -q 'if (false && rc != 0)' "$V/diff_oracle_template.cpp" || echo "c8 setup: tamper line not found" >&2
CMAKE_DIR="$V" campaign c8_vendored_tamper --runs 1000
rc=$?
j="$OUT/c8_vendored_tamper/run/fuzz.json"
if [ $rc0 -eq 0 ] && [ $rc -eq 1 ] && [ "$(jq -r .verdict "$j")" = FAIL ] \
   && jq -e '.vendored["diff_oracle_template.cpp"].match == false and .vendored["LeanOracle.cmake"].match == true' "$j" > /dev/null \
   && [ ! -d "$OUT/c8_vendored_tamper/run/build" ]; then
  echo "c8_vendored_tamper OK untampered pair passes; tampered template: FAIL before build: $(jq -r .detail "$j"); body $(jq -r '.vendored["diff_oracle_template.cpp"].body_sha256[0:12]' "$j") != pinned $(jq -r '.vendored["diff_oracle_template.cpp"].pinned_sha256[0:12]' "$j")"
else
  echo "c8_vendored_tamper WRONG untampered_rc=$rc0 exit=$rc $(jq -c '{verdict,detail,vendored}' "$j" 2>/dev/null)"; fails=1
fi

# Control 9: an edge class the generator never reaches must be reported, without touching the verdict.
V9="$OUT/c9_fuzzdir"; rm -rf "$V9"; mkdir -p "$V9"; cp -r "$CPP"/. "$V9"/
sed -i 's|return Op{fvfuzz::pick_u64(in), fvfuzz::pick_u64(in)};|return Op{fvfuzz::pick_u64(in), in.ConsumeIntegralInRange<uint64_t>(0, 10000)};  // c9: never above the cap|' "$V9/binding.hpp"
grep -q 'c9: never above the cap' "$V9/binding.hpp" || echo "c9 setup: generator line not found" >&2
UNPIN=1 CMAKE_DIR="$V9" campaign c9_edge_not_exercised --runs 20000 --impl-dir "$ROOT/fixtures/conservation_cpp/impl"
rc=$?
j="$OUT/c9_edge_not_exercised/run/fuzz.json"; j1="$OUT/c1_fuzz/run/fuzz.json"
cls="domain: fee rate above the cap (bps > 10000)"
if [ $rc -eq 0 ] && [ "$(jq -r .verdict "$j")" = PASS ] && jq -e --arg c "$cls" '.classes.labels_only and (.classes.not_exercised | index($c)) and ([.classes.classes[] | select(.kind == "generic" and .inputs > 0)] | length > 0)' "$j" > /dev/null \
   && jq -e --arg c "$cls" '[.classes.classes[] | select(.class == $c and .inputs > 0)] | length == 1' "$j1" > /dev/null \
   && [ -s "$OUT/c9_edge_not_exercised/run/classify/review_deck.md" ]; then
  echo "c9_edge_not_exercised OK verdict PASS; NOT EXERCISED: [$cls]; c1 normal generator: $(jq -r --arg c "$cls" '.classes.classes[] | select(.class == $c) | "\(.inputs) inputs"' "$j1"); $(jq -r '.classes | "\(.inputs) inputs, \([.classes[] | select(.inputs > 0)] | length) classes hit, \(.not_exercised | length) not exercised"' "$j")"
else
  echo "c9_edge_not_exercised WRONG exit=$rc $(jq -c '{verdict, ne: .classes.not_exercised, err: .classes.error}' "$j" 2>/dev/null) c1: $(jq -c --arg c "$cls" '[.classes.classes[]? | select(.class == $c)]' "$j1" 2>/dev/null)"; fails=1
fi

# Controls 10-12: leaks on one input class, a hang, unbounded reachable growth.
VAR="$ROOT/tests/harness_fv_controls/variants"
campaign c10_leak_class --time 60 --impl-dir "$VAR/c10_leak_class"
rc=$?; j="$OUT/c10_leak_class/run/fuzz.json"
if [ $rc -eq 1 ] && jq -e '(.detail | contains("LEAK: ")) and ([.classes.finding_classes[]?[] | select(. == "domain: amount exceeds the balance (amt > a)")] | length > 0)' "$j" > /dev/null; then
  echo "c10_leak_class OK $(jq -r .detail "$j"); finding classes: $(jq -r '[.classes.finding_classes[]?[] | select(startswith("domain:"))] | unique | join(", ")' "$j")"
else
  echo "c10_leak_class WRONG exit=$rc $(jq -c '{detail, fc: .classes.finding_classes}' "$j" 2>/dev/null)"; fails=1
fi
for c in c11_hang c12_growth; do
  D="$OUT/${c}_fuzzdir"; rm -rf "$D"; mkdir -p "$D"; cp -r "$CPP"/. "$D"/
  case $c in
    c11_hang)   printf 'timeout = 2\n' >> "$D/fv.toml" ;;          # the fixture's [fuzz] table
    c12_growth) printf 'rss_limit_mb = 256\n' >> "$D/fv.toml" ;;
  esac
  UNPIN=1 CMAKE_DIR="$D" campaign $c --time 60 --impl-dir "$VAR/$c"
  rc=$?; j="$OUT/$c/run/fuzz.json"
  want="HANG: input exceeded 2 s"; [ $c = c12_growth ] && want="OOM: "
  art=$(ls "$OUT/$c/run/artifacts/" 2>/dev/null | grep -E '^(timeout|oom)-' | head -1)
  logs=("$OUT/$c/run/replay.log" "$OUT/$c/run/campaign.log")
  # c11: libFuzzer itself must have stopped the input at the configured 2 s (not a longer default);
  # c12: the OOM must be against the configured 256 MB, not libFuzzer's 2048 MB default.
  if [ $c = c11_hang ]; then
    n=$(cat "${logs[@]}" 2>/dev/null | grep -m1 -oE 'timeout after [0-9]+ seconds' | grep -oE '[0-9]+')
    bound_ok=$([ -n "$n" ] && [ "$n" -le 3 ] && echo 1)
  else
    bound_ok=$(jq -e '.detail | contains("limit: 256Mb")' "$j" > /dev/null && echo 1)
  fi
  if [ $rc -eq 1 ] && jq -e --arg w "$want" '.detail | contains($w)' "$j" > /dev/null && [ -n "$art" ] && [ "$bound_ok" = 1 ]; then
    echo "$c OK $(jq -r '.detail + (if (.campaign_seconds // "") != "" then " (campaign " + (.campaign_seconds | .[0:5]) + " s)" else "" end)' "$j"); stopped at: $(cat "${logs[@]}" 2>/dev/null | grep -m1 -oE 'timeout after [0-9]+ seconds|out-of-memory \([^)]*\)'); reproducer $art; limits $(jq -c .limits "$j")"
  else
    echo "$c WRONG exit=$rc $(jq -c '{detail, limits}' "$j" 2>/dev/null) artifact=[$art]"; fails=1
  fi
done

# Control 13: classify variables in the caller's environment cannot switch off the comparison.
( export FV_CLASSIFY="$OUT/c13_stray.jsonl" FV_CLASSIFY_RENDER=1 FV_CLASSIFY_TIME_IMPL=1
  campaign c13_classify_env --time 10 --impl-dir "$ROOT/tests/harness_fv_controls/variants/c6_drift" )
rc=$?; j="$OUT/c13_classify_env/run/fuzz.json"; B="$OUT/c13_classify_env/run/build"
nm_v=$(nm -C "$B/diff_transfer" 2>/dev/null | grep -c fv_classify_build_marker)
nm_c=$(nm -C "$B/diff_transfer_classify" 2>/dev/null | grep -c fv_classify_build_marker)
# The drift may be caught in the corpus replay or in the campaign; either is a mismatch FAIL.
if [ $rc -eq 1 ] && jq -e '.detail | contains("oracle/implementation mismatch")' "$j" > /dev/null && [ "$nm_v" = 0 ] && [ "$nm_c" -ge 1 ]; then
  echo "c13_classify_env OK env exported, still FAIL: $(jq -r .detail "$j") ($(jq -r .mismatch "$j" | cut -c1-60)); nm: verdict binary 0 classify markers, classify binary $nm_c"
else
  echo "c13_classify_env WRONG exit=$rc detail=[$(jq -r .detail "$j" 2>/dev/null)] nm verdict=$nm_v classify=$nm_c"; fails=1
fi

# Control 14: a zero limit in fv.toml is refused (it would disable HANG/OOM detection).
bad=""
for k in timeout rss_limit_mb malloc_limit_mb; do
  Z="$OUT/c14_zero_limits/$k"; rm -rf "$Z"; mkdir -p "$Z/fuzz"; printf '[fuzz]\n%s = 0\n' "$k" > "$Z/fuzz/fv.toml"
  "$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$Z/fuzz" --target diff_transfer \
    --no-merge --out "$Z/run" > "$Z/run_fuzz.out" 2>&1
  zrc=$?
  if [ $zrc -ne 3 ] || ! jq -e --arg k "$k" '.verdict == "ERROR" and (.detail | contains("fv.toml") and contains($k + "=0"))' "$Z/run/fuzz.json" > /dev/null \
     || [ -d "$Z/run/build" ]; then bad+="$k(exit=$zrc) "; fi
done
if [ -z "$bad" ]; then
  echo "c14_zero_limits OK timeout=0, rss_limit_mb=0, malloc_limit_mb=0 each refused: ERROR exit 3 before build ($(jq -r .detail "$OUT/c14_zero_limits/timeout/run/fuzz.json"))"
else
  echo "c14_zero_limits WRONG not refused: $bad"; fails=1
fi

D30="$OUT/c30"; rm -rf "$D30"; mkdir -p "$D30"
cp -r "$FIX" "$D30/proj"; rm -rf "$D30/proj/.lake" "$D30/proj/spec/solution"
"$ROOT/scripts/spec_lock.sh" lock "$D30/proj" "$D30/draft.sha256" > "$D30/lock.out" 2>&1
cp -r "$CPP/corpus" "$D30/corpus"; n0=$(ls "$D30/corpus" | wc -l)
"$ROOT/fuzz/run_fuzz.sh" --draft --lean-project "$D30/proj" --lock "$D30/draft.sha256" --cmake-dir "$CPP" \
  --target diff_transfer --runs 20000 --corpus "$D30/corpus" --out "$D30/draft" > "$D30/draft.out" 2>&1; ra=$?
ja="$D30/draft/fuzz.json"; n1=$(ls "$D30/corpus" | wc -l)
"$ROOT/fuzz/run_fuzz.sh" --lean-project "$D30/proj" --lock "$D30/draft.sha256" --cmake-dir "$CPP" \
  --target diff_transfer --runs 20000 --corpus "$D30/corpus" --no-merge --out "$D30/signed-path" > "$D30/signed-path.out" 2>&1; rb=$?
jb="$D30/signed-path/fuzz.json"
FT=(python3 -I "$ROOT/scripts/formal_task.py"); T30="c30-draft-$$"; T30d="c30-close-$$"
"${FT[@]}" init "$T30" --project "$D30/proj" --lock "$D30/draft.sha256" --cmake-dir "$CPP" --target diff_transfer \
  --fuzz-runs 1000 > "$D30/task.out" 2>&1
"${FT[@]}" spec-lock "$T30" >> "$D30/task.out" 2>&1; rc_c=$?
st_c=$(jq -r .state "$FV_ROOT/tasks/$T30/state.json" 2>/dev/null)
mkdir -p "$D30/audit"; echo '{"verdict": "PASS", "stages": {}}' > "$D30/audit/verdict.json"
mkdir -p "$FV_ROOT/tasks/$T30d"
jq --arg a "$D30/audit" --arg c "$D30/draft" --arg t "$T30d" '.task = $t | .state = "CLOSE" | .last_audit = $a | .last_couple = $c' \
  "$FV_ROOT/tasks/$T30/state.json" > "$FV_ROOT/tasks/$T30d/state.json"
"${FT[@]}" close "$T30d" >> "$D30/task.out" 2>&1; rc_d=$?
st_d=$(jq -r .state "$FV_ROOT/tasks/$T30d/state.json" 2>/dev/null); cl_d=$([ -e "$FV_ROOT/tasks/$T30d/closure.json" ] && echo yes || echo no)
cp -r "$FV_ROOT/tasks/$T30" "$FV_ROOT/tasks/$T30d" "$D30/" 2>/dev/null; rm -rf "$FV_ROOT/tasks/$T30" "$FV_ROOT/tasks/$T30d"
if [ ! -e "$D30/draft.sha256.sig" ] && [ $ra -eq 0 ] && [ "$(jq -r 'keys_unsorted[0]' "$ja")" = draft ] \
   && [ "$(jq -r .verdict "$ja")" = "DRAFT PASS" ] && grep -q '^DRAFT (unsigned, not countable)' <<< "$(head -1 "$D30/draft/fuzz.log")" \
   && [ "$n0" = "$n1" ] && [ $rb -eq 2 ] && [ "$(jq -r .verdict "$jb")" = BLOCKED ] \
   && [ $rc_c -ne 0 ] && [ "$st_c" = BLOCKED ] && [ $rc_d -eq 3 ] && [ "$st_d" = ERROR ] && [ "$cl_d" = no ]; then
  echo "c30_draft_not_countable OK --draft: \"$(jq -r .verdict "$ja")\" (first key draft, fuzz.log line 1 DRAFT, corpus $n0 -> $n1 files); same manifest without --draft: BLOCKED; task: SPEC_LOCK -> BLOCKED; CLOSE on a draft fuzz.json: ERROR, no closure"
else
  echo "c30_draft_not_countable WRONG draft exit=$ra verdict=$(jq -r .verdict "$ja" 2>/dev/null) first_key=$(jq -r 'keys_unsorted[0]' "$ja" 2>/dev/null) corpus $n0->$n1; signed-path exit=$rb; task rc=$rc_c state=$st_c; close rc=$rc_d state=$st_d closure=$cl_d"; fails=1
fi

D32="$OUT/c32"; rm -rf "$D32"; mkdir -p "$D32"; bad32=""
for kv in "max_len = 0" "len_control = -1"; do
  k=${kv%% *}; Z="$D32/$k"; mkdir -p "$Z"; cp -r "$ROOT/fixtures/conservation_cpp/." "$Z/ex"
  printf '%s\n' "$kv" >> "$Z/ex/fuzz/fv.toml"   # the fixture's [fuzz] table
  "$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$Z/ex/fuzz" --target diff_transfer \
    --corpus "$Z/corpus" --no-merge --out "$Z/run" > "$Z/run_fuzz.out" 2>&1; zrc=$?
  if [ $zrc -ne 3 ] || ! jq -e --arg k "$k" '.verdict == "ERROR" and (.detail | contains($k))' "$Z/run/fuzz.json" > /dev/null \
     || [ -d "$Z/run/build" ]; then bad32+="$k(exit=$zrc) "; fi
done
Z="$D32/set"; mkdir -p "$Z"; cp -r "$ROOT/fixtures/conservation_cpp/." "$Z/ex"; printf 'max_len = 300\nlen_control = 0\n' >> "$Z/ex/fuzz/fv.toml"
cp -r "$CPP/corpus" "$Z/corpus"
env "${UENV[@]}" "$ROOT/fuzz/run_fuzz.sh" --lean-project "$UFIX" --lock "$ULOCK" --cmake-dir "$Z/ex/fuzz" --target diff_transfer \
  --corpus "$Z/corpus" --no-merge --runs 3000 --out "$Z/run" > "$Z/run_fuzz.out" 2>&1; src=$?
j32="$Z/run/fuzz.json"
if [ -z "$bad32" ] && [ $src -eq 0 ] && classes_ok "$j32" && jq -e '.verdict == "PASS" and .limits.max_len == 300 and .limits.len_control == 0' "$j32" > /dev/null \
   && grep -q 'lim: 300' "$Z/run/campaign.log" && ! grep -q -- '-max_len is not provided' "$Z/run/campaign.log" \
   && jq -e '.limits.max_len == null and .limits.len_control == null' "$OUT/c1_fuzz/run/fuzz.json" > /dev/null; then
  echo "c32_len_limits OK max_len=0, len_control=-1: ERROR before build; max_len=300 len_control=0: campaign at lim 300, recorded $(jq -c '.limits | {max_len, len_control}' "$j32"); c1 records null"
else
  echo "c32_len_limits WRONG refused-bad=[${bad32:-ok}] set: exit=$src $(jq -c '{verdict, limits}' "$j32" 2>/dev/null) c1: $(jq -c '.limits | {max_len, len_control}' "$OUT/c1_fuzz/run/fuzz.json" 2>/dev/null)"; fails=1
fi

campaign c38_jobs_clean --jobs 4 --runs 40000
rca=$?; ja="$OUT/c38_jobs_clean/run/fuzz.json"
campaign c38_jobs_one --jobs 4 --time 30 --impl-dir "$ROOT/tests/harness_fv_controls/variants/c38_one_worker"
rcb=$?; jb="$OUT/c38_jobs_one/run/fuzz.json"
if [ $rca -eq 0 ] && classes_ok "$ja" && jq -e '.verdict == "PASS" and .jobs == 4 and (.workers | length) == 4 and ([.workers[].executions] | all(. != null))
     and .total_executions == ([.workers[].executions] | add) and .total_executions >= 40000' "$ja" > /dev/null \
   && [ $rcb -eq 1 ] && jq -e '(.detail | contains("oracle/implementation mismatch") and contains("worker 2 of 4"))
     and ([.workers[] | select(any(.batches[]; .exit != 0)) | .worker] == [2])' "$jb" > /dev/null; then
  echo "c38_jobs OK 4 workers, $(jq -r .total_executions "$ja") executions in total ($(jq -r '[.workers[].executions] | map(tostring) | join("+")' "$ja")): PASS; drift only in worker 2: $(jq -r .detail "$jb"), workers 0,1,3 exit 0"
else
  echo "c38_jobs WRONG clean exit=$rca $(jq -c '{verdict, total_executions, workers}' "$ja" 2>/dev/null) one-worker exit=$rcb $(jq -c '{verdict, detail, failed: [.workers[]? | select(any(.batches[]; .exit != 0)) | .worker]}' "$jb" 2>/dev/null)"; fails=1
fi

t138=$(date +%s); r138=""
campaign c138_grow --jobs 4 --runs 40000 --impl-dir "$ROOT/tests/harness_fv_controls/variants/c138_corpus_grow"; rg138=$?
campaign c138_each --runs 20000 --impl-dir "$ROOT/tests/harness_fv_controls/variants/c138_corpus_grow_each"; re138=$?
for c in "a:c138_grow:$rg138:40000:10000" "b:c138_each:$re138:20000:20000"; do
  IFS=: read -r k id rc want share <<< "$c"; m="$OUT/$id/run/merge.json"; j="$OUT/$id/run/fuzz.json"
  { [ "$rc" -eq 0 ] && jq -e --argjson w "$want" '.verdict == "PASS" and .total_executions >= $w' "$j" > /dev/null \
    && jq -e --argjson s "$share" '([.workers[] | .batches[] | select(.batch == 0) | .post_replay] | any(. < $s))
         and ([.workers[] | (.batches | length)] | max) >= 2
         and ([.workers[] | .batches[] | .log] | length == (unique | length))
         and ([.workers[] | .batches[] | select(.batch == 0) | .log | endswith("/campaign.log")] | any | not)' "$m" > /dev/null \
    && jq -e '.topup_batches >= 1 and .topup_cap_reached == false' "$j" > /dev/null; } \
    || r138+="($k) exit=$rc $(jq -c '{verdict, detail, total_executions}' "$j" 2>/dev/null | cut -c1-140) batches=$(jq -c '[.workers[] | [.batches[] | .post_replay]]' "$m" 2>/dev/null); "
done
# (c) --runs with --time: batch 0 stops on time, short of its share; no top-up may run past the time (bounded here).
rm -rf "$OUT/c138_time"; mkdir -p "$OUT/c138_time"; cp -r "$CPP/corpus" "$OUT/c138_time/corpus"; tt=$(date +%s)
timeout -k 10 150 "$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$CPP" --target diff_transfer \
  --corpus "$OUT/c138_time/corpus" --no-merge --out "$OUT/c138_time/run" --runs 100000000 --time 5 > "$OUT/c138_time/run_fuzz.out" 2>&1; rt138=$?
tt=$(( $(date +%s) - tt )); j="$OUT/c138_time/run/fuzz.json"; m="$OUT/c138_time/run/merge.json"
nb=$(awk -F'\t' 'END { print NR }' "$OUT/c138_time/run/batches.tsv" 2>/dev/null)
{ [ "$rt138" -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | test("not countable")) and (.detail | test("--time"))
       and .topup_batches == 0' "$j" > /dev/null && [ "$nb" = 1 ]; } \
  || r138+="(c) --runs 100000000 --time 5: exit=$rt138 after ${tt}s, $nb batch(es) $(jq -c '{verdict, detail, topup_batches}' "$j" 2>/dev/null | cut -c1-200); "
w138=$(( $(date +%s) - t138 ))
if [ -z "$r138" ]; then
  echo "c138_topup OK (a) workers adding to the shared corpus, (b) one worker whose every batch replays one input more: each first batch short of its share, then PASS by top-up batches ($(for id in c138_grow c138_each; do jq -r '"\(.total_executions) in \([.workers[] | .batches | length] | add) batches"' "$OUT/$id/run/merge.json"; done | paste -sd';' -)), distinct batch logs; (c) --runs with --time 5: ERROR after ${tt}s [$(jq -r .detail "$OUT/c138_time/run/fuzz.json" | cut -c1-90)], 1 batch, no top-up; wall time ${w138} s"
else
  echo "c138_topup WRONG $r138 wall time ${w138} s"; fails=1
fi

# Control 139: the campaign's temporary files stay in the run. A campaign with a merge into its persisted corpus (no
# --no-merge): libFuzzer's merge control file, the one temporary file whose path a log names ("MERGE-INNER: using the
# control file ..."), must be in RUN/tmp, which is mode 700 and empty afterwards, and fuzz.json records .env.tmpdir.
# Red (v0.3.5 and earlier): /tmp/libFuzzerTemp.Merge<pid>.txt, no .env.tmpdir.
D139="$OUT/c139_fuzz_tmpdir"; rm -rf "$D139"; mkdir -p "$D139"; cp -r "$CPP/corpus" "$D139/corpus"
"$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$CPP" --target diff_transfer \
  --corpus "$D139/corpus" --out "$D139/run" --runs 5000 > "$D139/run_fuzz.out" 2>&1; rc139=$?
j139="$D139/run/fuzz.json"; R139=$(cd "$D139/run" 2>/dev/null && pwd)
cf139=$(sed -n "s/^MERGE-INNER: using the control file '\(.*\)'\$/\1/p" "$D139/run/merge.log" 2>/dev/null | head -1)
m139=$(stat -c %a "$D139/run/tmp" 2>/dev/null)
left139=$(find "$D139/run/tmp" -mindepth 1 2>/dev/null | head -3 | tr '\n' ' ')
if [ $rc139 -eq 0 ] && jq -e --arg t "$R139/tmp" '.verdict == "PASS" and .env.tmpdir == $t' "$j139" > /dev/null \
   && [ -n "$cf139" ] && [ "${cf139#"$R139/tmp/"}" != "$cf139" ] && [ "$m139" = 700 ] && [ -z "$left139" ]; then
  echo "c139_fuzz_tmpdir OK a campaign with a merge: PASS, libFuzzer's merge control file in RUN/tmp ($(basename "$cf139")), RUN/tmp mode 700 and empty afterwards, fuzz.json .env.tmpdir = RUN/tmp"
else
  echo "c139_fuzz_tmpdir WRONG exit=$rc139 merge control file [${cf139:-none}] RUN/tmp mode [${m139:-none}] left [${left139}] $(jq -c '{verdict, detail, tmpdir: .env.tmpdir}' "$j139" 2>/dev/null)"; fails=1
fi

# Control 142: see the header. rp142 DIR NEW RUNS: the run's binary by hand, as run_fuzz.sh's single-process campaign
# runs it (its limits and sanitizer options), from DIR's copy of the starting corpus and an empty NEW, under NR142
# (setarch -R where it exists). The replays are an observation only (no pass or fail): libFuzzer's feedback can depend
# on addresses (one seed of this fixture, replayed by hand with address randomization, gave two different sets of new
# units: 11 and 5 of 16 runs, and one set in 4 of 4 under setarch -R).
D142="$OUT/c142_seed_replay"; rm -rf "$D142"; mkdir -p "$D142"; cp -r "$CPP/corpus" "$D142/corpus"; why142=""; obs142=""
NR142=(); setarch "$(uname -m)" -R true 2> /dev/null && NR142=(setarch "$(uname -m)" -R)
rp142() { # rp142 RUN SEED RUNS NAME [CORPUS]: replays into $D142/NAME
  local r="$1" sd="$2" n="$3" nm="$4" c="${5:-$D142/corpus}"; local d="$D142/$nm"; mkdir -p "$d/new" "$d/art" "$d/tmp"
  local b="$r/link/diff_transfer"; [ -x "$b" ] || b="$r/build/diff_transfer"   # the harness's own link (v0.4.3), else the build's
  local lim; lim=$(jq -r '.limits | "-timeout=\(.timeout_s) -rss_limit_mb=\(.rss_limit_mb) -malloc_limit_mb=\(.malloc_limit_mb) -report_slow_units=\(.report_slow_units_s)"' "$r/fuzz.json")
  (cd "$d" && env TMPDIR="$d/tmp" LSAN_OPTIONS="detect_leaks=1" UBSAN_OPTIONS="print_stacktrace=1:halt_on_error=1" \
     FV_FUZZ_ARTIFACT_DIR="$d/art" "${NR142[@]}" "$b" $lim -seed="$sd" -runs="$n" -print_final_stats=1 \
     -artifact_prefix="$d/art/" "$d/new" "$c" > "$d/log" 2>&1); }
seed142() { # seed142 RUN: "" when fuzz.json .seed, the batch line and libFuzzer's "INFO: Seed:" agree on a seed in range
  local s; s=$(jq -r '.seed // empty' "$1/fuzz.json" 2>/dev/null)
  if ! [[ "$s" =~ ^[1-9][0-9]{0,9}$ ]] || [ "$s" -gt 1000000000 ]; then echo "fuzz.json .seed is [${s:-absent}]"
  elif [ "$(cut -f4 "$1/batches.tsv")" != "$s" ] || ! grep -qx "INFO: Seed: $s" "$1/campaign.log"; then
    echo "batch line seed [$(cut -f4 "$1/batches.tsv" | tr '\n' ' ')], libFuzzer [$(grep -m1 '^INFO: Seed:' "$1/campaign.log")], recorded $s"; fi; }
"${NR142[@]}" "$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$CPP" --target diff_transfer \
  --corpus "$D142/corpus" --no-merge --out "$D142/run" --runs 5000 > "$D142/run_fuzz.out" 2>&1; rc142=$?
j142="$D142/run/fuzz.json"; s142=$(jq -r '.seed // empty' "$j142" 2>/dev/null)
if [ $rc142 -ne 0 ] || [ "$(jq -r .verdict "$j142" 2>/dev/null)" != PASS ]; then why142+="(a) the clean campaign: exit $rc142 $(jq -c '{verdict, detail}' "$j142" 2>/dev/null); "
elif e=$(seed142 "$D142/run"); [ -n "$e" ]; then why142+="(a) $e; "
else
  n142=$(sed -n 's/^Done \([0-9]*\) runs in .*/\1/p' "$D142/run/campaign.log" | tail -1)
  rp142 "$D142/run" "$s142" "$n142" pass
  f1=$(grep -E '^#[0-9]+[[:space:]]+DONE' "$D142/run/campaign.log" | tail -1 | grep -oE 'cov: [0-9]+ ft: [0-9]+ corp: [0-9]+/[0-9]+b'); f2=$(grep -E '^#[0-9]+[[:space:]]+DONE' "$D142/pass/log" | tail -1 | grep -oE 'cov: [0-9]+ ft: [0-9]+ corp: [0-9]+/[0-9]+b')
  u1=$(ls "$D142/run/new_corpus" | sort | sha256sum | cut -c1-16); u2=$(ls "$D142/pass/new" | sort | sha256sum | cut -c1-16)
  if [ -n "$f1" ] && [ "$f1" = "$f2" ] && [ "$u1" = "$u2" ]; then obs142+="replay of seed $s142 ($n142 runs): the same [$f1] and new units $u1; "
  else obs142+="replay of seed $s142 ($n142 runs) differs: [$f1] vs [$f2], new units $u1 ($(ls "$D142/run/new_corpus" | wc -l)) vs $u2 ($(ls "$D142/pass/new" | wc -l)); "; fi
fi
mkdir -p "$D142/empty"
"${NR142[@]}" "$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$CPP" --target diff_transfer \
  --corpus "$D142/empty" --no-merge --out "$D142/drift" --runs 200000 --impl-dir "$ROOT/tests/harness_fv_controls/variants/c6_drift" \
  > "$D142/drift.out" 2>&1; rcd142=$?
sd142=$(jq -r '.seed // empty' "$D142/drift/fuzz.json" 2>/dev/null)
a1=$(ls "$D142/drift/artifacts" 2>/dev/null | grep -E '^(crash|mismatch)-' | sort | tr '\n' ' ')
if [ $rcd142 -ne 1 ] || [ "$(jq -r .verdict "$D142/drift/fuzz.json" 2>/dev/null)" != FAIL ] || [ -z "$a1" ]; then
  why142+="(b) the drift: exit $rcd142 verdict $(jq -r .verdict "$D142/drift/fuzz.json" 2>/dev/null) reproducers [$a1]; "
elif e=$(seed142 "$D142/drift"); [ -n "$e" ]; then why142+="(b) the drift: $e; "
else
  at1=$(grep -aE '^#[0-9]+' "$D142/drift/campaign.log" | tail -1 | awk '{print $1}')
  mkdir -p "$D142/empty2"; rp142 "$D142/drift" "$sd142" 200001 fail "$D142/empty2"
  a2=$(ls "$D142/fail/art" 2>/dev/null | grep -E '^(crash|mismatch)-' | sort | tr '\n' ' '); at2=$(grep -aE '^#[0-9]+' "$D142/fail/log" | tail -1 | awk '{print $1}')
  if [ "$a1" = "$a2" ]; then obs142+="drift replay of seed $sd142: the same reproducer [${a2% }] (last line ${at1:-none} / ${at2:-none})"
  else obs142+="drift replay of seed $sd142 differs: [${a1% }] (last line ${at1:-none}) vs [${a2% }] (last line ${at2:-none})"; fi
fi
if [ -z "$why142" ]; then
  echo "c142_seed_replay OK (a) seed $s142 in fuzz.json, the batch line and libFuzzer's log; (b) c6's drift: FAIL with seed $sd142 recorded the same way. Observation (not checked; ${NR142[*]:-address randomization on}): ${obs142% ; }"
else
  echo "c142_seed_replay WRONG ${why142% ; }"; fails=1
fi

# Control 140: see the header. (a) keeps an outer rehearsal's ID when there is one (this suite under presign).
r140=""; D140="$OUT/c140"; rm -rf "${D140:?}"; mkdir -p "$D140"; cp -r "$CPP/corpus" "$D140/a-corpus"; cp -r "$CPP/corpus" "$D140/b-corpus"
k140="${FV_TEST_HOOK_REHEARSAL_KEY:-c140-rehearsal-a}"
env FV_TEST_HOOK_REHEARSAL_KEY="$k140" FV_REHEARSAL_REAL_HARNESS="${FV_REHEARSAL_REAL_HARNESS:-$D140/no-harness}" \
  FV_REHEARSAL_SIGNER_FP="${FV_REHEARSAL_SIGNER_FP:-SHA256:c140}" FV_REHEARSAL_LINK_DIRS="bin elan" \
  "$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$CPP" --target diff_transfer \
  --corpus "$D140/a-corpus" --no-merge --out "$D140/a" --runs 1000 > "$D140/a.out" 2>&1; ra140=$?
{ [ $ra140 -eq 0 ] && jq -e --arg k "$k140" '.verdict == "PASS" and .env.overrides == [] and .rehearsal == $k' "$D140/a/fuzz.json" > /dev/null; } \
  || r140+="(a) exit=$ra140 $(jq -c '{verdict, detail: (.detail | .[0:90]), rehearsal, overrides: .env.overrides}' "$D140/a/fuzz.json" 2>/dev/null); "
env -u FV_TEST_HOOK_REHEARSAL_KEY FV_REHEARSAL_X=1 \
  "$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$CPP" --target diff_transfer \
  --corpus "$D140/b-corpus" --no-merge --out "$D140/b" --runs 1000 > "$D140/b.out" 2>&1; rb140=$?
{ [ $rb140 -eq 0 ] && jq -e '.verdict == "PASS" and (.env.overrides | index("FV_REHEARSAL_X")) != null and (.rehearsal // "") == ""' \
    "$D140/b/fuzz.json" > /dev/null; } \
  || r140+="(b) exit=$rb140 $(jq -c '{verdict, detail: (.detail | .[0:90]), rehearsal, overrides: .env.overrides}' "$D140/b/fuzz.json" 2>/dev/null); "
# (c) presign's own check, on a fake FV_ROOT (it stops before its rehearsal directory, its key or any copy)
mkdir -p "$D140/root/tvm" "$D140/root/elsewhere"; ln -s tvm "$D140/root/tron-tvm"; ln -s ../elsewhere-out "$D140/root/esc"
env -u FV_TEST_HOOK_REHEARSAL_KEY FV_ROOT="$D140/root" FV_REHEARSAL_DIR="$D140/rd" FV_REHEARSAL_LINK_DIRS="bin tron-tvm" \
  "$ROOT/tests/presign_rehearsal.sh" /bin/true > "$D140/c1.out" 2>&1; rc1=$?
env -u FV_TEST_HOOK_REHEARSAL_KEY FV_ROOT="$D140/root" FV_REHEARSAL_DIR="$D140/rd" FV_REHEARSAL_LINK_DIRS="esc" \
  "$ROOT/tests/presign_rehearsal.sh" /bin/true > "$D140/c2.out" 2>&1; rc2=$?
{ [ $rc1 -eq 2 ] && grep -q 'ABORT: FV_REHEARSAL_LINK_DIRS names tron-tvm, a symlink to tvm, but not tvm' "$D140/c1.out" \
    && [ $rc2 -eq 2 ] && grep -q "ABORT: FV_REHEARSAL_LINK_DIRS: esc is a symlink to '../elsewhere-out', not to a sibling" "$D140/c2.out" \
    && [ ! -e "$D140/rd" ]; } \
  || r140+="(c) dangling: exit=$rc1 [$(tail -1 "$D140/c1.out" | cut -c1-120)] outside: exit=$rc2 [$(tail -1 "$D140/c2.out" | cut -c1-120)] rehearsal dir $([ -e "$D140/rd" ] && echo created || echo none); "
if [ -z "$r140" ]; then
  echo "c140_rehearsal_overrides OK (a) FV_REHEARSAL_* in a rehearsal run (ID $k140): PASS, no override recorded; (b) FV_REHEARSAL_X without the rehearsal key: recorded as an override; (c) presign: a symlinked LINK_DIRS entry without its target, and one pointing out of FV_ROOT: each refused before anything is created"
else
  echo "c140_rehearsal_overrides WRONG $r140"; fails=1
fi

X39="${OUT:?}/c39"; mkdir -p "$X39"
campaign c39_remote_clean --jobs 1 --remote local:2 --runs 30000 --bundle-out "$X39/bundle.tar"
rca=$?; ja="$OUT/c39_remote_clean/run/fuzz.json"
campaign c39_remote_one --jobs 1 --remote local:2 --time 30 --impl-dir "$ROOT/tests/harness_fv_controls/variants/c39_remote_worker"
rcb=$?; jb="$OUT/c39_remote_one/run/fuzz.json"
T1="$X39/t1"; mkdir -p "$T1"; tar -xf "$X39/bundle.tar" -C "$T1"; printf 'x' >> "$(ls "$T1"/bundle/corpus/* | head -1)"
bash "$T1/bundle/fv_worker.sh" "$T1/bundle" 0 1 100 "" 1 > "$X39/worker-tampered.out" 2>&1; rcc=$?
rm -rf "${T1:?}/bundle/out"  # the refused run's own output is not part of a bundle
(cd "$T1/bundle" && find . -type f ! -name MANIFEST.sha256 -printf '%P\n' | LC_ALL=C sort | xargs sha256sum > MANIFEST.sha256)
tar -cf "$X39/remanifested.tar" -C "$T1" bundle
campaign c39_remote_remanifested --jobs 1 --remote local:2 --runs 3000 --bundle "$X39/remanifested.tar"
rcd=$?; jd="$OUT/c39_remote_remanifested/run/fuzz.json"
python3 -I - "$X39/bundle.tar" "$X39/dotdot.tar" <<'PY'
import io, sys, tarfile
src = tarfile.open(sys.argv[1]); out = tarfile.open(sys.argv[2], "w")
def empty(name):
    i = tarfile.TarInfo(name); i.size = 0; out.addfile(i, io.BytesIO(b""))
members = src.getmembers()
out.addfile(members[0], src.extractfile(members[0]) if members[0].isfile() else None)
empty("bundle/../c39-escape")
for k in range(3000): empty("bundle/out-pad/" + "p" * 50 + f"{k:05d}")
for m in members[1:]: out.addfile(m, src.extractfile(m) if m.isfile() else None)
out.close()
PY
le=$(tar -tf "$X39/dotdot.tar" 2>/dev/null | wc -c); l2=$(tar -tf "$X39/dotdot.tar" 2>/dev/null | sed -n 2p)
rm -rf "$OUT/c39_remote_dotdot"; mkdir -p "$OUT/c39_remote_dotdot"; cp -r "$CPP/corpus" "$OUT/c39_remote_dotdot/corpus"
env --default-signal=PIPE "$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$CPP" --target diff_transfer \
  --corpus "$OUT/c39_remote_dotdot/corpus" --no-merge --out "$OUT/c39_remote_dotdot/run" --jobs 1 --remote local:2 --runs 3000 \
  --bundle "$X39/dotdot.tar" > "$OUT/c39_remote_dotdot/run_fuzz.out" 2>&1
rce=$?; je="$OUT/c39_remote_dotdot/run/fuzz.json"
if [ $rca -eq 0 ] && classes_ok "$ja" && jq -e '.verdict == "PASS" and (.workers | length) == 3 and ([.workers[] | select(.remote == true)] | length) == 2
     and .total_executions == ([.workers[].executions] | add) and .total_executions >= 30000
     and (.remote.bundle_sha256 | length) == 64 and .remote.bundle_sha256 == .remote.built_sha256
     and (.remote.worker_env.glibc | length) > 0 and (.remote.worker_env.libstdcxx_sha256 | length) == 64' "$ja" > /dev/null \
   && [ $rcb -eq 1 ] && jq -e '.detail | contains("oracle/implementation mismatch") and contains("worker 2 of 3, remote")' "$jb" > /dev/null \
   && [ $rcc -eq 2 ] && grep -q '^BLOCKED: bundle files differ from MANIFEST.sha256' "$X39/worker-tampered.out" \
   && [ ! -s "$T1/bundle/out/pids" ] \
   && [ $rcd -eq 2 ] && jq -e '.verdict == "BLOCKED" and (.detail | contains("not this build"))' "$jd" > /dev/null \
   && [ ! -e "$OUT/c39_remote_remanifested/run/remote-local/bundle/out/pids" ] \
   && [ "$le" -gt 131072 ] && [ "$l2" = "bundle/../c39-escape" ] \
   && [ $rce -eq 2 ] && jq -e '.verdict == "BLOCKED" and (.detail | contains("has members outside bundle/"))' "$je" > /dev/null \
   && [ ! -e "$OUT/c39_remote_dotdot/run/remote-local" ]; then
  echo "c39_remote_bundle OK 1+2 workers: PASS, $(jq -r .total_executions "$ja") executions, bundle $(jq -r '.remote.bundle_sha256[0:12]' "$ja"), worker glibc $(jq -r .remote.worker_env.glibc "$ja") libstdc++ $(jq -r '.remote.worker_env.glibcxx_max' "$ja"); drift in bundle worker 2: FAIL; changed bundle file: the worker refuses it (BLOCKED, nothing started); a bundle not of this build: the gate refuses it before any worker; a '..' member early in a $le-byte member list: BLOCKED before extraction"
else
  echo "c39_remote_bundle WRONG clean=$rca [$(jq -c '{verdict, detail, total_executions, remote: (.remote | {bundle_sha256, built_sha256})}' "$ja" 2>/dev/null)] one=$rcb [$(jq -r .detail "$jb" 2>/dev/null)] tampered=$rcc [$(head -1 "$X39/worker-tampered.out")] remanifested=$rcd [$(jq -r .detail "$jd" 2>/dev/null)] dotdot=$rce (member list $le bytes, line 2 [$l2]) [$(jq -r '.verdict + ": " + .detail' "$je" 2>/dev/null | cut -c1-200)] extracted: $([ -e "$OUT/c39_remote_dotdot/run/remote-local" ] && echo yes || echo no)"; fails=1
fi

if [ -f "$X39/bundle.tar" ]; then
  "$ROOT/tests/harness_fv_controls/c40_guards.sh" "$X39/bundle.tar" "${OUT:?}/c40" > "$OUT/c40.out" 2>&1 || fails=1
  grep -E '^c40_guards ' "$OUT/c40.out" || { echo "c40_guards WRONG no verdict line (see $OUT/c40.out)"; fails=1; }
  "$ROOT/tests/harness_fv_controls/c66_chain_unreachable.sh" "$X39/bundle.tar" "${OUT:?}/c66" > "$OUT/c66.out" 2>&1 || fails=1
  grep -E '^c66_chain_unreachable ' "$OUT/c66.out"   # run_controls.sh requires the line
  "$ROOT/tests/harness_fv_controls/c67_restart_window.sh" "$X39/bundle.tar" "${OUT:?}/c67" > "$OUT/c67.out" 2>&1 || fails=1
  grep -E '^c67_restart_window ' "$OUT/c67.out"   # run_controls.sh requires the line
  # c137 (b), (c): a bundle whose worker processes start slowly (variants/c137_slow_start)
  campaign c137_slow --jobs 1 --remote local:1 --runs 1000 --impl-dir "$ROOT/tests/harness_fv_controls/variants/c137_slow_start" \
    --bundle-out "$X39/bundle-slow.tar" > /dev/null
  "$ROOT/tests/harness_fv_controls/c137_worker_stop.sh" "$X39/bundle.tar" "$X39/bundle-slow.tar" "${OUT:?}/c137" > "$OUT/c137.out" 2>&1 || fails=1
  grep -E '^c137_worker_stop ' "$OUT/c137.out"   # run_controls.sh requires the line
else
  echo "c40_guards WRONG no bundle from c39"; fails=1
fi
if [ -f "$X39/bundle.tar" ]; then
  "$ROOT/tests/harness_fv_controls/multihost_controls.sh" "${OUT:?}/multihost" "$X39/bundle.tar" > "$OUT/multihost.out" 2>&1 || fails=1
  grep -E '^(c4[3-7]|c141|c58|c60|c61)_' "$OUT/multihost.out"   # run_controls.sh requires each id
fi
D42="${OUT:?}/c42"; rm -rf "${D42:?}"; mkdir -p "$D42"; bad42=""
for arg in "--trace" "-DEXTRA=a b" "-DCMAKE_CXX_FLAGS=-O0"; do
  k42=$((${k42:-0} + 1)); Z="$D42/bad$k42"; mkdir -p "$Z"   # its own counter: c32 leaves k = "len_control"
  "$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$CPP" --target diff_transfer --no-merge \
    --runs 1000 --cmake-arg "$arg" --out "$Z/run" > "$Z/out" 2>&1; zrc=$?
  if [ $zrc -ne 3 ] || ! jq -e '.verdict == "ERROR" and (.detail | startswith("cmake args refused"))' "$Z/run/fuzz.json" > /dev/null \
     || [ -d "$Z/run/build" ]; then bad42+="[$arg](exit=$zrc) "; fi
done
cp -r "$CPP/corpus" "$D42/corpus"
FV_CMAKE_ARGS="-DFV_CONTROL_UNUSED_SITE=1" "$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$CPP" \
  --target diff_transfer --no-merge --runs 2000 --corpus "$D42/corpus" --out "$D42/ok" > "$D42/ok.out" 2>&1; rc42=$?
# FV_ names are harness-owned: the site default above must be refused too; then a valid pair must pass.
env "${UENV[@]}" FV_CMAKE_ARGS="-DSITE_DEPS_DIR=$ROOT/fixtures/conservation_cpp/impl" "$ROOT/fuzz/run_fuzz.sh" --lean-project "$UFIX" --lock "$ULOCK" \
  --cmake-dir "$CPP" --target diff_transfer --no-merge --runs 2000 --corpus "$D42/corpus" --cmake-arg "-DEXTRA_DEFINITION=1" \
  --out "$D42/ok2" > "$D42/ok2.out" 2>&1; rc42b=$?
want=$( (cd "$ROOT/fixtures/conservation_cpp/impl" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum) | sha256sum | cut -d' ' -f1)
if [ -z "$bad42" ] && [ $rc42 -eq 3 ] && jq -e '.detail | contains("harness-owned name FV_CONTROL_UNUSED_SITE")' "$D42/ok/fuzz.json" > /dev/null \
   && [ $rc42b -eq 0 ] && jq -e --arg w "$want" '.verdict == "PASS" and (.cmake_args | length) == 2
     and .cmake_args[0].source == "site" and .cmake_args[0].paths[0].kind == "dir_manifest" and .cmake_args[0].paths[0].sha256 == $w
     and .cmake_args[1] == {arg: "-DEXTRA_DEFINITION=1", source: "cli", paths: []}' "$D42/ok2/fuzz.json" > /dev/null \
   && grep -q 'EXTRA_DEFINITION' "$D42/ok2/build/CMakeCache.txt" 2>/dev/null; then
  echo "c42_cmake_args OK non -D, whitespace and CMAKE_CXX_FLAGS: ERROR before build; FV_ site name refused; site dir + cli -D: PASS, recorded (dir manifest ${want:0:12}), reached CMakeCache"
else
  echo "c42_cmake_args WRONG refused-bad=[${bad42:-ok}] fv-name exit=$rc42 [$(jq -r .detail "$D42/ok/fuzz.json" 2>/dev/null)] valid exit=$rc42b $(jq -c '{verdict, detail, cmake_args}' "$D42/ok2/fuzz.json" 2>/dev/null)"; fails=1
fi
"$ROOT/tests/harness_fv_controls/c48_record_failure.sh" "$ROOT/fuzz/run_fuzz.sh" "${OUT:?}/c48" > "$OUT/c48.out" 2>&1 || fails=1
grep -E '^c48_record_failure ' "$OUT/c48.out" || { echo "c48_record_failure WRONG no verdict line (see $OUT/c48.out)"; fails=1; }
"$ROOT/tests/harness_fv_controls/c50_bytes_abi.sh" "${OUT:?}/c50" > "$OUT/c50.out" 2>&1 || fails=1
grep -E '^c50_bytes_abi ' "$OUT/c50.out" || { echo "c50_bytes_abi WRONG no verdict line (see $OUT/c50.out)"; fails=1; }

merged() { # merged ID IMPL_DIR  — a campaign WITH the corpus merge, into this control's own corpus copy
  local id="$1" impl="$2"
  rm -rf "$OUT/$id"; mkdir -p "$OUT/$id"
  cp -r "$CPP/corpus" "$OUT/$id/corpus"
  "$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$CPP" --target diff_transfer \
    --corpus "$OUT/$id/corpus" --impl-dir "$impl" --runs 20000 --out "$OUT/$id/run" > "$OUT/$id/run_fuzz.out" 2>&1
}
merged c53_merge_failure "$ROOT/tests/harness_fv_controls/variants/c53_merge_only"
rc=$?; j="$OUT/c53_merge_failure/run/fuzz.json"
cl=$(grep -c 'diff-oracle: MISMATCH' "$OUT/c53_merge_failure/run/campaign.log" 2>/dev/null)
nart=$(ls "$OUT/c53_merge_failure/run/artifacts/" 2>/dev/null | grep -vc '^slow-unit-')
# a reproducer joins the corpus under a content name (<prefix>-<sha1>): kept iff a corpus file holds the same bytes
kept=0; for f in "$OUT/c53_merge_failure/run/artifacts/"*; do
  [ -f "$f" ] || continue; h=$(sha1sum < "$f" | cut -c1-40)
  for g in "$OUT/c53_merge_failure/corpus/"*"$h"; do [ -f "$g" ] && cmp -s "$f" "$g" && kept=1; done
done
if [ $rc -eq 1 ] && [ "$(jq -r .verdict "$j")" = FAIL ] && grep -q 'during the corpus merge: oracle/implementation mismatch' <<< "$(jq -r .detail "$j")" \
   && [ -n "$(jq -r '.mismatch // empty' "$j")" ] && [ "${cl:-0}" -eq 0 ] && [ "$nart" -ge 1 ] && [ $kept -eq 1 ]; then
  echo "c53_merge_failure OK FAIL during the merge (campaign clean, $(grep -c '^MERGE-OUTER: attempt' "$OUT/c53_merge_failure/run/merge.log") merge attempts), mismatch recorded, reproducer kept: $(jq -r .detail "$j" | cut -c1-110)"
else
  echo "c53_merge_failure WRONG exit=$rc campaign_mismatches=${cl:-?} artifacts=$nart kept=$kept $(jq -c '{verdict,detail,mismatch}' "$j" 2>/dev/null | cut -c1-300)"; fails=1
fi
merged c54_merge_inner_exit "$ROOT/tests/harness_fv_controls/variants/c54_merge_exit"
rc=$?; j="$OUT/c54_merge_inner_exit/run/fuzz.json"
if [ $rc -eq 3 ] && [ "$(jq -r .verdict "$j")" = ERROR ] && grep -q 'inner merge process failed without a finding' <<< "$(jq -r .detail "$j")"; then
  echo "c54_merge_inner_exit OK ERROR: $(jq -r .detail "$j" | cut -c1-120)"
else
  echo "c54_merge_inner_exit WRONG exit=$rc $(jq -c '{verdict,detail}' "$j" 2>/dev/null | cut -c1-300)"; fails=1
fi
merged c59_merge_inner_start "$ROOT/tests/harness_fv_controls/variants/c59_merge_start"
rc=$?; j="$OUT/c59_merge_inner_start/run/fuzz.json"
if [ $rc -eq 3 ] && [ "$(jq -r .verdict "$j")" = ERROR ] && grep -q 'corpus merge did not complete in one attempt' <<< "$(jq -r .detail "$j")"; then
  echo "c59_merge_inner_start OK ERROR: $(jq -r .detail "$j" | cut -c1-120)"
else
  echo "c59_merge_inner_start WRONG exit=$rc $(jq -c '{verdict,detail}' "$j" 2>/dev/null | cut -c1-300)"; fails=1
fi

campaign c62_slow_units_jobs --jobs 2 --runs 4000 --impl-dir "$ROOT/tests/harness_fv_controls/variants/c62_slow_first"
rc=$?; j="$OUT/c62_slow_units_jobs/run/fuzz.json"
if [ $rc -eq 0 ] && classes_ok "$j" && jq -e '.verdict == "PASS" and (.slow_units | length) >= 1 and any(.slow_units[]; test("^w[0-9]+-slow-unit-")) and all(.slow_units[]; test("^(w[0-9]+|retain)-slow-unit-"))' "$j" > /dev/null; then
  echo "c62_slow_units_jobs OK --jobs 2, a slow but correct first input per worker: PASS, slow units recorded: $(jq -r '.slow_units | join(" ") | .[0:120]' "$j")"
else
  echo "c62_slow_units_jobs WRONG exit=$rc $(jq -c '{verdict, detail, slow_units}' "$j" 2>/dev/null | cut -c1-300)"; fails=1
fi
D63="$OUT/c63"; rm -rf "${D63:?}"; mkdir -p "$D63"; cp -r "$CPP/corpus" "$D63/corpus-a"; cp -r "$CPP/corpus" "$D63/corpus-b"
"$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$CPP" --target diff_transfer --corpus "$D63/corpus-a" \
  --no-merge --runs 300000 --out "$D63/run" > "$D63/a.out" 2>&1 & pa=$!
for i in $(seq 1 240); do [ -e "$D63/run/build" ] && break; sleep 0.5; done
"$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$CPP" --target diff_transfer --corpus "$D63/corpus-b" \
  --no-merge --runs 1000 --out "$D63/run" > "$D63/b.out" 2>&1; rb=$?
alive=$(kill -0 $pa 2>/dev/null && echo yes || echo no); wait $pa; ra=$?
if [ "$alive" = yes ] && [ $rb -eq 3 ] && grep -q 'another run holds' "$D63/b.out" && [ $ra -eq 0 ] \
   && classes_ok "$D63/run/fuzz.json" && jq -e '.verdict == "PASS" and (.runs == "300000")' "$D63/run/fuzz.json" > /dev/null; then
  echo "c63_out_lock OK a second run on a busy --out: refused (exit 3, $(grep -m1 -o 'another run holds[^:]*' "$D63/b.out")); the first run: PASS, its record intact"
else
  echo "c63_out_lock WRONG second exit=$rb [$(tail -1 "$D63/b.out" | cut -c1-100)] overlap=$alive first exit=$ra $(jq -c '{verdict, runs}' "$D63/run/fuzz.json" 2>/dev/null)"; fails=1
fi

# Control 89: an input on which the retention generation itself stops is compared by the verdict binary. The
# binding traps on one pair of edge values (amount and fee rate both 10000, in both builds); the campaign's single
# execution and the fixture corpus do not reach it, the retention generation does and stops there: the verdict binary must replay that input, so
# the run FAILs with it kept, not PASS with only a classifier error.
V89="$OUT/c89_fuzzdir"; rm -rf "$V89"; mkdir -p "$V89"; cp -r "$CPP"/. "$V89"/
# (With clang 18's AddressSanitizer libFuzzer dies inside its own crash handler on this stop, before it writes its
# artifact: the input is then the one the classify build recorded as current, retain-artifact-current-*.)
sed -i 's|  return Op{fvfuzz::pick_u64(in), fvfuzz::pick_u64(in)};|  Op o{fvfuzz::pick_u64(in), fvfuzz::pick_u64(in)}; if (o.amt == 10000 \&\& o.bps == 10000) __builtin_trap();  // c89\n  return o;|' "$V89/binding.hpp"
sed -i 's/^retain_runs = .*/retain_runs = 200000/' "$V89/fv.toml"
grep -q '// c89' "$V89/binding.hpp" || echo "c89 setup: generator line not found" >&2
UNPIN=1 CMAKE_DIR="$V89" campaign c89_retain_artifact --runs 1 --impl-dir "$ROOT/fixtures/conservation_cpp/impl"
rc=$?; j="$OUT/c89_retain_artifact/run/fuzz.json"
ga=$(jq -r '.classes.retention.generation_artifacts // [] | join(" ")' "$j" 2>/dev/null)
if [ $rc -eq 1 ] && jq -e '(.detail | contains("retention replay")) and ((.classes.retention.generation_artifacts // []) | length) >= 1' "$j" > /dev/null \
   && grep -q '^retain-' <<< "$(ls "$OUT/c89_retain_artifact/run/artifacts/" 2>/dev/null)" && ! grep -q 'deadly signal' "$OUT/c89_retain_artifact/run/replay.log"; then
  # (the detail "retention replay ..." is only reached once the corpus replay and the campaign passed)
  echo "c89_retain_artifact OK the generation stopped on [$ga]; the verdict binary replayed it: FAIL ($(jq -r '.detail | .[0:110]' "$j")), reproducer kept"
else
  echo "c89_retain_artifact WRONG exit=$rc $(jq -c '{verdict, detail, ret: (.classes.retention | {error, generation_artifacts}), err: .classes.error}' "$j" 2>/dev/null | cut -c1-400)"; fails=1
fi

# Control 112: the retention replay set is built from the run's own files whatever the path: (a) c89's trap with
# an --out holding a space: the input the generation stopped on is still replayed, FAIL; (b) a reused --out: a
# first run there stops on the trap; a second run there (the same fuzz directory, the trap switched off by its
# environment variable) must neither list nor replay the first run's stop: PASS, no generation artifact, every
# retained input replayed and nothing else.
r112=""; D112="$OUT/c112 out"; rm -rf "$D112"; mkdir -p "$D112"
c112() { # c112 FUZZDIR RUNDIR CORPUS   (c89's binding: the unpinned spec)
  env "${UENV[@]}" "$ROOT/fuzz/run_fuzz.sh" --lean-project "$UFIX" --lock "$ULOCK" --cmake-dir "$1" --target diff_transfer --corpus "$3" \
    --no-merge --out "$2" --runs 1 --impl-dir "$ROOT/fixtures/conservation_cpp/impl" > "$2.out" 2>&1; }
V112="$OUT/c112_fuzzdir"; rm -rf "$V112"; mkdir -p "$V112"; cp -r "$V89"/. "$V112"/   # c89's trap, only while FV_C112_TRAP is set
sed -i 's|if (o.amt == 10000 \&\& o.bps == 10000) __builtin_trap();  // c89|if (o.amt == 10000 \&\& o.bps == 10000 \&\& std::getenv("FV_C112_TRAP")) __builtin_trap();  // c112|' "$V112/binding.hpp"
sed -i '1i #include <cstdlib>' "$V112/binding.hpp"
grep -q '// c112' "$V112/binding.hpp" || echo "c112 setup: trap line not found" >&2
cp -r "$CPP/corpus" "$D112/corpus a"; FV_C112_TRAP=1 c112 "$V112" "$D112/a run" "$D112/corpus a"; ra=$?; ja="$D112/a run/fuzz.json"
[ $ra -eq 1 ] && jq -e '(.detail | contains("retention replay")) and (.classes.retention.generation_artifacts | length) >= 1' "$ja" > /dev/null \
  || r112+="(a) exit=$ra [$(jq -r .detail "$ja" 2>/dev/null | cut -c1-100)] ga=$(jq -c .classes.retention.generation_artifacts "$ja" 2>/dev/null); "
B112="$OUT/c112b"; rm -rf "$B112"; mkdir -p "$B112"; cp -r "$CPP/corpus" "$B112/corpus1"; cp -r "$CPP/corpus" "$B112/corpus2"
FV_C112_TRAP=1 c112 "$V112" "$B112/run" "$B112/corpus1"; rb1=$?
c112 "$V112" "$B112/run" "$B112/corpus2"; rb2=$?; jb="$B112/run/fuzz.json"
[ $rb1 -eq 1 ] && [ $rb2 -eq 0 ] && jq -e '.verdict == "PASS" and (.classes.retention.generation_artifacts | length) == 0
     and .classes.retention.replayed == (.classes.retention.retained | length)' "$jb" > /dev/null \
  || r112+="(b) first exit=$rb1, second exit=$rb2 $(jq -c '{verdict, detail, ga: .classes.retention.generation_artifacts, n: (.classes.retention.retained | length), replayed: .classes.retention.replayed}' "$jb" 2>/dev/null | cut -c1-200); "
if [ -z "$r112" ]; then
  echo "c112_retain_paths OK (a) --out with a space: the generation's stop replayed, FAIL ($(jq -r '.detail | .[0:70]' "$ja")); (b) a reused --out: the earlier run's stop neither listed nor replayed, PASS, $(jq -r '.classes.retention.replayed' "$jb") retained inputs replayed"
else
  echo "c112_retain_paths WRONG $r112"; fails=1
fi

# Control 116: a retention generation that stops on an input it could not leave behind fails closed, whatever the
# stop. With the generation's artifact directory unwritable and the classify build's recording off (a test hook, as
# on a host where libFuzzer dies inside its own crash handler): (a) c89's trap, (b) an AddressSanitizer report (a heap
# overflow on the same edge values), (c) a LeakSanitizer report (a leak on them), (d) an UndefinedBehaviorSanitizer
# report (a signed overflow), (e) the fuzz target calling exit(): each ERROR "not captured", never PASS; the hook is
# recorded.
r116=""
for k in trap asan leak ubsan exit; do
  V116="$OUT/c116_$k"; rm -rf "$V116"; mkdir -p "$V116"; cp -r "$CPP"/. "$V116"/; sed -i 's/^retain_runs = .*/retain_runs = 200000/' "$V116/fv.toml"
  case $k in
    trap) act='__builtin_trap();' ;;
    asan) act='{ volatile char* b = new char[4]; b[o.amt % 7 + 4] = 1; delete[] b; }' ;;
    leak) act='{ volatile char* b = new char[64]; b[0] = 1; }' ;;
    ubsan) act='{ volatile int x = 2147483647; x = x + 1; }' ;;
    exit) act='::exit(0);' ;;
  esac
  [ $k = exit ] && sed -i '1i #include <cstdlib>  // c116 (e)' "$V116/binding.hpp"
  sed -i "s|  return Op{fvfuzz::pick_u64(in), fvfuzz::pick_u64(in)};|  Op o{fvfuzz::pick_u64(in), fvfuzz::pick_u64(in)}; if (o.amt == 10000 \&\& o.bps == 10000) $act  // c116\n  return o;|" "$V116/binding.hpp"
  grep -q '// c116' "$V116/binding.hpp" || r116+="($k) setup: generator line not found; "
  rm -rf "$OUT/c116$k"; mkdir -p "$OUT/c116$k"; cp -r "$CPP/corpus" "$OUT/c116$k/corpus"
  env "${UENV[@]}" FV_TEST_HOOK_RETAIN_NO_ARTIFACT=1 "$ROOT/fuzz/run_fuzz.sh" --lean-project "$UFIX" --lock "$ULOCK" --cmake-dir "$V116" --target diff_transfer \
    --corpus "$OUT/c116$k/corpus" --no-merge --out "$OUT/c116$k/run" --runs 1 --impl-dir "$ROOT/fixtures/conservation_cpp/impl" > "$OUT/c116$k/run_fuzz.out" 2>&1; rc=$?
  j="$OUT/c116$k/run/fuzz.json"
  { [ $rc -eq 3 ] && jq -e '(.detail | contains("stopped on an input that was not captured")) and .test_hooks == ['"$UHOOK"', "FV_TEST_HOOK_RETAIN_NO_ARTIFACT"]' "$j" > /dev/null; } \
    || r116+="($k) exit=$rc $(jq -c '{verdict, detail, test_hooks}' "$j" 2>/dev/null | cut -c1-200); "
done
if [ -z "$r116" ]; then
  echo "c116_retain_uncaptured OK a generation stop with nothing captured is ERROR for (a) a trap, (b) an AddressSanitizer report, (c) a LeakSanitizer report, (d) an UndefinedBehaviorSanitizer report, (e) the target calling exit() ($(jq -r '.detail | .[0:90]' "$OUT/c116exit/run/fuzz.json")); hook recorded"
else
  echo "c116_retain_uncaptured WRONG $r116"; fails=1
fi

# Control 120: the source record (scripts/source_digests.py) has no name-based holes and is checked again before the
# verdict. Variants (a), (d), (e) build; (b), (c) stop before any build.
r120=""; V120="$OUT/c120"; rm -rf "$V120"; mkdir -p "$V120"
mk120() { # mk120 KEY: V120/KEY/{impl, fuzz (with its corpus, the default place)}
  mkdir -p "$V120/$1"; cp -r "$ROOT/fixtures/conservation_cpp/impl" "$V120/$1/impl"; mkdir -p "$V120/$1/fuzz"; cp -r "$CPP"/. "$V120/$1/fuzz/"; }
rf120() { # rf120 KEY [ENV...] -> rc; fuzz.json at V120/KEY/run   (UNPIN=1: the unpinned spec)
  local k="$1" sp=(--lean-project "$FIX" --lock "$LOCK") ue=(); shift
  [ -z "${UNPIN:-}" ] || { sp=(--lean-project "$UFIX" --lock "$ULOCK"); ue=("${UENV[@]}"); }
  env "${ue[@]}" "$@" "$ROOT/fuzz/run_fuzz.sh" "${sp[@]}" --cmake-dir "$V120/$k/fuzz" --target diff_transfer \
    --corpus "$V120/$k/fuzz/corpus" --no-merge --out "$V120/$k/run" --runs 1 --impl-dir "$V120/$k/impl" > "$V120/$k/run_fuzz.out" 2>&1; }
mk120 a; mkdir -p "$V120/a/impl/build" "$V120/a/fuzz/target"; echo '// c120' > "$V120/a/impl/build/x.cpp"
printf 'c120' > "$V120/a/impl/cached.pyc"; echo c120 > "$V120/a/impl/build/build"; echo '// c120' > "$V120/a/fuzz/target/mod.rs"
FV_NO_CLASSIFY=1 UNPIN=1 rf120 a; ra=$?; j="$V120/a/run/fuzz.json"
{ [ $ra -eq 0 ] && jq -e '.source_digests | (.impl | has("build/x.cpp") and has("cached.pyc") and has("build/build"))
     and (.binding | has("target/mod.rs")) and .refused == [] and ([.binding | keys[] | select(startswith("corpus/"))] == ["corpus/seed-saturation-ff", "corpus/seed-zero"])
     and .excluded == [$c]' --arg c "$(realpath "$V120/a/fuzz/corpus")" "$j" > /dev/null; } \
  || r120+="(a) exit=$ra $(jq -c '{verdict, detail, impl: (.source_digests.impl | keys?)}' "$j" 2>/dev/null | cut -c1-200); "
mk120 b; ln -s ledger.hpp "$V120/b/impl/alias.hpp"; rf120 b; rb=$?
{ [ $rb -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | contains("not regular files")) and (.detail | contains("alias.hpp: a symbolic link"))' "$V120/b/run/fuzz.json" > /dev/null \
  && [ ! -e "$V120/b/run/build" ]; } || r120+="(b) exit=$rb $(jq -c '{verdict, detail}' "$V120/b/run/fuzz.json" 2>/dev/null | cut -c1-160); "
mk120 c; rm -rf "$V120/c/impl"; rf120 c; rc120=$?
{ [ $rc120 -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | contains("does not exist"))' "$V120/c/run/fuzz.json" > /dev/null; } \
  || r120+="(c) exit=$rc120 $(jq -c '{verdict, detail}' "$V120/c/run/fuzz.json" 2>/dev/null | cut -c1-160); "
for k in d e; do
  mk120 $k; extra=(); [ $k = e ] && extra=(SRC_CHECKED=1)
  FV_NO_CLASSIFY=1 rf120 $k FV_TEST_HOOK_SRC_EDIT=ledger.hpp "${extra[@]}"; rk=$?
  { [ $rk -eq 3 ] && jq -e '.verdict == "ERROR" and (.detail | contains("changed during the campaign")) and .test_hooks == ["FV_TEST_HOOK_SRC_EDIT"]' \
      "$V120/$k/run/fuzz.json" > /dev/null; } || r120+="($k) exit=$rk $(jq -c '{verdict, detail, test_hooks}' "$V120/$k/run/fuzz.json" 2>/dev/null | cut -c1-160); "
done
# (f) The oracle copy is checked against the lock it was checked with: a writer between the lock check and the copy
# (FV_TEST_HOOK_ORACLE_EDIT on a copy of the fixture project) is BLOCKED before any build, and the hook is recorded.
mk120 f; cp -r "$FIX" "$V120/f/proj"; rm -rf "$V120/f/proj/.lake"
env FV_TEST_HOOK_ORACLE_EDIT=spec/challenge/Challenge.lean "$ROOT/fuzz/run_fuzz.sh" --lean-project "$V120/f/proj" --lock "$LOCK" \
  --cmake-dir "$V120/f/fuzz" --target diff_transfer --corpus "$V120/f/fuzz/corpus" --no-merge --out "$V120/f/run" --runs 1 \
  --impl-dir "$V120/f/impl" > "$V120/f/run_fuzz.out" 2>&1; rf=$?
{ [ $rf -eq 2 ] && jq -e '.verdict == "BLOCKED" and (.detail | contains("the oracle copy differs from the lock"))
     and (.test_hooks | index("FV_TEST_HOOK_ORACLE_EDIT"))' "$V120/f/run/fuzz.json" > /dev/null && [ ! -d "$V120/f/run/build" ]; } \
  || r120+="(f) exit=$rf $(jq -c '{verdict, detail: (.detail | .[0:100]), test_hooks}' "$V120/f/run/fuzz.json" 2>/dev/null); "
if [ -z "$r120" ]; then
  echo "c120_source_record OK (f) a writer between the lock check and the oracle copy: BLOCKED before any build; (a) sources under build/ and target/, a .pyc and a file named build recorded, the corpus left out; (b) a link: ERROR before the build; (c) no implementation directory: ERROR; (d) a writer after the build: ERROR at the re-check, hook recorded; (e) the same with SRC_CHECKED=1 inherited: ERROR"
else
  echo "c120_source_record WRONG $r120"; fails=1
fi

# Control 123: the caller's environment reaches neither the build nor the verdict (run_fuzz.sh runs itself again with
# an allowlisted environment), and every build uses the one physical implementation directory the record names.
r123=""; V123="$OUT/c123"; rm -rf "$V123"; mkdir -p "$V123/bin"
printf '#!/bin/sh\n: > %q\nexec %q "$@"\n' "$V123/shim-used" "$(command -v clang++)" > "$V123/bin/clang++"; chmod +x "$V123/bin/clang++"
rf123() { # rf123 KEY CMAKE_DIR [--impl-dir DIR] [ENV...] -- RUN_FUZZ_ARGS...
  local k="$1" cm="$2" ia=() envs=(); shift 2
  [ "${1:-}" = --impl-dir ] && { ia=(--impl-dir "$2"); shift 2; }
  while [ $# -gt 0 ] && [ "$1" != -- ]; do envs+=("$1"); shift; done; shift
  local sp=(--lean-project "$FIX" --lock "$LOCK"); [ -z "${UNPIN:-}" ] || { sp=(--lean-project "$UFIX" --lock "$ULOCK"); envs=("${UENV[@]}" "${envs[@]}"); }
  mkdir -p "$V123/$k"; cp -r "$CPP/corpus" "$V123/$k/corpus"
  env "${envs[@]}" "$ROOT/fuzz/run_fuzz.sh" "${sp[@]}" --cmake-dir "$cm" --target diff_transfer \
    --corpus "$V123/$k/corpus" --no-merge --out "$V123/$k/run" "${ia[@]}" "$@" > "$V123/$k/out" 2>&1; }
fv_c123_fn() { :; }; export -f fv_c123_fn
rf123 a "$CPP" --impl-dir "$ROOT/tests/harness_fv_controls/variants/c7_leak" \
  ASAN_OPTIONS=detect_leaks=0:halt_on_error=0 PATH="$V123/bin:$PATH" -- --time 10; ra=$?
export -n -f fv_c123_fn
ja="$V123/a/run/fuzz.json"
la="$V123/a/run/campaign.log"; [ -s "$la" ] || la="$V123/a/run/replay.log"
{ [ $ra -eq 1 ] && grep -q 'ERROR: LeakSanitizer: detected memory leaks' "$la" \
  && jq -e '.env.path == "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" and (.env.tools.clang | length) > 0 and (.env.tools.lean | length) > 0' "$ja" > /dev/null \
  && [ ! -e "$V123/shim-used" ]; } \
  || r123+="(a) exit=$ra shim=$([ -e "$V123/shim-used" ] && echo ran || echo unused) $(jq -c '{verdict, detail: (.detail | .[0:80]), path: .env.path}' "$ja" 2>/dev/null); "
ln -s "$ROOT/fixtures/conservation_cpp/impl" "$V123/impl-link"
rf123 b "$CPP" --impl-dir "$V123/impl-link" FV_NO_CLASSIFY=1 -- --runs 1; rb=$?
mkdir -p "$V123/c"; cp -r "$CPP" "$V123/c/fuzz"; cp -r "$ROOT/fixtures/conservation_cpp/impl" "$V123/c/impl"
rf123 c "$V123/c/fuzz" FV_NO_CLASSIFY=1 -- --runs 1; rc123=$?
for k in b c; do
  j="$V123/$k/run/fuzz.json"; built=$(sed -n 's/^IMPL_DIR:[A-Z]*=//p' "$V123/$k/run/build/CMakeCache.txt" 2>/dev/null)
  rec=$(jq -r .source_digests.impl_dir "$j" 2>/dev/null)
  { [ "$(jq -r .verdict "$j" 2>/dev/null)" = PASS ] && [ -n "$built" ] && [ "$built" = "$rec" ] && [ "$rec" = "$(realpath "$rec")" ] \
    && [ "$(jq -r .impl_dir "$j")" = "$rec" ]; } || r123+="($k) verdict=$(jq -r .verdict "$j" 2>/dev/null) built=$built record=$rec; "
done
mkdir -p "$V123/d"; cp -r "$CPP" "$V123/d/fuzz"; mkdir -p "$V123/d/fuzz/extra"
(cd "$V123/d/fuzz/extra" && for i in $(seq 1 3000); do echo "$i" > "f$i.txt"; done)
UNPIN=1 rf123 d "$V123/d/fuzz" --impl-dir "$ROOT/fixtures/conservation_cpp/impl" FV_NO_CLASSIFY=1 -- --runs 1; rd=$?
jd="$V123/d/run/fuzz.json"
{ [ $rd -eq 0 ] && jq -e '(.source_digests.binding | length) > 3000' "$jd" > /dev/null; } \
  || r123+="(d) exit=$rd $(jq -c '{verdict, detail: (.detail | .[0:100])}' "$jd" 2>/dev/null); "
if [ -z "$r123" ]; then
  echo "c123_clean_env OK (a) ASAN_OPTIONS=detect_leaks=0, a clang++ shim on PATH and an exported function: still FAIL as LEAK, the shim never ran, the clean PATH and the tools recorded; (b) --impl-dir through a link and (c) no --impl-dir: CMake built the physical directory the record names; (d) 3000 binding files recorded, PASS"
else
  echo "c123_clean_env WRONG $r123"; fails=1
fi

# Control 124: the environment guard cannot be fooled into skipping its clean re-exec (run_fuzz.sh is #!/bin/bash -p,
# its checks use /usr/bin/env, the re-exec runs /bin/bash -p).
r124=""; V124="$OUT/c124"; rm -rf "$V124"; mkdir -p "$V124/bin" "$V124/run-corpus"; cp -r "$CPP/corpus/." "$V124/run-corpus/"
printf '#!/bin/sh\n: > %q\nexec /usr/bin/env "$@"\n' "$V124/env-shim-ran" > "$V124/bin/env"
printf '#!/bin/sh\n: > %q\nexec /bin/bash "$@"\n' "$V124/bash-shim-ran" > "$V124/bin/bash"; chmod +x "$V124/bin/env" "$V124/bin/bash"
printf ': > %q\n' "$V124/bash-env-ran" > "$V124/bash_env"
(
  env() { : > "$V124_FN_MARK"; }; export -f env; export V124_FN_MARK="$V124/env-function-ran"
  export BASH_ENV="$V124/bash_env" PATH="$V124/bin:$PATH" LC_ALL=C.UTF-8 CC=/nonexistent/cc CXX=/nonexistent/c++ \
    ASAN_OPTIONS=detect_leaks=0:halt_on_error=0 FV_PY=/nonexistent/python FV_NO_CLASSIFY=1
  "$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$CPP" --target diff_transfer \
    --corpus "$V124/run-corpus" --no-merge --out "$V124/run" --runs 1 --impl-dir "$ROOT/fixtures/conservation_cpp/impl" \
    > "$V124/out" 2>&1
); r=$?; j="$V124/run/fuzz.json"
ran=$(cd "$V124" && ls env-shim-ran bash-shim-ran bash-env-ran env-function-ran 2>/dev/null | tr '\n' ' ')
{ [ $r -eq 0 ] && [ -z "$ran" ] && jq -e '.verdict == "PASS" and .env.path == "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
    and (.env.overrides | index("FV_PY")) and (.env.values | has("V124_FN_MARK") | not)' "$j" > /dev/null; } \
  || r124+="exit=$r ran=[${ran% }] $(jq -c '{verdict, detail: (.detail | .[0:90]), path: .env.path, overrides: .env.overrides}' "$j" 2>/dev/null); "
for k in tmout funcnest; do   # (b), (c)
  mkdir -p "$V124/$k-corpus"; cp -r "$CPP/corpus/." "$V124/$k-corpus/"
  case $k in tmout) kv=TMOUT=0.000001 ;; funcnest) kv=FUNCNEST=1 ;; esac
  env "$kv" LC_ALL=C.UTF-8 CC=/nonexistent/cc CXX=/nonexistent/c++ ASAN_OPTIONS=detect_leaks=0:halt_on_error=0 \
    "$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$CPP" --target diff_transfer \
    --corpus "$V124/$k-corpus" --no-merge --out "$V124/$k" --runs 1 --impl-dir "$ROOT/fixtures/conservation_cpp/impl" \
    > "$V124/$k.out" 2>&1; rk=$?
  { [ $rk -eq 0 ] && jq -e '.verdict == "PASS" and .env.path == "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"' \
      "$V124/$k/fuzz.json" > /dev/null; } \
    || r124+="($k) exit=$rk $(jq -c '{verdict, detail: (.detail | .[0:90]), path: .env.path}' "$V124/$k/fuzz.json" 2>/dev/null) [$(tail -1 "$V124/$k.out" | cut -c1-100)]; "
done
env LC_ALL=C.UTF-8 CC=/nonexistent/cc "$ROOT/fuzz/run_fuzz.sh" --fv-clean-child --lean-project "$FIX" --lock "$LOCK" \
  --cmake-dir "$CPP" --target diff_transfer --no-merge --out "$V124/spoof" --runs 1 > "$V124/spoof.out" 2>&1; rd=$?   # (d)
{ [ $rd -eq 3 ] && grep -q 'not the clean one' "$V124/spoof.out" && [ ! -e "$V124/spoof/fuzz.json" ]; } \
  || r124+="(d) exit=$rd [$(tail -1 "$V124/spoof.out" | cut -c1-120)]; "
mkdir -p "$V124/nl-corpus"; cp -r "$CPP/corpus/." "$V124/nl-corpus/"   # (e)
env FV_SOLC_VERSION="$FV_SOLC_VERSION"$'\n0.0.0' "$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$CPP" --target diff_transfer \
  --corpus "$V124/nl-corpus" --no-merge --out "$V124/nl" --runs 1 --impl-dir "$ROOT/fixtures/conservation_cpp/impl" > "$V124/nl.out" 2>&1; re=$?
{ [ $re -eq 3 ] && grep -q 'an FV_\* value holds a newline (FV_SOLC_VERSION)' "$V124/nl.out" && [ ! -d "$V124/nl/build" ]; } \
  || r124+="(e) exit=$re $(jq -c '{verdict, overrides: .env.overrides, solc_version: .env.values.FV_SOLC_VERSION}' "$V124/nl/fuzz.json" 2>/dev/null) [$(tail -1 "$V124/nl.out" | cut -c1-120)]; "
V124F="$V124/ssh-fuzz"; mkdir -p "$V124F" "$V124/ssh-corpus"; cp -r "$CPP/." "$V124F/"; cp -r "$CPP/corpus/." "$V124/ssh-corpus/"   # (f)
sed -i '1i #include <cstdlib>  // c124 (f)' "$V124F/binding.hpp"
sed -i 's|  return Op{fvfuzz::pick_u64(in), fvfuzz::pick_u64(in)};|  if (std::getenv("SSH_AUTH_SOCK") \|\| std::getenv("RUN_FUZZ_SSH_AUTH_SOCK")) __builtin_trap();  // c124 (f)\n  return Op{fvfuzz::pick_u64(in), fvfuzz::pick_u64(in)};|' "$V124F/binding.hpp"
grep -q 'RUN_FUZZ_SSH_AUTH_SOCK")) __builtin_trap();  // c124 (f)' "$V124F/binding.hpp" || r124+="(f) setup: binding line not found; "
env "${UENV[@]}" SSH_AUTH_SOCK="$V124/agent.sock" "$ROOT/fuzz/run_fuzz.sh" --lean-project "$UFIX" --lock "$ULOCK" --cmake-dir "$V124F" --target diff_transfer \
  --corpus "$V124/ssh-corpus" --no-merge --out "$V124/ssh" --runs 1000 --impl-dir "$ROOT/fixtures/conservation_cpp/impl" > "$V124/ssh.out" 2>&1; rf=$?
{ [ $rf -eq 0 ] && jq -e '.verdict == "PASS" and .env.ssh_agent == true and .env.overrides == ["FV_SIGNER_PINS"] and .test_hooks == ['"$UHOOK"']' "$V124/ssh/fuzz.json" > /dev/null; } \
  || r124+="(f) exit=$rf $(jq -c '{verdict, detail: (.detail | .[0:90]), ssh_agent: .env.ssh_agent, overrides: .env.overrides, test_hooks}' "$V124/ssh/fuzz.json" 2>/dev/null); "
mkdir -p "$V124/g-corpus"; cp -r "$CPP/corpus/." "$V124/g-corpus/"   # (g)
printf '#!/bin/sh\nprintf "%%s" "${SSH_AUTH_SOCK:-unset}" > %q\nexit 1\n' "$V124/g-proxy-saw" > "$V124/g-proxy"; chmod +x "$V124/g-proxy"
env SSH_AUTH_SOCK="$V124/agent.sock" FV_WORKER_SSH_C124="-F /dev/null -o ProxyCommand=$V124/g-proxy c124-worker" \
  FV_WORKER_GLIBC_MAX_C124=99.0 FV_WORKER_GLIBCXX_MAX_C124=99.0 \
  "$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$CPP" --target diff_transfer --corpus "$V124/g-corpus" \
  --no-merge --out "$V124/g" --runs 100 --remote ssh:C124:1 --impl-dir "$ROOT/fixtures/conservation_cpp/impl" > "$V124/g.out" 2>&1; rg=$?
{ [ $rg -eq 3 ] && [ "$(cat "$V124/g-proxy-saw" 2>/dev/null)" = "$V124/agent.sock" ] \
    && jq -e '.env.ssh_agent == true and (.detail | contains("cannot open the ssh connection"))' "$V124/g/fuzz.json" > /dev/null; } \
  || r124+="(g) exit=$rg proxy-saw=[$(cat "$V124/g-proxy-saw" 2>/dev/null)] $(jq -c '{verdict, detail: (.detail | .[0:90]), ssh_agent: .env.ssh_agent}' "$V124/g/fuzz.json" 2>/dev/null); "
mkdir -p "$V124/h-corpus"; cp -r "$CPP/corpus/." "$V124/h-corpus/"   # (h)
env FV_lower=1 'FV_A-B=2' "$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$CPP" --target diff_transfer \
  --corpus "$V124/h-corpus" --no-merge --out "$V124/h" --runs 1 --impl-dir "$ROOT/fixtures/conservation_cpp/impl" > "$V124/h.out" 2>&1; rh=$?
{ [ $rh -eq 3 ] && grep -q 'FV_\* name(s) outside \[A-Z0-9_\]' "$V124/h.out" && [ ! -d "$V124/h/build" ]; } \
  || r124+="(h) exit=$rh $(jq -c '{verdict, values: (.env.values | keys | map(select(test("^FV_(lower|A)")))), overrides: .env.overrides}' "$V124/h/fuzz.json" 2>/dev/null) [$(tail -1 "$V124/h.out" | cut -c1-120)]; "
mkdir -p "$V124/i-corpus"; cp -r "$CPP/corpus/." "$V124/i-corpus/"   # (i)
mapfile -d '' c124i < <(env FV_lower=1 'FV_A-B=2' /usr/bin/python3 -I -B -c 'import sys; sys.path.insert(0, sys.argv[1]); import formal_task as f; sys.stdout.write("\0".join(f.fuzz_env_cmd(sys.argv[2:])) + "\0")' \
  "$ROOT/scripts" "$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$CPP" --target diff_transfer \
  --corpus "$V124/i-corpus" --no-merge --out "$V124/i" --runs 1 --impl-dir "$ROOT/fixtures/conservation_cpp/impl")
"${c124i[@]}" > "$V124/i.out" 2>&1; ri=$?
{ [ ${#c124i[@]} -gt 5 ] && [ $ri -eq 3 ] && grep -q 'FV_\* name(s) outside \[A-Z0-9_\]' "$V124/i.out" && [ ! -d "$V124/i/build" ]; } \
  || r124+="(i) exit=$ri argv=${#c124i[@]} $(jq -c '{verdict, overrides: .env.overrides}' "$V124/i/fuzz.json" 2>/dev/null) [$(tail -1 "$V124/i.out" | cut -c1-120)]; "
if [ -z "$r124" ]; then
  echo "c124_env_guard OK an exported env function, a BASH_ENV file and env/bash shims on PATH never ran; CC and ASAN_OPTIONS did not reach the build (PASS with the system compiler); the clean PATH recorded and the caller's FV_PY an override; (b) TMOUT and (c) FUNCNEST: still re-executed, PASS; (d) --fv-clean-child from a caller: ERROR, not the clean one; (e) an FV_* value with a newline: ERROR before any build; (f) the caller's ssh agent socket reaches no implementation (PASS), recorded, not an override; (g) the ssh worker command still gets it; (h) FV_* names outside [A-Z0-9_]: ERROR before any build, (i) also through formal_task's COUPLE command"
else
  echo "c124_env_guard WRONG $r124"; fails=1
fi

# Control 175: code that exists only in the fuzz build is refused before any build
# (tests/harness_fv_controls/c175_fuzz_only_code.sh).
"$ROOT/tests/harness_fv_controls/c175_fuzz_only_code.sh" "${OUT:?}/c175" > "$OUT/c175.out" 2>&1 || fails=1
grep -E '^c175_fuzz_only_code ' "$OUT/c175.out" || { echo "c175_fuzz_only_code WRONG no verdict line (see $OUT/c175.out)"; fails=1; }
# Control 177: the same with names made by macros (tests/harness_fv_controls/c177_expansion.sh).
"$ROOT/tests/harness_fv_controls/c177_expansion.sh" "${OUT:?}/c177" > "$OUT/c177.out" 2>&1 || fails=1
grep -E '^c177_expansion ' "$OUT/c177.out" || { echo "c177_expansion WRONG no verdict line (see $OUT/c177.out)"; fails=1; }
# Control 180: one C name on both sides (tests/harness_fv_controls/c180_same_name.sh).
"$ROOT/tests/harness_fv_controls/c180_same_name.sh" "${OUT:?}/c180" > "$OUT/c180.out" 2>&1 || fails=1
grep -E '^c180_same_name ' "$OUT/c180.out" || { echo "c180_same_name WRONG no verdict line (see $OUT/c180.out)"; fails=1; }

# Control 183: compiled Python beside the source (tests/harness_fv_controls/c183_python_compiled.sh).
"$ROOT/tests/harness_fv_controls/c183_python_compiled.sh" "${OUT:?}/c183" > "$OUT/c183.out" 2>&1 || fails=1
grep -E '^c183_python_compiled ' "$OUT/c183.out" || { echo "c183_python_compiled WRONG no verdict line (see $OUT/c183.out)"; fails=1; }

# Control 184: compiled files that lie ready in the project (tests/harness_fv_controls/c184_ready_made.sh).
"$ROOT/tests/harness_fv_controls/c184_ready_made.sh" "${OUT:?}/c184" > "$OUT/c184.out" 2>&1 || fails=1
grep -E '^c184_ready_made ' "$OUT/c184.out" || { echo "c184_ready_made WRONG no verdict line (see $OUT/c184.out)"; fails=1; }
# Control 188: the driver compares the values itself where the binding's `same` says "equal" (c188_exact_values.sh).
"$ROOT/tests/harness_fv_controls/c188_exact_values.sh" "${OUT:?}/c188" > "$OUT/c188.out" 2>&1 || fails=1
grep -E '^c188_exact_values ' "$OUT/c188.out" || { echo "c188_exact_values WRONG no verdict line (see $OUT/c188.out)"; fails=1; }
# Control 189: the same for the JVM and JavaScript (c189_exact_values_vm.sh).
"$ROOT/tests/harness_fv_controls/c189_exact_values_vm.sh" "${OUT:?}/c189" > "$OUT/c189.out" 2>&1 || fails=1
grep -E '^c189_exact_values_vm ' "$OUT/c189.out" || { echo "c189_exact_values_vm WRONG no verdict line (see $OUT/c189.out)"; fails=1; }
# Control 190: a process that dies in the driver's own look (c190_stopped_look.sh).
"$ROOT/tests/harness_fv_controls/c190_stopped_look.sh" "${OUT:?}/c190" > "$OUT/c190.out" 2>&1 || fails=1
grep -E '^c190_stopped_look ' "$OUT/c190.out" || { echo "c190_stopped_look WRONG no verdict line (see $OUT/c190.out)"; fails=1; }

# Control 191: the fuzzer sees nothing of the driver's own look (c191_unseen_look.sh).
"$ROOT/tests/harness_fv_controls/c191_unseen_look.sh" "${OUT:?}/c191" > "$OUT/c191.out" 2>&1 || fails=1
grep -E '^c191_unseen_look ' "$OUT/c191.out" || { echo "c191_unseen_look WRONG no verdict line (see $OUT/c191.out)"; fails=1; }

# Control 90: a retention pass that did not run in full is never silent. (a) The time guard stops the generation
# (FV_RETAIN_GUARD_S=1, budget 200000): classes.error names it. (b) FV_NO_CLASSIFY=1: the record says that
# neither classification nor retention ran.
V90="$OUT/c90_fuzzdir"; rm -rf "$V90"; mkdir -p "$V90"; cp -r "$CPP"/. "$V90"/; sed -i 's/^retain_runs = .*/retain_runs = 200000/' "$V90/fv.toml"
FV_RETAIN_GUARD_S=1 UNPIN=1 CMAKE_DIR="$V90" campaign c90a_retain_guard --runs 1000 --impl-dir "$ROOT/fixtures/conservation_cpp/impl"; ra=$?; ja="$OUT/c90a_retain_guard/run/fuzz.json"
FV_NO_CLASSIFY=1 campaign c90b_no_classify --runs 1000; rb=$?; jb="$OUT/c90b_no_classify/run/fuzz.json"
if [ $ra -eq 0 ] && jq -e '.verdict == "PASS" and (.classes.error // "" | contains("retention: the generation stopped after")) and .classes.retention.complete == false' "$ja" > /dev/null \
   && [ $rb -eq 0 ] && jq -e '.verdict == "PASS" and (.classes.skipped // "" | contains("FV_NO_CLASSIFY=1")) and .classes.retention.skipped == "FV_NO_CLASSIFY=1"' "$jb" > /dev/null; then
  echo "c90_retention_recorded OK (a) time guard: PASS, classes.error [$(jq -r '.classes.error | .[0:90]' "$ja")]; (b) FV_NO_CLASSIFY=1: PASS, recorded [$(jq -r '.classes.skipped | .[0:70]' "$jb")]"
else
  echo "c90_retention_recorded WRONG (a) exit=$ra $(jq -c '{verdict, err: .classes.error, ret: .classes.retention.error}' "$ja" 2>/dev/null | cut -c1-200); (b) exit=$rb $(jq -c '{verdict, classes}' "$jb" 2>/dev/null | cut -c1-200)"; fails=1
fi

# Control 113: a test hook set in config/hosts.env without export acts in run_fuzz.sh all the same, so it is
# recorded too: a harness copy whose hosts.env sets FV_TEST_HOOK_C113 (a name no code reads) without export:
# fuzz.json test_hooks names it.
H113="$OUT/c113-harness"; rm -rf "$H113"; mkdir -p "$H113"; s113=""
bash "$ROOT/tests/harness_fv_controls/lib_copy.sh" "$H113" --exclude=./tests/harness_fv_controls/logs || s113+="the harness copy failed; "
# The copy's hosts.env is this control's own file; an installed hosts.env may be read-only (0444), and tar keeps
# that mode. A copy, chmod or append that fails is a setup failure (ERROR), never a verdict on the hook.
[ -z "$s113" ] && [ -e "$H113/config/hosts.env" ] && { chmod u+w "$H113/config/hosts.env" || s113+="chmod u+w on the copy's hosts.env failed; "; }
[ -z "$s113" ] && { printf '\nFV_TEST_HOOK_C113=1\n' >> "$H113/config/hosts.env" || s113+="the append to the copy's hosts.env failed; "; }
[ -z "$s113" ] && { grep -qx 'FV_TEST_HOOK_C113=1' "$H113/config/hosts.env" || s113+="the copy's hosts.env does not hold the hook line; "; }
rm -rf "$OUT/c113"; mkdir -p "$OUT/c113"; cp -r "$CPP/corpus" "$OUT/c113/corpus" || s113+="the corpus copy failed; "
rc=-1; j="$OUT/c113/run/fuzz.json"
[ -z "$s113" ] && { env -u FV_TEST_HOOK_C113 "$H113/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$CPP" --target diff_transfer \
  --corpus "$OUT/c113/corpus" --no-merge --out "$OUT/c113/run" --runs 200 > "$OUT/c113/run_fuzz.out" 2>&1; rc=$?; }
if [ -n "$s113" ]; then
  echo "c113_hook_hosts_env ERROR setup: ${s113%; }"; fails=1
elif [ $rc -eq 0 ] && jq -e '.verdict == "PASS" and .test_hooks == ["FV_TEST_HOOK_C113"]' "$j" > /dev/null; then
  echo "c113_hook_hosts_env OK a test hook set in hosts.env without export is recorded: test_hooks $(jq -c .test_hooks "$j")"
else
  echo "c113_hook_hosts_env WRONG exit=$rc $(jq -c '{verdict, detail, test_hooks}' "$j" 2>/dev/null | cut -c1-200)"; fails=1
fi

# Control 108: CLOSE reads the coverage from the record, and a refusal for reduced coverage leaves the task in CLOSE,
# so a person's --reduced-coverage REASON can close the same task. (a) The FV_NO_CLASSIFY=1 campaign (c90 (b)):
# close refused (exit 11, still CLOSE, no closure), then close --reduced-coverage on the same task: CLOSED, the reason
# right after the signer in closure.json and at the head of closure.md, whose coverage section says "not classified";
# (b) the same through `run`: refused, then `run --reduced-coverage`: CLOSED; (c) the retention time guard (c90 (a)):
# refused; (d) a retention budget at or below the corpus it starts from (retain_runs = 10): refused as having
# generated nothing; (e) a record with a test hook: ERROR even with --reduced-coverage; (f) c1's record, complete, but of a
# campaign whose target the harness could not link itself (link.relinked false): refused, and the same record as it was closes,
# with the C name check in closure.md. (g) The campaign itself says when a PASS is of less than a full one, and why: c90b's, and
# one whose labels do not compile, and (d)'s; c1's, which is full, says nothing.
D108="$OUT/c108"; rm -rf "$D108"; mkdir -p "$D108/audit"; cp -r "$FIX" "$D108/proj"; rm -rf "$D108/proj/.lake"
# A tree CLOSE can record (it refuses a project in no repository and without .source-commit): the copy committed.
(cd "$D108/proj" && git init -q && git add -A && git -c user.name=c108 -c user.email=c108@localhost commit -qm c108)
# A gate PASS of this very project and lock (CLOSE compares both with the audit: the lock digest and the solution),
# with the spec-method stages a v0.4.0 gate runs (without them CLOSE adds a reduced-coverage reason of its own).
L108=$(sha256sum < "$LOCK" | cut -d' ' -f1)
jq -n --arg d "$L108" '{verdict: "PASS", stages: {spec_sat: "PASS", spec_mutation: "PASS"}, lock_digest: $d}   # in the rehearsal, as its gate records it:
  + (if $ENV.FV_TEST_HOOK_REHEARSAL_KEY then {rehearsal: $ENV.FV_TEST_HOOK_REHEARSAL_KEY,
       spec_lock_signer: {fingerprint: $ENV.FV_REHEARSAL_SIGNER_FP}} else {} end)' > "$D108/audit/verdict.json"
(cd "$D108/proj" && find spec/solution -type f -name '*.lean' -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum) > "$D108/audit/solution.manifest"
mkdir -p "$D108/hooked"   # c1's clean record with a test hook added
jq '.test_hooks = ["FV_TEST_HOOK_REPLAY_STATUS"]' "$OUT/c1_fuzz/run/fuzz.json" > "$D108/hooked/fuzz.json" 2>/dev/null
V108="$OUT/c108_fuzzdir"; rm -rf "$V108"; mkdir -p "$V108"; cp -r "$CPP"/. "$V108"/; sed -i 's/^retain_runs = .*/retain_runs = 10/' "$V108/fv.toml"
UNPIN=1 CMAKE_DIR="$V108" campaign c108_small --runs 200 --impl-dir "$ROOT/fixtures/conservation_cpp/impl"; rcs=$?
FT=(python3 -I "$ROOT/scripts/formal_task.py"); T108="c108-init-$$"
"${FT[@]}" init "$T108" --project "$D108/proj" --lock "$LOCK" --cmake-dir "$CPP" --target diff_transfer --fuzz-runs 1000 > "$D108/task.out" 2>&1
HREC=$(python3 -I "$ROOT/scripts/formal_task.py" harness | jq -c '{before: ., after: .} | {audit: ., couple: .}')   # the harness record AUDIT and COUPLE leave (c173)
mk108() { # mk108 NAME RUN_DIR: a task in CLOSE whose campaign record is RUN_DIR's
  local tk="c108-$1-$$"; mkdir -p "$FV_ROOT/tasks/$tk"
  jq --arg a "$D108/audit" --arg c "$2" --arg t "$tk" --arg d "$L108" --argjson h "$HREC" '.harness = $h | .task = $t | .state = "CLOSE" | .last_audit = $a | .last_couple = $c | .lock_digest = $d' \
    "$FV_ROOT/tasks/$T108/state.json" > "$FV_ROOT/tasks/$tk/state.json"; echo "$tk"; }
# This control is about the other question, reduced coverage: the binding's own (c174) gets its reason until the lock signs it.
grep -qs "^binding cpp diff_transfer$" "$D108/proj/spec/coupling.pins" && U108="" || U108="--unsigned-binding=c108"
st108() { echo "$1:$(jq -r .state "$FV_ROOT/tasks/$2/state.json" 2>/dev/null):$([ -e "$FV_ROOT/tasks/$2/closure.json" ] && echo closure || echo none)"; }
ta=$(mk108 a "$OUT/c90b_no_classify/run"); "${FT[@]}" close "$ta" $U108 >> "$D108/task.out" 2>&1; ra1=$(st108 $? "$ta")
"${FT[@]}" close "$ta" $U108 --reduced-coverage "c108: a control" >> "$D108/task.out" 2>&1; ra2=$(st108 $? "$ta")
tb=$(mk108 b "$OUT/c90b_no_classify/run"); "${FT[@]}" run "$tb" $U108 >> "$D108/task.out" 2>&1; rb1=$(st108 $? "$tb")
"${FT[@]}" run "$tb" $U108 --reduced-coverage "c108: through run" >> "$D108/task.out" 2>&1; rb2=$(st108 $? "$tb")
# (c), (d) are about the retention record. Their campaigns (c90a, c108_small) ran a changed fv.toml, so on the unpinned spec, whose
# runs CLOSE refuses for the ephemeral-key hook before it reads coverage. The task gets a crafted record instead: c90b's (the
# shipped binding and lock, the same budget) with the classification of that campaign, the part these cases are about.
craft108() { mkdir -p "$D108/$1"; jq --slurpfile x "$2/fuzz.json" '.classes = $x[0].classes' "$OUT/c90b_no_classify/run/fuzz.json" > "$D108/$1/fuzz.json"; echo "$D108/$1"; }
tc=$(mk108 c "$(craft108 crafted-c "$OUT/c90a_retain_guard/run")"); "${FT[@]}" close "$tc" $U108 >> "$D108/task.out" 2>&1; rc1=$(st108 $? "$tc")
td=$(mk108 d "$(craft108 crafted-d "$OUT/c108_small/run")"); "${FT[@]}" close "$td" $U108 >> "$D108/task.out" 2>&1; rd1=$(st108 $? "$td")
jq '.link.relinked = false | .link.why = "c108: no link line"' "$OUT/c1_fuzz/run/fuzz.json" > "$(mkdir -p "$D108/crafted-f"; echo "$D108/crafted-f")/fuzz.json"
tf=$(mk108 f "$D108/crafted-f"); "${FT[@]}" close "$tf" $U108 >> "$D108/task.out" 2>&1; rf1=$(st108 $? "$tf")
tg=$(mk108 g "$OUT/c1_fuzz/run"); "${FT[@]}" close "$tg" $U108 >> "$D108/task.out" 2>&1; rf2=$(st108 $? "$tg")
B108="$OUT/c108_nolabels"; rm -rf "${B108:?}"; mkdir -p "$B108"; cp -r "$CPP"/. "$B108"/; echo '#error c108: labels that do not compile' >> "$B108/classes.hpp"
UNPIN=1 CMAKE_DIR="$B108" campaign c108_nolab --runs 200 --impl-dir "$ROOT/fixtures/conservation_cpp/impl"; rcg=$?
less108() { grep -F 'THIS PASS IS OF LESS THAN A FULL CAMPAIGN' "$OUT/$1/run_fuzz.out" | grep -cF -- "$2"; }
rg="$rcg:$(less108 c90b_no_classify 'FV_NO_CLASSIFY=1'):$(less108 c108_nolab 'no classify build: it failed: '):$(less108 c1_fuzz ''):$(less108 c108_small 'generated nothing: its budget of 10 executions')"
# (h) a library of the project that nothing built here (c184): refused, and the closure names it; one elsewhere and a module that the owner
# signed as shipped: closed without a reason, both named.
rm108() { mkdir -p "$D108/$1"; jq --argjson r "$2" '.ready_made = $r' "$OUT/c1_fuzz/run/fuzz.json" > "$D108/$1/fuzz.json"; echo "$D108/$1"; }
th=$(mk108 h "$(rm108 crafted-h '[{"file":"libx.a","kind":"library","where":"implementation","sha256":"c108"}]')"); "${FT[@]}" close "$th" $U108 >> "$D108/task.out" 2>&1; rh1=$(st108 $? "$th")
"${FT[@]}" close "$th" $U108 --reduced-coverage "c108: libx" >> "$D108/task.out" 2>&1; rh2=$(st108 $? "$th")
ti=$(mk108 i "$(rm108 crafted-i '[{"file":"/ext/liby.a","kind":"library","where":"elsewhere","sha256":"c108"},{"file":"m.so","kind":"shipped module","in_place_of":"m.py","where":"implementation","sha256":"c108"}]')")
"${FT[@]}" close "$ti" $U108 >> "$D108/task.out" 2>&1; rh3=$(st108 $? "$ti")
te=$(mk108 e "$D108/hooked"); "${FT[@]}" close "$te" $U108 --reduced-coverage "c108" >> "$D108/task.out" 2>&1; re1=$(st108 $? "$te")
for tk in "$ta" "$tb" "$tc" "$td" "$te" "$tf" "$tg" "$th" "$ti" "$T108"; do cp -r "$FV_ROOT/tasks/$tk" "$D108/" 2>/dev/null; rm -rf "${FV_ROOT:?}/tasks/${tk:?}"; done
cj="$D108/$ta/closure.json"; cm="$D108/$ta/closure.md"
refused() { jq -e --arg w "$2" '[.history[] | select(.event == "close refused" and (.note | contains($w)))] | length >= 1' "$D108/$1/state.json" > /dev/null; }
if [ "$ra1" = "11:CLOSE:none" ] && refused "$ta" "classification skipped: FV_NO_CLASSIFY=1" && [ "$ra2" = "0:$CLOSED_STATE:closure" ] \
   && [ "$(jq -r --argjson k $((1 + RH)) 'keys_unsorted[$k]' "$cj" 2>/dev/null)" = reduced_coverage ] \
   && jq -e '.reduced_coverage.reason == "c108: a control" and (.reduced_coverage.fuzz_record | startswith("classification skipped: FV_NO_CLASSIFY=1"))' "$cj" > /dev/null \
   && grep -q '^REDUCED COVERAGE: c108: a control' <<< "$(sed -n $((3 + 2 * RH))p "$cm")" \
   && grep -q '^- not classified: FV_NO_CLASSIFY=1' <<< "$(sed -n '/^## Edge-case coverage/,/^## /p' "$cm")" \
   && ! grep -q 'distinct corpus inputs' <<< "$(sed -n '/^## Edge-case coverage/,/^## /p' "$cm")" \
   && [ "$rb1" = "11:CLOSE:none" ] && [ "$rb2" = "0:$CLOSED_STATE:closure" ] \
   && jq -e '.reduced_coverage.reason == "c108: through run"' "$D108/$tb/closure.json" > /dev/null \
   && [ "$rc1" = "11:CLOSE:none" ] && refused "$tc" "class-guided retention incomplete: the generation stopped" \
   && [ $rcs -eq 0 ] && [ "$rd1" = "11:CLOSE:none" ] && refused "$td" "class-guided retention generated nothing: a budget of 10 executions" \
   && [ "$rf1" = "11:CLOSE:none" ] && refused "$tf" "the harness could not link the fuzz target itself: c108: no link line" \
   && [ "$rf2" = "0:$CLOSED_STATE:closure" ] && grep -q '^- C name check: [0-9]* exported name(s) of the oracle, .*; link line read; [0-9]* traced' "$D108/$tg/closure.md" \
   && [ "$rh1" = "11:CLOSE:none" ] && refused "$th" "not built from source here: implementation/libx.a (library)" && [ "$rh2" = "0:$CLOSED_STATE:closure" ] \
   && grep -q '^- COMPILED FILE taken as it is, not built from source here: implementation/libx.a (library, sha256' "$D108/$th/closure.md" \
   && jq -e '.fuzz.ready_made[0].file == "libx.a" and .fuzz.c_names.files_compared > 0' "$D108/$th/closure.json" > /dev/null \
   && [ "$rh3" = "0:$CLOSED_STATE:closure" ] && grep -q '^- COMPILED FILE .*: /ext/liby.a (library' "$D108/$ti/closure.md" \
   && grep -q "^- COMPILED FILE .*m.so .*in the place of m.py, and the owner's signed binding names it as shipped" "$D108/$ti/closure.md" \
   && [ "$rg" = 0:1:1:0:1 ] && [ "$re1" = "3:ERROR:none" ] && grep -q 'CLOSE refused: the campaign ran with test hooks FV_TEST_HOOK_REPLAY_STATUS' "$D108/$te/state.json"; then
  echo "c108_no_classify_close OK reduced coverage read from the record: (a) close refused, the task stays in CLOSE (exit 11), then close --reduced-coverage closes it (reason right after the signer in closure.json, at the head of closure.md, coverage \"not classified\"); (b) the same through run; refused too: (c) the retention time guard, (d) a retention budget of 10 (generated nothing); (e) a test hook: ERROR even with the flag; (f) a target the harness could not link itself: refused, the same record with its link closes; (g) the campaign says that its PASS is of less than a full one, and why; (h) a library of the project that nothing built here: refused, then closed with the reason and named; one elsewhere, a module signed as shipped: named, closed"
else
  echo "c108_no_classify_close WRONG (a) $ra1 then $ra2; (b) $rb1 then $rb2; (c) $rc1; (d) small run exit=$rcs, $rd1; (e) $re1; (f) $rf1, with the link $rf2; (g) $rg; (h) $rh1 then $rh2, $rh3; keys=$(jq -c 'keys_unsorted[0:3]' "$cj" 2>/dev/null) [$(tail -2 "$D108/task.out" | tr '\n' ' ' | cut -c1-200)]"; fails=1
fi

D65="${OUT:?}/c65"; rm -rf "${D65:?}"; mkdir -p "$D65"
t65() { # t65 NAME IMPL [env...] : one --remote local:1 run of the fixture against IMPL
  local n="$1" impl="$2"; shift 2; mkdir -p "$D65/$n"; cp -r "$CPP/corpus" "$D65/$n/corpus"
  env "$@" "$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" --cmake-dir "$CPP" --target diff_transfer --corpus "$D65/$n/corpus" \
    --no-merge --jobs 1 --remote local:1 --runs 2000 --impl-dir "$impl" --out "$D65/$n/run" > "$D65/$n/out" 2>&1; }
TGT=(FV_WORKER_GLIBC_MAX_LOCAL=2.39 FV_WORKER_GLIBCXX_MAX_LOCAL=3.4.33)
if [ -z "${FV_BUILD_SYSROOT:-}" ] || [ ! -d "${FV_BUILD_SYSROOT:-/nonexistent}" ]; then
  echo "c65_bundle_target SKIPPED no build sysroot on this host (FV_BUILD_SYSROOT): fuzz/sysroot/install_sysroot.sh installs it"
else
  r65=""
  t65 a "$ROOT/tests/harness_fv_controls/variants/c65_new_glibc" FV_BUILD_SYSROOT= "${TGT[@]}"; ra=$?   # empty and exported: overrides hosts.env
  ja="$D65/a/run/fuzz.json"
  [ $ra -eq 2 ] && jq -e '.verdict == "BLOCKED" and (.detail | test("the bundle needs glibc 2\\.(4[0-9])"))' "$ja" > /dev/null \
    && [ ! -e "$D65/a/run/remote-local/bundle/out/worker-env.json" ] || r65+="(a) exit=$ra [$(jq -r .detail "$ja" 2>/dev/null | cut -c1-120)] "
  t65 b "$ROOT/fixtures/conservation_cpp/impl" "${TGT[@]}"; rb=$?
  jb="$D65/b/run/fuzz.json"
  gb=$(jq -r '.remote.requires.glibc // ""' "$jb" 2>/dev/null); xb=$(jq -r '.remote.requires.glibcxx // "?"' "$jb" 2>/dev/null)
  [ $rb -eq 0 ] && [ -n "$gb" ] && [ "$(printf '%s\n2.39\n' "$gb" | sort -V | tail -1)" = 2.39 ] && [ -z "$xb" ] \
    && classes_ok "$jb" && jq -e --arg s "$FV_BUILD_SYSROOT_SHA256" '.verdict == "PASS" and .remote.build_sysroot_sha256 == $s' "$jb" > /dev/null \
    || r65+="(b) exit=$rb requires=$gb/$xb [$(jq -r .detail "$jb" 2>/dev/null | cut -c1-100)] "
  t65 c "$ROOT/tests/harness_fv_controls/variants/c65_new_glibc" "${TGT[@]}"; rc_=$?
  [ $rc_ -eq 3 ] && jq -e '.detail | test("build failed")' "$D65/c/run/fuzz.json" > /dev/null || r65+="(c) exit=$rc_ [$(jq -r .detail "$D65/c/run/fuzz.json" 2>/dev/null | cut -c1-100)] "
  mkdir -p "$D65/d"; cp -r "$CPP/corpus" "$D65/d/corpus"
  FV_WORKER_SSH_NOTARGET="-o BatchMode=yes -o ConnectTimeout=2 nobody@nonexistent.invalid" "$ROOT/fuzz/run_fuzz.sh" --lean-project "$FIX" --lock "$LOCK" \
    --cmake-dir "$CPP" --target diff_transfer --corpus "$D65/d/corpus" --no-merge --jobs 1 --remote ssh:NOTARGET:1 --runs 2000 --out "$D65/d/run" > "$D65/d/out" 2>&1; rd=$?
  [ $rd -eq 3 ] && jq -e '.detail | test("has no glibc / libstdc\\+\\+ target")' "$D65/d/run/fuzz.json" > /dev/null && [ ! -e "$D65/d/run/ssh-ctl" ] \
    || r65+="(d) exit=$rd [$(jq -r .detail "$D65/d/run/fuzz.json" 2>/dev/null | cut -c1-100)] "
  t65 e "$ROOT/fixtures/conservation_cpp/impl" FV_WORKER_GLIBC_MAX_LOCAL=latest FV_WORKER_GLIBCXX_MAX_LOCAL=3.4.33; re=$?   # not a version
  [ $re -eq 3 ] && jq -e '.detail | test("FV_WORKER_GLIBC_MAX_LOCAL=\"latest\" .* is not a version")' "$D65/e/run/fuzz.json" > /dev/null \
    && [ ! -e "$D65/e/run/remote-local" ] || r65+="(e) exit=$re [$(jq -r .detail "$D65/e/run/fuzz.json" 2>/dev/null | cut -c1-100)] "
  mkdir -p "$D65/f/shim"; printf '#!/bin/sh\necho "objdump: c65 shim: cannot read" >&2\nexit 1\n' > "$D65/f/shim/objdump"; chmod +x "$D65/f/shim/objdump"
  t65 f "$ROOT/fixtures/conservation_cpp/impl" FV_TEST_HOOK_TOOL_DIR="$D65/f/shim" "${TGT[@]}"; rf=$?   # objdump fails: not "needs nothing"
  [ $rf -eq 3 ] && jq -e '.detail | test("objdump -T could not read")' "$D65/f/run/fuzz.json" > /dev/null \
    && [ ! -e "$D65/f/run/remote-local" ] || r65+="(f) exit=$rf [$(jq -r .detail "$D65/f/run/fuzz.json" 2>/dev/null | cut -c1-100)] "
  mkdir -p "$D65/g/shim"; printf '#!/bin/sh\nexit 0\n' > "$D65/g/shim/objdump"; chmod +x "$D65/g/shim/objdump"
  t65 g "$ROOT/fixtures/conservation_cpp/impl" FV_TEST_HOOK_TOOL_DIR="$D65/g/shim" "${TGT[@]}"; rg=$?   # objdump reads nothing: no GLIBC_ version
  [ $rg -eq 3 ] && jq -e '.detail | test("no GLIBC_ symbol version found")' "$D65/g/run/fuzz.json" > /dev/null \
    && [ ! -e "$D65/g/run/remote-local" ] || r65+="(g) exit=$rg [$(jq -r .detail "$D65/g/run/fuzz.json" 2>/dev/null | cut -c1-100)] "
  if [ -z "$r65" ]; then
    echo "c65_bundle_target OK (a) glibc 2.42 caller, host build, 2.39 worker: BLOCKED before shipping [$(jq -r .detail "$ja" | cut -c1-90)]; (b) with the sysroot: PASS, bundle needs glibc $gb and no GLIBCXX; (c) the 2.42 caller with the sysroot: does not build; (d) ssh worker without a target: ERROR before ssh; (e) a target that is not a version, (f) objdump failing, (g) no GLIBC_ symbol version in the bundle: ERROR before shipping"
  else
    echo "c65_bundle_target WRONG $r65"; fails=1
  fi
fi
exit $fails
