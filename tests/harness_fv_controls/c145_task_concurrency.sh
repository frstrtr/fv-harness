#!/usr/bin/env bash
# c145_task_concurrency.sh OUTDIR — control c145: commands on a task while one of its steps runs. One task on a copy of
# the conservation fixture, brought to AUDIT; then `formal_task.py audit` runs in the background, and while its gate
# runs (its run directory exists):
#   (a) `status` and `set --budget` succeed and leave the running step's scratch directory (TASK/tmp) in place; a second
#       `audit` on the same task is refused with exit 4 ("another step is running"), starts no gate run and changes
#       nothing; the first audit ends as it would alone: exit 0, the task in COUPLE, its verdict PASS;
#   (b) afterwards no TASK/tmp is left, the step lock is free, and `status` still works;
#   (c) no task without a step lock: `init` of a name outside the allowed set (here "_TASK") is refused (exit 1) and
#       makes nothing; a step on a task directory that is a symbolic link (to this task's) is refused (exit 1) and
#       changes nothing: no scratch, no state change.
# `set` loads and saves the whole state.json without the step lock, so its change can be lost when a running step saves
# later; that is not asserted here (stated limit).
# Red (v0.4.0 before the step lock): every command took TASK/tmp and cleared one it found, so `status` removed the
# running step's scratch: the audit ends in ERROR (its lock check cannot make a temporary file), and the second audit
# is not refused. Red for (c) (the step lock before names were checked): init accepts "_TASK", and the step on the
# symbolic-link directory runs without the lock. Prints one line "c145_task_concurrency OK|WRONG ...". The task is
# removed at the end.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$ROOT/scripts/lib.sh"
OUT="$1"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c145.XXXX")" && pwd); why=""
FT=(python3 -I "$ROOT/scripts/formal_task.py")
T="c145-$(basename "$W" | cut -d. -f2 | tr -c 'A-Za-z0-9\n' '-')"; TD="$FV_ROOT/tasks/$T"; BAD="_$T"; LNK="$T-link"
P="$W/p"; cp -r "$ROOT/fixtures/conservation" "$P"; rm -rf "$P/.lake"; cp -r "$ROOT/fixtures/conservation_cpp" "$P-cpp"
(cd "$P" && git init -q && git add -A && git -c user.name=c145 -c user.email=c145@localhost commit -qm c145)
cleanup() { [ -n "${AUD:-}" ] && kill "$AUD" 2>/dev/null; rm -f "$FV_ROOT/tasks/$LNK"; rm -rf "${TD:?}" "${FV_ROOT:?}/tasks/${BAD:?}"; }
trap cleanup EXIT
st() { jq -r .state "$TD/state.json" 2>/dev/null; }
step() { # step CMD WANT_STATE ARGS...
  local c="$1" want="$2"; shift 2
  (cd "$W" && "${FT[@]}" "$c" "$T" "$@") > "$W/$c.out" 2>&1
  [ "$(st)" = "$want" ] || why+="setup $c: state $(st) (want $want): $(tail -1 "$W/$c.out" | cut -c1-160); "
}
(cd "$W" && "${FT[@]}" init "$T" --project "$P" --lock "$ROOT/locks/conservation.sha256" --cmake-dir "$P-cpp/fuzz" \
  --target diff_transfer --fuzz-runs 5000) > "$W/init.out" 2>&1
