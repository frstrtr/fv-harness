#!/bin/bash -p
# bash -p (no BASH_ENV, ENV, SHELLOPTS or exported functions); TMOUT, FUNCNEST and POSIXLY_CORRECT unset, posix mode off.
unset -v TMOUT FUNCNEST POSIXLY_CORRECT; set +o posix
# gate_inner.sh — audit stages of verify_proof.sh. Runs inside a fresh network namespace as the
# invoking user, with RUN pointing at the prepared run directory. Not meant to be run by hand.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/lib.sh"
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
spec_lint() {
  python3 -I -B "$HERE/spec_lint.py" "$RUN/trusted"
}
if ! spec_lint > "$RUN/stages/spec_lint.log" 2>&1; then
  for s in spec_sat spec_mutation; do cp "$RUN/stages/spec_lint.log" "$RUN/stages/$s.log"; stage_set "$s" ERROR; done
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
  for s in spec_sat spec_mutation; do cp "$RUN/stages/config.log" "$RUN/stages/$s.log"; stage_set "$s" ERROR; done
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
  for s in spec_sat spec_mutation comparator_export con_leche con_ron con_leche_compare; do stage_set "$s" SKIP; done
  [ "$(stage_get export)" = FAIL ] && for s in comparator_export con_leche con_ron con_leche_compare; do stage_set "$s" FAIL; done
  exit 0
fi
C="$RUN/exports/challenge.ndjson"; S="$RUN/exports/solution.ndjson"

# Names the spec methods pass to their checkers and parse back from their output: plain dotted Lean identifiers only
# (no «», spaces, quotes or line ends), so a name can neither change a checker's input nor hide from the FAIL patterns.
# The patterns end with \z, the end of the string: "$" also matches before a final newline, so "a\n" passed before.
PLAIN_NAME="^[A-Za-z_][A-Za-z0-9_']*([.][A-Za-z_][A-Za-z0-9_']*)*\\z"
PLAIN_ID="^[A-Za-z_][A-Za-z0-9_']*\\z"   # one component: an equivalence's proof, named inside the mutation namespace
not_matching() { # not_matching FILE REGEX JQ-EXPR -> the values that are not strings matching REGEX (one per line; a line end shown as \\n)
  jq -r --arg re "$2" "[$3] | flatten | .[] | select(type != \"string\" or (test(\$re) | not)) | if type == \"string\" then gsub(\"\\n\"; \"\\\\n\") else tojson end" "$1"
}
plain_names() { not_matching "$1" "$PLAIN_NAME" "$2"; }   # plain_names FILE JQ-EXPR: nothing if all are plain names
# One status line per listed name, no more and no fewer: names_match EXPECTED-FILE LOG PREFIX
names_match() { cmp -s <(LC_ALL=C sort "$1") <(awk -v p="$3" '$1 == p {print $2}' "$2" | LC_ALL=C sort); }

