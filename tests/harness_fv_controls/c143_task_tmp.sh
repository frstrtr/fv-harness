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
# and allowed). No successful syscall names the decoy, no step leaves its scratch directory TASK/tmp behind, and none of
# the scratch directories the traced commands made under FV_ROOT/tmp (init's and tree's; read from the traces) is left
# afterwards: other commands on the host may use FV_ROOT/tmp at the same time, so the check is the control's own.
# First, writes_outside.py itself, on synthetic traces: bwrap started by execveat (by path, by a name relative to a
# directory descriptor, by a descriptor with an empty path) whose jailed child writes to a private tmpfs must read as a
# jail write (exit 0); a program named bwrap that is not the pinned one (/usr/bin/bwrap) is no jail, and the same
# write counts as outside (exit 1). execve of the relative name "bwrap" is read against the tracked working directory:
# after chdir("/usr/bin") it is the pinned bwrap (a jail, exit 0); from /w it is /w/bwrap, no jail (exit 1).
# The real traces are read with the parser's own pinned path (/usr/bin/bwrap), not with whatever bwrap is first on
# PATH: on a host whose bwrap is elsewhere the jailed writes count as outside and the control is WRONG.
# AUDIT's own temporary files are control c136's (gate inner.env TMPDIR = audit-1/tmp). SKIP without strace.
# Red for the synthetic traces: writes_outside.py of v0.4.0 (execve only) lists the jailed writes as outside; that of
# v0.4.1 misses the relative name and takes the other bwrap for a jail (also for the two execve traces: e is listed
# as outside, f as a jail).
# Red (v0.4.0 at a34246a): spec_lock.sh's mktemp files in /tmp (spec-lock, decompose, close), CLOSE's and tree's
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
mkdir -p "$W/parser"   # writes_outside.py and execveat, on two synthetic traces (no strace needed)
cat > "$W/parser/a.txt" <<'TR'
100 execveat(AT_FDCWD</w>, "/usr/bin/bwrap", ["bwrap", "--tmpfs", "/scratch", "--", "/bin/true"], 0x7ffd /* 3 vars */, 0) = 0
100 clone(child_stack=NULL, flags=CLONE_NEWNS|SIGCHLD) = 101
101 execve("/bin/true", ["true"], 0x7ffd /* 3 vars */) = 0
101 openat(AT_FDCWD</>, "/scratch/out.txt", O_WRONLY|O_CREAT|O_TRUNC, 0644) = 3</scratch/out.txt>
TR
sed 's|execveat(AT_FDCWD</w>, "/usr/bin/bwrap"|execveat(3</usr/bin/bwrap>, ""|; s|, 0) = 0$|, AT_EMPTY_PATH) = 0|' "$W/parser/a.txt" > "$W/parser/b.txt"
sed 's|execveat(AT_FDCWD</w>, "/usr/bin/bwrap"|execveat(4</usr/bin>, "bwrap"|' "$W/parser/a.txt" > "$W/parser/c.txt"   # a name relative to a directory descriptor
sed 's|execveat(AT_FDCWD</w>, "/usr/bin/bwrap", \(.*\), 0) = 0$|execve("/tmp/other/bwrap", \1) = 0|' "$W/parser/a.txt" > "$W/parser/d.txt"   # not the pinned bwrap
{ echo '100 chdir("/usr/bin") = 0'; sed 's|execveat(AT_FDCWD</w>, "/usr/bin/bwrap", \(.*\), 0) = 0$|execve("bwrap", \1) = 0|' "$W/parser/a.txt"; } > "$W/parser/e.txt"   # execve of a relative name, cwd /usr/bin
sed 's|execveat(AT_FDCWD</w>, "/usr/bin/bwrap", \(.*\), 0) = 0$|execve("bwrap", \1) = 0|' "$W/parser/a.txt" > "$W/parser/f.txt"   # the same name from /w: /w/bwrap, not the pinned one
grep -q '^100 execve("bwrap", \[' "$W/parser/e.txt" && grep -q '^100 execve("bwrap", \[' "$W/parser/f.txt" || why+="the synthetic execve traces were not made; "
for v in a b c d e f; do
  WO_BWRAP=/usr/bin/bwrap python3 -I "$ROOT/tests/harness_fv_controls/writes_outside.py" "$W/parser/$v.txt" /w /w > "$W/parser/$v.out" 2>&1; rp=$?
  if [ "$v" = d ] || [ "$v" = f ]; then   # another program named bwrap is no jail: its write counts as outside (exit 1)
    { [ "$rp" = 1 ] && grep -q '^1 /scratch/out.txt openat' "$W/parser/$v.out"; } \
      || why+="writes_outside.py on a program named bwrap that is not the pinned one: exit $rp (want 1, the write outside), $(grep -v '^#' "$W/parser/$v.out" | head -2 | tr '\n' ';'); "
  else
    { [ "$rp" = 0 ] && grep -q '^JAIL pid 100: 1 /scratch/out.txt openat' "$W/parser/$v.out"; } \
      || why+="writes_outside.py on bwrap started by execveat ($v): exit $rp, $(grep -v '^#' "$W/parser/$v.out" | head -2 | tr '\n' ';'); "
  fi
done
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
mine=$(grep -hoE "mkdir(at)?\((AT_FDCWD(<[^>]*>)?, )?\"$FV_ROOT/tmp/[^\"/]+\"" "$W"/strace/*.txt 2>/dev/null | grep -oE "$FV_ROOT/tmp/[^\"/]+" | sort -u)
left=""; for d in $mine; do [ -e "$d" ] && left+="$d "; done
[ -n "$mine" ] || why+="no scratch directory under FV_ROOT/tmp seen in the traces (init and tree make one); "
[ -z "$left" ] || why+="scratch left under FV_ROOT/tmp by this control's commands: $left; "
[ -z "$outside" ] || why+="writes outside FV_ROOT or UNKNOWN: $outside"
dec=$(grep -hE "\"$DECOY/" "$W"/strace/*.txt 2>/dev/null | grep -vcE '= -1 ')
[ "$dec" = 0 ] || why+="$dec successful syscall(s) on the decoy TMPDIR ($DECOY): $(grep -hE "\"$DECOY/" "$W"/strace/*.txt | grep -vE '= -1 ' | head -2 | cut -c1-160 | tr '\n' ';'); "
[ -z "$(find "$DECOY" -mindepth 1 | head -1)" ] || why+="the decoy TMPDIR is not empty; "
rm -rf "${FV_ROOT:?}/tasks/a$ID" "${FV_ROOT:?}/tasks/b$ID"   # this control's two tasks (b ends CLOSED), not kept in FV_ROOT
if [ -z "$why" ]; then
  echo "c143_task_tmp OK (i) init, spec-lock, decompose, discharge, couple, (ii) close and tree traced ($traces traces): 0 writes outside FV_ROOT, 0 UNKNOWN, $jail bwrap jail line(s); the caller's TMPDIR (a decoy) never used; no step left TASK/tmp; its $(wc -w <<< "$mine") scratch directories under FV_ROOT/tmp gone; writes_outside.py reads bwrap started by execveat, or by execve of a relative name from /usr/bin, as a jail, and no other program named bwrap"
else
  echo "c143_task_tmp WRONG ${why% } (see $W)"; exit 1
fi
