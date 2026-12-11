#!/usr/bin/env bash
# c155_tty_job.sh OUTDIR — controls c155 and c155b: a step started on a terminal stays in the caller's job. Each case
# runs under a pseudo-terminal (util-linux script) with `stty tostop`, every step capped at 60 s; tasks on copies of
# the conservation fixture.
#   c155 (a) a step in the foreground (spec-lock, which writes to the terminal): it completes within the cap, the task
#        moves on; (c) an audit in the foreground: INT to the foreground process group once the audit has reached its
#        network-namespace stage: within 30 s no process of the audit run is left, the step lock is free, the task is
#        still in AUDIT. The INT goes to one process group only, and only to the test's own: the target is the process
#        group of the caller-side formal_task.py of that audit (found by its argv: python3, formal_task.py, "audit", the
#        task; its parent is not a formal_task.py), and it is signalled only if that group's session differs from the
#        control's own session (script(1) starts the step in a new session on its pseudo-terminal, so the runner's and the
#        control's groups, which are in the control's session, can never be the target), and the group differs from the
#        control's own group.
#   c155b (b) the step started as a background job of a job-control shell (set -m) on that terminal: after 8 s `jobs -l`
#        shows the job Stopped (tty output), not Running; then `stty -tostop` and `kill -CONT %1`: it completes (exit 0)
#        and the step lock is free.
# Red (49db01a, the step's child in a process group of its own): (a) the child stops on the terminal (state T) and the
# step runs into the cap; (b) `jobs -l` shows the job Running while the child is stopped, and it never completes.
# Prints "c155_tty_foreground OK|WRONG ..." and "c155b_tty_background OK|WRONG ...". The tasks are removed at the end,
# and any process left by a red is ended.
set -uo pipefail
. "$(dirname "$0")/lib_sig.sh"; sig_start c155_tty_foreground c155b_tty_background
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$ROOT/scripts/lib.sh"
OUT="$1"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c155.XXXX")" && pwd)
command -v script > /dev/null || { echo "c155_tty_foreground SKIP util-linux script is not installed"; echo "c155b_tty_background SKIP util-linux script is not installed"; exit 0; }
FTS="python3 -I $ROOT/scripts/formal_task.py"
id=$(basename "$W" | cut -d. -f2 | tr -c 'A-Za-z0-9\n' '-'); T="c155-$id"; T2="c155b-$id"
P="$W/p"; cp -r "$ROOT/fixtures/conservation" "$P"; rm -rf "$P/.lake"; cp -r "$ROOT/fixtures/conservation_cpp" "$P-cpp"
(cd "$P" && git init -q && git add -A && git -c user.name=c155 -c user.email=c155@localhost commit -qm c155)
procs() { # procs PATTERN: pids (other than this lookup) whose command line contains PATTERN
  python3 -I - "$1" <<'PY'
import os, sys
pat, me = sys.argv[1].encode(), os.getpid()
out = []
for d in os.listdir("/proc"):
    if d.isdigit() and int(d) != me:
        try:
            if pat in open(f"/proc/{d}/cmdline", "rb").read().replace(b"\0", b" "):
                out.append(d)
        except OSError:
            pass
print(" ".join(out))
PY
}
cleanup() { local left; left="$(procs " $T") $(procs " $T2") $(procs "$FV_ROOT/tasks/$T/audit-")"; [ -z "${left// /}" ] || kill -KILL $left 2>/dev/null
  rm -rf "${FV_ROOT:?}/tasks/${T:?}" "${FV_ROOT:?}/tasks/${T2:?}"; }
trap cleanup EXIT
st() { jq -r .state "$FV_ROOT/tasks/$1/state.json" 2>/dev/null; }
lockfree() { python3 -I -c 'import fcntl, os, sys; fd = os.open(sys.argv[1], os.O_RDWR); fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)' "$FV_ROOT/tasks/$1/step.lock" 2> /dev/null; }
init() { (cd "$W" && $FTS init "$1" --project "$P" --lock "$ROOT/locks/conservation.sha256" --cmake-dir "$P-cpp/fuzz" \
  --target diff_transfer --fuzz-runs 5000) > "$W/init-$1.out" 2>&1; }
