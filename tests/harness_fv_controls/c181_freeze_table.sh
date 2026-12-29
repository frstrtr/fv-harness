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
#   (g) a script whose control was not OK is in the record as such: it has to run again;
#   (h) notes of another commit are refused: exit 2; (i) so are notes when two runs of one script were seen, exit 125;
#   (j) a file of evidence that c901 read, or whose directory it listed: exit 0, and the table names it; (j2) a text that c901 read:
#       c901; (j3) one that no script read: exit 0, named;
#   (k) another .md file that c901 read: c901;
#   (l) a script that another control script alone starts (c132_probe.sh, by c132_rehearsal.sh): that one, not the part itself.
#   (m) c903, c904 copy the harness, by tar and in the order of DEPLOYED_MANIFEST.sha256 (as tests/presign_rehearsal.sh does): each
#       file of the copy counts as read by them, (n) c904 although it takes the digest right after its copy, (r) and an
#       empty file, which tar does not open;
#   (o) a file in a new directory, at any depth below one that c905 listed, and one gone with its directory: c905;
#   (p) a script that ended before its last control, and one with a WRONG and an OK line for the same control: in the record as not OK;
#   (t) c907 to c912 make their copies with lib_copy.sh: a file of the harness that such a copy only holds is not read, (u) one
#       that is opened in the copy, at once when lib_copy.sh has returned, is read by its script alone, in a copy with some
#       directories left out too; (v) so are all files of a directory made anew in a copy, or moved in; (w) the digest taken in a copy is left
#       out; (x) one in a copy and one in the harness at a time are left out, both; (y) lib_copy.sh without the watcher
#       copies the tree itself, and every file counts; (z) a text counts for no script that opened every text;
#   (aa) if the watcher cannot set its notes on a copy, it says so: exit 125, and lib_copy.sh ends with 1; (ab) lib_copy.sh makes the
#       same copy with the watcher and without, run from a copy it copies that one, and it refuses a directory that
#       is not empty; (ac) the tree it copies from changed: exit 125;
#   (ad) a file moved out of a copy or renamed in it, and the listing of a directory moved out, count as read; (ae) the watcher
#       stands still, (af) it cannot be asked: lib_copy.sh ends with 1 and leaves no copy; (ag) a copy whose path is not there for the watcher:
#       exit 125, no copy; (ah) more events than the kernel's queue holds (the watcher stands still meanwhile): exit 125 that says so;
#       (ai) a read-only directory in the harness: the notes are written;
#   (s) the events of the digest, given to the parser by hand: with the two listings of the top directory joined into one event, as
#       inotify may do, and on a deployment without config/hosts.env, the digest is left out, and so are two at a time whose
#       events are joined; without one file or one listing it is not;
#   (aj) a file that c901 opened in the run before its last alone: c901, and the table says so; it is in the record after that no more,
#       so the record does not grow; (ak) a text that c901 reads now is asked for, although the run before had opened every text;
#   (al) "table" with the notes of later runs, on other commits: c901, changed, is asked for and named among those that changed themselves;
#       with a run since, it is not; (am) with a run since that was not OK, it is, although nothing changed after it;
#   (an) two runs of one script in one call of "record": the earlier one counts as the run before; (ao) the later of two runs given first, or
#       one run given twice: exit 2, from "record" and from "table"; (ap) "merge" of two records of which none is in a commit: the run in the
#       first one counts as the run before; (aq) "record" with a later run that was not OK: exit 1, and the script is in it as not OK;
#       (ar) three runs, OK, not OK, OK: exit 0, and the first one counts as the run before;
#   (as) "merge" of a record with an older whole run of c901 and one whose run of c901 was not OK: c901 has to run again, although
#       nothing changed after it, and after "merge" with a whole run it has not; (at) after a run of c906 that ended early went into the
#       record, the next one that ends early is no whole run either; (au) a script not OK in the record and gone since is not asked for;
#       (av) if the second record holds a whole run on a later commit before the one that was not OK, the merged record keeps that run;
#   (q) a changed file that no run opened has a note although c905 listed its directory, and so do the scripts that no record
#       has; pretag_check.sh prints the notes when nothing has to run again.
# Red, one line of freeze_table.py broken at a time: the digest counted (b) (e) (f); a runner's result ignored (e); a second
# run into the same file ignored (i); lists of directories ignored (c); a control's verdict ignored (g); the commit of the notes
# ignored (h); the texts counted (a) (j); every .md file left out (k); the
# parts asked for themselves (a) (l); what a pass that did not come to its end took is not given back (m) (n); a pass not bound
# to its script (m) (n); a pass at its end without the directories (m) (n); a new directory asked for itself alone (o); the listings of the
# top directory counted, or config/hosts.env always wanted (s); the last verdict
# of a control kept, or the record before not asked (p); no note for a file whose directory was listed (q); an empty file (r);
# lib_copy.sh taking the files from the harness (t), not waiting (u) (aa) or not looking whose copy it is (ab); no notes on a copy
# (u); a new directory in a copy ignored (v); the digest of a copy held against the harness's own tree (w) (x); joined events not
# looked for (s); texts counted for all, or for none (z) (j2); the watcher silent about notes that it cannot set (aa); the tree to
# copy from not compared, or left behind (ac); a directory that is not empty taken (ab); the copy left when the answer is late (ae), or when the
# question fails (af); a directory that cannot be listed passed over (ag); no notes on what is moved out (ad) or moved in (v); the queue's
# overflow passed over (ah); the notes written after the removal (ai); the run before not asked, or kept for ever (aj); the texts of both runs taken together (ak); a later run that was not OK passed over (am); the earlier of two runs forgotten (an); "merge" silent about a run
# that was not OK (as), or the whole run before it dropped (at); the order not asked, or one run twice (ao); the run in the first record forgotten (ap); the older run kept (aq), or the first of three forgotten (ar). Prints one line "c181_freeze_table OK|WRONG ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$1"; mkdir -p "$OUT"
case "$(cd "$OUT" && pwd)/" in "$ROOT"/*) echo "c181_freeze_table WRONG OUTDIR is inside the harness"; exit 1 ;; esac
W=$(cd "$(mktemp -d "$OUT/c181.XXXX")" && pwd); why=""; declare -A miss=(); G=$W/repo; T=tests/harness_fv_controls; R=$T/evidence/last-runs.txt
mkdir "$G"; (cd "$ROOT" && tar -c config prover scripts "$T/lib_copy.sh") | tar -x -C "$G"; rm -f "$G/config/hosts.env"
mkdir -p "$G/$T/evidence" "$G/toy/dir" "$G/docs"; for f in b jail early dir/one dir/quiet unread rule.md; do echo 1 > "$G/toy/$f"; done; echo 1 > "$G/docs/T.md"; echo 1 > "$G/docs/U.md"; echo 1 > "$G/$T/evidence/old.txt"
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
  (cd "$h" && env "$@" python3 -I -B scripts/freeze_table.py watch "$W/$n.json" $S "$W/o-$n" "$W/$n.log" -- bash $T/$S "$W/o-$n") > "$W/$n.out" 2>&1
}
S=run_controls.sh; run one; x=$?; [ $x = 0 ] || why+="the watched run: exit $x [$(tail -c 200 "$W/one.out") $(tail -c 200 "$W/one.log" 2>/dev/null)]; "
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
echo 2 > "$G/$T/evidence/old.txt"; echo 2 > "$G/$T/evidence/new.txt"; t j 0 ""
grep -q '^left out: 3 .*evidence/last-runs.txt .*evidence/new.txt .*evidence/old.txt' "$W/j.out" || why+="(j) not named: $(grep '^left out' "$W/j.out"); "
echo 2 > "$G/docs/T.md"; t j2 1 "c901_b.sh"; echo 2 > "$G/docs/U.md"; t j3 0 ""; grep -q '^left out: 2 .*docs/U.md' "$W/j3.out" || why+="(j3) not named: $(grep '^left out' "$W/j3.out"); "
echo 2 > "$G/toy/rule.md"; t k 1 "c901_b.sh"
echo '# 2' >> "$G/$T/c132_probe.sh"; t l 1 "c132_rehearsal.sh"
run bad C181_B=WRONG; ft record "$C" "$W/bad.json" > "$G/$R" 2> /dev/null; t g 1 "c901_b.sh"
echo 3 > "$G/toy/b"; D=$(save); (cd "$G" && git reset -q --hard "$B")
ft record "$D" "$W/one.json" > "$W/h.out" 2>&1; x=$?; [ $x = 2 ] && grep -q "made on ${C}" "$W/h.out" || why+="(h) notes of another commit: exit $x (want 2); "
run twice C181_TWICE=1; x=$?; [ $x = 125 ] && grep -q 'c901_b.sh ran twice' "$W/twice.out" && ! ft record "$C" "$W/twice.json" > /dev/null 2>&1 \
  || why+="(i) two runs of one script: exit $x (want 125, and no record); "
echo 2 > "$G/toy/dir/quiet"; mkdir -p "$G/tests/new"; echo : > "$G/tests/x_rehearsal.sh"; t q 0 ""
grep -q '^note  toy/dir/quiet has changed' "$W/q.out" && grep -q '^note  not asked for.* tests/x_rehearsal.sh' "$W/q.out" || why+="(q) no note [$(grep ^note "$W/q.out" | tr '\n' ' ')]; "
run two C181_B=$'WRONG\nc901_b OK'; ft record "$C" "$W/two.json" > "$G/$R" 2> /dev/null; t p 1 "c901_b.sh"
# (aj), (ak): the run before the last. c901 opens toy/late if C181_LATE is set, and every text if C181_ALL is
B0=$B; echo 1 > "$G/toy/late"; echo '[ -z "${C181_LATE:-}" ] || cat toy/late > /dev/null; [ -z "${C181_ALL:-}" ] || cat docs/*.md > /dev/null' >> "$G/$T/c901_b.sh"; C=$(save)
run late C181_LATE=1 C181_ALL=1; run past; run past2
ft record "$C" "$W/late.json" > "$W/r1.txt"; cp "$W/r1.txt" "$G/$R"; save > /dev/null; ft record "$C" "$W/past.json" > "$W/r2.txt"; cp "$W/r2.txt" "$G/$R"; B=$(save)
echo 2 > "$G/toy/late"; t aj 1 "c901_b.sh"; grep -q '^ *toy/late (opened in the run before the last)$' "$W/aj.out" || why+="(aj) not said: [$(grep late "$W/aj.out" | tr '\n' ' ')]; "
echo 2 > "$G/docs/T.md"; t ak 1 "c901_b.sh"; echo 2 > "$G/docs/U.md"; t ak2 0 ""
ft record "$C" "$W/past2.json" > "$W/r3.txt"; cp "$W/r3.txt" "$G/$R"; B=$(save); echo 2 > "$G/toy/late"; t aj2 0 ""
ft record "$C" "$W/late.json" "$W/past.json" > "$W/r4.txt"; cp "$W/r4.txt" "$G/$R"; B=$(save); echo 2 > "$G/toy/late"; t an 1 "c901_b.sh"
for x in record table; do ft $x "$C" "$W/past.json" "$W/late.json" > "$W/ao.out" 2>&1; y=$?; { [ $y = 2 ] && grep -q "did not end after that of .*past.json; give the notes of a script oldest first" "$W/ao.out"; } || why+="(ao) $x: exit $y [$(tail -1 "$W/ao.out" | cut -c1-200)]; "; done
for x in record table; do ft $x "$C" "$W/past.json" "$W/past.json" > "$W/ao.out" 2>&1; y=$?; [ $y = 2 ] || why+="(ao) $x with one run twice: exit $y; "; done
cp "$W/r3.txt" "$G/$R"; save > /dev/null; ft record "$C" "$W/late.json" > "$W/r5.txt"; ft record "$C" "$W/past.json" > "$W/r6.txt"
ft merge "$W/r5.txt" "$W/r6.txt" > "$W/r7.txt"; cp "$W/r7.txt" "$G/$R"; B=$(save); echo 2 > "$G/toy/late"; t ap 1 "c901_b.sh"
echo '# 2' >> "$G/$T/c901_b.sh"; C1=$C; C=$(save); run since C181_LATE=1; run fails C181_B=WRONG; run mended   # c901 changed, then run again, not OK, and OK
notes() { ft table "$C" "$@" > "$W/al.out" 2>&1; echo "$? $(sed -n 's/^AGAIN \([^:]*\).*/\1/p; s/^changed themselves .*: /own /p' "$W/al.out" | tr '\n' ' ')"; }
x="$(notes)|$(notes "$W/since.json")|$(notes "$W/since.json" "$W/fails.json")|$(notes "$W/fails.json" "$W/mended.json")"; 
ft record "$C" "$W/since.json" "$W/fails.json" > "$W/aq.txt" 2> "$W/aq.err"; y=$?; { [ $y = 1 ] && grep -q " c900_a.sh " "$W/aq.txt" && grep -q "^N c901_b.sh $C c901_b WRONG" "$W/aq.txt"; } || why+="(aq) exit $y [$(grep "^S" "$W/aq.txt" | cut -d' ' -f3 | tr '\n' ' ')]; "
ft record "$C" "$W/since.json" "$W/fails.json" "$W/mended.json" > "$W/ar.txt" 2> "$W/ar.err"; y=$?; [ $y = 0 ] || why+="(ar) record: exit $y; "
! grep -q '^N ' "$W/ar.txt" || why+="(ar) c901, whose last run was OK, is in the record as not OK; "
cp "$W/ar.txt" "$G/$R"; B=$(save); echo 2 > "$G/toy/late"; t ar 1 "c901_b.sh"
ft record "$C" "$W/since.json" > "$W/s1.txt"; ft record "$C" "$W/fails.json" > "$W/s2.txt" 2> /dev/null; ft record "$C" "$W/mended.json" > "$W/s3.txt"
ft merge "$W/s1.txt" "$W/s2.txt" > "$W/s4.txt"; cp "$W/s4.txt" "$G/$R"; B=$(save); t as 1 "c901_b.sh"; git -C "$G" rm -q "$T/c901_b.sh"; t au 0 ""
grep -q "its last run was no whole one, on ${C:0:7}: c901_b WRONG" "$W/as.out" || why+="(as) the reason is not named [$(grep 'last run was' "$W/as.out" | head -1)]; "
ft merge "$W/s4.txt" "$W/s3.txt" > "$W/s5.txt"; cp "$W/s5.txt" "$G/$R"; B=$(save); t as2 0 ""
ft merge "$W/r3.txt" "$W/aq.txt" > "$W/av.txt"; grep -q "^S [0-9]* c901_b.sh $C1 " "$W/r3.txt" && grep -q "^S [0-9]* c901_b.sh $C " "$W/aq.txt" && grep -q "^S [0-9]* c901_b.sh $C " "$W/av.txt" && grep -q "^N c901_b.sh $C " "$W/av.txt" \
  || why+="(av) the later whole run is lost [$(grep -h "c901_b.sh" "$W/av.txt" | cut -c1-90 | tr '\n' ' ')]; "; C=$C1
