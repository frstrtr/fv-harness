#!/usr/bin/env bash
# c161_collect_error.sh OUTDIR — controls c161 and c192, which test the suite's own file, run_controls.sh.
# Control c161: the suite keeps a control's ERROR line as ERROR. run_controls.sh's
# collect and report are taken from the file as they stand and run here on made-up runner output (nothing else of the
# suite runs):
#   (a) a runner that printed "c998_fake ERROR ..." and exited 2: one line for c998_fake, ERROR, and no WRONG line
#       (neither "no verdict line" nor "exited 2 without a WRONG line");
#   (b) a runner that printed nothing for c998_fake and exited 2: WRONG "no verdict line", and the runner's WRONG;
#   (c) a runner that printed "c998_fake OK ..." and exited 0: one OK line;
#   (d) a runner that also printed "c997_other OK ...", an id its list lacks: WRONG for that id, OK for c998_fake. (Up to
#       v0.4.4 the list of the fuzz block lacked c120, c123 and c124: had one printed no line, nothing would have told.)
# Red, in the control: the same functions with ERROR taken out of the two patterns (the suite before this control)
# give two WRONG lines in (a); collect without the look at its list gives OK in (d). Red: the tree before the fix.
#
# Control c192: no control falls between the parts of the suite (run_controls.sh --part,
# --parts, --join; the hosted CI runs the parts in separate jobs). The suite's own file is used, in a copy of the
# scripts where the controls of the part `spec` are stand-ins that print their lines at once; no gate and no campaign runs.
#   (a) the tree: --parts lists every control once; an unknown part, two parts in one word and an unknown option are refused;
#   (b) a planted control that stands in the suite and in no part, as a runner's id (also the second on its line), as a
#       report line and with quotes, (c) one listed
#       in two parts, (d) one listed that the suite never reports, (e) a block of the suite under another part's name:
#       each is exit 2 with the control's name, in the whole run, in a part, in --parts and in --join, and no OUTDIR is made;
#   (f) a real run of the part `spec`: exit 0, its first line says NOT COUNTABLE as a whole suite, it has the part's ids
#       only; joined with the other two parts' summaries: exit 0, every control counted;
#   (g) the same part killed before its second runner prints, and (h) killed after every line: the join fails, with the
#       controls that did not report in (g) and "stopped before its end" in both;
#   (i) the join also fails on: a part without a summary, a part with two, a control WRONG, a control in ERROR, one
#       missing line, a line twice, a control of another part, a summary of a whole run;
#   (j) a file left in the harness root by a control of a part that does not hold c114: WRONG in that part.
# Red, in the control: with check_parts not called, (b) to (e) are let through; with the join's look at the expected
# controls taken out, a missing line is let through; with its look at the last line taken out, (h) is.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:?usage: c161_collect_error.sh OUTDIR}"; mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"

