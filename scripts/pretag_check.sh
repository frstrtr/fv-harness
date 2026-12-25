#!/usr/bin/env bash
# pretag_check.sh — run from the harness root before a release tag; exit 0 only if the tree is ready to tag:
#   1. no "TO-CONFIRM-BEFORE-TAG:" marker remains in any tracked file (a statement written ahead of an event the
#      release depends on, such as the owner's signatures, that was not confirmed and the marker removed);
#   2. scripts/evidence_guard.py passes every evidence directory (tests/*/evidence): nothing from a pre-sign
#      rehearsal is published as evidence. An evidence directory in which the guard checked no file (empty, or links
#      only) is exit 2: nothing was checked;
#   3. scripts/freeze_table.py table: no control script opened, in its last whole run, a file that has changed since. No
#      record of the runs, or a commit of it that this checkout does not have, is exit 2.
# Prints what it finds; changes nothing. Exit 0 ready, 1 not ready, 2 the check itself failed (e.g. not a git checkout).
set -uo pipefail
cd "$(dirname "$0")/.." || exit 2
rc=0
# git grep: 0 a marker found, 1 none; anything else (not a checkout, git missing or failing) is an error, never "none".
marks=$(git grep -n -I "TO-CONFIRM-BEFORE-TAG:" -- . ':!scripts/pretag_check.sh' 2>&1); grc=$?
if [ $grc -eq 0 ]; then
  echo "pretag_check: FAIL unconfirmed statements (TO-CONFIRM-BEFORE-TAG):"; echo "$marks"; rc=1
elif [ $grc -eq 1 ] && [ -z "$marks" ]; then echo "pretag_check: no TO-CONFIRM-BEFORE-TAG marker"
else echo "pretag_check: ERROR the marker search failed (git grep exit $grc): $(head -c 300 <<< "$marks")"; rc=2; fi
mapfile -t ev < <(ls -d tests/*/evidence 2>/dev/null)
if [ ${#ev[@]} -eq 0 ]; then
  echo "pretag_check: ERROR no evidence directory (tests/*/evidence): nothing to check"; rc=2
else
  gout=$(python3 -I -B scripts/evidence_guard.py "${ev[@]}"); g=$?; [ -z "$gout" ] || echo "$gout"
  nf=$(sed -n 's/^evidence_guard: \([0-9][0-9]*\) file(s) checked.*/\1/p' <<< "$gout" | tail -1)
  [ $g -ne 0 ] || [ "${nf:-0}" -gt 0 ] || g=2   # "passes" needs the guard's own count of files, and more than none
  case $g in
    0) echo "pretag_check: evidence_guard passes ${#ev[@]} evidence directories ($nf files)" ;;
    1) echo "pretag_check: FAIL evidence_guard"; [ $rc -eq 2 ] || rc=1 ;;   # a failed marker search stays exit 2
    *) echo "pretag_check: ERROR evidence_guard did not complete (exit $g)"; rc=2 ;;
  esac
fi
tout=$(python3 -I -B scripts/freeze_table.py table 2>&1); t=$?
case $t in
  0) echo "pretag_check: $(tail -1 <<< "$tout")" ;;
  1) echo "pretag_check: FAIL control scripts that must run again on this tree:"; grep -v '^ok ' <<< "$tout"; [ $rc -eq 2 ] || rc=1 ;;
  *) echo "pretag_check: ERROR the freeze table cannot be made (exit $t): $(tail -c 300 <<< "$tout")"; rc=2 ;;
esac
case $rc in 0) echo "pretag_check: OK" ;; 1) echo "pretag_check: NOT READY TO TAG" ;; *) echo "pretag_check: NOT READY TO TAG (the check itself failed)" ;; esac
exit $rc
