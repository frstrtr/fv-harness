#!/usr/bin/env bash
# c137_worker_stop.sh BUNDLE_TAR SLOW_BUNDLE_TAR OUTDIR — control c137: a stop (guard.stop) ends the worker without a
# new batch, and a batch running when the stop came is signalled until it ends.
# (a) No batch starts once guard.stop exists. The guard (fv_guard.sh) checks guard.stop once per loop and, when it
#   ends, removes OUT/paused; a worker waiting on a pause could then see "paused" gone while the guard was still alive
#   and start a batch that nobody signals, which runs to its -max_total_time. On FAKE readings with a long guard loop
#   (FV_GUARD_CPU_WINDOW=20 s, so after each reading the guard sleeps 20 s before it looks at guard.stop again), the
#   control plays the guard's part at that moment: right after a guard reading, it creates OUT/paused and SIGINTs the
#   running batch (what a PAUSE does), again every second until its end is recorded, for at most 10 s; once the worker
#   has recorded batch 0 (ended=paused) and waits, right after the next reading it creates guard.stop and removes
#   OUT/paused (what the guard does when it ends), while the guard is still asleep. The worker must end within 30 s,
#   BLOCKED "stop requested", with no batch 1 log.
# (b), (c) A SIGINT sent while a fuzzer starts is lost: a background job of a non-interactive shell starts with SIGINT
#   ignored until libFuzzer installs its handler. SLOW_BUNDLE_TAR is built from variants/c137_slow_start, whose static
#   initializer sleeps 8 s in a worker process, before that handler exists. No guards (FV_GUARDS unset).
#   (b) the worker's own path: FV_TEST_HOOK_WORKER_STOP_AT_START=1 creates guard.stop right after batch 0 started, so
#       the worker's single SIGINT falls in the 8 s; it must keep signalling and end BLOCKED "stop requested" within
#       30 s, no batch 1, and its worker-env.json lists the hook;
#   (c) the controls' path (stop_worker, as in c40, c66, c67): 1 s after batch 0 is listed, guard.stop and SIGINT,
#       re-sent every second (CTL_RED_SINGLE_SIGINT=1 sends one, for the red); the worker must end within 30 s, batch 0
#       ended by the signal (exit 72), no batch 1.
# A worker still running 60 s after its stop is killed with its process tree (WRONG, never an unbounded wait).
# Prints "c137_worker_stop OK|WRONG ..."; exit 0 iff OK.
set -uo pipefail
. "$(dirname "$0")/lib_sig.sh"; sig_start c137_worker_stop
TAR="$1"; STAR="$2"; X="${3:?}"; rm -rf "${X:?}"; mkdir -p "$X/fake"; F="$X/fake"
tar -xf "$TAR" -C "$X"; B="$X/bundle"; O="$B/out"
echo yes > "$F/ntp"; echo "1.00 1.00 1.00 1/100 1" > "$F/loadavg"; : > "$F/infer.pids"; : > "$F/ticks"
printf 'MemTotal: 100000000 kB\nMemAvailable: 90000000 kB\n' > "$F/meminfo"
num=1000
newhead() { num=$((num + 3)); printf '{"block_header":{"raw_data":{"number":%s,"timestamp":%s000}}}\n' "$num" "$(date +%s)" > "$F/tron.json.tmp"
            mv "$F/tron.json.tmp" "$F/tron.json"; }
export FV_GUARD_INTERVAL=2 FV_GUARD_CPU_WINDOW=20 FV_GUARD_AGE_BAD=60 FV_GUARD_AGE_GOOD=30 FV_GUARD_CHAIN_RESUME=4 \
  FV_GUARD_INFER_RESUME=4 FV_GUARD_START_WAIT=30 FV_GUARD_UNREACHABLE_MAX=600 FV_GUARD_TRON_CMD="cat $F/tron.json" \
  FV_GUARD_NTP_CMD="cat $F/ntp" FV_GUARD_INFER_CMD="date +%s.%N >> $F/ticks; cat $F/infer.pids" \
  FV_GUARD_LOADAVG="$F/loadavg" FV_GUARD_MEMINFO="$F/meminfo"
