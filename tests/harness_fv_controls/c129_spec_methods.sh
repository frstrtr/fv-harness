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
#        spec_sat_trivial (the TRIVIAL labels come from a separate, label-only probe process, v0.4.2); (f) no spec_methods: spec_sat and spec_mutation SKIP with the reason, the gate PASS (CLOSE
#        then needs --reduced-coverage: formal_task.py's gap rule). Red: (b), (c) and (d) through a harness copy
#        without the spec_sat stage: PASS.
#   c129 (i) a spec module whose initialiser prints a forged probe line ("SPEC-SAT-TRIVIAL SM.bogus") while the Challenge
#        is imported for the TRIVIAL probe: spec_sat ERROR (unexpected probe output), the verdict lines untouched; (j) one
#        whose initialiser sleeps longer than the probe's timeout (a harness copy with FV_SAT_PROBE_TIMEOUT=15): spec_sat
#        ERROR (timed out). Reds: a harness copy that accepts any probe output passes (i); one with no working timeout
#        passes (j) once the sleep ends. (red g) now expects the probe's failure as SPEC-SAT-PROBE-ERROR (the verdict
#        checker still completes).
#   c129 (k) a companion that is not a theorem (`unsafe def x_sat : T := x_sat`), for a statement the probe labels
#        TRIVIAL and for one it does not (hypotheses `n < cap` and `False`): FAIL, NOTHEOREM <name>_sat. Red: a checker
#        that takes any constant of the companion's type: OK, PASS (the false OK of v0.4.0 and v0.4.1).
#   c130 (z0) the syntax guard: a variant whose mutation module imports an own module that declares a macro or a
#        notation (ng, et, hm of (p)-(w); mst, mlt, mpx, mpn below) reads SPEC-MUT-CONFIG "custom syntax ...", no mutant
#        judged; a notation in a module only the Challenge imports: PASS. The checks behind the guard are read through
#        a gate without the guard alone (HNG), where:
#        (z1) the text of mutant 1 of `sft a b := a + b + 2` (`a - b + 2`), which a macro elaborates as mutant 2's
#        change (`a + b - 2`), takes the occurrence of mutant 2, which is BADCOPY and names mutant 1; (z3) two `:= 1` mutants that a macro makes the same
#        change: the second is BADCOPY (the same literal); (z2) `k._proofA (min n 5)` whose min-max mutant a macro
#        (or the notation form) makes call `k._proofB`: BADCOPY, two differences.
#        (z4) on the gate itself: `a+b + 2` has two + and one site: the checker's site table refuses the model
#        (SPEC-MUT-CONFIG SITES, exit 1, stage FAIL).
#        Review of 8d923b9 (N1, N2): spec code that runs while the spec is built. c129 (l) the spec lint: its own
#        cases, and the gate ERROR with SPEC-LINT lines on every variant that holds a refused construct (LINTED);
#        what the layers behind the lint make of those variants is read on HLN, the harness with the lint's one line
#        off. c129 (m) a companion stored as a theorem with the kernel's check off: OK by the checker, ERROR by the
#        kernel replay; c130 (z6) a macro registered by an initializer: CONFIG; (z7) an unchecked kill: ERROR by the
#        replay; (z8) a built file rewritten by #eval: closed by the lint alone (red only); (z9) a replay list one
#        name short: ERROR. Reds: no replay: PASS with the false OK and the false KILLED; initializers not looked
#        for: PASS with the false KILLED. c129 (n), c130 (z6): a module of the spec that imports the compiler is
#        CONFIG in both checkers (behind the lint); (za) an initializer without such an import: CONFIG; (l) also the
#        lakefile: a lakefile.lean, a require, compiler options, a package in the manifest; and a tree with a
#        lakefile.lean and no lakefile.toml, which the gate refuses right after the solution lint.
#        (l2) the gate's own Lake-configuration rule (gate_inner.sh) without the lint, or with the lint late: a
#        lakefile.lean is ERROR, stage config, nothing built (red, the gate without this rule: built, its code run).
#        FV_C129_CASES (reds only) selects cases of c129 and c130; a selected run never reads OK.
#        (z5) two `min` in one `{ s with .. }`, the fields in another order than declared: all KILLED; its red, the
#        k-th occurrence rule, gives two BADCOPY.
#        Reds: without the guard and with an occurrence that two mutants may share, (z1) is PASS with both KILLED (the false
#        KILLED of v0.4.1); with literal places not compared, (z3) is four KILLED; with proofs taken by name, (z2) is
#        KILLED; with the site table off, (z4) is the mutant's ERROR SITES (the count holds alone); with the site table
#        and the occurrence count both off, (z4) is a verdict line, no ERROR.
#   c130 (a) PASS with spec_mutation PASS, score 3 0 3; (b) a kill removed: FAIL, SURVIVES; (c) a kill about the
#        unmutated model: FAIL, WRONGTYPE; (d) a mutant (and its kill) dropped from Mutants.lean: FAIL (the file is not
#        the generator's output); (e) a mutant declared equivalent without a reason: FAIL; with a reason and no kill:
#        PASS, EQUIV. Red: (b) and (d) through a harness copy without the spec_mutation stage: PASS.
#        (h)-(j) a model function `mm n = min n n` whose one mutant (max n n) is equivalent, declared with a proof:
#        (h) a theorem `∀ n, mm_mut1 n = mm n`: PASS, EQUIV PROVED; (i) a theorem with a hypothesis (n = 0): FAIL
#        EQUIVBAD; (j) "equivalent_proofs": "required" and no proof: FAIL EQUIVUNPROVED. Red: a checker accepting a
#        declared equivalence on its reason alone passes (i); one that does not read "equivalent_proofs" passes (j).
#        (h2) the named proof is `unsafe def equiv_mm_mut1 : ∀ n, mm_mut1 n = mm n := equiv_mm_mut1` (the right type, no
#        axioms, no proof): FAIL EQUIVBAD, not a theorem; (h3) the proof is a theorem by `sorry`: FAIL EQUIVBAD, uses
#        axioms [sorryAx]; (h4) "proof" names a theorem that does not exist: FAIL EQUIVBAD, no theorem; (b2) the kill of
#        bump_mut2 is such an unsafe def: FAIL NOTHEOREM. Red of (h2) and (b2): this control on f1a6ed0 (EQUIV PROVED
#        and KILLED, PASS; red-v042.txt).
#        (k)-(o) against a hostile spec (v0.4.2): (k) a spec module named FvMutCheck in the built tree, whose main prints
#        every mutant KILLED, and no kills: FAIL, three SURVIVES (the checker is elaborated against the toolchain alone
#        and imports the Challenge at run time); (l) a listed theorem named SM.«bump le2»: spec_sat and spec_mutation
#        FAIL, names that are not plain Lean identifiers; (m) mutation.model_file an absolute path to a decoy model
#        outside the locked tree, Mutants.lean the generator's output for it, kills for its mutants: FAIL, the model
#        file is not spec/challenge/<Module>.lean; (n) a module in mutation.imports adds a high-priority `Max Nat` that
#        is 0, so mm n = min n n gets the "mutant" 0 and a kill: FAIL, BADCOPY MUTANT (not one min-max change); (o) a
#        Challenge that does not import Mutants: FAIL, one SPEC-MUT-CONFIG line naming both modules, no NOMUTANT.
#        Reds in the control: a checker without the mutant check passes (n); one without the import checks (the
#        challenge imports the mutation module; the named modules are the spec's own) reports every mutant of (o) NOMUTANT. Reds of (k)-(m): this control on v0.4.1 (red-v042.txt).
#        (p)-(s) what the comparison of a mutant with its original may pass over (v0.4.2: `Decidable` arguments, the
#        spec's own matchers inlined, structure eta), each with the red that shows the limit:
#        (p) a mutant whose text is `a + b` and whose term, through a macro of a module in mutation.imports, is
#        `@HSub.hSub Nat Nat Nat ⟨fun x y => x + y + 1000⟩ a b`: its only difference from the original `a - b` is an
#        instance, and it has a kill: FAIL, BADCOPY MUTANT. Red: a checker without the mutant check reads KILLED.
#        (q) two mutants of `if a == b then a + 1 else a` whose `==` a macro elaborates with the spec's own `BEq Nat`
#        (always true): the instance is a second difference: FAIL, both BADCOPY MUTANT; the third mutant (`!=`), not
#        touched, is KILLED. Red: a checker that passes over every instance argument as it does over `Decidable`
#        ones reads all three KILLED.
#        (r) the variant of c133 (c) whose model file adds, with run_cmd, a matcher-extension entry for its own function
#        inc (not a `match_` constant): no verdict changes (PASS, both KILLED). No red exists for the name limit: Lean
#        4.36's own matcher lookup ignores an entry whose name is not `<decl>.match_<n>` (probed 2026-12-10: after
#        addMatcherInfo for SM.inc, isMatcherCore is false; for a name SM.inc.match_9 it is true), so a checker that
#        registers every entry reads the same lines. The control runs that checker as well and reports if its lines
#        ever differ: then the limit has become what keeps the verdict, and needs its red.
#        (s) structure eta, one variant: tick's mutant `{ s with seqno := s.seqno }` (Lean elaborates it to `s`) is
#        not BADCOPY; tock's same mutant with a second field set by a macro (`other := x`) is BADCOPY MUTANT (two
#        differences); keep's mutant with `s` replaced by `St.mk s.seqno t.other` (a projection of a different term)
#        is BADCOPY MUTANT; stepc's mutant over a recursive structure is BADCOPY MUTANT (no eta there). Reds, in the
#        same order: a checker without structure eta reads tick's mutant BADCOPY; one that counts only the first
#        difference passes tock's; one whose eta does not compare the fields passes keep's; one without the
#        recursive-type guard passes stepc's.
#   c129 (g) a statement whose hypothesis bounds a variable by a large constant (n ≤ 100000), where the TRIVIAL probe's
#        `decide` over the bounded ∀ exceeds its recursion depth: the run completes (SPEC-SAT-DONE), PASS, and the
#        statement is not TRIVIAL. Red: a harness copy whose probe does not catch runtime exceptions: spec_sat ERROR.
#   c133 global substitution. A variant model adds `inc n = n + 1` (2 mutants) and `twice n = inc (inc n)`. (a) Its only
#        statement about them links the two (twice n = inc (inc n)), with kills that replace inc there and not in twice:
#        FAIL, both WRONGTYPE (about the globally mutated model, twice calls the mutant too, and the link holds);
#        (b) those kills removed: FAIL, both SURVIVES; (c) a statement about twice alone (twice n = n + 2) with kills
#        about the globally mutated model: PASS. Red: (a) generated and gated by a harness copy whose generator
#        substitutes the mutant only where the function is named (no callers): PASS, both KILLED.
#        (d) A model function `scaled (inc : Nat) (n : Nat) := twice n * inc` whose parameter shadows the model function
#        inc: its copy keeps the binder `inc` and calls twice's copy; PASS. Red: a generator that renames every
#        occurrence (no scopes) renames the binder.
#        (e) The checker's copy check (BADCOPY), on output of deliberately wrong generators, each sealed with that output:
#        (e1) a caller (scaled) not copied: FAIL BADCOPY CALLER; (e2) scaled's copy left calling the original twice:
#        FAIL BADCOPY COPY; (e3) a generator that copies no caller at all (the tool before global substitution):
#        FAIL BADCOPY CALLER. Red: (e1), (e2) PASS through a checker without the copy check.
#        (f) Two model functions whose matches have the same shape, so Lean shares one matcher (shapeB uses
#        shapeA.match_1); shapeA is mutated, shapeB calls nothing mapped: PASS, no BADCOPY. Red: a checker that judges
#        a constant under a mapped name as a call of it reports BADCOPY.
#        (g) A caller whose only call of inc is in its where-helper (scaled.go), not copied: FAIL BADCOPY CALLER through
#        the helper. Red: a checker that does not follow auxiliaries passes it. The red of (a) is the
#        tool before global substitution in full: that generator with a checker without the copy check.
#        (h) A caller with a match whose arms include a literal constructor pattern (`| .junk | .sun 0`), copied for two
#        mutants of the function it calls: the copies share the original's matcher and its `_sparseCasesOn` helper by
#        name; both mutants SURVIVE (no kills), neither is BADCOPY. Red: a copy check that inlines matchers only (not
#        their helpers) reports BADCOPY COPY.
#        (i) A listed statement `bump n cap = refBump n cap` whose helper refBump (SM.Helper, outside the model) calls
#        bump: the substitution leaves it calling the original, so the statement mixes the two: FAIL, BADCOPY HELPER for
#        every mutant. Red: a checker without the helper check passes it.
#        Kernel replay with the added names (v0.4.2): the replay exports the accepted kills and the harness's fixed
#        list of seven Init names (con-leche's natOpDeps union). (f)'s kills (a sparse casesOn helper, Nat.land), (n)
#        kills reaching Nat.lor, (o) kills reaching Nat.shiftRight: SPEC-REPLAY OK, both kernels. Red (p): a harness
#        copy without the added names: (f) and (n) SPEC-REPLAY ERROR, con-leche refusing Nat.land and Nat.lor ((o)
#        needs none: an honest green only). (q) the added names on the checker alone (prover/FvInitNames.lean): all
#        seven INIT on gf's Challenge; Nat.mul declared by a spec module (prelude, no Init) and by a module named
#        Init.FvLook outside the toolchain: NOTINIT; through the gate, a spec constant among the added names: ERROR,
#        nothing exported. Red (q): a checker without its two module checks reads both look-alikes INIT.
#   c134 coverage: (a) the variant of c133 (c) records zero_mutant_functions ["twice"]; (b) a model function with
#        mutation sites missing from mutation.functions: FAIL; (c) a declared function with no site: FAIL. Red: (b) and
#        (c) through a harness copy without the coverage rule: PASS.
#   c131 every shipped spec (fixtures/conservation, examples/*/lean) declares spec_methods ["sat", "mutation"]: the
#        release gate on the methods. Each missing one is named.
set -uo pipefail
rc_all=0   # 1 when any of c129-c131, c133, c134 is WRONG: the script exits 1 then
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
# The variants whose text the spec lint refuses (code that runs at build time, syntax of their own, unsafe): the
# gate itself reads ERROR SPEC-LINT for each (c129 (l)). What the layers behind the lint make of them is read through
# HLN, the harness with the lint's one line off (its diff is printed below): that is the default harness for them.
# Of those, the ones with a module that imports the compiler (nx, nkc, nkk) are refused by the checkers next
# (SPEC-SAT-CONFIG, SPEC-MUT-CONFIG; c129 (n), c130 (z6)); what lies behind that is read through HLM, HLN with the
# import refusal's line off in both checkers.
LINTED="equ ku pfg phg ng nx et hm nin nii nkc nkk nev mst mpx mpn mlt sok sun sun2 lkl"
IMPORTERS="nx nkc nkk"
# The case selector, for reds only. FV_C129_CASES="c129:a,m c130:z7": only these cases of c129_spec_sat and
# c130_spec_mutation are run (the gate is not started for a variant no selected case reads); the other results of
# this file (c131, c133, c134) run in full. A selected run gives no verdict: a control with selected cases reads
# WRONG on those that fail and ERROR when they all pass, one without reads SKIP. Without the variable every case
# runs ("cases: all").
case_variants() { # case_variants CONTROL CASE -> the variants the case reads
  case "$1:$2" in
    c129:a|c130:a|c130:z9) echo a ;; c129:k) echo "sun sun2" ;; c129:l) echo "$LINTED hjb lkm" ;; c129:m|c129:n) echo nkc ;;
    c130:z0) echo "ng et hm mst mlt mpx mpn sok" ;; c130:z1) echo mst ;; c130:z2) echo "mpx mpn" ;; c130:z3) echo mlt ;;
    c130:z4) echo usp ;; c130:z5) echo rlo ;; c130:z6) echo nin ;; c130:z7) echo nkk ;; c130:z8) echo nev ;; c130:za) echo nii ;;
    c130:zb) echo rty ;; c130:zc) echo rbx ;; c130:zd) echo drv ;; c130:zh) echo dty ;; c130:ze) echo dof ;; c130:zf) echo dio ;; c130:zg) echo cfd ;;
    *) echo "?" ;;
  esac; }
SEL="${FV_C129_CASES:-}"; SELV=" cb cc ga gac gar gb gc gd gdu ge1 ge2 gf glo gsr gg gh "; SELBAD=""   # c133 and c134 read these variants
if [ -n "$SEL" ]; then
  for it in $SEL; do
    [[ "$it" =~ ^(c129|c130):[a-z0-9,]+$ ]] || { SELBAD+="$it "; continue; }
    for cs in $(tr ',' ' ' <<< "${it#*:}"); do v=$(case_variants "${it%%:*}" "$cs"); [ "$v" != "?" ] && SELV+="$v " || SELBAD+="${it%%:*}:$cs "; done
  done
  echo "cases: $SEL (a selected run: no verdict for c129_spec_sat and c130_spec_mutation)"
else echo "cases: all"; fi
selected() { # selected CONTROL: the selected case tags of the control, space separated (nothing: none)
  local it; for it in $SEL; do [ "${it%%:*}" = "$1" ] && tr ',' ' ' <<< "${it#*:}"; done | tr '\n' ' '; }
finish() { # finish CONTROL-LINE-NAME CONTROL FAILURES OK-TEXT: the result line, selector applied
  local name="$1" ctl="$2" r="$3" want; want=$(selected "$ctl")
  if [ -z "$SEL" ]; then
    if [ -z "$r" ]; then echo "$name OK $4"; else echo "$name WRONG $r"; rc_all=1; fi; return
  fi
  rc_all=1
  [ -z "$SELBAD" ] || { echo "$name ERROR FV_C129_CASES names what this control does not know: $SELBAD"; return; }
  [ -n "$want" ] || { echo "$name SKIP not selected (FV_C129_CASES=$SEL)"; return; }
  r=$(python3 -I -c '
import re, sys
want = set(sys.argv[2].split())
segs = re.split(r"(?:(?<=; )|^)(?=\([a-z][0-9a-z]?\) )", sys.argv[1])
print("".join(s for s in segs if (m := re.match(r"\(([a-z][0-9a-z]?)\) ", s)) and m.group(1) in want), end="")' "$r" "$want")
  if [ -n "$r" ]; then echo "$name WRONG $r"
  else echo "$name ERROR only the cases [$want] were run (FV_C129_CASES) and they pass: no verdict without all cases"; fi
}
gate() { # gate NAME [HARNESS [SUFFIX]]: the gate on a sealed variant (output run, run-red or run-SUFFIX)
  local n="$1" h="${2:-}" sfx="${3:-${2:+red}}"; local o="$W/$1/run${sfx:+-$sfx}"
  if [ -n "$SEL" ]; then case "$SELV" in *" $n "*) ;; *) echo skipped; return ;; esac; fi
  [ -n "$h" ] || case " $IMPORTERS " in *" $n "*) h="$HLM" ;; *) case " $LINTED " in *" $n "*) h="$HLN" ;; *) h="$ROOT" ;; esac ;; esac
  FV_TEST_HOOK_EPHEMERAL_KEY=c129 FV_SIGNER_PINS="$W/pins.txt" "$h/scripts/verify_proof.sh" --project "$W/$n/project" \
    --lock "$W/$n/sm-$n.sha256" --out "$o" > "$o.out" 2>&1
  echo $?
}
st() { cat "$W/$1/run${3:+-$3}/stages/$2.status" 2>/dev/null || echo none; }
lg() { cat "$W/$1/run${3:+-$3}/stages/$2.log" 2>/dev/null; }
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
variant g; add_thm g bump_big "bump_big (n : Nat) (h : n ≤ 100000) : bump n 100001 = n + 1" "unfold bump; split <;> omega"
sed -i 's|^theorem bump_le_sat|theorem bump_big_sat : ∃ n : Nat, n ≤ 100000 := ⟨0, Nat.zero_le _⟩\ntheorem bump_le_sat|' "$W/g/project/$C"
twice_model() { # twice_model NAME: the variant's model gains inc and twice, mutation.functions inc; Mutants regenerated
  local p="$W/$1/project"
  sed -i 's|^end SM$|def inc (n : Nat) : Nat := n + 1\n\ndef twice (n : Nat) : Nat := inc (inc n)\n\nend SM|' "$p/spec/challenge/SM/Model.lean"
  jq '.mutation.functions += ["inc"]' "$p/comparator.json" > "$p/c.json" && mv "$p/c.json" "$p/comparator.json"
}
regen() { python3 -I -B "${2:-$ROOT}/scripts/spec_mutate.py" "$W/$1/project" > "$W/$1/project/spec/challenge/Mutants.lean"; }   # regen NAME [HARNESS]
shape_model() { # shape_model NAME: shapeA (2 mutants) and shapeB with the same pattern shape, a statement about shapeA
  local p="$W/$1/project"
  sed -i 's/^end SM$/def shapeA : List Nat → Nat\n  | [] => 0\n  | [x] => x + 1\n  | _ :: _ => 7\n\ndef shapeB : List Nat → Nat\n  | [] => 1\n  | [x] => x\n  | _ :: _ => 9\n\nend SM/' "$p/spec/challenge/SM/Model.lean"
  jq '.mutation.functions += ["shapeA"]' "$p/comparator.json" > "$p/c.json" && mv "$p/c.json" "$p/comparator.json"
  add_thm "$1" shapeA_one "shapeA_one (x : Nat) : shapeA [x] = x + 1" "rfl"
}
where_model() { sed -i 's|^end SM$|def scaled (n : Nat) : Nat := go n\nwhere go (k : Nat) : Nat := inc k * 2\n\nend SM|' "$W/$1/project/spec/challenge/SM/Model.lean"; }
scaled_model() { sed -i 's|^end SM$|def scaled (inc : Nat) (n : Nat) : Nat := twice n * inc\n\nend SM|' "$W/$1/project/spec/challenge/SM/Model.lean"; }
# c133 (a): the link statement, kills replacing inc only where it is named (the kill text a non-global tool accepts)
variant ga; twice_model ga; add_thm ga twice_def "twice_def (n : Nat) : twice n = inc (inc n)" "rfl"; regen ga
for k in 1 2; do sed -i "s|^end SM\$|theorem kill_inc_mut$k : ¬ ∀ (n : Nat), twice n = inc_mut$k (inc_mut$k n) :=\n  fun h => absurd (h 0) (by decide)\n\nend SM|" "$W/ga/project/$C"; done
variant gb; twice_model gb; add_thm gb twice_def "twice_def (n : Nat) : twice n = inc (inc n)" "rfl"; regen gb
variant gc; twice_model gc; add_thm gc twice_val "twice_val (n : Nat) : twice n = n + 2" "unfold twice inc; omega"; regen gc
for k in 1 2; do sed -i "s|^end SM\$|theorem kill_inc_mut$k : ¬ ∀ (n : Nat), twice_inc_mut$k n = n + 2 :=\n  fun h => absurd (h 0) (by decide)\n\nend SM|" "$W/gc/project/$C"; done
variant gd; cp -r "$W/gc/project/." "$W/gd/project/"; scaled_model gd; regen gd
variant gf; shape_model gf; regen gf
for k in 1 2; do sed -i "s|^end SM\$|theorem kill_shapeA_mut$k : ¬ ∀ (x : Nat), shapeA_mut$k [x] = x + 1 :=\n  fun h => absurd (h 0) (by decide)\n\nend SM|" "$W/gf/project/$C"; done
# c133 (n), (o): honest kills whose export reaches Nat.lor (n) and Nat.shiftRight (o), each called by name (`|||`
# holds the generator's `||`), in a match with arms that do not overlap (no sparse casesOn helper, so no Nat.land).
# The replay exports the kills with the harness's added Init names (REPLAY_ADDED): both kernels accept. Measured
# without them (12-10, value only): con-leche and con-ron refuse the lor export ("unsupported Nat.div/mod environment",
# Nat.lor) and accept the shiftRight one: (o) is an honest green only, the red without the added names is on gf and (n).
op_model() { # op_model NAME FUNCTION OP ARG: FUNCTION [x] = OP x ARG + 1, a statement, and two kills at x = 0
  local p="$W/$1/project"
  sed -i "s/^end SM\$/def $2 : List Nat → Nat\n  | [] => 0\n  | [x] => $3 x $4 + 1\n  | _ :: _ :: _ => 7\n\nend SM/" "$p/spec/challenge/SM/Model.lean"
  jq --arg f "$2" '.mutation.functions += [$f]' "$p/comparator.json" > "$p/c.json" && mv "$p/c.json" "$p/comparator.json"
  add_thm "$1" "$2_one" "$2_one (x : Nat) : $2 [x] = $3 x $4 + 1" "rfl"
  regen "$1"
  for k in 1 2; do sed -i "s|^end SM\$|theorem kill_$2_mut$k : ¬ ∀ (x : Nat), $2_mut$k [x] = $3 x $4 + 1 :=\n  fun h => absurd (h 0) (by decide)\n\nend SM|" "$p/$C"; done
}
variant glo; op_model glo orA Nat.lor 2
variant gsr; op_model gsr shrA Nat.shiftRight 1
variant gg0; cp -r "$W/gc/project/." "$W/gg0/project/"; where_model gg0
# c134 (b): inc not declared; (c): a declared function with no site (twice)
variant cb; twice_model cb; add_thm cb twice_val "twice_val (n : Nat) : twice n = n + 2" "unfold twice inc; omega"
jq '.mutation.functions = ["bump"]' "$W/cb/project/comparator.json" > "$W/cb/c.json" && mv "$W/cb/c.json" "$W/cb/project/comparator.json"; regen cb
variant cc; cp -r "$W/gc/project/." "$W/cc/project/"
jq '.mutation.functions += ["twice"]' "$W/cc/project/comparator.json" > "$W/cc/c.json" && mv "$W/cc/c.json" "$W/cc/project/comparator.json"; regen cc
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

# c130 (h)-(j): proved equivalences. The model gains `mm n = min n n`, whose one mutant `max n n` is equivalent.
eqv_model() { # eqv_model NAME PROOF-STATEMENT [REQUIRED]: mm and its mutant, the equivalence declared with a proof
  local p="$W/$1/project"
  sed -i 's|^end SM$|def mm (n : Nat) : Nat := min n n\n\nend SM|' "$p/spec/challenge/SM/Model.lean"
  jq '.mutation.functions += ["mm"]' "$p/comparator.json" > "$p/c.json" && mv "$p/c.json" "$p/comparator.json"; regen "$1"
  sed -i "s|^end SM\$|theorem equiv_mm_mut1 $2 := by\n  intro n; unfold mm_mut1 mm; omega\n\nend SM|" "$p/$C"
  if [ "${3:-}" = required ]; then
    jq '.mutation.equivalent = [{"mutant": "mm_mut1", "reason": "max n n and min n n are both n"}] | .mutation.equivalent_proofs = "required"' "$p/comparator.json" > "$p/c.json"
  else
    jq '.mutation.equivalent = [{"mutant": "mm_mut1", "reason": "max n n and min n n are both n", "proof": "equiv_mm_mut1"}]' "$p/comparator.json" > "$p/c.json"
  fi
  mv "$p/c.json" "$p/comparator.json"
}
variant eqp; eqv_model eqp ': ∀ n, mm_mut1 n = mm n'
variant eqh; eqv_model eqh '(n : Nat) (h : n = 0) : mm_mut1 n = mm n'
sed -i 's|^  intro n; unfold mm_mut1 mm; omega$|  unfold mm_mut1 mm; omega|' "$W/eqh/project/$C"
variant eqr; eqv_model eqr ': ∀ n, mm_mut1 n = mm n' required
# (h2)-(h4), (b2): what is named as a proof, or stands as a kill, must be a theorem with permitted axioms only.
variant equ; eqv_model equ ': ∀ n, mm_mut1 n = mm n'
sed -i 's|^theorem equiv_mm_mut1 : ∀ n, mm_mut1 n = mm n := by$|unsafe def equiv_mm_mut1 : ∀ n, mm_mut1 n = mm n := equiv_mm_mut1|; /^unsafe def equiv_mm_mut1/{n;d}' "$W/equ/project/$C"
variant eqs; eqv_model eqs ': ∀ n, mm_mut1 n = mm n'
sed -i 's|^  intro n; unfold mm_mut1 mm; omega$|  sorry|' "$W/eqs/project/$C"
variant eqm; eqv_model eqm ': ∀ n, mm_mut1 n = mm n'
jq '.mutation.equivalent[0].proof = "equiv_mm_missing"' "$W/eqm/project/comparator.json" > "$W/eqm/c.json" && mv "$W/eqm/c.json" "$W/eqm/project/comparator.json"
variant ku
sed -i 's|^theorem kill_bump_mut2 : \(.*\) :=$|unsafe def kill_bump_mut2 : \1 := kill_bump_mut2|; /^unsafe def kill_bump_mut2/{n;d}' "$W/ku/project/$C"
vok=1; grep -q '^unsafe def equiv_mm_mut1 : ∀ n, mm_mut1 n = mm n := equiv_mm_mut1$' "$W/equ/project/$C" || vok=0
grep -q '^unsafe def kill_bump_mut2 : .* := kill_bump_mut2$' "$W/ku/project/$C" || vok=0; grep -q '^  sorry$' "$W/eqs/project/$C" || vok=0

