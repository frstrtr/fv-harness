#!/usr/bin/env bash
# c129_spec_methods.sh OUTDIR — methods (a) and (b) in the gate, red first. Prints the lines
#   c129_spec_sat OK|WRONG ...        c130_spec_mutation OK|WRONG ...        c131_spec_methods_declared OK|WRONG ...
#
# The control spec (tests/harness_fv_controls/spec_methods/project: a capped counter, three statements, their _sat
# companions, the three generated mutants and their kills) and variants of it, each locked and signed with a key made
# by this control on the c5d pattern: in its own mktemp directory, shredded after signing (an EXIT trap on failure),
# trusted only through this control's temporary pins file, every gate run carrying the recorded hook
# FV_TEST_HOOK_EPHEMERAL_KEY (CLOSE refuses such a run). Afterwards no key file is left and the real pins are unchanged.
#   c129 (a) the spec as shipped: PASS, spec_sat PASS; (b) a companion removed: FAIL, MISSING; (c) a weaker companion
#        (one hypothesis dropped): FAIL, TYPE; (d) a statement with unsatisfiable hypotheses (h : n < 0) and no
#        possible companion: FAIL, MISSING, and listed TRIVIAL; (e) a statement true by rfl added: PASS, listed in
#        spec_sat_trivial; (f) no spec_methods: spec_sat and spec_mutation SKIP with the reason, the gate PASS (CLOSE
#        then needs --reduced-coverage: formal_task.py's gap rule). Red: (b), (c) and (d) through a harness copy
#        without the spec_sat stage: PASS.
#   c130 (a) PASS with spec_mutation PASS, score 3 0 3; (b) a kill removed: FAIL, SURVIVES; (c) a kill about the
#        unmutated model: FAIL, WRONGTYPE; (d) a mutant (and its kill) dropped from Mutants.lean: FAIL (the file is not
#        the generator's output); (e) a mutant declared equivalent without a reason: FAIL; with a reason and no kill:
#        PASS, EQUIV. Red: (b) and (d) through a harness copy without the spec_mutation stage: PASS.
#   c131 every shipped spec (fixtures/conservation, examples/*/lean) declares spec_methods ["sat", "mutation"]: the
#        release gate on the methods. Each missing one is named.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$ROOT/scripts/lib.sh"
OUT="$1"; mkdir -p "$OUT"
W=$(mktemp -d "$OUT/c129.XXXX"); SP="$ROOT/tests/harness_fv_controls/spec_methods/project"
real_pins() { cat "$ROOT/config/signer_pins.txt" "$ROOT"/locks/*.allowed_signers 2>/dev/null | sha256sum | cut -d' ' -f1; }
pins0=$(real_pins)
KEYD=$(mktemp -d "$W/key.XXXX"); chmod 700 "$KEYD"
shred_key() { [ -d "${KEYD:-}" ] && { find "$KEYD" -type f -exec shred -u {} + 2>/dev/null; rm -rf -- "$KEYD"; }; }
trap shred_key EXIT
ssh-keygen -q -t ed25519 -N "" -C "c129 ephemeral control key" -f "$KEYD/key" > /dev/null
FP=$(ssh-keygen -lf "$KEYD/key.pub" | awk '{print $2}'); PUB=$(cut -d' ' -f1,2 "$KEYD/key.pub")
: > "$W/pins.txt"

variant() { # variant NAME: a copy of the control spec at $W/NAME/project, to be edited, then sealed
  mkdir -p "$W/$1"; cp -r "$SP" "$W/$1/project"; rm -rf "$W/$1/project/.lake"
}
seal() { # seal NAME: lock and sign the variant with the control's key; pin it in the control's own pins file
  local n="$1" L="$W/$1/sm-$1.sha256"
  "$ROOT/scripts/spec_lock.sh" lock "$W/$n/project" "$L" > /dev/null 2>&1
  ssh-keygen -q -Y sign -f "$KEYD/key" -n fv-spec-lock "$L" > /dev/null 2>&1
  printf 'c129 namespaces="fv-spec-lock" %s\n' "$PUB" > "$W/$n/sm-$n.allowed_signers"
  printf 'sm-%s %s c129 ephemeral control key\n' "$n" "$FP" >> "$W/pins.txt"
}
gate() { # gate NAME [HARNESS]: the gate on a sealed variant
  local n="$1" h="${2:-$ROOT}" o="$W/$1/run${2:+-red}"
  FV_TEST_HOOK_EPHEMERAL_KEY=c129 FV_SIGNER_PINS="$W/pins.txt" "$h/scripts/verify_proof.sh" --project "$W/$n/project" \
    --lock "$W/$n/sm-$n.sha256" --out "$o" > "$o.out" 2>&1
  echo $?
}
st() { cat "$W/$1/run${3:+-red}/stages/$2.status" 2>/dev/null || echo none; }
lg() { cat "$W/$1/run${3:+-red}/stages/$2.log" 2>/dev/null; }
C="spec/challenge/Challenge.lean"; S="spec/solution/Solution.lean"
add_thm() { # add_thm NAME THEOREM-NAME CHALLENGE-STATEMENT SOLUTION-PROOF
  local p="$W/$1/project"
  sed -i "s|^end SM\$|theorem $3 := by\n  sorry\n\nend SM|" "$p/$C"
  sed -i "s|^end SM\$|theorem $3 := by\n  $4\n\nend SM|" "$p/$S"
  jq --arg t "SM.$2" '.theorem_names += [$t]' "$p/comparator.json" > "$p/c.json" && mv "$p/c.json" "$p/comparator.json"
}

# The variants.
variant a
variant b; sed -i '/^theorem bump_grows_sat/d' "$W/b/project/$C"
variant c; sed -i 's/^theorem bump_le_sat : ∃ n cap : Nat, n ≤ cap := ⟨0, 0, Nat.le_refl 0⟩$/theorem bump_le_sat : ∃ n cap : Nat, True := ⟨0, 0, trivial⟩/' "$W/c/project/$C"
variant d; add_thm d bump_vac "bump_vac (n : Nat) (h : n < 0) : bump n 0 = 7" "omega"
variant e; add_thm e bump_zero "bump_zero (n : Nat) : n + 0 = n" "rfl"
variant f; jq 'del(.spec_methods)' "$W/f/project/comparator.json" > "$W/f/c.json" && mv "$W/f/c.json" "$W/f/project/comparator.json"
variant mb; sed -i '/^theorem kill_bump_mut2/,+1d' "$W/mb/project/$C"
variant mc; sed -i 's/^theorem kill_bump_mut2 : ¬ ∀ (n cap : Nat), n < cap → bump_mut2 n cap = n + 1 :=$/theorem kill_bump_mut2 : ¬ ∀ (n cap : Nat), n < cap → bump n cap = n :=/' "$W/mc/project/$C"
variant md; python3 -I -B - "$W/md/project" <<'PY'
import pathlib, re, sys
p = pathlib.Path(sys.argv[1])
m = p / "spec/challenge/Mutants.lean"
t = m.read_text()
t = re.sub(r"/-- mutant 3 of `bump`:[^\n]*-/\ndef bump_mut3[^\n]*\n\n?", "", t)
m.write_text(t)
c = p / "spec/challenge/Challenge.lean"
c.write_text(re.sub(r"theorem kill_bump_mut3[^\n]*\n[^\n]*\n", "", c.read_text()))
PY
variant me; sed -i '/^theorem kill_bump_mut1/,+1d' "$W/me/project/$C"
jq '.mutation.equivalent = [{"mutant": "bump_mut1", "reason": ""}]' "$W/me/project/comparator.json" > "$W/me/c.json" && mv "$W/me/c.json" "$W/me/project/comparator.json"
variant mf; sed -i '/^theorem kill_bump_mut1/,+1d' "$W/mf/project/$C"
jq '.mutation.equivalent = [{"mutant": "bump_mut1", "reason": "control only: declared equivalent to test the mechanism"}]' "$W/mf/project/comparator.json" > "$W/mf/c.json" && mv "$W/mf/c.json" "$W/mf/project/comparator.json"
for n in a b c d e f mb mc md me mf; do seal "$n"; done
shred_key; trap - EXIT

# The red harness copies: the gate without spec_sat, and without spec_mutation.
HS="$W/h-nosat"; HM="$W/h-nomut"
for h in "$HS" "$HM"; do mkdir -p "$h"; (cd "$ROOT" && tar --exclude=./tests/harness_fv_controls/logs -cf - .) | (cd "$h" && tar -xf -); done
sed -i 's@^if jq -e '"'"'(.spec_methods // \[\]) | index("sat")'"'"' "\$cfg" > /dev/null 2>&1; then$@if false; then   # c129 red: spec_sat removed@' "$HS/scripts/gate_inner.sh"
sed -i 's@^if jq -e '"'"'((.spec_methods // \[\]) | index("mutation")) and (.mutation | type == "object")'"'"' "\$cfg" > /dev/null 2>&1; then$@if false; then   # c130 red: spec_mutation removed@' "$HM/scripts/gate_inner.sh"
redok=1; grep -q 'c129 red: spec_sat removed' "$HS/scripts/gate_inner.sh" || redok=0; grep -q 'c130 red: spec_mutation removed' "$HM/scripts/gate_inner.sh" || redok=0

# c129
r=""
ra=$(gate a); [ "$ra" = 0 ] && [ "$(st a spec_sat)" = PASS ] || r+="(a) exit=$ra spec_sat=$(st a spec_sat) [$(lg a spec_sat | tail -2 | tr '\n' ' ' | cut -c1-120)]; "
rb=$(gate b); [ "$rb" = 1 ] && [ "$(st b spec_sat)" = FAIL ] && lg b spec_sat | grep -q '^SPEC-SAT SM.bump_grows MISSING' || r+="(b) exit=$rb spec_sat=$(st b spec_sat); "
rc=$(gate c); [ "$rc" = 1 ] && [ "$(st c spec_sat)" = FAIL ] && lg c spec_sat | grep -q '^SPEC-SAT SM.bump_le TYPE' || r+="(c) exit=$rc spec_sat=$(st c spec_sat); "
rd=$(gate d); [ "$rd" = 1 ] && [ "$(st d spec_sat)" = FAIL ] && lg d spec_sat | grep -q '^SPEC-SAT SM.bump_vac MISSING TRIVIAL' || r+="(d) exit=$rd spec_sat=$(st d spec_sat) [$(lg d spec_sat | grep bump_vac)]; "
re_=$(gate e); [ "$re_" = 0 ] && grep -qx 'SM.bump_zero' "$W/e/run/spec_sat_trivial.txt" 2>/dev/null \
  && jq -e '.spec_sat_trivial | index("SM.bump_zero")' "$W/e/run/verdict.json" > /dev/null || r+="(e) exit=$re_ trivial=[$(cat "$W/e/run/spec_sat_trivial.txt" 2>/dev/null)]; "
rf=$(gate f); [ "$rf" = 0 ] && [ "$(st f spec_sat)" = SKIP ] && [ "$(st f spec_mutation)" = SKIP ] && lg f spec_sat | grep -q 'a lock before v0.4.0' \
  || r+="(f) exit=$rf spec_sat=$(st f spec_sat) spec_mutation=$(st f spec_mutation); "
jq -e '.test_hooks | index("FV_TEST_HOOK_EPHEMERAL_KEY")' "$W/a/run/verdict.json" > /dev/null || r+="(a) the ephemeral-key hook is not recorded; "
if [ $redok = 1 ]; then
  for n in b c d; do x=$(gate "$n" "$HS"); [ "$x" = 0 ] || r+="(red $n) without spec_sat: exit=$x, expected PASS; "; done
else r+="(red) the red patch did not apply; "; fi
left=$(find "$W" -name 'key' -o -name 'key.pub' 2>/dev/null); [ -z "$left" ] || r+="key material left: $left; "
[ "$(real_pins)" = "$pins0" ] || r+="the real pins changed; "
if [ -z "$r" ]; then
  echo "c129_spec_sat OK (a) PASS, spec_sat PASS; (b) a companion removed: FAIL MISSING; (c) a weaker companion: FAIL TYPE; (d) unsatisfiable hypotheses: FAIL MISSING, listed TRIVIAL; (e) an rfl statement: PASS, listed trivial; (f) no spec_methods: both stages SKIP with the reason; red: (b)-(d) PASS without the stage; the key shredded, the real pins unchanged"
else echo "c129_spec_sat WRONG $r"; fi
r129="$r"

# c130
r=""
[ "$(st a spec_mutation)" = PASS ] && jq -e '.spec_mutation == {"killed": 3, "equivalent": 0, "total": 3}' "$W/a/run/verdict.json" > /dev/null \
  || r+="(a) spec_mutation=$(st a spec_mutation) $(jq -c .spec_mutation "$W/a/run/verdict.json" 2>/dev/null) [$(lg a spec_mutation | tail -2 | tr '\n' ' ' | cut -c1-120)]; "
x=$(gate mb); [ "$x" = 1 ] && lg mb spec_mutation | grep -q '^SPEC-MUT SM.bump_mut2 SURVIVES' || r+="(b) exit=$x spec_mutation=$(st mb spec_mutation); "
x=$(gate mc); [ "$x" = 1 ] && lg mc spec_mutation | grep -q '^SPEC-MUT SM.bump_mut2 WRONGTYPE' || r+="(c) exit=$x spec_mutation=$(st mc spec_mutation); "
x=$(gate md); [ "$x" = 1 ] && lg md spec_mutation | grep -q "is not spec_mutate.py's output" || r+="(d) exit=$x spec_mutation=$(st md spec_mutation); "
x=$(gate me); [ "$x" = 1 ] && lg me spec_mutation | grep -q 'equivalent mutant without a reason' || r+="(e1) exit=$x spec_mutation=$(st me spec_mutation); "
x=$(gate mf); [ "$x" = 0 ] && lg mf spec_mutation | grep -q '^SPEC-MUT SM.bump_mut1 EQUIV' || r+="(e2) exit=$x spec_mutation=$(st mf spec_mutation); "
if [ $redok = 1 ]; then
  for n in mb md; do x=$(gate "$n" "$HM"); [ "$x" = 0 ] || r+="(red $n) without spec_mutation: exit=$x, expected PASS; "; done
fi
if [ -z "$r" ]; then
  echo "c130_spec_mutation OK (a) PASS, score 3 of 3 killed; (b) a kill removed: FAIL SURVIVES; (c) a kill about the unmutated model: FAIL WRONGTYPE; (d) a mutant dropped: FAIL, not the generator's output; (e) an equivalence without a reason: FAIL, with one: PASS EQUIV; red: (b), (d) PASS without the stage"
else echo "c130_spec_mutation WRONG $r"; fi

# c131: every shipped spec declares both methods.
r=""
for c in "$ROOT"/fixtures/conservation/comparator.json "$ROOT"/examples/*/lean/comparator.json; do
  jq -e '((.spec_methods // []) | index("sat")) and ((.spec_methods // []) | index("mutation")) and (.mutation | type == "object")' "$c" > /dev/null 2>&1 \
    || r+="${c#$ROOT/} "
done
if [ -z "$r" ]; then echo "c131_spec_methods_declared OK every shipped spec declares spec_methods [sat, mutation] with a mutation section"
else echo "c131_spec_methods_declared WRONG without both methods: $r"; fi