kill_tree() { local c; for c in $(pgrep -P "$1" 2>/dev/null); do kill_tree "$c"; done; kill "$1" 2>/dev/null; }
resignal() { # resignal PIDS_FILE : SIGINT each listed fuzzer that is still the process the worker started (start time)
  local p w st; while read -r p w st; do
    [ -n "${st:-}" ] && [ "$(awk '{print $22}' "/proc/$p/stat" 2>/dev/null)" = "$st" ] && kill -INT "$p" 2>/dev/null
  done < "$1" 2>/dev/null; }
alive() { local p w st n=0; while read -r p w st; do [ -d "/proc/$p" ] && n=$((n + 1)); done < "$1" 2>/dev/null; echo $n; }
next_tick() { # wait (at most $1 s) for a new guard reading; it then sleeps FV_GUARD_CPU_WINDOW before its next guard.stop check
  local n0 i; n0=$(wc -l < "$F/ticks"); for ((i = 0; i < $1 * 10; i++)); do [ "$(wc -l < "$F/ticks")" -gt "$n0" ] && return 0; sleep 0.1; done; return 1; }
bad=""; newhead
( while :; do newhead; sleep 1; done ) & hpid=$!   # a fresh, advancing head throughout: the guard never pauses on its own
trap 'kill "$hpid" 2>/dev/null' EXIT
FV_GUARDS=1 env --default-signal=HUP,INT,QUIT bash "$B/fv_worker.sh" "$B" 0 1 "" 300 1 -timeout=10 > "$X/worker.out" 2>&1 & wpid=$!
for i in $(seq 1 60); do [ "$(alive "$O/pids")" -ge 1 ] && break; newhead; sleep 0.5; done
[ "$(alive "$O/pids")" -ge 1 ] || bad+="batch 0 never ran [$(head -1 "$X/worker.out")]; "
# the PAUSE, right after a reading
if [ -z "$bad" ] && next_tick 30; then
  touch "$O/paused"; resignal "$O/pids"
  for i in $(seq 1 100); do   # and again every second, as the guard does at each interval: the first may be lost, see (b), (c)
    grep -q $'^0\t1\t0\t.*\tpaused\t' "$O/batches.tsv" 2>/dev/null && break; sleep 0.1
    [ $((i % 10)) -ne 0 ] || resignal "$O/pids"
  done
  grep -q $'^0\t1\t0\t.*\tpaused\t' "$O/batches.tsv" || bad+="batch 0 not recorded as paused within 10 s [$(tr '\t' ' ' < "$O/batches.tsv")]; "
elif [ -z "$bad" ]; then bad+="no guard reading within 30 s; "; fi
# the guard's end, as it removes OUT/paused, right after the next reading (the guard then sleeps 20 s)
if [ -z "$bad" ] && next_tick 30; then
  ts=$(date +%s); touch "$O/guard.stop"; rm -f "$O/paused"
  for i in $(seq 1 60); do kill -0 "$wpid" 2>/dev/null || break; sleep 1; done
  if kill -0 "$wpid" 2>/dev/null; then
    rw=124; bad+="worker did not end within 60 s of guard.stop ($(ls "$O"/w*.b*.log 2>/dev/null | xargs -n1 basename 2>/dev/null | tr '\n' ' ')); "
    kill_tree "$wpid"; wait "$wpid" 2>/dev/null
  else wait "$wpid"; rw=$?; fi; tw=$(( $(date +%s) - ts ))
  b1=$(ls "$O"/w*.b1.log 2>/dev/null | wc -l)
  [ "$b1" -eq 0 ] || bad+="a batch started after guard.stop ($b1 batch-1 log(s): $(head -c 120 "$O/w0.b1.log" 2>/dev/null | tr '\n' ' ')); "
  [ "$rw" -eq 2 ] && grep -q '^BLOCKED: stop requested' "$X/worker.out" && [ "$tw" -le 30 ] \
    || bad+="worker exit=$rw after ${tw}s [$(tail -1 "$X/worker.out" | cut -c1-120)]; "