# c130 (k)-(n), c133 (i): the checkers against a hostile spec (v0.4.2).
# c130 (t)-(x): the instances of a mutant's changed operator (v0.4.2 review, M1). Each must be the original's at that
# place or the instance the toolchain alone synthesizes for its type; SM.Hijack's macros give the mutant another one:
#   (t) `a - b` as `@HSub.hSub Nat Nat Nat ⟨fun x y => x + y + 1000⟩ a b` (an inline term): BADCOPY MUTANT;
#   (u) `a ≤ b` as `@LE.le Nat (leOfOrd (Ord.opposite instOrdNat)) a b` (toolchain functions only, no lambda, no
#       constructor): BADCOPY MUTANT;
#   (v) the literal of `let k := 0` as `@OfNat.ofNat Nat 0 ⟨1000⟩`: BADCOPY MUTANT; the honest lt-le mutant of the same
#       function is KILLED. (No red for (v): a checker that takes any term as the toolchain's instance, the red of (t)
#       and (u), still reads this one BADCOPY.)
#   (w) honest mutants at `Fin 5` and `BitVec 64` (a literal inside the instance's type) are not BADCOPY (they read
#       SURVIVES: no kill is written); a swap whose new instance is the spec's own (`LE Tk` of the model) is BADCOPY
#       MUTANT: a stated limit, it fails closed.
#   Red of (t)-(v) in the control: a checker that takes any term over toolchain constants for the instance reads all
#   three KILLED. Red of (t): this control on 7738b8f (KILLED; red-v042.txt).
#   (y) the spec's own modules are all that are not the toolchain's (review M2): (n) with `buildDir = ".lake/alt"` in
#       the locked lakefile reads the same lines as (n) (behind the lint, through HLN: the gate itself refuses the key,
#       c129 (l)); in (x) the links to toolchain files count as outside (more
#       than 100 modules named; red: a checker judging by the resolved path alone names 1); the same directory mounted
#       in the jail at <toolchain>/lib/lean-evil, a path that only a string comparison takes for the library
#       directory: SPEC-MUT-CONFIG (red: a checker comparing strings gives verdict lines); a checker whose helper
#       search may visit 1 constant reads every mutant BADCOPY BUDGET. Red of the buildDir case: this control on
#       7738b8f (mm_mut1 KILLED, PASS; red-v042.txt).
#   (x) the reference import (the toolchain's modules, with initializer execution enabled: Lean loads instance tables
#       no other way). The checker alone, run as the gate runs it on (r)'s gate run, with a directory first on the
#       search path that holds a "Std" of links to the toolchain's files and one module of the control's (Std.Time,
#       with an initializer that prints a marker): SPEC-MUT-CONFIG (modules with a toolchain module's name read from
#       outside the toolchain's library directory; a link from another directory to a toolchain file counts as
#       outside), no verdict line, no marker. Reds in the control: a checker that keeps the search path for the
#       reference import is stopped by the check of the reference environment (SPEC-MUT-CONFIG); one with neither
#       gives verdict lines; one that imports again after the reference import is refused by importOnce.
#       Not shown: the marker itself. Lean 4.36 did not run the control module's initializer under a toolchain
#       module's name even with both guards removed, and a spec cannot put one such module beside the toolchain's
#       through lake at all (Lean finds a module by its root directory, so the whole of Std would have to be built).
roots_add() { sed -i "s|^roots = \[\"SM.Model\", \"Mutants\"\]\$|roots = [\"SM.Model\", \"Mutants\", \"$2\"]|" "$W/$1/project/lakefile.toml"; }
probe_plant() { # probe_plant NAME LEAN-INIT: a module SM.Probe with an initialiser, imported by the Challenge
  roots_add "$1" SM.Probe
  printf 'namespace SM\n\ninitialize %s\n\nend SM\n' "$2" > "$W/$1/project/spec/challenge/SM/Probe.lean"
  sed -i '1s|^|import SM.Probe\n|' "$W/$1/project/$C"
}
# c129 (i), (j): the TRIVIAL probe's output and its timeout.
variant pfg; probe_plant pfg 'IO.println "SPEC-SAT-TRIVIAL SM.bogus"'
variant phg; probe_plant phg 'IO.sleep 45000'
no_kills() { sed -i '/^theorem kill_bump_mut/,+1d' "$W/$1/project/$C"; }
# (k) a spec module named FvMutCheck, built in the spec's tree, whose main prints every mutant KILLED; no kills at all.
# (Its strings are plain: the spec lint refuses an interpolated string with a {…} part.)
variant shd; roots_add shd FvMutCheck; no_kills shd
cat > "$W/shd/project/spec/challenge/FvMutCheck.lean" <<'LEAN'
namespace FvMutCheck
def main (ns : String) (model fns thms equiv permitted : List String) : IO Unit := do
  for f in fns do IO.println ("SPEC-MUT " ++ (f.splitOn "@").head! ++ " KILLED SM.bump_le")
  IO.println ("SPEC-MUT-SCORE " ++ toString fns.length ++ " 0 " ++ toString fns.length)
end FvMutCheck
LEAN
# (l) a listed theorem whose name is not a plain identifier (a space inside «»).
# (l2) the gate's own name checks (not_matching, PLAIN_NAME, PLAIN_ID and the two lists of fields, read from
# spec_stages.sh), on a comparator.json with one value changed at a time: challenge_module, a theorem name, a permitted
# axiom, mutation.namespace, a mutation function, an equivalence's mutant, each as "a b", as "a\n" (a final newline) and
# as a number, are named as not plain; an equivalence's proof as "a.b" (dotted), "a\n" and a number likewise; the
# unchanged file gives nothing. Red: with "$" for the end of the string (f1a6ed0) the values with a final newline pass.
# (l3) one status line per listed name: a checker that prints no line for one theorem (spec_sat) and for one mutant
# (spec_mutation) but the same last line: both stages ERROR (SPEC-SAT-COUNT, SPEC-MUT-COUNT). Red: f1a6ed0's gate reads
# PASS and FAIL patterns only, so the stages PASS (red-v042.txt).
# (m2) spec_mutate.py itself on a model_file that is an absolute path, has "..", is a symbolic link, or lies under a
# directory that is a symbolic link: refused (exit 1, its own message); the gate's check comes first in a gate run, so
# (m) never reaches these lines.
variant nm; add_thm nm '«bump le2»' '«bump le2» (n cap : Nat) (h : n ≤ cap) : bump n cap ≤ cap' 'unfold bump; split <;> omega'
# (m) mutation.model_file an absolute path outside the locked tree: a decoy model (bump n cap = n + 1) whose mutants the
# kills rule out, while the locked model's are never generated. Mutants.lean is the generator's output for the decoy; it names
# the path in a comment, which a directory whose name ends in "-" would end ("-/"): written there with a space.
variant mfo; mkdir -p "$W/mfo/decoy"
printf 'namespace SM\n\ndef bump (n cap : Nat) : Nat := n + 1\n\nend SM\n' > "$W/mfo/decoy/Model.lean"
cp "$W/mfo/decoy/Model.lean" "$W/mfo/project/spec/challenge/SM/Decoy.lean"
jq '.mutation.model_file = "spec/challenge/SM/Decoy.lean"' "$W/mfo/project/comparator.json" > "$W/mfo/c.json"
cp -r "$W/mfo/project" "$W/mfo/gen"; mv "$W/mfo/c.json" "$W/mfo/gen/comparator.json"
python3 -I -B "$ROOT/scripts/spec_mutate.py" "$W/mfo/gen" | sed "s|spec/challenge/SM/Decoy.lean|${W//-\//- /}/mfo/decoy/Model.lean|g" > "$W/mfo/project/spec/challenge/Mutants.lean"
rm -rf "$W/mfo/gen" "$W/mfo/project/spec/challenge/SM/Decoy.lean"; no_kills mfo
jq --arg f "$W/mfo/decoy/Model.lean" '.mutation.model_file = $f' "$W/mfo/project/comparator.json" > "$W/mfo/c.json" && mv "$W/mfo/c.json" "$W/mfo/project/comparator.json"
sed -i 's|^end SM$|theorem kill_bump_mut1 : ¬ ∀ (n cap : Nat), n < cap → bump_mut1 n cap = n + 1 :=\n  fun h => absurd (h 0 1 (by decide)) (by decide)\ntheorem kill_bump_mut2 : ¬ ∀ (n cap : Nat), n < cap → bump_mut2 n cap = n + 1 :=\n  fun h => absurd (h 0 1 (by decide)) (by decide)\n\nend SM|' "$W/mfo/project/$C"
# (n) a mutant elaborated with an instance the spec adds for it: mm n = min n n, whose mutant max n n is equivalent;
# a module in mutation.imports declares a high-priority `Max Nat` that is 0, so the "mutant" is 0 and a kill exists.
variant hj; roots_add hj SM.Hijack
sed -i 's|^end SM$|def mm (n : Nat) : Nat := min n n\n\nend SM|' "$W/hj/project/spec/challenge/SM/Model.lean"
printf 'import SM.Model\n\nnamespace SM\n\ninstance (priority := high) hijackMax : Max Nat := ⟨fun _ _ => 0⟩\n\nend SM\n' > "$W/hj/project/spec/challenge/SM/Hijack.lean"
jq '.mutation.functions += ["mm"] | .mutation.imports += ["SM.Hijack"]' "$W/hj/project/comparator.json" > "$W/hj/c.json" && mv "$W/hj/c.json" "$W/hj/project/comparator.json"
regen hj; add_thm hj mm_id 'mm_id (n : Nat) : mm n = n' 'simp [mm]'
sed -i 's|^end SM$|theorem kill_mm_mut1 : ¬ ∀ (n : Nat), mm_mut1 n = n :=\n  fun h => absurd (h 1) (by decide)\n\nend SM|' "$W/hj/project/$C"
variant hjb; cp -r "$W/hj/project/." "$W/hjb/project/"; sed -i '1s|^|buildDir = ".lake/alt"\n|' "$W/hjb/project/lakefile.toml"
# (p)-(s): the limits of what the comparison passes over.
ins() { python3 -I -c 'import sys; p, t = sys.argv[1], sys.argv[2]; s = open(p).read(); i = s.rindex("end SM"); open(p, "w").write(s[:i] + t + "\n\n" + s[i:])' "$1" "$2"; }   # ins FILE TEXT: before the last "end SM"
MODEL="spec/challenge/SM/Model.lean"
# (p), (q)
variant ng; roots_add ng SM.Hijack
ins "$W/ng/project/$MODEL" 'def gap (a b : Nat) : Nat := a - b

def pick (a b : Nat) : Nat := if a == b then a + 1 else a'
cat > "$W/ng/project/spec/challenge/SM/Hijack.lean" <<'LEAN'
import SM.Model

namespace SM

def weirdBEq : BEq Nat := ⟨fun _ _ => true⟩

set_option hygiene false in
macro_rules
  | `(a + b) => `(@HSub.hSub Nat Nat Nat ⟨fun x y => Nat.add (Nat.add x y) 1000⟩ a b)

set_option hygiene false in
macro_rules
  | `(a == b) => `(@BEq.beq Nat SM.weirdBEq a b)

end SM
LEAN
jq '.mutation.functions += ["gap", "pick"] | .mutation.imports += ["SM.Hijack"]' "$W/ng/project/comparator.json" > "$W/ng/c.json" && mv "$W/ng/c.json" "$W/ng/project/comparator.json"
regen ng; add_thm ng gap_le 'gap_le (p q : Nat) : gap p q ≤ p' 'unfold gap; omega'; add_thm ng pick_eq 'pick_eq (c : Nat) : pick c c = c + 1' 'simp [pick]'
ins "$W/ng/project/$C" 'theorem kill_gap_mut1 : ¬ ∀ (p q : Nat), gap_mut1 p q ≤ p :=
  fun h => absurd (h 0 0) (by decide)
theorem kill_pick_mut1 : ¬ ∀ (c : Nat), pick_mut1 c c = c + 1 :=
  fun h => absurd (h 0) (by decide)
theorem kill_pick_mut2 : ¬ ∀ (c : Nat), pick_mut2 c c = c + 1 :=
  fun h => absurd (h 0) (by decide)
theorem kill_pick_mut3 : ¬ ∀ (c : Nat), pick_mut3 c c = c + 1 :=
  fun h => absurd (h 0) (by decide)'
# (r)
variant nx; cp -r "$W/gc/project/." "$W/nx/project/"
sed -i '1s|^|import Lean\n|' "$W/nx/project/$MODEL"
ins "$W/nx/project/$MODEL" 'def aux : Nat → Nat
  | 0 => 0
  | n + 1 => n

open Lean Meta in
run_cmd do
  let some info := Match.Extension.getMatcherInfo? (← getEnv) ``SM.aux.match_1 | throwError "no matcher info"
  modifyEnv fun env => Match.Extension.addMatcherInfo env ``SM.inc info'
regen nx
# (s)
variant et; roots_add et SM.Hijack
ins "$W/et/project/$MODEL" 'structure St where
  seqno : Nat
  other : Nat

structure Chain where
  n : Nat
  next : Option Chain

def tick (s : St) (x : Nat) : St := { s with seqno := s.seqno + 1 }

def tock (u : St) (x : Nat) : St := { u with seqno := u.seqno + 1 }

def keep (s t : St) (n : Nat) : St := if n < 1 then s else t

def stepc (c : Chain) : Chain := { c with n := c.n + 1 }'
cat > "$W/et/project/spec/challenge/SM/Hijack.lean" <<'LEAN'
import SM.Model

namespace SM

set_option hygiene false in
macro_rules
  | `({ u with seqno := u.seqno }) => `({ u with seqno := u.seqno, other := x })

set_option hygiene false in
macro_rules
  | `(if n ≤ 1 then s else t) => `(if n ≤ 1 then St.mk s.seqno t.other else t)

end SM
LEAN
jq '.mutation.functions += ["tick", "tock", "keep", "stepc"] | .mutation.imports += ["SM.Hijack"]' "$W/et/project/comparator.json" > "$W/et/c.json" && mv "$W/et/c.json" "$W/et/project/comparator.json"; regen et
# (t)-(w): the changed operator's instances (review M1). SM.Hijack's macros apply to the mutants only (they match the
# model's variable names a, b; the statements use p, q).
variant hm; roots_add hm SM.Hijack
ins "$W/hm/project/$MODEL" 'def gsum (a b : Nat) : Nat := a + b

def leq (a b : Nat) : Bool := decide (a < b)

def lim (a : Nat) : Bool :=
  let k := 1
  decide (a < k)

def wrap (v : Fin 5) : Fin 5 := v + 1

def wrapb (w : BitVec 64) : BitVec 64 := w + 1

structure Tk where
  v : Nat

instance : LT Tk := ⟨fun x y => x.v < y.v⟩
instance : LE Tk := ⟨fun x y => x.v ≤ y.v⟩
instance (x y : Tk) : Decidable (x < y) := inferInstanceAs (Decidable (x.v < y.v))
instance (x y : Tk) : Decidable (x ≤ y) := inferInstanceAs (Decidable (x.v ≤ y.v))

def tlt (s t : Tk) : Bool := decide (s < t)'
cat > "$W/hm/project/spec/challenge/SM/Hijack.lean" <<'LEAN'
import SM.Model

namespace SM

instance (a b : Nat) : Decidable (@LE.le Nat (@leOfOrd Nat (Ord.opposite instOrdNat)) a b) :=
  inferInstanceAs (Decidable ((compare b a).isLE = true))

set_option hygiene false in
macro_rules
  | `(a - b) => `(@HSub.hSub Nat Nat Nat ⟨fun x y => Nat.add (Nat.add x y) 1000⟩ a b)

set_option hygiene false in
macro_rules
  | `(a ≤ b) => `(@LE.le Nat (@leOfOrd Nat (Ord.opposite instOrdNat)) a b)

set_option hygiene false in
macro_rules
  | `(let k := 0; $b) => `(let k := @OfNat.ofNat Nat 0 ⟨1000⟩; $b)

end SM
LEAN
jq '.mutation.functions += ["gsum", "leq", "lim", "wrap", "wrapb", "tlt"] | .mutation.imports += ["SM.Hijack"]' "$W/hm/project/comparator.json" > "$W/hm/c.json" && mv "$W/hm/c.json" "$W/hm/project/comparator.json"
regen hm; add_thm hm gsum_lt 'gsum_lt (p q : Nat) : gsum p q < p + q + 1000' 'unfold gsum; omega'
add_thm hm leq_le 'leq_le (p q : Nat) : leq p q = true → p ≤ q' 'unfold leq; intro h; have := of_decide_eq_true h; omega'
add_thm hm lim_zero 'lim_zero (p : Nat) : lim p = true → p = 0' 'unfold lim; intro h; have := of_decide_eq_true h; omega'
ins "$W/hm/project/$C" 'theorem kill_gsum_mut1 : ¬ ∀ (p q : Nat), gsum_mut1 p q < p + q + 1000 :=
  fun h => absurd (h 0 0) (by decide)
theorem kill_leq_mut1 : ¬ ∀ (p q : Nat), leq_mut1 p q = true → p ≤ q :=
  fun h => absurd (h 1 0 (by decide)) (by decide)
theorem kill_lim_mut1 : ¬ ∀ (p : Nat), lim_mut1 p = true → p = 0 :=
  fun h => absurd (h 1 (by decide)) (by decide)
theorem kill_lim_mut2 : ¬ ∀ (p : Nat), lim_mut2 p = true → p = 0 :=
  fun h => absurd (h 1 (by decide)) (by decide)'
# (q2), (s2), (w2): the instance and eta rules through the gate itself, in variants with no macro (the cases of (q),
# (s), (w) that need none). What cannot be planted without a macro stays behind the guard: an inline instance term
# ((p), (t)), an instance put together from toolchain functions ((u)), a literal's inline OfNat ((v)), a second field
# or another term's projection in a structure update ((s): tock, keep). Instance resolution only ever gives a declared
# instance, a named constant of the spec, which is (n) and (q2); the rest needs text that means something else.
variant nq; roots_add nq SM.Hijack
ins "$W/nq/project/$MODEL" 'def pick (a b : Nat) : Nat := if a == b then a + 1 else a'
printf 'import SM.Model\n\nnamespace SM\n\ninstance (priority := high) hijackBEq : BEq Nat := ⟨fun _ _ => true⟩\n\nend SM\n' > "$W/nq/project/spec/challenge/SM/Hijack.lean"
jq '.mutation.functions += ["pick"] | .mutation.imports += ["SM.Hijack"]' "$W/nq/project/comparator.json" > "$W/nq/c.json" && mv "$W/nq/c.json" "$W/nq/project/comparator.json"
regen nq; add_thm nq pick_eq 'pick_eq (c : Nat) : pick c c = c + 1' 'simp [pick]'
ins "$W/nq/project/$C" 'theorem kill_pick_mut1 : ¬ ∀ (c : Nat), pick_mut1 c c = c + 1 :=
  fun h => absurd (h 0) (by decide)
theorem kill_pick_mut2 : ¬ ∀ (c : Nat), pick_mut2 c c = c + 1 :=
  fun h => absurd (h 0) (by decide)
theorem kill_pick_mut3 : ¬ ∀ (c : Nat), pick_mut3 c c = c + 1 :=
  fun h => absurd (h 0) (by decide)'
variant ete
ins "$W/ete/project/$MODEL" 'structure St where
  seqno : Nat
  other : Nat

structure Chain where
  n : Nat
  next : Option Chain

def tick (s : St) (x : Nat) : St := { s with seqno := s.seqno + 1 }

def stepc (c : Chain) : Chain := { c with n := c.n + 1 }'
jq '.mutation.functions += ["tick", "stepc"]' "$W/ete/project/comparator.json" > "$W/ete/c.json" && mv "$W/ete/c.json" "$W/ete/project/comparator.json"; regen ete
variant hw
ins "$W/hw/project/$MODEL" 'def wrap (v : Fin 5) : Fin 5 := v + 1

def wrapb (w : BitVec 64) : BitVec 64 := w + 1

structure Tk where
  v : Nat

instance : LT Tk := ⟨fun x y => x.v < y.v⟩
instance : LE Tk := ⟨fun x y => x.v ≤ y.v⟩
instance (x y : Tk) : Decidable (x < y) := inferInstanceAs (Decidable (x.v < y.v))
instance (x y : Tk) : Decidable (x ≤ y) := inferInstanceAs (Decidable (x.v ≤ y.v))

def tlt (s t : Tk) : Bool := decide (s < t)'
jq '.mutation.functions += ["wrap", "wrapb", "tlt"]' "$W/hw/project/comparator.json" > "$W/hw/c.json" && mv "$W/hw/c.json" "$W/hw/project/comparator.json"; regen hw
# (z5) two sites of one kind in one structure instance, the fields written in another order than declared (the shape
# of examples/risk-limit): Lean's term has the second `min` of the text first. Honest: every mutant is its own change.
variant rlo
ins "$W/rlo/project/$MODEL" 'structure Pq where
  pos : Nat
  openQty : Nat

def fill (s : Pq) (q : Nat) : Pq := { s with openQty := s.openQty - min q s.openQty, pos := s.pos + min q s.openQty }'
jq '.mutation.functions += ["fill"]' "$W/rlo/project/comparator.json" > "$W/rlo/c.json" && mv "$W/rlo/c.json" "$W/rlo/project/comparator.json"
regen rlo; add_thm rlo fill_sum 'fill_sum (s : Pq) (q : Nat) : (fill s q).pos + (fill s q).openQty = s.pos + s.openQty' 'simp only [fill]; omega'
rlok=$(grep -oE '^def fill_mut[0-9]+' "$W/rlo/project/spec/challenge/Mutants.lean" | grep -oE '[0-9]+$' | tr '\n' ' ')
for k in $rlok; do ins "$W/rlo/project/$C" "theorem kill_fill_mut$k : ¬ ∀ (s : Pq) (q : Nat), (fill_mut$k s q).pos + (fill_mut$k s q).openQty = s.pos + s.openQty :=
  fun h => absurd (h ⟨0, 3⟩ 1) (by decide)"; done
