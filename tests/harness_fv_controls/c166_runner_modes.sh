#!/usr/bin/env bash
# c166_runner_modes.sh OUTDIR — control c166: the scripts the runners start by their path in the harness are executable.
# tests/harness_fv_controls/runner_modes.py lists each script that run_controls.sh, the run_*_controls.sh it calls
# and multihost_controls.sh execute in command position (not through bash, python3 or source; the sourced
# libraries are exempt by name).
#   (a) the list is not vacuous: at least 30 scripts, the fuzz, JS and TON runners and fuzz/run_fuzz.sh among them
#       (else ERROR: nothing was checked);
#   (b) each listed script exists and is executable in this harness (a deployment has no .git: its file modes come
#       from the commit through git archive);
#   (c) in a git checkout (hosted CI), each has mode 100755 in the index (git ls-files -s);
#   (d) the check sees a mode: a copy of the listed scripts in which one runner lost its execute bit is reported
#       by name (else ERROR).
# Red: the release candidate whose run_js_controls.sh was committed 100644 (run_controls.sh could not run the JS
# block: "Permission denied", exit 126) gives WRONG naming run_js_controls.sh, red-v042.txt.
# Prints one line "c166_runner_modes OK|WRONG|ERROR ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:?usage: c166_runner_modes.sh OUTDIR}"; mkdir -p "$OUT" || { echo "c166_runner_modes ERROR cannot make $OUT"; exit 1; }
RM="$ROOT/tests/harness_fv_controls/runner_modes.py"
gitarg=""; [ -e "$ROOT/.git" ] && gitarg="--git"
python3 -I "$RM" "$ROOT" --check $gitarg > "$OUT/c166-list.out" 2>&1; rc=$?
n=$(grep -cvE '^(NOTEXEC|MISSING|MODE|ERROR) ' "$OUT/c166-list.out")
if [ $rc -eq 2 ] || [ "$n" -lt 30 ]; then
  echo "c166_runner_modes ERROR the list of executed scripts is vacuous or unreadable: exit $rc, $n scripts [$(grep -m1 '^ERROR' "$OUT/c166-list.out" | cut -c1-200)]"
  exit 1
fi
# (d) the check itself: copies of the listed scripts, all executable, then one runner without its execute bit.
W=$(mktemp -d "$OUT/c166.XXXXXX") || { echo "c166_runner_modes ERROR mktemp failed"; exit 1; }
selfwhy=""
(cd "$ROOT" && tar -cf - tests/harness_fv_controls/run_controls.sh tests/harness_fv_controls/run_*_controls.sh \
  tests/harness_fv_controls/multihost_controls.sh \
  $(grep -vE '^(NOTEXEC|MISSING|MODE|ERROR) ' "$OUT/c166-list.out" | cut -d' ' -f1)) | tar -xf - -C "$W" \
  || selfwhy+="the copy of the listed scripts failed; "
if [ -z "$selfwhy" ]; then
  grep -vE '^(NOTEXEC|MISSING|MODE|ERROR) ' "$OUT/c166-list.out" | cut -d' ' -f1 | (cd "$W" && xargs chmod u+x) \
    || selfwhy+="chmod u+x on the copy failed; "
  python3 -I "$RM" "$W" --check > "$OUT/c166-self-a.out" 2>&1; sa=$?
  [ $sa -eq 0 ] || selfwhy+="the all-executable copy: exit $sa (want 0) [$(grep -m1 -E '^(NOTEXEC|MISSING|ERROR)' "$OUT/c166-self-a.out" | cut -c1-120)]; "
  chmod a-x "$W/tests/harness_fv_controls/run_jvm_controls.sh" || selfwhy+="chmod a-x on the copy failed; "
  python3 -I "$RM" "$W" --check > "$OUT/c166-self-b.out" 2>&1; sb=$?
  [ $sb -eq 1 ] && [ "$(grep -c '^NOTEXEC ' "$OUT/c166-self-b.out")" = 1 ] \
    && grep -q '^NOTEXEC tests/harness_fv_controls/run_jvm_controls.sh ' "$OUT/c166-self-b.out" \
    || selfwhy+="the copy with run_jvm_controls.sh not executable: exit $sb (want 1, that one script named) [$(grep -E '^(NOTEXEC|MISSING|ERROR)' "$OUT/c166-self-b.out" | tr '\n' ' ' | cut -c1-200)]; "
fi
if [ -n "$selfwhy" ]; then
  echo "c166_runner_modes ERROR (d) the check could not be shown to see a mode: $selfwhy"
  exit 1
fi
if [ $rc -eq 0 ]; then
  echo "c166_runner_modes OK (a) $n scripts executed directly; (b) each executable here; (c) $([ -n "$gitarg" ] && echo "each 100755 in git" || echo "not a git checkout (a deployment): the commit's modes reach it through git archive"); (d) a copy with one runner not executable is reported by name"
elif grep -qE '^(NOTEXEC|MISSING|MODE) ' "$OUT/c166-list.out"; then
  echo "c166_runner_modes WRONG $(grep -E '^(NOTEXEC|MISSING|MODE) ' "$OUT/c166-list.out" | tr '\n' ';' | cut -c1-400)"
  exit 1
else
  echo "c166_runner_modes ERROR the check exited $rc without naming a script [$(tail -1 "$OUT/c166-list.out" | cut -c1-200)]"
  exit 1
fi
