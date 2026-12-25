#!/bin/bash -p
# -p: bash ignores BASH_ENV, ENV, SHELLOPTS and exported functions (an exported `sha256sum` or `ssh-keygen` function
# would otherwise shadow the tool); TMOUT, FUNCNEST and POSIXLY_CORRECT, which -p still imports, are unset (and posix
# mode left) before anything reads. Every bash script the gate runs starts the same way. A direct run still uses the
# caller's PATH; formal_task runs the gate with the system PATH.
unset -v TMOUT FUNCNEST POSIXLY_CORRECT; set +o posix
# verify_proof.sh — the isolated verification gate (Module 4).
#
#   verify_proof.sh --project DIR --lock LOCKFILE [--expect-fingerprint SHA256:...] [--out RUNDIR] [--git-base REV]
#
# Exit: 0 PASS, 1 FAIL (audit rejected), 2 BLOCKED (the lock check failed, the trusted, lock or staged files
#       changed during the gate, or the run directory already existed; nothing counted), 3 ERROR (no verdict reached).
#
# Stages (logs and statuses under RUNDIR/stages/, summary in RUNDIR/verdict.json):
#   lock              LOCKFILE.sig verifies, its signer equals the pinned fingerprint, and the
#                     trusted files equal the manifest (+ optional git diff gate) -> BLOCKED otherwise.
#                     The first output line is the signer: "SPEC-LOCK SIGNER principal=... fingerprint=..."
#   held_out          the locked files, copied once into a content-addressed read-only store
#                     ($FV_LOCK_STORE or $FV_ROOT/lock-store/<manifest sha256>) and verified -> BLOCKED otherwise;
#                     every staged tree comes from there, never again from the working tree
#   staged            each staged tree (trusted, full, native) re-hashed against the lock and its staging right
#                     before the builds, and again before every step that reads it (no unlisted file, no
#                     .lake before its first build) -> BLOCKED otherwise
#   lint              policy lint over the gate's one copy of spec/solution/, which the full and native trees are
#                     built from (re-hashed before each use)
#   ---- everything below runs in a fresh network namespace (only lo), as the invoking user ----
#   comparator_native lake comparator --paranoid: Lake builds and exports challenge and solution in
#                     its own bwrap sandbox, compares statements, checks axioms, runs leanchecker,
#                     leanchecker-paranoid, lean4lean, nanoda, con-leche, con-ron
#   export            the gate's own sandboxed builds; inert NDJSON exports of challenge (from a
#                     solution-free tree) and solution
#   comparator_export lake comparator on those exports (structure + axioms + leanchecker)
#   con_leche         bundled con-leche on the solution export   (exit 0 and "accepted N" required)
#   con_ron           bundled con-ron on the solution export     (exit 0 and "accepted N" required)
#   con_leche_compare con-leche master --compare challenge solution
#   spec_sat, spec_mutation, spec_code   the spec's own checks, on the solution-free tree (scripts/spec_stages.sh)
#
# The project is never built in place: the gate copies the lock, the locked files (through the store) and
# spec/solution (once) into RUNDIR and builds only there. Residual: a writer running as the gate's own user can edit
# the run directory between a check and the read it guards (the gate and the prover share one uid on the reference
# host). The staged trees are re-checked before each build and audit step and the solution copy before each staging,
# which narrows the window but cannot close it. The lock copies are re-hashed before the held-out step, before every
# audit step (gate_inner.sh, which reads the copy named in its environment and checks the copies' hash record against
# the hash this process kept) and before the verdict; the staging reads them right after the held-out check.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
# Set also where the caller's environment has neither (as under `env -i`).
HOME="${HOME:-$(getent passwd "$(id -u)" | cut -d: -f6)}"; USER="${USER:-$(id -un)}"; export HOME USER
. "$HERE/lib.sh"
cpuw=$(cpuset_why); [ -z "$cpuw" ] || { echo "CONFIG FAIL: $cpuw (no verdict reached)" >&2; exit 3; }

proj=""; lock=""; out=""; git_base=""; expect_fp=""
LOCK_SUMS_SHA=""   # set only once the lock copies are hashed below, never taken from the environment
while [ $# -gt 0 ]; do
  case "$1" in
    --project) proj="$2"; shift 2 ;;
    --lock) lock="$2"; shift 2 ;;
    --expect-fingerprint) expect_fp="$2"; shift 2 ;;
    --out) out="$2"; shift 2 ;;
    --git-base) git_base="$2"; shift 2 ;;
    *) die "unknown argument $1" ;;
  esac
