#!/bin/bash -p
# bash -p (no BASH_ENV, ENV, SHELLOPTS or exported functions); TMOUT, FUNCNEST and POSIXLY_CORRECT unset, posix mode off.
unset -v TMOUT FUNCNEST POSIXLY_CORRECT; set +o posix
# spec_check.sh — the gate's three spec stages (spec_sat, spec_mutation, spec_code) on a draft spec that has no lock yet.
#
#   spec_check.sh --project DIR --out DIR
#
# For the author of a spec, before the signature: do the kills and the companions of this draft hold, and does its
# compiled code rest on nothing unproved, by the gate's own checkers? It takes no lock and no signature, judges no
# solution and gives no verdict: only verify_proof.sh does, on a signed lock. Nothing in the gate calls it.
#
# What it runs is the gate's code (scripts/spec_stages.sh) in the gate's environment (env -i, the C locale), on a copy
# of the files that spec_lock.sh would list, staged by the gate's own command, with the gate's own conditions before the
# stages: the toolchain's pinned digest, the axiom list, the spec lint, the Lake configuration rule, the build and the
# export of the challenge. The project is only read. Every Lean process runs in the jail of lib.sh (sbx: no network).
#
# Two processes. This one sources nothing and reads nothing of the project; it alone writes to the output, so no text of
# the project or of a build can pass for its lines. It starts the check as a process group of its own, whose files all
# lie in OUT/draft-spec-check.XXXXXX/work. At the end it copies the logs and results out of work/, each headed by the line
# "DRAFT SPEC CHECK — NOT COUNTABLE ..." (the JSON ones with "development": {"countable": false}), and removes work/.
# scripts/evidence_guard.py refuses every one of these files, the output, and any file under a directory named
# draft-spec-check.*. (Only a check whose outer process was killed outright, SIGKILL, leaves work/ behind, unmarked but
# under that directory name; the check itself then stops within seconds.) A log that a message names as stages/X.log is
# X.log there, and spec_code/build.log is spec_code.build.log.
#
# "draft manifest digest" in the output is the digest `spec_lock.sh lock` prints for the same files: a lock with another
# digest is a lock of other files than the ones checked here.
#
# Exit, never one of the gate's (0 PASS, 1 FAIL, 2 BLOCKED, 3 ERROR):
#   20  PASSED: all three stages passed on this draft
#   21  FAILED: a stage failed; its lines name the theorem, the mutant or the module
#   22  REFUSED before anything was built: usage, a file the lock or the gate's staging would refuse, no spec_methods
#       ["sat", "mutation"], another axiom list than the harness's, a finding of the spec lint or of the Lake rule
#   23  ERROR, no result (the draft does not build or export, a checker did not finish, the toolchain is not the pinned
#       one, the disk floor, a signal)
MARK="DRAFT SPEC CHECK — NOT COUNTABLE"

