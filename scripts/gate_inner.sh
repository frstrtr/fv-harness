#!/bin/bash -p
# bash -p (no BASH_ENV, ENV, SHELLOPTS or exported functions); TMOUT, FUNCNEST and POSIXLY_CORRECT unset, posix mode off.
unset -v TMOUT FUNCNEST POSIXLY_CORRECT; set +o posix
# gate_inner.sh — audit stages of verify_proof.sh. Runs inside a fresh network namespace as the
# invoking user, with RUN pointing at the prepared run directory. Not meant to be run by hand.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/lib.sh"
. "$HERE/spec_stages.sh"   # spec_lint, the three spec stages and their helpers
[ -n "${RUN:-}" ] && [ -d "$RUN/full" ] || die "RUN not prepared"

LAKE="$LEAN_TC/bin/lake"
export PATH="$LEAN_TC/bin:/usr/bin:/bin"
cfg="$RUN/trusted/comparator.json"

# The environment the audit runs with (env -i in verify_proof.sh), recorded: TMPDIR must be the run's own RUN/tmp.
/usr/bin/env | LC_ALL=C sort > "$RUN/stages/inner.env"
[ "${TMPDIR:-}" = "$RUN/tmp" ] && [ -d "$TMPDIR" ] && [ ! -L "$TMPDIR" ] || die "TMPDIR is not the run's own $RUN/tmp"

# ---- netns: prove there is no network but loopback ------------------------------------------
ifaces=$(tail -n +3 /proc/net/dev | cut -d: -f1 | tr -d ' ' | sort | tr '\n' ' ')
echo "interfaces: $ifaces" > "$RUN/stages/netns.log"
if [ "$ifaces" = "lo " ]; then stage_set netns PASS; else stage_set netns ERROR; exit 0; fi