c161() (   # a shell of its own, as c192: an exit ends this control only
RC="$ROOT/tests/harness_fv_controls/run_controls.sh"
fns=$(sed -n '/^report() {/,/^}/p; /^collect() {/,/^}/p' "$RC")
grep -q '^report() {' <<< "$fns" && grep -q '^collect() {' <<< "$fns" || { echo "c161_collect_error ERROR (a) setup: collect or report not found in run_controls.sh"; exit 2; }
run() { # run FUNCTIONS FILE EXIT -> the lines collect reports
  ( SUM="$OUT/sum.txt"; : > "$SUM"; skipped=0; fails=0; eval "$1"; collect fake "$2" "$3" c998_fake ) 2>&1
}
printf 'start c998_fake: SigIgn 0000000000000002\nc998_fake ERROR started with HUP, INT or QUIT ignored\n' > "$OUT/a.out"
printf 'some other text\n' > "$OUT/b.out"; printf 'c998_fake OK fine\n' > "$OUT/c.out"
r=""
a=$(run "$fns" "$OUT/a.out" 2)
[ "$(grep -c . <<< "$a")" = 1 ] && grep -qE '^c998_fake +ERROR +started with HUP, INT or QUIT ignored$' <<< "$a" || r+="(a) an ERROR line and exit 2: [$(tr '\n' '|' <<< "$a" | cut -c1-300)]; "
b=$(run "$fns" "$OUT/b.out" 2)
grep -qE '^c998_fake +WRONG +no verdict line' <<< "$b" && grep -qE '^fake_runner +WRONG +exited 2 without' <<< "$b" || r+="(b) no line and exit 2: [$(tr '\n' '|' <<< "$b" | cut -c1-300)]; "
c=$(run "$fns" "$OUT/c.out" 0)
[ "$(grep -c . <<< "$c")" = 1 ] && grep -qE '^c998_fake +OK +fine$' <<< "$c" || r+="(c) an OK line and exit 0: [$(tr '\n' '|' <<< "$c" | cut -c1-300)]; "
printf 'c998_fake OK fine\nc997_other OK fine too\n' > "$OUT/d.out"; d=$(run "$fns" "$OUT/d.out" 0)
[ "$(grep -c . <<< "$d")" = 2 ] && grep -qE '^c998_fake +OK +fine$' <<< "$d" && grep -qE '^c997_other +WRONG +not in the list ' <<< "$d" || r+="(d) an id that the list lacks: [$(tr '\n' '|' <<< "$d" | cut -c1-300)]; "
# The red in the control only where (a)-(c) pass: on a collect that does not take ERROR, (a) is already WRONG and the
# patterns to take out are not there.
old=$(sed 's/(OK|WRONG|ERROR|SKIP|SKIPPED) /(OK|WRONG|SKIP|SKIPPED) /; s/+(WRONG|ERROR) /+WRONG /' <<< "$fns")
if [ -n "$r" ]; then :
elif [ "$old" != "$fns" ]; then
  x=$(run "$old" "$OUT/a.out" 2)
  [ "$(grep -cE '^(c998_fake|fake_runner) +WRONG ' <<< "$x")" = 2 ] || r+="(red a) without ERROR in the patterns: [$(tr '\n' '|' <<< "$x" | cut -c1-300)], expected two WRONG lines; "
  old=$(grep -v 'not in the list of ids expected' <<< "$fns")
  x=$(run "$old" "$OUT/d.out" 0)
  [ "$old" != "$fns" ] && grep -qE '^c997_other +OK ' <<< "$x" || r+="(red d) without the look at the list: [$(tr '\n' '|' <<< "$x" | cut -c1-300)], expected OK for both; "
else echo "c161_collect_error ERROR (red a) setup: the red patch did not apply (collect's verdict patterns not found in run_controls.sh)"; exit 2; fi
if [ -z "$r" ]; then
  echo "c161_collect_error OK (a) a control's ERROR line with exit 2 is one ERROR line in the suite, no WRONG; (b) no line and exit 2: WRONG twice; (c) an OK line: OK; (d) a line of an id that the list lacks: WRONG; reds: without ERROR in collect's patterns (a) reads WRONG twice, without the look at the list (d) reads OK"
else echo "c161_collect_error WRONG $r"; exit 1; fi
)