ftparent() { # ftparent TASK STEP: the caller-side formal_task.py of that step (argv[0] python3; its parent is not one)
  python3 -I - "$1" "$2" <<'PY'
import os, sys
task, step = sys.argv[1], sys.argv[2]
def argv(p):
    try:
        return open(f"/proc/{p}/cmdline", "rb").read().decode(errors="replace").split("\0")
    except OSError:
        return []
for d in os.listdir("/proc"):
    if not d.isdigit():
        continue
    a = argv(d)
    if a and a[0].endswith("python3") and any(x.endswith("formal_task.py") for x in a) and step in a and task in a:
        try:
            pp = open(f"/proc/{d}/stat").read().rsplit(")", 1)[1].split()[1]
        except OSError:
            continue
        if not any(x.endswith("formal_task.py") for x in argv(pp)):
            print(d); break
PY
}
tstat() { local p s r=""; for p in $(procs " $1"); do s=$(awk '{print $3}' "/proc/$p/stat" 2>/dev/null); r+="$p:$s "; done; echo "${r% }"; }
init "$T"; init "$T2"
fg_why="" bg_why=""
# (a) foreground spec-lock under tostop
timeout 60 script -qec "stty tostop; $FTS spec-lock $T" "$W/a.typescript" < /dev/null > /dev/null 2>&1; ra=$?
[ "$ra" = 0 ] && [ "$(st "$T")" = DECOMPOSE ] || fg_why+="(a) a foreground step under tostop: exit $ra$([ "$ra" = 124 ] && echo ' (the 60 s cap)'), state $(st "$T"), left [$(tstat "$T")]; "
cleanup_t() { local left; left="$(procs " $T")"; [ -z "${left// /}" ] || kill -KILL $left 2>/dev/null; }
cleanup_t
# (c) a foreground audit, INT to the foreground group at the network-namespace stage
if [ "$(st "$T")" = DECOMPOSE ]; then
  (cd "$W" && $FTS decompose "$T" --by c155 && $FTS discharge "$T") > "$W/setup.out" 2>&1
  if [ "$(st "$T")" = AUDIT ]; then
    env --default-signal=HUP,INT,QUIT script -qec "stty tostop; exec $FTS audit $T" "$W/c.typescript" < /dev/null > /dev/null 2>&1 & SP=$!
    t0=$(date +%s); fp=""
    while [ $(( $(date +%s) - t0 )) -lt 300 ]; do
      [ -n "$(procs "gate_inner.sh")" ] && [ -n "$(procs "$FV_ROOT/tasks/$T/audit-")" ] && fp=$(ftparent "$T" audit) && [ -n "$fp" ] && break
      sleep 0.5
    done
    if [ -z "$fp" ]; then fg_why+="(c) the audit did not reach its network-namespace stage in 300 s; "
    else
      pg=$(ps -o pgid= -p "$fp" | tr -d ' '); me=$(ps -o pgid= -p $$ | tr -d ' ')
      tsid=$(ps -o sid= -p "$fp" | tr -d ' '); mysid=$(ps -o sid= -p $$ | tr -d ' ')
      if [ -z "$pg" ] || [ "$pg" = "$me" ] || [ -z "$tsid" ] || [ "$tsid" = "$mysid" ]; then
        fg_why+="(c) refused to signal: the audit's group $pg (session $tsid) is not separate from the control's group $me (session $mysid); "
      else kill -INT -- "-$pg"; fi
      t0=$(date +%s); left="x"; lk=held
      while [ $(( $(date +%s) - t0 )) -lt 30 ]; do
        left=$(procs "$FV_ROOT/tasks/$T/audit-"); lockfree "$T" && lk=free || lk=held
        [ -z "$left" ] && [ "$lk" = free ] && break; sleep 0.5
      done
      [ -z "$left" ] && [ "$lk" = free ] && [ "$(st "$T")" = AUDIT ] \
        || fg_why+="(c) INT to the foreground group (pgid $pg) mid-audit: left [$left], lock $lk, state $(st "$T"); "
    fi
    kill "$SP" 2>/dev/null; wait "$SP" 2>/dev/null
  else fg_why+="(c) setup: state $(st "$T") (want AUDIT): $(tail -1 "$W/setup.out" | cut -c1-160); "; fi
fi
# (b) a background job of a job-control shell on the terminal
cat > "$W/b.sh" <<B
set -m
stty tostop
$FTS spec-lock $T2 &
sleep 8
jobs -l > "$W/b-jobs.txt" 2>&1
stty -tostop
kill -CONT %1
wait %1; echo "rc=\$?" > "$W/b-rc.txt"
B
timeout 60 script -qec "bash --norc --noprofile $W/b.sh" "$W/b.typescript" < /dev/null > /dev/null 2>&1; rb=$?
jl=$(tr '\n' ' ' < "$W/b-jobs.txt" 2>/dev/null | tr -s ' ' | cut -c1-200)
grep -q 'Stopped (tty output)' "$W/b-jobs.txt" 2>/dev/null && ! grep -q 'Running' "$W/b-jobs.txt" \
  || bg_why+="(b) jobs -l after 8 s: [$jl] (want Stopped (tty output)), children [$(tstat "$T2")]; "
[ "$(cat "$W/b-rc.txt" 2>/dev/null)" = rc=0 ] && [ "$(st "$T2")" = DECOMPOSE ] && lockfree "$T2" \
  || bg_why+="(b) after stty -tostop and kill -CONT: $(cat "$W/b-rc.txt" 2>/dev/null || echo 'no exit (never completed)'), script exit $rb, state $(st "$T2"); "
if [ -z "$fg_why" ]; then echo "c155_tty_foreground OK (a) a foreground step under stty tostop completes; (c) INT to the foreground group mid-audit: nothing of the run left within 30 s, the lock free, the task in AUDIT"
else echo "c155_tty_foreground WRONG $fg_why"; fi
if [ -z "$bg_why" ]; then echo "c155b_tty_background OK (b) a background step under tostop: jobs -l shows Stopped (tty output); resumed with -tostop it completes and frees the lock"
else echo "c155b_tty_background WRONG $bg_why"; fi
[ -z "$fg_why$bg_why" ]