# ================================ the check itself (the second process) ===============================================
inner() { # inner WORK PROJECT: ends with WORK/result: the result, then the reason
  set -uo pipefail
  # Stops with the outer process, however that one ends: when this process is gone or has another parent, its group is
  # killed (the outer process kills it too, at every end of its own).
  ( while [ "$(cut -d' ' -f4 "/proc/$$/stat" 2>/dev/null)" = "$PPID" ]; do sleep 2; done; kill -KILL -- "-$$" ) > /dev/null 2>&1 &
  RUN="$1"; local proj="$2" got want want_ax tc bad
  export RUN TMPDIR="$RUN/tmp"
  # shellcheck source=lib.sh
  . "$HERE/lib.sh"
  result() { printf '%s\n%s\n' "$1" "$2" > "$RUN/result.new" && mv -T "$RUN/result.new" "$RUN/result"; exit 24; }
  # lib.sh's die exits 3; in a subshell (a stage's own) it ends that subshell alone, as in the gate
  die() { if [ "$BASH_SUBSHELL" -gt 0 ]; then echo "error: $*" >&2; exit 3; fi; result ERROR "$*"; }
  export PATH="$LEAN_TC/bin:/usr/bin:/bin"
  LAKE="$LEAN_TC/bin/lake"; cfg="$RUN/trusted/comparator.json"
  disk() { # the floor, on the harness's file system and on the run's
    "$HERE/disk_guard.sh" check > "$RUN/stages/disk.log" 2>&1 && FV_ROOT="$RUN" "$HERE/disk_guard.sh" check >> "$RUN/stages/disk.log" 2>&1 \
      || result ERROR "$(head -1 "$RUN/stages/disk.log")"; }
  disk
  bad=$(cpuset_why); [ -z "$bad" ] || result ERROR "$bad"
  tc=$("$HERE/tree_digest.sh" "$LEAN_TC" 2> "$RUN/stages/toolchain.log") || result ERROR "the Lean toolchain at $LEAN_TC cannot be read"
  echo "lean toolchain $LEAN_TC tree $tc pinned=${FV_LEAN_TC_TREE_SHA256:-none}" >> "$RUN/stages/toolchain.log"
  [ -z "${FV_LEAN_TC_TREE_SHA256:-}" ] || [ "$tc" = "$FV_LEAN_TC_TREE_SHA256" ] \
    || result ERROR "the Lean toolchain tree has digest $tc, not the host's pin: the gate is BLOCKED on it"

  # ---- the files a lock of this project lists, staged as verify_proof.sh stages them -------------------------------
  "$HERE/spec_lock.sh" lock "$proj" "$RUN/draft.manifest" > "$RUN/stages/draft.log" 2>&1 \
    || result REFUSED "spec_lock.sh refuses this tree: $(head -2 "$RUN/stages/draft.log" | paste -sd' ')"
  (cd "$proj" && cut -d' ' -f3- "$RUN/draft.manifest" | tr '\n' '\0' | xargs -0 cp --parents --no-preserve=mode -t "$RUN/trusted") >> "$RUN/stages/draft.log" 2>&1 \
    || result REFUSED "the gate could not stage these files (a name with a line end, a backslash or a leading -?): $(tail -1 "$RUN/stages/draft.log")"
  find "$RUN/trusted" -type f -exec chmod a-w {} + || result ERROR "the copy cannot be made read-only"
  want=$(sha256sum < "$RUN/draft.manifest")
  staged() { # every file of the manifest with its hash, and no other entry outside .lake
    [ "$(sha256sum < "$RUN/draft.manifest")" = "$want" ] && (cd "$RUN/trusted" && sha256sum --check --quiet --strict "$RUN/draft.manifest") > /dev/null 2>&1 \
      && [ "$(cd "$RUN/trusted" && find . -mindepth 1 -path ./.lake -prune -o ! -type d -printf '%P\n' | LC_ALL=C sort)" = "$(cut -d' ' -f3- "$RUN/draft.manifest" | LC_ALL=C sort)" ]; }
  staged || result ERROR "the project changed while it was copied"
  # spec_stages.sh calls this before a stage reads the tree; the gate's compares with the lock
  check_trees() { disk; staged || result ERROR "the copy of the draft changed before $1"; }
  # shellcheck source=spec_stages.sh
  . "$HERE/spec_stages.sh"

  # ---- the gate's conditions before the stages ---------------------------------------------------------------------
  jq -e 'type == "object"' "$cfg" > /dev/null 2>&1 || result REFUSED "comparator.json is missing or not a JSON object"
  got=$(jq -r '.permitted_axioms | sort | join(" ")' "$cfg" 2>/dev/null)
  want_ax=$(tr ' ' '\n' <<< "$FV_PERMITTED_AXIOMS" | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')
  [ "$got" = "$want_ax" ] || result REFUSED "comparator.json permitted_axioms [$got] are not the harness's [$want_ax]"
  jq -e '((.spec_methods // []) | (index("sat") and index("mutation"))) and (.mutation | type == "object")' "$cfg" > /dev/null 2>&1 \
    || result REFUSED 'comparator.json has no "spec_methods": ["sat", "mutation"] with a mutation section: the gate would skip a stage'
  spec_lint > "$RUN/stages/spec_lint.log" 2>&1 || result REFUSED "the spec lint: $(grep -c '^SPEC-LINT ' "$RUN/stages/spec_lint.log") finding(s)"
  lake_config_rule > "$RUN/stages/config.log" 2>&1 || result REFUSED "the gate's rule on the Lake configuration: $(head -1 "$RUN/stages/config.log")"
  chal_mod=$(jq -r .challenge_module "$cfg")
  export_names
  check_trees export
  build_export "$RUN/trusted" "$chal_mod" "$RUN/exports/challenge.ndjson" > "$RUN/stages/build.log" 2>&1 \
    || result ERROR "the draft does not build, or the challenge does not export (build.log)"

  # ---- the three stages --------------------------------------------------------------------------------------------
  spec_sat_stage
  spec_mutation_stage
  spec_code_stage
  got="spec_sat $(stage_get spec_sat), spec_mutation $(stage_get spec_mutation), spec_code $(stage_get spec_code)"
  case "$got" in
    "spec_sat PASS, spec_mutation PASS, spec_code PASS") result PASSED "all three stages passed on this draft" ;;
    *) if [[ "$got" =~ ^spec_sat\ (PASS|FAIL),\ spec_mutation\ (PASS|FAIL),\ spec_code\ (PASS|FAIL)$ ]]; then result FAILED "$got"; fi
       result ERROR "$got" ;;
  esac
}