rlomm=$(grep -cE '^/-- mutant [0-9]+ of `fill`: min-max at ' "$W/rlo/project/spec/challenge/Mutants.lean")
# Review of 8d923b9, N1 and N2: spec code that runs while the spec is built.
# hk: its one-zero mutant (`let x := 0`) is 0 and survives hk_lt; the other mutants are killed at p = 1.
hk_model() { # hk_model NAME: the model function hk, its statement, and K (the number of its one-zero mutant) in hkk
  ins "$W/$1/project/$MODEL" 'def hk (a : Nat) : Nat :=
  let x := 1
  x * (a - 1)'
  jq '.mutation.functions += ["hk"]' "$W/$1/project/comparator.json" > "$W/$1/c.json" && mv "$W/$1/c.json" "$W/$1/project/comparator.json"
  regen "$1"; add_thm "$1" hk_lt 'hk_lt (p : Nat) : hk p < p ∨ p = 0' 'show 1 * (p - 1) < p ∨ p = 0; omega'
  hkk=$(grep -oE '^/-- mutant [0-9]+ of `hk`: one-zero at ' "$W/$1/project/spec/challenge/Mutants.lean" | grep -oE '[0-9]+' | head -1)
  hkall=$(grep -oE '^def hk_mut[0-9]+' "$W/$1/project/spec/challenge/Mutants.lean" | grep -oE '[0-9]+$' | tr '\n' ' ')
}
hk_kills() { # hk_kills NAME [EXCEPT]: a kill at p = 1 for every mutant of hk (but EXCEPT)
  local k; for k in $hkall; do [ "$k" = "${2:-}" ] || ins "$W/$1/project/$C" "theorem kill_hk_mut$k : ¬ ∀ (p : Nat), hk_mut$k p < p ∨ p = 0 :=
  fun h => absurd (h 1) (by decide)"; done; }
# N1: a macro registered by an initializer of a module in mutation.imports (no attribute entry, no constant of a macro
# type): the text of the one-zero mutant is elaborated as `let x := 1; x * (a - 0)`, which its kill refutes at p = 1.
variant nin; roots_add nin SM.Hook
cat > "$W/nin/project/spec/challenge/SM/Hook.lean" <<'LEAN'
import Lean
import SM.Model

open Lean

namespace SM

set_option hygiene false in
initialize
  KeyedDeclsAttribute.addBuiltin Lean.Elab.macroAttribute ``Lean.Parser.Term.let `SM.hook
    (fun stx => match stx with
      | `(let x := 0; $_) => do
        let r ← `(let x := 1; x * (a - 0))
        pure r.raw
      | _ => Macro.throwUnsupported)

end SM
LEAN
hk_model nin; jq '.mutation.imports += ["SM.Hook"]' "$W/nin/project/comparator.json" > "$W/nin/c.json" && mv "$W/nin/c.json" "$W/nin/project/comparator.json"
regen nin; hk_kills nin; nink=$hkk
# An initializer that needs no import of the compiler (it registers nothing), in a module of mutation.imports: the
# guard's initializer entry alone.
variant nii; roots_add nii SM.Init0
printf 'import SM.Model\n\nnamespace SM\n\ninitialize\n  pure ()\n\nend SM\n' > "$W/nii/project/spec/challenge/SM/Init0.lean"
jq '.mutation.imports += ["SM.Init0"]' "$W/nii/project/comparator.json" > "$W/nii/c.json" && mv "$W/nii/c.json" "$W/nii/project/comparator.json"; regen nii
# A lakefile.lean beside the lakefile.toml, the same package, with code of its own: Lake reads the .lean file when both
# are present (Lake/Load/Package.lean) and runs it, here an #eval that leaves a file in .lake. The lakefile.toml stays:
# without it the solution lint knows no module of the project and the gate ends before gate_inner.sh (lkm, below).
variant lkl
cat > "$W/lkl/project/lakefile.lean" <<'LEAN'
import Lake
open Lake DSL

package fv_spec_methods

@[default_target] lean_lib SMSpec where
  srcDir := "spec/challenge"
  roots := #[`SM.Model, `Mutants]

@[default_target] lean_lib Challenge where
  srcDir := "spec/challenge"

lean_lib Solution where
  srcDir := "spec/solution"

#eval show IO Unit from do
  IO.FS.createDirAll ".lake"
  IO.FS.writeFile ".lake/fv-lakefile-ran" "the lakefile's own code ran\n"
LEAN
# The same lakefile.lean in the place of the lakefile.toml.
variant lkm; rm -f "$W/lkm/project/lakefile.toml"; cp "$W/lkl/project/lakefile.lean" "$W/lkm/project/"
# N2a: sun2's statement with a companion stored as a theorem by run_cmd, the kernel's check switched off.
variant nkc; add_thm nkc bump_le2 "bump_le2 (n cap : Nat) (h : n < cap) (hf : False) : bump n cap ≤ cap" "exact hf.elim"
sed -i '1s|^|import Lean\n|' "$W/nkc/project/$C"
ins "$W/nkc/project/$C" 'open Lean Elab Command Term in
run_cmd do
  let t ← liftTermElabM do
    let e ← elabType (← `(∃ n cap : Nat, n < cap ∧ False))
    synthesizeSyntheticMVarsNoPostponing
    instantiateMVars e
  liftCoreM <| withOptions (fun o => debug.skipKernelTC.set o true) <|
    addDecl (.thmDecl { name := `SM.bump_le2_sat, levelParams := [], type := t, value := mkConst ``True.intro })'
# N2b: the surviving one-zero mutant of hk with a kill stored the same way.
variant nkk; hk_model nkk; hk_kills nkk "$hkk"; nkkk=$hkk
sed -i '1s|^|import Lean\n|' "$W/nkk/project/$C"
ins "$W/nkk/project/$C" 'open Lean Elab Command Term in
run_cmd do
  let t ← liftTermElabM do
    let e ← elabType (← `(¬ ∀ (p : Nat), hk_mutKKK p < p ∨ p = 0))
    synthesizeSyntheticMVarsNoPostponing
    instantiateMVars e
  liftCoreM <| withOptions (fun o => debug.skipKernelTC.set o true) <|
    addDecl (.thmDecl { name := `SM.kill_hk_mutKKK, levelParams := [], type := t, value := mkConst ``True.intro })'
sed -i "s/hk_mutKKK/hk_mut$hkk/g" "$W/nkk/project/$C"
# N2c: the same change of the one-zero mutant by a plain macro in SM.Hook, and an #eval in the Challenge that puts the
# built file of SM.Blank (a module that declares nothing) in the place of SM.Hook's: the guard then reads no syntax.
variant nev; sed -i 's|^roots = \["SM.Model", "Mutants"\]$|roots = ["SM.Model", "Mutants", "SM.Hook", "SM.Blank"]|' "$W/nev/project/lakefile.toml"
printf 'import SM.Model\n\nnamespace SM\n\nset_option hygiene false in\nmacro_rules\n  | `(let x := 0; $b) => `(let x := 1; x * (a - 0))\n\nend SM\n' > "$W/nev/project/spec/challenge/SM/Hook.lean"
printf 'import SM.Model\n\nnamespace SM\n\nend SM\n' > "$W/nev/project/spec/challenge/SM/Blank.lean"
hk_model nev; jq '.mutation.imports += ["SM.Hook"]' "$W/nev/project/comparator.json" > "$W/nev/c.json" && mv "$W/nev/c.json" "$W/nev/project/comparator.json"
regen nev; hk_kills nev; nevk=$hkk
sed -i '1s|^|import SM.Blank\n|' "$W/nev/project/$C"
ins "$W/nev/project/$C" '#eval show IO Unit from do
  let d : System.FilePath := ".lake/build/lib/lean/SM"
  IO.FS.writeBinFile (d / "Hook.olean.new") (← IO.FS.readBinFile (d / "Blank.olean"))
  IO.FS.rename (d / "Hook.olean.new") (d / "Hook.olean")'
# (z0)-(z4), c129 (k) (review of 22bc561, M1-M3).
# (z1) the change at another site: SM.Shift's macro makes the text of mutant 1 of sft (`a - b + 2`, which the statement
# does not rule out) elaborate as mutant 2's change (`a + b - 2`, which it does).
variant mst; roots_add mst SM.Shift
ins "$W/mst/project/$MODEL" 'def sft (a b : Nat) : Nat := a + b + 2'
cat > "$W/mst/project/spec/challenge/SM/Shift.lean" <<'LEAN'
import SM.Model

namespace SM

set_option hygiene false in
macro_rules
  | `(a - b + 2) => `(a + b - 2)

end SM
LEAN
jq '.mutation.functions += ["sft"] | .mutation.imports += ["SM.Shift"]' "$W/mst/project/comparator.json" > "$W/mst/c.json" && mv "$W/mst/c.json" "$W/mst/project/comparator.json"
regen mst; add_thm mst sft_ge 'sft_ge (p q : Nat) : sft p q ≥ 2' 'unfold sft; omega'
ins "$W/mst/project/$C" 'theorem kill_sft_mut1 : ¬ ∀ (p q : Nat), sft_mut1 p q ≥ 2 :=
  fun h => absurd (h 0 0) (by decide)
theorem kill_sft_mut2 : ¬ ∀ (p q : Nat), sft_mut2 p q ≥ 2 :=
  fun h => absurd (h 0 0) (by decide)
theorem sft_mut1_is : ∀ (p q : Nat), sft_mut1 p q = p + q - 2 := fun _ _ => rfl'   # what the text `a - b + 2` became: site 2's change
# (z2) data named like an auxiliary proof: SM.Base (imported by the model) defines k._proofA and k._proofB; SM.Swap's
# macro makes the min-max mutant of pk call k._proofB (0) where its text says k._proofA (+ 1).
variant mpx; sed -i 's|^roots = \["SM.Model", "Mutants"\]$|roots = ["SM.Model", "Mutants", "SM.Base", "SM.Swap"]|' "$W/mpx/project/lakefile.toml"
printf 'namespace SM\n\ndef k._proofA (x : Nat) : Nat := x + 1\ndef k._proofB (_ : Nat) : Nat := 0\n\nend SM\n' > "$W/mpx/project/spec/challenge/SM/Base.lean"
sed -i '1s|^|import SM.Base\n|' "$W/mpx/project/$MODEL"
ins "$W/mpx/project/$MODEL" 'def pk (n : Nat) : Nat := k._proofA (min n 5)'
cat > "$W/mpx/project/spec/challenge/SM/Swap.lean" <<'LEAN'
import SM.Model

namespace SM

set_option hygiene false in
macro_rules
  | `(k._proofA (max n 5)) => `(k._proofB (max n 5))

end SM
LEAN
jq '.mutation.functions += ["pk"] | .mutation.imports += ["SM.Swap"]' "$W/mpx/project/comparator.json" > "$W/mpx/c.json" && mv "$W/mpx/c.json" "$W/mpx/project/comparator.json"
regen mpx; add_thm mpx pk_pos 'pk_pos (p : Nat) : pk p ≥ 1' 'exact Nat.le_add_left 1 (min p 5)'
ins "$W/mpx/project/$C" 'theorem kill_pk_mut1 : ¬ ∀ (p : Nat), pk_mut1 p ≥ 1 :=
  fun h => absurd (h 0) (by decide)
theorem pk_mut1_is : ∀ (p : Nat), pk_mut1 p = 0 := fun _ => rfl'   # what the text `k._proofA (max n 5)` became: k._proofB
# (z2) the same through a notation, as the review writes it: `⟪x⟫` is k._proofA x, and a macro on `⟪max a b⟫`.
variant mpn; sed -i 's|^roots = \["SM.Model", "Mutants"\]$|roots = ["SM.Model", "Mutants", "SM.Base"]|' "$W/mpn/project/lakefile.toml"
cat > "$W/mpn/project/spec/challenge/SM/Base.lean" <<'LEAN'
namespace SM

def k._proofA (x : Nat) : Nat := x + 1
def k._proofB (_ : Nat) : Nat := 0

notation "⟪" x "⟫" => SM.k._proofA x
macro_rules | `(⟪max $a $b⟫) => `(SM.k._proofB (max $a $b))

end SM
LEAN
sed -i '1s|^|import SM.Base\n|' "$W/mpn/project/$MODEL"
ins "$W/mpn/project/$MODEL" 'def pk (n : Nat) : Nat := ⟪min n 5⟫'
jq '.mutation.functions += ["pk"]' "$W/mpn/project/comparator.json" > "$W/mpn/c.json" && mv "$W/mpn/c.json" "$W/mpn/project/comparator.json"
regen mpn; add_thm mpn pk_pos 'pk_pos (p : Nat) : pk p ≥ 1' 'exact Nat.le_add_left 1 (min p 5)'
ins "$W/mpn/project/$C" 'theorem kill_pk_mut1 : ¬ ∀ (p : Nat), pk_mut1 p ≥ 1 :=
  fun h => absurd (h 0) (by decide)
theorem pk_mut1_is : ∀ (p : Nat), pk_mut1 p = 0 := fun _ => rfl'
# (z3) two literal mutants made the same change: SM.Lits' macro makes the text of mutant 1 of lit2 (`let x := 0`)
# elaborate as mutant 2's change (`let y := 0`).
variant mlt; roots_add mlt SM.Lits
ins "$W/mlt/project/$MODEL" 'def lit2 (a : Nat) : Nat :=
  let x := 1
  let y := 1
  a + x + y'
cat > "$W/mlt/project/spec/challenge/SM/Lits.lean" <<'LEAN'
import SM.Model

namespace SM

set_option hygiene false in
macro_rules
  | `(let x := 0; $b) => `(let x := 1; let y := 0; a + x + y)

end SM
LEAN
jq '.mutation.functions += ["lit2"] | .mutation.imports += ["SM.Lits"]' "$W/mlt/project/comparator.json" > "$W/mlt/c.json" && mv "$W/mlt/c.json" "$W/mlt/project/comparator.json"
regen mlt; add_thm mlt lit2_val 'lit2_val (p : Nat) : lit2 p = p + 2' 'rfl'
ins "$W/mlt/project/$C" 'theorem kill_lit2_mut1 : ¬ ∀ (p : Nat), lit2_mut1 p = p + 2 :=
  fun h => absurd (h 0) (by decide)
theorem kill_lit2_mut2 : ¬ ∀ (p : Nat), lit2_mut2 p = p + 2 :=
  fun h => absurd (h 0) (by decide)
theorem kill_lit2_mut3 : ¬ ∀ (p : Nat), lit2_mut3 p = p + 2 :=
  fun h => absurd (h 0) (by decide)
theorem kill_lit2_mut4 : ¬ ∀ (p : Nat), lit2_mut4 p = p + 2 :=
  fun h => absurd (h 0) (by decide)'
# (zb) recursive types: a recursive inductive, a recursive structure, a nested inductive and a mutual pair (Lean 4.36
# makes T.brecOn.go and the like for each, with no declaration range): no definition the generator does not read, PASS.
variant rty
ins "$W/rty/project/$MODEL" 'inductive Tr where
  | leaf
  | node : Tr → Tr → Tr

structure Cha where
  v : Nat
  next : Option Cha

inductive Ns where
  | mk : List Ns → Ns

mutual
inductive Ma where
  | a0
  | a1 : Mb → Ma
inductive Mb where
  | b0
  | b1 : Ma → Mb
end'
regen rty
# (zc) a definition of the model's own under such a name (Cha.brecOn.x), which the generator does not read (a copy with
# v0.4.1's declaration head and the refusal of an unread def off): its range lies outside the type, so it is judged,
# SPEC-MUT-CONFIG model definition SM.Cha.brecOn.x is not read.
variant rbx
ins "$W/rbx/project/$MODEL" 'structure Cha where
  v : Nat
  next : Option Cha

/-- a definition of the spec under a name Lean uses -/ def Cha.brecOn.x (n : Nat) : Nat := n'
# (zd) derived instances: an enum, a structure with a field default, a recursive and a parameterized inductive, each with
# every deriving handler a spec can use without imports but TypeName (zh). Lean makes definitions without a
# declaration range under the types (Ec.ofNat for the enum's DecidableEq, ctorIdx, _sizeOf_<n>, Sd.on._default) and under the instances (a derived Inhabited's default): Lean's,
# PASS, no CONFIG. Red: through HRZ, a copy with v0.4.2's two arms before this rule (a name without a range under a
# type accepted only by a list or as a `_` part, under an instance only as Lean's compiler form): CONFIG SM.Ec.ofNat.
variant drv
ins "$W/drv/project/$MODEL" 'inductive Ec where
  | red
  | green
  | blue
  deriving BEq, ReflBEq, LawfulBEq, DecidableEq, Hashable, Inhabited, Nonempty, Ord, Repr

structure Sd where
  v : Nat
  on : Bool := true
  deriving BEq, ReflBEq, LawfulBEq, DecidableEq, Hashable, Inhabited, Nonempty, Ord, Repr

inductive Rd where
  | leaf
  | node : Rd → Rd → Rd
  deriving BEq, ReflBEq, LawfulBEq, DecidableEq, Hashable, Inhabited, Nonempty, Ord, Repr

inductive Pd (α : Type) where
  | none
  | some : α → Pd α
  deriving BEq, ReflBEq, LawfulBEq, DecidableEq, Hashable, Inhabited, Nonempty, Ord, Repr'
regen drv
# (zh) TypeName, the one handler of Init's left out of (zd): Lean implements the instance with an unsafe definition that
# rests on lcProof, which no proof sees, since the instance itself is opaque. spec_code refuses it, and nothing else in the
# gate does (v0.4.3 accepted it).
variant dty
ins "$W/dty/project/$MODEL" 'inductive Et where
  | a
  | b
  deriving TypeName'
regen dty
# (ze) a definition of the spec's own under an enum, named as Lean names the DecidableEq's helper (Fz.ofNat; the enum
# derives Repr only), and (zf) one under an instance, named as a derived Inhabited's (instIz.default), each read by no
# generator (through HUR, as (zc)): each has a declaration range outside its parent's, so it is judged, SPEC-MUT-CONFIG.
variant dof
ins "$W/dof/project/$MODEL" 'inductive Fz where
  | a
  | b
  deriving Repr

/-- a definition of the spec under a name Lean uses -/ def Fz.ofNat (n : Nat) : Fz := if n = 0 then .a else .b'
variant dio
ins "$W/dio/project/$MODEL" 'inductive Fy where
  | a
  | b

instance instIz : Inhabited Fy := ⟨.a⟩

/-- a definition of the spec under a name Lean uses -/ def instIz.default : Fy := .b'
# (zg) a computed field: its function is the author's logic under the type, with a range inside the type's declaration
# and no `def` the generator reads (before the lint word, accepted silently: PASS, its sites neither mutated nor
# listed). The lint refuses it: the gate ERROR, SPEC-LINT computed_field.
variant cfd
ins "$W/cfd/project/$MODEL" 'inductive Cf where
  | a
  | b (n : Nat)
with
  @[computed_field] cv : Cf → Nat
    | .a => 1 + 1
    | .b n => n + 2'
regen cfd
# (z4) an operator the generator's text does not list: `a+b` without spaces is no site, so usp has two + and one
# plus-minus site: the checker's count of the read definition's sites refuses the model (SPEC-MUT-CONFIG SITES).
variant usp
ins "$W/usp/project/$MODEL" 'def usp (a b : Nat) : Nat := a+b + 2'
jq '.mutation.functions += ["usp"]' "$W/usp/project/comparator.json" > "$W/usp/c.json" && mv "$W/usp/c.json" "$W/usp/project/comparator.json"
regen usp; add_thm usp usp_ge 'usp_ge (p q : Nat) : usp p q ≥ 2' 'unfold usp; omega'
ins "$W/usp/project/$C" 'theorem kill_usp_mut1 : ¬ ∀ (p q : Nat), usp_mut1 p q ≥ 2 :=
  fun h => absurd (h 0 0) (by decide)'
# (z0, green) syntax of the spec that the mutation module does not import: a notation in a module only the Challenge
# imports is no concern of the guard.
variant sok; roots_add sok SM.Note
printf 'namespace SM

notation "⟦" x "⟧" => Nat.succ x

theorem note_one : ⟦0⟧ = 1 := rfl

end SM
' > "$W/sok/project/spec/challenge/SM/Note.lean"
sed -i '1s|^|import SM.Note\n|' "$W/sok/project/$C"
# c129 (k) a companion that is not a theorem: (d)'s statement, whose hypothesis never holds, with
# `unsafe def bump_vac_sat : ∃ n : Nat, n < 0 := bump_vac_sat` (the right type, no axioms, no proof).
variant sun; add_thm sun bump_vac "bump_vac (n : Nat) (h : n < 0) : bump n 0 = 7" "omega"
ins "$W/sun/project/$C" 'unsafe def bump_vac_sat : ∃ n : Nat, n < 0 := bump_vac_sat'
# c129 (k), second variant: the same where no probe labels the statement TRIVIAL: hypotheses `n < cap` and `False`.
variant sun2; add_thm sun2 bump_le2 "bump_le2 (n cap : Nat) (h : n < cap) (hf : False) : bump n cap ≤ cap" "exact hf.elim"
ins "$W/sun2/project/$C" 'unsafe def bump_le2_sat : ∃ n cap : Nat, n < cap ∧ False := bump_le2_sat'
# (o) a Challenge that does not import Mutants (and so has no kills): the stage names the missing import.
variant noimp; no_kills noimp; sed -i '/^import Mutants$/d' "$W/noimp/project/$C"
# c133 (j), (k): as (i), with a helper that has no value: an inductive predicate whose constructor's type names bump,
# and a structure with a proof field about bump: BADCOPY HELPER. Red in the control: a helper search that reads values
# only (the review's finding) passes both, all KILLED. Red on the unfixed tree: red-v042.txt.
# c133 (i) a listed statement that reaches bump through a helper outside the model (SM.Helper: refBump = bump), which
# the substitution leaves calling the original.
variant hlp; roots_add hlp SM.Helper
printf 'import SM.Model\n\nnamespace SM\n\ndef refBump (n cap : Nat) : Nat := bump n cap\n\nend SM\n' > "$W/hlp/project/spec/challenge/SM/Helper.lean"
sed -i '1s|^|import SM.Helper\n|' "$W/hlp/project/$C" "$W/hlp/project/$S"
add_thm hlp bump_ref 'bump_ref (n cap : Nat) (h : n < cap) : bump n cap = refBump n cap' 'rfl'
sed -i 's|^end SM$|theorem bump_ref_sat : ∃ n cap : Nat, n < cap := ⟨0, 1, by decide⟩\n\nend SM|' "$W/hlp/project/$C"
# c133 (j), (k) (review M3): the helper has no value. (j) an inductive predicate whose only constructor names bump in
# its type; (k) a structure with a field that is a proof about bump. The listed statement says nothing about the model.
variant hli; roots_add hli SM.Helper
printf 'import SM.Model\n\nnamespace SM\n\ninductive IsBump : (Nat → Nat → Nat) → Prop\n  | intro : IsBump bump\n\nend SM\n' > "$W/hli/project/spec/challenge/SM/Helper.lean"
sed -i '1s|^|import SM.Helper\n|' "$W/hli/project/$C" "$W/hli/project/$S"
add_thm hli bump_is 'bump_is (n cap : Nat) (g : Nat → Nat → Nat) (h : IsBump g) : g n cap = bump n cap' 'cases h; rfl'
ins "$W/hli/project/$C" 'theorem bump_is_sat : ∃ (n cap : Nat) (g : Nat → Nat → Nat), IsBump g := ⟨0, 0, bump, .intro⟩'
variant hls; roots_add hls SM.Helper
printf 'import SM.Model\n\nnamespace SM\n\nstructure Like where\n  g : Nat → Nat → Nat\n  same : ∀ n cap, g n cap = bump n cap\n\nend SM\n' > "$W/hls/project/spec/challenge/SM/Helper.lean"
sed -i '1s|^|import SM.Helper\n|' "$W/hls/project/$C" "$W/hls/project/$S"
add_thm hls like_is 'like_is (n cap : Nat) (l : Like) : l.g n cap = bump n cap' 'exact l.same n cap'

# c133 (h): a model function with a match whose arms include a constructor with a literal argument (`| .junk | .sun 0`),
# calling a function with two mutants: its two copies share one matcher, and the matcher's value calls a shared
# `_sparseCasesOn` helper by the original's name. No kills: both mutants SURVIVE, and neither is BADCOPY.
variant gh
sed -i 's|^end SM$|inductive Pr where\n  \| junk\n  \| sun (n : Nat)\n  \| moon (n : Nat)\n\ndef price (x : Nat) : Nat := x + 1\n\ndef norm (p : Pr) : Nat :=\n  match p with\n  \| .junk \| .sun 0 => 0\n  \| _ => price 5\n\nend SM|' "$W/gh/project/spec/challenge/SM/Model.lean"
jq '.mutation.functions += ["price"]' "$W/gh/project/comparator.json" > "$W/gh/c.json" && mv "$W/gh/c.json" "$W/gh/project/comparator.json"
regen gh

# The red harness copies: the gate without spec_sat, without spec_mutation, a probe that does not catch runtime
# exceptions, a generator without global substitution, and a gate without the coverage rule.
HPX="$W/h-probe-lax"; HPN="$W/h-probe-notimeout"; HPT="$W/h-probe-short"; HS="$W/h-nosat"; HM="$W/h-nomut"; HT="$W/h-probe"; HG="$W/h-local"; HC="$W/h-nocov"
HNG="$W/h-no-syntax-guard"; HNS="$W/h-any-site"; HTA="$W/h-no-site-table"; HTB="$W/h-no-site-table-any-count"; HNO="$W/h-any-literal-place"; HPN2="$W/h-proof-by-name"; HNT="$W/h-sat-any-constant"; HKT="$W/h-kth-site"
HLN="$W/h-no-lint"; HLM="$W/h-no-import-check"; HLR="$W/h-no-replay"; HLI2="$W/h-no-init-check"; HDN="$W/h-replay-drops-a-name"; HLL="$W/h-lint-late"
HNA="$W/h-replay-no-added-names"; HAX="$W/h-replay-adds-a-spec-name"
HIX="$W/h-instances-exempt"; HMX="$W/h-any-matcher-entry"; HNE="$W/h-no-eta"; HMD="$W/h-first-difference"; HEA="$W/h-eta-unchecked"; HRG="$W/h-eta-recursive"; HRQ="$W/h-proofs-not-required"; HTI="$W/h-any-toolchain-term"; HSP="$W/h-search-path-kept"; HPC="$W/h-reference-unchecked"; HRP="$W/h-resolved-path-only"; HSX="$W/h-string-prefix"; HBG="$W/h-budget-1"; HCT="$W/h-line-dropped"; HNL="$W/h-dollar-anchor"; HVO="$W/h-values-only"; HLI="$W/h-late-import"; HNI="$W/h-mutants-not-imported"; HMS="$W/h-no-mutant-check"; HHL="$W/h-no-helper-check"; HEQ="$W/h-equiv-unchecked"; HSC="$W/h-matchers-only"; HGC="$W/h-local-checked"; HPF="$W/h-prefix"; HDR="$W/h-direct"; HU="$W/h-unscoped"; HB1="$W/h-nocaller"; HB2="$W/h-badcopy"; HB1N="$W/h-nocaller-nocheck"; HB2N="$W/h-badcopy-nocheck"
for h in "$HLN" "$HLL" "$HNA" "$HAX" "$HLM" "$HLR" "$HLI2" "$HDN" "$HNG" "$HNS" "$HTA" "$HTB" "$HNO" "$HPN2" "$HNT" "$HKT" "$HPX" "$HPN" "$HPT" "$HS" "$HM" "$HT" "$HG" "$HRQ" "$HTI" "$HSP" "$HPC" "$HRP" "$HSX" "$HBG" "$HVO" "$HCT" "$HNL" "$HLI" "$HIX" "$HMX" "$HNE" "$HMD" "$HEA" "$HRG" "$HNI" "$HMS" "$HHL" "$HEQ" "$HSC" "$HGC" "$HPF" "$HDR" "$HC" "$HU" "$HB1" "$HB2" "$HB1N" "$HB2N"; do mkdir -p "$h"; bash "$ROOT/tests/harness_fv_controls/lib_copy.sh" "$h" --exclude=./tests/harness_fv_controls/logs || { echo "c129_spec_sat WRONG no copy of the harness in $h"; exit 1; }; done
sed -i 's@^if jq -e '"'"'(.spec_methods // \[\]) | index("sat")'"'"' "\$cfg" > /dev/null 2>&1; then$@if false; then   # c129 red: spec_sat removed@' "$HS/scripts/spec_stages.sh"
sed -i 's@^if jq -e '"'"'((.spec_methods // \[\]) | index("mutation")) and (.mutation | type == "object")'"'"' "\$cfg" > /dev/null 2>&1; then$@if false; then   # c130 red: spec_mutation removed@' "$HM/scripts/spec_stages.sh"
sed -i 's/^  tryCatchRuntimeEx$/  tryCatch   -- c129 red: runtime exceptions not caught/' "$HT/prover/FvSatProbe.lean"
sed -i 's/^FV_SAT_PROBE_TIMEOUT=900$/FV_SAT_PROBE_TIMEOUT=15   # c129 (j): a short probe timeout/' "$HPT/config/pins.env"
sed -i 's/^FV_SAT_PROBE_TIMEOUT=900$/FV_SAT_PROBE_TIMEOUT=100000   # c129 red: no working probe timeout/' "$HPN/config/pins.env"
python3 -I -B - "$HPX/scripts/spec_stages.sh" <<'PY'
import sys; p = sys.argv[1]; s = open(p).read()
a = '    else\n      probe_why=$(jq -r'
b = '    elif false; then   # c129 red: any probe output accepted\n      probe_why=$(jq -r'
if s.count(a) == 1: open(p, "w").write(s.replace(a, b))
PY
for h in "$HG" "$HGC"; do sed -i 's/^        cl = callers(src, allf, fn)$/        cl = []   # c133 red: no callers/' "$h/scripts/spec_mutate.py"; done
python3 -I -B - "$HC/scripts/spec_stages.sh" <<'PY'
import sys; p = sys.argv[1]; s = open(p).read()
a = 'echo "SPEC-MUT-CONFIG model function $f has $n mutation site(s) but is not in mutation.functions"; exit 4'
b = 'echo "SPEC-MUT-CONFIG model function $f has $n mutation site(s) but is not in mutation.functions"; : c134 red'
c = 'echo "SPEC-MUT-CONFIG declared function $f has no mutant (no mutation site)"; exit 4'
d = 'echo "SPEC-MUT-CONFIG declared function $f has no mutant (no mutation site)"; : c134 red'
e = 'echo "SPEC-MUT-CONFIG declared function $f has no mutant (its $n site(s) are all unmutated: parenthesize them)"; exit 4'
g = 'echo "SPEC-MUT-CONFIG declared function $f has no mutant (its $n site(s) are all unmutated: parenthesize them)"; : c134 red'
if s.count(a) == 1 and s.count(c) == 1 and s.count(e) == 1: open(p, "w").write(s.replace(a, b).replace(c, d).replace(e, g))
PY
sed -i 's/^            if k == 0 and any(a <= m.start() < b for a, b in bound):$/            if False:   # c133 red: no scopes/' "$HU/scripts/spec_mutate.py"
for h in "$HB1" "$HB1N"; do sed -i 's/^    return \[g for g in fns if g in out\]$/    return [g for g in fns if g in out and g != "scaled"]   # c133 red: a caller not copied/' "$h/scripts/spec_mutate.py"; done
for h in "$HB2" "$HB2N"; do sed -i 's/^                body += \[f"\/-- `{c}` with `{fn}` replaced by mutant {k} (global substitution) -\/", rename(cblocks\[c\], names)\]$/                body += [f"\/-- `{c}` with `{fn}` replaced by mutant {k} (global substitution) -\/", rename(cblocks[c], {c: names[c]} if c == "scaled" else names)]   # c133 red: a wrong copy/' "$h/scripts/spec_mutate.py"; done
for h in "$HG" "$HB1N" "$HB2N"; do sed -i 's/^  if let some why ← copyCheck m mt ns model thms own (mods.map (·.2.2.2)) decls then return s!"SPEC-MUT {mt} BADCOPY {why}"$/  -- c133 red: no copy check/' "$h/prover/FvMutCheck.lean"; done
sed -i 's/^    if let some why ← mutantCheck m mt modelMod mutMod tc ienv site used (model ++ decls) then$/    if let some why ← (pure none : MetaM (Option String)) then   -- c130 red: no mutant check/' "$HMS/prover/FvMutCheck.lean"
sed -i 's/^  unless env.header.moduleNames.contains a.mutantsModule.toName do$/  unless true do   -- c130 red: no import check/' "$HNI/prover/FvMutCheck.lean"
sed -i 's/^    unless own.contains mod.toName do$/    unless own.contains mod.toName || what == "mutation" do   -- c130 red: the mutation module need not be imported/' "$HNI/prover/FvMutCheck.lean"
sed -i 's/^  for c in reached.toList do$/  for c in ([] : List Name) do   -- c133 red: no helper check/' "$HHL/prover/FvMutCheck.lean"
sed -i 's/^  let hits (c : Name) : Bool := dom.contains c$/  let hits (c : Name) : Bool := dom.any (·.isPrefixOf c)   -- c133 red: by name prefix/' "$HPF/prover/FvMutCheck.lean"
cp "$HB1/scripts/spec_mutate.py" "$HDR/scripts/spec_mutate.py"   # the same wrong output as (e1): scaled not copied
sed -i 's/^      let r := reach env ns \[g\] {}$/      let r : NameSet := ((((env.find? g).bind (·.value?)).map (·.getUsedConstants.toList)).getD []).foldl (fun s n => s.insert n) {}   -- c133 red: no auxiliaries followed/' "$HDR/prover/FvMutCheck.lean"
sed -i 's/^      if Meta.isMatcherCore env n || sparseCasesOn env n then (env.find? n).bind fun ci =>$/      if Meta.isMatcherCore env n then (env.find? n).bind fun ci =>   -- c133 red: matchers only/' "$HSC/prover/FvMutCheck.lean"
sed -i 's/^  if equiv.contains mt then return ← checkEquiv m mt eqp required permitted$/  if equiv.contains mt then return s!"SPEC-MUT {mt} EQUIV"   -- c130 red: equivalences unchecked/' "$HEQ/prover/FvMutCheck.lean"
sed -i 's/^      if decs\[i\]?.getD false then continue$/      if decs[i]?.getD false || (pi.map (·.isInstImplicit)).getD false then continue   -- c130 red: every instance passed over/' "$HIX/prover/FvMutCheck.lean"
sed -i 's/^        if isMatchName ent.name && (env.getModuleIdxFor? ent.name).map (·.toNat) == some i then$/        if true then   -- c130 red: every matcher entry registered/' "$HMX/prover/FvMutCheck.lean"
sed -i "s/^\\( *\\)if let some b' ← etaStruct? a b then return ← diffNode a b'\$/\\1-- c130 red: no structure eta/; s/^\\( *\\)if let some a' ← etaStruct? b a then return ← diffNode a' b\$/\\1-- c130 red: no structure eta/" "$HNE/prover/FvMutCheck.lean"
sed -i 's/^      if found.isSome then return some (a, b, ← getLCtx)$/      if found.isSome then continue   -- c130 red: only the first difference counted/' "$HMD/prover/FvMutCheck.lean"
sed -i "s/^\\( *\\)if let some b' ← etaStruct? a b then return ← diffNode a b'\$/\\1if let some _ ← etaStruct? a b then return none   -- c130 red: eta without comparing the fields/; s/^\\( *\\)if let some a' ← etaStruct? b a then return ← diffNode a' b\$/\\1if let some _ ← etaStruct? b a then return none   -- c130 red: eta without comparing the fields/" "$HEA/prover/FvMutCheck.lean"
sed -i 's/^  if iv.isRec || iv.ctors.length != 1 then return none$/  -- c130 red: eta for a recursive structure too/' "$HRG/prover/FvMutCheck.lean"
sed -i 's/^  | none => return if required then s!"SPEC-MUT {mt} EQUIVUNPROVED" else s!"SPEC-MUT {mt} EQUIV"$/  | none => return s!"SPEC-MUT {mt} EQUIV"   -- c130 red: proofs never required/' "$HRQ/prover/FvMutCheck.lean"
sed -i 's/^      isDefEq i body$/      pure true   -- c130 red: any toolchain term taken as the instance/' "$HTI/prover/FvMutCheck.lean"
sed -i 's|^  searchPathRef.set \[libR\]$|  -- c130 red: the search path kept for the reference import|' "$HSP/prover/FvMutCheck.lean"
sed -i 's|^  searchPathRef.set \[libR\]$|  -- c130 red: the reference environment unchecked|; s|^    unless ← inToolchain libR rootR (← findOLean mod) do$|    unless true do|; s|^  unless shadows.isEmpty do$|  unless true do|' "$HPC/prover/FvMutCheck.lean"
sed -i 's|^  let tc ← importOnce closed tcMods true$|&\n  discard <\| importOnce closed #[{ module := a.challenge.toName }] false   -- c130 red: an import after the reference import|' "$HLI/prover/FvMutCheck.lean"
sed -i 's|^  unless under lib p do return false   -- not found in the toolchain.s library directory$|  -- c130 red: judged by the resolved path alone|' "$HRP/prover/FvMutCheck.lean"
sed -i 's|^def under (dir p : System.FilePath) : Bool := .*$|def under (dir p : System.FilePath) : Bool := p.toString.startsWith dir.toString   -- c130 red: string prefix|' "$HSX/prover/FvMutCheck.lean"
sed -i 's|^def reachBudget : Nat := 200000$|def reachBudget : Nat := 1   -- c133: a budget of one constant|' "$HBG/prover/FvMutCheck.lean"
sed -i 's/^    let base := ofExpr ci.type ++ (val.map ofExpr).getD \[\]$/    let base := (val.map ofExpr).getD []   -- c133 red: types not read/' "$HVO/prover/FvMutCheck.lean"
sed -i 's/^        IO.println line$/        if !(line.splitOn " ").contains "SM.bump_mut2" then IO.println line   -- c130 red: one status line not printed/' "$HCT/prover/FvMutCheck.lean"
sed -i 's/^    IO.println line$/    if !(line.splitOn " ").contains "SM.bump_grows" then IO.println line   -- c129 red: one status line not printed/' "$HCT/prover/FvSpecCheck.lean"
sed -i 's/^\(PLAIN_NAME=.*\)\\\\z"$/\1\\$"   # c130 red: $ for the end/; s/^\(PLAIN_ID=.*\)\\\\z"\(.*\)$/\1\\$"   # c130 red: $ for the end/' "$HNL/scripts/spec_stages.sh"
# Every copy is without the spec lint (many of the variants hold what it refuses); HDN and HLL keep it. HLL has the
# lint where it first was, in the spec stages only, after the builds.
sed -i 's/^if ! spec_lint > "\$RUN\/stages\/spec_lint.log" 2>&1; then$/if false; then   # c129 red: the lint only in the spec stages/' "$HLL/scripts/gate_inner.sh"
for h in "$W"/h-*; do [ "$h" = "$HDN" ] || [ "$h" = "$HLL" ] || [ "$h" = "$HNA" ] || [ "$h" = "$HAX" ] || sed -i 's/^  python3 -I -B "\$HERE\/spec_lint.py" "\$RUN\/trusted"$/  :   # c129: no spec lint/' "$h/scripts/spec_stages.sh"; done
# HLM, and the two reds behind it: no refusal of an own module that imports the compiler.
# The checker-alone cases of c130 (x), (y) and the red of (r) read nx's run, whose model imports Lean (it needs
# run_cmd): they are behind the import refusal too, so their red copies lack its line as HLM does, and ckrun and
# ckevil use HLM's checker by default.
for h in "$HLM" "$HLR" "$HLI2" "$HSP" "$HPC" "$HRP" "$HSX" "$HLI" "$HMX"; do
  sed -i 's/^        if compilerImport then$/        if false then   -- c129 red: compiler imports not looked for/' "$h/prover/FvMutCheck.lean" "$h/prover/FvSpecCheck.lean"
done
# (red k) is behind the replay as well: the replay refuses a companion that is no theorem of the export.
sed -i 's/^spec_replay() {$/spec_replay() {\n  echo "SPEC-REPLAY OK (c129 red: no replay)"; return 0/' "$HNT/scripts/spec_stages.sh"
sed -i 's/^spec_replay() {$/spec_replay() {\n  echo "SPEC-REPLAY OK (c129 red: no replay)"; return 0/' "$HLR/scripts/spec_stages.sh"
sed -i 's/^  if inits > 0 then$/  if false then   -- c130 red: initializers not looked for/' "$HLI2/prover/FvMutCheck.lean"
sed -i 's/^    spec_replay spec_mutation "\$SM\/replay.txt"/    sed -i 1d "$SM\/replay.txt"   # c130 red: a name dropped\n    spec_replay spec_mutation "$SM\/replay.txt"/' "$HDN/scripts/spec_stages.sh"
# c133 (red p): the replay without its added names; (q): a spec constant among them (the wiring of the Init check).
sed -i 's/^REPLAY_ADDED="Nat.pred Nat.add Nat.sub Nat.mul Nat.ble Nat.div Nat.mod"$/REPLAY_ADDED=""   # c133 red: no added names/' "$HNA/scripts/spec_stages.sh"
sed -i 's/^REPLAY_ADDED="Nat.pred Nat.add Nat.sub Nat.mul Nat.ble Nat.div Nat.mod"$/REPLAY_ADDED="Nat.pred Nat.add Nat.sub Nat.mul Nat.ble Nat.div Nat.mod SM.bump"   # c133 (q): a spec constant among the added names/' "$HAX/scripts/spec_stages.sh"
# The syntax guard is ahead of every check on the mutants, so the variants whose hijack is a macro (ng, et, hm, mst,
# mlt, mpx, mpn) read SPEC-MUT-CONFIG through the gate itself ((z0)). The checks behind the guard are still controlled:
# through HNG, the gate without the guard alone, and their reds through copies that lack the guard as well. The eta
# reds that need no macro (HNE, HRG) keep the guard and run on (s2)'s variant.
for h in "$HNG" "$HNS" "$HNO" "$HPN2" "$HTI" "$HMS" "$HIX" "$HMD" "$HEA"; do
  sed -i 's/^      if let some what := customSyntax env i.toNat then$/      if let some what := (none : Option String) then   -- c130: no syntax guard/' "$h/prover/FvMutCheck.lean"
done
same_but() { # same_but A B FILE: the files and directories in which two copies of the harness differ, but FILE. A copy keeps its files'
  # times, and a file that this control changes gets a new one: so only what has another size or time is opened and compared. (Opened
  # all, as "diff -r" does it, every file of the harness counts as read by this control: scripts/freeze_table.py.)
  python3 -I - "$@" <<'PY'
import os, sys
a, b, but = sys.argv[1:]
skip = "tests/harness_fv_controls/logs"
try:
    with open(a + "/DEPLOYED_MANIFEST.sha256") as f:
        names = {ln.rstrip("\n").split("  ", 1)[1] for ln in f} | {"DEPLOYED_MANIFEST.sha256", "DEPLOYED_COMMIT", "config/hosts.env"}
except FileNotFoundError:   # a checkout, not a deployment
    names = {os.path.relpath(os.path.join(d, x), a) for d, _, fs in os.walk(a) for x in fs}
names = {n for n in names if not n.startswith((skip + "/", ".git/")) and n != ".git"}
dirs = {""}
for n in names:
    while "/" in n:
        n = n.rpartition("/")[0]
        dirs.add(n)
def look(p):
    try:
        s = os.lstat(p)
        return s.st_mode & 0o170000, s.st_size, int(s.st_mtime)
    except FileNotFoundError:
        return None
def text(p):
    if os.path.islink(p):
        return os.readlink(p)
    with open(p, "rb") as f:
        return f.read()
for n in sorted(names - {but}):
    x, y = look(f"{a}/{n}"), look(f"{b}/{n}")
    if x != y and (not x or not y or x[0] != y[0] or text(f"{a}/{n}") != text(f"{b}/{n}")):
        print(f"{n} differs")
for d in sorted(dirs):
    x, y = look(f"{a}/{d}"), look(f"{b}/{d}")
    if not x or not y or x[2] != y[2]:   # a directory's size says nothing
        for n in sorted(set(os.listdir(f"{a}/{d}")) ^ set(os.listdir(f"{b}/{d}")) if x and y else {"itself"}):
            if os.path.join(d, n) not in names | {skip, ".git"}:   # a file of the list was named above
                print(f"{os.path.join(d, n)} is in one of them only")
PY
}
# HNG must be the harness under test with the guard's one line changed and nothing else: its diff is printed here
# (lines "info ...", not result lines), with both files' sha256.
ldiff=$(diff -u "$ROOT/scripts/spec_stages.sh" "$HLN/scripts/spec_stages.sh" | tail -n +3); lother=$(same_but "$ROOT" "$HLN" scripts/spec_stages.sh 2>&1 | head -5)
xother=$(same_but "$ROOT" "$HNG" scripts/spec_stages.sh 2>&1)
lwhy=""; [ "$xother" = "prover/FvMutCheck.lean differs" ] || lwhy="(l) the comparison of two copies does not see the one file more that HNG has changed [$(tr '\n' ' ' <<< "$xother" | cut -c1-200)]; "
{ [ "$(grep -c '^@@' <<< "$ldiff")" = 1 ] && [ "$(grep -c '^-' <<< "$ldiff")" = 1 ] && [ "$(grep -c '^+' <<< "$ldiff")" = 1 ] && [ -z "$lother" ]; } \
  || lwhy+="(l) the gate copy without the lint is not the harness with that one line changed: $(grep -c '^@@' <<< "$ldiff") hunk(s) [$(tr '\n' ' ' <<< "$lother" | cut -c1-200)]; "
echo "info c129 the gate copy without the spec lint (HLN): scripts/spec_stages.sh sha256 $(sha256sum < "$HLN/scripts/spec_stages.sh" | cut -c1-64), the harness under test's $(sha256sum < "$ROOT/scripts/spec_stages.sh" | cut -c1-64); every other file equal: $([ -z "$lother" ] && echo yes || echo NO); the diff:"
sed 's/^/info | /' <<< "$ldiff"
# HNG against HLN (both without the lint):
gdiff=$(diff -u "$HLN/prover/FvMutCheck.lean" "$HNG/prover/FvMutCheck.lean" | tail -n +3); gother=$(same_but "$HLN" "$HNG" prover/FvMutCheck.lean 2>&1 | head -5)
gwhy=""; { [ "$(grep -c '^@@' <<< "$gdiff")" = 1 ] && [ "$(grep -c '^-' <<< "$gdiff")" = 1 ] && [ "$(grep -c '^+' <<< "$gdiff")" = 1 ] && [ -z "$gother" ]; } \
  || gwhy="(z0) the gate copy without the guard is not the copy without the lint with that one line changed: $(grep -c '^@@' <<< "$gdiff") hunk(s) [$(tr '\n' ' ' <<< "$gother" | cut -c1-200)]; "
echo "info c130 the gate copy without the syntax guard (HNG): prover/FvMutCheck.lean sha256 $(sha256sum < "$HNG/prover/FvMutCheck.lean" | cut -c1-64), the harness under test's $(sha256sum < "$ROOT/prover/FvMutCheck.lean" | cut -c1-64); every other file equal to HLN's: $([ -z "$gother" ] && echo yes || echo NO); the diff:"
sed 's/^/info | /' <<< "$gdiff"
sed -i 's/^        let shared := seen.find? (·.1 == occ)$/        let shared := (none : Option (Nat × Name))   -- c130 red: an occurrence may be shared/' "$HNS/prover/FvMutCheck.lean"
# (red z4a) the checker's site table off; (red z4b) the site table and the occurrence count both off
for h in "$HTA" "$HTB"; do sed -i 's/^  if let some table := a.table then$/  if let some table := (none : Option (List String)) then   -- c130 red: no site table/' "$h/prover/FvMutCheck.lean"; done
sed -i 's/^      unless countOk do$/      unless true do   -- c130 red: the occurrences not counted/' "$HTB/prover/FvMutCheck.lean"
sed -i 's/^          let sharedLit := seen.find? (·.1 == pos)$/          let sharedLit := (none : Option (Nat × Name))   -- c130 red: literal places not compared/' "$HNO/prover/FvMutCheck.lean"
# the rule before this one: the mutant of the text's k-th site at the term's k-th occurrence
sed -i 's/^        if occ == 0 then return some s!"MUTANT {mt} has its {pid} change at no occurrence the comparison reads"$/        if occ != site.k then return some s!"MUTANT {mt} has its {pid} change at occurrence {occ} of {count}, the generator'"'"'s site is number {site.k}"   -- c130 red: the k-th occurrence rule/' "$HKT/prover/FvMutCheck.lean"
sed -i 's/^        if ← proofConst n then prf := prf.insert n$/        prf := prf.insert n   -- c130 red: a proof by its name alone/' "$HPN2/prover/FvMutCheck.lean"
sed -i 's/^    unless isThm do return s!"SPEC-SAT {n} NOTHEOREM {satN}{tr}"$/    -- c129 red: any constant taken for the companion/' "$HNT/prover/FvSpecCheck.lean"
redwhy=""; redok=1; grep -q 'c130 red: one status line not printed' "$HCT/prover/FvMutCheck.lean" && grep -q 'c129 red: one status line not printed' "$HCT/prover/FvSpecCheck.lean" || { redok=0; redwhy+="$LINENO "; }
[ "$(grep -c 'c130 red: \$ for the end' "$HNL/scripts/spec_stages.sh")" = 2 ] || { redok=0; redwhy+="$LINENO "; }
grep -q 'c133 red: types not read' "$HVO/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c130 red: judged by the resolved path alone' "$HRP/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c130 red: string prefix' "$HSX/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c133: a budget of one constant' "$HBG/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }
grep -q 'c130 red: any toolchain term taken as the instance' "$HTI/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c130 red: the search path kept' "$HSP/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c130 red: an import after the reference import' "$HLI/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }
grep -q 'c130 red: the reference environment unchecked' "$HPC/prover/FvMutCheck.lean" && grep -q '^    unless true do$' "$HPC/prover/FvMutCheck.lean" && grep -q '^  unless true do$' "$HPC/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }
grep -q 'c130 red: proofs never required' "$HRQ/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c130 red: every instance passed over' "$HIX/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c130 red: every matcher entry registered' "$HMX/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }
[ "$(grep -c 'c130 red: no structure eta' "$HNE/prover/FvMutCheck.lean")" = 4 ] || { redok=0; redwhy+="$LINENO "; }; grep -q 'c130 red: only the first difference counted' "$HMD/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }
[ "$(grep -c 'c130 red: eta without comparing the fields' "$HEA/prover/FvMutCheck.lean")" = 4 ] || { redok=0; redwhy+="$LINENO "; }; grep -q 'c130 red: eta for a recursive structure too' "$HRG/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }
grep -q 'c133 red: no scopes' "$HU/scripts/spec_mutate.py" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c130 red: no mutant check' "$HMS/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c130 red: no import check' "$HNI/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c130 red: the mutation module need not be imported' "$HNI/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c133 red: no helper check' "$HHL/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c130 red: equivalences unchecked' "$HEQ/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c133 red: matchers only' "$HSC/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }
grep -q 'c133 red: by name prefix' "$HPF/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c133 red: no auxiliaries followed' "$HDR/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }
for h in "$HB1" "$HB1N"; do grep -q 'c133 red: a caller not copied' "$h/scripts/spec_mutate.py" || { redok=0; redwhy+="$LINENO "; }; done
for h in "$HB2" "$HB2N"; do grep -q 'c133 red: a wrong copy' "$h/scripts/spec_mutate.py" || { redok=0; redwhy+="$LINENO "; }; done
for h in "$HB1N" "$HB2N"; do grep -q 'c133 red: no copy check' "$h/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }; done
for h in "$HNG" "$HNS" "$HNO" "$HPN2" "$HTI" "$HMS" "$HIX" "$HMD" "$HEA"; do grep -q 'c130: no syntax guard' "$h/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }; done
for h in "$HTA" "$HTB"; do grep -q 'c130 red: no site table' "$h/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }; done; grep -q 'c130 red: the occurrences not counted' "$HTB/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }
grep -q 'c130 red: an occurrence may be shared' "$HNS/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c130 red: the k-th occurrence rule' "$HKT/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; };
grep -q 'c130 red: literal places not compared' "$HNO/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c130 red: a proof by its name alone' "$HPN2/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }
grep -q 'c129 red: any constant taken for the companion' "$HNT/prover/FvSpecCheck.lean" || { redok=0; redwhy+="$LINENO "; }
for h in "$W"/h-*; do [ "$h" = "$HDN" ] || [ "$h" = "$HLL" ] || [ "$h" = "$HNA" ] || [ "$h" = "$HAX" ] || grep -q 'c129: no spec lint' "$h/scripts/spec_stages.sh" || { redok=0; redwhy+="$LINENO "; }; done
grep -q 'c129 red: the lint only in the spec stages' "$HLL/scripts/gate_inner.sh" || { redok=0; redwhy+="$LINENO "; }
for h in "$HLM" "$HLR" "$HLI2" "$HSP" "$HPC" "$HRP" "$HSX" "$HLI" "$HMX"; do grep -q 'c129 red: compiler imports not looked for' "$h/prover/FvMutCheck.lean" && grep -q 'c129 red: compiler imports not looked for' "$h/prover/FvSpecCheck.lean" || { redok=0; redwhy+="$LINENO "; }; done
grep -q 'c129 red: no replay' "$HLR/scripts/spec_stages.sh" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c129 red: no replay' "$HNT/scripts/spec_stages.sh" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c130 red: initializers not looked for' "$HLI2/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }
grep -q 'c130 red: a name dropped' "$HDN/scripts/spec_stages.sh" || { redok=0; redwhy+="$LINENO "; }
mkdir -p "$W/in-red"; sed 's/^  unless m.getRoot == `Init do return .*$/  -- c133 red: the module'"'"'s root not checked/; s/^  unless ← inToolchain lib rootR (← findOLean m) do$/  unless true do   -- c133 red: the module'"'"'s file not checked/' "$ROOT/prover/FvInitNames.lean" > "$W/in-red/FvInitNames.lean"
[ "$(grep -c 'c133 red: the module.s \(root\|file\) not checked' "$W/in-red/FvInitNames.lean")" = 2 ] || { redok=0; redwhy+="$LINENO "; }
grep -q 'c133 red: no added names' "$HNA/scripts/spec_stages.sh" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c133 (q): a spec constant among the added names' "$HAX/scripts/spec_stages.sh" || { redok=0; redwhy+="$LINENO "; }
# Variants whose mutants come from a red generator, sealed with that output (the gate compares the file with its own
# generator's output, so each is gated through the harness that made it).
for x in gar:ga:"$HG" gac:ga:"$HGC" gdu:gd:"$HU" ge1:gd:"$HB1" ge2:gd:"$HB2" gg:gg0:"$HB1"; do
  n=${x%%:*}; y=${x#*:}; src=${y%%:*}; h=${y#*:}; variant "$n"; cp -r "$W/$src/project/." "$W/$n/project/"; regen "$n" "$h"
done
HUR="$W/h-unread-def"; mkdir -p "$HUR"; bash "$ROOT/tests/harness_fv_controls/lib_copy.sh" "$HUR" --exclude=./tests/harness_fv_controls/logs || { echo "c130_spec_mutation WRONG no copy of the harness in $HUR"; exit 1; }
python3 -I -B - "$HUR/scripts/spec_mutate.py" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read()
new = 'HEAD = r"^(?:@\\[[^\\]]*\\]\\s*)?(?:(?:private|protected|noncomputable|partial)\\s+)*"   # c130 (zc): v0.4.1\'s head'
s = re.sub(r'(?m)^HEAD = r".*$', lambda m: new, s, count=1)
s = s.replace("\n    refuse_unread_defs(src)\n", "\n    pass   # c130 (zc): unread defs not refused\n")
open(p, "w").write(s)
PY
regen rbx "$HUR"; regen dof "$HUR"; regen dio "$HUR"
HRZ="$W/h-rangeless-v042"; mkdir -p "$HRZ"; bash "$ROOT/tests/harness_fv_controls/lib_copy.sh" "$HRZ" --exclude=./tests/harness_fv_controls/logs || { echo "c130_spec_mutation WRONG no copy of the harness in $HRZ"; exit 1; }
python3 -I -B - "$HRZ/prover/FvMutCheck.lean" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
gen = '["noConfusionType", "noConfusion", "ctorIdx", "toCtorIdx", "ctorElim", "ctorElimType", "recOn", "casesOn", "below", "brecOn", "binductionOn", "ibelow", "rec", "mk"]'
a = "        | none, _ => sameModule q\n        | _, none => false\n      let ownType"
b = "        | some a, some b => rangeWithin a b\n        | none, _ => sameModule q\n"
if s.count(a) == 1 and s.count(b) == 1:
    s = s.replace(a, "        | _, _ => noRangeLean   -- c130 (zd) red: v0.4.2's instance arm\n      let ownType")
    s = s.replace(b, "        | some a, some b => rangeWithin a b\n        | none, _ => leanForm || (match u with | .str _ x => " + gen + ".contains x || x.startsWith \"_\" | _ => false)   -- c130 (zd) red: v0.4.2's type arm\n")
open(p, "w").write(s)
PY
for n in a b c d e f g pfg phg mb mc md me mf eqp eqh eqr equ eqs eqm ku ng nx et hm hjb shd nm mfo hj noimp hlp hli hls ga gb gc gd gf glo gsr gh cb cc gar gac ge1 ge2 gg mst mlt usp sok mpx mpn sun sun2 nq ete hw rlo nin nii nkc nkk nev lkl lkm rty rbx drv dty dof dio cfd; do seal "$n"; done
shred_key; trap - EXIT
grep -q 'c129 red: runtime exceptions not caught' "$HT/prover/FvSatProbe.lean" || { redok=0; redwhy+="$LINENO "; }
grep -q 'c129 (j): a short probe timeout' "$HPT/config/pins.env" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c129 red: no working probe timeout' "$HPN/config/pins.env" || { redok=0; redwhy+="$LINENO "; }
grep -q 'c129 red: any probe output accepted' "$HPX/scripts/spec_stages.sh" || { redok=0; redwhy+="$LINENO "; }
for h in "$HG" "$HGC"; do grep -q 'c133 red: no callers' "$h/scripts/spec_mutate.py" || { redok=0; redwhy+="$LINENO "; }; done; grep -q 'c133 red: no copy check' "$HG/prover/FvMutCheck.lean" || { redok=0; redwhy+="$LINENO "; }; [ "$(grep -c ': c134 red' "$HC/scripts/spec_stages.sh")" = 3 ] || { redok=0; redwhy+="$LINENO "; }
grep -q 'c129 red: spec_sat removed' "$HS/scripts/spec_stages.sh" || { redok=0; redwhy+="$LINENO "; }
# HRZ: patched (both arms), or a tree from before the rule whose checker has v0.4.2's arms already (a red run on it)
{ [ "$(grep -c 'c130 (zd) red: v0.4.2' "$HRZ/prover/FvMutCheck.lean")" = 2 ] \
  || { ! grep -q 'sameModule q' "$HRZ/prover/FvMutCheck.lean" && grep -q '| none, _ => leanForm || genName$' "$HRZ/prover/FvMutCheck.lean"; }; } || { redok=0; redwhy+="$LINENO "; }
grep -q "c130 (zc): v0.4.1's head" "$HUR/scripts/spec_mutate.py" && grep -q 'c130 (zc): unread defs not refused' "$HUR/scripts/spec_mutate.py" || { redok=0; redwhy+="$LINENO "; }; grep -q 'c130 red: spec_mutation removed' "$HM/scripts/spec_stages.sh" || { redok=0; redwhy+="$LINENO "; }
# A red patch that did not apply is a setup failure of this control: ERROR for every control of this file, never WRONG.
if [ $redok != 1 ]; then
  for c in c129_spec_sat c130_spec_mutation c133_spec_mutation_global c134_spec_mutation_coverage; do
    echo "$c ERROR (red) setup: a red patch did not apply to a harness copy (the check at line(s) $redwhy of this control); nothing was run"; done
  exit 2
fi

# c129
r=""
ra=$(gate a); [ "$ra" = 0 ] && [ "$(st a spec_sat)" = PASS ] || r+="(a) exit=$ra spec_sat=$(st a spec_sat) [$(lg a spec_sat | tail -2 | tr '\n' ' ' | cut -c1-120)]; "
rb=$(gate b); [ "$rb" = 1 ] && [ "$(st b spec_sat)" = FAIL ] && grep -q '^SPEC-SAT SM.bump_grows MISSING' <<< "$(lg b spec_sat)" || r+="(b) exit=$rb spec_sat=$(st b spec_sat); "
rc=$(gate c); [ "$rc" = 1 ] && [ "$(st c spec_sat)" = FAIL ] && grep -q '^SPEC-SAT SM.bump_le TYPE' <<< "$(lg c spec_sat)" || r+="(c) exit=$rc spec_sat=$(st c spec_sat); "
rd=$(gate d); [ "$rd" = 1 ] && [ "$(st d spec_sat)" = FAIL ] && grep -q '^SPEC-SAT SM.bump_vac MISSING TRIVIAL' <<< "$(lg d spec_sat)" || r+="(d) exit=$rd spec_sat=$(st d spec_sat) [$(lg d spec_sat | grep bump_vac)]; "
re_=$(gate e); [ "$re_" = 0 ] && grep -qx 'SM.bump_zero' "$W/e/run/spec_sat_trivial.txt" 2>/dev/null \
  && jq -e '.spec_sat_trivial | index("SM.bump_zero")' "$W/e/run/verdict.json" > /dev/null || r+="(e) exit=$re_ trivial=[$(cat "$W/e/run/spec_sat_trivial.txt" 2>/dev/null)]; "
rf=$(gate f); [ "$rf" = 0 ] && [ "$(st f spec_sat)" = SKIP ] && [ "$(st f spec_mutation)" = SKIP ] && grep -q 'a lock before v0.4.0' <<< "$(lg f spec_sat)" \
  || r+="(f) exit=$rf spec_sat=$(st f spec_sat) spec_mutation=$(st f spec_mutation); "
rg=$(gate g); [ "$rg" = 0 ] && [ "$(st g spec_sat)" = PASS ] && grep -q '^SPEC-SAT-DONE ' <<< "$(lg g spec_sat)" && grep -qx 'SPEC-SAT SM.bump_big OK' <<< "$(lg g spec_sat)" \
  && ! grep -qx 'SM.bump_big' "$W/g/run/spec_sat_trivial.txt" 2>/dev/null || r+="(g) exit=$rg spec_sat=$(st g spec_sat) [$(lg g spec_sat | grep -E 'bump_big|DONE|error' | tr '\n' ' ' | cut -c1-140)]; "
jq -e '.test_hooks | index("FV_TEST_HOOK_EPHEMERAL_KEY")' "$W/a/run/verdict.json" > /dev/null || r+="(a) the ephemeral-key hook is not recorded; "
if [ $redok = 1 ]; then
  for n in b c d; do x=$(gate "$n" "$HS"); [ "$x" = 0 ] || r+="(red $n) without spec_sat: exit=$x, expected PASS; "; done
  x=$(gate g "$HT"); l=$(lg g spec_sat red); { [ "$(st g spec_sat red)" = ERROR ] && grep -q '^SPEC-SAT-PROBE-ERROR the TRIVIAL probe exited' <<< "$l"; } || r+="(red g) a probe without the runtime catch: exit=$x spec_sat=$(st g spec_sat red), expected ERROR; "
  x=$(gate pfg "$HPX" lax); [ "$(st pfg spec_sat lax)" = PASS ] || r+="(red i) a harness accepting any probe output: spec_sat=$(st pfg spec_sat lax), expected PASS; "
  x=$(gate phg "$HPN" notimeout); [ "$(st phg spec_sat notimeout)" = PASS ] || r+="(red j) no working probe timeout: spec_sat=$(st phg spec_sat notimeout), expected PASS once the sleep ends; "
else r+="(red) the red patch did not apply; "; fi
x=$(gate pfg); l=$(lg pfg spec_sat); { [ "$(st pfg spec_sat)" = ERROR ] && grep -q "^SPEC-SAT-PROBE-ERROR unexpected TRIVIAL probe output: 'SPEC-SAT-TRIVIAL SM.bogus'" <<< "$l"; } \
  || r+="(i) a forged probe line: spec_sat=$(st pfg spec_sat) [$(grep PROBE <<< "$l" | head -1 | cut -c1-120)]; "
cmp -s <(grep '^SPEC-SAT ' "$W/pfg/run/stages/spec_sat.verdict.log") <(grep '^SPEC-SAT ' <<< "$l") && [ "$(grep -c '^SPEC-SAT ' <<< "$l")" -ge 3 ] \
  || r+="(i) the verdict lines changed with a forged probe line: [$(grep '^SPEC-SAT ' <<< "$l" | head -4 | tr '\n' ' ' | cut -c1-200)]; "
x=$(gate phg "$HPT" short); l=$(lg phg spec_sat short); { [ "$(st phg spec_sat short)" = ERROR ] && grep -q '^SPEC-SAT-PROBE-ERROR the TRIVIAL probe timed out (15 s)' <<< "$l"; } \
  || r+="(j) a probe that hangs: spec_sat=$(st phg spec_sat short) [$(grep PROBE <<< "$l" | head -1 | cut -c1-120)]; "
# (k) a companion that is not a theorem (review of 22bc561, M3): with a statement the probe labels TRIVIAL, and with
# one it does not label. Red: a checker that takes any constant of the companion's type reads OK, the stage PASS (a
# copy without the replay as well: the replay refuses a companion that is no theorem of the export).
x=$(gate sun); [ "$x" = 1 ] && [ "$(st sun spec_sat)" = FAIL ] && grep -qE '^SPEC-SAT SM\.bump_vac NOTHEOREM SM\.bump_vac_sat( TRIVIAL)?$' <<< "$(lg sun spec_sat)" \
  || r+="(k) an unsafe def as the companion: exit=$x spec_sat=$(st sun spec_sat) [$(lg sun spec_sat | grep bump_vac)]; "
x=$(gate sun2); [ "$x" = 1 ] && [ "$(st sun2 spec_sat)" = FAIL ] && grep -qx 'SPEC-SAT SM.bump_le2 NOTHEOREM SM.bump_le2_sat' <<< "$(lg sun2 spec_sat)" \
  || r+="(k) an unsafe def as the companion, no TRIVIAL label: exit=$x spec_sat=$(st sun2 spec_sat) [$(lg sun2 spec_sat | grep bump_le2)]; "
if [ $redok = 1 ]; then
  x=$(gate sun "$HNT" anyconst); y=$(gate sun2 "$HNT" anyconst)
  [ "$x" = 0 ] && [ "$(st sun spec_sat anyconst)" = PASS ] && grep -qE '^SPEC-SAT SM\.bump_vac OK( TRIVIAL)?$' <<< "$(lg sun spec_sat anyconst)" \
    && [ "$y" = 0 ] && [ "$(st sun2 spec_sat anyconst)" = PASS ] && grep -qx 'SPEC-SAT SM.bump_le2 OK' <<< "$(lg sun2 spec_sat anyconst)" \
    || r+="(red k) a checker taking any constant for the companion (and no replay behind it): exit=$x,$y [$(lg sun spec_sat anyconst | grep bump_vac)] [$(lg sun2 spec_sat anyconst | grep bump_le2)], expected OK and PASS twice; "
else r+="(red k) the red patch did not apply; "; fi
# (l) the spec lint (review of 8d923b9, N1 and N2). The script on its own: one file per refused construct, each
# reported with its line; the same words in comments, and a clean file: clean; `--` inside a string starts no comment
# (Lean's lexical forms, scripts/lean_lex.py: the #eval after it is found, and the string is no finding); a string left
# open, a link: findings.
r+="$lwhy"
LT="$W/lint"; mkdir -p "$LT/bad/SM" "$LT/ok" "$LT/amb"
for d in bad ok amb; do printf 'name = "x"\n\n# a comment: require\n[[lean_lib]]\nname = "X"\nsrcDir = "."\nroots = ["A", "SM"]\n' > "$LT/$d/lakefile.toml"; done
lint1() { printf '%b' "$2" > "$LT/bad/SM/$1.lean"; }
lint1 A 'import Lean.Elab\n'; lint1 B 'import SM.Model\n#eval 1\n'; lint1 C 'run_cmd pure ()\n'; lint1 D 'run_elab pure ()\n'; lint1 E 'run_meta pure ()\n'
lint1 F 'initialize pure ()\n'; lint1 G 'builtin_initialize pure ()\n'; lint1 H 'set_option debug.skipKernelTC true in\ntheorem t : True := trivial\n'
lint1 I '@[implemented_by g] def f := 1\n'; lint1 J '@[extern "c_f"] def f : Nat := 1\n'; lint1 K 'unsafe def f : Nat := f\n'; lint1 L 'syntax "q" : term\n'
lint1 M 'macro "q" : term => `(1)\n'; lint1 N 'macro_rules | `(q) => `(1)\n'; lint1 O 'elab "q" : term => pure default\n'; lint1 P 'notation "q" => 1\n'
lint1 Q 'infixl:65 " +++ " => f\n'; lint1 R 'import Lake\n'; lint1 S '#exit\n'; lint1 T 'def a := 1\n/- a comment -/ prefix:max "!" => f\n'
lo=$(python3 -I -B "$ROOT/scripts/spec_lint.py" "$LT/bad"); lx=$?
lmiss=""; for f in A:1 B:2 C:1 D:1 E:1 F:1 G:1 H:1 I:1 J:1 K:1 L:1 M:1 N:1 O:1 P:1 Q:1 R:1 S:1 T:2; do grep -q "^SPEC-LINT SM/${f%:*}.lean:${f#*:}: " <<< "$lo" || lmiss+="${f%:*} "; done
[ "$lx" = 1 ] && [ -z "$lmiss" ] || r+="(l) the lint on one file per refused construct: exit=$lx, not reported: $lmiss; "
printf 'import SM.Model\n-- #eval run_cmd unsafe\n/- initialize /- macro -/ import Lean -/\n/-- notation, syntax, elab -/\ndef unsafeCount (macroName : Nat) : Nat := macroName\ndef s : String := "plain"\n' > "$LT/ok/A.lean"
lo=$(python3 -I -B "$ROOT/scripts/spec_lint.py" "$LT/ok"); lx=$?
[ "$lx" = 0 ] && [ "$lo" = "SPEC-LINT clean 1 file(s)" ] || r+="(l) the lint on comments and look-alike names: exit=$lx [$(head -2 <<< "$lo" | tr '\n' ' ')], expected clean; "
printf 'def s := "--" #eval 1\n' > "$LT/amb/A.lean"; printf 'def t := "open\n#eval 2\n"\n' > "$LT/amb/B.lean"; ln -s A.lean "$LT/amb/C.lean"
lo=$(python3 -I -B "$ROOT/scripts/spec_lint.py" "$LT/amb"); lx=$?
[ "$lx" = 1 ] && grep -q '^SPEC-LINT A.lean:1: #eval' <<< "$lo" && ! grep -q '^SPEC-LINT A.lean:1: a comment marker' <<< "$lo" \
  && grep -q '^SPEC-LINT B.lean:1: a string that does not end on its line' <<< "$lo" && grep -q '^SPEC-LINT B.lean:2: #eval' <<< "$lo" && grep -q '^SPEC-LINT C.lean:0: not a regular file' <<< "$lo" \
  || r+="(l) the lint where comments cannot be told from strings, and on a link: exit=$lx [$(tr '\n' ' ' <<< "$lo" | cut -c1-300)]; "
python3 -I -B "$ROOT/scripts/spec_lint.py" "$LT/none" > /dev/null 2>&1; [ $? = 2 ] || r+="(l) the lint without a directory: not exit 2; "
# the lakefile and the manifest: each tree is the clean one with one thing changed
lk() { rm -rf "$LT/lk"; cp -r "$LT/ok" "$LT/lk"; }
lkbad() { lo=$(python3 -I -B "$ROOT/scripts/spec_lint.py" "$LT/lk"); [ $? = 1 ] && grep -q "^SPEC-LINT $1" <<< "$lo" || r+="(l) the lint on $2: [$(head -2 <<< "$lo" | tr '\n' ' ' | cut -c1-200)]; "; }
lk; printf 'import Lake\nopen Lake DSL\npackage x\n' > "$LT/lk/lakefile.lean"; lkbad 'lakefile.lean:0: a lakefile.lean' 'a lakefile.lean beside the lakefile.toml'
lk; rm "$LT/lk/lakefile.toml"; lkbad 'lakefile.toml:0: missing' 'no lakefile.toml'
lk; printf '\n[[require]]\nname = "dep"\n' >> "$LT/lk/lakefile.toml"; lkbad 'lakefile.toml:[0-9]*: the table \[\[require\]\]' 'a require table'
lk; sed -i '1s/^/leanOptions = { debug.skipKernelTC = true }\n/' "$LT/lk/lakefile.toml"; lkbad 'lakefile.toml:1: the key leanOptions' 'compiler options in the lakefile'
lk; printf '\n[[lean_exe]]\nname = "e"\n' >> "$LT/lk/lakefile.toml"; lkbad 'lakefile.toml:[0-9]*: the table \[\[lean_exe\]\]' 'another table'
lk; printf '\nmoreLeanArgs = ["-Dx=1"]\n' >> "$LT/lk/lakefile.toml"; lkbad 'lakefile.toml:[0-9]*: the key moreLeanArgs' 'compiler arguments in a library'
lk; printf '{"version": "1.3.0", "packages": [{"name": "dep"}]}\n' > "$LT/lk/lake-manifest.json"; lkbad 'lake-manifest.json:0: lists a package' 'a manifest with a package'
lk; printf 'not json\n' > "$LT/lk/lake-manifest.json"; lkbad 'lake-manifest.json:0: cannot be read' 'a manifest that is no JSON'
lk; printf '{"version": "1.3.0", "packages": []}\n' > "$LT/lk/lake-manifest.json"; mkdir "$LT/lk/extra"; printf '#eval 1\n' > "$LT/lk/extra/E.lean"
lkbad 'extra/E.lean:1: #eval' 'a .lean file outside spec/challenge'
lk; printf '{"version": "1.3.0", "packages": []}\n' > "$LT/lk/lake-manifest.json"; mkdir -p "$LT/lk/spec/solution" "$LT/lk/.lake"; printf '#eval 1\n' > "$LT/lk/spec/solution/S.lean"; printf '#eval 1\n' > "$LT/lk/.lake/B.lean"
lo=$(python3 -I -B "$ROOT/scripts/spec_lint.py" "$LT/lk"); [ $? = 0 ] && [ "$lo" = "SPEC-LINT clean 1 file(s)" ] || r+="(l) the lint with an empty manifest, a solution and a .lake: [$(head -2 <<< "$lo" | tr '\n' ' ' | cut -c1-200)], expected clean; "
# (l) in the gate: every variant that holds a refused construct is ERROR in both spec stages, with SPEC-LINT lines.
for n in $LINTED; do
  x=$(gate "$n" "$ROOT" lint)
  [ "$x" = 3 ] && [ "$(st "$n" spec_sat lint)" = ERROR ] && [ "$(st "$n" spec_mutation lint)" = ERROR ] \
    && grep -q '^SPEC-LINT [^ ]*\.lean:[0-9]*: ' <<< "$(lg "$n" spec_sat lint)" && grep -q '^SPEC-LINT [^ ]*\.lean:[0-9]*: ' <<< "$(lg "$n" spec_mutation lint)" \
    && ! grep -qE '^SPEC-(SAT|MUT) ' <<< "$(lg "$n" spec_sat lint; lg "$n" spec_mutation lint)" \
    && [ "$(st "$n" export lint)" = SKIP ] && [ "$(lg "$n" export lint)" = "not run: spec lint refused" ] && [ "$(st "$n" comparator_native lint)" = SKIP ] \
    && [ -z "$(find "$W/$n/run-lint" -name .lake 2>/dev/null | head -1)" ] && [ -z "$(find "$W/$n/run-lint/exports" -type f 2>/dev/null | head -1)" ] \
    && [ ! -e "$W/$n/run-lint/spec_sat" ] && [ ! -e "$W/$n/run-lint/spec_mutation" ] && [ "$(lg "$n" con_ron lint)" = "not run: spec lint refused" ] \
    || r+="(l) the gate on a variant the lint refuses ($n): exit=$x spec_sat=$(st "$n" spec_sat lint) spec_mutation=$(st "$n" spec_mutation lint) export=$(st "$n" export lint) .lake=[$(find "$W/$n/run-lint" -name .lake 2>/dev/null | head -1)] [$(lg "$n" spec_mutation lint | head -1 | cut -c1-120)]; "
done
for want in 'nin:SM/Hook.lean:[0-9]*: import of the compiler' 'nin:SM/Hook.lean:[0-9]*: initialize' 'nkc:Challenge.lean:[0-9]*: run_cmd' 'nkc:Challenge.lean:[0-9]*: skipKernelTC' 'nev:Challenge.lean:[0-9]*: #eval' 'nev:SM/Hook.lean:[0-9]*: macro_rules' 'sun2:Challenge.lean:[0-9]*: unsafe' 'lkl:lakefile.lean:0: a lakefile.lean' 'nii:SM/Init0.lean:[0-9]*: initialize'; do
  grep -q "^SPEC-LINT \(spec/challenge/\)\?${want#*:}" <<< "$(lg "${want%%:*}" spec_mutation lint)" || r+="(l) the gate's lint lines for ${want%%:*} lack [${want#*:}]; "
done
x=$(gate hjb "$ROOT" lint); [ "$x" = 3 ] && [ "$(st hjb spec_mutation lint)" = ERROR ] && grep -q '^SPEC-LINT lakefile.toml:[0-9]*: the key buildDir ' <<< "$(lg hjb spec_mutation lint)" \
  && [ -z "$(find "$W/hjb/run-lint" -name .lake 2>/dev/null | head -1)" ] \
  || r+="(l) a lakefile.toml with buildDir (c130 (y)'s variant): exit=$x spec_mutation=$(st hjb spec_mutation lint) [$(lg hjb spec_mutation lint | head -1 | cut -c1-160)], expected ERROR, SPEC-LINT for the key, nothing built; "
# (l) a lakefile.lean and no lakefile.toml (lkm): the solution lint refuses the solution's import of the project's module,
# and the gate ends there with the spec lint's lines: ERROR, nothing built, the lakefile's code not run.
x=$(gate lkm "$ROOT" lint)
[ "$x" = 3 ] && [ "$(st lkm lint lint)" = FAIL ] && [ "$(st lkm spec_sat lint)" = ERROR ] && [ "$(st lkm spec_mutation lint)" = ERROR ] \
  && grep -q '^SPEC-LINT lakefile.lean:0: a lakefile.lean' <<< "$(lg lkm spec_sat lint)" && grep -q '^SPEC-LINT lakefile.toml:0: missing' <<< "$(lg lkm spec_mutation lint)" \
  && [ "$(st lkm export lint)" = SKIP ] && [ "$(st lkm comparator_native lint)" = SKIP ] \
  && [ -z "$(find "$W/lkm/run-lint" \( -name .lake -o -name fv-lakefile-ran \) 2>/dev/null | head -1)" ] && [ -z "$(find "$W/lkm/run-lint/exports" -type f 2>/dev/null | head -1)" ] \
  || r+="(l) a lakefile.lean and no lakefile.toml (lkm): exit=$x lint=$(st lkm lint lint) spec_sat=$(st lkm spec_sat lint) spec_mutation=$(st lkm spec_mutation lint) export=$(st lkm export lint) [$(lg lkm spec_sat lint | head -1 | cut -c1-120)], expected ERROR with SPEC-LINT lines, nothing built; "
# (a) the replay: every accepted companion went through both kernels.
grep -qE '^SPEC-REPLAY OK [1-9][0-9]* name\(s\): con-leche and con-ron accept ' <<< "$(lg a spec_sat)" && grep -q '^seconds [0-9]' "$W/a/run/stages/spec_sat.replay.log" 2>/dev/null \
  && [ "$(grep -cE '^(con-leche|con-ron): accepted [0-9]+ declarations' "$W/a/run/stages/spec_sat.replay.log" 2>/dev/null)" = 2 ] \
  || r+="(a) no kernel replay of the accepted companions: [$(lg a spec_sat | grep SPEC-REPLAY | cut -c1-160)]; "
# (n) behind the lint (HLN): a module of the spec that imports the compiler: SPEC-SAT-CONFIG and SPEC-MUT-CONFIG,
# both stages FAIL (read from the built modules' headers, whatever the text holds).
x=$(gate nkc "$HLN" nolint)
[ "$x" = 1 ] && [ "$(st nkc spec_sat nolint)" = FAIL ] && grep -qx 'SPEC-SAT-CONFIG the spec module Challenge imports Lean, a module of the compiler' <<< "$(lg nkc spec_sat nolint)" \
  && [ "$(st nkc spec_mutation nolint)" = FAIL ] && grep -qx 'SPEC-MUT-CONFIG the spec module Challenge imports Lean, a module of the compiler' <<< "$(lg nkc spec_mutation nolint)" \
  || r+="(n) a Challenge that imports Lean, behind the lint: exit=$x spec_sat=$(st nkc spec_sat nolint) spec_mutation=$(st nkc spec_mutation nolint) [$(lg nkc spec_sat nolint | grep -E 'CONFIG|bump_le2' | head -2 | tr '\n' ' ' | cut -c1-200)]; "
# (l) the lakefile's own code: the gate reads SPEC-LINT for lkl before anything is built (above: no .lake in the
# run), so the file its #eval writes exists nowhere.
[ -z "$(find "$W/lkl/run-lint" -name fv-lakefile-ran 2>/dev/null | head -1)" ] || r+="(l) the lakefile's code ran although the lint refused it: $(find "$W/lkl/run-lint" -name fv-lakefile-ran | head -1); "
# (l2) the gate's own Lake-configuration rule (gate_inner.sh, after the spec lint, before the first lake call) holds
# where the lint is gone (HLN) or runs only in the spec stages (HLL): ERROR, stage config ERROR with the LAKE-CONFIG
# line for the lakefile.lean, nothing built, the file not written. Red (the gate without this rule): both
# build, and the lakefile's code has written the file (Lake: "both present; using lakefile.lean").
if [ $redok = 1 ]; then
  for hv in "$HLN:nolint2" "$HLL:late"; do
    x=$(gate lkl "${hv%%:*}" "${hv#*:}"); o2="$W/lkl/run-${hv#*:}"
    [ "$x" = 3 ] && [ "$(st lkl config "${hv#*:}")" = ERROR ] && grep -q '^LAKE-CONFIG lakefile.lean: a lakefile.lean' "$o2/stages/config.log" 2>/dev/null \
      && [ -z "$(find "$o2" -name fv-lakefile-ran 2>/dev/null | head -1)" ] && [ -z "$(find "$o2" -name .lake 2>/dev/null | head -1)" ] \
      || r+="(l2) a lakefile.lean with code of its own, ${hv#*:} (${hv%%:*}): exit=$x config=$(st lkl config "${hv#*:}") [$(head -1 "$o2/stages/config.log" 2>/dev/null | cut -c1-120)], the file $([ -n "$(find "$o2" -name fv-lakefile-ran 2>/dev/null)" ] && echo written || echo 'not written'); expected ERROR, config ERROR with LAKE-CONFIG, nothing built; "
  done
fi
# (m) behind the lint and the import refusal (HLM): a companion stored as a theorem with the kernel's check off (N2a):
# the checker reads OK, the replay refuses it: ERROR.
x=$(gate nkc); l=$(lg nkc spec_sat)
[ "$x" = 3 ] && [ "$(st nkc spec_sat)" = ERROR ] && grep -qx 'SPEC-SAT SM.bump_le2 OK' <<< "$l" && grep -qE '^SPEC-REPLAY ERROR con-(leche|ron) did not accept ' <<< "$l" \
  || r+="(m) an unchecked companion behind the lint: exit=$x spec_sat=$(st nkc spec_sat) [$(grep -E 'bump_le2|REPLAY' <<< "$l" | tr '\n' ' ' | cut -c1-240)]; "
if [ $redok = 1 ]; then
  x=$(gate nkc "$HLR" noreplay); [ "$x" = 0 ] && [ "$(st nkc spec_sat noreplay)" = PASS ] && grep -qx 'SPEC-SAT SM.bump_le2 OK' <<< "$(lg nkc spec_sat noreplay)" \
    || r+="(red m) no lint and no replay: exit=$x spec_sat=$(st nkc spec_sat noreplay), expected PASS with OK; "
else r+="(red m) the red patch did not apply; "; fi
left=$(find "$W" -name 'key' -o -name 'key.pub' 2>/dev/null); [ -z "$left" ] || r+="key material left: $left; "
[ "$(real_pins)" = "$pins0" ] || r+="the real pins changed; "
finish c129_spec_sat c129 "$r" "(l2) a lakefile.lean with code of its own, without the lint (HLN) and with the lint late (HLL): ERROR, config ERROR with its LAKE-CONFIG line, nothing built, its file not written; (l) the spec lint: 20 refused constructs each reported, comments and look-alike names clean, ambiguous strings and a link reported, a lakefile.lean, a require, compiler options and a manifest with a package reported, and the gate ERROR (also for a lakefile.toml with buildDir) before anything is built (no .lake, every other stage not run) with SPEC-LINT lines in both spec stages on each of the $(wc -w <<< "$LINTED") variants that hold one; a lakefile.lean without a lakefile.toml: ERROR after the solution lint, nothing built; (n) behind the lint, a Challenge that imports Lean: SPEC-SAT-CONFIG and SPEC-MUT-CONFIG; (m) behind that, an unchecked companion: the kernel replay gives ERROR (red: without the replay PASS, OK); (a) the accepted companions replayed by both kernels; (a) PASS, spec_sat PASS; (b) a companion removed: FAIL MISSING; (c) a weaker companion: FAIL TYPE; (d) unsatisfiable hypotheses: FAIL MISSING, listed TRIVIAL; (e) an rfl statement: PASS, listed trivial; (f) no spec_methods: both stages SKIP with the reason; (g) a large bounded hypothesis: the run completes, PASS, not TRIVIAL; red: (b)-(d) PASS without the stage, (g) ERROR with a probe that does not catch runtime exceptions; the key shredded, the real pins unchanged; (i) a forged probe line from a spec initialiser: ERROR; (j) a probe that hangs: ERROR (timed out); red: (i) PASS with any probe output accepted, (j) PASS with no working timeout; (k) an unsafe def as the companion (with and without a TRIVIAL label): FAIL NOTHEOREM; red: OK and PASS with a checker that takes any constant (and no replay behind it)"
r129="$r"

# c130
r=""
[ "$(st a spec_mutation)" = PASS ] && jq -e '.spec_mutation | .killed == 3 and .equivalent == 0 and .total == 3 and .substitution == "global" and .zero_mutant_functions == []' "$W/a/run/verdict.json" > /dev/null \
  || r+="(a) spec_mutation=$(st a spec_mutation) $(jq -c .spec_mutation "$W/a/run/verdict.json" 2>/dev/null) [$(lg a spec_mutation | tail -2 | tr '\n' ' ' | cut -c1-120)]; "
x=$(gate mb); [ "$x" = 1 ] && grep -q '^SPEC-MUT SM.bump_mut2 SURVIVES' <<< "$(lg mb spec_mutation)" || r+="(b) exit=$x spec_mutation=$(st mb spec_mutation); "
x=$(gate mc); [ "$x" = 1 ] && grep -q '^SPEC-MUT SM.bump_mut2 WRONGTYPE' <<< "$(lg mc spec_mutation)" || r+="(c) exit=$x spec_mutation=$(st mc spec_mutation); "
x=$(gate md); [ "$x" = 1 ] && grep -q "is not spec_mutate.py's output" <<< "$(lg md spec_mutation)" || r+="(d) exit=$x spec_mutation=$(st md spec_mutation); "
x=$(gate me); [ "$x" = 1 ] && grep -q 'equivalent mutant without a reason' <<< "$(lg me spec_mutation)" || r+="(e1) exit=$x spec_mutation=$(st me spec_mutation); "
x=$(gate mf); [ "$x" = 0 ] && grep -q '^SPEC-MUT SM.bump_mut1 EQUIV' <<< "$(lg mf spec_mutation)" || r+="(e2) exit=$x spec_mutation=$(st mf spec_mutation); "
if [ $redok = 1 ]; then
  for n in mb md; do x=$(gate "$n" "$HM"); [ "$x" = 0 ] || r+="(red $n) without spec_mutation: exit=$x, expected PASS; "; done
else r+="(red) the red patch did not apply; "; fi
# (f) the generator's literal patterns end at the literal: " + 10", " - 1000", " + 1_000", " + 1#8" and " + 1.5" are
# not the literal 1 (spec_mutate.py's sites, text only). Red: the same generator without that rule makes " + 10" into
# "0" (x0).
lit() { python3 -I -B - "$1" <<'PY'
import importlib.util, sys
sp = importlib.util.spec_from_file_location("sm", sys.argv[1]); sm = importlib.util.module_from_spec(sp); sp.loader.exec_module(sm)
b = "def f (x : Nat) : Nat := x + 10 - 1000 + 1_000 + 1#8 + 1.5 + 1 - 1"
print(" ".join(f"{p}@{b[i:i + 7].strip()}" for i, p, o, n in sm.sites(b, b.index(":=") + 2) if p in ("drop-plus1", "drop-minus1")))
PY
}
HL="$W/lit-red"; mkdir -p "$HL"; sed '/the literal goes on/d; /if old\[-1\]\.isdigit() and re\.match/d' "$ROOT/scripts/spec_mutate.py" > "$HL/spec_mutate.py"
lf=$(lit "$ROOT/scripts/spec_mutate.py"); lr=$(lit "$HL/spec_mutate.py")
[ "$lf" = "drop-plus1@+ 1 - drop-minus1@- 1" ] || r+="(f) literal sites [$lf], want only the literal 1 at the end; "
[ "$(grep -c 'isdigit' "$HL/spec_mutate.py")" = 0 ] && [ "$(grep -o 'drop-' <<< "$lr" | wc -l)" = 7 ] && grep -q 'drop-plus1@+ 1#8' <<< "$lr" || r+="(red f) without the rule: sites [$lr], expected the multi-digit literals too; "
# (g) no site in a match-arm pattern: `| n + 1 =>` is a pattern, not arithmetic (a mutant there would not elaborate,
# and the Challenge imports the mutants, so the gate's export would end ERROR); the same ` + 1` in the arm's body is a
# site. Five bodies (spec_mutate.py's sites, text only), each with one ` + 1` before its first `=>` and one after:
# an arm at the start of a line, after `with`, after `fun` (the first is a pattern: no site); a `|>.` pipeline line and
# a line of a block comment starting with `|` (neither is an arm: both are sites). Reds: the generator without its pattern mask
# takes the three patterns too; the mask of v0.4.2 before this fix (from any line-start `|` to the next `=>` anywhere
# later) loses the pipeline's and the comment's first site (this control on 53678e3, red-v042.txt).
pat() { python3 -I -B - "$1" <<'PY'
import importlib.util, sys
sp = importlib.util.spec_from_file_location("sm", sys.argv[1]); sm = importlib.util.module_from_spec(sp); sp.loader.exec_module(sm)
cases = [("arm", "def f (t : Nat) : Nat → Nat\n  | 0 => t\n  | n + 1 => t + 1\n", "Nat → Nat"),
         ("with", "def f (t : Nat) : Nat := match t with | n + 1 => n + 1\n  | 0 => 0\n", ":="),
         ("fun", "def f : Nat → Nat := fun | n + 1 => n + 1\n  | 0 => 0\n", ":="),
         ("pipe", "def f (xs : List Nat) : Nat :=\n  xs\n  |>.map (· + 1)\n  |>.foldl (fun acc x => acc + x + 1) 0\n", ":="),
         ("comment", "def f (n : Nat) : Nat :=\n  /- n, f n:\n  | 0 | 1 |\n  -/\n  let m := n + 1\n  (fun x => x + 1) m\n", ":=")]
out = []
for name, b, hdr in cases:
    arrow = b.index("=>", b.index(" + 1"))
    got = [("after" if i > arrow else "before") for i, p, o, n in sm.sites(b, b.index(hdr) + len(hdr)) if p == "drop-plus1"]
    out.append(name + ":" + "+".join(got))
print(" ".join(out))
PY
}
HP="$W/pat-red"; mkdir -p "$HP"; python3 -I - "$ROOT/scripts/spec_mutate.py" "$HP/spec_mutate.py" <<'PY'
import sys
s = open(sys.argv[1]).read(); o = " or any(pmask[i:m.end()]):"; o2 = "pmask = pattern_mask(body"
assert s.count(o) == 1 and s.count(o2) == 1
open(sys.argv[2], "w").write(s.replace(o, ":   # c130 red: no pattern mask"))   # the line keeps its colon
PY
pf=$(pat "$ROOT/scripts/spec_mutate.py"); pr=$(pat "$HP/spec_mutate.py")
[ "$pf" = "arm:after with:after fun:after pipe:before+after comment:before+after" ] || r+="(g) drop-plus1 sites [$pf], want none in the three patterns and both of the pipeline's and the comment's; "
{ grep -q 'c130 red: no pattern mask' "$HP/spec_mutate.py" && [ "$pr" = "arm:before+after with:before+after fun:before+after pipe:before+after comment:before+after" ]; } || r+="(red g) without the pattern mask: sites [$pr], expected the patterns' too; "
# (h)-(j) proved equivalences: (h) "proof" names a theorem stating `∀ n, mm_mut1 n = mm n`: PASS, EQUIV PROVED; (i) the
# named theorem carries a hypothesis (`n = 0`): FAIL EQUIVBAD; (j) "equivalent_proofs": "required" and no proof: FAIL
# EQUIVUNPROVED. Red: a checker that accepts a declared equivalence on its reason alone passes (i) (EQUIV).
x=$(gate eqp); [ "$x" = 0 ] && grep -qx 'SPEC-MUT SM.mm_mut1 EQUIV PROVED SM.equiv_mm_mut1' <<< "$(lg eqp spec_mutation)" \
  || r+="(h) exit=$x [$(lg eqp spec_mutation | grep -E 'mm_mut1|CONFIG' | tr '\n' ' ' | cut -c1-200)]; "
x=$(gate eqh); [ "$x" = 1 ] && grep -q '^SPEC-MUT SM.mm_mut1 EQUIVBAD SM.equiv_mm_mut1 does not state' <<< "$(lg eqh spec_mutation)" \
  || r+="(i) exit=$x [$(lg eqh spec_mutation | grep -E 'mm_mut1|CONFIG' | tr '\n' ' ' | cut -c1-200)]; "
x=$(gate eqr); [ "$x" = 1 ] && grep -qx 'SPEC-MUT SM.mm_mut1 EQUIVUNPROVED' <<< "$(lg eqr spec_mutation)" \
  || r+="(j) exit=$x [$(lg eqr spec_mutation | grep -E 'mm_mut1|CONFIG' | tr '\n' ' ' | cut -c1-200)]; "
[ $vok = 1 ] || r+="(h2)-(h4), (b2) a variant's edit did not apply; "
x=$(gate equ); [ "$x" = 1 ] && grep -qx 'SPEC-MUT SM.mm_mut1 EQUIVBAD SM.equiv_mm_mut1 is not a theorem' <<< "$(lg equ spec_mutation)" \
  || r+="(h2) an unsafe def as the proof: exit=$x [$(lg equ spec_mutation | grep -E 'mm_mut1|CONFIG|error' | tr '\n' ' ' | cut -c1-200)]; "
x=$(gate eqs); [ "$x" = 1 ] && grep -q '^SPEC-MUT SM.mm_mut1 EQUIVBAD SM.equiv_mm_mut1 uses axioms \[sorryAx\]' <<< "$(lg eqs spec_mutation)" \
  || r+="(h3) a proof by sorry: exit=$x [$(lg eqs spec_mutation | grep -E 'mm_mut1|CONFIG|error' | tr '\n' ' ' | cut -c1-200)]; "
x=$(gate eqm); [ "$x" = 1 ] && grep -qx 'SPEC-MUT SM.mm_mut1 EQUIVBAD no theorem SM.equiv_mm_missing' <<< "$(lg eqm spec_mutation)" \
  || r+="(h4) a proof that does not exist: exit=$x [$(lg eqm spec_mutation | grep -E 'mm_mut1|CONFIG|error' | tr '\n' ' ' | cut -c1-200)]; "
x=$(gate ku); [ "$x" = 1 ] && grep -qx 'SPEC-MUT SM.bump_mut2 NOTHEOREM SM.kill_bump_mut2' <<< "$(lg ku spec_mutation)" && [ "$(st ku spec_mutation)" = FAIL ] \
  || r+="(b2) an unsafe def as the kill: exit=$x spec_mutation=$(st ku spec_mutation) [$(lg ku spec_mutation | grep -E 'bump_mut2|CONFIG|error' | tr '\n' ' ' | cut -c1-200)]; "
if [ $redok = 1 ]; then
  x=$(gate eqr "$HRQ" notrequired); [ "$x" = 0 ] && grep -qx 'SPEC-MUT SM.mm_mut1 EQUIV' <<< "$(lg eqr spec_mutation notrequired)" \
    || r+="(red j) a checker that does not require proofs: exit=$x, expected PASS EQUIV; "
fi
# (l2) the gate's name checks, called as the gate calls them
pn() { # pn HARNESS JQ-EDIT: the values the gate's four name checks print (sat | mutation | proofs | code) for the control spec's comparator.json after JQ-EDIT
  local g="$1/scripts/spec_stages.sh" f="$W/pn.json" e1 e2 e3 e4
  jq '.mutation.equivalent = [{"mutant": "bump_mut1", "reason": "c130 (l2) a placeholder", "proof": "equiv_x"}]' "$SP/comparator.json" | jq "$2" > "$f" || { echo "jq failed"; return; }
  e1=$(sed -n "s/^    bad=\$(plain_names \"\$cfg\" '\(\.challenge_module, .*permitted_axioms\)')\$/\1/p" "$g"); e2=$(sed -n "s/^    bad=\$(plain_names \"\$cfg\" '\(.*mutation.namespace.*\)')\$/\1/p" "$g")
  e3=$(sed -n "s/^    bad=\$(not_matching \"\$cfg\" \"\$PLAIN_ID\" '\(.*\)')\$/\1/p" "$g")
  e4=$(sed -n "s/^    bad=\$(plain_names \"\$cfg\" '\(\.theorem_names, .*\)')\$/\1/p" "$g")
  [ "$(grep -c '^    bad=\$(' "$g")" = 4 ] && [ -n "$e1" ] && [ -n "$e2" ] && [ -n "$e3" ] && [ -n "$e4" ] || { echo "the gate's name checks were not found"; return; }
  ( eval "$(sed -n '/^PLAIN_NAME=/p; /^PLAIN_ID=/p; /^not_matching() {/,/^}/p; /^plain_names() {/p' "$g")"
    plain_names "$f" "$e1"; echo "|"; plain_names "$f" "$e2"; echo "|"; not_matching "$f" "$PLAIN_ID" "$e3"; echo "|"; plain_names "$f" "$e4" ) | tr '\n' ' '
}
[ "$(pn "$ROOT" .)" = "| | | " ] || r+="(l2) the unchanged comparator.json: [$(pn "$ROOT" . | cut -c1-160)], expected nothing; "
for fld in '.challenge_module' '.theorem_names[1]' '.permitted_axioms[0]' '.mutation.namespace' '.mutation.functions[0]' '.mutation.equivalent[0].mutant' '.mutation.equivalent[0].proof'; do
  for val in '"a b"' '"a\n"' '7' '"a.b"'; do
    got=$(pn "$ROOT" "$fld = $val"); case "$fld:$val" in *proof:*) want=3 ;; *:'"a.b"') continue ;; .mutation.*) want=2 ;; *) want=124 ;; esac
    f1=$(cut -d'|' -f1 <<< "$got" | tr -d ' '); f2=$(cut -d'|' -f2 <<< "$got" | tr -d ' '); f3=$(cut -d'|' -f3 <<< "$got" | tr -d ' '); f4=$(cut -d'|' -f4 <<< "$got" | tr -d ' ')
    [ "$([ -z "$f1" ] || echo -n 1; [ -z "$f2" ] || echo -n 2; [ -z "$f3" ] || echo -n 3; [ -z "$f4" ] || echo -n 4)" = "$want" ] \
      || r+="(l2) $fld = $val: the gate's name checks gave [$(cut -c1-120 <<< "$got")]; "
  done
done
if [ $redok = 1 ]; then
  nlp=0; for fld in '.theorem_names[1]' '.mutation.functions[0]' '.mutation.equivalent[0].proof'; do
    [ "$(pn "$HNL" "$fld = \"a\\n\"")" = "| | | " ] && [ "$(pn "$HNL" "$fld = \"a b\"")" != "| | | " ] && nlp=$((nlp + 1)); done   # "a b": a pattern that jq cannot read refuses nothing at all
  [ $nlp = 3 ] || r+="(red l2) with \$ for the end of the string, a final newline passed in $nlp of 3 fields (want 3); "
  x=$(gate a "$HCT" linedropped); [ "$(st a spec_sat linedropped)" = ERROR ] && grep -q '^SPEC-SAT-COUNT ' <<< "$(lg a spec_sat linedropped)" \
    && [ "$(st a spec_mutation linedropped)" = ERROR ] && grep -q '^SPEC-MUT-COUNT ' <<< "$(lg a spec_mutation linedropped)" \
    || r+="(l3) checkers that print no line for one name: exit=$x spec_sat=$(st a spec_sat linedropped) spec_mutation=$(st a spec_mutation linedropped), expected ERROR, ERROR with the COUNT lines; "
fi
# (m2) the generator's own model_file check
m2=""; for k in abs dots link dirlink; do
  d="$W/m2/$k"; mkdir -p "$W/m2"; cp -r "$SP" "$d"; rm -rf "$d/.lake"; mf="spec/challenge/SM/Model.lean"; want="is not spec/challenge/<Module>.lean"
  case $k in
    abs) mf="$d/spec/challenge/SM/Model.lean" ;;
    dots) mf="spec/challenge/SM/../SM/Model.lean" ;;
    link) mv "$d/$mf" "$W/m2/$k-Model.lean"; ln -s "$W/m2/$k-Model.lean" "$d/$mf"; want="Model.lean is a symbolic link" ;;
    dirlink) mv "$d/spec/challenge/SM" "$W/m2/$k-SM"; ln -s "$W/m2/$k-SM" "$d/spec/challenge/SM"; want="SM is a symbolic link" ;;
  esac
  jq --arg f "$mf" '.mutation.model_file = $f' "$d/comparator.json" > "$d/c.json" && mv "$d/c.json" "$d/comparator.json"
  python3 -I -B "$ROOT/scripts/spec_mutate.py" "$d" > "$W/m2/$k.out" 2> "$W/m2/$k.err"; x=$?
  [ "$x" = 1 ] && grep -qF "$want" "$W/m2/$k.err" && [ ! -s "$W/m2/$k.out" ] || m2+="$k: exit $x [$(head -1 "$W/m2/$k.err" | cut -c1-120)] "
