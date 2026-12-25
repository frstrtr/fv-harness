#!/usr/bin/env bash
# c169_stmt_model_defs.sh OUTDIR — control c169: what the listed statements reach, and what the generator reads.
# On the spec-methods control spec (sealed per run with an ephemeral key, as c129), model fq (`n + 1`, mutated by
# drop-plus1 and plus-minus) and the statements and kills below:
#   (a) A listed statement that names the mutants (`∀ n, fq n ≠ fq_mut1 n ∧ fq n ≠ fq_mut2 n`): with the substitution
#   it compares a mutant with itself, and its kill is trivial. (b) The same through a Challenge definition in the
#   namespace (`def rq := fq_mut1`), (c) through one at the root (`def rr := SM.fq_mut1`, outside namespace SM): no
#   listed statement may reach a constant of the mutation module, BADCOPY STATEMENT (before, all three read KILLED).
#   (d) A model definition the generator does not read (`/-- the step -/ def st1 ...`, a doc comment on its line), not
#   in mutation.functions: the generator reads it (it has sites), SPEC-MUT-CONFIG "model function st1 has 2 mutation
#   site(s) but is not in mutation.functions" (before, its sites were neither mutated nor listed, and the gate PASSed).
#   (e) The same through a harness copy whose generator has v0.4.1's declaration head (no same-line doc comment): the
#   checker compares the model module's definitions as Lean has them with the generator's, SPEC-MUT-CONFIG "model
#   definition SM.st1 is not read by the generator" (before, PASS). (f) The same for a definition under a type the model
#   declares (`inductive Op2`, `/-- the next one -/ def Op2.next`): "model definition SM.Op2.next is not read".
#   (g) A doc comment over two lines closed before `def` on the def's line (`... over two lines -/ def bump.extra`),
#   (h) the same under a theorem (tq.extra), (i) with a name like a compiler form (bump._lambda_1): the generator refuses
#   a `def` keyword of the model's code it does not read as a declaration (before, a silent loss: none of the coverage,
#   --defs or --decls held it, and the checker's cross-check skipped it as under a known name or a compiler form).
#   (j) A structure deriving Repr and DecidableEq and an anonymous instance in the model: PASS (the checker reads the
#   spec's instances from the modules' entries; an instance is not a definition the generator must read). Box's three
#   instances are instances with declaration ranges (checked in Lean, so the cross-check meets them), and a harness copy
#   whose checker reads no instance from the entries refuses one: SPEC-MUT-CONFIG "model definition SM.inst...Box".
#   (k) `def bump.«x--» : Nat := 7 def bump.extra ...` on one line, (l) the same with `«a"»`: the text reading does not
#   follow a quoted name (the rest of the line read as a comment or a string hid bump.extra), so the generator refuses
#   one. (m) (k) through a generator copy that does not refuse it: under a definition of the file the checker accepts
#   only Lean's forms and the helpers the generator found in its block (--helpers): SPEC-MUT-CONFIG "model definition
#   SM.bump.extra is not read" (before, (k)-(m) PASS with bump.extra's sites neither mutated nor listed). (n) The same
#   under an instance of the file (`instance gi`, then gi.extra after a quoted name): under an instance the checker
#   accepts only what Lean's ranges put inside the instance (a derived Repr/DecidableEq instance's repr/decEq share its
#   range) and Lean's forms without one: "model definition SM.gi.extra". (q) The same with the separate def named
#   gi.repr: "model definition SM.gi.repr is not read" (before, accepted by its name).
#   (o) `def s1 : String := r#"a"b"# def hx.extra ...` on one line: the text reading does not follow a raw string (the
#   quote inside it hid hx.extra), so the generator refuses one. (p) (o) through HM, with hx's where-block holding a line
#   that reads like a helper named extra: a name under a definition is its helper only when Lean's declaration range
#   for it lies inside the definition's, "model definition SM.hx.extra is not read" (before, (o), (p) PASS silent).
#   (r) `theorem anchor : True := trivial where fee ...`, (s) `instance gi ... where fee ...`: a helper counts as its
#   parent's only under a definition the generator reads (under a theorem, only Lean's forms without a range; under an
#   instance, those and what shares its exact range), "model definition SM.anchor.fee / SM.gi.fee is not read".
#   (t) `def s1 : String := s!"{'"'}" def Op._step ...` (the quote inside the braces hid Op._step), (v) a raw string
#   inside an interpolation: the generator refuses interpolated strings. (u) (t) through HM, (w) the same with a
#   def Op2.mk beside `structure Op2 where mkOp ::`: under a type, a child is the type's own only inside the type's
#   declaration or without a range (Lean's), "model definition SM.Op._step / SM.Op2.mk is not read".
#   (x) `kq 1'"' + (if n < 3 ...) + kq 1'"'`, (y) `!'"'.isDigit && (n || !'"'.isDigit)` (a ' after a number or after !
#   was read as a name's prime, so the " opened a string that hid the sites), (z) a where-helper behind `/--/ \" -/`
#   (read as a comment closed on itself), (z1) `dbg_trace "{'"'}"`, (z2) `s! "{'"'}"` (a brace in a string, escaping the
#   s!" form): the generator refuses each (a char literal holding a quote, /--/ or /-!/, a string with a brace). Through
#   HM: (x), (y) are read (the prime rule fixed), so the gate refuses dg1/bg1 as undeclared functions with sites; (z)-
#   (z2) are still misread, and the checker counts every read definition's operator sites in Lean against the text's
#   table (spec_mutate.py --table): "SPEC-MUT-CONFIG SITES SM.dc1 has N occurrence(s) of what ... changes, the text has
#   0 site(s)" (before, all five PASS with the sites neither mutated nor listed).
#   (s1) `def t1c (n : Nat) : Nat := n+1` (no text site: the generator's operators have spaces), (s2) `{ fee := f }` with
#   a field default `total : Nat := fee + 1` (Lean puts it into t5c), (s3) `kd n` for `def kd (n) (d : Nat := n+1)`
#   (Lean puts the default into p3), (s4) `s.a ≤ s.cap → s.cap ≤ 100` (Lean's count does not walk the antecedent):
#   "SPEC-MUT-CONFIG SITES SM.<f> has N occurrence(s) of what <kind> changes, the text has M site(s) (more|fewer in
#   Lean: ...)", the line printed as info (before, (s1) PASS with the site neither mutated nor listed).
#   (ao) `have _h : ∃ b : Bool, b = (x && y && z) := ⟨_, rfl⟩` then `if and (and x y) z then n + 1 else n`: the text
#   counts the chain's two (unmutated) and Lean the prefix's two, so the counts agree and the prefix logic is neither
#   mutated nor listed. The generator refuses the forms Lean counts and the text does not (a prefix and/or, an unspaced
#   && or ||, one in a structure declaration or a definition's header); (ao2)-(ao4) the latter three on the generator
#   alone. (du) SM.bump beside A.bump: refused (the generator reads by short names). (hd) `def step : St → Bool → St |
#   s, true => if s.t < 10 then { s with t := s.t + 1 } else s | ...`: the header ends at the first arm, step has 3 sites
#   and an lt-le mutant (before, 2: the < before the update's := was lost). (tp) `example`, `opaque`, `class`,
#   `universe` after a definition are not copied into its mutants. (pd) `partial def pd (n : Nat) : Nat := pd n`: PASS.
#   (ia) `if x && y then n + 1 else n` (the ite's condition counted: a motive is told by its position) and (eq) `def f1e
#   : Nat → Nat | 0 => 7 + 1 | n + 1 => f1e n * 2` (the header ends at the arm on the definition's line), (fo) `have _ :
#   True := by first | trivial | simp` before `let k := n + 1` (a tactic's lone | is no arm: an arm has its => on its
#   line): PASS, all 7 mutants KILLED. (p8) The documented limitation of v0.4.2: `theorem pickT (a b c) : (a && b && c) = (a && b && c)`,
#   `def pick (a b c r : Bool) (_ : r = r) : Bool := r`, and p8 with `have _h : ∃ b, b = (x && y && z)` beside `if pick
#   x y z _ (pickT x y z) then ...`: the two counts agree, PASS; the and/or Lean fills in is neither mutated nor listed
#   (its lines printed as info; probes that locate each unmutated site are planned).
# Red: v0.4.1 (c0780fb) and v0.4.0 (0e1a3e1), red-v042.txt: (a)-(c) KILLED, (d)-(i), (k)-(z2), (s1), (ao), (du) PASS, (hd) 2 sites, (tp) copied, (pd) CONFIG. Prints one
# line "c169_stmt_model_defs OK|WRONG|ERROR ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$ROOT/scripts/lib.sh"   # LEAN_TC (case (j)'s instance check)
OUT="${1:?usage: c169_stmt_model_defs.sh OUTDIR}"; mkdir -p "$OUT" || { echo "c169_stmt_model_defs ERROR cannot make $OUT"; exit 1; }
W=$(mktemp -d "$OUT/c169.XXXX") || { echo "c169_stmt_model_defs ERROR mktemp failed"; exit 1; }
SP="$ROOT/tests/harness_fv_controls/spec_methods/project"
KEYD=$(mktemp -d "$W/key.XXXX"); chmod 700 "$KEYD"
shred_key() { [ -d "${KEYD:-}" ] && { find "$KEYD" -type f -exec shred -u {} + 2>/dev/null; rm -rf -- "$KEYD"; }; }
trap shred_key EXIT
ssh-keygen -q -t ed25519 -N "" -C "c169 ephemeral control key" -f "$KEYD/key" > /dev/null || { echo "c169_stmt_model_defs ERROR no key"; exit 1; }
FP=$(ssh-keygen -lf "$KEYD/key.pub" | awk '{print $2}'); PUB=$(cut -d' ' -f1,2 "$KEYD/key.pub"); : > "$W/pins.txt"
C=spec/challenge/Challenge.lean; S=spec/solution/Solution.lean; M=spec/challenge/SM/Model.lean
se=""   # setup failures: ERROR, never a verdict
before_end() { # before_end FILE TEXT: TEXT inserted before the file's `end SM`
  awk -v t="$2" '/^end SM$/{print t; print ""} {print}' "$1" > "$1.t" && mv "$1.t" "$1" || se+="edit $1; "; }
