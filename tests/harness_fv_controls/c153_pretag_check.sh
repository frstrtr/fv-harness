#!/usr/bin/env bash
# c153_pretag_check.sh OUTDIR — control c153: scripts/pretag_check.sh on copies of this harness, each a fresh git
# repository of the deployed files (no network, nothing pushed):
#   (a) the tree as it is: exit 0, OK;
#   (b) a tracked file with the pre-tag marker (an unconfirmed statement): exit 1, NOT READY TO TAG;
#   (c) no evidence directory at all: exit 2 (nothing was checked, never OK);
#   (d) scripts/evidence_guard.py missing, so the guard cannot run: exit 2 (it did not complete; never "refused" or OK).
#   (An unreadable evidence file is a finding of the guard, exit 1: it fails closed.)
# Red (v0.4.1): (c) gives exit 0 OK, (d) exit 1. Prints one line "c153_pretag_check OK|WRONG ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$1"; mkdir -p "$OUT"
case "$(cd "$OUT" && pwd)/" in "$ROOT"/*) echo "c153_pretag_check WRONG OUTDIR is inside the harness (the copies would copy themselves)"; exit 1 ;; esac
W=$(cd "$(mktemp -d "$OUT/c153.XXXX")" && pwd); why=""
copy() { # copy NAME: a git repository holding the harness's files
  local d="$W/$1"; mkdir -p "$d"
  (cd "$ROOT" && tar -c --exclude=./.git --exclude=./config/hosts.env .) | tar -x -C "$d"
  (cd "$d" && git init -q && git add -A && git -c user.name=c153 -c user.email=c153@localhost commit -qm c153) || return 1
  echo "$d"
}
pc() { (cd "$1" && bash scripts/pretag_check.sh) > "$1.out" 2>&1; echo $?; }
a=$(copy a) || { echo "c153_pretag_check WRONG cannot make a copy"; exit 1; }
x=$(pc "$a"); [ "$x" = 0 ] && grep -qx 'pretag_check: OK' "$a.out" || why+="(a) the tree as it is: exit $x [$(tail -2 "$a.out" | tr '\n' ' ')]; "
b=$(copy b); printf '%s c153\n' "TO-CONFIRM""-BEFORE-TAG:" > "$b/c153-marker.txt"; (cd "$b" && git add c153-marker.txt && git -c user.name=c153 -c user.email=c153@localhost commit -qm m)
x=$(pc "$b"); [ "$x" = 1 ] && grep -q 'NOT READY TO TAG' "$b.out" || why+="(b) a marker: exit $x (want 1); "
c=$(copy c); rm -rf "$c"/tests/*/evidence; (cd "$c" && git add -A && git -c user.name=c153 -c user.email=c153@localhost commit -qm e)
x=$(pc "$c"); [ "$x" = 2 ] && grep -q 'no evidence directory' "$c.out" || why+="(c) no evidence directory: exit $x (want 2) [$(tail -1 "$c.out")]; "
d=$(copy d); rm -f "$d/scripts/evidence_guard.py"; (cd "$d" && git add -A && git -c user.name=c153 -c user.email=c153@localhost commit -qm g)
x=$(pc "$d"); [ "$x" = 2 ] && grep -q 'evidence_guard did not complete' "$d.out" || why+="(d) the guard missing: exit $x (want 2) [$(tail -1 "$d.out")]; "
if [ -z "$why" ]; then
  echo "c153_pretag_check OK (a) the tree: 0 OK; (b) a marker: 1; (c) no evidence directory: 2; (d) the guard missing: 2 (it did not complete)"
else echo "c153_pretag_check WRONG $why"; exit 1; fi