[ "$x" = "1 c901_b.sh own c901_b.sh |0 |1 c901_b.sh own c901_b.sh |0 " ] || why+="(al), (am) the table with the notes of later runs: [$x]; "
(cd "$G" && git reset -q --hard "$B0"); B=$B0
# the second suite: scripts that copy the harness, one that lists it, one with two controls
S=run_copy_controls.sh; mkdir -p "$G/toy/gone/deep"; echo 1 > "$G/toy/gone/deep/x"; for f in made into far; do mkdir "$G/toy/$f"; echo 1 > "$G/toy/$f/x"; done; echo 1 > "$G/toy/out"; echo 1 > "$G/toy/ren"; : > "$G/toy/empty"
cat > "$G/$T/$S" <<'S'
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; OUT=$1; echo "c898_runner OK"
bash "$ROOT/tests/harness_fv_controls/c903_t.sh" "$OUT/c903" > "$OUT/c903.out" 2>&1
bash "$ROOT/tests/harness_fv_controls/c904_m.sh" "$OUT/c904" > "$OUT/c904.out" 2>&1
bash "$ROOT/tests/harness_fv_controls/c905_l.sh" "$OUT/c905" > "$OUT/c905.out" 2>&1
bash "$ROOT/tests/harness_fv_controls/c906_e.sh" "$OUT/c906" > "$OUT/c906.out" 2>&1
cat "$OUT"/c90?.out
S
echo 'cd "$(dirname "$0")/../.." && mkdir "$1" && cat DEPLOYED_MANIFEST.sha256 > /dev/null && tar -c . | tar -x -C "$1" && echo "c903_t OK"' > "$G/$T/c903_t.sh"
echo 'cd "$(dirname "$0")/../.." && mkdir "$1" && cut -d" " -f3- DEPLOYED_MANIFEST.sha256 | tr "\n" "\0" | xargs -0 cp --parents -p -t "$1" -- && python3 -I -B scripts/formal_task.py harness > /dev/null && echo "c904_m OK"' > "$G/$T/c904_m.sh"
echo 'cd "$(dirname "$0")/../.." && find toy > /dev/null && echo "c905_l OK"' > "$G/$T/c905_l.sh"
echo 'echo "c906_e OK"; [ -z "${C181_STOP:-}" ] || exit 7; echo "c906_f OK"' > "$G/$T/c906_e.sh"
C=$(save); run copy; x=$?; [ $x = 0 ] || why+="the second suite: exit $x [$(tail -c 200 "$W/copy.out") $(tail -c 200 "$W/copy.log" 2>/dev/null)]; "
ft record "$C" "$W/copy.json" > "$W/rec2.txt" 2> "$W/rec2.err" || why+="the second record: $(tail -c 200 "$W/rec2.err"); "
ft merge "$W/rec.txt" "$W/rec2.txt" > "$W/rec3.txt" && cp "$W/rec3.txt" "$G/$R"; B=$(save)
for f in $(cut -c67- "$W/h-copy/DEPLOYED_MANIFEST.sha256" | grep -vE '^toy/empty$'); do
  l=$(grep -F "F $f " "$W/rec2.txt"); for k in c903_t.sh c904_m.sh; do n=$(awk -v s=$k '$3 == s { print $2 }' "$W/rec2.txt")
    [ "$n" ] && awk -v n="$n" '{ for (i = 3; i <= NF; i++) { split($i, a, "-"); if (n >= a[1] + 0 && n <= (a[2] ? a[2] : a[1]) + 0) f = 1 } } END { exit !f }' <<< "$l" || miss["${k%_*}"]="$f"; done