done
[ -d "$proj" ] && [ -f "$lock" ] || die "usage: $0 --project DIR --lock LOCKFILE [--out RUNDIR] [--git-base REV]"
proj="$(cd "$proj" && pwd)"; lock="$(cd "$(dirname "$lock")" && pwd)/$(basename "$lock")"

# A fresh run directory, created here (mkdir fails on an existing one: nothing can be planted in it beforehand).
RUN="${out:-$FV_ROOT/runs/$(basename "$proj")-$(date +%Y%m%dT%H%M%S)-$$}"
mkdir -p "$(dirname "$RUN")"
if ! mkdir -- "$RUN" 2>/dev/null; then echo "BLOCKED: the run directory $RUN already exists (the gate needs a fresh one)" >&2; exit 2; fi
mkdir "$RUN/stages"
RUN="$(cd "$RUN" && pwd)"; export RUN

finish() { # finish EXITCODE VERDICT
  local code="$1" v="$2"
  # The lock copies once more: the verdict's lock_digest is read from them (a writer in the run after the last check).
  # Once their hashes are recorded, the record itself must be unchanged (its hash is kept in this process) and so
  # must the copies; a missing or emptied record fails closed.
  if [ -n "${LOCK_SUMS_SHA:-}" ] && ! lock_copies_ok; then
    echo "BLOCKED: the gate's copy of the lock changed before the verdict" > "$RUN/stages/lock_copy.log"
    stage_set lock_copy BLOCKED; cat "$RUN/stages/lock_copy.log"; code=2; v=BLOCKED
  fi
  set -- "$code" "$v"
  python3 -I "$HERE/verdict.py" "$RUN" "$2" "$1" "$proj" "$lock" "${LOCKC:-}" > "$RUN/verdict.json"
  note "verdict $2 (exit $1) — $RUN/verdict.json"
  [ -s "$RUN/signer.txt" ] && echo "SPEC-LOCK $(cat "$RUN/signer.txt")"
  exit "$1"
}

# Test hooks (FV_TEST_HOOK_*): for controls only. Each one set (exported or not) is recorded in verdict.json
# (test_hooks), and CLOSE refuses such a run.
#   FV_TEST_HOOK_GATE_EDIT=REL         after the lock check and the lint, append a line to the project's trusted file REL
#                                      (a writer racing the gate)
#   FV_TEST_HOOK_GATE_EDIT_STAGED=REL  after staging, append a line to RUN/trusted/REL (a writer in the run)
#   FV_TEST_HOOK_LOCK_SWAP=FILE        after the lock is copied, put FILE (a genuinely signed manifest) in its place
#                                      (a lock swapped for the check)
#   FV_TEST_HOOK_LOCK_LINK=TARGET      right before the signature is copied, replace it with a link to TARGET (a link
#                                      put in place between the gate's test and its copy)
#   FV_TEST_HOOK_LOCK_COPY_EDIT=1      after the lock check, append a line to the gate's copy of the lock (a writer in
#                                      the run directory)
#   FV_TEST_HOOK_LINT_BUILD=1          build a solution the lint FAILed (the gate stops before any build otherwise)
#   FV_TEST_HOOK_LINT_SWAP=FILE[:project]  after the lint, put FILE over spec/solution/Solution.lean in the project and
#                                      in the gate's copy (with :project, in the project only): a solution swapped after
#                                      the lint
#   FV_TEST_HOOK_INNER=STEP:ACTION:TREE[:REL]  in gate_inner.sh, right before the check of STEP (audit,
#                                      comparator_native, export, comparator_export, or end: after the last step): edit REL, plant REL, make .lake,
#                                      a link REL or a directory REL in RUN/TREE (TREE lock: the gate's lock copies)
#                                      (a writer in the run between the checks)
compgen -v | grep -E '^FV_TEST_HOOK_[A-Z0-9_]*$' | grep -vx FV_TEST_HOOK_REHEARSAL_KEY | LC_ALL=C sort > "$RUN/test_hooks.txt" || true
# The pre-sign rehearsal (tests/presign_rehearsal.sh) sets FV_TEST_HOOK_REHEARSAL_KEY=ID in its own environment: the
# whole suite runs on locks signed by a one-time key. It is recorded on its own (verdict.json "rehearsal": ID), not in
# test_hooks, so the suite's checks of test_hooks stay what they are; CLOSE then ends in REHEARSED, never CLOSED, and a
# record with it is refused by any CLOSE run without the same ID in its own environment.
if [ -n "${FV_TEST_HOOK_REHEARSAL_KEY+x}" ]; then
  [[ "$FV_TEST_HOOK_REHEARSAL_KEY" =~ ^[A-Za-z0-9._-]{8,64}$ ]] || { echo "BLOCKED: FV_TEST_HOOK_REHEARSAL_KEY is not an identifier of 8-64 [A-Za-z0-9._-]" > "$RUN/stages/rehearsal.log"
    stage_set rehearsal BLOCKED; cat "$RUN/stages/rehearsal.log"; finish 2 BLOCKED; }
  printf '%s\n' "$FV_TEST_HOOK_REHEARSAL_KEY" > "$RUN/rehearsal.txt"