# Kernel replay of what a spec stage accepted. The checkers read the built spec, and "stored as a theorem" is not
# "checked by the kernel" (a declaration can be added with the check switched off). So every accepted companion, kill
# and equivalence proof is exported from the solution-free tree with all it rests on (leanexport, as for the
# solution) and checked by both independent kernels. spec_replay STAGE NAMES-FILE ACCEPTED: one SPEC-REPLAY line;
# status 0 only if the list is the ACCEPTED lines' names, one each, every added name (below) is the toolchain's Init
# constant, the export holds each accepted name as a theorem, and con-leche and con-ron both accept the export. The
# kernels' output and the seconds: stages/STAGE.replay.log.
# The added names (REPLAY_ADDED): con-leche installs a certified Nat operation (Nat.land, Nat.lor,
# Nat.shiftRight, ...) only when the operations its install guard reads are already in the stream (natOpDeps,
# ConLeche/Kernel/CoreDefs.lean:529 at con-leche checkout 5ea446d; "unsupported Nat.div/mod environment" otherwise).
# An export from the accepted names alone can lack them: a match with overlapping arms and a catch-all is compiled
# through a sparse casesOn helper that reaches Nat.land, whose certificate is spelled over Nat.mul, which nothing of
# the spec reaches. So the export also names the union of natOpDeps: a fixed list of the harness, never the spec's,
# each name checked to be the toolchain's own Init constant (prover/FvInitNames.lean) before the export. They only
# add the toolchain's definitions to the stream; the count binding and the theorem check are on the accepted names.
REPLAY_ADDED="Nat.pred Nat.add Nat.sub Nat.mul Nat.ble Nat.div Nat.mod"
spec_replay() {
  local stage="$1" nf="$2" want="$3" out="$RUN/exports/replay_$1.ndjson" log="$RUN/stages/$1.replay.log" n lp k rc got t0 rn ad rd
  t0=$(date +%s); : > "$log"
  n=$(grep -c . "$nf")
  [ "$n" = "$want" ] && [ "$(LC_ALL=C sort -u "$nf" | grep -c .)" = "$n" ] \
    || { echo "SPEC-REPLAY ERROR the replay list has $n name(s) ($(LC_ALL=C sort -u "$nf" | grep -c .) distinct), the stage accepted $want"; return 1; }
  [ "$n" -gt 0 ] || { echo "SPEC-REPLAY none (nothing accepted that rests on a proof)"; return 0; }
  mapfile -t rn < "$nf"
  read -ra ad <<< "$REPLAY_ADDED"
  lp=$(sbx --ro "$RUN/trusted" --chdir "$RUN/trusted" -- "$LAKE" env printenv LEAN_PATH) \
    || { echo "SPEC-REPLAY ERROR export: no export of the $n accepted name(s) (stages/$stage.replay.log)"; return 1; }
  # Each added name: the toolchain's Init constant in the Challenge as exported (else ERROR, nothing exported).
  rd="$RUN/replay_names_$stage"; mkdir -p "$rd"; cp "$HERE/../prover/FvInitNames.lean" "$rd/FvInitNames.lean"
  jq -n --arg c "$chal_mod" '{challenge: $c, names: $ARGS.positional}' --args "${ad[@]}" > "$rd/args.json"
  sbx --ro "$RUN/trusted" --ro "$rd" --chdir "$rd" --env FV_CHALLENGE_PATH "$lp" -- \
    "$LEAN_TC/bin/lean" --run FvInitNames.lean "$rd/args.json" > "$rd/out.log" 2>&1; rc=$?
  { echo "== the added names (prover/FvInitNames.lean)"; cat "$rd/out.log"; echo "exit=$rc"; } >> "$log"
  if [ $rc -ne 0 ] || [ "$(grep -cE '^REPLAY-NAME [^ ]+ INIT Init(\.[^ ]+)?$' "$rd/out.log")" != "${#ad[@]}" ] || ! grep -qx "REPLAY-NAMES-DONE ${#ad[@]}" "$rd/out.log"; then
    echo "SPEC-REPLAY ERROR an added name is not the toolchain's Init constant: [$(grep -E '^REPLAY-NAME [^ ]+ NOTINIT ' "$rd/out.log" | head -3 | cut -d' ' -f2- | paste -sd';' | cut -c1-240)] (exit $rc; stages/$stage.replay.log)"
    return 1
  fi
  sbx --ro "$RUN/trusted" --chdir "$RUN/trusted" --env LEAN_PATH "$lp" -- "$LEAN_TC/bin/leanexport" "$chal_mod" -- "${rn[@]}" "${ad[@]}" > "$out" 2>> "$log" \
    && [ -s "$out" ] || { echo "SPEC-REPLAY ERROR export: no export of the $n accepted name(s) (stages/$stage.replay.log)"; return 1; }
  got=$(python3 -I -c '
import json, sys
names = {0: ""}; thms = set()
for line in open(sys.argv[1], encoding="utf-8"):
    o = json.loads(line)
    if "in" in o:
        if "str" in o: pre, part = o["str"]["pre"], o["str"]["str"]
        else: pre, part = o["num"]["pre"], str(o["num"]["i"])
        names[o["in"]] = (names[pre] + "." if names[pre] else "") + part
    elif "thm" in o: thms.add(names[o["thm"]["name"]])
want = open(sys.argv[2], encoding="utf-8").read().split()
missing = [w for w in want if w not in thms]
print("%d of %d accepted name(s) are not theorems of the export: %s" % (len(missing), len(want), " ".join(missing[:5])) if missing else "all")
' "$out" "$nf" 2>> "$log") || got="the export cannot be read"
  [ "$got" = all ] || { echo "SPEC-REPLAY ERROR export: $got"; return 1; }
  for k in con-leche con-ron; do
    sbx --ro "$RUN/exports" --ro "$LEAN_TC/bin/$k" -- "$LEAN_TC/bin/$k" --jobs="$FV_JOBS" "$out" > "$log.k" 2>&1; rc=$?
    { echo "== $k"; cat "$log.k"; echo "exit=$rc"; } >> "$log"
    if [ $rc -ne 0 ] || ! grep -qE "^$k: accepted [0-9]+ declarations" "$log.k"; then
      rm -f "$log.k"; echo "SPEC-REPLAY ERROR $k did not accept the $n accepted name(s) with what they rest on (exit $rc; stages/$stage.replay.log)"; return 1
    fi
  done
  rm -f "$log.k"; echo "seconds $(( $(date +%s) - t0 ))" >> "$log"
  echo "SPEC-REPLAY OK $n name(s): con-leche and con-ron accept each with what it rests on (the export adds ${#ad[@]} Init name(s): $REPLAY_ADDED)"
}

# ---- spec_sat (method (a)): no vacuous hypotheses ------------------------------------------------
# Every listed theorem with hypotheses needs a proved spec-side companion <name>_sat whose type is its hypotheses
# holding together on an instance (prover/FvSpecCheck.lean, run against the built solution-free tree). A spec opts in
# with comparator.json "spec_methods" (v0.4.0 locks); an older lock gets SKIP with the reason, which CLOSE refuses
# without --reduced-coverage. A statement that decide or rfl closes is listed TRIVIAL (labels only): the TRIVIAL probe
# (prover/FvSatProbe.lean) runs AFTER the verdict checker, as a separate process in its own sandbox under a timeout
# (FV_SAT_PROBE_TIMEOUT) and a memory cap (FV_SAT_PROBE_MEM_KB), with the Challenge imported the ordinary way (the
# tactics need its instance tables, so the spec's own code runs there): it can only add or suppress labels. Its output is
# parsed strictly (only "SPEC-SAT-TRIVIAL <listed name>", each once, and its done line); anything else, a non-zero exit
# or the timeout is ERROR, unless the verdict is already FAIL. The verdict lines get " TRIVIAL" appended, as before.
if jq -e '(.spec_methods // []) | index("sat")' "$cfg" > /dev/null 2>&1; then
  check_trees spec_sat trusted:1
  SS="$RUN/spec_sat"; mkdir -p "$SS"
  (   # a subshell: an early exit ends this stage's checks, not the gate
    bad=$(plain_names "$cfg" '.challenge_module, .theorem_names, .permitted_axioms')
    [ -z "$bad" ] || { echo "SPEC-SAT-CONFIG names that are not plain Lean identifiers: $(paste -sd' ' <<< "$bad")"; exit 4; }
    spec_lint || exit 3
    lp=$(sbx --ro "$RUN/trusted" --chdir "$RUN/trusted" -- "$LAKE" env printenv LEAN_PATH) || exit 3
    cp "$HERE/../prover/FvSpecCheck.lean" "$SS/FvSpecCheck.lean"
    jq '{challenge: .challenge_module, thms: .theorem_names, permitted: .permitted_axioms}' "$cfg" > "$SS/args.json"
    # The checker is elaborated against the toolchain alone (no LEAN_PATH) and imports the Challenge at run time.
    sbx --ro "$RUN/trusted" --ro "$SS" --chdir "$SS" --env FV_CHALLENGE_PATH "$lp" -- \
      "$LEAN_TC/bin/lean" --run FvSpecCheck.lean "$SS/args.json"
  ) > "$RUN/stages/spec_sat.verdict.log" 2>&1
  rc=$?
  n=$(jq '.theorem_names | length' "$cfg")
  jq -r '.theorem_names[]' "$cfg" > "$SS/expected.txt" 2>/dev/null
  # The TRIVIAL probe (labels only), only after a complete verdict run.
  probe_why="not run (the verdict checker did not complete)"
  if [ $rc -eq 0 ] && grep -q "^SPEC-SAT-DONE $n\$" "$RUN/stages/spec_sat.verdict.log"; then
    (
      PB="$SS/probe"; mkdir -p "$PB"
      lp=$(sbx --ro "$RUN/trusted" --chdir "$RUN/trusted" -- "$LAKE" env printenv LEAN_PATH) || exit 3
      cp "$HERE/../prover/FvSatProbe.lean" "$PB/FvSatProbe.lean"
      sbx --rw "$PB" --chdir "$PB" -- "$LEAN_TC/bin/lean" -o "$PB/FvSatProbe.olean" FvSatProbe.lean || exit 3
      { echo "import $chal_mod"; echo "import FvSatProbe"
        echo "#eval FvSatProbe.main [$(jq -r '.theorem_names | map("\"" + . + "\"") | join(", ")' "$cfg")]"   # plain names, checked above
      } > "$PB/Run.lean"
      sbx --ro "$RUN/trusted" --ro "$PB" --chdir "$PB" --env LEAN_PATH "$PB:$lp" -- \
        timeout -k 10 "$FV_SAT_PROBE_TIMEOUT" prlimit --as="$((FV_SAT_PROBE_MEM_KB * 1024))" -- "$LEAN_TC/bin/lean" Run.lean
    ) > "$RUN/stages/spec_sat.probe.log" 2>&1
    prc=$?
    probe_why=""
    if [ $prc -eq 124 ] || [ $prc -eq 137 ]; then probe_why="the TRIVIAL probe timed out (${FV_SAT_PROBE_TIMEOUT} s) or was killed (exit $prc)"
    elif [ $prc -ne 0 ]; then probe_why="the TRIVIAL probe exited $prc"
    else
      probe_why=$(jq -r '.theorem_names[]' "$cfg" | python3 -I -c '
import sys
names = set(sys.stdin.read().split()); seen = set(); done = 0; n = int(sys.argv[2])
text = open(sys.argv[1], encoding="utf-8", errors="replace").read()   # lines end at \n alone, as for the awk merge below
for line in (text[:-1] if text.endswith("\n") else text).split("\n") if text else []:
    if line.startswith("SPEC-SAT-TRIVIAL ") and line.count(" ") == 1 and line[17:] in names and line[17:] not in seen and not done:
        seen.add(line[17:])
    elif line == f"SPEC-SAT-PROBE-DONE {n}" and not done:
        done = 1
    else:
        print(f"unexpected TRIVIAL probe output: {line[:120]!r}"); sys.exit(0)
if not done: print("the TRIVIAL probe gave no done line")
' "$RUN/stages/spec_sat.probe.log" "$n")
    fi
  fi
  # The stage log: the verdict lines, with " TRIVIAL" appended for each probed name (the v0.4.1 format).
  if [ -z "$probe_why" ]; then
    awk 'NR == FNR { if ($1 == "SPEC-SAT-TRIVIAL") t[$2] = 1; next }
         $1 == "SPEC-SAT" && ($2 in t) { print $0 " TRIVIAL"; next } { print }' \
      "$RUN/stages/spec_sat.probe.log" "$RUN/stages/spec_sat.verdict.log" > "$RUN/stages/spec_sat.log"
  else
    { cat "$RUN/stages/spec_sat.verdict.log"; echo "SPEC-SAT-PROBE-ERROR $probe_why"; } > "$RUN/stages/spec_sat.log"
  fi
  if [ $rc -eq 4 ]; then stage_set spec_sat FAIL
  elif [ $rc -ne 0 ] || ! grep -q "^SPEC-SAT-DONE $n\$" "$RUN/stages/spec_sat.log"; then stage_set spec_sat ERROR
  elif ! names_match "$SS/expected.txt" "$RUN/stages/spec_sat.log" SPEC-SAT; then
    echo "SPEC-SAT-COUNT the status lines are not one per listed theorem" >> "$RUN/stages/spec_sat.log"; stage_set spec_sat ERROR
  elif grep -qE '^SPEC-SAT [^ ]+ (MISSING|TYPE|AXIOMS|DEPENDENT|NOTHEOREM)' "$RUN/stages/spec_sat.log"; then stage_set spec_sat FAIL
  elif [ -n "$probe_why" ]; then stage_set spec_sat ERROR
  else stage_set spec_sat PASS; fi
  # Every accepted companion through both kernels.
  if [ "$(stage_get spec_sat)" = PASS ]; then
    awk '$1 == "SPEC-SAT" && $3 == "OK" { print $2 "_sat" }' "$RUN/stages/spec_sat.verdict.log" > "$SS/replay.txt"
    spec_replay spec_sat "$SS/replay.txt" "$(grep -cE '^SPEC-SAT [^ ]+ OK( |$)' "$RUN/stages/spec_sat.log")" >> "$RUN/stages/spec_sat.log" || stage_set spec_sat ERROR
  fi
  grep -E '^SPEC-SAT [^ ]+ .*TRIVIAL' "$RUN/stages/spec_sat.log" | awk '{print $2}' > "$RUN/spec_sat_trivial.txt"
else
  echo "SKIP: comparator.json has no spec_methods [\"sat\"] (a lock before v0.4.0): hypotheses not checked for vacuity" > "$RUN/stages/spec_sat.log"
  stage_set spec_sat SKIP
fi

# ---- spec_mutation (method (b)): every mutant of the model excluded by a statement ---------------------
# scripts/spec_mutate.py regenerates the mutants of comparator.json mutation.functions from the locked model; the
# locked spec/challenge/<module>.lean must be exactly that output, so no mutant can be dropped. Then
# prover/FvMutCheck.lean requires, for each mutant, a proved kill whose type is the negation of a listed theorem about
# the globally mutated model (the mutant in place of the function, and in every model function that reaches it), or a
# declared equivalence with a reason (signed with the lock). A declared function with no mutant FAILs; the model
# functions with no mutant are listed (SPEC-MUT-ZERO, spec_mutation.json zero_mutant_functions). Opt-in as for
# spec_sat; without it, SKIP with the reason.
if jq -e '((.spec_methods // []) | index("mutation")) and (.mutation | type == "object")' "$cfg" > /dev/null 2>&1; then
  check_trees spec_mutation trusted:1
  SM="$RUN/spec_mutation"; mkdir -p "$SM"
  mmod=$(jq -r .mutation.module "$cfg"); mns=$(jq -r .mutation.namespace "$cfg")
  (   # a subshell, as for spec_sat
    [[ "$mmod" =~ ^[A-Z][A-Za-z0-9_.]*$ ]] || { echo "SPEC-MUT-CONFIG bad mutation.module '$mmod'"; exit 4; }
    spec_lint || exit 3
    bad=$(plain_names "$cfg" '.challenge_module, .theorem_names, .permitted_axioms, .mutation.namespace, .mutation.functions, [.mutation.equivalent // [] | .[] | .mutant]')
    [ -z "$bad" ] || { echo "SPEC-MUT-CONFIG names that are not plain Lean identifiers: $(paste -sd' ' <<< "$bad")"; exit 4; }
    # The model file: a module of the locked challenge tree (spec_mutate.py refuses any other path as well).
    mfile=$(jq -r .mutation.model_file "$cfg")
    [[ "$mfile" =~ ^spec/challenge/([A-Z][A-Za-z0-9_]*(/[A-Z][A-Za-z0-9_]*)*)\.lean$ ]] \
      || { echo "SPEC-MUT-CONFIG mutation.model_file '$mfile' is not spec/challenge/<Module>.lean"; exit 4; }
    modelmod=${BASH_REMATCH[1]//\//.}
    python3 -I -B "$HERE/spec_mutate.py" "$RUN/trusted" > "$SM/generated.lean" || exit 3
    if ! cmp -s "$SM/generated.lean" "$RUN/trusted/spec/challenge/${mmod//.//}.lean"; then
      echo "SPEC-MUT-CONFIG the locked spec/challenge/${mmod//.//}.lean is not spec_mutate.py's output for this model (a mutant dropped or edited)"; exit 4
    fi
    if jq -e '[.mutation.equivalent // [] | .[] | select((.reason // "") | length < 10)] | length > 0' "$cfg" > /dev/null; then
      echo "SPEC-MUT-CONFIG an equivalent mutant without a reason"; exit 4
    fi
    # An equivalence may name its proof ("proof": a theorem name in the mutation namespace); "equivalent_proofs":
    # "required" makes one mandatory for every equivalence. FvMutCheck checks each proof's statement and axioms.
    bad=$(not_matching "$cfg" "$PLAIN_ID" '[.mutation.equivalent // [] | .[] | select(has("proof")) | .proof]')
    [ -z "$bad" ] || { echo "SPEC-MUT-CONFIG an equivalence proof that is not a plain theorem name: $(paste -sd' ' <<< "$bad")"; exit 4; }
    eqreq=$(jq -r '.mutation.equivalent_proofs // "optional"' "$cfg")
    case "$eqreq" in required) eqreq=true ;; optional) eqreq=false ;; *) echo "SPEC-MUT-CONFIG mutation.equivalent_proofs must be \"required\" or absent"; exit 4 ;; esac
    # Coverage: "-- coverage: fn:sites ..." for every model function, "-- declared: fn ..." for mutation.functions.
    # Every function with a mutation site must be declared (mutated), and every declared one must have a site.
    # The generator's header (the lines before its first import) alone is read for the index and the lists: below it
    # the file holds copies of the model's text, whose comment lines could read like them.
    sed '/^import /,$d' "$SM/generated.lean" > "$SM/header.txt"
    cov=$(sed -n 's/^-- coverage: //p' "$SM/header.txt" | tr ' ' '\n'); decl=$(sed -n 's/^-- declared: //p' "$SM/header.txt" | tr ' ' '\n')
    zero=$(sed -n 's/^\(.*\):0$/\1/p' <<< "$cov" | paste -sd' ' -)
    echo "SPEC-MUT-ZERO ${zero:-none}"
    # The sites the generator did not mutate (an && or || whose swap would regroup its expression): listed, and counted
    # in the coverage and with the function's mutants of their kind (below).
    unm=$(sed -n 's/^-- unmutated: \(.*\) (would reparse: .*)$/\1/p' "$SM/header.txt")
    [ -z "$unm" ] || echo "SPEC-MUT-UNMUTATED $unm"   # printed only when there is one (a spec without keeps its lines)
    while IFS=: read -r f n; do
      [ -n "$f" ] || continue
      if grep -qxF "$f" <<< "$decl"; then
        [ "$n" -gt 0 ] || { echo "SPEC-MUT-CONFIG declared function $f has no mutant (no mutation site)"; exit 4; }
        # the header's index, not the module's text (which holds copies of the model's, comments included)
        awk -v w="$mns.${f}_mut1" '$1 == "--" && $2 == "mutant:" && $3 == w { found = 1 } END { exit !found }' "$SM/header.txt" \
          || { echo "SPEC-MUT-CONFIG declared function $f has no mutant (its $n site(s) are all unmutated: parenthesize them)"; exit 4; }
      else
        [ "$n" -eq 0 ] || { echo "SPEC-MUT-CONFIG model function $f has $n mutation site(s) but is not in mutation.functions"; exit 4; }
      fi
    done <<< "$cov"
    # The generator's index: one "-- mutant: <mutant> <function>><image>,..." line per mutant (its substitution map).
    fns=$(sed -n 's/^-- mutant: \([^ ]*\) \([^ ]*\)$/"\1@\2"/p' "$SM/header.txt" | paste -sd, -)
    [ -n "$fns" ] || { echo "SPEC-MUT-CONFIG the generator produced no mutant index"; exit 4; }
    # Each mutant's site, from the generator's own output (never from what the spec's build made of it): its kind, and
    # its number among the sites of that kind in its function, with their count: "<mutant>@<kind>@<k>@<n>". The doc
    # lines ("/-- mutant K of `f`: <kind> at ...") follow the index's order; the index is the header's, and a line of
    # the model's text that reads like a doc line makes the two counts differ (CONFIG).
    sites=$(python3 -I -c '
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
names = re.findall(r"^-- mutant: (\S+) \S+$", open(sys.argv[2], encoding="utf-8").read(), re.M)
docs = re.findall(r"^/-- mutant (\d+) of `([^`\s]+)`: ([a-z0-9-]+) at ", text, re.M)
if len(names) != len(docs) or not names: sys.exit(0)
total = {}
for _, fn, kind in docs: total[fn, kind] = total.get((fn, kind), 0) + 1
# the unmutated sites of a function count with its mutants of their kind (the elaborated function holds them all)
um = re.search(r"^-- unmutated: (.*) \(would reparse: [^\n]*\)$", open(sys.argv[2], encoding="utf-8").read(), re.M)
for e in (um.group(1).split() if um else []):
    fn, kind = e.split("@", 1)[0].rsplit(":", 1)
    if (fn, kind) in total: total[fn, kind] += 1
seen = {}; out = []
for name, (num, fn, kind) in zip(names, docs):
    if not name.endswith("." + fn + "_mut" + num): sys.exit(0)
    seen[fn, kind] = seen.get((fn, kind), 0) + 1
    out.append("%s@%s@%d@%d" % (name, kind, seen[fn, kind], total[fn, kind]))
print(" ".join(out))
' "$SM/generated.lean" "$SM/header.txt")
    [ -n "$sites" ] || { echo "SPEC-MUT-CONFIG the generator's output does not give one kind per indexed mutant"; exit 4; }
    lp=$(sbx --ro "$RUN/trusted" --chdir "$RUN/trusted" -- "$LAKE" env printenv LEAN_PATH) || exit 3
    cp "$HERE/../prover/FvMutCheck.lean" "$SM/FvMutCheck.lean"
    # The checker's inputs as JSON (no name is pasted into Lean source); the checker is elaborated against the toolchain
    # alone and imports the Challenge at run time; the spec's own modules are those that are not the toolchain's.
    # every declaration of the model file by its full name (namespace blocks followed, up to #exit; spec_mutate.py
    # --decls): what lies under one of them is
    # not the auxiliary of a function named before it (`namespace f` / `def helper`, `instance f.inst`)
    decls=$(python3 -I -B "$HERE/spec_mutate.py" --decls "$RUN/trusted") || { echo "SPEC-MUT-CONFIG the model's declarations could not be listed"; exit 4; }
    # the definitions the generator reads, by full name: the checker requires every definition of the model module
    # (as Lean has them) to be one of them
    defs=$(python3 -I -B "$HERE/spec_mutate.py" --defs "$RUN/trusted") || { echo "SPEC-MUT-CONFIG the model's definitions could not be listed"; exit 4; }
    # and each one's sites per kind in the text (unmutated ones included, 0 too): the checker counts them in Lean
    table=$(python3 -I -B "$HERE/spec_mutate.py" --table "$RUN/trusted") || { echo "SPEC-MUT-CONFIG the model's site table could not be listed"; exit 4; }
    # the model functions by their full names (namespace blocks followed), in the coverage's order: --defs reads the
    # same declarations as the coverage, one for one
    [ "$(sed '/^$/d' <<< "$defs" | wc -l)" = "$(tr ' ' '\n' <<< "$cov" | grep -vc '^$')" ] \
      || { echo "SPEC-MUT-CONFIG the generator's definitions (--defs) and its coverage do not list the same functions"; exit 4; }
    jq --arg ns "$mns" --arg model "$(sed '/^$/d' <<< "$defs" | paste -sd' ' -)" \
       --arg decls "$(sed "/^$/d" <<< "$decls" | paste -sd' ' -)" --arg defs "$(sed "/^$/d" <<< "$defs" | paste -sd' ' -)" \
       --arg table "$(sed "/^$/d" <<< "$table" | paste -sd' ' -)" \
       --arg fns "$(sed -n 's/^-- mutant: \([^ ]*\) \([^ ]*\)$/\1@\2/p' "$SM/header.txt" | paste -sd' ' -)" \
       --argjson required "$eqreq" --arg modelmod "$modelmod" --arg mmod "$mmod" --arg sites "$sites" '
      {challenge: .challenge_module, ns: $ns, model: ($model | split(" ") | map(select(. != ""))),
       fns: ($fns | split(" ") | map(select(. != ""))), thms: .theorem_names, permitted: .permitted_axioms,
       equiv: [.mutation.equivalent // [] | .[] | $ns + "." + .mutant],
       eqProofs: [.mutation.equivalent // [] | .[] | select(has("proof")) | $ns + "." + .mutant + "@" + $ns + "." + .proof],
       required: $required, modelModule: $modelmod, mutantsModule: $mmod,
       sites: ($sites | split(" ") | map(select(. != ""))), decls: ($decls | split(" ") | map(select(. != ""))),
       defs: ($defs | split(" ") | map(select(. != ""))),
       table: ($table | split(" ") | map(select(. != "")))}' "$cfg" > "$SM/args.json"
    # Exit 4 (a SPEC-MUT-CONFIG line) when the challenge does not import mutation.module.
    sbx --ro "$RUN/trusted" --ro "$SM" --chdir "$SM" --env FV_CHALLENGE_PATH "$lp" -- \
      "$LEAN_TC/bin/lean" --run FvMutCheck.lean "$SM/args.json"
  ) > "$RUN/stages/spec_mutation.log" 2>&1
  rc=$?
  sed '/^import /,$d' "$SM/generated.lean" 2>/dev/null | sed -n 's/^-- mutant: \([^ ]*\) [^ ]*$/\1/p' > "$SM/expected.txt"
  if [ $rc -eq 4 ]; then stage_set spec_mutation FAIL
  elif [ $rc -ne 0 ] || ! grep -q '^SPEC-MUT-SCORE ' "$RUN/stages/spec_mutation.log"; then stage_set spec_mutation ERROR
  elif ! names_match "$SM/expected.txt" "$RUN/stages/spec_mutation.log" SPEC-MUT; then
    echo "SPEC-MUT-COUNT the status lines are not one per mutant of the generator's list" >> "$RUN/stages/spec_mutation.log"; stage_set spec_mutation ERROR
  elif grep -qE '^SPEC-MUT [^ ]+ (SURVIVES|WRONGTYPE|NOTHEOREM|AXIOMS|NOMUTANT|BADCOPY|EQUIVBAD|EQUIVUNPROVED)' "$RUN/stages/spec_mutation.log"; then stage_set spec_mutation FAIL
  # a mutant whose site could not be placed (the operator's occurrences in the model are not the text's sites): no verdict
  elif grep -qE '^SPEC-MUT [^ ]+ ERROR ' "$RUN/stages/spec_mutation.log"; then stage_set spec_mutation ERROR
  else stage_set spec_mutation PASS; fi
  # Every accepted kill and equivalence proof through both kernels.
  if [ "$(stage_get spec_mutation)" = PASS ]; then
    awk '$1 == "SPEC-MUT" && $3 == "KILLED" { i = match($2, /[^.]*$/); print substr($2, 1, i - 1) "kill_" substr($2, i) }
         $1 == "SPEC-MUT" && $3 == "EQUIV" && $4 == "PROVED" { print $5 }' "$RUN/stages/spec_mutation.log" > "$SM/replay.txt"
    spec_replay spec_mutation "$SM/replay.txt" "$(grep -cE '^SPEC-MUT [^ ]+ (KILLED|EQUIV PROVED) ' "$RUN/stages/spec_mutation.log")" >> "$RUN/stages/spec_mutation.log" || stage_set spec_mutation ERROR
  fi
  sc=$(grep -m1 '^SPEC-MUT-SCORE ' "$RUN/stages/spec_mutation.log")
  zl=$(sed -n 's/^SPEC-MUT-ZERO //p' "$RUN/stages/spec_mutation.log" | head -1)
  ul=$(sed -n 's/^SPEC-MUT-UNMUTATED //p' "$RUN/stages/spec_mutation.log" | head -1)
  # unmutated_sites: the sites the generator did not mutate (an && or || whose swap would regroup its expression), so
  # a reader of the verdict sees which sites the spec's form exempted
  [ -z "$sc" ] || jq -nc --argjson k "$(echo "$sc" | awk '{print $2}')" --argjson e "$(echo "$sc" | awk '{print $3}')" \
    --argjson t "$(echo "$sc" | awk '{print $4}')" --arg z "${zl:-}" --arg u "${ul:-}" \
    '{killed: $k, equivalent: $e, total: $t, substitution: "global",
      zero_mutant_functions: ($z | split(" ") | map(select(. != "" and . != "none"))),
      unmutated_sites: ($u | split(" ") | map(select(. != "")) | map(capture("^(?<function>.+):(?<kind>[a-z0-9-]+)@(?<at>.+)$")))}' > "$RUN/spec_mutation.json"
else
  echo "SKIP: comparator.json has no spec_methods [\"mutation\"] with a mutation section (a lock before v0.4.0): statements not checked against model mutants" > "$RUN/stages/spec_mutation.log"
  stage_set spec_mutation SKIP
fi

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
