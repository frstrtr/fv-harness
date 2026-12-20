#!/usr/bin/env bash
# c147_step_group.sh OUTDIR — control c147: a step's processes end with formal_task.py. One task on a copy of the
# conservation fixture, brought to AUDIT; then three times `formal_task.py audit` runs in the background and
# formal_task.py ALONE (its pid, not its group) is signalled:
#   (a) TERM and (b) KILL once the audit has reached its network-namespace stage (a descendant running
#       gate_inner.sh, under sudo and unshare); (c) KILL as soon as the step's own process exists (formal_task.py's
#       child, polled every 10 ms: right after the fork, before or while the step sets itself up);
#   (d) KILL at the network-namespace stage of an audit run with the test hook FV_TEST_HOOK_STEP_ESCAPE=MARK: the step
#       has started a descendant in a session and process group of its own and orphaned it (double fork, setsid,
#       argv[0] fv-escape-MARK), as a daemonising tool, sudo's command or a sandbox with its own session can; it too
#       must be gone within 30 s. The hook is recorded (the task's "test_hooks" and history), and CLOSE then refuses
#       the task;
#   (e) KILL at the network-namespace stage sent to the step's own process (the second formal_task.py, FP's child),
#       not to formal_task.py: the caller-side process ends what the step left;
#   (f) KILL at the network-namespace stage of an audit started with TERM ignored (as a caller that ignores TERM
#       leaves it): the step's parent-death signal is a real-time signal of its own, so the step still ends, and its
#       processes, which inherited the ignored TERM, are ended by KILL after the grace period.
# In every case the step lock must never be free while a process of the step is alive (polled every 0.2 s); in (c) the
# step's process must have been seen before the KILL (WRONG otherwise: nothing of the step group would be tested).
#   (g) formal_task.py's own functions, called on processes this control starts (no task): _signal_tree signals
#       through a pidfd and never by pid when a pidfd can be had; does not signal a process whose parent is not the
#       recorded one; signals by pid when pidfd_open fails with anything but "no such process" (ENOSYS here); does
#       nothing on "no such process"; _end_tree does not return 0 while a child is alive that the /proc walk does not
#       show (the walk made empty), and ends a child that ignores TERM by KILL after the grace period.
# After each, within 30 s (a hard bound): none of the descendants seen before the signal is alive (sudo's and its
# command's included, matched by pid and start time), no process names the task's audit run directory, the step's own
# process is gone, the step lock is free, and the task is still in AUDIT; then a step that is not legal in AUDIT is
# refused (exit 3) and leaves no TASK/tmp (a killed step's scratch is cleared by the next step). In (a) and (b) the
# step's process also led its own process group (no standard stream is a terminal: the audit runs with /dev/null and
# files; on a terminal the step stays in the caller's job, controls c155, c155b).
# Red (v0.4.1 before the step's process group): the gate goes on after formal_task.py is killed. Red variants of this
# formal_task.py: ending only the step's process group, not every descendant ((d)'s escaped descendant survives); no
# subreaper ((d)'s orphan is lost to the walk); v0.4.1's step group ((e): the step's processes go on, and the lock is
# free at once); a parent-death signal of TERM, handled only when TERM was not ignored ((f): the step runs on); for
# (g): os.kill in place of the pidfd, no parent check, this formal_task.py before the ESRCH and ECHILD fixes
# (f1a6ed0: "nopidfd" and "emptywalk" fail). All in red-v042.txt. Why the walk and not the group: a process group is not a step's property. A descendant can leave it
# (setsid, as in (d)), and a process that is not the step's own leader shares its caller's group, so a signal to "the
# group" from the wrong process reaches the caller (a red variant that did this from formal_task.py's side ended the
# control's own runner, 2026-12-09). The walk follows parent links from the step's own process, through a subreaper,
# and signals by pidfd. Prints one line "c147_step_group OK|WRONG ...". The task is removed at the end, and any process
# left by a red is ended.
set -uo pipefail
. "$(dirname "$0")/lib_sig.sh"; sig_start c147_step_group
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
# (g) the step group's own functions, on processes of this control
unit=$(python3 -I -B - "$ROOT/scripts/formal_task.py" 2> "$W/unit.err" <<'PY'
import errno, importlib.util, os, signal, subprocess, sys, time
sp = importlib.util.spec_from_file_location("ft", sys.argv[1]); ft = importlib.util.module_from_spec(sp); sp.loader.exec_module(ft)
me, out = os.getpid(), []
calls = {"pidfd": 0, "kill": 0}
real_send, real_kill, real_open = signal.pidfd_send_signal, os.kill, os.pidfd_open
def send(fd, sig, *a): calls["pidfd"] += 1; return real_send(fd, sig, *a)
def kill(pid, sig): calls["kill"] += 1; return real_kill(pid, sig)
signal.pidfd_send_signal, os.kill = send, kill
def child(): return subprocess.Popen(["/bin/sleep", "600"])
def gone(p, t=5.0):
    try:
        p.wait(t); return True
    except subprocess.TimeoutExpired:
        return False
def end(p):   # this control's own clean-up: a child that is gone already (the defect under test ended it) is fine
    if p.poll() is None:
        try:
            real_kill(p.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
    p.wait()
def case(name, ok, note=""):
    out.append(f"{name}:{'ok' if ok else 'WRONG' + note}")
def running(name, p):   # the child must be running when the function under test is called; else a setup failure
    if p.poll() is None: return True
    out.append(f"{name}:SETUP(child pid {p.pid} not running before the call, exit {p.returncode})"); return False
def seen(p, t): return "gone" if gone(p, t) else "alive"
p = child()
if running("pidfd", p):
    ft._signal_tree([(p.pid, me)], signal.SIGTERM); g = seen(p, 5.0)
    case("pidfd", g == "gone" and calls == {"pidfd": 1, "kill": 0}, f"(child pid {p.pid} {g} 5 s after a TERM for its true parent; calls {calls})")
end(p)
calls.update(pidfd=0, kill=0); p = child()
if running("parent", p):
    ft._signal_tree([(p.pid, 1)], signal.SIGKILL); g = seen(p, 1.0)
    case("parent", g == "alive" and calls == {"pidfd": 0, "kill": 0}, f"(child pid {p.pid} {g} 1 s after a KILL recorded for parent 1, not its parent; calls {calls})")
end(p)
def nosys(pid, *a): raise OSError(errno.ENOSYS, "c147: no pidfd_open")
os.pidfd_open = nosys; calls.update(pidfd=0, kill=0); p = child()
if running("nopidfd", p):
    ft._signal_tree([(p.pid, me)], signal.SIGTERM); g = seen(p, 5.0)
    case("nopidfd", g == "gone" and calls == {"pidfd": 0, "kill": 1}, f"(child pid {p.pid} {g} 5 s after a TERM with pidfd_open failing ENOSYS; calls {calls})")
end(p)
def esrch(pid, *a): raise ProcessLookupError(errno.ESRCH, "c147: gone")
os.pidfd_open = esrch; calls.update(pidfd=0, kill=0); p = child()
if running("esrch", p):
    ft._signal_tree([(p.pid, me)], signal.SIGTERM); g = seen(p, 1.0)
    case("esrch", g == "alive" and calls == {"pidfd": 0, "kill": 0}, f"(child pid {p.pid} {g} 1 s after a TERM with pidfd_open reporting no such process; calls {calls})")
end(p)
os.pidfd_open = real_open
ft.STEP_GRACE = 0.5; walk = ft._descendants; ft._descendants = lambda root: []
p = child()
if running("emptywalk", p):
    t0 = time.monotonic(); n = ft._end_tree("c147 (g)"); dt = time.monotonic() - t0
    case("emptywalk", n >= 1 and dt >= 1.0, f"(returned {n} after {dt:.1f} s)")
end(p)
ft._descendants = walk
p = subprocess.Popen([sys.executable, "-I", "-c", "import signal, time; signal.signal(signal.SIGTERM, signal.SIG_IGN); print(1, flush=True); time.sleep(600)"], stdout=subprocess.PIPE)
p.stdout.read(1)
if running("termignored", p):
    t0 = time.monotonic(); n = ft._end_tree("c147 (g)"); dt = time.monotonic() - t0
    alive = p.poll() is None
    case("termignored", n == 0 and not alive and dt >= 0.5, f"(returned {n} after {dt:.1f} s, child pid {p.pid} {'alive' if alive else 'gone'})")
end(p)
print(" ".join(out))
PY
); urc=$?
# A crash of this control's own code, or a child not running before a call, is a setup failure (ERROR), never WRONG.
gsetup=""
# The six cases, counted by their tags (a WRONG note holds spaces): pidfd parent nopidfd esrch emptywalk termignored.
ncase=$(grep -oE '(^| )(pidfd|parent|nopidfd|esrch|emptywalk|termignored):(ok|WRONG|SETUP)' <<< "$unit" | wc -l)
if [ $urc -ne 0 ] || [ "$ncase" != 6 ] || grep -q ':SETUP(' <<< "$unit"; then
  gsetup="(g) setup: the check of the step group's functions did not complete (exit $urc, $ncase of 6 cases) [$(tr ' ' '\n' <<< "$unit" | grep ':SETUP(' | head -2 | tr '\n' ' ' | cut -c1-240)]; its stderr: $W/unit.err"
elif [ "$unit" != "pidfd:ok parent:ok nopidfd:ok esrch:ok emptywalk:ok termignored:ok" ]; then why+="(g) the step group's functions: [$unit]; "; fi
res=""
setup=""; [ -z "$(grep -v '^(g)' <<< "$why")" ] || setup="$why"
for case in a:TERM b:KILL c:KILL d:KILL e:KILL f:KILL; do
  [ -z "$setup" ] || break
  k=${case%%:*} sig=${case#*:} esc=""; [ "$k" = d ] && esc="$MARK"
  [ "$(st)" = AUDIT ] || { why+="($k) not run: the task is in $(st), not AUDIT; "; continue; }
  if [ -n "$esc" ]; then (cd "$W" && exec env --default-signal=HUP,INT,QUIT FV_TEST_HOOK_STEP_ESCAPE="$esc" "${FT[@]}" audit "$T") < /dev/null > "$W/audit-$k.out" 2>&1 & FP=$!
  elif [ "$k" = f ]; then (cd "$W" && exec env --default-signal=HUP,INT,QUIT python3 -I -c 'import os, signal, sys
signal.signal(signal.SIGTERM, signal.SIG_IGN)
os.execv(sys.executable, [sys.executable] + sys.argv[1:])' -I "$ROOT/scripts/formal_task.py" audit "$T") < /dev/null > "$W/audit-$k.out" 2>&1 & FP=$!
  else (cd "$W" && exec env --default-signal=HUP,INT,QUIT "${FT[@]}" audit "$T") < /dev/null > "$W/audit-$k.out" 2>&1 & FP=$!; fi
  snap="" leader="" lpg=""
  if [ "$k" = c ]; then   # as soon as the step's own process exists (FP's child), for up to 5 s
    for _ in $(seq 500); do [ -n "$(ps -o pid= --ppid "$FP" 2>/dev/null)" ] && break; kill -0 "$FP" 2>/dev/null || break; sleep 0.01; done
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
    [ "$cfork" = "after the fork" ] || why+="(c) the step's process was not seen within 5 s of the start, so the KILL tested nothing of the step group; "
  fi
  if [ "$k" = f ]; then   # TERM really is ignored in formal_task.py and in the step's process
    for p in "$FP" "$leader"; do
      ign=$(sed -n 's/^SigIgn:[[:space:]]*//p' "/proc/$p/status" 2>/dev/null); [ $(( 0x${ign:-0} >> 14 & 1 )) = 1 ] || why+="(f) TERM is not ignored in process $p; "
    done
  fi
  if [ "$k" = e ]; then kill -"$sig" "$leader"; else kill -"$sig" "$FP"; fi   # (e): the step's own process, not FP
  wait "$FP" 2>/dev/null
  # Poll every 0.2 s for up to 30 s. The lock must never be free while a process of the step is alive (the order).
  left="" lk=held early=""; t0=$(date +%s)
  while :; do
    # The lock first, then the processes: a process still there after the lock was seen free outlived the lock (the
    # other order read a step that ended between the two reads as one that outlived it). A zombie is dead: it counts
    # only while its parent is a step process that is alive itself (not a zombie).
    lockfree && lk=free || lk=held
    left="$(alive "$snap") $(procs "$TD/audit-")"; left=$(tr ' ' '\n' <<< "$left" | sort -u | tr '\n' ' '); left=${left# }; left=${left% }
    if [ "$lk" = free ] && [ -n "$left" ] && [ -z "$early" ]; then
      live=""; zom=""
      for p in $left; do s2=$(sed 's/.*) //' "/proc/$p/stat" 2>/dev/null | cut -d' ' -f1,2); case "$s2" in "") ;; Z\ *) zom+="$p:${s2#Z } " ;; *) live+="$p " ;; esac; done
      for z in $zom; do case " $live " in *" ${z#*:} "*) live+="${z%%:*} " ;; esac; done
      live=${live% }; [ -z "$live" ] || early="$live"
    fi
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
  res+="($k) $sig$([ "$k" = e ] && echo " to the step's own process")$([ "$k" = c ] && echo " ($cfork)")$([ "$k" = f ] && echo " with TERM ignored"): nothing left, "
  [ -z "$left" ] || kill -KILL $left 2>/dev/null
done
if [ -n "$gsetup" ]; then
  echo "c147_step_group ERROR $gsetup${why:+; also: ${why% }}"; exit 2
elif [ -z "$why" ]; then
  echo "c147_step_group OK formal_task.py alone killed during an audit, (a) TERM and (b) KILL at the network-namespace stage, (c) KILL at the start, (d) KILL with an orphaned descendant that left the session (test hook), (e) KILL to the step's own process, (f) KILL with TERM ignored at the start: within 30 s no descendant (sudo's, its command's and the escaped one included) and no process of the run left, the step lock free (never while one was alive), the task still in AUDIT, the next step clears TASK/tmp; the step led its own process group; the hook is recorded and CLOSE refuses the task [${res%, }]; (g) _signal_tree and _end_tree on this control's own processes: [$unit]"
else
  echo "c147_step_group WRONG ${why% } (see $W)"; exit 1
fi