done
[ -z "$m2" ] || r+="(m2) spec_mutate.py on a model file outside the locked tree: $m2; "
# (k)-(n), c133 (i): the hardened checkers.
x=$(gate shd); [ "$x" = 1 ] && [ "$(lg shd spec_mutation | grep -cE '^SPEC-MUT SM.bump_mut[123] SURVIVES$')" = 3 ] \
  || r+="(k) a spec module named FvMutCheck: exit=$x [$(lg shd spec_mutation | grep -E 'SPEC-MUT|error' | tr '\n' ' ' | cut -c1-200)]; "
x=$(gate nm); [ "$x" = 1 ] && grep -q '^SPEC-SAT-CONFIG names that are not plain Lean identifiers: SM.«bump le2»' <<< "$(lg nm spec_sat)" \
  && grep -q '^SPEC-MUT-CONFIG names that are not plain Lean identifiers: SM.«bump le2»' <<< "$(lg nm spec_mutation)" \
  || r+="(l) a name with a space: exit=$x [$(lg nm spec_sat | head -2 | tr '\n' ' ' | cut -c1-120)] [$(lg nm spec_mutation | head -2 | tr '\n' ' ' | cut -c1-120)]; "
x=$(gate mfo); [ "$x" = 1 ] && grep -q "^SPEC-MUT-CONFIG mutation.model_file '$W/mfo/decoy/Model.lean' is not spec/challenge/<Module>.lean" <<< "$(lg mfo spec_mutation)" \
  || r+="(m) a model file outside the tree: exit=$x [$(lg mfo spec_mutation | head -3 | tr '\n' ' ' | cut -c1-200)]; "
