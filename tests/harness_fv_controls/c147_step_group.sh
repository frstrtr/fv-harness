#!/usr/bin/env bash
# c147_step_group.sh OUTDIR — control c147: a step's processes end with formal_task.py. One task on a copy of the
# conservation fixture, brought to AUDIT; then three times `formal_task.py audit` runs in the background and
# formal_task.py ALONE (its pid, not its group) is signalled:
#   (a) TERM and (b) KILL once the audit has reached its network-namespace stage (a descendant running
#       gate_inner.sh, under sudo and unshare); (c) KILL within 0.2 s of the start (before or while the step forks);
#   (d) KILL at the network-namespace stage of an audit run with the test hook FV_TEST_HOOK_STEP_ESCAPE=MARK: the step
#       has started a descendant in a session and process group of its own and orphaned it (double fork, setsid,
#       argv[0] fv-escape-MARK), as a daemonising tool, sudo's command or a sandbox with its own session can; it too
#       must be gone within 30 s. The hook is recorded (the task's "test_hooks" and history), and CLOSE then refuses
#       the task;
#   (e) KILL at the network-namespace stage sent to the step's own process (the second formal_task.py, FP's child),
#       not to formal_task.py: the caller-side process ends what the step left.
# In every case the step lock must never be free while a process of the step is alive (polled every 0.2 s); (c) logs
# whether its KILL came before or after the fork.
# After each, within 30 s (a hard bound): none of the descendants seen before the signal is alive (sudo's and its
# command's included, matched by pid and start time), no process names the task's audit run directory, the step's own
# process is gone, the step lock is free, and the task is still in AUDIT; then a step that is not legal in AUDIT is
# refused (exit 3) and leaves no TASK/tmp (a killed step's scratch is cleared by the next step). In (a) and (b) the
# step's process also led its own process group (no standard stream is a terminal: the audit runs with /dev/null and
# files; on a terminal the step stays in the caller's job, controls c155, c155b).
# Red (v0.4.1 before the step's process group): the gate goes on after formal_task.py is killed. Red variants of this
# formal_task.py: ending only the step's process group, not every descendant ((d)'s escaped descendant survives); no
# subreaper ((d)'s orphan is lost to the walk); v0.4.1's step group ((e): the step's processes go on, and the lock is
# free at once). Why the walk and not the group: a process group is not a step's property. A descendant can leave it
# (setsid, as in (d)), and a process that is not the step's own leader shares its caller's group, so a signal to "the
# group" from the wrong process reaches the caller (a red variant that did this from formal_task.py's side ended the
# control's own runner, 2026-12-09). The walk follows parent links from the step's own process, through a subreaper,
# and signals by pidfd. Prints one line "c147_step_group OK|WRONG ...". The task is removed at the end, and any process
# left by a red is ended.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$ROOT/scripts/lib.sh"
OUT="$1"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c147.XXXX")" && pwd); why=""
FT=(python3 -I "$ROOT/scripts/formal_task.py")
T="c147-$(basename "$W" | cut -d. -f2 | tr -c 'A-Za-z0-9\n' '-')"; TD="$FV_ROOT/tasks/$T"
P="$W/p"; cp -r "$ROOT/fixtures/conservation" "$P"; rm -rf "$P/.lake"; cp -r "$ROOT/fixtures/conservation_cpp" "$P-cpp"
(cd "$P" && git init -q && git add -A && git -c user.name=c147 -c user.email=c147@localhost commit -qm c147)
procs() { # procs PATTERN: pids (other than this lookup) whose command line contains PATTERN
  python3 -I - "$1" <<'PY'
import os, sys
pat, me = sys.argv[1].encode(), os.getpid()
out = []
for d in os.listdir("/proc"):
    if d.isdigit() and int(d) != me:
        try:
            if pat in open(f"/proc/{d}/cmdline", "rb").read():
                out.append(d)
        except OSError:
            pass
print(" ".join(out))
PY
}
desc() { # desc PID: "pid:starttime" of every descendant of PID (walking /proc/<pid>/task/*/children)
  python3 -I - "$1" <<'PY'
import os, sys
out, todo = [], [int(sys.argv[1])]
while todo:
    p = todo.pop()
    try:
        tasks = os.listdir(f"/proc/{p}/task")
    except OSError:
        continue
    for t in tasks:
        try:
            kids = open(f"/proc/{p}/task/{t}/children").read().split()
        except OSError:
            continue
        for k in kids:
            try:
                st = open(f"/proc/{k}/stat").read().rsplit(")", 1)[1].split()[19]
            except OSError:
                continue
            out.append(f"{k}:{st}"); todo.append(int(k))
print(" ".join(out))
PY
}
alive() { # alive "pid:start ...": those still alive with the same start time
  local x p t r=""; for x in $1; do p=${x%%:*} t=${x#*:}
    [ "$(cut -d' ' -f22 "/proc/$p/stat" 2>/dev/null)" = "$t" ] && r+=" $p"; done; echo "${r# }"; }
cmdof() { local p; for p in $1; do tr '\0' ' ' 2>/dev/null < "/proc/$p/cmdline" | cut -c1-70 | tr -d '\n'; echo -n "; "; done | head -c 400; }
cmdall() { local p; for p in $1; do tr '\0' ' ' 2>/dev/null < "/proc/$p/cmdline"; echo; done; }   # whole command lines
SNAPS=""
MARK="c147esc-$(basename "$W" | cut -d. -f2 | tr -c 'A-Za-z0-9\n' '-')"
cleanup() { local left; left="$(procs "$TD/audit-") $(alive "$SNAPS") $(procs "fv-escape-$MARK")"; [ -z "${left// /}" ] || kill -KILL $left 2>/dev/null; rm -rf "${TD:?}"; }
trap cleanup EXIT
st() { jq -r .state "$TD/state.json" 2>/dev/null; }
step() { local c="$1" want="$2"; shift 2
  (cd "$W" && "${FT[@]}" "$c" "$T" "$@") > "$W/$c.out" 2>&1
  [ "$(st)" = "$want" ] || why+="setup $c: state $(st) (want $want): $(tail -1 "$W/$c.out" | cut -c1-160); "; }
(cd "$W" && "${FT[@]}" init "$T" --project "$P" --lock "$ROOT/locks/conservation.sha256" --cmake-dir "$P-cpp/fuzz" \
  --target diff_transfer --fuzz-runs 5000) > "$W/init.out" 2>&1
step spec-lock DECOMPOSE; step decompose DISCHARGE --by c147; step discharge AUDIT
lockfree() { python3 -I -c 'import fcntl, os, sys; fd = os.open(sys.argv[1], os.O_RDWR); fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)' "$TD/step.lock" 2> /dev/null; }
res=""
setup="$why"
for case in a:TERM b:KILL c:KILL d:KILL e:KILL; do
  [ -z "$setup" ] || break
  k=${case%%:*} sig=${case#*:} esc=""; [ "$k" = d ] && esc="$MARK"
  [ "$(st)" = AUDIT ] || { why+="($k) not run: the task is in $(st), not AUDIT; "; continue; }
  if [ -n "$esc" ]; then (cd "$W" && exec env FV_TEST_HOOK_STEP_ESCAPE="$esc" "${FT[@]}" audit "$T") < /dev/null > "$W/audit-$k.out" 2>&1 & FP=$!
  else (cd "$W" && exec "${FT[@]}" audit "$T") < /dev/null > "$W/audit-$k.out" 2>&1 & FP=$!; fi
  snap="" leader="" lpg=""
  if [ "$k" = c ]; then
    sleep 0.1
  else
    for _ in $(seq 1200); do   # up to 10 min for the network-namespace stage
      snap=$(desc "$FP"); [ -n "$snap" ] && grep -q gate_inner.sh <<< "$(cmdall "$(alive "$snap")")" && break
      kill -0 "$FP" 2>/dev/null || break; sleep 0.5
    done
    if ! grep -q gate_inner.sh <<< "$(cmdall "$(alive "$snap")")"; then why+="($k) the audit's network-namespace stage was not seen: $(tail -1 "$W/audit-$k.out" | cut -c1-120); "; kill -KILL "$FP" 2>/dev/null; wait "$FP" 2>/dev/null; continue; fi
    sleep 2; snap=$(desc "$FP"); SNAPS+=" $snap"
    if [ "$k" = d ]; then
      escp=$(procs "fv-escape-$MARK")
      if [ -z "$escp" ]; then why+="(d) the escape hook started no descendant (fv-escape-$MARK); "
      else
        epg=$(ps -o pgid= -p "${escp%% *}" | tr -d ' '); esid=$(ps -o sid= -p "${escp%% *}" | tr -d ' ')
        [ "$epg" != "$(ps -o pgid= -p "$(ps -o pid= --ppid "$FP" | head -1 | tr -d ' ')" | tr -d ' ')" ] || why+="(d) the escaped descendant is still in the step's process group; "
        snap+=" $(for p in $escp; do echo -n "$p:$(cut -d' ' -f22 "/proc/$p/stat") "; done)"; SNAPS+=" $snap"
      fi
    fi
    leader=$(ps -o pid= --ppid "$FP" | head -1 | tr -d ' '); lpg=$(ps -o pgid= -p "${leader:-0}" 2>/dev/null | tr -d ' ')
  fi
  if [ "$k" = c ]; then   # did the KILL land before or after the fork? (the step's process, if any, is FP's child)
    ps -o pid=,pgid=,args= --ppid "$FP" > "$W/c-ppid.txt" 2>&1; cfork=$([ -s "$W/c-ppid.txt" ] && echo "after the fork" || echo "before the fork")
  fi
  if [ "$k" = e ]; then kill -"$sig" "$leader"; else kill -"$sig" "$FP"; fi   # (e): the step's own process, not FP
  wait "$FP" 2>/dev/null
  # Poll every 0.2 s for up to 30 s. The lock must never be free while a process of the step is alive (the order).
  left="" lk=held early=""; t0=$(date +%s)
  while :; do
    left="$(alive "$snap") $(procs "$TD/audit-")"; left=$(tr ' ' '\n' <<< "$left" | sort -u | tr '\n' ' '); left=${left# }; left=${left% }
    lockfree && lk=free || lk=held
    [ "$lk" = free ] && [ -n "$left" ] && [ -z "$early" ] && early="$left"
    [ -z "$left" ] && [ "$lk" = free ] && break
    [ $(( $(date +%s) - t0 )) -ge 30 ] && break; sleep 0.2
  done
  [ -z "$early" ] || why+="($k, $sig) the step lock was free while $(wc -w <<< "$early") process(es) of the step were alive: $(cmdof "$early"); "
  [ -z "$left" ] || why+="($k, $sig) $(wc -w <<< "$left") process(es) of the step alive 30 s after formal_task.py was killed: $(cmdof "$left"); "
  [ "$lk" = free ] || why+="($k, $sig) the step lock is still held 30 s after formal_task.py was killed$( [ -n "$leader" ] && echo "; the step's process $leader: $(cut -d' ' -f3 "/proc/$leader/stat" 2>/dev/null || echo gone)"); "
  [ "$(st)" = AUDIT ] || why+="($k, $sig) state $(st) (want AUDIT: the killed step records nothing); "
  if [ "$k" != c ]; then
    [ -n "$leader" ] && [ "$leader" = "$lpg" ] || why+="($k) the step's process ($leader) did not lead its own process group (pgid $lpg); "
  fi
  if [ "$k" = d ]; then   # the hook is recorded, and CLOSE refuses the task
    jq -e '(.test_hooks // []) | index("FV_TEST_HOOK_STEP_ESCAPE")' "$TD/state.json" > /dev/null || why+="(d) the hook is not in the task's test_hooks; "
    cp "$TD/state.json" "$W/state-before-close.json"; jq '.state = "CLOSE"' "$W/state-before-close.json" > "$TD/state.json"
    (cd "$W" && "${FT[@]}" close "$T") > "$W/close-d.out" 2>&1; rc=$?
    { [ "$rc" = 3 ] && grep -q "CLOSE refused: a step of this task ran with test hooks FV_TEST_HOOK_STEP_ESCAPE" "$W/close-d.out"; } \
      || why+="(d) CLOSE after the hook: exit $rc (want 3, refused): $(tail -1 "$W/close-d.out" | cut -c1-120); "
    cp "$W/state-before-close.json" "$TD/state.json"
  fi
  (cd "$W" && "${FT[@]}" decompose "$T" --by c147) > "$W/next-$k.out" 2>&1; rn=$?
  { [ "$rn" = 3 ] && [ ! -e "$TD/tmp" ] && [ "$(st)" = AUDIT ]; } || why+="($k) the next step: exit $rn (want 3), TASK/tmp $([ -e "$TD/tmp" ] && echo left || echo gone), state $(st); "
  res+="($k) $sig$([ "$k" = e ] && echo " to the step's own process")$([ "$k" = c ] && echo " ($cfork)"): nothing left, "
  [ -z "$left" ] || kill -KILL $left 2>/dev/null
done
if [ -z "$why" ]; then
  echo "c147_step_group OK formal_task.py alone killed during an audit, (a) TERM and (b) KILL at the network-namespace stage, (c) KILL at the start, (d) KILL with an orphaned descendant that left the session (test hook), (e) KILL to the step's own process: within 30 s no descendant (sudo's, its command's and the escaped one included) and no process of the run left, the step lock free (never while one was alive), the task still in AUDIT, the next step clears TASK/tmp; the step led its own process group; the hook is recorded and CLOSE refuses the task [${res%, }]"
else
  echo "c147_step_group WRONG ${why% } (see $W)"; exit 1
fi