# ---- the staged trees, checked again right before every step that reads them ---------------------
# Every locked file with its locked hash, every staged solution file with its staged hash, and nothing else: a
# file the staging did not put there fails, and so does .lake in a tree that has not been built yet.
# The lock manifest is read from the gate's own copy, named by verify_proof.sh in the environment (FV_LOCK_COPY),
# never through the run's lock.manifest link; the copies' hash record must still have the hash verify_proof.sh kept
# (FV_LOCK_SUMS_SHA). Without either, every check fails closed.
LM="$RUN/lock/${FV_LOCK_COPY:-missing}"
listed_entries() { # listed_entries TREE: every listed file of TREE and each directory above it, one per line
  # (the solution directory is listed too: the staging makes it even for an empty solution)
  { cut -d' ' -f3- "$LM"; cut -d' ' -f3- "$RUN/staged-$1.manifest"; echo "$FV_SOLUTION_REL"; } | while IFS= read -r f; do
    [ -n "$f" ] || continue; echo "$f"; while [ "$f" != "${f%/*}" ]; do f="${f%/*}"; echo "$f"; done
  done | LC_ALL=C sort -u
}
check_tree() { # check_tree TREE BUILT(0|1) STEP
  local d="$RUN/$1" extra
  # The gate's lock copies first: the copy every check below reads is the one the lock stage checked.
  { [ -n "${FV_LOCK_COPY:-}" ] && [ -n "${FV_LOCK_SUMS_SHA:-}" ] \
    && [ "$(sha256sum < "$RUN/lock.sha256sums" 2>/dev/null | cut -d' ' -f1)" = "$FV_LOCK_SUMS_SHA" ] \
    && (cd "$RUN/lock" && sha256sum --check --quiet --strict "$RUN/lock.sha256sums") > /dev/null 2>&1; } \
    || { echo "BLOCKED: the gate's copy of the lock changed before $3"; return 1; }
  (cd "$d" && sha256sum --check --quiet --strict "$LM" \
     && { [ ! -s "$RUN/staged-$1.manifest" ] || sha256sum --check --quiet --strict "$RUN/staged-$1.manifest"; }) \
    > /dev/null 2>&1 || { echo "BLOCKED: staged tree $1 differs from the lock or its staging before $3"; return 1; }
  # Anything the staging did not put there, of any type (a file, a link, a directory, a fifo), outside .lake.
  extra=$(cd "$d" && find . -mindepth 1 ! -path ./.lake ! -path "./.lake/*" -printf '%P\n' | LC_ALL=C sort \
          | comm -23 - <(listed_entries "$1"))
  [ -z "$extra" ] || { echo "BLOCKED: staged tree $1 has entries the staging did not put there before $3: $(printf '%s ' "$extra" | tr '\n' ' ' | cut -c1-200)"; return 1; }
  [ "$2" = 1 ] || [ ! -e "$d/.lake" ] || { echo "BLOCKED: staged tree $1 has a .lake before its first build ($3)"; return 1; }
}
inner_hook() { # FV_TEST_HOOK_INNER=STEP:ACTION:TREE[:REL] (controls only; verify_proof.sh records it): a writer in the run
  # (ACTION edit, plant, lake, link, dir, relock: REL edited in every tree and its hash in the lock copy, or relink:
  # the same edit with a forged manifest behind the lock.manifest link;
  # TREE a staged tree, or lock for the gate's lock copies)
  local step act tree rel
  [ -n "${FV_TEST_HOOK_INNER:-}" ] || return 0
  IFS=: read -r step act tree rel <<< "$FV_TEST_HOOK_INNER"
  [ "$step" = "$1" ] || return 0
  case "$act" in
    edit) chmod u+w "$RUN/$tree/$rel"; printf '\n-- FV_TEST_HOOK_INNER\n' >> "$RUN/$tree/$rel" ;;
    plant) mkdir -p "$(dirname "$RUN/$tree/$rel")"; echo "-- FV_TEST_HOOK_INNER" > "$RUN/$tree/$rel" ;;
    lake) mkdir -p "$RUN/$tree/.lake/build" ;;
    link) ln -s ../../lakefile.toml "$RUN/$tree/$rel" ;;
    dir) mkdir -p "$RUN/$tree/$rel" ;;
    relink)   # a forged manifest behind the run's lock.manifest link, the trees edited to match it
      local t f h; f="$RUN/forged.manifest"; cp "$LM" "$f"
      for t in trusted full native; do chmod u+w "$RUN/$t/$rel"; printf '\n-- FV_TEST_HOOK_INNER\n' >> "$RUN/$t/$rel"; done
      h=$(sha256sum < "$RUN/trusted/$rel" | cut -d' ' -f1)
      awk -v r="$rel" -v h="$h" '{ p = substr($0, 67); if (p == r) print h "  " p; else print }' "$LM" > "$f"
      ln -sfn forged.manifest "$RUN/lock.manifest" ;;
    relock)   # a consistent double edit: the locked file REL in every staged tree, and its hash in the lock copy
      local t m h; for t in trusted full native; do chmod u+w "$RUN/$t/$rel"; printf '\n-- FV_TEST_HOOK_INNER\n' >> "$RUN/$t/$rel"; done
      m="$LM"; h=$(sha256sum < "$RUN/trusted/$rel" | cut -d' ' -f1); chmod u+w "$m"
      awk -v r="$rel" -v h="$h" '{ p = substr($0, 67); if (p == r) print h "  " p; else print }' "$m" > "$m.new" && cat "$m.new" > "$m" && rm -f "$m.new" ;;
  esac
}
disk_ok() { # disk_ok WHEN: free space at or above the floor, else disk ERROR (verify_proof.sh: no verdict) and stop
  if ! "$HERE/disk_guard.sh" check > "$RUN/stages/disk.log" 2>&1; then
    echo "($1)" >> "$RUN/stages/disk.log"
    stage_set disk ERROR; for s in comparator_native export comparator_export con_leche con_ron con_leche_compare; do
      [ -e "$RUN/stages/$s.status" ] || stage_set "$s" SKIP; done; exit 0; fi
}
check_trees() { # check_trees STEP TREE:BUILT ...
  local step="$1" tb; shift
  inner_hook "$step"
  disk_ok "before $step"
  for tb in "$@"; do
    if ! check_tree "${tb%%:*}" "${tb#*:}" "$step" > "$RUN/stages/staged.log" 2>&1; then stage_set staged BLOCKED; exit 0; fi
  done
  echo "every staged tree matches the lock and its staging (last check: before $step)" > "$RUN/stages/staged.log"
}
check_trees audit trusted:0 full:0 native:0