elif [ -z "$bad" ]; then bad+="no second guard reading within 30 s; "; fi
kill -0 "$wpid" 2>/dev/null && { kill_tree "$wpid"; wait "$wpid" 2>/dev/null; }
nt=$(wc -l < "$F/ticks"); kill "$hpid" 2>/dev/null
ra="(a) guard.stop while the guard slept (its loop 20 s; the worker had seen OUT/paused go): BLOCKED after ${tw:-?}s, no batch 1 ($nt guard readings)"
[ -z "$bad" ] || ra="(a) WRONG $bad($nt guard readings)"
okall=$([ -z "$bad" ] && echo 1 || echo 0)
unset FV_GUARD_INTERVAL FV_GUARD_CPU_WINDOW
slow_worker() { # slow_worker CASE [ENV...] : the slow-start bundle's worker in the background (wpid, O)
  local c="$1"; shift; mkdir -p "$X/$c"; tar -xf "$STAR" -C "$X/$c"; B="$X/$c/bundle"; O="$B/out"
  env --default-signal=HUP,INT,QUIT "$@" bash "$B/fv_worker.sh" "$B" 0 1 "" 300 1 -timeout=10 > "$X/$c.out" 2>&1 & wpid=$!; }
end_within() { # end_within SECONDS : wait for the worker; past that, kill its tree. Sets rw (exit, 124 if killed), tw.
  local t0 i; t0=$(date +%s); for ((i = 0; i < $1; i++)); do kill -0 "$wpid" 2>/dev/null || break; sleep 1; done
  if kill -0 "$wpid" 2>/dev/null; then rw=124; kill_tree "$wpid"; wait "$wpid" 2>/dev/null; else wait "$wpid"; rw=$?; fi
  tw=$(( $(date +%s) - t0 )); }
if [ -f "$STAR" ]; then
  # (b) the worker's own stop path
  slow_worker b FV_TEST_HOOK_WORKER_STOP_AT_START=1; t0=$(date +%s); end_within 60; tb=$(( $(date +%s) - t0 ))
  hk=$(grep -o '"test_hooks": \[[^]]*\]' "$O/worker-env.json" 2>/dev/null)
  if [ "$rw" -eq 2 ] && grep -q '^BLOCKED: stop requested' "$X/b.out" && [ "$tb" -le 30 ] && [ ! -e "$O/w0.b1.log" ] \
     && [[ "$hk" == *FV_TEST_HOOK_WORKER_STOP_AT_START* ]]; then
    rb="(b) stop as batch 0 started (its SIGINT lost in the 8 s start): BLOCKED after ${tb}s [$(grep '^BLOCKED' "$X/b.out" | head -1 | cut -c1-60)], no batch 1, worker-env $hk"
  else rb="(b) WRONG exit=$rw after ${tb}s [$(grep -m1 '^BLOCKED' "$X/b.out" | cut -c1-80)] batch logs: $(ls "$O"/w*.b*.log 2>/dev/null | xargs -n1 basename 2>/dev/null | tr '\n' ' ')hooks=[$hk]"; okall=0; fi
  # (c) the controls' stop_worker path
  slow_worker c; for i in $(seq 1 100); do [ -s "$O/pids" ] && break; sleep 0.1; done; sleep 1
  touch "$O/guard.stop"; resignal "$O/pids"; t0=$(date +%s)
  for ((i = 0; i < 60; i++)); do kill -0 "$wpid" 2>/dev/null || break; sleep 1; [ "${CTL_RED_SINGLE_SIGINT:-0}" = 1 ] || resignal "$O/pids"; done
  end_within 0; tc=$(( $(date +%s) - t0 ))
  e0=$(awk -F'\t' '$1 == 0 && $3 == 0 { print $6 }' "$O/batches.tsv" 2>/dev/null)
  if [ "$rw" -ne 124 ] && [ "$tc" -le 30 ] && [ "$e0" = 72 ] && [ ! -e "$O/w0.b1.log" ]; then
    rc="(c) stop_worker 1 s into batch 0's 8 s start: the worker ended after ${tc}s, batch 0 exit 72, no batch 1 [$(head -1 "$X/c.out" | cut -c1-60)]"
  else rc="(c) WRONG worker $([ "$rw" -eq 124 ] && echo "did not end within 60 s of guard.stop, killed" || echo "exit $rw after ${tc}s"); batch 0 exit=[$e0]; batch logs: $(ls "$O"/w*.b*.log 2>/dev/null | xargs -n1 basename 2>/dev/null | tr '\n' ' ')"; okall=0; fi
else rb="(b) WRONG no slow-start bundle ($STAR)"; rc="(c) not run"; okall=0; fi
if [ "$okall" = 1 ]; then echo "c137_worker_stop OK $ra; $rb; $rc"
else echo "c137_worker_stop WRONG $ra; $rb; $rc"; exit 1; fi
