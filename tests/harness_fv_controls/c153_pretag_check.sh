#!/usr/bin/env bash
# c153_pretag_check.sh OUTDIR — control c153: scripts/pretag_check.sh on copies of this harness, each a fresh git
# repository of the deployed files (no network, nothing pushed):
#   (a) the tree as it is: exit 0, OK;
#   (b) a tracked file with the pre-tag marker (an unconfirmed statement): exit 1, NOT READY TO TAG;
#   (c) no evidence directory at all: exit 2 (nothing was checked, never OK);
#   (d) scripts/evidence_guard.py missing, so the guard cannot run: exit 2 (it did not complete; never "refused" or OK).
#   (e) every evidence directory there but empty: exit 2 (the guard checked no file; never "passes");
#   (f) an evidence file that cannot be read (mode 000): a finding of the guard, exit 1 (it fails closed);
#   (g) an evidence subdirectory that cannot be listed (mode 000): exit 2, the guard did not complete;
#   (h) the guard alone on a directory holding only a link: exit 2, the link named in a SKIPPED line; the same for a
#       link to a directory (before: os.walk listed it among the directories, and it was neither entered nor named).
#   (i) a file that a control script opened in its last whole run has changed since: exit 1, the script and the file named;
#   (j) no record of the last whole runs: exit 2; (k) a record on a commit that the checkout does not have: exit 2;
#   (l) a file that a project may vendor has changed since the release's lines were written: exit 1, the file named; the same with
#   the lines made again: 0; (m) a changelog without a release: exit 2.
#   (f) and (g) are SKIP when run as root (which reads through any mode).
# Red (v0.4.1): (c) gives exit 0 OK, (d) exit 1. Red of (e), (g), (h): f1a6ed0 (exit 0, OK); of (g) with the guard's
# own error handler removed: exit 1 (a traceback), red-v042.txt. Red of (i) to (m): v0.4.5 (exit 0, OK). Prints one line "c153_pretag_check OK|WRONG ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$1"; mkdir -p "$OUT"
case "$(cd "$OUT" && pwd)/" in "$ROOT"/*) echo "c153_pretag_check WRONG OUTDIR is inside the harness (the copies would copy themselves)"; exit 1 ;; esac
W=$(cd "$(mktemp -d "$OUT/c153.XXXX")" && pwd); why=""
copy() { # copy NAME: a git repository holding the harness's files
  local d="$W/$1"; mkdir -p "$d"
  bash "$ROOT/tests/harness_fv_controls/lib_copy.sh" "$d" --exclude=./.git --exclude=./config/hosts.env
  (cd "$d" && git init -q && git add -A && git -c user.name=c153 -c user.email=c153@localhost commit -qm c153) || return 1
  rec "$d" "$(git -C "$d" rev-parse HEAD)" && echo "$d"
}
R=tests/harness_fv_controls/evidence/last-runs.txt
save() { (cd "$1" && git add -A && git -c user.name=c153 -c user.email=c153@localhost commit -qm "$2"); }
rec() { # rec DIR COMMIT: the record says that every control script ran whole on COMMIT and opened itself and verify_proof.sh
  local n=0 s
  { while read -r s; do n=$((n + 1)); echo "S $n $s $2 c0_none"; echo "F tests/harness_fv_controls/$s $n"
    done < <(cd "$1/tests/harness_fv_controls" && ls | grep -E '^(c[0-9]+|run_|multihost)[A-Za-z0-9_]*\.sh$')
    echo "F scripts/verify_proof.sh 1-$n"; } > "$1/$R" || return 1
  save "$1" record
}
pc() { (cd "$1" && bash scripts/pretag_check.sh) > "$1.out" 2>&1; echo $?; }
a=$(copy a) || { echo "c153_pretag_check WRONG cannot make a copy"; exit 1; }
x=$(pc "$a"); [ "$x" = 0 ] && grep -qx 'pretag_check: OK' "$a.out" && grep -q '^note  not asked for' "$a.out" || why+="(a) the tree as it is: exit $x [$(tail -2 "$a.out" | tr '\n' ' ')]; "
b=$(copy b); printf '%s c153\n' "TO-CONFIRM""-BEFORE-TAG:" > "$b/c153-marker.txt"; (cd "$b" && git add c153-marker.txt && git -c user.name=c153 -c user.email=c153@localhost commit -qm m)
x=$(pc "$b"); [ "$x" = 1 ] && grep -q 'NOT READY TO TAG' "$b.out" || why+="(b) a marker: exit $x (want 1); "
c=$(copy c); rm -rf "$c"/tests/*/evidence; (cd "$c" && git add -A && git -c user.name=c153 -c user.email=c153@localhost commit -qm e)
x=$(pc "$c"); [ "$x" = 2 ] && grep -q 'no evidence directory' "$c.out" || why+="(c) no evidence directory: exit $x (want 2) [$(tail -1 "$c.out")]; "
d=$(copy d); rm -f "$d/scripts/evidence_guard.py"; (cd "$d" && git add -A && git -c user.name=c153 -c user.email=c153@localhost commit -qm g)
x=$(pc "$d"); [ "$x" = 2 ] && grep -q 'evidence_guard did not complete' "$d.out" || why+="(d) the guard missing: exit $x (want 2) [$(tail -1 "$d.out")]; "
e=$(copy e); for d in "$e"/tests/*/evidence; do find "$d" -mindepth 1 -delete; done
x=$(pc "$e"); [ "$x" = 2 ] && grep -q 'no file was checked under' "$e.out" && ! grep -q 'evidence_guard passes' "$e.out" \
  || why+="(e) empty evidence directories: exit $x (want 2) [$(tail -2 "$e.out" | tr '\n' ' ')]; "
fg="(f), (g) SKIP (root)"
if [ "$(id -u)" != 0 ]; then
  f=$(copy f); ef=$(ls -d "$f"/tests/*/evidence | head -1); echo c153 > "$ef/c153-unreadable.txt"; chmod 000 "$ef/c153-unreadable.txt"
  x=$(pc "$f"); chmod 600 "$ef/c153-unreadable.txt"
  [ "$x" = 1 ] && grep -q 'REFUSED .*c153-unreadable.txt: unreadable' "$f.out" || why+="(f) an unreadable evidence file: exit $x (want 1, REFUSED) [$(tail -2 "$f.out" | tr '\n' ' ')]; "
  g=$(copy g); eg=$(ls -d "$g"/tests/*/evidence | head -1); mkdir "$eg/c153-closed"; echo c153 > "$eg/c153-closed/x.txt"; chmod 000 "$eg/c153-closed"
  x=$(pc "$g"); chmod 700 "$eg/c153-closed"
  [ "$x" = 2 ] && grep -q 'evidence_guard: error: PermissionError' "$g.out" && grep -q 'evidence_guard did not complete (exit 2)' "$g.out" \
    || { why+="(g) an evidence directory that cannot be listed: exit $x (want 2, the guard's own error), $(grep -c 'Traceback' "$g.out") traceback(s); "
         echo "log| c153 (g) output: $(tail -3 "$g.out" | tr '\n' ' ' | cut -c1-300)"; }
  fg="(f) an unreadable evidence file: 1, REFUSED; (g) an evidence directory that cannot be listed: 2"
fi
mkdir -p "$W/h"; ln -s /etc/hostname "$W/h/link"
python3 -I -B "$ROOT/scripts/evidence_guard.py" "$W/h" > "$W/h.out" 2>&1; x=$?
[ "$x" = 2 ] && grep -q "^SKIPPED $W/h/link: a link" "$W/h.out" && grep -q '0 file(s) checked, 1 passed over' "$W/h.out" \
  || why+="(h) the guard on a directory holding only a link: exit $x (want 2, SKIPPED) [$(tr '\n' ' ' < "$W/h.out" | cut -c1-200)]; "
mkdir -p "$W/h2/real"; ln -s "$W/h2/real" "$W/h2/dirlink"; python3 -I -B "$ROOT/scripts/evidence_guard.py" "$W/h2" > "$W/h2.out" 2>&1; x=$?
[ "$x" = 2 ] && grep -q "^SKIPPED $W/h2/dirlink: a link" "$W/h2.out" && grep -q '0 file(s) checked, 1 passed over' "$W/h2.out" \
  || why+="(h) the guard on a directory holding a link to a directory: exit $x (want 2, SKIPPED) [$(tr '\n' ' ' < "$W/h2.out" | cut -c1-200)]; "
i=$(copy i); echo '# c153' >> "$i/scripts/verify_proof.sh"; save "$i" i
x=$(pc "$i"); [ "$x" = 1 ] && grep -q '^AGAIN c129_spec_methods.sh' "$i.out" && grep -qx ' *scripts/verify_proof.sh' "$i.out" && grep -q 'NOT READY TO TAG' "$i.out" \
  || why+="(i) a file opened by the last whole run has changed: exit $x (want 1) [$(tail -2 "$i.out" | tr '\n' ' ')]; "
j=$(copy j); rm "$j/$R"; save "$j" j
x=$(pc "$j"); [ "$x" = 2 ] && grep -q 'the freeze table cannot be made' "$j.out" || why+="(j) no record of the runs: exit $x (want 2) [$(tail -1 "$j.out")]; "
k=$(copy k); rec "$k" 1111111111111111111111111111111111111111
x=$(pc "$k"); [ "$x" = 2 ] && grep -q 'the freeze table cannot be made' "$k.out" || why+="(k) a record on an unknown commit: exit $x (want 2) [$(tail -1 "$k.out")]; "
l=$(copy l); V=fuzz/VENDORED.sha256; ver=$(sed -n 's/^## Changes in \(v[0-9.]*[0-9]\).*/\1/p' "$l/CHANGELOG.md" | head -1); echo '// c153' >> "$l/fuzz/rust/fv_diff.rs"; save "$l" l
x=$(pc "$l"); [ "$x" = 1 ] && [ "$(grep -c "^[<>] $ver fv_diff.rs " "$l.out")" = 2 ] && [ "$(grep -c '^[<>]' "$l.out")" = 2 ] \
  || why+="(l) a vendorable file changed after the release's lines: exit $x (want 1) [$(tail -2 "$l.out" | tr '\n' ' ')]; "
grep -v "^$ver " "$l/$V" > "$W/lines"; { cat "$W/lines"; bash "$l/fuzz/check_vendored.sh" --release "$ver"; } > "$l/$V"; save "$l" l2
x=$(pc "$l"); [ "$x" = 0 ] || why+="(l) the lines made again: exit $x (want 0) [$(tail -2 "$l.out" | tr '\n' ' ')]; "
m=$(copy m); sed -i '/^## Changes in/d' "$m/CHANGELOG.md"; save "$m" m
x=$(pc "$m"); [ "$x" = 2 ] && grep -q "release's lines for fuzz/VENDORED.sha256 cannot be made" "$m.out" || why+="(m) a changelog without a release: exit $x (want 2) [$(tail -1 "$m.out")]; "
if [ -z "$why" ]; then
  echo "c153_pretag_check OK (a) the tree: 0 OK; (b) a marker: 1; (c) no evidence directory: 2; (d) the guard missing: 2 (it did not complete); (e) empty evidence directories: 2; $fg; (h) only a link, to a file or to a directory: 2, SKIPPED; (i) a file that the last whole runs opened has changed: 1, the scripts named; (j) no record of the runs, (k) a commit that is not there: 2; (l) a vendorable file changed after the release's lines were written: 1, named, and 0 with new lines; (m) no release in the changelog: 2"
else echo "c153_pretag_check WRONG $why"; exit 1; fi