step spec-lock DECOMPOSE; step decompose DISCHARGE --by c145; step discharge AUDIT
if [ -z "$why" ]; then
  (cd "$W" && "${FT[@]}" audit "$T") > "$W/audit1.out" 2>&1 & AUD=$!
  for _ in $(seq 600); do [ -d "$TD/audit-1" ] && [ -d "$TD/tmp" ] && break; sleep 0.5; done
  if [ ! -d "$TD/audit-1" ] || ! kill -0 "$AUD" 2>/dev/null; then
    why+="(a) the audit's gate run was not seen while it ran; "
  else
    (cd "$W" && "${FT[@]}" status "$T") > "$W/status.out" 2>&1; rs=$?
    [ -d "$TD/tmp" ] || why+="(a) status removed the running step's TASK/tmp; "
    (cd "$W" && "${FT[@]}" set "$T" --budget 6) > "$W/set.out" 2>&1; rset=$?
    [ -d "$TD/tmp" ] || why+="(a) set removed the running step's TASK/tmp; "
    [ "$rs" = 0 ] && [ "$rset" = 0 ] || why+="(a) status exit $rs, set exit $rset (want 0, 0): $(tail -1 "$W/set.out" | cut -c1-120); "
    (cd "$W" && "${FT[@]}" audit "$T") > "$W/audit2.out" 2>&1; r2=$?
    { [ "$r2" = 4 ] && grep -q "another step is running on task $T" "$W/audit2.out" && [ ! -e "$TD/audit-2" ]; } \
      || why+="(a) the second audit was not refused: exit $r2 (want 4), audit-2 $([ -e "$TD/audit-2" ] && echo started || echo absent): $(tail -1 "$W/audit2.out" | cut -c1-120); "
    [ -d "$TD/tmp" ] || why+="(a) the refused second audit removed TASK/tmp; "
  fi
  wait "$AUD"; r1=$?; AUD=""
  { [ "$r1" = 0 ] && [ "$(st)" = COUPLE ] && [ "$(jq -r .verdict "$TD/audit-1/verdict.json" 2>/dev/null)" = PASS ]; } \
    || why+="(a) the first audit: exit $r1, state $(st), verdict $(jq -r .verdict "$TD/audit-1/verdict.json" 2>/dev/null) (want 0, COUPLE, PASS): $(tail -1 "$W/audit1.out" | cut -c1-140); "
  grep -q Traceback "$W/audit1.out" && why+="(a) the first audit printed a traceback; "
  [ ! -e "$TD/tmp" ] || why+="(b) TASK/tmp left after the step; "
  python3 -I -c 'import fcntl, os, sys; fd = os.open(sys.argv[1], os.O_RDWR); fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)' \
    "$TD/step.lock" 2> /dev/null || why+="(b) the step lock is still held (or missing) after the step; "
  (cd "$W" && "${FT[@]}" status "$T") > "$W/status2.out" 2>&1 || why+="(b) status after the step: $(tail -1 "$W/status2.out" | cut -c1-120); "
  (cd "$W" && "${FT[@]}" init "$BAD" --project "$P" --lock "$ROOT/locks/conservation.sha256" --cmake-dir "$P-cpp/fuzz" \
    --target diff_transfer) > "$W/init-bad.out" 2>&1; rb=$?
  { [ "$rb" = 1 ] && grep -q "task name '$BAD' refused" "$W/init-bad.out" && [ ! -e "$FV_ROOT/tasks/$BAD" ]; } \
    || why+="(c) init of the name $BAD: exit $rb, task directory $([ -e "$FV_ROOT/tasks/$BAD" ] && echo made || echo absent) (want 1, refused, absent): $(tail -1 "$W/init-bad.out" | cut -c1-120); "
  ln -s "$TD" "$FV_ROOT/tasks/$LNK"; s0=$(sha256sum < "$TD/state.json")
  (cd "$W" && "${FT[@]}" audit "$LNK") > "$W/audit-link.out" 2>&1; rl=$?
  { [ "$rl" = 1 ] && grep -q "is a symbolic link" "$W/audit-link.out" && [ "$(sha256sum < "$TD/state.json")" = "$s0" ] \
    && [ ! -e "$TD/tmp" ]; } || why+="(c) a step on a symbolic-link task directory: exit $rl (want 1, refused), state.json $([ "$(sha256sum < "$TD/state.json")" = "$s0" ] && echo unchanged || echo changed): $(tail -1 "$W/audit-link.out" | cut -c1-120); "
  rm -f "$FV_ROOT/tasks/$LNK"
fi
if [ -z "$why" ]; then
  echo "c145_task_concurrency OK during a running audit: status and set leave its scratch in place, a second audit is refused (exit 4) and starts nothing, the audit ends COUPLE with PASS; afterwards no scratch, the lock free; init of $BAD refused, a step on a symbolic-link task directory refused, nothing changed"
else
  echo "c145_task_concurrency WRONG ${why% } (see $W)"; exit 1
fi
