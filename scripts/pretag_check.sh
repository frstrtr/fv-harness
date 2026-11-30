#!/usr/bin/env bash
# pretag_check.sh — run from the harness root before a release tag; exit 0 only if the tree is ready to tag:
#   1. no "TO-CONFIRM-BEFORE-TAG:" marker remains in any tracked file (a statement written ahead of an event the
#      release depends on, such as the owner's signatures, that was not confirmed and the marker removed);
#   2. scripts/evidence_guard.py passes every evidence directory (tests/*/evidence): nothing from a pre-sign
#      rehearsal is published as evidence.
# Prints what it finds; changes nothing.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 2
rc=0
marks=$(git grep -n -I "TO-CONFIRM-BEFORE-TAG:" -- . ':!scripts/pretag_check.sh' 2>/dev/null)
if [ -n "$marks" ]; then
  echo "pretag_check: FAIL unconfirmed statements (TO-CONFIRM-BEFORE-TAG):"; echo "$marks"; rc=1
else echo "pretag_check: no TO-CONFIRM-BEFORE-TAG marker"; fi
mapfile -t ev < <(ls -d tests/*/evidence 2>/dev/null)
if [ ${#ev[@]} -gt 0 ] && ! python3 -I -B scripts/evidence_guard.py "${ev[@]}"; then
  echo "pretag_check: FAIL evidence_guard"; rc=1
else echo "pretag_check: evidence_guard passes ${#ev[@]} evidence directories"; fi
[ $rc -eq 0 ] && echo "pretag_check: OK" || echo "pretag_check: NOT READY TO TAG"
exit $rc