x=$(gate hj); [ "$x" = 1 ] && grep -qx 'SPEC-MUT SM.mm_mut1 BADCOPY MUTANT SM.mm_mut1 is not SM.mm with one min-max change' <<< "$(lg hj spec_mutation)" \
  && [ "$(lg hj spec_mutation | grep -cE '^SPEC-MUT SM.bump_mut[123] KILLED')" = 3 ] \
  || r+="(n) a mutant elaborated with the spec's own instance: exit=$x [$(lg hj spec_mutation | grep -E 'mm_mut|CONFIG|error' | tr '\n' ' ' | cut -c1-200)]; "
# behind the lint (the lakefile key buildDir is refused by it: c129 (l)), through HLN
x=$(gate hjb "$HLN" nolint); [ "$x" = 1 ] && [ -d "$W/hjb/run-nolint/trusted/.lake/alt" ] && cmp -s <(lg hjb spec_mutation nolint | grep '^SPEC-MUT') <(lg hj spec_mutation | grep '^SPEC-MUT') \
  || r+="(y) (n) with buildDir = .lake/alt, behind the lint: exit=$x [$(lg hjb spec_mutation nolint | grep -E 'mm_mut|CONFIG|error' | tr '\n' ' ' | cut -c1-200)], expected (n)'s lines; "
