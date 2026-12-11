#!/usr/bin/env bash
# c149_signal_ignore.sh OUTDIR — control c149: TERM, INT and HUP that were ignored when formal_task.py started stay
# ignored (nohup; a background job of a non-interactive script). One task on a copy of the conservation fixture,
# brought to AUDIT; `formal_task.py audit` is started with HUP, INT and TERM ignored (as `nohup`, a script's background
# job, or a caller that ignores TERM leave them), and at the audit's network-namespace stage HUP, INT and then TERM are
# sent to formal_task.py and to the step's own process (which must exist then: WRONG otherwise): the audit ends as it
# would alone (exit 0, the task in COUPLE, its verdict PASS). TERM when it was not ignored, and the death of
# formal_task.py while TERM is ignored, are control c147's ((a), (f)).
# Red (v0.4.1): the step installed its handlers over an ignored HUP, so the hangup ends the audit (exit 129). Red for
# TERM: this formal_task.py handling TERM whether or not it was ignored at the start (exit 143; red-v042.txt).
# Prints one line "c149_signal_ignore OK|WRONG ...". The task is removed at the end.
set -uo pipefail
. "$(dirname "$0")/lib_sig.sh"; sig_start c149_signal_ignore
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$ROOT/scripts/lib.sh"
OUT="$1"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c149.XXXX")" && pwd); why=""
FT=(python3 -I "$ROOT/scripts/formal_task.py")
T="c149-$(basename "$W" | cut -d. -f2 | tr -c 'A-Za-z0-9\n' '-')"; TD="$FV_ROOT/tasks/$T"
P="$W/p"; cp -r "$ROOT/fixtures/conservation" "$P"; rm -rf "$P/.lake"; cp -r "$ROOT/fixtures/conservation_cpp" "$P-cpp"
(cd "$P" && git init -q && git add -A && git -c user.name=c149 -c user.email=c149@localhost commit -qm c149)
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
cleanup() { local left; left="$(procs "$TD/audit-")"; [ -z "${left// /}" ] || kill -KILL $left 2>/dev/null; rm -rf "${TD:?}"; }
trap cleanup EXIT
st() { jq -r .state "$TD/state.json" 2>/dev/null; }
step() { local c="$1" want="$2"; shift 2
  (cd "$W" && "${FT[@]}" "$c" "$T" "$@") > "$W/$c.out" 2>&1
  [ "$(st)" = "$want" ] || why+="setup $c: state $(st) (want $want): $(tail -1 "$W/$c.out" | cut -c1-160); "; }
(cd "$W" && "${FT[@]}" init "$T" --project "$P" --lock "$ROOT/locks/conservation.sha256" --cmake-dir "$P-cpp/fuzz" \
  --target diff_transfer --fuzz-runs 5000) > "$W/init.out" 2>&1
step spec-lock DECOMPOSE; step decompose DISCHARGE --by c149; step discharge AUDIT
if [ -z "$why" ]; then
  # formal_task.py started with HUP, INT and TERM ignored (an exec keeps an ignored disposition)
  (cd "$W" && exec env --default-signal=HUP,INT,QUIT python3 -I -c 'import os, signal, sys
signal.signal(signal.SIGHUP, signal.SIG_IGN); signal.signal(signal.SIGINT, signal.SIG_IGN); signal.signal(signal.SIGTERM, signal.SIG_IGN)
os.execv(sys.executable, [sys.executable] + sys.argv[1:])' -I "$ROOT/scripts/formal_task.py" audit "$T") < /dev/null > "$W/audit.out" 2>&1 & FP=$!
  seen=""; for _ in $(seq 1200); do
    snap=$(desc "$FP"); grep -q gate_inner.sh <<< "$(cmdall "$(alive "$snap")")" && { seen=1; break; }
    kill -0 "$FP" 2>/dev/null || break; sleep 0.5
  done
  if [ -z "$seen" ]; then why+="the audit's network-namespace stage was not seen: $(tail -1 "$W/audit.out" | cut -c1-120); "
  else
    child=$(ps -o pid= --ppid "$FP" | head -1 | tr -d ' ')
    [ -n "$child" ] || why+="the step's own process (formal_task.py's child) was not found: no signal reached it; "
    for sig in HUP INT TERM; do kill -"$sig" "$FP" 2>/dev/null; [ -n "$child" ] && kill -"$sig" "$child" 2>/dev/null; sleep 1; done
  fi
  wait "$FP"; ra=$?
  { [ "$ra" = 0 ] && [ "$(st)" = COUPLE ] && [ "$(jq -r .verdict "$TD/audit-1/verdict.json" 2>/dev/null)" = PASS ]; } \
    || why+="the audit with HUP, INT and TERM ignored, sent HUP, INT and TERM: exit $ra, state $(st), verdict $(jq -r .verdict "$TD/audit-1/verdict.json" 2>/dev/null) (want 0, COUPLE, PASS): $(tail -1 "$W/audit.out" | cut -c1-120); "
fi
if [ -z "$why" ]; then
  echo "c149_signal_ignore OK formal_task.py started with HUP, INT and TERM ignored; HUP, INT and TERM sent to it and to the step's own process at the network-namespace stage: the audit ran on and ended COUPLE with PASS"
else
  echo "c149_signal_ignore WRONG ${why% } (see $W)"; exit 1
fi