fi
# Caller settings that change what the gate trusts (another pins file, another lock store): recorded by name in
# verdict.json (settings_overrides); CLOSE refuses such a verdict. formal_task.py never passes them.
# The values the gate trusts from config (config/pins.env, a site's config/hosts.env), which an exported variable can
# override: each is compared with a clean evaluation of config/ (same FV_ROOT), set or unset, and a caller value that
# config/ would not give is recorded the same way. FV_LEAN_TC_TREE_SHA256: the Lean toolchain tree pin (a caller could
# otherwise pin the tree its own FV_ROOT selects); FV_DISK_START_GB / FV_DISK_FLOOR_GB: the disk floors;
# FV_PERMITTED_AXIOMS: the axiom policy (set unconditionally by pins.env, compared so a change there cannot open it).
FV_CFG_TRUSTED="FV_LEAN_TC_TREE_SHA256 FV_DISK_START_GB FV_DISK_FLOOR_GB FV_PERMITTED_AXIOMS"
cfg_vals() { local v; for v in "$@"; do if [ -n "${!v+x}" ]; then printf '%s=%s\n' "$v" "${!v}"; else printf '%s unset\n' "$v"; fi; done; }
fv_cfg_clean=$(/usr/bin/env -i HOME="$HOME" FV_ROOT="$FV_ROOT" PATH=/usr/bin:/bin /bin/bash -p -c \
  '. "$1"; shift; for v; do if [ -n "${!v+x}" ]; then printf "%s=%s\n" "$v" "${!v}"; else printf "%s unset\n" "$v"; fi; done' \
  _ "$HERE/../config/pins.env" $FV_CFG_TRUSTED 2>/dev/null)
# shellcheck disable=SC2086
fv_cfg_caller=$(cfg_vals $FV_CFG_TRUSTED)
{ for v in FV_SIGNER_PINS FV_LOCK_STORE; do [ -z "${!v:-}" ] || echo "$v"; done
  for v in $FV_CFG_TRUSTED; do
    [ "$(grep -E "^$v(=| unset$)" <<< "$fv_cfg_caller")" = "$(grep -E "^$v(=| unset$)" <<< "$fv_cfg_clean")" ] || echo "$v"; done
} > "$RUN/settings_overrides.txt"
# Disk guard: below FV_DISK_FLOOR_GB free (default 10 GiB) the gate does not start; gate_inner.sh checks again before
# every step. A run whose writes may fail is never a verdict (scripts/disk_guard.sh).
if ! "$HERE/disk_guard.sh" check > "$RUN/stages/disk.log" 2>&1; then stage_set disk ERROR; cat "$RUN/stages/disk.log"; finish 3 ERROR; fi
# The Lean toolchain tree (kernel, Lake, comparator, the bundled checkers): its digest (scripts/tree_digest.sh) is
# recorded in verdict.json, and when the host pins it (FV_LEAN_TC_TREE_SHA256 in config/hosts.env) a toolchain that
# differs is BLOCKED before anything is audited. An unpinned toolchain is recorded as such.
tc_got=$("$HERE/tree_digest.sh" "$LEAN_TC" 2> "$RUN/stages/toolchain.log") || { stage_set toolchain ERROR; cat "$RUN/stages/toolchain.log"; finish 3 ERROR; }
tc_pin="${FV_LEAN_TC_TREE_SHA256:-}"
tc_match=$( [ -z "$tc_pin" ] && echo unpinned || { [ "$tc_got" = "$tc_pin" ] && echo yes || echo no; })
jq -nc --arg p "$LEAN_TC" --arg g "$tc_got" --arg w "$tc_pin" --arg m "$tc_match" \
  '{lean_toolchain: $p, sha256: $g, pinned: (if $w == "" then null else $w end), match: $m}' > "$RUN/toolchain.json"
