#!/usr/bin/env bash
# c137_worker_stop.sh BUNDLE_TAR OUTDIR — control c137: no batch starts once guard.stop exists. The guard
# (fv_guard.sh) checks guard.stop once per loop and, when it ends, removes OUT/paused; a worker waiting on a pause
# could then see "paused" gone while the guard was still alive and start a batch that nobody signals, which runs
# to its -max_total_time. On FAKE readings with a long guard loop (FV_GUARD_CPU_WINDOW=20 s, so after each reading
# the guard sleeps 20 s before it looks at guard.stop again), the control plays the guard's part at that moment:
#   right after a guard reading, it creates OUT/paused and SIGINTs the running batch (what a PAUSE does); once the
#   worker has recorded batch 0 (ended=paused) and waits, right after the next reading it creates guard.stop and
#   removes OUT/paused (what the guard does when it ends), while the guard is still asleep.
# The worker must end within 30 s, BLOCKED "stop requested", with no batch 1 log; a worker still running after
# 60 s is killed with its process tree (WRONG, never an unbounded wait).
# Prints "c137_worker_stop OK|WRONG ..."; exit 0 iff OK.
set -uo pipefail
TAR="$1"; X="${2:?}"; rm -rf "${X:?}"; mkdir -p "$X/fake"; F="$X/fake"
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
alive() { local p w st n=0; while read -r p w st; do [ -d "/proc/$p" ] && n=$((n + 1)); done < "$1" 2>/dev/null; echo $n; }
next_tick() { # wait (at most $1 s) for a new guard reading; it then sleeps FV_GUARD_CPU_WINDOW before its next guard.stop check
  local n0 i; n0=$(wc -l < "$F/ticks"); for ((i = 0; i < $1 * 10; i++)); do [ "$(wc -l < "$F/ticks")" -gt "$n0" ] && return 0; sleep 0.1; done; return 1; }
bad=""; newhead
( while :; do newhead; sleep 1; done ) & hpid=$!   # a fresh, advancing head throughout: the guard never pauses on its own
trap 'kill "$hpid" 2>/dev/null' EXIT
FV_GUARDS=1 bash "$B/fv_worker.sh" "$B" 0 1 "" 300 1 -timeout=10 > "$X/worker.out" 2>&1 & wpid=$!
for i in $(seq 1 60); do [ "$(alive "$O/pids")" -ge 1 ] && break; newhead; sleep 0.5; done
[ "$(alive "$O/pids")" -ge 1 ] || bad+="batch 0 never ran [$(head -1 "$X/worker.out")]; "
# the PAUSE, right after a reading
if [ -z "$bad" ] && next_tick 30; then
  touch "$O/paused"; while read -r p _; do kill -INT "$p" 2>/dev/null; done < "$O/pids"
  for i in $(seq 1 100); do grep -q $'^0\t1\t0\t.*\tpaused\t' "$O/batches.tsv" 2>/dev/null && break; sleep 0.1; done
  grep -q $'^0\t1\t0\t.*\tpaused\t' "$O/batches.tsv" || bad+="batch 0 not recorded as paused [$(tr '\t' ' ' < "$O/batches.tsv")]; "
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
nt=$(wc -l < "$F/ticks")
if [ -z "$bad" ]; then
  echo "c137_worker_stop OK guard.stop while the guard slept (the worker had seen OUT/paused go): BLOCKED \"$(grep '^BLOCKED' "$X/worker.out" | head -1 | cut -c1-70)\" after ${tw}s, no batch 1 ($nt guard readings)"
else echo "c137_worker_stop WRONG $bad($nt guard readings)"; exit 1; fi
