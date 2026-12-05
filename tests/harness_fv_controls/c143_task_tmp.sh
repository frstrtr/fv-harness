#!/usr/bin/env bash
# c143_task_tmp.sh OUTDIR — control c143: the task cycle (scripts/formal_task.py) writes nothing outside FV_ROOT and the
# task's project, whatever TMPDIR the caller sets. Two tasks on copies of the conservation fixture, every step run with
# TMPDIR pointing at a decoy directory:
#   (i)  init, spec-lock, decompose, discharge and couple under strace -f -y (audit without: its sudo netns step cannot
#        be traced); LeakSanitizer reports false leaks under ptrace, so this COUPLE ends CPP_BUGFIX by design;
#   (ii) the same steps without strace to COUPLE PASS, then CLOSE under strace (CLOSED, or REHEARSED in a rehearsal);
#   and the task-less command tree (CLOSE's tree record of a project) under strace.
# Each trace is read by tests/harness_fv_controls/writes_outside.py with FV_ROOT and this control's directory allowed:
# 0 writes outside, 0 UNKNOWN, 0 relative paths with an unknown cwd (bwrap's private mounts and setup are listed as JAIL
# and allowed). No successful syscall names the decoy, no step leaves its scratch directory TASK/tmp behind, and
# FV_ROOT/tmp (the scratch of init and tree) holds nothing afterwards.
# AUDIT's own temporary files are control c136's (gate inner.env TMPDIR = audit-1/tmp). SKIP without strace.
# Red (v0.4.0 at 82e9d42): spec_lock.sh's mktemp files in /tmp (spec-lock, decompose, close), CLOSE's and tree's
# temporary directories (the lock copies for the signature check, the git index) in the caller's TMPDIR, the decoy.
# Prints one line "c143_task_tmp OK|WRONG|SKIP ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$ROOT/scripts/lib.sh"
OUT="$1"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c143.XXXX")" && pwd); why=""
command -v strace > /dev/null || { echo "c143_task_tmp SKIP strace not installed"; exit 0; }
FT=(python3 -I "$ROOT/scripts/formal_task.py")
ST=(strace -f -qq -y -s 4096 -e trace=execve,execveat,open,openat,openat2,creat,mknod,mknodat,bind,mkdir,mkdirat,rename,renameat,renameat2,link,linkat,symlink,symlinkat,unlink,unlinkat,truncate,rmdir,chdir,fchdir,clone,clone3,fork,vfork)
DECOY="$W/decoy"; mkdir -m 700 "$DECOY"; mkdir -p "$W/strace"
CLOSED_STATE=CLOSED; [ -n "${FV_TEST_HOOK_REHEARSAL_KEY:-}" ] && CLOSED_STATE=REHEARSED
ID="c143-$(basename "$W" | tr -c 'A-Za-z0-9\n' '-')"
step() { # step TASK LABEL TRACE(0|1) WANT_STATE: one formal_task step with the decoy TMPDIR; checks state and scratch
  local k="$1" l="$2" tr="$3" want="$4" rc st; shift 4; local t="$k$ID" sub="$1"; shift
  if [ "$tr" = 1 ]; then (cd "$W" && TMPDIR="$DECOY" "${ST[@]}" -o "$W/strace/$k-$l.txt" "${FT[@]}" "$sub" "$t" "$@") > "$W/$k-$l.out" 2>&1; rc=$?
  else (cd "$W" && TMPDIR="$DECOY" "${FT[@]}" "$sub" "$t" "$@") > "$W/$k-$l.out" 2>&1; rc=$?; fi
  st=$(jq -r .state "$FV_ROOT/tasks/$t/state.json" 2>/dev/null)
  [ "$st" = "$want" ] || why+="$k $l: exit $rc, state $st (want $want): $(tail -1 "$W/$k-$l.out" | cut -c1-160); "
  [ ! -e "$FV_ROOT/tasks/$t/tmp" ] || why+="$k $l: left $FV_ROOT/tasks/$t/tmp; "
}
for k in a b; do
  P="$W/$k"; cp -r "$ROOT/fixtures/conservation" "$P"; rm -rf "$P/.lake"; cp -r "$ROOT/fixtures/conservation_cpp" "$P-cpp"
  (cd "$P" && git init -q && git add -A && git -c user.name=c143 -c user.email=c143@localhost commit -qm c143)
  step "$k" init "$([ "$k" = a ] && echo 1 || echo 0)" SPEC_LOCK init --project "$P" --lock "$ROOT/locks/conservation.sha256" \
    --cmake-dir "$P-cpp/fuzz" --target diff_transfer --fuzz-runs 5000