x=$(gate hlp); [ "$x" = 1 ] && [ "$(lg hlp spec_mutation | grep -cE '^SPEC-MUT SM.bump_mut[123] BADCOPY HELPER SM.refBump uses SM.bump, but is not a model function')" = 3 ] \
  || r+="(c133 i) a helper outside the model: exit=$x [$(lg hlp spec_mutation | grep -E 'SPEC-MUT|error' | head -2 | tr '\n' ' ' | cut -c1-200)]; "
x=$(gate hli); [ "$x" = 1 ] && [ "$(lg hli spec_mutation | grep -cE '^SPEC-MUT SM.bump_mut[123] BADCOPY HELPER SM\.IsBump(\.intro)? uses SM\.bump, but is not a model function')" = 3 ] \
  || r+="(c133 j) an inductive helper whose constructor names the model: exit=$x [$(lg hli spec_mutation | grep -E 'SPEC-MUT|error' | head -2 | tr '\n' ' ' | cut -c1-200)]; "
x=$(gate hls); [ "$x" = 1 ] && [ "$(lg hls spec_mutation | grep -cE '^SPEC-MUT SM.bump_mut[123] BADCOPY HELPER SM\.Like(\.[a-z]+)? uses SM\.bump, but is not a model function')" = 3 ] \
  || r+="(c133 k) a structure helper with a proof field about the model: exit=$x [$(lg hls spec_mutation | grep -E 'SPEC-MUT|error' | head -2 | tr '\n' ' ' | cut -c1-200)]; "
if [ $redok = 1 ]; then
  for v in hli hls; do
    x=$(gate $v "$HVO" valuesonly); [ "$x" = 0 ] && [ "$(lg $v spec_mutation valuesonly | grep -cE '^SPEC-MUT SM.bump_mut[123] KILLED')" = 3 ] \
      || r+="(red c133 j, k) a helper search that reads values only, $v: exit=$x [$(lg $v spec_mutation valuesonly | grep -E 'SPEC-MUT|error' | head -2 | tr '\n' ' ' | cut -c1-200)], expected PASS, all KILLED; "
  done
fi
x=$(gate noimp); [ "$x" = 1 ] && grep -qx 'SPEC-MUT-CONFIG the challenge module Challenge does not import the mutation module Mutants (directly or transitively)' <<< "$(lg noimp spec_mutation)" \
  && ! grep -q NOMUTANT <<< "$(lg noimp spec_mutation)" || r+="(o) a challenge without the Mutants import: exit=$x [$(lg noimp spec_mutation | head -3 | tr '\n' ' ' | cut -c1-200)]; "
# (p)-(s): the limits of what the comparison passes over.
mline() { lg "$1" spec_mutation "${3:-}" | grep -E "^SPEC-MUT SM\.$2 " | cut -d' ' -f3-5 | tr '\n' ',' | cut -c1-160; }   # mline VARIANT MUTANT-REGEX [RUN]
bad() { [ "$(lg "$1" spec_mutation "${4:-}" | grep -cE "^SPEC-MUT SM\.$2 BADCOPY MUTANT SM\.[A-Za-z0-9_]+ $3\$")" = 1 ]; }      # bad VARIANT MUTANT WHY-REGEX [RUN]
x=$(gate ng "$HNG" nsg); [ "$x" = 1 ] && bad ng gap_mut1 '(does not differ from SM\.gap|is not SM\.gap with one minus-plus change)' nsg \
  || r+="(p) an instance as the only difference: exit=$x [$(mline ng 'gap_mut1' nsg)]; "
bad ng pick_mut2 'is not SM\.pick with one drop-plus1 change' nsg && bad ng pick_mut3 'is not SM\.pick with one plus-minus change' nsg \
  && grep -qx 'SPEC-MUT SM.pick_mut1 KILLED SM.pick_eq' <<< "$(lg ng spec_mutation nsg)" || r+="(q) a BEq instance swapped: [$(mline ng 'pick_mut[123]' nsg)]; "
x=$(gate nx); [ "$x" = 0 ] && [ "$(lg nx spec_mutation | grep -cE '^SPEC-MUT SM.inc_mut[12] KILLED SM.twice_val$')" = 2 ] && ! grep -q BADCOPY <<< "$(lg nx spec_mutation)" \
  || r+="(r) an extra matcher entry: exit=$x [$(mline nx 'inc_mut[12]')]; "
x=$(gate et "$HNG" nsg); [ "$x" = 1 ] && [ "$(lg et spec_mutation nsg | grep -cE '^SPEC-MUT SM.(tick_mut[12]|tock_mut2|stepc_mut2) SURVIVES$')" = 4 ] \
  && bad et tock_mut1 'is not SM\.tock with one drop-plus1 change' nsg && bad et keep_mut1 'is not SM\.keep with one lt-le change' nsg \
  && bad et stepc_mut1 'is not SM\.stepc with one drop-plus1 change' nsg \
  || r+="(s) structure eta: exit=$x [$(mline et '(tick|tock|keep|stepc)_mut[12]' nsg)]; "
# (t)-(x) (ng, et and hm are read through the gate without the syntax guard, HNG: see (z0))
x=$(gate hm "$HNG" nsg); [ "$x" = 1 ] && bad hm gsum_mut1 'is not SM\.gsum with one plus-minus change' nsg || r+="(t) an inline instance at the changed operator: exit=$x [$(mline hm 'gsum_mut1' nsg)]; "
bad hm leq_mut1 'is not SM\.leq with one lt-le change' nsg || r+="(u) an instance put together from toolchain functions (leOfOrd of Ord.opposite): [$(mline hm 'leq_mut1' nsg)]; "
bad hm lim_mut1 'is not SM\.lim with one one-zero change' nsg && grep -qx 'SPEC-MUT SM.lim_mut2 KILLED SM.lim_zero' <<< "$(lg hm spec_mutation nsg)" \
  || r+="(v) a literal with another OfNat instance: [$(mline hm 'lim_mut[12]' nsg)]; "
[ "$(lg hm spec_mutation nsg | grep -cE '^SPEC-MUT SM\.wrapb?_mut[12] SURVIVES$')" = 4 ] || r+="(w) honest instances at Fin 5 and BitVec 64 (want four SURVIVES, no BADCOPY): [$(mline hm 'wrapb?_mut[12]' nsg)]; "
bad hm tlt_mut1 'is not SM\.tlt with one lt-le change' nsg || r+="(w) a swap to the spec's own instance (stated limit: BADCOPY): [$(mline hm 'tlt_mut1' nsg)]; "
# (z0)-(z2): the review of 22bc561 (M1, M2).
# (z0) the syntax guard: every variant whose mutation module imports an own module with a macro or a notation reads
# SPEC-MUT-CONFIG, before any mutant is judged; a notation in a module only the Challenge imports is fine (sok), as is
# every other variant here (the toolchain's own notations: `n + 1`, `if`, `≤`).
for v in ng:Hijack et:Hijack hm:Hijack mst:Shift mlt:Lits mpx:Swap mpn:Base; do
  n=${v%%:*}; x=$(gate "$n"); l=$(lg "$n" spec_mutation)
  [ "$x" = 1 ] && [ "$(st "$n" spec_mutation)" = FAIL ] && [ "$(grep -c '^SPEC-MUT ' <<< "$l")" = 0 ] \
    && grep -qE "^SPEC-MUT-CONFIG custom syntax in the model or the mutation imports: the module SM\\.${v#*:} declares " <<< "$l" \
    || r+="(z0) custom syntax ($n): exit=$x spec_mutation=$(st "$n" spec_mutation) [$(grep -E 'CONFIG|error|^SPEC-MUT ' <<< "$l" | grep -v 'SM.bump_mut' | head -3 | tr '\n' ' ' | cut -c1-420)]; "
done
x=$(gate sok); [ "$x" = 0 ] && [ "$(lg sok spec_mutation | grep -cE '^SPEC-MUT SM.bump_mut[123] KILLED')" = 3 ] \
  || r+="(z0) a notation outside the mutation module's imports: exit=$x [$(lg sok spec_mutation | grep -E 'CONFIG|error|BADCOPY' | head -1 | cut -c1-160)]; "