echo "lean toolchain $LEAN_TC tree $tc_got pinned=${tc_pin:-none} match=$tc_match" >> "$RUN/stages/toolchain.log"
if [ "$tc_match" = no ]; then
  stage_set toolchain BLOCKED; echo "BLOCKED: the Lean toolchain tree $LEAN_TC has digest $tc_got, not the host's pin $tc_pin"; finish 2 BLOCKED
fi

# The lock, its signature and its allowed signers are copied once into the fresh run directory, and everything after
# (the signature check, the content check, staging, the verdict's digest) reads only these copies.
mkdir "$RUN/lock"; LOCKC="$RUN/lock/$(basename "$lock")"; copies=()
for f in "$lock" "$lock.sig" "${lock%.sha256}.allowed_signers"; do
  [ -e "$f" ] || [ -L "$f" ] || continue
  [ -L "$f" ] && { echo "BLOCKED: $f is a symbolic link" > "$RUN/stages/lock.log"; stage_set lock BLOCKED; finish 2 BLOCKED; }
  if [ -n "${FV_TEST_HOOK_LOCK_LINK:-}" ] && [ "$f" = "$lock.sig" ]; then ln -sfn -- "$FV_TEST_HOOK_LOCK_LINK" "$f"; fi
  cp --no-dereference -- "$f" "$RUN/lock/" 2> "$RUN/stages/lock.log" \
    || { echo "ERROR: cannot copy $f" >> "$RUN/stages/lock.log"; stage_set lock ERROR; finish 3 ERROR; }
  # The copy is tested again: a link or a non-file put in place between the test above and the copy is caught here.
  c="$RUN/lock/$(basename "$f")"
  if [ -L "$c" ] || [ ! -f "$c" ]; then echo "BLOCKED: $f was replaced by a link or a non-file while it was copied" > "$RUN/stages/lock.log"
    stage_set lock BLOCKED; finish 2 BLOCKED; fi
  copies+=("$(basename "$f")")
done
# The copies' hashes, checked again before the held-out copy is used, before every step that reads a tree (gate_inner.sh) and
# before the verdict (a writer in the run directory after the check). Named one by one: a glob skips a dotfile.
(cd "$RUN/lock" && sha256sum -- "${copies[@]}" > "$RUN/lock.sha256sums")
# The record's own hash stays in this process (and goes to gate_inner.sh by its environment), never only in the run.
LOCK_SUMS_SHA=$(sha256sum < "$RUN/lock.sha256sums" | cut -d' ' -f1)
lock_copies_ok() {
  [ "$(sha256sum < "$RUN/lock.sha256sums" 2>/dev/null | cut -d' ' -f1)" = "$LOCK_SUMS_SHA" ] \
    && (cd "$RUN/lock" && sha256sum --check --quiet --strict "$RUN/lock.sha256sums") > /dev/null 2>&1
}
if [ -n "${FV_TEST_HOOK_LOCK_SWAP:-}" ]; then cp -- "$FV_TEST_HOOK_LOCK_SWAP" "$lock"; fi   # a genuine lock put back for the check
# lock.manifest is a link to the copy, for the record; nothing reads through it (every reader uses $LOCKC, and
# gate_inner.sh the copy named in its environment).
ln -s "lock/$(basename "$lock")" "$RUN/lock.manifest"
verify_tree() { # verify_tree DIR: DIR holds every locked file with its locked sha256
  (cd "$1" && sha256sum --check --quiet --strict "$LOCKC") > /dev/null 2>&1
}

