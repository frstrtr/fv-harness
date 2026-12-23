#!/bin/bash -p
# bash -p (no BASH_ENV, ENV, SHELLOPTS or exported functions); TMOUT, FUNCNEST and POSIXLY_CORRECT unset, posix mode off.
unset -v TMOUT FUNCNEST POSIXLY_CORRECT; set +o posix
# spec_check.sh — the gate's three spec stages (spec_sat, spec_mutation, spec_code) on a draft spec that has no lock yet.
#
#   spec_check.sh --project DIR --out DIR
#
# For the author of a spec, before the signature: do the kills and the companions of this draft hold, and does its
# compiled code rest on nothing unproved, by the gate's own checkers? It takes no lock and no signature, judges no solution and gives no verdict: only verify_proof.sh does, on a
# signed lock. It is not a stage of the gate, and nothing in the gate calls it.
#
# It runs scripts/spec_stages.sh, the code the gate runs, on a copy of the project's spec side (every file but .lake,
# .git and spec/solution, as spec_lock.sh would list them), made in a new directory OUT/draft-spec-check.XXXXXX. The
# project is only read. Every Lean process runs in the jail of lib.sh (sbx: no network, home and /tmp masked).
#
# The first line of the output is "DRAFT SPEC CHECK — NOT COUNTABLE ...". The same line heads every log of the run, the
# JSON files hold "development": {"countable": false}, and scripts/evidence_guard.py refuses each of these, and any file
# under a directory named draft-spec-check.*.
#
# Exit, never one of the gate's (0 PASS, 1 FAIL, 2 BLOCKED, 3 ERROR):
#   20  all three stages passed on this draft
#   21  a stage failed: its lines name the theorem or the mutant
#   22  refused before anything was built: usage, a file the lock would refuse, no spec_methods ["sat", "mutation"],
#       another axiom list than the harness's, or a finding of the spec lint
#   23  no result (the draft does not build, a checker did not finish, the copy changed, the disk floor, a signal)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/lib.sh"
MARK="DRAFT SPEC CHECK — NOT COUNTABLE"
exec 3>&1   # the output: a trap that runs while a command writes to a log still prints its lines here
RUN=""
finish() { # finish EXIT RESULT WHY: mark the run's files, write spec_check.json, print the result
  local code="$1" f t
  trap - EXIT HUP INT TERM
  if [ -n "$RUN" ]; then
    for f in "$RUN"/stages/*.log; do
      [ -f "$f" ] || continue
      t="$f.marked"; { echo "$MARK (scripts/spec_check.sh)"; cat -- "$f"; } > "$t" && mv -f -- "$t" "$f"
    done
    if [ -s "$RUN/spec_mutation.json" ]; then
      jq -c '. + {development: {countable: false, kind: "draft spec check"}}' "$RUN/spec_mutation.json" > "$RUN/m.json" \
        && mv -f "$RUN/m.json" "$RUN/spec_mutation.json" || rm -f -- "$RUN/spec_mutation.json"
    fi
    jq -n --arg r "$2" --arg w "$3" --arg sat "$(stage_get spec_sat)" --arg mut "$(stage_get spec_mutation)" --arg code "$(stage_get spec_code)" \
      --arg files "$(sha256sum < "$RUN/draft.manifest" 2>/dev/null | cut -d' ' -f1)" \
      '{development: {countable: false, kind: "draft spec check"}, result: $r, why: $w,
        stages: {spec_sat: $sat, spec_mutation: $mut, spec_code: $code}, draft_manifest_sha256: $files}' > "$RUN/spec_check.json"
    echo "run $RUN" >&3
  fi
  echo "DRAFT-SPEC-CHECK $2${3:+: $3}" >&3
  exit "$code"
}
# lib.sh's die exits 3, the gate's ERROR. In a subshell (a stage's own) it ends that subshell alone, as in the gate.
die() { if [ "$BASH_SUBSHELL" -gt 0 ]; then echo "error: $*" >&2; exit 3; fi; finish 23 ERROR "$*"; }
echo "$MARK: no lock, no signature, no verdict; only verify_proof.sh on a signed lock gives one"
trap 'finish 23 ERROR "stopped by a signal"' HUP INT TERM
trap 'finish 23 ERROR "the check ended early"' EXIT

proj=""; out=""
while [ $# -gt 0 ]; do
  case "$1" in
    --project) proj="${2:-}"; shift; [ $# -eq 0 ] || shift ;;
    --out) out="${2:-}"; shift; [ $# -eq 0 ] || shift ;;
    *) finish 22 REFUSED "unknown argument $1 (usage: $0 --project DIR --out DIR)" ;;
  esac
done
[ -n "$proj" ] && [ -d "$proj" ] && [ -n "$out" ] && [ -d "$out" ] || finish 22 REFUSED "usage: $0 --project DIR --out DIR (both exist)"
proj="$(cd "$proj" && pwd)" && out="$(cd "$out" && pwd)" || finish 22 REFUSED "a directory that cannot be entered"
case "$out/" in "$proj"/*) finish 22 REFUSED "--out is inside the project" ;; esac
RUN=$(mktemp -d "$out/draft-spec-check.XXXXXX") || { RUN=""; finish 23 ERROR "cannot make the run directory under $out"; }
export RUN; mkdir "$RUN/stages" "$RUN/exports" "$RUN/trusted" && mkdir -m 700 "$RUN/tmp" || finish 23 ERROR "cannot make the run directory"
export TMPDIR="$RUN/tmp" PATH="$LEAN_TC/bin:/usr/bin:/bin"
LAKE="$LEAN_TC/bin/lake"; cfg="$RUN/trusted/comparator.json"
disk() { "$HERE/disk_guard.sh" check > "$RUN/stages/disk.log" 2>&1 || finish 23 ERROR "$(head -1 "$RUN/stages/disk.log")"; }
disk
cpuw=$(cpuset_why); [ -z "$cpuw" ] || finish 23 ERROR "$cpuw"

# ---- the copy: the files a lock of this project would list, regular files only -------------------------------------
odd=$(cd "$proj" && find . \( -path ./.lake -o -path ./.git -o -path "./$FV_SOLUTION_REL" \) -prune -o ! -type f ! -type d -print | head -3 | paste -sd' ') \
  || finish 23 ERROR "the project cannot be listed"
[ -z "$odd" ] || finish 22 REFUSED "not a regular file: $odd"
(cd "$proj" && find . \( -path ./.lake -o -path ./.git -o -path "./$FV_SOLUTION_REL" \) -prune -o -type f -print0 \
  | xargs -0 -r cp --parents --no-dereference --no-preserve=mode -t "$RUN/trusted") || finish 23 ERROR "the project cannot be copied"
odd=$(cd "$RUN/trusted" && find . ! -type f ! -type d -print | head -3 | paste -sd' ')   # replaced by a link while it was copied
[ -z "$odd" ] || finish 22 REFUSED "not a regular file: $odd"
manifest() { (cd "$RUN/trusted" && find . -path ./.lake -prune -o -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum); }
manifest > "$RUN/draft.manifest" && [ -s "$RUN/draft.manifest" ] || finish 23 ERROR "the copy cannot be read"
find "$RUN/trusted" -type f -exec chmod a-w {} + || finish 23 ERROR "the copy cannot be made read-only"
MANIFEST_SHA=$(sha256sum < "$RUN/draft.manifest")
# spec_stages.sh calls this before a stage reads the tree; the gate's own compares with the lock, this with the copy as made.
check_trees() { # check_trees STEP ...
  disk
  [ "$(sha256sum < "$RUN/draft.manifest")" = "$MANIFEST_SHA" ] && [ "$(manifest)" = "$(cat "$RUN/draft.manifest")" ] \
    || finish 23 ERROR "the copy of the draft changed before $1"
}
. "$HERE/spec_stages.sh"

# ---- what the gate asks of the configuration, and the spec lint, before anything is built --------------------------
jq -e 'type == "object"' "$cfg" > /dev/null 2>&1 || finish 22 REFUSED "comparator.json is missing or not a JSON object"
jq -e '((.spec_methods // []) | (index("sat") and index("mutation"))) and (.mutation | type == "object")' "$cfg" > /dev/null 2>&1 \
  || finish 22 REFUSED 'comparator.json has no "spec_methods": ["sat", "mutation"] with a mutation section: the gate would skip a stage'
got=$(jq -r '.permitted_axioms | sort | join(" ")' "$cfg" 2>/dev/null)
want=$(tr ' ' '\n' <<< "$FV_PERMITTED_AXIOMS" | grep . | LC_ALL=C sort | paste -sd' ')
[ "$(tr ' ' '\n' <<< "$got" | LC_ALL=C sort | paste -sd' ')" = "$want" ] || finish 22 REFUSED "comparator.json permitted_axioms [$(head -c 200 <<< "$got")] are not the harness's [$want]"
bad=$(plain_names "$cfg" '.challenge_module') && [ -z "$bad" ] || finish 22 REFUSED "challenge_module is not a plain Lean name"
if ! spec_lint > "$RUN/stages/spec_lint.log" 2>&1; then
  cat "$RUN/stages/spec_lint.log"; finish 22 REFUSED "the spec lint: $(grep -c '^SPEC-LINT ' "$RUN/stages/spec_lint.log") finding(s)"
fi

# ---- the build, as the gate builds the solution-free tree ---------------------------------------------------------
chal_mod=$(jq -r .challenge_module "$cfg")
check_trees build
mkdir "$RUN/trusted/.lake" || finish 23 ERROR "cannot make .lake"
if ! sbx --ro "$RUN/trusted" --rw "$RUN/trusted/.lake" --chdir "$RUN/trusted" -- "$LAKE" build "$chal_mod" > "$RUN/stages/build.log" 2>&1; then
  grep -A4 'error' "$RUN/stages/build.log" | head -40; finish 23 ERROR "the draft does not build (stages/build.log)"
fi

# ---- the three stages ----------------------------------------------------------------------------------------------
spec_sat_stage
spec_mutation_stage
spec_code_stage
grep -hE '^SPEC-' "$RUN/stages/spec_sat.log" "$RUN/stages/spec_mutation.log" "$RUN/stages/spec_code.log"
all="spec_sat $(stage_get spec_sat), spec_mutation $(stage_get spec_mutation), spec_code $(stage_get spec_code)"
case "$all" in
  "spec_sat PASS, spec_mutation PASS, spec_code PASS") finish 20 PASSED "all three stages passed on this draft" ;;
  *ERROR*|*SKIP*|*MISSING*) finish 23 ERROR "$all (stages/*.log)" ;;
  *) finish 21 FAILED "$all" ;;
esac