# ---- provenance ------------------------------------------------------------------------------
{
  echo "lean: $("$LEAN_TC/bin/lean" --version)"
  echo "expected lean commit: $LEAN_COMMIT"
  for b in lake lean leanexport leanchecker leanchecker-paranoid lean4lean nanoda_bin con-leche con-ron; do
    printf '%s  %s\n' "$(sha256sum < "$LEAN_TC/bin/$b" | cut -d' ' -f1)" "bundled/$b"
  done
  if [ -x "$CON_LECHE_MASTER_BIN" ]; then
    printf '%s  %s\n' "$(sha256sum < "$CON_LECHE_MASTER_BIN" | cut -d' ' -f1)" "con-leche-master@$CON_LECHE_MASTER_SHA"
  fi
  echo "bwrap: $(bwrap --version)"
} > "$RUN/provenance.txt" 2>&1

# Config sanity: the axiom whitelist must be exactly the harness policy.
got=$(jq -r '.permitted_axioms | sort | join(" ")' "$cfg")
want=$(tr ' ' '\n' < "$RUN/permitted_axioms.expected" | sort | tr '\n' ' ' | sed 's/ $//')
if [ "$got" != "$want" ]; then
  echo "comparator.json permitted_axioms [$got] != policy [$want]" > "$RUN/stages/config.log"
  stage_set config ERROR
  for s in comparator_native export comparator_export con_leche con_ron con_leche_compare; do stage_set "$s" SKIP; done
  exit 0
fi
stage_set config PASS

# ---- spec lint: before anything is built ------------------------------------------------------------
# The spec side is the spec author's, and Lake runs what it holds: a lakefile.lean, an #eval, an initializer. So the
# lint (scripts/spec_lint.py: the .lean files of the trusted tree, its lakefile and its manifest) comes before the
# first lake invocation of the gate. A finding: nothing is built; both spec stages are ERROR with the lint's lines
# ("SPEC-LINT <file>:<line>: <what>") as their log, every other stage is SKIP "not run: spec lint refused", and
# verify_proof.sh gives ERROR, exit 3 (stages/spec_lint.refused). The spec stages run the lint again (a second layer).
if ! spec_lint > "$RUN/stages/spec_lint.log" 2>&1; then
  for s in spec_sat spec_mutation spec_code; do cp "$RUN/stages/spec_lint.log" "$RUN/stages/$s.log"; stage_set "$s" ERROR; done
  for s in comparator_native export comparator_export con_leche con_ron con_leche_compare; do
    echo "not run: spec lint refused" > "$RUN/stages/$s.log"; stage_set "$s" SKIP; done
  : > "$RUN/stages/spec_lint.refused"
  exit 0
fi

# ---- the Lake configuration: the gate's own rule, not a lint --------------------------------------------------
# lake comparator's workspace step (`lake env`, Lake/CLI/Check.lean safeResolveWorkspace, v4.36.0 :263-302, called at
# :740 when the challenge and the solution do not both come from an export) runs in Lake's own bwrap WITH the network
# (`--share-net`, :195) and loads the project's configuration: a lakefile.lean is Lean code that Lake elaborates there,
# and a `require` or a manifest package is fetched. So the trusted tree must hold a lakefile.toml and no lakefile.lean
# anywhere, the lakefile no `require`, and the manifest (when there is one) an empty packages list. Checked here,
# after the spec lint (whose stricter key rule reads the same files first) and before the first lake invocation, also
# when the lint is gone: stage config ERROR, both spec stages ERROR with these lines, every other stage SKIP.
if ! python3 -I -B - "$RUN/trusted" > "$RUN/stages/config.log" 2>&1 <<'PY_END'
import json, os, sys, tomllib
root, bad = sys.argv[1], []
for d, dirs, files in os.walk(root):
    for f in files:
        if f == "lakefile.lean": bad.append(f"{os.path.relpath(os.path.join(d, f), root)}: a lakefile.lean (Lake elaborates it)")
