#!/usr/bin/env bash
# c181_freeze_table.sh OUTDIR — control c181: scripts/freeze_table.py on a copy of this harness, a git repository of its
# own, whose control suite is a runner and three small scripts. The suite runs on a deployment under "watch"; the record
# made from it is committed, and one file is changed at a time:
#   (a) nothing changed: exit 0;
#   (b) a file that c901 alone read: c901 has to run again, no other script;
#   (c) a new file in a directory that c900 listed: c900 alone;
#   (d) a file that c900 read inside a bubblewrap jail: c900 alone;
#   (e) a file that the runner read before it started c902, which is given a result of the runner: the runner and c902;
#   (f) a file that no script opened: exit 0 and a note, although c900 ran "formal_task.py harness", whose digest opens
#       every file: the digest is left out;
#   (g) a script whose control was not OK is in no record: it has to run again;
#   (h) notes of another commit are refused: exit 2; (i) so are notes when two runs of one script were seen, exit 125;
#   (j) a text and a file of evidence that c901 read, or whose directory it listed: exit 0, and the table names them;
#   (k) another .md file that c901 read: c901;
#   (l) a script that another control script alone starts (c132_probe.sh, by c132_rehearsal.sh): that one, not the part itself.
# Red, one line of freeze_table.py broken at a time: the digest counted (b) (e) (f); a runner's result ignored (e); a second
# run into the same file ignored (i); lists of directories ignored (c); a control's verdict ignored (g); the commit of the notes
# ignored (h); the texts counted (a) (j); every .md file left out (k); the
# parts asked for themselves (a) (l). Prints one line "c181_freeze_table OK|WRONG ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$1"; mkdir -p "$OUT"
case "$(cd "$OUT" && pwd)/" in "$ROOT"/*) echo "c181_freeze_table WRONG OUTDIR is inside the harness"; exit 1 ;; esac
W=$(cd "$(mktemp -d "$OUT/c181.XXXX")" && pwd); why=""; G=$W/repo; T=tests/harness_fv_controls; R=$T/evidence/last-runs.txt
mkdir "$G"; (cd "$ROOT" && tar -c config docs prover scripts) | tar -x -C "$G"; rm -f "$G/config/hosts.env"
mkdir -p "$G/$T/evidence" "$G/toy/dir"; for f in b jail early dir/one unread rule.md; do echo 1 > "$G/toy/$f"; done; echo 1 > "$G/docs/T.md"; echo 1 > "$G/$T/evidence/old.txt"
cat > "$G/$T/run_controls.sh" <<'S'
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; OUT=$1
mkdir "$OUT/c1"; cat "$ROOT/toy/early" > "$OUT/c1/x"; echo "c899_runner OK"
bash "$ROOT/tests/harness_fv_controls/c900_a.sh" "$OUT/c900" > "$OUT/c900.out" 2>&1
bash "$ROOT/tests/harness_fv_controls/c901_b.sh" "$OUT/c901" > "$OUT/c901.out" 2>&1
bash "$ROOT/tests/harness_fv_controls/c902_c.sh" "$OUT/c902" "$OUT/c1" > "$OUT/c902.out" 2>&1
bash "$ROOT/tests/harness_fv_controls/c132_rehearsal.sh" "$OUT/c132" > "$OUT/c132.out" 2>&1
[ -z "${C181_TWICE:-}" ] || bash "$ROOT/tests/harness_fv_controls/c901_b.sh" "$OUT/c901" > "$OUT/c901.out" 2>&1
cat "$OUT"/c90?.out "$OUT/c132.out"
S
cat > "$G/$T/c900_a.sh" <<'S'
cd "$(dirname "$0")/../.." || exit 1
python3 -I -B scripts/formal_task.py harness > "$1.harness" && ls toy/dir > /dev/null && bwrap --ro-bind / / --unshare-net cat "$PWD/toy/jail" > /dev/null \
  && echo "c900_a OK" || echo "c900_a WRONG"
S
echo 'cd "$(dirname "$0")/../.." && cat toy/b toy/rule.md docs/T.md tests/harness_fv_controls/evidence/* > /dev/null; echo "c901_b ${C181_B:-OK} "' > "$G/$T/c901_b.sh"
echo 'cat "$2/x" > /dev/null; echo "c902_c OK"' > "$G/$T/c902_c.sh"
echo 'bash "$(dirname "$0")/c132_probe.sh"' > "$G/$T/c132_rehearsal.sh"; echo 'echo "c132_rehearsal OK"' > "$G/$T/c132_probe.sh"
save() { (cd "$G" && git add -A -f && git -c user.name=c181 -c user.email=c181@localhost commit -qm c181 && git rev-parse HEAD); }
(cd "$G" && git init -q); C=$(save); ft() { (cd "$G" && python3 -I -B scripts/freeze_table.py "$@"); }
run() { # run NAME [VAR=VALUE]: the suite on a deployment of C, watched
  local n=$1 h=$W/h-$1; shift; mkdir "$h"; git -C "$G" archive "$C" | tar -x -C "$h"; (cd "$h" && bash scripts/deploy_manifest.sh "$C") > /dev/null
  printf 'FV_JOBS=1\n' > "$h/config/hosts.env"
  (cd "$h" && env "$@" python3 -I -B scripts/freeze_table.py watch "$W/$n.json" run_controls.sh "$W/o-$n" "$W/$n.log" -- bash $T/run_controls.sh "$W/o-$n") > "$W/$n.out" 2>&1
}
run one; x=$?; [ $x = 0 ] || why+="the watched run: exit $x [$(tail -c 200 "$W/one.out") $(tail -c 200 "$W/one.log" 2>/dev/null)]; "
ft record "$C" "$W/one.json" > "$W/rec.txt" 2> "$W/rec.err" || why+="record: $(tail -c 200 "$W/rec.err"); "
cp "$W/rec.txt" "$G/$R"; B=$(save)
t() { # t CASE WANT-EXIT "SCRIPTS TO RUN AGAIN": the table for the tree as it is now, then back to the state B
  local x again; save > /dev/null; ft table > "$W/$1.out" 2>&1; x=$?; again=$(sed -n 's/^AGAIN \([^:]*\).*/\1/p' "$W/$1.out" | tr '\n' ' ')
  [ "$x" = "$2" ] && [ "${again% }" = "$3" ] || why+="($1) exit $x, again [${again% }], want exit $2 [$3]; "
  (cd "$G" && git reset -q --hard "$B")
}
t a 0 ""
echo 2 > "$G/toy/b"; t b 1 "c901_b.sh"
echo 2 > "$G/toy/dir/two"; t c 1 "c900_a.sh"
echo 2 > "$G/toy/jail"; t d 1 "c900_a.sh"
echo 2 > "$G/toy/early"; t e 1 "c902_c.sh run_controls.sh"
echo 2 > "$G/toy/unread"; t f 0 ""; grep -q '^note  toy/unread has changed' "$W/f.out" || why+="(f) no note; "
echo 2 > "$G/docs/T.md"; echo 2 > "$G/$T/evidence/old.txt"; echo 2 > "$G/$T/evidence/new.txt"; t j 0 ""
grep -q '^left out: 4 .*docs/T.md .*evidence/last-runs.txt .*evidence/new.txt .*evidence/old.txt' "$W/j.out" || why+="(j) not named: $(grep '^left out' "$W/j.out"); "
echo 2 > "$G/toy/rule.md"; t k 1 "c901_b.sh"
echo '# 2' >> "$G/$T/c132_probe.sh"; t l 1 "c132_rehearsal.sh"
run bad C181_B=WRONG; ft record "$C" "$W/bad.json" > "$G/$R" 2> /dev/null; t g 1 "c901_b.sh"
echo 3 > "$G/toy/b"; D=$(save); (cd "$G" && git reset -q --hard "$B")
ft record "$D" "$W/one.json" > "$W/h.out" 2>&1; x=$?; [ $x = 2 ] && grep -q "made on ${C}" "$W/h.out" || why+="(h) notes of another commit: exit $x (want 2); "
run twice C181_TWICE=1; x=$?; [ $x = 125 ] && grep -q 'c901_b.sh ran twice' "$W/twice.out" && ! ft record "$C" "$W/twice.json" > /dev/null 2>&1 \
  || why+="(i) two runs of one script: exit $x (want 125, and no record); "
if [ -z "$why" ]; then
  echo "c181_freeze_table OK (a) nothing changed: 0; (b) a file of one script, (c) a new file in a directory it listed, (d) a file read in a jail: that script alone; (e) a file of the runner: it and the script given its result; (f) a file that no script opened: 0 and a note, the harness digest left out; (g) a control not OK: again; (h) notes of another commit: 2; (i) a script seen twice: 125, no record; (j) texts and evidence: 0, named; (k) another .md file: again; (l) a part of another script: that script"
else echo "c181_freeze_table WRONG $why"; exit 1; fi
