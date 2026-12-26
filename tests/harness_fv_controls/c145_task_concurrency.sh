#!/usr/bin/env bash
# c145_task_concurrency.sh OUTDIR — control c145: commands on a task while one of its steps runs. One task on a copy of
# the conservation fixture, brought to AUDIT; then `formal_task.py audit` runs in the background, and while its gate
# runs (its run directory exists):
#   (a) `status` and `set --budget` succeed and leave the running step's scratch directory (TASK/tmp) in place; a second
#       `audit` on the same task is refused with exit 4 ("another step is running"), starts no gate run and changes
#       nothing; the first audit ends as it would alone: exit 0, the task in COUPLE, its verdict PASS;
#   (b) afterwards no TASK/tmp is left, the step lock is free, and `status` still works;
#   (c) no task without a step lock: `init` of a name outside the allowed set (here "_TASK") is refused (exit 1) and
#       makes nothing; with the task's step lock held (as by a running step; checked: a step on the task itself is
#       refused with exit 4 meanwhile), a step that is legal in the task's state (`couple`), named through a symbolic
#       link to the task directory, is refused (exit 1) and changes nothing: no scratch, no state change;
#   (d) `set` through that link is refused (exit 1) and changes nothing;
#   (e) a step lock that is a hard link to another file, or a FIFO, is refused (exit 1); the other file is unchanged;
#   (f) with FV_ROOT/tasks itself a symbolic link (a separate FV_ROOT), `status` is refused (exit 1);
#   (g) `set` replaces state.json by a rename of a file written beside it (traced), and leaves no such file behind;
#   (h), (i) with the test hook FV_TEST_HOOK_TASKDIR_SWAP the task directory is swapped after the link checks, (h) for
#       a link to it before the open, (i) for another directory once the lock is held: the step is refused (exit 1)
#       by the open that does not follow links, and by the check that the path still names the locked directory.
#       SKIP of (g) only without strace.
#   (j) a step on a task that does not exist is refused (exit 1, "no task") before any scratch directory is made
#       (traced: no mkdir of FV_ROOT/tmp/audit.*; without strace only the refusal is checked): no step runs without
#       its lock. The race this closes (an init that finishes between the lock check and the step) is not reproduced.
#   (k) Task.save, called on this task from formal_task.py's own code: a state.json of mode 0640 (what no usual umask gives a new file: 0644, 0664, 0600) keeps its mode, a
#       non-ASCII string is written as UTF-8 (not escaped), and a save whose rename fails raises, leaves the old
#       state.json as it was and no file beside it.
# `set` loads and saves the whole state.json without the step lock, so its change can be lost when a running step saves
# later; that is not asserted here (stated limit).
# Red (v0.4.0 before the step lock): every command took TASK/tmp and cleared one it found, so `status` removed the
# running step's scratch: the audit ends in ERROR (its lock check cannot make a temporary file), and the second audit
# is not refused. Red for (c) (the step lock before names were checked): init accepts "_TASK", and the step through
# the link runs although the lock is held (the task leaves COUPLE). Red for (d), (f), (g): v0.4.0 (set writes through
# the link; a linked FV_ROOT/tasks is used; state.json is written in place). Red for (e): this formal_task.py without its
# step-lock file check (the other file is truncated). Red for (h): this formal_task.py opening the task directory
# without O_NOFOLLOW and without the check that the path still names the locked directory (either one alone refuses a
# link); for (i): without that check (the step runs). (h) with O_NOFOLLOW alone removed is also WRONG: the later check
# refuses the step, but with its own message, and (h) wants the open's. Red for (j): f1a6ed0 (the scratch directory is
# made first); for (k): this formal_task.py without the fchmod, with ensure_ascii, without the unlink (red-v042.txt). Prints one line "c145_task_concurrency OK|WRONG ...". The task
# is removed at the end.
set -uo pipefail
. "$(dirname "$0")/lib_sig.sh"; sig_start c145_task_concurrency
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$ROOT/scripts/lib.sh"
OUT="$1"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c145.XXXX")" && pwd); why=""
FT=(python3 -I "$ROOT/scripts/formal_task.py")
T="c145-$(basename "$W" | cut -d. -f2 | tr -c 'A-Za-z0-9\n' '-')"; TD="$FV_ROOT/tasks/$T"; BAD="_$T"; LNK="$T-link"
P="$W/p"; cp -r "$ROOT/fixtures/conservation" "$P"; rm -rf "$P/.lake"; cp -r "$ROOT/fixtures/conservation_cpp" "$P-cpp"
(cd "$P" && git init -q && git add -A && git -c user.name=c145 -c user.email=c145@localhost commit -qm c145)
cleanup() { [ -n "${AUD:-}" ] && kill "$AUD" 2>/dev/null; [ -n "${HOLD:-}" ] && kill "$HOLD" 2>/dev/null
  [ -L "$TD" ] && rm -f "$TD"; [ -d "$TD.swapped" ] && rm -rf "${TD:?}.swapped"
  rm -f "$FV_ROOT/tasks/$LNK"; rm -rf "${TD:?}" "${FV_ROOT:?}/tasks/${BAD:?}"; }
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
  (cd "$W" && exec env --default-signal=HUP,INT,QUIT "${FT[@]}" audit "$T") > "$W/audit1.out" 2>&1 & AUD=$!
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
  env --default-signal=HUP,INT,QUIT python3 -I -c 'import fcntl, os, sys, time; fd = os.open(sys.argv[1], os.O_RDWR); fcntl.flock(fd, fcntl.LOCK_EX); open(sys.argv[2], "x"); time.sleep(900)' \
    "$TD/step.lock" "$W/held" & HOLD=$!; for _ in $(seq 600); do [ -e "$W/held" ] && break; sleep 0.1; done   # until it has the lock
  (cd "$W" && "${FT[@]}" audit "$T") > "$W/audit-held.out" 2>&1; rh=$?   # the holder really holds the lock
  { [ "$rh" = 4 ] && kill -0 "$HOLD" 2>/dev/null; } || why+="(c) the lock holder does not hold the step lock: a step on the task gave exit $rh (want 4): $(tail -1 "$W/audit-held.out" | cut -c1-120); "
  (cd "$W" && timeout 600 "${FT[@]}" couple "$LNK") > "$W/couple-link.out" 2>&1; rl=$?
  kill "$HOLD" 2>/dev/null; wait "$HOLD" 2>/dev/null; HOLD=""
  { [ "$rl" = 1 ] && grep -q "is a symbolic link" "$W/couple-link.out" && [ "$(sha256sum < "$TD/state.json")" = "$s0" ] \
    && [ ! -e "$TD/tmp" ]; } || why+="(c) couple through a symbolic link while the step lock is held: exit $rl (want 1, refused), state $(st), state.json $([ "$(sha256sum < "$TD/state.json")" = "$s0" ] && echo unchanged || echo changed): $(tail -1 "$W/couple-link.out" | cut -c1-120); "
  s0=$(sha256sum < "$TD/state.json")
  (cd "$W" && "${FT[@]}" set "$LNK" --budget 7) > "$W/set-link.out" 2>&1; rsl=$?
  { [ "$rsl" = 1 ] && grep -q "is a symbolic link" "$W/set-link.out" && [ "$(sha256sum < "$TD/state.json")" = "$s0" ]; } \
    || why+="(d) set through a symbolic link: exit $rsl (want 1, refused), state.json $([ "$(sha256sum < "$TD/state.json")" = "$s0" ] && echo unchanged || echo changed): $(tail -1 "$W/set-link.out" | cut -c1-120); "
  rm -f "$FV_ROOT/tasks/$LNK"
  for kind in hardlink fifo; do
    rm -f "$TD/step.lock"; printf 'keep\n' > "$W/other"
    if [ "$kind" = hardlink ]; then ln "$W/other" "$TD/step.lock"; else mkfifo "$TD/step.lock"; fi
    (cd "$W" && timeout 60 "${FT[@]}" audit "$T") > "$W/lock-$kind.out" 2>&1; rk=$?
    { [ "$rk" = 1 ] && grep -q "is not a regular file with one link" "$W/lock-$kind.out" && [ "$(cat "$W/other")" = keep ] \
      && [ "$(sha256sum < "$TD/state.json")" = "$s0" ]; } \
      || why+="(e) a step lock that is a $kind: exit $rk (want 1, refused), other file [$(head -c 40 "$W/other" | tr '\n' ' ')]: $(tail -1 "$W/lock-$kind.out" | cut -c1-120); "
  done
  rm -f "$TD/step.lock"
  mkdir -p "$W/fr" "$W/fr-tasks"; cp -r "$TD" "$W/fr-tasks/$T"; ln -s "$W/fr-tasks" "$W/fr/tasks"
  (cd "$W" && FV_ROOT="$W/fr" "${FT[@]}" status "$T") > "$W/status-linked-tasks.out" 2>&1; rf=$?
  { [ "$rf" = 1 ] && grep -q "tasks is a symbolic link" "$W/status-linked-tasks.out"; } \
    || why+="(f) status with a linked FV_ROOT/tasks: exit $rf (want 1, refused): $(tail -1 "$W/status-linked-tasks.out" | cut -c1-120); "
  # (h), (i): the path swapped after the link checks (test hook FV_TEST_HOOK_TASKDIR_SWAP): to a link before the open,
  # to another directory once the lock is held. The step is refused (exit 1) and the moved task is not changed but for
  # the hook's record; then the task is put back.
  for m in h:link i:dir; do
    k=${m%%:*} hv=${m#*:}; s1=$(jq -c 'del(.history, .test_hooks)' "$TD/state.json")
    (cd "$W" && FV_TEST_HOOK_TASKDIR_SWAP=$hv "${FT[@]}" audit "$T") > "$W/swap-$hv.out" 2>&1; rs=$?
    want=$([ "$hv" = link ] && echo "cannot open the task's step lock" || echo "changed while its step lock was taken")
    { [ "$rs" = 1 ] && grep -q "$want" "$W/swap-$hv.out" && [ -d "$TD.swapped" ] \
      && [ "$(jq -c 'del(.history, .test_hooks)' "$TD.swapped/state.json")" = "$s1" ] && [ ! -e "$TD.swapped/tmp" ]; } \
      || why+="($k) the task directory swapped to a $hv: exit $rs (want 1, refused: $want), moved task $([ -d "$TD.swapped" ] && echo present || echo absent): $(tail -1 "$W/swap-$hv.out" | cut -c1-120); "
    if [ -d "$TD.swapped" ]; then
      if [ -L "$TD" ]; then rm -f "$TD"; elif [ -d "$TD" ]; then rm -f "$TD/step.lock"; rmdir "$TD" 2>/dev/null || rm -rf "${TD:?}"; fi
      mv "$TD.swapped" "$TD"; jq 'del(.test_hooks)' "$TD/state.json" > "$W/st.json" && cat "$W/st.json" > "$TD/state.json"
    fi
  done
  if command -v strace > /dev/null; then
    (cd "$W" && strace -f -qq -o "$W/set.strace" -e trace=rename,renameat,renameat2 "${FT[@]}" set "$T" --budget 8) > "$W/set-trace.out" 2>&1; rg=$?
    { [ "$rg" = 0 ] && grep -qE "rename(at2?)?\(.*\.state\.json\.[0-9a-f]+\.tmp\".*state\.json\"" "$W/set.strace" \
      && [ "$(jq -r .budget "$TD/state.json")" = 8 ] && [ -z "$(find "$TD" -maxdepth 1 -name '.state.json.*' | head -1)" ]; } \
      || why+="(g) set: exit $rg, budget $(jq -r .budget "$TD/state.json" 2>/dev/null) (want 0, 8), renames [$(grep -c rename "$W/set.strace" 2>/dev/null)], left [$(find "$TD" -maxdepth 1 -name '.state.json.*' | head -1)]; "
    G=traced
  else G="SKIP (no strace)"; fi
  # (j) a step on a task that does not exist: refused before any scratch directory is made
  NT="$T-none"
  if command -v strace > /dev/null; then
    (cd "$W" && strace -f -qq -o "$W/none.strace" -e trace=mkdir,mkdirat "${FT[@]}" audit "$NT") > "$W/none.out" 2>&1; rn=$?
    mk=$(grep -c 'tmp/audit\.' "$W/none.strace")
  else (cd "$W" && "${FT[@]}" audit "$NT") > "$W/none.out" 2>&1; rn=$?; mk=0; fi
  { [ "$rn" = 1 ] && grep -q "no task $NT; run init first" "$W/none.out" && [ ! -e "$FV_ROOT/tasks/$NT" ] && [ "$mk" = 0 ]; } \
    || why+="(j) a step on a task that does not exist: exit $rn (want 1, no task), $mk scratch directories made (want 0): $(tail -1 "$W/none.out" | cut -c1-120); "
  # (k) Task.save: the mode kept, UTF-8, nothing left by a failed save
  sv=$(cd "$W" && python3 -I -B - "$ROOT/scripts/formal_task.py" "$T" 2> "$W/save.err" <<'PY'
import importlib.util, os, stat, sys
sp = importlib.util.spec_from_file_location("ft", sys.argv[1]); ft = importlib.util.module_from_spec(sp); sp.loader.exec_module(ft)
t = ft.Task(sys.argv[2]); f = t.file; keep = f.read_bytes(); mode0 = stat.S_IMODE(os.stat(f).st_mode)
st = t.load(); st["c145_note"] = "naïve — ✓"; os.chmod(f, 0o640)
t.save(st); raw = f.read_bytes(); out = []
m = stat.S_IMODE(os.stat(f).st_mode)
out.append("mode:" + ("ok" if m == 0o640 else oct(m)))
out.append("utf8:" + ("ok" if "naïve — ✓".encode("utf-8") in raw else "escaped"))
real = os.replace
def fail(a, b): raise OSError(5, "c145: the rename fails")
os.replace = fail
try:
    t.save(dict(st, c145_note="second")); out.append("failed-save:no-error")
except OSError:
    left = [x for x in os.listdir(t.dir) if x.startswith(".state.json.")]
    out.append("failed-save:" + ("ok" if not left and f.read_bytes() == raw else f"left{left}"))
os.replace = real
f.write_bytes(keep); os.chmod(f, mode0)
print(" ".join(out))
PY
)
  [ "$sv" = "mode:ok utf8:ok failed-save:ok" ] || why+="(k) Task.save: [$sv] $(tail -1 "$W/save.err" | cut -c1-160); "
  find "$TD" -maxdepth 1 -name '.state.json.*' -delete 2>/dev/null
fi
if [ -z "$why" ]; then
  echo "c145_task_concurrency OK during a running audit: status and set leave its scratch in place, a second audit is refused (exit 4) and starts nothing, the audit ends COUPLE with PASS; afterwards no scratch, the lock free; init of $BAD refused; with the lock held, couple through a symbolic link refused, nothing changed; set through it refused; a hard-linked or FIFO step lock refused, the other file unchanged; a linked FV_ROOT/tasks refused; (g) set replaces state.json by a rename ($G); (h) a link and (i) another directory swapped in after the checks: refused"
else
  echo "c145_task_concurrency WRONG ${why% } (see $W)"; exit 1
fi