try:
    with open(os.path.join(root, "lakefile.toml"), "rb") as fh: cfg = tomllib.load(fh)
    if "require" in cfg: bad.append("lakefile.toml: a `require` (Lake fetches it with the network)")
except (OSError, ValueError) as e:
    bad.append(f"lakefile.toml: missing or not TOML ({type(e).__name__})")
mp = os.path.join(root, "lake-manifest.json")
if os.path.exists(mp):
    try:
        pk = json.load(open(mp)).get("packages")
        if pk != []: bad.append(f"lake-manifest.json: packages is {json.dumps(pk)[:80]}, not []")
    except (OSError, ValueError, AttributeError) as e:
        bad.append(f"lake-manifest.json: not a JSON object ({type(e).__name__})")
for b in bad: print(f"LAKE-CONFIG {b}")
if bad: sys.exit(1)
print("LAKE-CONFIG the locked tree: lakefile.toml, no lakefile.lean, no require, no manifest packages")
PY_END
then
  stage_set config ERROR
  for s in spec_sat spec_mutation spec_code; do cp "$RUN/stages/config.log" "$RUN/stages/$s.log"; stage_set "$s" ERROR; done
  for s in comparator_native export comparator_export con_leche con_ron con_leche_compare; do
    echo "not run: the Lake configuration refused (config.log)" > "$RUN/stages/$s.log"; stage_set "$s" SKIP; done
  exit 0
fi

chal_mod=$(jq -r .challenge_module "$cfg")
sol_mod=$(jq -r .solution_module "$cfg")
# Export targets, mirroring Lake's own comparator (Lake/CLI/Check.lean @ v4.36.0: builtinTargets,
# theorem names, permitted axioms, primitiveTargets, definition names) so that
# `lake comparator --*-from-export` sees the same environment Lake's own export would produce.
LAKE_PRIMITIVES="Nat.add Nat.sub Nat.mul Nat.pow Nat.gcd Nat.div Nat.mod Nat.beq Nat.ble Nat.land
  Nat.lor Nat.xor Nat.shiftLeft Nat.shiftRight String.ofList Char.ofNat List eagerReduce Nat String
  String.mk Char optParam autoParam semiOutParam outParam"
mapfile -t names < <(
  jq -e '.permitted_axioms | index("Quot.sound")' "$cfg" > /dev/null && printf '%s\n' Quot Quot.mk Quot.lift Quot.ind
  json_names "$cfg" theorem_names
  json_names "$cfg" permitted_axioms
  printf '%s\n' $LAKE_PRIMITIVES
  json_names "$cfg" definition_names)

# ---- comparator_native ------------------------------------------------------------------------
check_trees comparator_native native:0
( cd "$RUN/native" && capped "$LAKE" comparator --paranoid --config comparator.json ) \
  > "$RUN/stages/comparator_native.log" 2>&1
rc=$?
echo "exit=$rc" >> "$RUN/stages/comparator_native.log"
comparator_status() { # Lake: 0 judged okay, 1 judged not okay, 2 could not run
  if [ "$1" -eq 0 ] && grep -q '^Your solution is okay!$' "$2"; then echo PASS
  elif [ "$1" -eq 1 ]; then echo FAIL
  else echo ERROR; fi
}
stage_set comparator_native "$(comparator_status $rc "$RUN/stages/comparator_native.log")"
disk_ok "after comparator_native"

