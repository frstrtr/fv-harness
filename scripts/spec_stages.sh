# The three spec stages of the audit (spec_sat, spec_mutation, spec_code) and what they need. Sourced after lib.sh, not executed.
# shellcheck shell=bash
# The caller sets HERE (this directory), RUN (its run directory: trusted/ the solution-free tree, stages/ and exports/),
# LAKE, cfg (RUN/trusted/comparator.json) and chal_mod (its challenge_module), and defines check_trees, which each stage
# calls before it reads a tree and which ends the run when the tree is not the one the caller staged.
# The bodies of the first two stage functions stand unindented, as the top-level code of gate_inner.sh they were.

spec_lint() {
  python3 -I -B "$HERE/spec_lint.py" "$RUN/trusted"
}

# The gate's own rule on the Lake configuration (why, and where it stands: gate_inner.sh). Status 1 with a line per finding.
lake_config_rule() {
  python3 -I -B - "$RUN/trusted" <<'PY_END'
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
}

# Export targets, mirroring Lake's own comparator (Lake/CLI/Check.lean @ v4.36.0: builtinTargets,
# theorem names, permitted axioms, primitiveTargets, definition names) so that
# `lake comparator --*-from-export` sees the same environment Lake's own export would produce.
export_names() { # sets names, from cfg
  LAKE_PRIMITIVES="Nat.add Nat.sub Nat.mul Nat.pow Nat.gcd Nat.div Nat.mod Nat.beq Nat.ble Nat.land
    Nat.lor Nat.xor Nat.shiftLeft Nat.shiftRight String.ofList Char.ofNat List eagerReduce Nat String
    String.mk Char optParam autoParam semiOutParam outParam"
  mapfile -t names < <(
    jq -e '.permitted_axioms | index("Quot.sound")' "$cfg" > /dev/null && printf '%s\n' Quot Quot.mk Quot.lift Quot.ind
    json_names "$cfg" theorem_names
    json_names "$cfg" permitted_axioms
    printf '%s\n' $LAKE_PRIMITIVES
    json_names "$cfg" definition_names)
}
build_export() { # build_export TREE MODULE OUT.ndjson
  local tree="$1" mod="$2" outf="$3" lp
  mkdir -p "$tree/.lake"
  sbx --ro "$tree" --rw "$tree/.lake" --chdir "$tree" -- "$LAKE" build "$mod" || return 1
  lp=$(sbx --ro "$tree" --chdir "$tree" -- "$LAKE" env printenv LEAN_PATH) || return 1
  sbx --ro "$tree" --chdir "$tree" --env LEAN_PATH "$lp" -- \
    "$LEAN_TC/bin/leanexport" "$mod" -- "${names[@]}" > "$outf" || return 1
  [ -s "$outf" ]
}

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
spec_sat_stage() {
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
}