c192() (
OUT="$OUT/parts"; mkdir -p "$OUT"
T=tests/harness_fv_controls; r=""
grep -c '^check_parts$' "$ROOT/$T/run_controls.sh" > /dev/null || { echo "c192_suite_parts WRONG the suite has no check of its parts (run_controls.sh --parts)"; exit 1; }
H="$OUT/h"; rm -rf "${OUT:?}/h" "${OUT:?}"/o-* "${OUT:?}"/s-*; mkdir -p "$H/$T"
cp -r "$ROOT/scripts" "$ROOT/config" "$H/"; cp "$ROOT/$T/run_controls.sh" "$ROOT/$T/run_go_controls.sh" "$H/$T/"
S="$H/$T/run_controls.sh"; cp "$S" "$OUT/suite.sh"
export FV_TEST_HOOK_FREE_KB=999999999 FV_DISK_INTERVAL_S=1   # the copy's disk guard: nothing of size is written here
stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" > "$H/$T/$1"; chmod +x "$H/$T/$1"; }
SPEC129='printf "%s OK stand-in\n" c129_spec_sat c130_spec_mutation c131_spec_methods_declared c133_spec_mutation_global c134_spec_mutation_coverage'
stub c128_falsify.sh 'echo "c128_falsify OK stand-in"'; stub c129_spec_methods.sh "$SPEC129"
suite() { (cd "$H" && timeout 60 bash "$S" "$@") 2>&1; }

# (a)
suite --parts > "$OUT/parts.txt"; x=$?; n=$(wc -l < "$OUT/parts.txt"); u=$(cut -d' ' -f2 "$OUT/parts.txt" | sort -u | wc -l)
{ [ $x = 0 ] && [ "$n" = "$u" ] && [ "$n" -gt 200 ] && [ "$(cut -d' ' -f1 "$OUT/parts.txt" | uniq | tr '\n' ' ')" = "gate campaigns spec " ]; } || r+="(a) exit $x, $n lines, $u controls; "
for a in "--part nosuch" "--part" "--nosuch"; do suite $a > "$OUT/a.out"; x=$?; [ $x = 2 ] || r+="(a) [$a] exit $x; "; done
suite --part "gate campaigns" "$OUT/o-a" > "$OUT/a.out"; x=$?; { [ $x = 2 ] && [ ! -e "$OUT/o-a" ]; } || r+="(a) two parts in one word: exit $x; "

plant() { # plant CASE: the change of CASE in the suite's copy
  cp "$OUT/suite.sh" "$S"
  case "$1" in
    b1) sed -i 's/^\(collect c88 .*\)$/\1\ncollect c999 "$OUT\/c999.out" 0 c999_planted/' "$S" ;;
    b2) sed -i 's/^\(collect c88 .*\)$/\1\n[ -e \/nowhere ] || report c999_planted OK "planted"/' "$S" ;;
    b3) sed -i 's/^\(collect c88 .*\)$/\1; collect c_999 "$OUT\/c999.out" 0 "c999_planted"/' "$S" ;;
    b4) sed -i 's/^\(collect c88 .*\)$/\1\n[ -e \/nowhere ] || report "c999_planted" OK "planted"/' "$S" ;;
    c) sed -i 's/^SPEC_IDS="/&c143_task_tmp /' "$S" ;;
    d) sed -i 's/^SPEC_IDS="/&c999_planted /' "$S" ;;
    e) sed -i 's/^if in_part spec; then$/if in_part campaigns; then/' "$S" ;;
  esac
  ! cmp -s "$OUT/suite.sh" "$S" || { echo "c192_suite_parts ERROR ($1) setup: the plant did not apply"; exit 2; }
}
for c in "b1 c999_planted is in no part" "b2 c999_planted is in no part" "b3 c999_planted is in no part" "b4 c999_planted is in no part" "c c143_task_tmp is in the list twice" "d c999_planted is listed" "e c129_spec_sat is listed in the part spec and stands in the block of campaigns"; do
  k=${c%% *}; w=${c#* }; plant "$k"
  for a in "$OUT/o-$k" "--part gate $OUT/o-$k" "--parts" "--join"; do
    o=$(suite $a); x=$?
    { [ $x = 2 ] && [[ "$o" == *"suite parts: $w"* ]] && [[ "$o" == *"nothing was run"* ]] && [ ! -e "$OUT/o-$k" ]; } || r+="($k) [${a%% *}] exit $x [${o:0:160}]; "
  done
  sed -i 's/^check_parts$/:/' "$S"; suite --parts > "$OUT/red.out"; x=$?; [ $x = 0 ] || r+="(red $k) without the check: exit $x; "
done
cp "$OUT/suite.sh" "$S"

# (f)
made() { { echo "SUITE PART $1 NOT COUNTABLE made up"; sed -n "s/^$1 \(.*\)/\1 OK made up/p" "$OUT/parts.txt"; echo "SUITE PART $1 ended"; } > "$OUT/s-$1"; }
made gate; made campaigns; G="$OUT/s-gate"; C="$OUT/s-campaigns"
suite --part spec "$OUT/o-f" > "$OUT/f.out"; x=$?; F="$OUT/o-f/summary.txt"
{ [ $x = 0 ] && [[ "$(head -n 1 "$F")" == "SUITE PART spec NOT COUNTABLE as a whole suite"* ]] \
  && [ "$(awk '$1 != "SUITE" { print "spec", $1 }' "$F" | sort)" = "$(grep '^spec ' "$OUT/parts.txt" | sort)" ]; } || r+="(f) the part: exit $x [$(tail -n 2 "$OUT/f.out" | tr '\n' ' ')]; "
join() { suite --join "$@" > "$OUT/join.out"; }
j() { # j CASE TEXT SUMMARY...: the join fails and says TEXT
  local k="$1" w="$2" x; shift 2; join "$@"; x=$?
  { [ $x = 1 ] && grep -F -- "$w" "$OUT/join.out" > /dev/null; } || r+="($k) exit $x, no [$w] in [$(head -n 2 "$OUT/join.out" | tr '\n' ' ')]; "
}
join "$G" "$C" "$F"; x=$?; f=$(grep "controls reported in the parts" "$OUT/join.out")
{ [ $x = 0 ] && [[ "$f" == "$n of $n controls"* ]] && grep "^NOT COUNTABLE as a whole suite" "$OUT/join.out" > /dev/null; } || r+="(f) the join: exit $x [$f]; "

# (g), (h)
stub c129_spec_methods.sh 'kill -KILL $PPID'; suite --part spec "$OUT/o-g" > "$OUT/g.out"; x=$?; [ $x != 0 ] || r+="(g) the part ended 0; "
j g "c129_spec_sat did not report" "$G" "$C" "$OUT/o-g/summary.txt"; j g "part spec stopped before its end" "$G" "$C" "$OUT/o-g/summary.txt"
stub c129_spec_methods.sh "$SPEC129"; sed '$d' "$F" > "$OUT/s-h"; j h "part spec stopped before its end" "$G" "$C" "$OUT/s-h"
! grep "did not report" "$OUT/join.out" > /dev/null || r+="(h) a control is missing; "

# (i)
j i1 "part campaigns: 0 summaries" "$G" "$F"; j i2 "part spec: 2 summaries" "$G" "$C" "$F" "$F"
sed 's/^c130_spec_mutation *OK/c130_spec_mutation WRONG/' "$F" > "$OUT/s-w"; j i3 "c130_spec_mutation WRONG" "$G" "$C" "$OUT/s-w"
sed 's/^c130_spec_mutation *OK/c130_spec_mutation ERROR/' "$F" > "$OUT/s-e"; j i4 "c130_spec_mutation ERROR" "$G" "$C" "$OUT/s-e"
sed '/^c130_spec_mutation /d' "$F" > "$OUT/s-m"; j i5 "c130_spec_mutation did not report" "$G" "$C" "$OUT/s-m"
sed '/^c130_spec_mutation /p' "$F" > "$OUT/s-d"; j i8 "c130_spec_mutation reported twice" "$G" "$C" "$OUT/s-d"
sed '2i c143_task_tmp OK planted' "$F" > "$OUT/s-o"; j i6 "c143_task_tmp is not a control of this part" "$G" "$C" "$OUT/s-o"
grep -v '^SUITE' "$F" > "$OUT/s-n"; j i7 "is not the summary of a part" "$G" "$C" "$OUT/s-n"

# (j)
stub c128_falsify.sh 'echo x > "$(dirname "$0")/../../crash-planted"; echo "c128_falsify OK stand-in"'
suite --part spec "$OUT/o-j" > "$OUT/j.out"; x=$?; rm -f "$H/crash-planted"
{ [ $x = 1 ] && grep -E '^stray_files +WRONG .*crash-planted' "$OUT/o-j/summary.txt" > /dev/null; } || r+="(j) exit $x [$(grep stray "$OUT/j.out")]; "
j j "stray_files WRONG" "$G" "$C" "$OUT/o-j/summary.txt"

# Red: the join without its look at the expected controls, and without its look at the last line.
red() { # red NAME LINE SUMMARY: the join's line that holds LINE taken out lets SUMMARY through
  awk -v w="$2" 'index($0, w) { next } { print }' "$OUT/suite.sh" > "$S"
  [ "$(($(wc -l < "$OUT/suite.sh") - $(wc -l < "$S")))" = 1 ] || { echo "c192_suite_parts ERROR (red $1) setup: the red patch did not apply"; exit 2; }
  join "$G" "$C" "$3"; local x=$?; [ $x = 0 ] || r+="(red $1) exit $x [$(head -n 1 "$OUT/join.out")]; "
}
red "a missing line" 'did not report"; bad=1' "$OUT/s-m"; red "the last line" 'stopped before its end"; bad=1' "$OUT/s-h"
cp "$OUT/suite.sh" "$S"

if [ -z "$r" ]; then
  echo "c192_suite_parts OK (a) $n controls, each in one of gate, campaigns, spec; (b) a planted control in no part, (c) in two, (d) listed but never reported, (e) a block under another part's name: exit 2 before anything runs; (f) a part says NOT COUNTABLE as a whole suite, and the three join: $n of $n; (g) a part killed midway, (h) one without its last line, (i) a missing or second summary, WRONG, ERROR, a missing line, a line twice, another part's control, a whole run's summary: the join fails; (j) a stray file is WRONG in its part; red: without the check of the list (b) to (e), without the look for controls that did not report a missing line, and without the look at the last line (h) is let through"
  exit 0
fi
echo "c192_suite_parts WRONG $r"; exit 1
)

c161; x161=$?; c192; x192=$?
exit $((x161 > x192 ? x161 : x192))