done
(cd "$W" && TMPDIR="$DECOY" "${ST[@]}" -o "$W/strace/tree.txt" "${FT[@]}" tree "$W/a") > "$W/tree.out" 2>&1 \
  && jq -e '.content_tree | length > 0' "$W/tree.out" > /dev/null || why+="tree: $(tail -1 "$W/tree.out" | cut -c1-160); "
step a spec-lock 1 DECOMPOSE spec-lock; step a decompose 1 DISCHARGE decompose --by c143; step a discharge 1 AUDIT discharge
step a audit 0 COUPLE audit; step a couple 1 CPP_BUGFIX couple
step b spec-lock 0 DECOMPOSE spec-lock; step b decompose 0 DISCHARGE decompose --by c143; step b discharge 0 AUDIT discharge
step b audit 0 COUPLE audit; step b couple 0 CLOSE couple; step b close 1 "$CLOSED_STATE" close
traces=0; outside=""; jail=0
for f in "$W"/strace/*.txt; do
  [ -f "$f" ] || continue; traces=$((traces + 1))
  python3 -I "$ROOT/tests/harness_fv_controls/writes_outside.py" "$f" "$W" "$FV_ROOT" "$W" > "$f.outside" 2> "$f.summary" \
    || outside+="$(basename "$f" .txt): $(grep -v '^JAIL ' "$f.outside" | head -4 | tr '\n' ';' | cut -c1-300) "
  jail=$((jail + $(grep -c '^JAIL ' "$f.outside")))
done
[ "$traces" = 7 ] || why+="$traces traces (want 7); "
[ -z "$(find "$FV_ROOT/tmp" -mindepth 1 2>/dev/null | head -1)" ] || why+="FV_ROOT/tmp is not empty: $(find "$FV_ROOT/tmp" -mindepth 1 | head -3 | tr '\n' ' '); "
[ -z "$outside" ] || why+="writes outside FV_ROOT or UNKNOWN: $outside"
dec=$(grep -hE "\"$DECOY/" "$W"/strace/*.txt 2>/dev/null | grep -vcE '= -1 ')
[ "$dec" = 0 ] || why+="$dec successful syscall(s) on the decoy TMPDIR ($DECOY): $(grep -hE "\"$DECOY/" "$W"/strace/*.txt | grep -vE '= -1 ' | head -2 | cut -c1-160 | tr '\n' ';'); "
[ -z "$(find "$DECOY" -mindepth 1 | head -1)" ] || why+="the decoy TMPDIR is not empty; "
rm -rf "${FV_ROOT:?}/tasks/a$ID" "${FV_ROOT:?}/tasks/b$ID"   # this control's two tasks (b ends CLOSED), not kept in FV_ROOT
if [ -z "$why" ]; then
  echo "c143_task_tmp OK (i) init, spec-lock, decompose, discharge, couple, (ii) close and tree traced ($traces traces): 0 writes outside FV_ROOT, 0 UNKNOWN, $jail bwrap jail line(s); the caller's TMPDIR (a decoy) never used; no step left TASK/tmp; FV_ROOT/tmp empty"
else
  echo "c143_task_tmp WRONG ${why% } (see $W)"; exit 1
fi