# ---- spec_mutation (method (b)): every mutant of the model excluded by a statement ---------------------
# scripts/spec_mutate.py regenerates the mutants of comparator.json mutation.functions from the locked model; the
# locked spec/challenge/<module>.lean must be exactly that output, so no mutant can be dropped. Then
# prover/FvMutCheck.lean requires, for each mutant, a proved kill whose type is the negation of a listed theorem about
# the globally mutated model (the mutant in place of the function, and in every model function that reaches it), or a
# declared equivalence with a reason (signed with the lock). A declared function with no mutant FAILs; the model
# functions with no mutant are listed (SPEC-MUT-ZERO, spec_mutation.json zero_mutant_functions). Opt-in as for
# spec_sat; without it, SKIP with the reason.
spec_mutation_stage() {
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
    # The places that no pattern changes (`*`, `/`, most numbers, ...), for every model function: no verdict rests on this
    # line. It says what the mutants say nothing about.
    over=$(python3 -I -B "$HERE/spec_mutate.py" --passed "$RUN/trusted") || { echo "SPEC-MUT-CONFIG the places the generator passes over could not be listed"; exit 4; }
    echo "SPEC-MUT-PASSED-OVER $([ -n "$over" ] && paste -sd' ' <<< "$over" || echo none) (calls of other library functions are not counted)"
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
  if [ $rc -eq 4 ] && grep -qE '^SPEC-MUT-CONFIG (declared function .* has no mutant \(no mutation site\)|the generator produced no mutant index)$' "$RUN/stages/spec_mutation.log"; then
    echo "SPEC-MUT-HINT this check changes the model at one place at a time and asks that a theorem notices. It changes comparisons, && and ||, + and -, min and max, booleans and a stored 0 or 1; here it found none of these. The places it passes over are in the line SPEC-MUT-PASSED-OVER above. A spec whose model has nothing else cannot PASS this stage with these patterns" >> "$RUN/stages/spec_mutation.log"
  fi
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
  ol=$(sed -n 's/^SPEC-MUT-PASSED-OVER \(.*\) (calls of .*/\1/p' "$RUN/stages/spec_mutation.log" | head -1)
  # passed_over: per model function, how many places of which kind no pattern changes.
  # unmutated_sites: the sites the generator did not mutate (an && or || whose swap would regroup its expression), so
  # a reader of the verdict sees which sites the spec's form exempted
  [ -z "$sc" ] || jq -nc --argjson k "$(echo "$sc" | awk '{print $2}')" --argjson e "$(echo "$sc" | awk '{print $3}')" \
    --argjson t "$(echo "$sc" | awk '{print $4}')" --arg z "${zl:-}" --arg u "${ul:-}" --arg o "${ol:-}" \
    '{killed: $k, equivalent: $e, total: $t, substitution: "global",
      zero_mutant_functions: ($z | split(" ") | map(select(. != "" and . != "none"))),
      unmutated_sites: ($u | split(" ") | map(select(. != "")) | map(capture("^(?<function>.+):(?<kind>[a-z0-9-]+)@(?<at>.+)$"))),
      passed_over: ($o | split(" ") | map(select(. != "" and . != "none")) | map(capture("^(?<function>.+):(?<k>[^:]+)$")
        | {function, places: (.k | split(",") | map(split("=") | {key: .[0], value: (.[1] | tonumber)}) | from_entries)}))}' > "$RUN/spec_mutation.json"
else
  echo "SKIP: comparator.json has no spec_methods [\"mutation\"] with a mutation section (a lock before v0.4.0): statements not checked against model mutants" > "$RUN/stages/spec_mutation.log"
  stage_set spec_mutation SKIP
fi
}