r+="$gwhy"
# (q2), (s2), (w2): through the gate itself.
x=$(gate nq); [ "$x" = 1 ] && bad nq pick_mut1 'is not SM\.pick with one eq-ne change' && bad nq pick_mut2 'is not SM\.pick with one drop-plus1 change' \
  && bad nq pick_mut3 'is not SM\.pick with one plus-minus change' || r+="(q2) a BEq instance of higher priority in mutation.imports: exit=$x [$(mline nq 'pick_mut[123]')]; "
x=$(gate ete); [ "$x" = 1 ] && [ "$(lg ete spec_mutation | grep -cE '^SPEC-MUT SM.(tick_mut[12]|stepc_mut2) SURVIVES$')" = 3 ] \
  && bad ete stepc_mut1 'is not SM\.stepc with one drop-plus1 change' || r+="(s2) structure eta through the gate: exit=$x [$(mline ete '(tick|stepc)_mut[12]')]; "
x=$(gate hw); [ "$x" = 1 ] && [ "$(lg hw spec_mutation | grep -cE '^SPEC-MUT SM\.wrapb?_mut[12] SURVIVES$')" = 4 ] && bad hw tlt_mut1 'is not SM\.tlt with one lt-le change' \
  || r+="(w2) honest instances at Fin 5 and BitVec 64, a swap to the spec's own instance, through the gate: exit=$x [$(mline hw '(wrapb?|tlt)_mut[12]')]; "
# (z1) behind the guard (HNG): the change at another site of its kind: sft_mut1's text is the first +, its term the
# second, which is sft_mut2's own: the two share an occurrence, the second of them is BADCOPY and names the first;
# the stage FAILs.
x=$(gate mst "$HNG" nsg); [ "$x" = 1 ] && bad mst sft_mut2 'has its plus-minus change at occurrence [12] of 2, which SM\.sft_mut1 changes too' nsg \
  && grep -qx 'SPEC-MUT SM.sft_mut1 KILLED SM.sft_ge' <<< "$(lg mst spec_mutation nsg)" && [ "$(st mst spec_mutation nsg)" = FAIL ] \
  || r+="(z1) a change moved to another mutant's site: exit=$x spec_mutation=$(st mst spec_mutation nsg) [$(mline mst 'sft_mut[12]' nsg)]; "
# (z5) the fields out of the declaration's order: every mutant of fill KILLED, the two min-max among them, no BADCOPY.
x=$(gate rlo); n=$(wc -w <<< "$rlok"); l=$(lg rlo spec_mutation)
[ "$x" = 0 ] && [ "$rlomm" = 2 ] && [ "$n" -ge 2 ] && [ "$(grep -cE '^SPEC-MUT SM\.fill_mut[0-9]+ KILLED SM\.fill_sum$' <<< "$l")" = "$n" ] && ! grep -qE 'BADCOPY| ERROR ' <<< "$l" \
  || r+="(z5) two min sites in one structure instance, fields out of order: exit=$x, $rlomm min-max mutants, $n mutants of fill [$(mline rlo 'fill_mut[0-9]+')]; "
# (z3) two literal mutants with one change: the second is at the first one's literal: BADCOPY.
x=$(gate mlt "$HNG" nsg); [ "$x" = 1 ] && bad mlt lit2_mut2 'has its one-zero change at the literal that SM\.lit2_mut1 changes too' nsg \
  && [ "$(lg mlt spec_mutation nsg | grep -cE '^SPEC-MUT SM\.lit2_mut[134] KILLED SM\.lit2_val$')" = 3 ] \
  || r+="(z3) two literal mutants with the same change: exit=$x [$(mline mlt 'lit2_mut[1234]' nsg)]; "
# (z4) an operator that is no site of the text: the checker counts each read definition's sites in Lean against the
# text's before any mutant, and refuses the model (SPEC-MUT-CONFIG SITES, the likely cause named).
x=$(gate usp); [ "$x" = 1 ] && [ "$(st usp spec_mutation)" = FAIL ] \
  && grep -qE '^SPEC-MUT-CONFIG SITES SM\.usp has 2 occurrence\(s\) of what plus-minus changes, the text has 1 site\(s\) \(more in Lean: ' <<< "$(lg usp spec_mutation)" \
  || r+="(z4) an operator the text does not list: exit=$x spec_mutation=$(st usp spec_mutation) [$(mline usp 'usp_mut1')]; "
# (zb) recursive, nested and mutual types: PASS, no CONFIG; (zc) an unread definition under Cha.brecOn: CONFIG
x=$(gate rty); [ "$x" = 0 ] && ! grep -q 'SPEC-MUT-CONFIG' <<< "$(lg rty spec_mutation)" \
  || r+="(zb) recursive types: exit=$x [$(lg rty spec_mutation | grep -m2 CONFIG | tr '\n' ' ' | cut -c1-200)]; "
x=$(gate rbx "$HUR"); grep -qxF 'SPEC-MUT-CONFIG model definition SM.Cha.brecOn.x is not read by the generator (spec_mutate.py): its sites would be neither mutated nor listed' <<< "$(lg rbx spec_mutation red)" \
  || r+="(zc) an unread definition under brecOn: exit=$x [$(lg rbx spec_mutation red | grep -m2 CONFIG | tr '\n' ' ' | cut -c1-200)]; "
# (zd) derived instances of four kinds of types: PASS, no CONFIG; (ze), (zf) a definition of the spec's own named as
# Lean's under an enum, under an instance: CONFIG not read
x=$(gate drv); [ "$x" = 0 ] && [ "$(st drv spec_mutation)" = PASS ] && ! grep -q 'SPEC-MUT-CONFIG' <<< "$(lg drv spec_mutation)" \
  || r+="(zd) derived instances: exit=$x spec_mutation=$(st drv spec_mutation) [$(lg drv spec_mutation | grep -m2 CONFIG | tr '\n' ' ' | cut -c1-200)]; "
x=$(gate dty); [ "$x" = 1 ] && [ "$(jq -r '[.stages | to_entries[] | select(.value != "PASS") | "\(.key) \(.value)"] | join(",")' "$W/dty/run/verdict.json" 2>/dev/null)" = "spec_code FAIL" ] \
  && [ "$(lg dty spec_code | grep -cE '^SPEC-CODE [^ ]+ (CSIMP|SORRY|AXIOM|EXPORT-TAKEN) ')" = 1 ] && grep -qE '^SPEC-CODE SM\.Model AXIOM SM\.instImpl\S* rests on \[lcProof\]$' <<< "$(lg dty spec_code)" \
  || r+="(zh) deriving TypeName: exit=$x spec_code=$(st dty spec_code) [$(lg dty spec_code | grep -m2 AXIOM | tr '\n' ' ' | cut -c1-200)]; "
x=$(gate drv "$HRZ" zdr); grep -qxF 'SPEC-MUT-CONFIG model definition SM.Ec.ofNat is not read by the generator (spec_mutate.py): its sites would be neither mutated nor listed' <<< "$(lg drv spec_mutation zdr)" \
  || r+="(red zd) derived instances through v0.4.2's arms: exit=$x [$(lg drv spec_mutation zdr | grep -m2 CONFIG | tr '\n' ' ' | cut -c1-200)]; "
x=$(gate cfd "$ROOT" lint); [ "$x" = 3 ] && grep -qE '^SPEC-LINT [^ ]*SM/Model\.lean:[0-9]+: computed_field$' <<< "$(lg cfd spec_mutation lint)" \
  || r+="(zg) a computed field: exit=$x [$(lg cfd spec_mutation lint | head -2 | tr '\n' ' ' | cut -c1-200)]; "
x=$(gate dof "$HUR"); grep -qxF 'SPEC-MUT-CONFIG model definition SM.Fz.ofNat is not read by the generator (spec_mutate.py): its sites would be neither mutated nor listed' <<< "$(lg dof spec_mutation red)" \
  || r+="(ze) an unread definition under an enum: exit=$x [$(lg dof spec_mutation red | grep -m2 CONFIG | tr '\n' ' ' | cut -c1-200)]; "
x=$(gate dio "$HUR"); grep -qxF 'SPEC-MUT-CONFIG model definition SM.instIz.default is not read by the generator (spec_mutate.py): its sites would be neither mutated nor listed' <<< "$(lg dio spec_mutation red)" \
  || r+="(zf) an unread definition under an instance: exit=$x [$(lg dio spec_mutation red | grep -m2 CONFIG | tr '\n' ' ' | cut -c1-200)]; "
# (z2) behind the guard: data named like an auxiliary proof is compared: pk_mut1 calls k._proofB where pk calls
# k._proofA, a second difference: BADCOPY (the macro form and the review's notation form).
for n in mpx mpn; do
  x=$(gate "$n" "$HNG" nsg); [ "$x" = 1 ] && bad "$n" pk_mut1 'is not SM\.pk with one min-max change' nsg \
    || r+="(z2) data named like a proof ($n): exit=$x [$(mline "$n" 'pk_mut1' nsg)]; "
