#!/usr/bin/env bash
# c161_collect_error.sh OUTDIR — control c161: the suite keeps a control's ERROR line as ERROR. run_controls.sh's
# collect and report are taken from the file as they stand and run here on made-up runner output (nothing else of the
# suite runs):
#   (a) a runner that printed "c998_fake ERROR ..." and exited 2: one line for c998_fake, ERROR, and no WRONG line
#       (neither "no verdict line" nor "exited 2 without a WRONG line");
#   (b) a runner that printed nothing for c998_fake and exited 2: WRONG "no verdict line", and the runner's WRONG;
#   (c) a runner that printed "c998_fake OK ..." and exited 0: one OK line;
#   (d) a runner that also printed "c997_other OK ...", an id its list lacks: WRONG for that id, OK for c998_fake. (Up to
#       v0.4.4 the list of the fuzz block lacked c120, c123 and c124: had one printed no line, nothing would have told.)
# Red, in the control: the same functions with ERROR taken out of the two patterns (the suite before this control)
# give two WRONG lines in (a); collect without the look at its list gives OK in (d). Red on the tree before the fix: red-v042.txt.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:?usage: c161_collect_error.sh OUTDIR}"; mkdir -p "$OUT"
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