# ---- spec_code: what the compiled model (the fuzz oracle) may rest on ----------------------------------------------
# A csimp theorem makes the compiler call another function than the one the proofs speak about; one proved by sorry, or
# taken as an axiom, makes the fuzzer compare the implementation with a function nothing is proved about. So every
# module that Lake compiles from the locked tree is read (prover/FvCodeCheck.lean), the oracle's too, which no Challenge
# imports: every csimp theorem, and every constant but the listed theorems and the open definitions (definition_names) that
# are not exported, rests on permitted axioms only, or on a listed theorem.
# Not opt-in: it asks nothing of comparator.json that a lock could lack. A .lean file that no library reaches is listed
# (SPEC-CODE-UNBUILT): Lake compiles it into nothing.
# linked_names: the names that the libraries linked beside the oracle define, one per line: Lean's shared libraries, and
# the host's libc, libm, libstdc++ and libgcc, where the compiler that links the fuzzer finds them (any architecture).
# A library that it does not find, or that nm cannot read, is a failure.
linked_names() {
  local l f libs=("$LEAN_TC"/lib/lean/*.so)
  for l in libc.so.6 libm.so.6 libstdc++.so.6 libgcc_s.so.1; do
    f=$(clang++ -print-file-name="$l") && [[ $f == /* ]] && [ -e "$f" ] || { echo "SPEC-CODE-LINKED clang++ finds no $l on this host" >&2; return 1; }
    libs+=("$f")
  done
  for l in "${libs[@]}"; do
    nm -D --defined-only -- "$l" > "$RUN/spec_code/nm.txt" 2> "$RUN/spec_code/nm.err" || { echo "SPEC-CODE-LINKED nm cannot read $l" >&2; return 1; }
    awk '{ sub(/@.*/, "", $NF); print $NF }' "$RUN/spec_code/nm.txt"
  done | LC_ALL=C sort -u
  [ "${PIPESTATUS[*]}" = "0 0" ]
}
spec_code_stage() {
  local SC="$RUN/spec_code" rc n
  check_trees spec_code trusted:1
  mkdir -p "$SC"
  (   # a subshell, as for spec_sat
    spec_lint || exit 3
    bad=$(plain_names "$cfg" '.theorem_names, (.definition_names // []), .permitted_axioms, .challenge_module')
    [ -z "$bad" ] || { echo "SPEC-CODE-CONFIG names that are not plain Lean identifiers: $(paste -sd' ' <<< "$bad")"; exit 4; }
    # the libraries but the solution's ("@/NAME": of this package), and the modules each must yield (its roots)
    python3 -I -B - "$RUN/trusted/lakefile.toml" "$FV_SOLUTION_REL" "$SC" <<'PY_END' || exit 4
import pathlib, re, sys, tomllib
name = re.compile(r"[A-Za-z_][A-Za-z0-9_']*(\.[A-Za-z_][A-Za-z0-9_']*)*")
libs, roots, dirs = [], [], []
for lib in tomllib.load(open(sys.argv[1], "rb")).get("lean_lib", []):
    if pathlib.PurePosixPath(lib.get("srcDir", ".")).is_relative_to(sys.argv[2]): continue
    r = lib.get("roots", [lib.get("name")])
    if not all(isinstance(x, str) and name.fullmatch(x) for x in [lib.get("name"), *r]):
        print(f"SPEC-CODE-CONFIG the library {str(lib.get('name'))[:60]!r}: its name and roots must be plain module names"); sys.exit(1)
    libs.append("@/" + lib["name"]); dirs.append(str(pathlib.PurePosixPath(lib.get("srcDir", ".")))); roots += [] if "globs" in lib else r   # with globs, Lake builds what they name
if not libs: print("SPEC-CODE-CONFIG lakefile.toml has no library but the solution's"); sys.exit(1)
out = pathlib.Path(sys.argv[3])
(out / "libs.txt").write_text("".join(x + "\n" for x in libs)); (out / "roots.txt").write_text("".join(x + "\n" for x in roots))
(out / "dirs.txt").write_text("".join(x + "\n" for x in dict.fromkeys(dirs)))
PY_END
    mapfile -t libs < "$SC/libs.txt"
    sbx --ro "$RUN/trusted" --rw "$RUN/trusted/.lake" --chdir "$RUN/trusted" -- "$LAKE" build "${libs[@]}" > "$SC/build.log" 2>&1 \
      || { grep -A3 'error' "$SC/build.log" | head -20; echo "SPEC-CODE-BUILD the libraries do not build (spec_code/build.log)"; exit 3; }
    # what was compiled: the modules the checker reads. A file whose path is not its module's name (`X.Y.olean` of a
    # module «X.Y») would be read as another module: refused.
    odd=$(cd "$RUN/trusted/.lake/build/lib/lean" && LC_ALL=C find . -regextype posix-extended -name '*.olean' ! -regex "\./([A-Za-z_][A-Za-z0-9_']*/)*[A-Za-z_][A-Za-z0-9_']*\.olean" -printf '%P\n' | head -5 | paste -sd' ')
    [ -z "$odd" ] || { echo "SPEC-CODE-CONFIG a compiled module without a plain name: $odd"; exit 4; }
    (cd "$RUN/trusted/.lake/build/lib/lean" && find . -name '*.olean' -printf '%P\n') | sed 's|\.olean$||; s|/|.|g' | LC_ALL=C sort > "$SC/modules.txt"
    miss=$(LC_ALL=C sort -u "$SC/roots.txt" | comm -23 - "$SC/modules.txt" | paste -sd' ')
    [ -z "$miss" ] || { echo "SPEC-CODE-BUILD no compiled module for the root(s) $miss"; exit 3; }
    (cd "$RUN/trusted" && find . -path ./.lake -prune -o -path "./$FV_SOLUTION_REL" -prune -o -name '*.lean' -printf '%P\n') | LC_ALL=C sort | while IFS= read -r f; do
      c=0
      while IFS= read -r d; do   # below a library's srcDir, under the name of a compiled module
        m=$f; [ "$d" = . ] || { [[ "$f" == "$d"/* ]] || continue; m=${f#"$d"/}; }
        m=${m%.lean}; grep -qxF -- "${m//\//.}" "$SC/modules.txt" && { c=1; break; }
      done < "$SC/dirs.txt"
      [ $c = 1 ] || echo "SPEC-CODE-UNBUILT $f"
    done
    lp=$(sbx --ro "$RUN/trusted" --chdir "$RUN/trusted" -- "$LAKE" env printenv LEAN_PATH) || exit 3
    cp "$HERE/../prover/FvCodeCheck.lean" "$SC/FvCodeCheck.lean"
    jq --rawfile m "$SC/modules.txt" '{modules: ($m | split("\n") | map(select(. != ""))), challenge: .challenge_module, listed: .theorem_names, open_: (.definition_names // []), permitted: .permitted_axioms}' "$cfg" > "$SC/args.json"
    sbx --ro "$RUN/trusted" --ro "$SC" --chdir "$SC" --env FV_CHALLENGE_PATH "$lp" -- \
      "$LEAN_TC/bin/lean" --run FvCodeCheck.lean "$SC/args.json" > "$SC/check.log" 2>&1; rc=$?
    cat "$SC/check.log"; [ $rc -eq 0 ] || exit 3
    # the exported C names, against the lint's rule and against what the fuzzer links beside the oracle
    linked_names > "$SC/linked.txt" || exit 3
    python3 -I -B - "$HERE/spec_lint.py" "$SC/check.log" "$SC/linked.txt" <<'PY_END' || exit 3
import importlib.util, sys
sp = importlib.util.spec_from_file_location("spec_lint", sys.argv[1]); lint = importlib.util.module_from_spec(sp); sp.loader.exec_module(lint)
taken = set(open(sys.argv[3], encoding="utf-8").read().split()); n = 0
for l in open(sys.argv[2], encoding="utf-8"):
    f = l.rstrip("\n").split(" ", 4)
    if len(f) < 3 or f[0] != "SPEC-CODE" or f[2] != "EXPORT": continue
    f += [""] * (5 - len(f))   # a line cut short by an odd name: no name, so refused
    n += 1
    why = lint.export_refused(f[3]) or ("a library that the fuzzer links defines it" if f[3] in taken else None)
    if why: print(f"SPEC-CODE {f[1]} EXPORT-TAKEN {f[3]} {f[4]}: {why}")
print(f"SPEC-CODE-EXPORTS {n} exported, compared with {len(taken)} names of the linked libraries")
PY_END
  ) > "$RUN/stages/spec_code.log" 2>&1
  rc=$?
  n=$(grep -c . "$SC/modules.txt" 2>/dev/null)
  if [ $rc -eq 4 ]; then stage_set spec_code FAIL
  elif [ $rc -ne 0 ] || ! grep -qx "SPEC-CODE-DONE $n" "$RUN/stages/spec_code.log"; then stage_set spec_code ERROR
  # one status line per compiled module, no more and no fewer
  elif ! cmp -s "$SC/modules.txt" <(awk '$1 == "SPEC-CODE" && ($3 == "OK" || $3 == "FINDINGS") { print $2 }' "$RUN/stages/spec_code.log" | LC_ALL=C sort); then
    echo "SPEC-CODE-COUNT the status lines are not one per compiled module" >> "$RUN/stages/spec_code.log"; stage_set spec_code ERROR
  elif grep -qE '^SPEC-CODE [^ ]+ (CSIMP|SORRY|AXIOM|EXPORT-TAKEN|FINDINGS) ' "$RUN/stages/spec_code.log"; then stage_set spec_code FAIL
  else stage_set spec_code PASS; fi
}