HERE="$(cd "$(dirname "$0")" && pwd -P)"
if [ "${1:-}" = --inner ]; then   # only as the outer process starts it: in its work directory, leading its process group
  [[ "${2:-}" =~ /draft-spec-check\.[A-Za-z0-9]{6}/work$ ]] && [ -d "$2/stages" ] && [ $# -eq 3 ] && [ "$(cut -d' ' -f5 "/proc/$$/stat")" = $$ ] \
    || { echo "$MARK: --inner is not for a caller"; exit 24; }
  inner "$2" "$3"; exit 24   # inner ends the process itself
fi

# ================================ the outer process ===================================================================
top=""; pid=""
kill_check() { # the check's process group (this process started it, and it holds nothing else): TERM, then KILL
  local g="${pid:-$!}"; pid=""
  [ -n "$g" ] && kill -TERM -- "-$g" 2>/dev/null || return 0
  for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 -- "-$g" 2>/dev/null || break; sleep 0.2; done
  kill -KILL -- "-$g" 2>/dev/null; wait "$g" 2>/dev/null; }
line() { printf '%s' "$1" | LC_ALL=C tr '\000-\037\177' ' ' | LC_ALL=C cut -c1-600; }   # one line, whatever the text holds
marked() { # marked NAME FILE: FILE under the mark as NAME in the run directory; nothing of it is left if that fails
  { echo "$MARK (scripts/spec_check.sh)" && cat -- "$2"; } > "${top:?}/${1:?}" 2>/dev/null || { rm -f -- "${top:?}/${1:?}"; return 1; }; }
end() { # end RESULT WHY
  local r="$1" w="$2" f x code s ok=1
  trap '' $SIGS; trap - EXIT
  kill_check
  if [ -n "$top" ]; then
    if [ "$r" = PASSED ]; then for s in spec_sat spec_mutation spec_code; do
      [ "$(cat "$top/work/stages/$s.status" 2>/dev/null)" = PASS ] || { r=ERROR; w="the stage $s has no PASS"; }; done; fi
    for f in "$top/work"/stages/*.log "$top/work/inner.log" "$top/work/draft.manifest"; do
      [ ! -f "$f" ] || marked "$(basename "$f")" "$f" || ok=0
    done
    [ ! -f "$top/work/spec_code/build.log" ] || marked spec_code.build.log "$top/work/spec_code/build.log" || ok=0
    if [ -s "$top/work/spec_mutation.json" ]; then
      jq -c '. + {development: {countable: false, kind: "draft spec check"}}' "$top/work/spec_mutation.json" > "$top/spec_mutation.json" 2>/dev/null \
        || { ok=0; rm -f -- "${top:?}/spec_mutation.json"; }
    fi
    [ $ok = 1 ] || { r=ERROR; w="the results could not be written to $top"; }
    x=""; [ ! -s "$top/work/draft.manifest" ] || x=$(sha256sum < "$top/work/draft.manifest" | cut -d' ' -f1)
    jq -n --arg r "$r" --arg w "$(line "$w")" --arg x "$x" \
      '{development: {countable: false, kind: "draft spec check"}, result: $r, why: $w, draft_manifest_digest: $x}' > "$top/spec_check.json" 2>/dev/null \
      || { rm -f -- "${top:?}/spec_check.json"; r=ERROR; w="the results could not be written to $top"; }
    rm -rf -- "${top:?}/work" 2>/dev/null || echo "not removed: $(line "$top/work") (unmarked work files)"
    # The checkers' own lines; a line of a build is quoted, so that none can read like one of these.
    for f in spec_lint config spec_sat spec_mutation spec_code; do
      [ ! -f "$top/$f.log" ] || grep -aE '^(SPEC-|LAKE-CONFIG )' "$top/$f.log" | LC_ALL=C tr '\000-\010\013-\037\177' ' '; done
    [ "$r" != ERROR ] || [ ! -f "$top/build.log" ] || grep -A4 'error' "$top/build.log" | head -40 | sed 's/^/| /'
    [ -z "$x" ] || echo "draft manifest digest $x"
    echo "run $(line "$top")"
  fi
  case "$r" in PASSED) code=20 ;; FAILED) code=21 ;; REFUSED) code=22 ;; *) code=23; r=ERROR ;; esac
  echo "DRAFT-SPEC-CHECK $r: $(line "$w")"
  exit "$code"
}
SIGS="HUP INT QUIT TERM USR1 USR2 ALRM VTALRM PROF XCPU XFSZ PIPE IO PWR"   # the signals that end a process, KILL and faults aside
echo "$MARK: no lock, no signature, no verdict; only verify_proof.sh on a signed lock gives one"
trap 'end ERROR "the check ended early"' EXIT
trap 'end ERROR "stopped by a signal"' $SIGS
PATH=/usr/bin:/bin
usage="usage: spec_check.sh --project DIR --out DIR (both exist)"
proj=""; out=""
while [ $# -gt 0 ]; do
  case "$1" in
    --project) proj="${2:-}"; shift; [ $# -eq 0 ] || shift ;;
    --out) out="${2:-}"; shift; [ $# -eq 0 ] || shift ;;
    *) end REFUSED "unknown argument $1; $usage" ;;
  esac
done
[ -n "$proj" ] && [ -d "$proj" ] && [ -n "$out" ] && [ -d "$out" ] || end REFUSED "$usage"
proj="$(cd -- "$proj" && pwd -P)" && out="$(cd -- "$out" && pwd -P)" || end REFUSED "a directory that cannot be entered"
case "$out/" in "$proj"/*) end REFUSED "--out is inside the project" ;; esac
top=$(mktemp -d "$out/draft-spec-check.XXXXXX") || { top=""; end ERROR "cannot make the run directory under $out"; }
mkdir "$top/work" "$top/work/stages" "$top/work/exports" "$top/work/trusted" && mkdir -m 700 "$top/work/tmp" || end ERROR "cannot make the run directory"
# The variables the gate passes to its audit, and no other: the C locale, no setting of the caller's shell.
e=(HOME="${HOME:-/nonexistent}" USER="${USER:-}" PATH=/usr/bin:/bin)
for v in FV_ROOT FV_CPUSET FV_NICE FV_JOBS FV_DISK_FLOOR_GB; do [ -z "${!v:-}" ] || e+=("$v=${!v}"); done
set -m   # the check in a process group of its own
/usr/bin/env -i "${e[@]}" /bin/bash -p "$HERE/spec_check.sh" --inner "$top/work" "$proj" < /dev/null > "$top/work/inner.log" 2>&1 &
pid=$!
wait "$pid"; rc=$?
{ IFS= read -r r && IFS= read -r w; } < "$top/work/result" 2>/dev/null || { r=ERROR; w="the check ended without a result (exit $rc; inner.log)"; }
end "$r" "$w"