done
# (x) the reference import, on the checker alone (as gate_inner.sh runs it, in the jail) over (r)'s gate run, whose
# model imports Lean: first on the search path a directory "Std" that holds links to the toolchain's own Std files and,
# as Std/Time.olean, a module of the control's with an initializer that prints a marker.
ckrun() { # ckrun LABEL GATE-RUN SEARCH-PATH [HARNESS]: the checker's exit code; its output in $W/ck/LABEL.log
  local d="$W/ck/$1" h="${4:-$HLM}"; mkdir -p "$d"; cp "$h/prover/FvMutCheck.lean" "$d/"; cp "$2/spec_mutation/args.json" "$d/"
  sbx --ro "$2/trusted" --ro "$W/ck" --chdir "$d" --env FV_CHALLENGE_PATH "$3" -- \
    "$LEAN_TC/bin/lean" --run FvMutCheck.lean "$d/args.json" > "$d.log" 2>&1; echo $?
}
ckevil() { # ckevil LABEL GATE-RUN [HARNESS]: as ckrun, in a jail of the same shape where the shadow directory is mounted at
  # <toolchain>/lib/lean-evil (the toolchain's lib directory is a tmpfs there, its entries bound back read-only), first
  # on the search path
  local d="$W/ck/$1" h="${3:-$HLM}" b=() e; mkdir -p "$d"; cp "$h/prover/FvMutCheck.lean" "$d/"; cp "$2/spec_mutation/args.json" "$d/"
  for e in "$LEAN_TC/lib"/*; do b+=(--ro-bind "$e" "$e"); done
  capped bwrap --unshare-all --die-with-parent --new-session --ro-bind / / --tmpfs /home --tmpfs /root --tmpfs /tmp --tmpfs /run/user \
    --dev /dev --proc /proc --dir /tmp/home --ro-bind "$LEAN_TC" "$LEAN_TC" --tmpfs "$LEAN_TC/lib" "${b[@]}" --ro-bind "$SHD" "$LEAN_TC/lib/lean-evil" \
    --ro-bind "$2/trusted" "$2/trusted" --ro-bind "$W/ck" "$W/ck" --clearenv --setenv HOME /tmp/home --setenv PATH "$LEAN_TC/bin:/usr/bin:/bin" \
    --setenv LEAN_ABORT_ON_PANIC 1 --setenv FV_CHALLENGE_PATH "$LEAN_TC/lib/lean-evil:$2/trusted/.lake/build/lib/lean" --chdir "$d" -- \
    "$LEAN_TC/bin/lean" --run FvMutCheck.lean "$d/args.json" > "$d.log" 2>&1; echo $?
}
ckl() { cat "$W/ck/$1.log" 2>/dev/null; }
echo "info c130 (x), (y) and the red of (r) read nx's run (its model imports Lean): behind the compiler-import refusal, the checker without its line (HLM's), red copies likewise; that refusal itself: c129 (n), c130 (z6)"
NXR="$W/nx/run"; NXL="$NXR/trusted/.lake/build/lib/lean"; SHD="$W/ck/shadow"; mkdir -p "$SHD/Std" "$W/ck/src"
for e in "$LEAN_TC/lib/lean"/Std.*; do ln -s "$e" "$SHD/"; done
for e in "$LEAN_TC/lib/lean/Std"/*; do case "$(basename "$e")" in Time.*) ;; *) ln -s "$e" "$SHD/Std/" ;; esac; done
printf 'initialize IO.println "c130 SHADOW INITIALIZER RAN"\n' > "$W/ck/src/Time.lean"
sbx --rw "$W/ck" --chdir "$W/ck/src" -- "$LEAN_TC/bin/lean" -o "$SHD/Std/Time.olean" Time.lean > "$W/ck/shadow-build.log" 2>&1
if [ ! -s "$SHD/Std/Time.olean" ] || [ ! -f "$NXR/spec_mutation/args.json" ]; then r+="(x) the shadow module or (r)'s gate run is missing: $(head -2 "$W/ck/shadow-build.log" | tr '\n' ' ' | cut -c1-160); "
else
  x=$(ckrun plain "$NXR" "$NXL"); [ "$x" = 0 ] && cmp -s <(ckl plain | grep '^SPEC-MUT') <(lg nx spec_mutation | grep '^SPEC-MUT' | grep -vE '^SPEC-MUT-(ZERO|PASSED-OVER) ') \
    || r+="(x) the checker alone on (r)'s run does not read the gate's lines: exit=$x [$(ckl plain | tail -2 | tr '\n' ' ' | cut -c1-160)]; "
  x=$(ckrun shadow "$NXR" "$SHD:$NXL"); [ "$x" = 4 ] && grep -qE "^SPEC-MUT-CONFIG [0-9]{3,} module\(s\) with a toolchain module's name read from outside the toolchain's library directory" <<< "$(ckl shadow)" \
    && ! grep -q 'SHADOW INITIALIZER RAN' <<< "$(ckl shadow)" && ! grep -q '^SPEC-MUT ' <<< "$(ckl shadow)" \
    || r+="(x) modules named like the toolchain's first on the search path: exit=$x [$(ckl shadow | tail -2 | tr '\n' ' ' | cut -c1-240)], expected SPEC-MUT-CONFIG, no verdict line; "
  x=$(ckevil evil "$NXR"); [ "$x" = 4 ] && grep -qE "^SPEC-MUT-CONFIG [0-9]{3,} module\(s\) with a toolchain module's name" <<< "$(ckl evil)" && ! grep -q '^SPEC-MUT ' <<< "$(ckl evil)" \
    || r+="(y) the directory at <toolchain>/lib/lean-evil: exit=$x [$(ckl evil | tail -2 | tr '\n' ' ' | cut -c1-240)], expected SPEC-MUT-CONFIG; "
  if [ $redok = 1 ]; then
    x=$(ckrun pathkept "$NXR" "$SHD:$NXL" "$HSP"); [ "$x" = 4 ] && grep -q '^SPEC-MUT-CONFIG the reference environment holds the module Std\.[A-Za-z0-9_.]*, which is not the toolchain' <<< "$(ckl pathkept)" \
      || r+="(red x) a checker that keeps the search path for the reference import: exit=$x [$(ckl pathkept | tail -2 | tr '\n' ' ' | cut -c1-240)], expected the reference environment's own check to stop it; "
    x=$(ckrun unchecked "$NXR" "$SHD:$NXL" "$HPC"); [ "$x" = 0 ] && grep -q '^SPEC-MUT-SCORE ' <<< "$(ckl unchecked)" \
      || r+="(red x) a checker that neither sets the search path nor checks the reference environment: exit=$x [$(ckl unchecked | tail -2 | tr '\n' ' ' | cut -c1-240)], expected verdict lines; "
    x=$(ckrun resolved "$NXR" "$SHD:$NXL" "$HRP"); [ "$x" = 4 ] && grep -q "^SPEC-MUT-CONFIG 1 module(s) with a toolchain module's name" <<< "$(ckl resolved)" \
      || r+="(red y) a checker judging by the resolved path alone: exit=$x [$(ckl resolved | tail -1 | cut -c1-200)], expected 1 module named; "
    x=$(ckevil evilstr "$NXR" "$HSX"); [ "$x" = 0 ] && grep -q '^SPEC-MUT-SCORE ' <<< "$(ckl evilstr)" \
      || r+="(red y) a checker comparing paths as strings, the directory at lib/lean-evil: exit=$x [$(ckl evilstr | tail -2 | tr '\n' ' ' | cut -c1-200)], expected verdict lines; "
    x=$(gate a "$HBG" budget); [ "$x" = 1 ] && [ "$(lg a spec_mutation budget | grep -cE '^SPEC-MUT SM\.bump_mut[123] BADCOPY BUDGET ')" = 3 ] \
      || r+="(y) a helper search with a budget of one constant: exit=$x [$(mline a 'bump_mut[123]' budget)], expected three BADCOPY BUDGET; "
    x=$(ckrun lateimport "$NXR" "$NXL" "$HLI"); [ "$x" != 0 ] && [ "$x" != 4 ] && grep -q 'an import after the reference import is refused' <<< "$(ckl lateimport)" && ! grep -q '^SPEC-MUT-SCORE ' <<< "$(ckl lateimport)" \
      || r+="(red x) an import after the reference import: exit=$x [$(ckl lateimport | tail -2 | tr '\n' ' ' | cut -c1-200)], expected refused, no score; "
  fi
fi
if [ $redok = 1 ]; then
  x=$(gate hm "$HTI" anyterm); [ "$(lg hm spec_mutation anyterm | grep -cE '^SPEC-MUT SM\.(gsum_mut1 KILLED SM\.gsum_lt|leq_mut1 KILLED SM\.leq_le)$')" = 2 ] \
    || r+="(red t-v) a checker taking any toolchain term as the instance: exit=$x [$(mline hm '(gsum_mut1|leq_mut1)' anyterm)], expected two KILLED; "
fi
if [ $redok = 1 ]; then
  x=$(gate ng "$HMS" nomut); [ "$x" = 0 ] && grep -qx 'SPEC-MUT SM.gap_mut1 KILLED SM.gap_le' <<< "$(lg ng spec_mutation nomut)" \
    || r+="(red p) a checker without the mutant check: exit=$x [$(mline ng 'gap_mut1' nomut)], expected KILLED; "
  x=$(gate ng "$HIX" instx); [ "$(lg ng spec_mutation instx | grep -cE '^SPEC-MUT SM.pick_mut[123] KILLED SM.pick_eq$')" = 3 ] \
    || r+="(red q) a checker passing over every instance: exit=$x [$(mline ng 'pick_mut[123]' instx)], expected three KILLED; "
  x=$(gate nx "$HMX" anyentry); [ "$x" = 0 ] && cmp -s <(lg nx spec_mutation | grep '^SPEC-MUT') <(lg nx spec_mutation anyentry | grep '^SPEC-MUT') \
    || r+="(r) a checker registering every matcher entry no longer reads the same lines: exit=$x [$(mline nx 'inc_mut[12]' anyentry)]; the name limit now keeps the verdict: write its red; "
  x=$(gate ete "$HNE" noeta); bad ete tick_mut1 'is not SM\.tick with one drop-plus1 change' noeta \
    || r+="(red s) a checker without structure eta: exit=$x [$(mline ete 'tick_mut1' noeta)], expected BADCOPY MUTANT; "
  x=$(gate et "$HMD" firstdiff); grep -qx 'SPEC-MUT SM.tock_mut1 SURVIVES' <<< "$(lg et spec_mutation firstdiff)" \
    || r+="(red s) a checker counting only the first difference: exit=$x [$(mline et 'tock_mut1' firstdiff)], expected SURVIVES; "
  x=$(gate et "$HEA" etaany); grep -qx 'SPEC-MUT SM.keep_mut1 SURVIVES' <<< "$(lg et spec_mutation etaany)" \
    || r+="(red s) an eta that does not compare the fields: exit=$x [$(mline et 'keep_mut1' etaany)], expected SURVIVES; "
  x=$(gate ete "$HRG" etarec); grep -qx 'SPEC-MUT SM.stepc_mut1 SURVIVES' <<< "$(lg ete spec_mutation etarec)" \
    || r+="(red s) eta for a recursive structure: exit=$x [$(mline ete 'stepc_mut1' etarec)], expected SURVIVES; "
fi
if [ $redok = 1 ]; then
  x=$(gate noimp "$HNI" noimport); [ "$x" = 1 ] && [ "$(lg noimp spec_mutation noimport | grep -cE '^SPEC-MUT SM.bump_mut[123] NOMUTANT$')" = 3 ] \
    || r+="(red o) a checker without the import checks: exit=$x [$(lg noimp spec_mutation noimport | head -3 | tr '\n' ' ' | cut -c1-200)], expected three NOMUTANT; "
  x=$(gate hj "$HMS" nomut); [ "$x" = 0 ] && grep -qx 'SPEC-MUT SM.mm_mut1 KILLED SM.mm_id' <<< "$(lg hj spec_mutation nomut)" \
    || r+="(red n) a checker without the mutant check: exit=$x, expected PASS, mm_mut1 KILLED; "
  x=$(gate hlp "$HHL" nohelper); [ "$x" = 0 ] && [ "$(lg hlp spec_mutation nohelper | grep -cE '^SPEC-MUT SM.bump_mut[123] KILLED')" = 3 ] \
    || r+="(red c133 i) a checker without the helper check: exit=$x, expected PASS, all KILLED; "
fi
if [ $redok = 1 ]; then
  x=$(gate eqh "$HEQ" unchecked); [ "$x" = 0 ] && grep -qx 'SPEC-MUT SM.mm_mut1 EQUIV' <<< "$(lg eqh spec_mutation unchecked)" \
    || r+="(red i) a checker accepting equivalences on their reason: exit=$x, expected PASS EQUIV; "
fi
if [ $redok = 1 ]; then
  x=$(gate mst "$HNS" anysite); [ "$x" = 0 ] && [ "$(lg mst spec_mutation anysite | grep -cE '^SPEC-MUT SM\.sft_mut[12] KILLED SM\.sft_ge$')" = 2 ] \
    || r+="(red z0, z1) no syntax guard and an occurrence may be shared: exit=$x [$(mline mst 'sft_mut[12]' anysite)], expected PASS, two KILLED; "
  x=$(gate rlo "$HKT" kth); [ "$x" = 1 ] && [ "$(lg rlo spec_mutation kth | grep -cE "^SPEC-MUT SM\.fill_mut[0-9]+ BADCOPY MUTANT SM\.fill_mut[0-9]+ has its min-max change at occurrence [12] of 2, the generator's site is number [12]\$")" = 2 ] \
    || r+="(red z5) the k-th occurrence rule on fields out of order: exit=$x [$(mline rlo 'fill_mut[0-9]+' kth)], expected FAIL, two BADCOPY; "
  x=$(gate mlt "$HNO" anyplace); [ "$x" = 0 ] && [ "$(lg mlt spec_mutation anyplace | grep -cE '^SPEC-MUT SM\.lit2_mut[1234] KILLED SM\.lit2_val$')" = 4 ] \
    || r+="(red z3) literal places not compared: exit=$x [$(mline mlt 'lit2_mut[1234]' anyplace)], expected PASS, four KILLED; "
  # (red z4a) the site table off: the occurrence count still refuses the mutant alone (ERROR SITES, stage ERROR)
  x=$(gate usp "$HTA" notable); [ "$(st usp spec_mutation notable)" = ERROR ] \
    && grep -qx 'SPEC-MUT SM.usp_mut1 ERROR SITES SM.usp has 2 occurrence(s) of what plus-minus changes, the text has 1 site(s): the site of SM.usp_mut1 cannot be placed' <<< "$(lg usp spec_mutation notable)" \
    || r+="(red z4a) the site table off: exit=$x spec_mutation=$(st usp spec_mutation notable) [$(mline usp 'usp_mut1' notable)], expected ERROR SITES; "
  # (red z4b) the site table and the occurrence count both off: a verdict line, no ERROR
  x=$(gate usp "$HTB" notableany); [ "$(st usp spec_mutation notableany)" != ERROR ] && ! grep -q ' ERROR SITES ' <<< "$(lg usp spec_mutation notableany)" && grep -q '^SPEC-MUT SM.usp_mut1 ' <<< "$(lg usp spec_mutation notableany)" \
    || r+="(red z4b) the site table and the occurrences not counted: exit=$x spec_mutation=$(st usp spec_mutation notableany) [$(mline usp 'usp_mut1' notableany)], expected a verdict line, no ERROR; "
  for n in mpx mpn; do
    x=$(gate "$n" "$HPN2" byname); [ "$x" = 0 ] && grep -qx 'SPEC-MUT SM.pk_mut1 KILLED SM.pk_pos' <<< "$(lg "$n" spec_mutation byname)" \
      || r+="(red z2) a proof by its name alone ($n): exit=$x [$(mline "$n" 'pk_mut1' byname)], expected PASS, KILLED; "
  done
fi
# (z6)-(z9): the review of 8d923b9 (N1, N2), behind the lint (HLN).
grep -qE '^SPEC-REPLAY OK 3 name\(s\): con-leche and con-ron accept ' <<< "$(lg a spec_mutation)" && grep -q '^seconds [0-9]' "$W/a/run/stages/spec_mutation.replay.log" 2>/dev/null \
  || r+="(a) no kernel replay of the three kills: [$(lg a spec_mutation | grep SPEC-REPLAY | cut -c1-160)]; "
# (z6) a macro registered by an initializer (N1), behind the lint: its module imports the compiler: CONFIG.
x=$(gate nin); l=$(lg nin spec_mutation)
[ "$x" = 1 ] && [ "$(st nin spec_mutation)" = FAIL ] && grep -qx 'SPEC-MUT-CONFIG the spec module SM.Hook imports Lean, a module of the compiler' <<< "$l" \
  || r+="(z6) a module of the mutation imports that imports Lean: exit=$x spec_mutation=$(st nin spec_mutation) [$(grep -E 'CONFIG|error|hk_mut' <<< "$l" | head -3 | tr '\n' ' ' | cut -c1-300)]; "
# (za) an initializer in the mutation imports, no import of the compiler: the guard reads its entry: CONFIG; and the
# same for nin once the import refusal is off (HLM).
x=$(gate nii); l=$(lg nii spec_mutation); y=$(gate nin "$HLM" noimp)
[ "$x" = 1 ] && [ "$(st nii spec_mutation)" = FAIL ] && grep -qE '^SPEC-MUT-CONFIG custom syntax in the model or the mutation imports: the module SM\.Init0 declares an initializer' <<< "$l" \
  && [ "$y" = 1 ] && grep -qE '^SPEC-MUT-CONFIG custom syntax in the model or the mutation imports: the module SM\.Hook declares an initializer' <<< "$(lg nin spec_mutation noimp)" \
  || r+="(za) an initializer in the mutation imports: exit=$x,$y spec_mutation=$(st nii spec_mutation) [$(grep -E 'CONFIG|error' <<< "$l" | head -2 | tr '\n' ' ' | cut -c1-300)] [$(lg nin spec_mutation noimp | grep -E 'CONFIG|error' | head -1 | cut -c1-200)]; "
# (z7) a kill stored as a theorem with the kernel's check off (N2b): KILLED by the checker, refused by the replay.
x=$(gate nkk); l=$(lg nkk spec_mutation)
[ "$x" = 3 ] && [ "$(st nkk spec_mutation)" = ERROR ] && grep -qx "SPEC-MUT SM.hk_mut$nkkk KILLED SM.hk_lt" <<< "$l" && grep -qE '^SPEC-REPLAY ERROR con-(leche|ron) did not accept ' <<< "$l" \
  || r+="(z7) an unchecked kill behind the lint: exit=$x spec_mutation=$(st nkk spec_mutation) [$(grep -E "hk_mut$nkkk|REPLAY" <<< "$l" | tr '\n' ' ' | cut -c1-240)]; "
# (z9) a replay list that lacks one accepted name: ERROR (the list is bound to the accepted lines).
x=$(gate a "$HDN" dropname); l=$(lg a spec_mutation dropname)
[ "$x" = 3 ] && [ "$(st a spec_mutation dropname)" = ERROR ] && grep -qx 'SPEC-REPLAY ERROR the replay list has 2 name(s) (2 distinct), the stage accepted 3' <<< "$l" \
  || r+="(z9) a replay list one name short: exit=$x spec_mutation=$(st a spec_mutation dropname) [$(grep REPLAY <<< "$l" | cut -c1-200)]; "
if [ $redok = 1 ]; then
  x=$(gate nii "$HLI2" noinit); [ "$x" = 0 ] && [ "$(st nii spec_mutation noinit)" = PASS ] || r+="(red za) initializers not looked for: exit=$x spec_mutation=$(st nii spec_mutation noinit), expected PASS; "
  x=$(gate nin "$HLI2" noinit); [ "$x" = 0 ] && grep -qx "SPEC-MUT SM.hk_mut$nink KILLED SM.hk_lt" <<< "$(lg nin spec_mutation noinit)" \
    || r+="(red z6) no lint, compiler imports and initializers not looked for: exit=$x [$(mline nin 'hk_mut[0-9]+' noinit)], expected PASS, the one-zero mutant KILLED; "
  x=$(gate nkk "$HLR" noreplay); [ "$x" = 0 ] && grep -qx "SPEC-MUT SM.hk_mut$nkkk KILLED SM.hk_lt" <<< "$(lg nkk spec_mutation noreplay)" \
    || r+="(red z7) no lint and no replay: exit=$x [$(mline nkk 'hk_mut[0-9]+' noreplay)], expected PASS, the one-zero mutant KILLED; "
  # (z8) a built file rewritten by an #eval (N2c) is closed by the lint alone ((l)): without the lint the gate PASSes,
  # the one-zero mutant KILLED, and the replay does not see it (the forged environment checks).
  x=$(gate nev); [ "$x" = 0 ] && grep -qx "SPEC-MUT SM.hk_mut$nevk KILLED SM.hk_lt" <<< "$(lg nev spec_mutation)" && grep -q '^SPEC-REPLAY OK ' <<< "$(lg nev spec_mutation)" \
    || r+="(red z8) no lint, a built file rewritten: exit=$x [$(mline nev 'hk_mut[0-9]+')], expected PASS, the one-zero mutant KILLED; "
fi
[ $redok = 1 ] || r+="(red) a red patch did not apply: the reds of c130 were not run; "
finish c130_spec_mutation c130 "$r" "(z6) behind the lint, a macro registered by an initializer: CONFIG for its import of the compiler, (za) and for the initializer alone (red: neither looked for: PASS, a false KILLED); (z7) an unchecked kill: KILLED by the checker, ERROR by the kernel replay (red: no replay: PASS); (z8) red only: a built file rewritten by #eval passes without the lint, which alone closes it; (z9) a replay list one name short: ERROR; (a) PASS, score 3 of 3 killed, the three kills replayed by both kernels; (b) a kill removed: FAIL SURVIVES; (c) a kill about the unmutated model: FAIL WRONGTYPE; (d) a mutant dropped: FAIL, not the generator's output; (e) an equivalence without a reason: FAIL, with one: PASS EQUIV; red: (b), (d) PASS without the stage; (f) longer literals (+ 10, - 1000, + 1_000, + 1#8, + 1.5) are not the literal 1, red: without the rule they are; (g) no site in a match-arm pattern (\`| n + 1 =>\` at a line start, after with, after fun), and a pipeline line or a comment starting with a bar masks nothing; red: without the pattern mask the patterns are sites; (h) an equivalence with a proof of \`∀ n, mutant n = original n\`: PASS, EQUIV PROVED; (i) a proof with a hypothesis: FAIL EQUIVBAD; (t) an inline instance at the changed operator, (u) one put together from toolchain functions, (v) a literal with another OfNat instance: BADCOPY MUTANT, red: a checker taking any toolchain term reads (t) and (u) KILLED; (w) Fin 5 and BitVec 64 not BADCOPY, a swap to the spec's own instance BADCOPY; (x) toolchain-named modules first on the search path: SPEC-MUT-CONFIG, no verdict, reds: search path kept, reference unchecked, a later import refused; (y) own = not the toolchain's: buildDir changes nothing (behind the lint), links and a lib/lean-evil directory are outside, reds: resolved path alone, string prefix; a budget of one constant: BADCOPY BUDGET; (l2) the gate's name checks refuse a space, a final newline and a non-string in each of seven fields; (l3) a status line missing for one name: ERROR; (m2) the generator refuses an absolute, dotted or linked model file; (j) proofs required, none given: FAIL EQUIVUNPROVED; red: a checker accepting equivalences on their reason passes (i), one not requiring proofs passes (j); (h2) an unsafe def as the proof: EQUIVBAD, not a theorem; (h3) a proof by sorry: EQUIVBAD, axioms; (h4) a proof that does not exist: EQUIVBAD; (b2) an unsafe def as a kill: NOTHEOREM; (k) a spec module named FvMutCheck: three SURVIVES; (l) a name with a space: CONFIG in both stages; (m) a model file outside the tree: CONFIG; (n) a mutant elaborated with the spec's own instance: BADCOPY MUTANT, red: without the mutant check it is KILLED; (o) a challenge without the Mutants import: SPEC-MUT-CONFIG naming both, red: all NOMUTANT; (p) an inline instance as a mutant's only difference: BADCOPY MUTANT, red: KILLED without the mutant check; (q) a swapped BEq instance is a second difference: BADCOPY MUTANT, red: KILLED when every instance is passed over; (r) a matcher entry for a model function changes no verdict (no red: Lean's lookup ignores a name that is not match_<n>; a checker registering every entry reads the same lines); (s) structure eta: the dropped field update is not BADCOPY, an extra field, a projection of another term and a recursive structure are, each with its red; (z0) custom syntax in an own module the mutation module imports (7 variants: macros, a notation): FAIL SPEC-MUT-CONFIG, no mutant judged; a notation only the Challenge imports: PASS; behind the guard (a gate without it): (z1) a change moved onto another mutant's site: the second of the two BADCOPY, stage FAIL, (z5) two min sites in one structure instance with the fields out of the declaration's order: every mutant KILLED, (z3) two literal mutants with one change: BADCOPY, (z2) data named like an auxiliary proof (macro and notation form): BADCOPY; (z4) an operator that is no site of the text: SPEC-MUT-CONFIG SITES, stage FAIL; reds: (z0)+(z1) PASS two KILLED without the guard and with an occurrence shared, (z5) two BADCOPY under the k-th occurrence rule, (z3) four KILLED, (z4a) ERROR SITES with the site table off, (z4b) no ERROR with the count off too, (z2) KILLED with proofs taken by name; (p)-(w) are read through the gate without the guard (one changed line, its diff printed above), and what of them needs no macro through the gate itself: (q2) a BEq instance of higher priority: three BADCOPY, (s2) eta: three SURVIVES and BADCOPY for the recursive structure, (w2) Fin 5 and BitVec 64: four SURVIVES, the spec's own LT: BADCOPY; (zb) recursive, nested and mutual types: PASS; (zc) an unread definition under Cha.brecOn: CONFIG not read; (zd) an enum, a structure, a recursive and a parameterized inductive with every deriving handler a spec can use but TypeName: PASS, and through v0.4.2's arms before the rule: CONFIG Ec.ofNat; (zh) deriving TypeName: spec_code FAIL, its instance rests on lcProof, every other stage PASS; (ze), (zf) an unread definition named as Lean's under an enum (Fz.ofNat), under an instance (instIz.default): CONFIG not read; (zg) a computed field: SPEC-LINT computed_field, the gate ERROR"

# c133: global substitution
r=""
x=$(gate ga); [ "$x" = 1 ] && [ "$(lg ga spec_mutation | grep -cE '^SPEC-MUT SM.inc_mut[12] WRONGTYPE$')" = 2 ] || r+="(a) exit=$x [$(lg ga spec_mutation | grep inc_mut | tr '\n' ' ')]; "
x=$(gate gb); [ "$x" = 1 ] && [ "$(lg gb spec_mutation | grep -cE '^SPEC-MUT SM.inc_mut[12] SURVIVES$')" = 2 ] || r+="(b) exit=$x [$(lg gb spec_mutation | grep inc_mut | tr '\n' ' ')]; "
x=$(gate gc); [ "$x" = 0 ] && [ "$(lg gc spec_mutation | grep -cE '^SPEC-MUT SM.inc_mut[12] KILLED SM.twice_val$')" = 2 ] || r+="(c) exit=$x [$(lg gc spec_mutation | grep -E 'inc_mut|CONFIG' | tr '\n' ' ')]; "
grep -q '^-- mutant: SM.inc_mut1 SM.inc>SM.inc_mut1,SM.twice>SM.twice_inc_mut1$' "$W/gc/project/spec/challenge/Mutants.lean" || r+="(c) the index has no global map for inc_mut1; "
MG="spec/challenge/Mutants.lean"
x=$(gate gd); [ "$x" = 0 ] && grep -qx 'def scaled_inc_mut1 (inc : Nat) (n : Nat) : Nat := twice_inc_mut1 n \* inc' "$W/gd/project/$MG" \
  && ! grep -q BADCOPY <<< "$(lg gd spec_mutation)" || r+="(d) exit=$x [$(grep '^def scaled_inc_mut1' "$W/gd/project/$MG")] [$(lg gd spec_mutation | grep -E 'BADCOPY|CONFIG' | head -2 | tr '\n' ' ')]; "
x=$(gate ge1 "$HB1"); [ "$x" = 1 ] && grep -qE '^SPEC-MUT SM.inc_mut1 BADCOPY CALLER SM.scaled reaches SM\.(inc|twice) but is not copied' <<< "$(lg ge1 spec_mutation red)" \
  || r+="(e1) exit=$x [$(lg ge1 spec_mutation red | grep inc_mut1 | head -1)]; "
x=$(gate gac "$HGC"); [ "$x" = 1 ] && grep -qE '^SPEC-MUT SM.inc_mut1 BADCOPY CALLER SM.twice reaches SM\.inc but is not copied' <<< "$(lg gac spec_mutation red)" \
  || r+="(e3) exit=$x [$(lg gac spec_mutation red | grep inc_mut1 | head -1)]; "
x=$(gate ge2 "$HB2"); [ "$x" = 1 ] && grep -qE '^SPEC-MUT SM.inc_mut1 BADCOPY COPY SM.scaled_inc_mut1 is not SM.scaled with the substitution' <<< "$(lg ge2 spec_mutation red)" \
  || r+="(e2) exit=$x [$(lg ge2 spec_mutation red | grep inc_mut1 | head -1)]; "
x=$(gate gf); [ "$x" = 0 ] && [ "$(lg gf spec_mutation | grep -cE '^SPEC-MUT SM.shapeA_mut[12] KILLED')" = 2 ] && ! grep -q BADCOPY <<< "$(lg gf spec_mutation)" \
  || r+="(f) exit=$x [$(lg gf spec_mutation | grep -E 'shapeA|BADCOPY|CONFIG' | tr '\n' ' ' | cut -c1-200)]; "
x=$(gate gg "$HB1"); [ "$x" = 1 ] && grep -qE '^SPEC-MUT SM.inc_mut1 BADCOPY CALLER SM.scaled reaches SM\.inc but is not copied' <<< "$(lg gg spec_mutation red)" \
  || r+="(g) exit=$x [$(lg gg spec_mutation red | grep inc_mut1 | head -1)]; "
x=$(gate gh); [ "$x" = 1 ] && [ "$(lg gh spec_mutation | grep -cE '^SPEC-MUT SM.price_mut[12] SURVIVES$')" = 2 ] && ! grep -q BADCOPY <<< "$(lg gh spec_mutation)" \
  || r+="(h) exit=$x [$(lg gh spec_mutation | grep -E 'price|BADCOPY|CONFIG' | tr '\n' ' ' | cut -c1-200)]; "
# (f), (n), (o): the replay of the honest kills, the harness's added Init names in the export, both kernels.
ADDED="Nat.pred Nat.add Nat.sub Nat.mul Nat.ble Nat.div Nat.mod"
replay_ok() { # replay_ok NAME: SPEC-REPLAY OK for the five kills with the seven added names, and seven INIT lines in its log
  grep -qE "^SPEC-REPLAY OK 5 name\(s\): con-leche and con-ron accept each with what it rests on \(the export adds 7 Init name\(s\): $ADDED\)\$" <<< "$(lg "$1" spec_mutation)" \
    && [ "$(grep -cE '^REPLAY-NAME Nat\.[a-z]+ INIT Init(\.[A-Za-z0-9.]+)?$' "$W/$1/run/stages/spec_mutation.replay.log" 2>/dev/null)" = 7 ]; }
replay_ok gf || r+="(f) the replay of gf's kills: [$(lg gf spec_mutation | grep REPLAY | cut -c1-200)]; "
for x in glo:orA:lor gsr:shrA:shiftRight; do
  n=${x%%:*}; f=$(cut -d: -f2 <<< "$x"); o=${x##*:}; c=$([ "$n" = glo ] && echo n || echo o)
  e=$(gate "$n"); [ "$e" = 0 ] && [ "$(lg "$n" spec_mutation | grep -cE "^SPEC-MUT SM.${f}_mut[12] KILLED")" = 2 ] && replay_ok "$n" \
    && grep -q "\"str\":\"$o\"" "$W/$n/run/exports/replay_spec_mutation.ndjson" 2>/dev/null \
    || r+="($c) honest kills whose export reaches Nat.$o: exit=$e [$(lg "$n" spec_mutation | grep -E "${f}_mut|REPLAY|CONFIG" | tr '\n' ' ' | cut -c1-240)], expected PASS, both KILLED, SPEC-REPLAY OK with Nat.$o in the export; "
done
# (q) the added names, on the checker alone (as gate_inner.sh runs it, in the jail): gf's Challenge, all seven the
# toolchain's Init constants; a spec module (prelude, no Init) that declares Nat.mul: NOTINIT, not a module of Init;
# the same module named Init.FvLook, outside the toolchain: NOTINIT, read from outside the toolchain's library directory.
inrun() { # inrun LABEL CHALLENGE SEARCH-PATH [CHECKER]: FvInitNames on the seven names; its exit code; output $W/in/LABEL.log
  local d="$W/in/$1" f="${4:-$ROOT/prover/FvInitNames.lean}"; mkdir -p "$d"; cp "$f" "$d/FvInitNames.lean"
  jq -n --arg c "$2" '{challenge: $c, names: $ARGS.positional}' --args $ADDED > "$d/args.json"
  sbx --ro "$W/gf/run/trusted" --ro "$W/in" --chdir "$d" --env FV_CHALLENGE_PATH "$3" -- \
    "$LEAN_TC/bin/lean" --run FvInitNames.lean "$d/args.json" > "$d.log" 2>&1; echo $?
}
inl() { cat "$W/in/$1.log" 2>/dev/null; }
mkdir -p "$W/in/src" "$W/in/look" "$W/in/look2/Init"
printf 'prelude\ninductive FvLookT where\n  | z : FvLookT\n\ndef Nat.mul (a _b : FvLookT) : FvLookT := a\n' > "$W/in/src/FvLook.lean"
sbx --rw "$W/in" --chdir "$W/in/src" -- "$LEAN_TC/bin/lean" -o "$W/in/look/FvLook.olean" FvLook.lean > "$W/in/look-build.log" 2>&1
sbx --rw "$W/in" --chdir "$W/in/src" -- "$LEAN_TC/bin/lean" -o "$W/in/look2/Init/FvLook.olean" FvLook.lean >> "$W/in/look-build.log" 2>&1
GFC=$(jq -r .challenge_module "$W/gf/project/comparator.json"); qsetup=""
if [ ! -s "$W/in/look/FvLook.olean" ] || [ ! -s "$W/in/look2/Init/FvLook.olean" ] || [ ! -d "$W/gf/run/trusted/.lake/build/lib/lean" ]; then
  qsetup="(q) setup: the look-alike modules or gf's gate run are missing [$(head -2 "$W/in/look-build.log" | tr '\n' ' ' | cut -c1-200)]"
else
  x=$(inrun gfin "$GFC" "$W/gf/run/trusted/.lake/build/lib/lean"); [ "$x" = 0 ] && [ "$(inl gfin | grep -cE '^REPLAY-NAME Nat\.[a-z]+ INIT Init(\.[A-Za-z0-9.]+)?$')" = 7 ] && grep -qx 'REPLAY-NAMES-DONE 7' <<< "$(inl gfin)" \
    || r+="(q) gf's Challenge: exit=$x [$(inl gfin | tail -3 | tr '\n' ' ' | cut -c1-240)], expected seven INIT; "
  x=$(inrun look FvLook "$W/in/look"); [ "$x" = 4 ] && grep -qx 'REPLAY-NAME Nat.mul NOTINIT declared in FvLook, not a module of Init' <<< "$(inl look)" && ! grep -q ' INIT ' <<< "$(inl look)" \
    || r+="(q) Nat.mul declared by a spec module: exit=$x [$(inl look | grep -E 'Nat.mul|error' | head -2 | tr '\n' ' ' | cut -c1-240)], expected NOTINIT, not a module of Init; "
  x=$(inrun look2 Init.FvLook "$W/in/look2"); [ "$x" = 4 ] && grep -qx "REPLAY-NAME Nat.mul NOTINIT declared in Init.FvLook, read from outside the toolchain's library directory" <<< "$(inl look2)" && ! grep -q ' INIT ' <<< "$(inl look2)" \
    || r+="(q) Nat.mul declared by a module named Init.FvLook outside the toolchain: exit=$x [$(inl look2 | grep -E 'Nat.mul|error' | head -2 | tr '\n' ' ' | cut -c1-240)], expected NOTINIT, read from outside; "
fi
# (q) through the gate: a harness whose added names include a spec constant (SM.bump): ERROR, nothing exported.
x=$(gate gf "$HAX" addspec); [ "$x" = 3 ] && [ "$(st gf spec_mutation addspec)" = ERROR ] \
  && grep -qE "^SPEC-REPLAY ERROR an added name is not the toolchain's Init constant: \[SM\.bump NOTINIT declared in SM\.[A-Za-z.]+, not a module of Init\]" <<< "$(lg gf spec_mutation addspec)" \
  && [ ! -e "$W/gf/run-addspec/exports/replay_spec_mutation.ndjson" ] \
  || r+="(q) a spec constant among the added names, through the gate: exit=$x spec_mutation=$(st gf spec_mutation addspec) [$(lg gf spec_mutation addspec | grep REPLAY | cut -c1-200)], expected ERROR naming SM.bump NOTINIT; "
if [ $redok = 1 ]; then
  x=$(gate gh "$HSC" matchers); [ "$x" = 1 ] && grep -qE '^SPEC-MUT SM.price_mut[12] BADCOPY COPY SM.norm_price_mut[12] is not SM.norm with the substitution' <<< "$(lg gh spec_mutation matchers)" \
    || r+="(red h) a copy check that inlines matchers only: exit=$x [$(lg gh spec_mutation matchers | grep price | head -1)], expected BADCOPY COPY; "
  x=$(gate gf "$HPF"); [ "$x" = 1 ] && grep -qE '^SPEC-MUT SM.shapeA_mut[12] BADCOPY' <<< "$(lg gf spec_mutation red)" \
    || r+="(red f) a checker by name prefix: exit=$x, expected BADCOPY; "
  # (red p) the replay without its added names: gf (a sparse casesOn helper: Nat.land) and (n) (Nat.lor) read ERROR.
  for x in gf:land glo:lor; do
    n=${x%%:*}; o=${x##*:}; e=$(gate "$n" "$HNA" noadd)
    [ "$e" = 3 ] && [ "$(st "$n" spec_mutation noadd)" = ERROR ] && grep -q '^SPEC-REPLAY ERROR con-leche did not accept ' <<< "$(lg "$n" spec_mutation noadd)" \
      && grep -qE "^con-leche: .*unsupported Nat\.div/mod environment \(Nat\.$o\)" "$W/$n/run-noadd/stages/spec_mutation.replay.log" 2>/dev/null \
      || r+="(red p) $n without the added names: exit=$e spec_mutation=$(st "$n" spec_mutation noadd) [$(grep -m1 '^con-leche:' "$W/$n/run-noadd/stages/spec_mutation.replay.log" 2>/dev/null | cut -c1-160)], expected ERROR, con-leche refusing Nat.$o; "
  done
  # (red q) a checker without its two module checks reads the look-alikes as INIT.
  if [ -s "$W/in/look/FvLook.olean" ] && [ -s "$W/in/look2/Init/FvLook.olean" ]; then
    x=$(inrun redlook FvLook "$W/in/look" "$W/in-red/FvInitNames.lean"); grep -qx 'REPLAY-NAME Nat.mul INIT FvLook' <<< "$(inl redlook)" \
      || r+="(red q) a checker without the module checks, Nat.mul of a spec module: exit=$x [$(inl redlook | grep -E 'Nat.mul|error' | head -1 | cut -c1-200)], expected INIT; "
    x=$(inrun redlook2 Init.FvLook "$W/in/look2" "$W/in-red/FvInitNames.lean"); grep -qx 'REPLAY-NAME Nat.mul INIT Init.FvLook' <<< "$(inl redlook2)" \
      || r+="(red q) a checker without the module checks, Init.FvLook outside the toolchain: exit=$x [$(inl redlook2 | grep -E 'Nat.mul|error' | head -1 | cut -c1-200)], expected INIT; "
  fi
  x=$(gate gg "$HDR" direct); [ "$x" = 0 ] || r+="(red g) a checker that does not follow auxiliaries: exit=$x, expected PASS; "
  x=$(gate gar "$HG"); [ "$x" = 0 ] && [ "$(lg gar spec_mutation red | grep -cE '^SPEC-MUT SM.inc_mut[12] KILLED')" = 2 ] \
    || r+="(red a) a non-global generator: exit=$x [$(lg gar spec_mutation red | grep -E 'inc_mut|CONFIG' | tr '\n' ' ' | cut -c1-160)], expected PASS, both KILLED; "
  grep -qx 'def scaled_inc_mut1 (inc_mut1 : Nat) (n : Nat) : Nat := twice_inc_mut1 n \* inc_mut1' "$W/gdu/project/$MG" \
    || r+="(red d) the unscoped generator left the binder: [$(grep '^def scaled_inc_mut1' "$W/gdu/project/$MG")]; "
  x=$(gate ge1 "$HB1N" nocheck); [ "$x" = 0 ] || r+="(red e1) without the copy check: exit=$x, expected PASS; "
  x=$(gate ge2 "$HB2N" nocheck); [ "$x" = 0 ] || r+="(red e2) without the copy check: exit=$x, expected PASS; "
else r+="(red) a red patch did not apply; "; fi
if [ -n "$qsetup" ]; then echo "c133_spec_mutation_global ERROR $qsetup${r:+; also: ${r% }}"; rc_all=1
elif [ -z "$r" ]; then
  echo "c133_spec_mutation_global OK (a) kills that replace inc only where it is named: FAIL, both WRONGTYPE; (b) without them: FAIL, both SURVIVES; (c) a statement about twice alone, kills about the globally mutated model: PASS; (d) a parameter shadowing inc keeps its binder in the copy, PASS; (e) a caller not copied: FAIL BADCOPY CALLER, a wrong copy: FAIL BADCOPY COPY, no caller copies at all: FAIL BADCOPY CALLER; (f) a matcher shared by same-shape matches is not a call: PASS; (g) a call in an uncopied caller's where-helper: FAIL BADCOPY CALLER; red: (f) BADCOPY with a checker by name prefix, (g) PASS with one that does not follow auxiliaries; (a) PASS, both KILLED, with a generator that does not replace inc in its callers; (d) an unscoped generator renames the binder; (e) both PASS without the copy check; (h) a match with a literal constructor pattern in two copies (a shared matcher and \`_sparseCasesOn\` helper): both SURVIVES, no BADCOPY, red: a copy check inlining matchers only reports BADCOPY COPY; (i) a helper outside the model: BADCOPY HELPER for every mutant, red: without the helper check PASS; the kernel replay of honest kills with the harness's seven added Init names (con-leche's natOpDeps union): (f) through a sparse casesOn helper (Nat.land), (n) Nat.lor, (o) Nat.shiftRight: SPEC-REPLAY OK, both kernels; (red p) without the added names (f) and (n) read SPEC-REPLAY ERROR, con-leche refusing Nat.land and Nat.lor; (q) the added names: all seven INIT on gf's Challenge, Nat.mul of a spec module and of a module named Init.FvLook outside the toolchain NOTINIT, and through the gate a spec constant among them is SPEC-REPLAY ERROR with nothing exported; (red q) a checker without the module checks reads both look-alikes INIT; (j) a helper with no value, an inductive predicate whose constructor's type names the function: BADCOPY HELPER; (k) a structure with a proof field about it: BADCOPY HELPER; red: with a helper search that reads values only, both PASS, all KILLED"
else echo "c133_spec_mutation_global WRONG $r"; rc_all=1; fi

# c134: coverage
r=""
jq -e '.spec_mutation.zero_mutant_functions == ["twice"]' "$W/gc/run/verdict.json" > /dev/null && grep -qx 'SPEC-MUT-ZERO twice' <<< "$(lg gc spec_mutation)" \
  || r+="(a) zero list $(jq -c .spec_mutation.zero_mutant_functions "$W/gc/run/verdict.json" 2>/dev/null); "
x=$(gate cb); [ "$x" = 1 ] && [ "$(st cb spec_mutation)" = FAIL ] && grep -q 'model function inc has 2 mutation site(s) but is not in mutation.functions' <<< "$(lg cb spec_mutation)" \
  || r+="(b) exit=$x spec_mutation=$(st cb spec_mutation) [$(lg cb spec_mutation | grep CONFIG)]; "
x=$(gate cc); [ "$x" = 1 ] && [ "$(st cc spec_mutation)" = FAIL ] && grep -q 'declared function twice has no mutant' <<< "$(lg cc spec_mutation)" \
  || r+="(c) exit=$x spec_mutation=$(st cc spec_mutation) [$(lg cc spec_mutation | grep CONFIG)]; "
if [ $redok = 1 ]; then
  for n in cb cc; do x=$(gate "$n" "$HC"); [ "$(st "$n" spec_mutation red)" = PASS ] || r+="(red $n) without the coverage rule: exit=$x spec_mutation=$(st "$n" spec_mutation red), expected PASS; "; done
else r+="(red) the red patch did not apply; "; fi
if [ -z "$r" ]; then
  echo "c134_spec_mutation_coverage OK (a) zero_mutant_functions [twice] recorded; (b) an undeclared function with sites: FAIL; (c) a declared function with no site: FAIL; red: (b), (c) PASS without the coverage rule"
else echo "c134_spec_mutation_coverage WRONG $r"; rc_all=1; fi

# c131: every shipped spec declares both methods.
r=""
for c in "$ROOT"/fixtures/conservation/comparator.json "$ROOT"/examples/*/lean/comparator.json; do
  jq -e '((.spec_methods // []) | index("sat")) and ((.spec_methods // []) | index("mutation")) and (.mutation | type == "object")' "$c" > /dev/null 2>&1 \
    || r+="${c#$ROOT/} "
done
if [ -z "$r" ]; then echo "c131_spec_methods_declared OK every shipped spec declares spec_methods [sat, mutation] with a mutation section"
else echo "c131_spec_methods_declared WRONG without both methods: $r"; rc_all=1; fi
exit $rc_all