# ---- stage: lock (signature, pinned signer, content) -----------------------------------------
expect=(); [ -n "$expect_fp" ] && expect=(--expect-fingerprint "$expect_fp")
(
  rc=0
  "$HERE/spec_lock.sh" check "$proj" "$LOCKC" "${expect[@]}" || rc=$?
  if [ "$rc" -eq 0 ] && [ -n "$git_base" ]; then
    # git without the caller's GIT_* (GIT_DIR, GIT_INDEX_FILE, GIT_OBJECT_DIRECTORY, GIT_CONFIG*, ...), without global or
    # system configuration, and ignoring replace objects; a repository with replace refs or grafts is BLOCKED.
    gitc() { /usr/bin/env -i HOME="$HOME" PATH=/usr/bin:/bin GIT_NO_REPLACE_OBJECTS=1 GIT_CONFIG_NOSYSTEM=1 \
               GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 git -C "$proj" "$@"; }
    # Fails closed: every git call's exit status is checked (a failed diff would otherwise read as "no change"), and
    # the base is resolved to a commit first, after --end-of-options (a base starting with "-" is never an option).
    if ! gp=$(gitc rev-parse --git-path info/grafts) || ! rewr=$(gitc for-each-ref --format='%(refname)' refs/replace/); then
      echo "BLOCKED: git diff gate: git cannot read the repository at $proj"; rc=2
    elif ! base_c=$(gitc rev-parse --verify --quiet --end-of-options "$git_base^{commit}"); then
      echo "BLOCKED: git diff gate: --git-base '$git_base' names no commit in $proj"; rc=2
    else
      case "$gp" in /*) ;; ?*) gp="$proj/$gp" ;; esac
      if [ -n "$rewr" ] || { [ -n "$gp" ] && [ -e "$gp" ]; }; then
        r1=${rewr%%$'\n'*}; echo "BLOCKED: git diff gate: the repository rewrites its history (${r1:-info/grafts})"; rc=2
      elif ! d=$(gitc diff --name-only --end-of-options "$base_c" -- . ":(exclude)$FV_SOLUTION_REL") \
           || ! u=$(gitc ls-files --others --exclude-standard -- . ":(exclude)$FV_SOLUTION_REL"); then
        echo "BLOCKED: git diff gate: git failed comparing with $git_base ($base_c)"; rc=2
      elif [ -n "$d$u" ]; then
        echo "BLOCKED: git diff gate vs $git_base (commit $base_c):"; [ -z "$d" ] || echo "$d"; [ -z "$u" ] || echo "$u"; rc=2
      else echo "OK: git diff gate vs $git_base clean outside $FV_SOLUTION_REL (commit $base_c)"; fi
    fi
  fi
  exit "$rc"
) > "$RUN/stages/lock.log" 2>&1 && lock_rc=0 || lock_rc=$?
# The signer comes first in everything the gate prints: the operator checks this fingerprint.
grep -m1 '^SIGNER ' "$RUN/stages/lock.log" > "$RUN/signer.txt" || echo "SIGNER principal=- fingerprint=- pinned=- match=no" > "$RUN/signer.txt"
echo "SPEC-LOCK $(cat "$RUN/signer.txt")"
grep -q 'match=yes' "$RUN/signer.txt" || grep -E '^!!!' "$RUN/stages/lock.log" || true
note "run dir $RUN"
[ "$lock_rc" -eq 0 ] && stage_set lock PASS || {
  rc=$lock_rc
  cat "$RUN/stages/lock.log"
  if [ "$rc" -eq 2 ]; then stage_set lock BLOCKED; finish 2 BLOCKED; fi
  stage_set lock ERROR; finish 3 ERROR
}

if [ -n "${FV_TEST_HOOK_LOCK_COPY_EDIT:-}" ]; then printf '\n' >> "$LOCKC"; fi   # a writer in the run after the check

# ---- the solution, copied once -------------------------------------------------------------------
# spec/solution is copied once into the run (links and other non-files kept as they are, never followed) and hashed;
# the lint reads that copy, and the full and native trees are built from it, re-hashed before each use. Nothing is
# read from the project's solution again (a prover racing the gate cannot pass the lint with one file and build
# another).
SOL="$RUN/solution"; mkdir -p "$SOL/$(dirname "$FV_SOLUTION_REL")"
if [ -d "$proj/$FV_SOLUTION_REL" ] && [ ! -L "$proj/$FV_SOLUTION_REL" ]; then
  cp -a --no-dereference -- "$proj/$FV_SOLUTION_REL" "$SOL/$FV_SOLUTION_REL" 2> "$RUN/stages/solution.log" \
    || { echo "ERROR: cannot copy $proj/$FV_SOLUTION_REL" >> "$RUN/stages/solution.log"; stage_set lint ERROR; finish 3 ERROR; }
fi
sol_list() { (cd "$SOL" && find "$FV_SOLUTION_REL" -type f -name '*.lean' -print0 2>/dev/null | LC_ALL=C sort -z | xargs -0 -r sha256sum) || true; }
sol_list > "$RUN/solution.manifest"
find "$SOL" -type f -exec chmod a-w {} + 2>/dev/null || true
verify_solution() { # the staged solution still holds exactly the files and hashes the lint saw
  [ "$(sol_list)" = "$(cat "$RUN/solution.manifest")" ]
}

# ---- stage: lint ----------------------------------------------------------------------------
# The imports a solution may name: Init, Std and the project's own modules, from the locked lakefile (a copy whose digest
# is the lock's; anything else, Init and Std only).
LAKEC=-; lk=$(awk '$2 == "lakefile.toml" { print $1 }' "$LOCKC")
if [ -n "$lk" ] && [ -f "$proj/lakefile.toml" ] && [ ! -L "$proj/lakefile.toml" ] && cp -- "$proj/lakefile.toml" "$RUN/lint-lakefile.toml" \
   && [ "$(sha256sum < "$RUN/lint-lakefile.toml" | cut -d' ' -f1)" = "$lk" ]; then LAKEC="$RUN/lint-lakefile.toml"; fi
if "$HERE/solution_lint.sh" "$SOL" "$LAKEC" > "$RUN/stages/lint.log" 2>&1; then stage_set lint PASS
else stage_set lint FAIL; fi
if [ -n "${FV_TEST_HOOK_LINT_SWAP:-}" ]; then   # a solution swapped after the lint
  swap="${FV_TEST_HOOK_LINT_SWAP%:project}"
  cp -- "$swap" "$proj/$FV_SOLUTION_REL/Solution.lean"
  if [ "$swap" = "$FV_TEST_HOOK_LINT_SWAP" ] && [ -f "$SOL/$FV_SOLUTION_REL/Solution.lean" ]; then
    chmod u+w "$SOL/$FV_SOLUTION_REL/Solution.lean"; cp -- "$swap" "$SOL/$FV_SOLUTION_REL/Solution.lean"
  fi
fi
# ---- the held-out copy -----------------------------------------------------------------------
# The locked files are copied once, after the check and the lint, into a content-addressed store named by the
# manifest's digest, made read-only, and verified against the manifest; the gate stages only from there,
# never again from the working tree (a writer between the check and the copy is caught here, BLOCKED).
if [ -n "${FV_TEST_HOOK_GATE_EDIT:-}" ]; then printf '\n-- FV_TEST_HOOK_GATE_EDIT\n' >> "$proj/$FV_TEST_HOOK_GATE_EDIT"; fi
if ! lock_copies_ok; then
  echo "BLOCKED: the gate's copy of the lock changed after the check" > "$RUN/stages/held_out.log"
  stage_set held_out BLOCKED; cat "$RUN/stages/held_out.log"; finish 2 BLOCKED
fi
STORE_DIR="${FV_LOCK_STORE:-$FV_ROOT/lock-store}"   # FV_LOCK_STORE: another store (controls)
STORE="$STORE_DIR/$(sha256sum < "$LOCKC" | cut -d' ' -f1)"
{
  # An entry that no longer matches its manifest (corrupted, emptied, a half-written copy) is moved aside and rebuilt.
  if [ -e "$STORE" ] && ! { [ -d "$STORE" ] && verify_tree "$STORE"; }; then
    echo "the store entry $STORE does not match the lock: moved aside, rebuilt"; mv -T -- "$STORE" "$STORE.bad.$(date +%s).$$"
  fi
  if [ ! -d "$STORE" ]; then
    mkdir -p "$STORE_DIR"; tmp=$(mktemp -d "$STORE_DIR/.new.XXXXXX")
    (cd "$proj" && cut -d' ' -f3- "$LOCKC" | tr '\n' '\0' | xargs -0 cp --parents --no-preserve=mode -t "$tmp")
    # The files read-only (their content is verified at every use anyway); the directories stay as created.
    if verify_tree "$tmp"; then find "$tmp" -type f -exec chmod a-w {} +; mv -T "$tmp" "$STORE" 2>/dev/null || rm -rf "$tmp"
    else echo "the working tree's trusted files differ from the lock after the check (a writer raced the gate)"; rm -rf "$tmp"; fi
  fi
  if [ -d "$STORE" ] && verify_tree "$STORE"; then echo "held-out copy $STORE: $(wc -l < "$LOCKC") files match the lock"
  else echo "BLOCKED: no held-out copy matches the lock"; false; fi
} > "$RUN/stages/held_out.log" 2>&1 && stage_set held_out PASS || { stage_set held_out BLOCKED; cat "$RUN/stages/held_out.log"; finish 2 BLOCKED; }

# A solution the lint refuses is not built (v0.4.2): its build-time code (an #eval, an initializer, a macro) would run in
# the gate's builds whatever the verdict says. FAIL at once, after the held-out copy and before every build; the solution's
# audit stages are SKIP. FV_TEST_HOOK_LINT_BUILD=1 (controls only: recorded in test_hooks, refused by CLOSE) builds it
# all the same, so that the comparator's and the kernels' own refusals stay tested (controls c2, c3a-c3c). A spec the
# spec lint refuses still ends ERROR, exit 3, as when the gate goes on (a broken spec is never masked by a FAIL): the
# spec lint (it only reads) runs here on the held-out copy of the locked files (what gate_inner.sh would read), and a finding ends the run as gate_inner.sh's would.
if [ "$(stage_get lint)" = FAIL ] && [ "${FV_TEST_HOOK_LINT_BUILD:-}" != 1 ]; then
  for s in comparator_native export comparator_export con_leche con_ron con_leche_compare; do stage_set "$s" SKIP; done
  echo "the solution lint FAILed: nothing of the solution is built (lint.log)" > "$RUN/stages/build.log"
  if ! python3 -I -B "$HERE/spec_lint.py" "$STORE" > "$RUN/stages/spec_lint.log" 2>&1; then
    for s in spec_sat spec_mutation spec_code; do cp "$RUN/stages/spec_lint.log" "$RUN/stages/$s.log"; stage_set "$s" ERROR; done
    : > "$RUN/stages/spec_lint.refused"; cat "$RUN/stages/spec_lint.log"; finish 3 ERROR
  fi
  cat "$RUN/stages/lint.log"; finish 1 FAIL
fi


# ---- staging: clean copies ------------------------------------------------------------------
stage_tree() { # stage_tree DEST WITH_SOLUTION
  local dest="$1"
  mkdir -p "$dest"
  # Trusted files from the held-out copy (read-only), never from the working tree.
  (cd "$STORE" && cut -d' ' -f3- "$LOCKC" | tr '\n' '\0' | xargs -0 cp --parents --no-preserve=mode -t "$dest")
  (cd "$dest" && cut -d' ' -f3- "$LOCKC" | tr '\n' '\0' | xargs -0 chmod a-w)
  if [ "$2" = yes ]; then
    # From the gate's own copy, the one the lint read, checked again first.
    verify_solution || { echo "BLOCKED: the gate's copy of the solution changed after the lint (before staging $(basename "$dest"))" \
      > "$RUN/stages/staged.log"; stage_set staged BLOCKED; cat "$RUN/stages/staged.log"; finish 2 BLOCKED; }
    mkdir -p "$dest/$FV_SOLUTION_REL"
    (cd "$SOL" && find "$FV_SOLUTION_REL" -type f -name '*.lean' -print0 | xargs -0 -r cp --parents --no-preserve=mode -t "$dest")
  fi
  # What this tree holds beyond the locked files, hashed as staged (gate_inner.sh re-checks both before each build).
  # The trusted tree has no solution directory: its staged manifest is empty (find on a missing path would stop the
  # gate under pipefail before the verdict).
  : > "$RUN/staged-$(basename "$dest").manifest"
  if [ -d "$dest/$FV_SOLUTION_REL" ]; then
    (cd "$dest" && find "$FV_SOLUTION_REL" -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum) > "$RUN/staged-$(basename "$dest").manifest"
  fi
  # A built tree holds exactly the solution the lint read.
  if [ "$2" = yes ] && ! cmp -s "$RUN/staged-$(basename "$dest").manifest" "$RUN/solution.manifest"; then
    echo "BLOCKED: the staged solution in $(basename "$dest") is not the one the lint read" > "$RUN/stages/staged.log"
    stage_set staged BLOCKED; cat "$RUN/stages/staged.log"; finish 2 BLOCKED
  fi
}
stage_tree "$RUN/trusted" no
stage_tree "$RUN/full" yes
stage_tree "$RUN/native" yes
if [ -n "${FV_TEST_HOOK_GATE_EDIT_STAGED:-}" ]; then
  chmod u+w "$RUN/trusted/$FV_TEST_HOOK_GATE_EDIT_STAGED"; printf '\n-- FV_TEST_HOOK_GATE_EDIT_STAGED\n' >> "$RUN/trusted/$FV_TEST_HOOK_GATE_EDIT_STAGED"
fi
# Every staged tree is re-hashed against the lock immediately before the builds (and again by gate_inner.sh).
bad_trees=""; for t in trusted full native; do verify_tree "$RUN/$t" || bad_trees+="$t "; done
if [ -n "$bad_trees" ]; then
  echo "BLOCKED: staged tree(s) differ from the lock: $bad_trees" > "$RUN/stages/staged.log"; stage_set staged BLOCKED
  cat "$RUN/stages/staged.log"; finish 2 BLOCKED
fi
echo "trusted, full, native: every locked file matches the lock" > "$RUN/stages/staged.log"; stage_set staged PASS
mkdir -p "$RUN/exports"
echo "$FV_PERMITTED_AXIOMS" > "$RUN/permitted_axioms.expected"
# The audit's temporary files (Lake's, the checkers') go to the run's own directory, never the host's /tmp: a fresh
# mode-700 RUN/tmp, passed as TMPDIR to gate_inner.sh (v0.3.4 and earlier: Lake left transient 0600 files in /tmp).
mkdir -m 700 "$RUN/tmp" || { echo "cannot create $RUN/tmp" > "$RUN/stages/netns.log"; stage_set netns ERROR; finish 3 ERROR; }

# ---- audit stages in a fresh network namespace ----------------------------------------------
if sudo -n true 2>/dev/null; then
  sudo -n unshare --net -- setpriv --reuid="$(id -u)" --regid="$(id -g)" --init-groups -- \
    env -i HOME="$HOME" USER="$USER" PATH="/usr/bin:/bin" FV_ROOT="$FV_ROOT" RUN="$RUN" TMPDIR="$RUN/tmp" \
    FV_CPUSET="$FV_CPUSET" FV_NICE="$FV_NICE" FV_JOBS="$FV_JOBS" FV_TEST_HOOK_INNER="${FV_TEST_HOOK_INNER:-}" \
    FV_DISK_FLOOR_GB="$FV_DISK_FLOOR_GB" ${FV_TEST_HOOK_FREE_KB:+FV_TEST_HOOK_FREE_KB="$FV_TEST_HOOK_FREE_KB"} ${FV_TEST_HOOK_FREE_KB_FILE:+FV_TEST_HOOK_FREE_KB_FILE="$FV_TEST_HOOK_FREE_KB_FILE"} \
    FV_LOCK_COPY="$(basename "$LOCKC")" FV_LOCK_SUMS_SHA="$LOCK_SUMS_SHA" \
    /bin/bash -p "$HERE/gate_inner.sh" > "$RUN/inner.log" 2>&1 || true
else
  echo "cannot create a network namespace (sudo -n unavailable)" > "$RUN/inner.log"
  stage_set netns ERROR
fi

# ---- verdict --------------------------------------------------------------------------------
any() { local want="$1"; shift; for s in "$@"; do [ "$(stage_get "$s")" = "$want" ] && return 0; done; return 1; }
AUDIT=(lint comparator_native export comparator_export con_leche con_ron con_leche_compare)
[ "$(stage_get staged)" = PASS ] || { cat "$RUN/stages/staged.log" 2>/dev/null; finish 2 BLOCKED; }
# Free space fell below the floor before or after a step: no verdict, whatever a stage said (a FAIL may be a write that
# failed). It wins over FAIL; only BLOCKED (a changed tree) comes first.
if [ "$(stage_get disk)" = ERROR ]; then cat "$RUN/stages/disk.log" 2>/dev/null; finish 3 ERROR; fi
if [ "$(stage_get netns)" != PASS ]; then finish 3 ERROR; fi
# The spec lint refused the spec before anything was built: no verdict, whatever the solution's lint said (a solution
# lint FAIL without the build hook ends the run earlier, after the same spec lint: ERROR there too).
if [ -e "$RUN/stages/spec_lint.refused" ]; then cat "$RUN/stages/spec_lint.log" 2>/dev/null; finish 3 ERROR; fi
if any FAIL "${AUDIT[@]}"; then finish 1 FAIL; fi
if any FAIL spec_sat spec_mutation spec_code; then finish 1 FAIL; fi
for s in spec_sat spec_mutation; do   # PASS, or SKIP for a lock before v0.4.0 (recorded; CLOSE refuses it)
  case "$(stage_get "$s")" in PASS|SKIP) ;; *) finish 3 ERROR ;; esac
done
for s in "${AUDIT[@]}" spec_code; do [ "$(stage_get "$s")" = PASS ] || finish 3 ERROR; done
finish 0 PASS