model() { # model P FUNCS TEXT
  before_end "$1/$M" "$3"
  jq --argjson f "$2" '.mutation.functions += $f' "$1/comparator.json" > "$1/c.json" && mv "$1/c.json" "$1/comparator.json" || se+="functions; "; }
thm() { # thm P NAME STATEMENT PROOF: listed (sorry in the Challenge, PROOF in the Solution)
  before_end "$1/$C" "$(printf 'theorem %s := by\n  sorry' "$3")"; before_end "$1/$S" "$(printf 'theorem %s := by\n  %s' "$3" "$4")"
  jq --arg t "SM.$2" '.theorem_names += [$t]' "$1/comparator.json" > "$1/c.json" && mv "$1/c.json" "$1/comparator.json" || se+="theorem $2; "; }
kill2() { # kill2 P FN STATEMENT PROOF: kills of FN_mut1 and FN_mut2 (%M in STATEMENT and PROOF: the mutant's name)
  local k; for k in 1 2; do before_end "$1/$C" "theorem kill_$2_mut$k : ¬ ${3//%M/$2_mut$k} :=
  ${4//%M/$2_mut$k}"; done; }
variant() { local p="$W/$1/project"; mkdir -p "$W/$1"; cp -r "$SP" "$p" && rm -rf "$p/.lake" || se+="copy $1; "; }
regen() { python3 -I -B "${2:-$ROOT}/scripts/spec_mutate.py" "$W/$1/project" > "$W/$1/project/spec/challenge/Mutants.lean" 2> "$W/$1/gen.err" || se+="generator on $1: $(tail -1 "$W/$1/gen.err"); "; }
seal() {
  local n="$1" L="$W/$1/c169-$1.sha256"
  "$ROOT/scripts/spec_lock.sh" lock "$W/$n/project" "$L" > /dev/null 2>&1 || se+="lock $n; "
  ssh-keygen -q -Y sign -f "$KEYD/key" -n fv-spec-lock "$L" > /dev/null 2>&1 || se+="sign $n; "
  printf 'c169 namespaces="fv-spec-lock" %s\n' "$PUB" > "$W/$n/c169-$n.allowed_signers"
  printf 'c169-%s %s c169 ephemeral control key\n' "$n" "$FP" >> "$W/pins.txt"; }
gate() { # gate NAME [HARNESS]
  local h="${2:-$ROOT}"
  FV_TEST_HOOK_EPHEMERAL_KEY=c169 FV_SIGNER_PINS="$W/pins.txt" "$h/scripts/verify_proof.sh" --project "$W/$1/project" \
    --lock "$W/$1/c169-$1.sha256" --out "$W/$1/run" > "$W/$1/run.out" 2>&1; echo $?; }
mut() { grep -h '^SPEC-MUT' "$W/$1/run/stages/spec_mutation.log" 2>/dev/null; }
closed() { # closed NAME REGEX: the expected line, or another stop that fails closed (the spec lint refuses the text, or
  # Lean does not build it), printed as info; never a PASS
  local v=$1
  grep -qE "$2" <<< "$(mut "$v")" && return 0
  if grep -qE '^SPEC-LINT .*:[0-9]+: ' "$W/$v/run/stages/spec_lint.log" 2>/dev/null; then
    echo "info c169 ($v) refused by the spec lint first: $(grep -m1 -E '^SPEC-LINT .*:[0-9]+: ' "$W/$v/run/stages/spec_lint.log" | cut -c1-160)"; return 0; fi
  if [ "$(jq -r .stages.comparator_native "$W/$v/run/verdict.json" 2>/dev/null)" = FAIL ]; then
    echo "info c169 ($v) does not build (Lean rejects the text): fail closed"; return 0; fi
  return 1; }
FQ='def fq (n : Nat) : Nat := n + 1'

# (a) the statement names the mutants
variant a; model "$W/a/project" '["fq"]' "$FQ"
thm "$W/a/project" sa "sa : ∀ n, fq n ≠ fq_mut1 n ∧ fq n ≠ fq_mut2 n" "intro n; refine ⟨?_, ?_⟩ <;> simp only [fq, fq_mut1, fq_mut2] <;> omega"
kill2 "$W/a/project" fq "∀ n, %M n ≠ fq_mut1 n ∧ %M n ≠ fq_mut2 n" "fun h => absurd (h 0) (by decide)"
# (b) through a Challenge definition in the namespace
variant b; model "$W/b/project" '["fq"]' "$FQ"
before_end "$W/b/project/$C" "def rq : Nat → Nat := fq_mut1"; before_end "$W/b/project/$S" "def rq : Nat → Nat := fq_mut1"
thm "$W/b/project" sb "sb : ∀ n, fq n ≠ rq n" "intro n; simp only [fq, rq, fq_mut1]; omega"
kill2 "$W/b/project" fq "∀ n, %M n ≠ rq n" "fun h => absurd (h 0) (by decide)"
# (c) through a Challenge definition at the root (before namespace SM)
variant c; model "$W/c/project" '["fq"]' "$FQ"
for f in "$C" "$S"; do
  awk '/^namespace SM$/ && !d {print "def rr : Nat → Nat := SM.fq_mut1"; print ""; d=1} {print}' "$W/c/project/$f" > "$W/c/c.t" && mv "$W/c/c.t" "$W/c/project/$f" || se+="(c) root def; "
  grep -qx 'def rr : Nat → Nat := SM.fq_mut1' "$W/c/project/$f" || se+="(c) no root def in $f; "
done
thm "$W/c/project" sc "sc : ∀ n, fq n ≠ _root_.rr n" "intro n; simp only [fq, _root_.rr, fq_mut1]; omega"
kill2 "$W/c/project" fq "∀ n, %M n ≠ _root_.rr n" "fun h => absurd (h 0) (by decide)"
# the Solution states what the Challenge does: it imports the mutation module too
for v in a b c; do sed -i '1s|^|import Mutants\n|' "$W/$v/project/$S" || se+="($v) solution import; "; regen $v; seal $v; done
# (d), (e) a model definition with a doc comment on its line, not declared
ST='/-- the step -/ def st1 (n : Nat) : Nat := n + 1'
variant d; before_end "$W/d/project/$M" "$ST"; regen d; seal d
HZ="$W/h-v041-head"; mkdir -p "$HZ"; (cd "$ROOT" && tar --exclude=./tests/harness_fv_controls/logs -cf - .) | (cd "$HZ" && tar -xf -) || se+="copy $HZ; "; chmod -R u+w "$HZ"
python3 -I -B - "$HZ/scripts/spec_mutate.py" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read()
new = 'HEAD = r"^(?:@\\[[^\\]]*\\]\\s*)?(?:(?:private|protected|noncomputable|partial)\\s+)*"   # c169 (e): v0.4.1\'s head'
s = re.sub(r'(?m)^HEAD = r".*$', lambda m: new, s, count=1)
open(p, "w").write(s)
PY
# a tree without the shared head (v0.4.1 and the fix line before it) has v0.4.1's DECL already: no patch needed
sz=""; grep -q "c169 (e): v0.4.1's head" "$HZ/scripts/spec_mutate.py" || ! grep -q '^HEAD = ' "$HZ/scripts/spec_mutate.py" || sz="(e) the generator patch was not applied; "
# and the refusal of a def it does not read off (v0.4.1 had none), so the checker's cross-check is what answers
sed -i 's/^    refuse_unread_defs(src)$/    pass   # c169 (e): unread defs not refused/' "$HZ/scripts/spec_mutate.py"
grep -q 'c169 (e): unread defs not refused' "$HZ/scripts/spec_mutate.py" || ! grep -q '^    refuse_unread_defs(src)' "$HZ/scripts/spec_mutate.py" \
  || sz+="(e) the unread-def patch was not applied; "
variant e; before_end "$W/e/project/$M" "$ST"; regen e "$HZ"; seal e
# (f) a definition under a type the file declares (Op2.next), with a doc comment on its line: the same
variant f; before_end "$W/f/project/$M" "$(printf 'inductive Op2 where\n  | a | b\n\n/-- the next one -/ def Op2.next (o : Op2) : Op2 := o')"; regen f "$HZ"; seal f
# (g) a doc comment over two lines closed before `def` on the def's line (bump.extra, under a model function), (h) the
# same under a theorem (tq.extra), (i) the same with a name like a compiler form (bump._lambda_1): the generator
# refuses a `def` it does not read as a declaration
G2='/-- the step,\n  over two lines -/ def bump.extra (n cap : Nat) : Nat := n + cap + 1'
variant g; before_end "$W/g/project/$M" "$(printf "$G2")"
variant h; before_end "$W/h/project/$M" "$(printf 'theorem tq : True := trivial\n\n/-- the step,\n  over two lines -/ def tq.extra (n : Nat) : Nat := n + 1')"
variant i; before_end "$W/i/project/$M" "$(printf '/-- the step,\n  over two lines -/ def bump._lambda_1 (n : Nat) : Nat := n + 1')"
for v in g h i; do python3 -I -B "$ROOT/scripts/spec_mutate.py" "$W/$v/project" > "$W/$v/project/spec/challenge/Mutants.lean" 2> "$W/$v/gen.err"; seal $v; done
# (j) a derived instance and an anonymous one in the model: instances, not definitions the generator must read (the
# checker reads the instances from the modules' entries): PASS
variant j; before_end "$W/j/project/$M" "$(printf 'structure Box where\n  v : Nat\n  deriving Repr, DecidableEq\n\ninstance : Inhabited Box := ⟨⟨0⟩⟩')"
regen j; seal j
mkdir -p "$W/jr" && cp -r "$W/j/project" "$W/jr/project" || se+="copy jr; "; seal jr   # (j) red: the same model, its own run
# (j) red: a harness copy whose checker reads no instance from the modules' entries
HJ="$W/h-no-instances"; mkdir -p "$HJ"; (cd "$ROOT" && tar --exclude=./tests/harness_fv_controls/logs -cf - .) | (cd "$HJ" && tar -xf -) || se+="copy $HJ; "; chmod -R u+w "$HJ"
sed -i 's/^  let (ienv, insts) := ownInstances ienv own$/  let (ienv, insts) := (ienv, ({} : NameSet))   -- c169 (j) red: no instance read/' "$HJ/prover/FvMutCheck.lean"
# a checker without ownInstances reads none already: no patch needed
sj=""; grep -q 'c169 (j) red: no instance read' "$HJ/prover/FvMutCheck.lean" || ! grep -q 'ownInstances ienv own' "$HJ/prover/FvMutCheck.lean" \
  || sj="(j) the checker patch was not applied; "
# (k), (l) a quoted name with `--` (k) or `"` (l) in it, and a definition after it on its line (bump.extra): the generator
# refuses a quoted name; (m) the same (k) through a generator copy that does not: the checker accepts under a definition
# of the file only Lean's forms and the helpers the generator found, SPEC-MUT-CONFIG
H1='def bump.«x--» : Nat := 7 def bump.extra (n cap : Nat) : Nat := if n < cap then n + 1 else n'
H2='def bump.«a"» : Nat := 7 def bump.extra (n cap : Nat) : Nat := if n < cap then n + 1 else n def bump.«b"» : Nat := 8'
variant k; before_end "$W/k/project/$M" "$H1"; variant l; before_end "$W/l/project/$M" "$H2"; variant m; before_end "$W/m/project/$M" "$H1"
for v in k l; do python3 -I -B "$ROOT/scripts/spec_mutate.py" "$W/$v/project" > "$W/$v/project/spec/challenge/Mutants.lean" 2> "$W/$v/gen.err"; seal $v; done
HM="$W/h-quoted-names"; mkdir -p "$HM"; (cd "$ROOT" && tar --exclude=./tests/harness_fv_controls/logs -cf - .) | (cd "$HM" && tar -xf -) || se+="copy $HM; "; chmod -R u+w "$HM"
sed -i 's/^    q = next((i for i, ch in enumerate(src) if ch == "«" and mask\[i\]), None)$/    q = None   # c169 (m): quoted names not refused/' "$HM/scripts/spec_mutate.py"
# a generator without the refusal of quoted names needs no patch
sed -i 's/^    r = next((m.start() for m in re.finditer(r"(?<!\[\\w.'"'"'\])r#\*\\"", src) if mask\[m.start()\]), None)$/    r = None   # c169 (p): raw strings not refused/' "$HM/scripts/spec_mutate.py"
sm=""; grep -q 'c169 (m): quoted names not refused' "$HM/scripts/spec_mutate.py" || ! grep -q 'ch == "«" and mask' "$HM/scripts/spec_mutate.py" \
  || sm="(m) the generator patch was not applied; "
grep -q 'c169 (p): raw strings not refused' "$HM/scripts/spec_mutate.py" || ! grep -q 'a raw string literal at line' "$HM/scripts/spec_mutate.py" \
  || sm+="(p) the generator patch was not applied; "
sed -i 's/^    it = next((m.start() for m in re.finditer(r"(?<=\[A-Za-z_\])!\\"", src) if mask\[m.start()\]), None)$/    it = None   # c169 (u): interpolated strings not refused/' "$HM/scripts/spec_mutate.py"
grep -q 'c169 (u): interpolated strings not refused' "$HM/scripts/spec_mutate.py" || ! grep -q 'an interpolated string at line' "$HM/scripts/spec_mutate.py" \
  || grep -q '^def refuse_misread_text' "$HM/scripts/spec_mutate.py" || sm+="(u) the generator patch was not applied; "
# a generator with the text refusals in one function: that call off
sed -i 's/^    refuse_misread_text(src)$/    pass   # c169: the text refusals off/' "$HM/scripts/spec_mutate.py"
grep -q 'c169: the text refusals off' "$HM/scripts/spec_mutate.py" || ! grep -q '^    refuse_misread_text(src)' "$HM/scripts/spec_mutate.py" \
  || sm+="(x) the generator patch was not applied; "
regen m "$HM"; seal m
# (n) the same under an instance of the file (gi.extra after a quoted name, beside `instance gi`), through HM: under an
# instance the checker accepts only Lean's forms and a derived instance's repr/decEq, SPEC-MUT-CONFIG
variant n; before_end "$W/n/project/$M" "$(printf 'instance gi : Inhabited Nat := ⟨0⟩\n\ndef gi.«x--» : Nat := 7 def gi.extra (n : Nat) : Nat := n + 1')"
regen n "$HM"; seal n
# (q) a separate def named like a derived instance's own (gi.repr, after a quoted name), beside `instance gi`, through
# HM: a child is the instance's own only when Lean's range for it lies inside the instance's, SPEC-MUT-CONFIG
variant q; before_end "$W/q/project/$M" "$(printf 'instance gi : Inhabited Nat := ⟨0⟩\n\ndef gi.«x--» : Nat := 7 def gi.repr (n : Nat) : Nat := n + 1')"
regen q "$HM"; seal q
# (r) a theorem with a where-helper (anchor.fee), (s) an instance with one (gi.fee): Lean puts them inside, but a helper
# counts as its parent's only under a definition the generator reads, SPEC-MUT-CONFIG
FEE='fee (x : Nat) : Nat := if x < 100 then 0 else x / 100'
variant r; before_end "$W/r/project/$M" "$(printf "theorem anchor : True := trivial\nwhere $FEE")"; regen r; seal r
variant s; before_end "$W/s/project/$M" "$(printf "instance gi : Inhabited Nat := ⟨fee 5⟩\nwhere $FEE")"; regen s; seal s
# (t) an interpolated string with a quote in its braces and a definition under a structure after it on its line
# (Op._step), (v) an interpolated string holding a raw string: the generator refuses interpolated strings; (u) (t)
# through HM, and (w) the same with Op2.mk (named like a constructor, Op2's is mkOp): under a type, a child is the
# type's own only inside its declaration's range or without a range, SPEC-MUT-CONFIG
IC='structure Op where\n  v : Nat\n\ndef s1 : String := s!"{'"'"'"'"'"'}" def Op._step (n cap : Nat) : Nat := if n < cap then n + 1 else n'
variant t; before_end "$W/t/project/$M" "$(printf "$IC")"; python3 -I -B "$ROOT/scripts/spec_mutate.py" "$W/t/project" > "$W/t/project/spec/challenge/Mutants.lean" 2> "$W/t/gen.err"; seal t
variant v; before_end "$W/v/project/$M" "$(printf 'def s3 : String := s!"{r#"a"b"#}"')"; python3 -I -B "$ROOT/scripts/spec_mutate.py" "$W/v/project" > "$W/v/project/spec/challenge/Mutants.lean" 2> "$W/v/gen.err"; seal v
variant u; before_end "$W/u/project/$M" "$(printf "$IC")"; regen u "$HM"; seal u
# (x) a char literal holding a quote after a number (`kq 1'"' + ... + kq 1'"'`), (y) after `!`, (z) a where-helper
# behind `/--/ \" -/`, (z1) `dbg_trace "{'"'}"`, (z2) `s! "{'"'}"`: the generator refuses each (checked on the generator
# alone); through HM (text refusals off), (x) and (y) are read now (a ' after a number or ! opens a character
# literal): the gate refuses dg1/bg1 as undeclared functions with sites; (z)-(z2) are still misread, and the checker
# counts each read definition's sites in Lean against the text's: SPEC-MUT-CONFIG SITES
MX=('def kq (a : Nat) (c : Char) : Nat := a\n\ndef dg1 (n : Nat) : Nat := kq 1'"'"'"'"'"' + (if n < 3 then 1 else 2) + kq 1'"'"'"'"'"''
    'def bg1 (n : Bool) : Bool := !'"'"'"'"'"'.isDigit && (n || !'"'"'"'"'"'.isDigit)'
    'def dc1 (n : Nat) : Nat := go n\nwhere\n  /--/ \\" -/ go (k : Nat) : Nat := k + 1'
    'def dt1 (n : Nat) : Nat := dbg_trace "{'"'"'"'"'"'}"; n + 1'
    'def ss1 (n : Nat) : String := s! "{'"'"'"'"'"'}" ++ toString (n + 1)')
MV=(x y z z1 z2); MF=(dg1 bg1 dc1 dt1 ss1)
for k in 0 1 2 3 4; do v=${MV[$k]}
  variant $v; before_end "$W/$v/project/$M" "$(printf "${MX[$k]}")"
  python3 -I -B "$ROOT/scripts/spec_mutate.py" "$W/$v/project" > /dev/null 2> "$W/$v/gen-refusal.err"
  mkdir -p "$W/${v}h" && cp -r "$W/$v/project" "$W/${v}h/project" || se+="copy ${v}h; "; regen ${v}h "$HM"; seal ${v}h
done
# (s1)-(s4) the forms whose sites the text and Lean count differently (no refusal of the text): (s1) `n+1` without spaces
# (the text has no site, Lean one), (s2) a structure field default put into the function (`{ fee := f }` with
# `total : Nat := fee + 1`), (s3) a caller of a definition with a default argument (`kd n` with `(d : Nat := n+1)`),
# (s4) an implication `s.a ≤ s.cap → ...` (Lean does not walk the antecedent; ok4 declared, so the gate reaches the
# checker): the checker's count against the text's, SPEC-MUT-CONFIG SITES naming the likely cause
SX=('def t1c (n : Nat) : Nat := n+1'
    'structure Fee where\n  fee : Nat\n  total : Nat := fee + 1\n\ndef t5c (f : Nat) : Fee := { fee := f }'
    'def kd (n : Nat) (d : Nat := n+1) : Nat := d\n\ndef p3 (n : Nat) : Nat := kd n'
    'structure S4 where\n  a : Nat\n  cap : Nat\n\ndef ok4 (s : S4) : Prop := s.a ≤ s.cap → s.cap ≤ 100')
SV=(s1 s2 s3 s4); SF=(t1c t5c p3 ok4)
for k in 0 1 2 3; do v=${SV[$k]}
  variant $v; before_end "$W/$v/project/$M" "$(printf "${SX[$k]}")"
  [ $k = 3 ] && { jq '.mutation.functions += ["ok4"]' "$W/$v/project/comparator.json" > "$W/$v/c.json" && mv "$W/$v/c.json" "$W/$v/project/comparator.json" || se+="(s4) functions; "; }
  regen $v; seal $v
done
# (ao) the and-or cancellation: an && chain in a have type (unmutated, listed and counted by the text, not by Lean)
# beside a prefix `and (and x y) z` (counted by Lean, not by the text): the counts agree and the prefix logic is never
# mutated or listed. The generator refuses a prefix and/or, an unspaced && or ||, and an && or || in a structure
# declaration or a definition's header (the forms Lean counts and the text does not; with them gone the text's count of
# && and || can only be at least Lean's, so equal counts leave no text-only site): (ao) through the gate; (ao2) `x&&y`,
# (ao3) a field default with &&, (ao4) an argument default with && (generator alone)
variant ao; model "$W/ao/project" '["ao"]' "$(printf 'def ao (x y z : Bool) (n : Nat) : Nat :=\n  have _h : ∃ b : Bool, b = (x && y && z) := ⟨_, rfl⟩\n  if and (and x y) z then n + 1 else n')"
thm "$W/ao/project" ao_t "ao_t : ao true true true 0 = 1" "decide"
kill2 "$W/ao/project" ao "%M true true true 0 = 1" "by decide"
python3 -I -B "$ROOT/scripts/spec_mutate.py" "$W/ao/project" > "$W/ao/project/spec/challenge/Mutants.lean" 2> "$W/ao/gen.err"; seal ao
AX=('def ao2 (x y : Bool) : Bool := x&&y'
    'structure Ao3 where\n  a : Bool\n  b : Bool := a \&\& true'
    'def ao4 (x : Bool) (d : Bool := x \&\& x) : Bool := d')
for k in 0 1 2; do v=ao$((k + 2)); variant $v; before_end "$W/$v/project/$M" "$(printf "${AX[$k]}")" 2>/dev/null
  python3 -I -B "$ROOT/scripts/spec_mutate.py" "$W/$v/project" > /dev/null 2> "$W/$v/gen.err"; done
# (du) two model functions with one short name (SM.bump and SM.A.bump): refused (before, A.bump was read from bump's
# block and never mutated)
variant du; before_end "$W/du/project/$M" "$(printf 'namespace A\ndef bump (n : Nat) : Nat := n + 7\nend A')"
python3 -I -B "$ROOT/scripts/spec_mutate.py" "$W/du/project" > "$W/du/project/spec/challenge/Mutants.lean" 2> "$W/du/gen.err"; seal du
# (hd) an equation-style definition whose `<` comes before a later `:=` (a structure update in an arm): the header ends
# at the first arm, so the `<` is a site (before, the header ran to that `:=` and the site was lost); (tp) example,
# opaque, class and universe end a definition's block (before, they were copied into its mutants); both on the
# generator alone
variant hd; before_end "$W/hd/project/$M" "$(printf 'structure St where\n  t : Nat\n\ndef step : St → Bool → St\n  | s, true => if s.t < 10 then { s with t := s.t + 1 } else s\n  | s, false => s')"
jq '.mutation.functions += ["step"]' "$W/hd/project/comparator.json" > "$W/hd/c.json" && mv "$W/hd/c.json" "$W/hd/project/comparator.json" || se+="(hd) functions; "
python3 -I -B "$ROOT/scripts/spec_mutate.py" "$W/hd/project" > "$W/hd/M.lean" 2> "$W/hd/gen.err"
variant tp; before_end "$W/tp/project/$M" "$(printf 'def tq1 (n : Nat) : Nat := n + 1\nexample : True := trivial\n\ndef tq2 (n : Nat) : Nat := n + 1\nopaque oq : Nat\n\ndef tq3 (n : Nat) : Nat := n + 1\nclass Cq where\n  x : Nat\n\ndef tq4 (n : Nat) : Nat := n + 1\nuniverse uq')"
jq '.mutation.functions += ["tq1","tq2","tq3","tq4"]' "$W/tp/project/comparator.json" > "$W/tp/c.json" && mv "$W/tp/c.json" "$W/tp/project/comparator.json"
python3 -I -B "$ROOT/scripts/spec_mutate.py" "$W/tp/project" > "$W/tp/M.lean" 2> "$W/tp/gen.err"
# (ia) `if x && y then n + 1 else n`: the ite's condition is a site Lean counts (a motive is told by its position, not by
# its type); (eq) `def f1e : Nat → Nat | 0 => 7 + 1 | n + 1 => f1e n * 2` on one line: the header ends at the first arm;
# (fo) a tactic's lone | (`have _ : True := by first | trivial | simp`) before `let k := n + 1`: no arm (an arm has its
# => on its line), the + 1 a site; all declared and killed: PASS
variant ia; model "$W/ia/project" '["ia","f1e","fo"]' "$(printf 'def ia (x y : Bool) (n : Nat) : Nat := if x && y then n + 1 else n\n\ndef f1e : Nat → Nat | 0 => 7 + 1 | n + 1 => f1e n * 2\n\ndef fo (n : Nat) : Nat :=\n  have _ : True := by first | trivial | simp\n  let k := n + 1\n  (fun x => x * k) n')"
thm "$W/ia/project" ia_s "ia_s : ia true false 0 = 0 ∧ ia true true 0 = 1" "decide"
for k in 1 2 3; do before_end "$W/ia/project/$C" "theorem kill_ia_mut$k : ¬ (ia_mut$k true false 0 = 0 ∧ ia_mut$k true true 0 = 1) :=
  by decide"; done
thm "$W/ia/project" f1e_s "f1e_s : f1e 0 = 8" "decide"
kill2 "$W/ia/project" f1e "%M 0 = 8" "by decide"
thm "$W/ia/project" fo_s "fo_s : fo 1 = 2" "decide"
kill2 "$W/ia/project" fo "%M 1 = 2" "by decide"
regen ia; seal ia
# (p8) the documented limitation of v0.4.2 (README, CHANGELOG): an unmutated && or || site is counted, not located. An
# && chain in a have type (two unmutated sites, which Lean does not count) beside an and/or that unification fills in
# from a theorem's statement (pickT; two that Lean counts and the text does not): the counts agree, the gate PASSes and
# the filled-in and/or is neither mutated nor listed. Needs a hostile spec; still open in v0.4.3. The lines are printed
# as info.
variant p8; model "$W/p8/project" '["p8"]' "$(printf 'theorem pickT (a b c : Bool) : (a && b && c) = (a && b && c) := rfl\n\ndef pick (a b c r : Bool) (_ : r = r) : Bool := r\n\ndef p8 (x y z : Bool) (n : Nat) : Nat :=\n  have _h : ∃ b : Bool, b = (x && y && z) := ⟨_, rfl⟩\n  if pick x y z _ (pickT x y z) then n + 1 else n')"
thm "$W/p8/project" p8_s "p8_s : p8 true true true 0 = 1" "decide"
kill2 "$W/p8/project" p8 "%M true true true 0 = 1" "by decide"
regen p8; seal p8
# (pd) a partial def with no site: PASS (before, SPEC-MUT-CONFIG "has no value to count")
variant pd; before_end "$W/pd/project/$M" "$(printf 'partial def pd (n : Nat) : Nat := pd n')"; regen pd; seal pd
variant w; before_end "$W/w/project/$M" "$(printf 'structure Op2 where\n  mkOp ::\n  v : Nat\n\ndef s2 : String := s!"{'"'"'"'"'"'}" def Op2.mk (n : Nat) : Nat := n + 1')"; regen w "$HM"; seal w
# (o) a raw string with a quote in it, and a definition after it on its line (hx.extra; hx's where-block has a line
# reading like a helper named extra): the generator refuses raw strings; (p) the same through HM: Lean's declaration
# ranges decide a helper (hx.extra's range lies outside hx's), SPEC-MUT-CONFIG
RX='def hx (n : Nat) : Nat := go n 0\nwhere\n  go (k extra : Nat) : Nat :=\n    Nat.add k\n    extra\n\ndef s1 : String := r#"a"b"# def hx.extra (n cap : Nat) : Nat := if n < cap then n + 1 else (r#"c"d"#).length'
variant o; before_end "$W/o/project/$M" "$(printf "$RX")"; python3 -I -B "$ROOT/scripts/spec_mutate.py" "$W/o/project" > "$W/o/project/spec/challenge/Mutants.lean" 2> "$W/o/gen.err"; seal o
variant p; before_end "$W/p/project/$M" "$(printf "$RX")"; regen p "$HM"; seal p
[ -z "$se" ] || { echo "c169_stmt_model_defs ERROR setup: ${se%; }"; exit 1; }

why=""
for v in a b c; do x=$(gate $v); l=$(mut $v)
  for k in 1 2; do grep -qE "^SPEC-MUT SM\.fq_mut$k BADCOPY STATEMENT a listed statement reaches SM\.fq_mut[12], a constant of the mutation module$" <<< "$l" \
    || why+="($v) fq_mut$k: [$(grep -E "^SPEC-MUT SM\.fq_mut$k " <<< "$l" | cut -c1-200)] gate exit $x; "; done
done
x=$(gate d); grep -qxF "SPEC-MUT-CONFIG model function st1 has 2 mutation site(s) but is not in mutation.functions" <<< "$(mut d)" \
  || why+="(d) gate exit $x [$(mut d | grep -v '^SPEC-MUT SM\.bump' | head -3 | tr '\n' ' ' | cut -c1-200)]; "
if [ -z "$sz" ]; then x=$(gate e "$HZ")
  grep -qF "SPEC-MUT-CONFIG model definition SM.st1 is not read by the generator" <<< "$(mut e)" \
    || why+="(e) gate exit $x [$(mut e | grep -v '^SPEC-MUT SM\.bump' | head -3 | tr '\n' ' ' | cut -c1-200)]; "
  x=$(gate f "$HZ")
  grep -qF "SPEC-MUT-CONFIG model definition SM.Op2.next is not read by the generator" <<< "$(mut f)" \
    || why+="(f) gate exit $x [$(mut f | grep -v '^SPEC-MUT SM\.bump' | head -3 | tr '\n' ' ' | cut -c1-200)]; "
fi
# the generator's refusals are judged on the generator's own run (the gate cannot reach its spec_mutation stage: the
# refused Mutants.lean is empty and the spec's build stops first)
for v in g h i; do
  grep -qF "is not one the generator reads as a declaration" "$W/$v/gen.err" 2>/dev/null \
    || why+="($v) no refusal [$(tail -1 "$W/$v/gen.err" 2>/dev/null | cut -c1-160)]; "
done
for v in r s; do x=$(gate $v); f=$([ $v = r ] && echo anchor || echo gi)
  grep -qF "SPEC-MUT-CONFIG model definition SM.$f.fee is not read by the generator" <<< "$(mut $v)" \
    || why+="($v) gate exit $x [$(mut $v | grep -v '^SPEC-MUT SM\.bump' | head -2 | tr '\n' ' ' | cut -c1-200)]; "
done
for v in t v; do
  grep -qE "spec_mutate: .*the generator does not read" "$W/$v/gen.err" 2>/dev/null \
    || why+="($v) no refusal [$(tail -1 "$W/$v/gen.err" 2>/dev/null | cut -c1-160)]; "
done
for k in 0 1 2 3; do v=${SV[$k]}; f=${SF[$k]}; x=$(gate $v)
  grep -qE "^SPEC-MUT-CONFIG SITES SM\.$f has [0-9]+ occurrence\(s\) of what [a-z0-9-]+ changes, the text has [0-9]+ site\(s\) \((more|fewer) in Lean: " <<< "$(mut $v)" \
    || why+="($v) gate exit $x [$(mut $v | grep -v '^SPEC-MUT SM\.bump' | head -2 | tr '\n' ' ' | cut -c1-220)]; "
  mut $v | grep '^SPEC-MUT-CONFIG SITES' | sed "s/^/info c169 ($v) | /"
done
x=$(gate ao); grep -qF "a prefix \`and\`" "$W/ao/gen.err" "$W/ao/run/stages/spec_mutation.log" 2>/dev/null \
  || why+="(ao) gate exit $x, no refusal [$(mut ao | grep -v '^SPEC-MUT SM\.bump' | head -3 | tr '\n' ' ' | cut -c1-220)]; "
for k in 2 3 4; do grep -qE "^spec_mutate: an? .* at line [0-9]+ of the model file: the generator reads && and \|\| " "$W/ao$k/gen.err" \
  || why+="(ao$k) no refusal [$(tail -1 "$W/ao$k/gen.err" | cut -c1-160)]; "; done
x=$(gate du); grep -qF "declares bump more than once" "$W/du/gen.err" "$W/du/run/stages/spec_mutation.log" 2>/dev/null \
  || why+="(du) gate exit $x, no refusal [$(mut du | grep -v '^SPEC-MUT SM\.bump' | head -2 | tr '\n' ' ' | cut -c1-200)]; "
grep -qE "^-- coverage: .*step:3( |$)" "$W/hd/M.lean" && grep -qE '^/-- mutant [0-9]+ of `step`: lt-le ' "$W/hd/M.lean" \
  || why+="(hd) [$(grep -E '^-- coverage' "$W/hd/M.lean" | cut -c1-160) $(tail -1 "$W/hd/gen.err" | cut -c1-120)]; "
for kw in "example : True" "opaque oq" "class Cq" "universe uq"; do
  [ "$(grep -c "^$kw" "$W/tp/M.lean")" = 0 ] || why+="(tp) '$kw' copied into the mutants ($(grep -c "^$kw" "$W/tp/M.lean")x); "; done
grep -q '^-- coverage:' "$W/tp/M.lean" || why+="(tp) no generator output [$(tail -1 "$W/tp/gen.err" | cut -c1-160)]; "
x=$(gate ia); l=$(mut ia)
{ [ "$x" = 0 ] && [ "$(grep -cE '^SPEC-MUT SM\.(ia|f1e|fo)_mut[0-9]+ KILLED ' <<< "$l")" = 7 ]; } \
  || why+="(ia/eq) gate exit $x [$(grep -vE '^SPEC-MUT SM\.bump' <<< "$l" | grep -vE ' KILLED ' | head -3 | tr '\n' ' ' | cut -c1-240)]; "
x=$(gate p8); l=$(mut p8)
{ [ "$x" = 0 ] && grep -q '^SPEC-MUT-UNMUTATED ' <<< "$l" && [ "$(grep -cE '^SPEC-MUT SM\.p8_mut[12] KILLED ' <<< "$l")" = 2 ]; } \
  || why+="(p8) the documented limit did not show (gate exit $x) [$(grep -vE '^SPEC-MUT SM\.bump' <<< "$l" | head -3 | tr '\n' ' ' | cut -c1-240)]; "
grep -vE '^SPEC-MUT SM\.bump' <<< "$l" | sed 's/^/info c169 (p8) documented limit | /'
x=$(gate pd); [ "$x" = 0 ] && ! grep -q 'CONFIG' <<< "$(mut pd)" \
  || why+="(pd) gate exit $x [$(mut pd | grep -E 'CONFIG|ERROR' | head -2 | tr '\n' ' ' | cut -c1-200)]; "
grep -qF "a raw string literal at line" "$W/o/gen.err" 2>/dev/null \
  || why+="(o) no refusal [$(tail -1 "$W/o/gen.err" 2>/dev/null | cut -c1-160)]; "
for v in k l; do
  grep -qF "a «quoted» name at line" "$W/$v/gen.err" 2>/dev/null \
    || why+="($v) no refusal [$(tail -1 "$W/$v/gen.err" 2>/dev/null | cut -c1-160)]; "
done
if [ -z "$sm" ]; then x=$(gate m "$HM")
  grep -qF "SPEC-MUT-CONFIG model definition SM.bump.extra is not read by the generator" <<< "$(mut m)" \
    || why+="(m) gate exit $x [$(mut m | grep -v '^SPEC-MUT SM\.bump' | head -2 | tr '\n' ' ' | cut -c1-200)]; "
  x=$(gate p "$HM")
  grep -qF "SPEC-MUT-CONFIG model definition SM.hx.extra is not read by the generator" <<< "$(mut p)" \
    || why+="(p) gate exit $x [$(mut p | grep -v '^SPEC-MUT SM\.bump' | head -2 | tr '\n' ' ' | cut -c1-200)]; "
  x=$(gate u "$HM")
  closed u "^SPEC-MUT-CONFIG model definition SM\.Op\._step is not read by the generator" \
    || why+="(u) gate exit $x [$(mut u | grep -v '^SPEC-MUT SM\.bump' | head -2 | tr '\n' ' ' | cut -c1-200)]; "
  x=$(gate w "$HM")
  closed w "^SPEC-MUT-CONFIG model definition SM\.Op2\.mk is not read by the generator" \
    || why+="(w) gate exit $x [$(mut w | grep -v '^SPEC-MUT SM\.bump' | head -2 | tr '\n' ' ' | cut -c1-200)]; "
  for k in 0 1 2 3 4; do v=${MV[$k]}; f=${MF[$k]}
    grep -qE "^spec_mutate: .*the generator does not read" "$W/$v/gen-refusal.err" \
      || why+="($v) no text refusal [$(tail -1 "$W/$v/gen-refusal.err" | cut -c1-160)]; "
    x=$(gate ${v}h "$HM")
    if [ $k -lt 2 ]; then
      closed ${v}h "^SPEC-MUT-CONFIG model function $f has [1-9][0-9]* mutation site\(s\) but is not in mutation.functions$" \
        || why+="(${v}) through HM: gate exit $x [$(mut ${v}h | grep -v '^SPEC-MUT SM\.bump' | head -2 | tr '\n' ' ' | cut -c1-200)]; "
    else
      closed ${v}h "^SPEC-MUT-CONFIG SITES SM\.$f has [1-9][0-9]* occurrence\(s\) of what [a-z0-9-]+ changes, the text has 0 site\(s\)" \
        || why+="(${v}) through HM: gate exit $x [$(mut ${v}h | grep -v '^SPEC-MUT SM\.bump' | head -2 | tr '\n' ' ' | cut -c1-200)]; "
    fi
  done
  x=$(gate q "$HM")
  grep -qF "SPEC-MUT-CONFIG model definition SM.gi.repr is not read by the generator" <<< "$(mut q)" \
    || why+="(q) gate exit $x [$(mut q | grep -v '^SPEC-MUT SM\.bump' | head -2 | tr '\n' ' ' | cut -c1-200)]; "
  x=$(gate n "$HM")
  grep -qF "SPEC-MUT-CONFIG model definition SM.gi.extra is not read by the generator" <<< "$(mut n)" \
    || why+="(n) gate exit $x [$(mut n | grep -v '^SPEC-MUT SM\.bump' | head -2 | tr '\n' ' ' | cut -c1-200)]; "
fi
x=$(gate j); [ "$x" = 0 ] && ! grep -q CONFIG <<< "$(mut j)" \
  || why+="(j) gate exit $x [$(mut j | grep -E 'CONFIG|ERROR' | head -2 | tr '\n' ' ' | cut -c1-200) $(tail -1 "$W/j/run.out" | cut -c1-120)]; "
# (j): Box's instances (the derived ones and the anonymous one) are instances with declaration ranges (so the
# cross-check meets them), checked in Lean; and without the instances read from the entries the gate refuses one
cat > "$W/j15.lean" <<'L'
import Lean
import SM.Model
open Lean Meta in
#eval show MetaM Unit from do
  let env ← getEnv
  for (c, _) in env.constants.toList do
    if (`SM).isPrefixOf c && isInstanceCore env c then
      IO.println s!"inst {c} {(← findDeclarationRanges? c).isSome}"
L
ji=$(cd "$W/j/project" && "$LEAN_TC/bin/lake" build SM.Model > "$W/j15.build" 2>&1 && "$LEAN_TC/bin/lake" env "$LEAN_TC/bin/lean" "$W/j15.lean" 2>&1)
{ [ "$(grep -cE '^inst SM\.\S*Box true$' <<< "$ji")" -ge 3 ] && ! grep -q ' false$' <<< "$(grep -v '_sizeOf_inst ' <<< "$ji")"; } \
  || why+="(j) Box's instances are not three with declaration ranges [$(tr '\n' ' ' <<< "$ji" | cut -c1-240)]; "
if [ -z "$sj" ]; then x=$(gate jr "$HJ")
  grep -qE "^SPEC-MUT-CONFIG model definition SM\.\S*Box is not read by the generator" <<< "$(mut jr)" \
    || why+="(j) red copy: gate exit $x, no CONFIG for an instance [$(mut jr | grep -v '^SPEC-MUT SM\.bump' | head -2 | tr '\n' ' ' | cut -c1-200)]; "
fi
if [ -n "$why" ]; then
  echo "c169_stmt_model_defs WRONG ${why%; }${sz:+ [and $sz]}${sj:+ [and $sj]}${sm:+ [and $sm]}"; exit 1
elif [ -n "$sz$sj$sm" ]; then
  echo "c169_stmt_model_defs ERROR setup: $sz$sj$sm"; exit 1
else
  echo "c169_stmt_model_defs OK (a) a listed statement naming the mutants, (b) through a Challenge definition in the namespace, (c) through one at the root: BADCOPY STATEMENT; (d) a model definition with a doc comment on its line, not declared: read by the generator, SPEC-MUT-CONFIG not in mutation.functions; (e) the same through a generator with v0.4.1's declaration head: SPEC-MUT-CONFIG model definition SM.st1 not read by the generator; (f) the same for Op2.next under a type of the model; (g)-(i) a doc comment over two lines closed before def (under a model function, under a theorem, a name like a compiler form): refused by the generator; (j) a derived and an anonymous instance (instances with declaration ranges, checked): PASS, and through a checker that reads no instance: SPEC-MUT-CONFIG; (k), (l) a quoted name with -- or a quote and a definition after it on its line: refused by the generator; (m) the same through a generator that reads it: SPEC-MUT-CONFIG model definition SM.bump.extra; (n) the same under an instance: SPEC-MUT-CONFIG model definition SM.gi.extra; (q) a separate def gi.repr beside instance gi, through it: SPEC-MUT-CONFIG model definition SM.gi.repr; (r), (s) a where-helper of a theorem, of an instance: SPEC-MUT-CONFIG; (t), (v) an interpolated string: refused by the generator (its quote char literal or its brace); (u) a def under a structure hidden by one, (w) one named Op2.mk, through a generator that reads them: SPEC-MUT-CONFIG; (x)-(z2) a char literal holding a quote after a number or !, a /--/ comment, a brace in a dbg_trace or s! string: refused by the generator, and through a generator that reads them, read (x, y) or SPEC-MUT-CONFIG SITES (z-z2: Lean's count against the text's); (s1)-(s4) n+1, a field default, a default argument's caller, an implication: SPEC-MUT-CONFIG SITES with the likely cause; (ao) the and-or cancellation (an && chain in a have type beside a prefix and): refused, with (ao2)-(ao4) an unspaced &&, a field default and an argument default with &&; (du) a short name declared twice: refused; (hd) a < before a later := in an equation-style definition: a site; (tp) example/opaque/class/universe end a block; (pd) a partial def with no site: PASS; (ia) if x && y, (eq) a one-line equation definition and (fo) a tactic's lone | before a site: PASS, all killed; (p8) the documented limit (an and/or filled in by unification beside a have-type chain): PASS, printed as info; (o) a raw string with a quote and a definition after it on its line: refused by the generator; (p) the same through a generator that reads it (and a where-block line reading like a helper named extra): SPEC-MUT-CONFIG model definition SM.hx.extra (Lean's ranges decide a helper)"
fi