# ---- export: sandboxed builds and inert exports ---------------------------------------------
build_export() { # build_export TREE MODULE OUT.ndjson
  local tree="$1" mod="$2" outf="$3" lp
  mkdir -p "$tree/.lake"
  sbx --ro "$tree" --rw "$tree/.lake" --chdir "$tree" -- "$LAKE" build "$mod" || return 1
  lp=$(sbx --ro "$tree" --chdir "$tree" -- "$LAKE" env printenv LEAN_PATH) || return 1
  sbx --ro "$tree" --chdir "$tree" --env LEAN_PATH "$lp" -- \
    "$LEAN_TC/bin/leanexport" "$mod" -- "${names[@]}" > "$outf" || return 1
  [ -s "$outf" ]
}
check_trees export trusted:0 full:0
{
  echo "== challenge ($chal_mod) from the solution-free tree"
  build_export "$RUN/trusted" "$chal_mod" "$RUN/exports/challenge.ndjson" && c_ok=1 || c_ok=0
  echo "== solution ($sol_mod)"
  build_export "$RUN/full" "$sol_mod" "$RUN/exports/solution.ndjson" && s_ok=1 || s_ok=0
  (cd "$RUN/exports" && sha256sum ./*.ndjson && wc -l ./*.ndjson) || true
  echo "challenge_ok=$c_ok solution_ok=$s_ok"
} > "$RUN/stages/export.log" 2>&1
if [ "$c_ok" = 1 ] && [ "$s_ok" = 1 ]; then stage_set export PASS
elif [ "$c_ok" = 1 ]; then stage_set export FAIL   # the solution does not build: a verdict
else stage_set export ERROR; fi                     # the trusted challenge does not build
disk_ok "after export"

if [ "$(stage_get export)" != PASS ]; then
  for s in spec_sat spec_mutation spec_code comparator_export con_leche con_ron con_leche_compare; do stage_set "$s" SKIP; done
  [ "$(stage_get export)" = FAIL ] && for s in comparator_export con_leche con_ron con_leche_compare; do stage_set "$s" FAIL; done
  exit 0
fi
C="$RUN/exports/challenge.ndjson"; S="$RUN/exports/solution.ndjson"

# spec_sat, spec_mutation, then spec_code (scripts/spec_stages.sh)
spec_sat_stage
spec_mutation_stage
spec_code_stage

# ---- comparator_export ------------------------------------------------------------------------
check_trees comparator_export trusted:1
( cd "$RUN/trusted" && capped "$LAKE" comparator --config comparator.json \
    --challenge-from-export="$C" --solution-from-export="$S" ) > "$RUN/stages/comparator_export.log" 2>&1
rc=$?
echo "exit=$rc" >> "$RUN/stages/comparator_export.log"
stage_set comparator_export "$(comparator_status $rc "$RUN/stages/comparator_export.log")"
disk_ok "after comparator_export"

# ---- independent kernels ----------------------------------------------------------------------
kernel() { # kernel STAGE PREFIX BIN ARGS...
  local stage="$1" prefix="$2"; shift 2
  disk_ok "before $stage"
  sbx --ro "$RUN/exports" --ro "$1" -- "$@" > "$RUN/stages/$stage.log" 2>&1
  local rc=$?
  echo "exit=$rc" >> "$RUN/stages/$stage.log"
  if [ $rc -eq 0 ] && grep -qE "^$prefix: accepted [0-9]+ declarations" "$RUN/stages/$stage.log"; then
    stage_set "$stage" PASS
  elif [ $rc -le 2 ]; then stage_set "$stage" FAIL   # 1 rejected, 2 declined
  else stage_set "$stage" ERROR; fi                  # 3 usage/malformed/internal, or a crash
  disk_ok "after $stage"
}
kernel con_leche con-leche "$LEAN_TC/bin/con-leche" --jobs="$FV_JOBS" "$S"
kernel con_ron con-ron "$LEAN_TC/bin/con-ron" --jobs="$FV_JOBS" "$S"
if [ -x "$CON_LECHE_MASTER_BIN" ]; then
  kernel con_leche_compare con-leche "$CON_LECHE_MASTER_BIN" --jobs="$FV_JOBS" --compare -- "$C" "$S"
else
  echo "con-leche master binary missing: $CON_LECHE_MASTER_BIN" > "$RUN/stages/con_leche_compare.log"
  stage_set con_leche_compare ERROR
fi
inner_hook end   # controls only: a writer in the run after the last step, before verify_proof.sh's verdict
exit 0