done
[ ${#miss[@]} = 0 ] || why+="(m) not among the files read by the copies: $(for k in "${!miss[@]}"; do echo "$k: ${miss[$k]}"; done | tr '\n' ' '); "
echo 2 > "$G/toy/unread"; t n 1 "c903_t.sh c904_m.sh"
mkdir -p "$G/toy/new/deep"; echo 1 > "$G/toy/new/deep/x"; t o 1 "c903_t.sh c905_l.sh"; rm -r "$G/toy/gone"; t o2 1 "c903_t.sh c904_m.sh c905_l.sh"
echo 2 > "$G/toy/empty"; t r 1 "c903_t.sh c904_m.sh c905_l.sh"
run stop C181_STOP=1; ft record "$C" "$W/stop.json" > "$W/stop.txt" 2> "$W/stop.err"; { grep -q 'c906_f no line' "$W/stop.err" && grep -q '^N c906_e.sh ' "$W/stop.txt"; } || why+="(p) a script that ended early is in the record as a whole run: $(tail -1 "$W/stop.err"); "
cp "$W/stop.txt" "$G/$R"; save > /dev/null; ft record "$C" "$W/stop.json" > "$W/stop2.txt" 2> "$W/stop2.err"; { grep -q 'c906_f no line' "$W/stop2.err" && grep -q '^N c906_e.sh ' "$W/stop2.txt"; } || why+="(at) the second run that ended early counts as a whole one: $(tail -1 "$W/stop2.err"); "
(cd "$G" && git reset -q --hard "$B")
# the third suite: copies made by lib_copy.sh. c907 changes a file in its copy, c908 opens one there, c909 makes a directory anew,
# c910 takes the digest in its copy, c911 takes one there and one here at a time, c912 runs lib_copy.sh without the watcher, c913 moves
# a directory of its own into its copy, c914 opens what it has moved out of its copy or renamed in it
S=run_made_controls.sh; cat > "$G/$T/$S" <<'S'
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; OUT=$1; echo "c897_runner OK"
bash "$ROOT/tests/harness_fv_controls/c907_c.sh" "$OUT/c907" > "$OUT/c907.out" 2>&1
bash "$ROOT/tests/harness_fv_controls/c908_o.sh" "$OUT/c908" > "$OUT/c908.out" 2>&1
bash "$ROOT/tests/harness_fv_controls/c909_n.sh" "$OUT/c909" > "$OUT/c909.out" 2>&1
bash "$ROOT/tests/harness_fv_controls/c910_d.sh" "$OUT/c910" > "$OUT/c910.out" 2>&1
bash "$ROOT/tests/harness_fv_controls/c911_p.sh" "$OUT/c911" > "$OUT/c911.out" 2>&1
bash "$ROOT/tests/harness_fv_controls/c912_w.sh" "$OUT/c912" > "$OUT/c912.out" 2>&1
bash "$ROOT/tests/harness_fv_controls/c913_i.sh" "$OUT/c913" > "$OUT/c913.out" 2>&1
bash "$ROOT/tests/harness_fv_controls/c914_g.sh" "$OUT/c914" > "$OUT/c914.out" 2>&1
cat "$OUT"/c9??.out
S
LC='cd "$(dirname "$0")/../.." && bash tests/harness_fv_controls/lib_copy.sh "$1"'; FT='python3 -I -B "$1/scripts/formal_task.py" harness > /dev/null'
echo "$LC"' && echo 3 >> "$1/toy/b" && echo "c907_c OK"' > "$G/$T/c907_c.sh"
echo "$LC"' --exclude=./docs --exclude=./toy/dir && cat "$1/toy/unread" > /dev/null && [ ! -e "$1/docs" ] && echo "c908_o OK"' > "$G/$T/c908_o.sh"
echo "$LC"' && rm -r "$1/toy/made" && mkdir "$1/toy/made" && echo "c909_n OK"' > "$G/$T/c909_n.sh"
echo "$LC && $FT"' && echo "c910_d OK"' > "$G/$T/c910_d.sh"
echo "$LC && { $FT & sleep 0.02; ${FT/\"\$1\/scripts\/formal_task.py\"/scripts/formal_task.py}; wait; }"' && echo "c911_p OK"' > "$G/$T/c911_p.sh"
echo "unset HARNESS_COPIES; $LC"' && echo "c912_w OK"' > "$G/$T/c912_w.sh"
echo "$LC"' && mkdir "$1.own" && echo 3 > "$1.own/x" && rm -r "$1/toy/into" && mv "$1.own" "$1/toy/into" && echo "c913_i OK"' > "$G/$T/c913_i.sh"
echo "$LC"' && mv "$1/toy/out" "$1.gone" && cat "$1.gone" > /dev/null && mv "$1/toy/ren" "$1/toy/named" && cat "$1/toy/named" > /dev/null && mv "$1/toy/far" "$1.far" && ls "$1.far" > /dev/null && echo "c914_g OK"' > "$G/$T/c914_g.sh"
C=$(save); run made; x=$?; [ $x = 0 ] || why+="the third suite: exit $x [$(tail -c 200 "$W/made.out") $(tail -c 200 "$W/made.log" 2>/dev/null)]; "
ft record "$C" "$W/made.json" > "$W/rec4.txt" 2> "$W/rec4.err" || why+="the third record: $(tail -c 200 "$W/rec4.err"); "
ft merge "$W/rec3.txt" "$W/rec4.txt" > "$W/rec5.txt" && cp "$W/rec5.txt" "$G/$R"; B=$(save)
CP="c903_t.sh c904_m.sh"   # the two that copy in another way
echo 2 > "$G/toy/jail"; t t 1 "c900_a.sh $CP c912_w.sh"
echo 2 > "$G/toy/unread"; t u 1 "$CP c908_o.sh c912_w.sh"
echo 2 > "$G/toy/b"; t t2 1 "c901_b.sh $CP c907_c.sh c912_w.sh"
echo 2 > "$G/toy/made/x"; t v 1 "$CP c909_n.sh c912_w.sh"
echo 2 > "$G/toy/into/x"; t v2 1 "$CP c912_w.sh c913_i.sh"
echo 2 > "$G/toy/out"; t ad 1 "$CP c912_w.sh c914_g.sh"; echo 2 > "$G/toy/ren"; t ad2 1 "$CP c912_w.sh c914_g.sh"
echo 2 > "$G/toy/far/new"; t ad3 1 "c903_t.sh c905_l.sh c912_w.sh c914_g.sh"
echo '# 2' >> "$G/scripts/spec_lint.py"; t w 1 "$CP c912_w.sh"   # (w), (x): c910, c911 took the digest over it
echo 2 > "$G/docs/U.md"; t z 1 "c903_t.sh"   # for the new scripts, whose directory it had listed
grep -q '^left out: .*docs/U.md' "$W/z.out" && ! grep -q '^  .*docs/U.md' "$W/z.out" || why+="(z) a text read by none but the scripts that opened every text: [$(grep U.md "$W/z.out" | tr '\n' ' ')]; "
# (aa) to (ac), (ae) to (ai): the watcher in trouble, and both ways to copy
h=$W/h-made; cat > "$W/aa.sh" <<'S'
bash tests/harness_fv_controls/lib_copy.sh "$1/x" > "$1/x.log" 2>&1; echo "$?" > "$1/x.rc"
echo 1 > "$1/x/toy/own" && bash "$1/x/tests/harness_fv_controls/lib_copy.sh" "$1/y" > "$1/y.log" 2>&1 && mv "$1/x/toy/own" "$1/own"
S
cat > "$W/ae.sh" <<'S'
kill -STOP "$PPID"; bash tests/harness_fv_controls/lib_copy.sh "$1/x" > "$1/x.log" 2>&1; echo "$?" > "$1/x.rc"; kill -CONT "$PPID"
S
cat > "$W/af.sh" <<'S'
chmod a-w "$HARNESS_COPIES"; bash tests/harness_fv_controls/lib_copy.sh "$1/x" > "$1/x.log" 2>&1; echo "$?" > "$1/x.rc"; chmod u+w "$HARNESS_COPIES"
S
cp "$W/aa.sh" "$W/ag.sh"; for k in ab ac; do cp "$W/aa.sh" "$W/$k.sh"; done; echo : > "$W/ai.sh"
cat > "$W/ah.sh" <<'S'
kill -STOP "$PPID"; python3 -I -c 'n = int(open("/proc/sys/fs/inotify/max_queued_events").read())
for _ in range(n // 2 + 1000):
    open("toy/b").close(); open("toy/jail").close()'; kill -CONT "$PPID"
S
empty() { [ "$(cat "$W/$1.o/x.rc")" = 1 ] && [ -d "$W/$1.o/x" ] && [ -z "$(ls -A "$W/$1.o/x")" ]; }   # empty CASE: lib_copy.sh ended with 1 and left no copy
aa() { (cd "$h" && python3 -I -B - "$W/$1" "$1" "$W/$1.sh" <<'P'
import sys
sys.path.insert(0, "scripts")
import freeze_table as f
to, how, sh = sys.argv[1:]
real = f.Notes.copied
def copied(self, ask, name):
    if how == "aa":
        raise OSError("planted")
    if how == "ag":   # the path is not there for the watcher
        with open(f"{ask}/{name}", "a") as t:
            t.write("-elsewhere")
    real(self, ask, name)
    if how == "ac":
        with open(ask + "/tree/toy/b", "a") as t:
            t.write("x")
f.Notes.copied = copied
sys.exit(f.watch(to + ".json", "run_controls.sh", to + ".o", to + ".log", ["bash", sh, to + ".o"]))
P
) > "$W/$1.out" 2>&1; }
sed -i 's/seq 600/seq 20/; s/in 60 s/in time/' "$h/$T/lib_copy.sh"; (cd "$h" && rm DEPLOYED_* && bash scripts/deploy_manifest.sh "$C") > /dev/null
aa aa; x=$?; [ $x = 125 ] && grep -q 'no notes on a copy of the harness: planted' "$W/aa.out" && empty aa || why+="(aa) no notes on a copy: exit $x, lib_copy.sh $(cat "$W/aa.o/x.rc") [$(tail -c 200 "$W/aa.out")]; "
aa ac; x=$?; [ $x = 125 ] && grep -q 'takes the files from has changed' "$W/ac.out" || why+="(ac) the tree to copy from has changed: exit $x [$(tail -c 200 "$W/ac.out")]; "
aa ae; x=$?; [ $x = 0 ] && empty ae || why+="(ae) an answer that is late: exit $x, lib_copy.sh $(cat "$W/ae.o/x.rc"), $(ls -A "$W/ae.o/x" | wc -l) names in the copy (want none); "
aa af; x=$?; [ $x = 0 ] && empty af && grep -q 'cannot be asked' "$W/af.o/x.log" || why+="(af) the watcher cannot be asked: exit $x, lib_copy.sh $(cat "$W/af.o/x.rc"), $(ls -A "$W/af.o/x" | wc -l) names in the copy (want none); "
aa ag; x=$?; [ $x = 125 ] && grep -q 'no notes on a copy of the harness: .*-elsewhere' "$W/ag.out" && empty ag || why+="(ag) a copy that the watcher cannot see: exit $x [$(tail -c 200 "$W/ag.out")]; "
aa ah; x=$?; [ $x = 125 ] && grep -q "not complete: the kernel's queue of events ran over (fs.inotify.max_queued_events is [0-9]" "$W/ah.out" || why+="(ah) more events than the kernel keeps: exit $x [$(tail -c 200 "$W/ah.out")]; "
chmod a-w "$h/toy/dir"; aa ai; x=$?; chmod u+w "$h/toy/dir"; [ $x = 0 ] && [ -s "$W/ai.json" ] || why+="(ai) a read-only directory in the harness: exit $x, notes $([ -s "$W/ai.json" ] && echo there || echo missing) [$(tail -c 200 "$W/ai.out")]; "
aa ab; x=$?; (cd "$h" && bash $T/lib_copy.sh "$W/plain") > "$W/plain.log" 2>&1; p=$?; [ $x$p = 00 ] && [ -e "$W/plain/toy/b" ] && [ -e "$W/ab.o/y/toy/own" ] && diff -r "$W/ab.o/x" "$W/plain" > "$W/ab.diff" 2>&1 || why+="(ab) the two copies: exit $x, $p [$(head -c 200 "$W/ab.diff") $(tail -c 200 "$W/ab.out")]; "
(cd "$h" && bash $T/lib_copy.sh "$W/plain") > "$W/again.log" 2>&1 && why+="(ab) a directory that is not empty: not refused; "
[ -z "$(ls -d "$W"/*.copies.* 2>/dev/null)" ] || why+="(ac) watch left its copies: $(ls -d "$W"/*.copies.* | head -2 | tr '\n' ' '); "
# (s) h-one is a deployment of the first suite
s=$(cd "$W/h-one" && python3 -I -B - "$W" <<'P' 2>&1
import os, sys
sys.path.insert(0, "scripts")
import freeze_table as f
root = os.getcwd()
def reads(k, top=2, less=None):
    out = f"{sys.argv[1]}/s-{k}"; os.mkdir(out); n = f.Notes(root, "run_controls.sh", out); wd = {rel: w for w, (kind, rel, _) in n.wd.items() if kind == "in"}
    def opened(rel):   # as inotify tells it: a directory by its parent's watch, the top one by its own
        d, _, name = rel.rstrip("/").rpartition("/"); n.event(wd[d + "/" if d else ""], f.OPEN | (f.ISDIR if rel.endswith("/") or not rel else 0), name)
    env = ["config/hosts.env"] if os.path.isfile("config/hosts.env") else []; once = sorted(set(n.dirs) - {""})
    code = [d for d in once if d.split("/")[0] in f.CODE]
    ends = [*[""] * top, *once, *once, *code, *env, *env]
    if k.startswith("pair"):   # two digests at a time: every other file is opened by both before its event is read, so told once
        rels = ["DEPLOYED_MANIFEST.sha256"] * 2 + [x for i, f in enumerate(n.order) for x in [f] * (1 + i % 2)] + ends * 2
    else:
        rels = ["DEPLOYED_MANIFEST.sha256", *n.order, *ends]
    for rel in rels:
        if rel != less:
            opened(rel)
    n.give_back(n.passes); return len(n.units["run_controls.sh"]["reads"])
got = [reads("two"), reads("one", 1), reads("file", 1, "toy/b"), reads("dir", 1, "toy/dir/"), reads("pair"), reads("pairfile", 2, "toy/b")]
os.unlink("config/hosts.env"); got += [reads("none", 1), reads("none2"), reads("nonefile", 1, "toy/b"), reads("nonedir", 1, "toy/dir/")]
own = got[0]; print(" ".join("out" if x == own else "in" for x in got), own)
P
)
[ "$s" = "out out in in out in out out in in 1" ] || why+="(s) the digest's events: [$(tail -c 200 <<< "$s")], want [out out in in out in out out in in 1]; "
if [ -z "$why" ]; then
  echo "c181_freeze_table OK (a) nothing changed: 0; (b) a file of one script, (c) a new file in a directory it listed, (d) a file read in a jail: that script alone; (e) a file of the runner: it and the script given its result; (f) a file that no script opened: 0 and a note, the harness digest left out; (g) a control not OK: again; (h) notes of another commit: 2; (i) a script seen twice: 125, no record; (j) evidence, and a text that no script read: 0, named; a text that a script read: that script; (k) another .md file: again; (l) a part of another script: that script; (m) copies of the harness, by tar and in the manifest's order: every file read, (n) with the digest right after; (o) a file in a new directory, one gone with its directory: the script that listed above it; (p) a script that ended early, a WRONG before an OK: no whole run; (q) notes for what is not asked; (r) an empty file; (s) the digest with its two listings of the top joined, and without a hosts.env: left out, two at a time too, without a file or a listing: counted; copies by lib_copy.sh: (t) a file that the copy only holds is not read, (u) one opened there is, (v) as is a directory made anew there, (w) the digest taken there left out, (x) with one in the harness at the same time too; (y) without the watcher every file counts; (z) a text for no script that opened them all; (aa) no notes on a copy: 125 and no copy; (ab) the same copy with and without the watcher; (ac) the tree it copies from changed: 125; (ad) what is moved out of a copy or renamed there is read; (ae), (af) no answer, or no question: no copy; (ag) a copy that the watcher cannot see, (ah) more events than the kernel keeps: 125; (ai) a read-only directory: the notes are there; (aj) a file that only the run before the last opened: that script, (ak) also one that had opened every text then; (al) with the notes of later runs: a script that changed itself is named until it has a run, (am) and one whose last run was not OK; (as) such a run stays in a merged record until there is a whole one, (at) and the next run is held against the whole one before"
else echo "c181_freeze_table WRONG $why"; exit 1; fi
