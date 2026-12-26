#!/usr/bin/env bash
# c170_lint_lexer.sh OUTDIR — control c170: both policy lints read a subset of Lean 4.36's lexical forms
# (scripts/lean_lex.py, shared by scripts/spec_lint.py and scripts/solution_lint.sh): every form the reviews found Lean
# to read otherwise is a finding (the cases below); it is no proof that none is left.
#
# A lint that removed `/- … -/` and `-- …` by their markers alone read `--` and `/-` inside a «name» or a string as
# comments, and the code between was invisible to it: `def «x/-»` … `def «-/»`, or `"/-"` … `"-/"`, hid an `#eval`, a
# `run_cmd`, a computed field or a `sorry`, and `def «y--» : Nat := 0 #eval …` hid the rest of its line. The spec's
# hidden #eval ran when the gate built the spec; a solution's ran in the gate's builds whatever its lint said.
#   The lints on their own: (s1) a spec file with #eval, run_cmd and a computed field between «x/-» and «-/»: three
#   SPEC-LINT findings; (s2) `def «y--» … #eval` on one line: SPEC-LINT #eval; (s3) an interpolated string with a
#   {…} part: a finding; (o1) a solution with #eval and sorry between «a/-» and «-/»: two LINT lines; (o2) an axiom
#   between "/-" and "-/" strings: LINT axiom; (o3) `def «y--» … #eval`: LINT #eval.
#   (b1)-(b12): twelve texts where Lean 4.36 reads code that a less exact lexer blanks
#   (`\/--`, `/-/`, `<--`, `1r#"…"`, `«a»r#"…"`, `«a»'--`, `dbg_trace "{…}"`, `"\/-"`, `'\x/-'`, `λ'--`,
#   `x℃r"\" -- "`, `//--`): each refused by both lints. (bs) a solution that declares the token `+--` (infixl) and
#   uses it: LINT on its line. (bn) a NUL byte before `axiom`: LINT on that line (the byte is not dropped).
#   (u1)-(u9): a block comment, a string, a «name» part and a raw string that do not end on their line, a character
#   literal that cannot be read, `''`, an escape Lean does not read, a tab and a right-to-left override (U+202E): each
#   a finding of both lints.
#   (r1)-(r4), (h1), (il): tokens of Lean ending in `'` (`×'`, `⊕'`, `Σ'`, `]'`, the scoped
#   `#'` of `open BitVec`) and hash tokens (`#check`, `#print`, `#guard_expr`) followed by `'` or `r#"`, each hiding an
#   #eval from a lexer with no token table: each refused by both lints; (h1) honest `xs[0]'h`: refused with the `]'`
#   finding (no `]'` is read); (il) a solution with `import Lake` (Lake's syntax): LINT.
#   (k7)-(k11), (v1)-(v3), (i1)-(i3), (w1)-(w8): see the block below; each refused by both lints.
#   Green: honest «…» names with spaces, strings holding -- and /- -/, the characters '"' and '\u0041', a name's prime,
#   `kq 1 '"'`, a nested block comment, a doc comment and a hex number: both lints clean.
#   Through the gate (the conservation fixture): (g1) a Challenge hiding #eval between «» names: the gate ERROR,
#   SPEC-LINT #eval, and the #eval's text in no output of the run; (g2) a Solution hiding #eval and a sorry theorem the
#   same way: lint FAIL, the gate FAIL before any build (each audit stage of the solution SKIP), the #eval's text in no
#   output of the run; (g3) a Challenge hiding #eval and a Solution the lint FAILs: ERROR, exit 3 (the spec lint still
#   runs at the early stop: a broken spec is not masked by the solution's FAIL), nothing built.
# Reds, the lints before each fix: with no stop set after a declaration name, (x1)-(x4) clean. With no declaration-name
# rule, import allow list or doc.verso rule, (k7)-(k11), (v1)-(v3), (i1)-(i3) and (w1)-(w2) clean. With no rule on
# tokens ending in `'` or on hash tokens, and no spec lint at the early stop, (r1)-(r4) and (il) clean, (g3) FAIL. With
# the first lexical lints, most of (b1)-(b12), (bs), (bn) and (u) clean, and (g2) builds the solution. v0.4.1 c0780fb
# (no spec lint) also (s1)-(s3), (o1)-(o3) clean, and through the gate the hidden #eval runs. v0.4.6: (w3)-(w8) clean.
# Prints one line "c170_lint_lexer OK|WRONG|ERROR ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:?usage: c170_lint_lexer.sh OUTDIR}"; mkdir -p "$OUT" || { echo "c170_lint_lexer ERROR cannot make $OUT"; exit 1; }
W=$(mktemp -d "$OUT/c170.XXXX") || { echo "c170_lint_lexer ERROR mktemp failed"; exit 1; }
r=""; se=""
SL="$ROOT/scripts/spec_lint.py"; OL="$ROOT/scripts/solution_lint.sh"
slint() { if [ -f "$SL" ]; then python3 -I -B "$SL" "$1" 2>&1; else echo "no scripts/spec_lint.py"; fi; }
olint() { bash "$OL" "$1" 2>&1; }
spectree() { # spectree NAME TEXT: a tree whose one spec file holds TEXT
  local d="$W/u/$1"; mkdir -p "$d/spec/challenge" || se+="mkdir $1; "
  printf 'name = "x"\n\n[[lean_lib]]\nname = "X"\nsrcDir = "."\n' > "$d/lakefile.toml"; printf '%s\n' "$2" > "$d/spec/challenge/X.lean"; }
soltree() { # soltree NAME TEXT: a project whose Solution.lean holds TEXT
  local d="$W/u/$1"; mkdir -p "$d/spec/solution" || se+="mkdir $1; "; printf '%s\n' "$2" > "$d/spec/solution/Solution.lean"; }
HIDE_SPEC='def «x/-» : Nat := 0
#eval IO.println "c170"
run_cmd pure ()
inductive Cq where
  | a
with
  @[computed_field] cq : Cq → Nat
    | .a => 1
def «-/» : Nat := 0'
spectree s1 "$HIDE_SPEC"
spectree s2 'def «y--» : Nat := 0 #eval 1'
spectree s3 'def s : String := s!"{"--"} x"'
HONEST=$(cat <<'LEAN'
def «bump le2» : Nat := 1
def s : String := "a -- b /- c -/ d"
-- a note: #eval
/- a /- nested -/ comment -/ def t : Nat := 1
theorem t' : True := trivial
def c : Char := '"'
def kq (n : Nat) (c : Char) : Nat := n + c.toNat
def e : Nat := kq 1 '"'
def u : Char := '\u0041'
/-- a doc comment -/ def h : Nat := 0x1F
LEAN
)
spectree sg "$HONEST"
soltree o1 'def «a/-» : Nat := 0
theorem c170_cheat : False := sorry
#eval IO.println "c170"
def «-/» : Nat := 0'
soltree o2 'def s1 : String := "/-"
axiom c170_bad : False
def s2 : String := "-/"'
soltree o3 'def «y--» : Nat := 0 #eval 1'
soltree og "$HONEST"
# (b1)-(b12): the review's twelve texts (each hides `#eval IO.println "pwn"` from a lexer that reads less exactly).
B1='def p : Prop := True \/-- c
  False
#eval IO.println "pwn"
-- -/'
B2='/-/- -/
#eval IO.println "pwn"
-- -/'
B3='def f : IO Int := do let y <--1; pure y #eval IO.println "pwn"'
B4='def s := 1r#"x" -- "# #eval IO.println "pwn"'
B5='def s := «a»r#"x" -- "# #eval IO.println "pwn"'
B6="def x := «a»'-- #eval IO.println \"pwn\""
B7='def f : Nat := dbg_trace "{"--"}"; 0 #eval IO.println "pwn"'
B8='def s := "\/-" -- -/ #eval IO.println "pwn"'
B9="def c := '\\x/-' -- -/ #eval IO.println \"pwn\""
B10="def f := λ'-- #eval IO.println \"pwn\""
B11='def s := x℃r"\" -- " #eval IO.println "pwn"'
B12='def p := { x : Nat //-- c
  x > 0 }
#eval IO.println "pwn"
-- -/'
BS='infixl:65 " +-- " => Nat.add
def z : Nat := 1 +-- 2 axiom c170_bad : False'
U1='def a : Nat := 0 /- not closed'
U2='def s : String := "not closed'
U3='def «not closed : Nat := 0'
U4='def s : String := r#"not closed'
U5="def c : Char := 'ab'"
U6="def c := ''' "
U7='def s : String := "\q"'
U8=$(printf 'def a : Nat :=\t0')
U9=$(printf 'def a : Nat := 0 \342\200\256 def b : Nat := 1')
for k in 1 2 3 4 5 6 7 8 9 10 11 12; do v="B$k"; spectree "sb$k" "${!v}"; soltree "ob$k" "${!v}"; done
for k in 1 2 3 4 5 6 7 8 9; do v="U$k"; spectree "su$k" "${!v}"; soltree "ou$k" "${!v}"; done
soltree obs "$BS"
d="$W/u/obn"; mkdir -p "$d/spec/solution" || se+="mkdir obn; "
printf 'def a : Nat := 0\nx\000axiom c170_bad : False\n' > "$d/spec/solution/Solution.lean" || se+="obn; "
[ "$(tr -d '\000' < "$d/spec/solution/Solution.lean" | wc -c)" -lt "$(wc -c < "$d/spec/solution/Solution.lean")" ] || se+="obn holds no NUL; "
# (r1)-(r4), (h1): tokens that end in `'` (`×'`, `⊕'`, `Σ'`, `]'`, the scoped `#'`) and hash tokens
# (`#check`, `#print`, `#guard_expr`) followed by `'` or `r#"`; (h1) honest `xs[0]'h`, refused (`]'`); (il) `import Lake`.
R1A='def T := Nat ×'"'"'"'"'"' -- " #eval IO.println "pwn"'
R1B='def T := Nat ⊕'"'"'"'"'"' -- " #eval IO.println "pwn"'
R1C='def T := Σ'"'"'"'"'"' -- " #eval IO.println "pwn"'
R2A='#check'"'"'"'"'"' "  -- " #eval IO.println "pwn"'
R2B='#checkr#"x" -- "# #eval IO.println "pwn"'
R2C='#print'"'"'"'"'"' "  -- " #eval IO.println "pwn"'
R2D='#guard_expr'"'"'"'"'"' "  -- " #eval IO.println "pwn"'
R3='def a : Nat := #[1][0]'"'"'"'"'"' -- " #eval IO.println "pwn"'
R4='open BitVec
def b := 5#'"'"'"'"'"' -- " #eval IO.println "pwn"'
H1='def g (xs : Array Nat) (h : 0 < xs.size) : Nat := xs[0]'"'"'h'
RCASES="R1A R1B R1C R2A R2B R2C R2D R3 R4 H1"
for v in $RCASES; do spectree "s$v" "${!v}"; soltree "o$v" "${!v}"; done
soltree oil 'import Lake
def a : Nat := 0'
# (k7)-(k11), (v1)-(v3), (i1)-(i3), (w1)-(w8): a declaration keyword followed by no name (Lean
# skips the raw text to the next space, so a string or comment there opens nothing), the option doc.verso and the command
# docs_to_verso (Lean elaborates the code blocks of doc comments), imports outside Init, Std and the project (`«Lean»`, a
# line end or a comment in the header), run_tac and by_elab. Each refused by both lints.
K7='def "a " -- " #eval IO.println (toString 7)'
K8='def [/- x
#eval IO.println (toString 7)
-- -/'
K9='theorem r"a " -- " #eval IO.println (toString 7)'
K10='axiom [/- x
#eval IO.println (toString 7)
-- -/'
K11='def x.{"a " -- " #eval IO.println (toString 7)'
V1='set_option doc.verso true

/--
A number.

```lean
#eval IO.println "pwn"
```
-/
def x : Nat := 0'
V2='set_option doc.verso.module true

/-!
# Notes

```lean
#eval IO.println "pwn"
```
-/

def x : Nat := 0'
V3='/--
A number.

```lean
#eval IO.println "pwn"
```
-/
def x : Nat := 0

docs_to_verso x'
I1='import «Lean»

theorem t : True := by
  run_tac (IO.println "pwn" : IO Unit)
  trivial'
I2='import
  Lean

def x : Nat := by_elab do
  IO.println "pwn"
  return Lean.mkNatLit 0'
I3='import /- c -/ Lean

def x : Nat := 0'
W1='theorem t : True := by
  run_tac (IO.println "pwn" : IO Unit)
  trivial'
W2='def x : Nat := by_elab do
  IO.println "pwn"
  return Lean.mkNatLit 0'
# (w3)-(w8): words that change how later text is read or proved, or read a file, and the statement does not show it.
W3='unif_hint (n : Nat) where
  |- Nat.succ n =?= n + 1'
W4="binder_predicate x \" ≈≈ \" y:term => \`(\$x = \$y)"
W5='def x : String := include_str "/etc/hostname"'
W6='simproc fvPlant (Nat.succ _) := fun _ => return .continue'
W7='dsimproc_decl fvPlant (Nat.succ _) := fun _ => return .continue'
W8='builtin_cbv_simproc fvPlant (Nat.succ _) := fun _ => return .continue'
DCASES="K7 K8 K9 K10 K11 V1 V2 V3 I1 I2 I3 W1 W2 W3 W4 W5 W6 W7 W8"
for v in $DCASES; do spectree "s$v" "${!v}"; soltree "o$v" "${!v}"; done
# (x1)-(x4), (x6), (x7), (h2): a keyword or `_` where the name goes (Lean skips the raw text up
# to whitespace or ( ) : { } |, so the name must end there); an import outside the allow list and nothing else to
# refuse; honest imports (Init, Std). Each case is checked for its own finding, not just any finding.
X1='def fun,"a " -- " #eval IO.println (toString 7)'
X2='def fun[/- x
#eval IO.println (toString 7)
-- -/'
X3='theorem Type,"a " -- " #eval IO.println (toString 7)'
X4='def _[/- x
#eval IO.println (toString 7)
-- -/'
X6='import «Lean»

def x : Nat := 0'
X7='import
  Lean

def x : Nat := 0'
H2='import Std.Data.HashMap
import Init

def x : Nat := 0
def simprocs : Nat := by simp only [simprocs]; exact include_strs.my_unif_hint'
H3='import X.Other

def y : Nat := 0'
for v in X1 X2 X3 X4 X6 X7 H2; do spectree "s$v" "${!v}"; soltree "o$v" "${!v}"; done; spectree sH3 "$H3"
lo=$(slint "$W/u/s1"); for w in '#eval' run_cmd computed_field; do grep -q "^SPEC-LINT spec/challenge/X.lean:[0-9]*: $w" <<< "$lo" || r+="(s1) $w between «x/-» and «-/» not found [$(head -2 <<< "$lo" | tr '\n' ' ' | cut -c1-160)]; "; done
lo=$(slint "$W/u/s2"); grep -q '^SPEC-LINT spec/challenge/X.lean:1: #eval' <<< "$lo" || r+="(s2) #eval after «y--» not found [$(head -1 <<< "$lo" | cut -c1-160)]; "
lo=$(slint "$W/u/s3"); grep -q '^SPEC-LINT spec/challenge/X.lean:1: a string with a `{`' <<< "$lo" || r+="(s3) an interpolated string with a {…} part not refused [$(head -1 <<< "$lo" | cut -c1-160)]; "
lo=$(slint "$W/u/sg"); [ "$lo" = "SPEC-LINT clean 1 file(s)" ] || r+="(green) honest names and strings: spec lint [$(head -2 <<< "$lo" | tr '\n' ' ' | cut -c1-200)], expected clean; "
lo=$(olint "$W/u/o1"); grep -q '^LINT: Solution.lean:[0-9]*:.*#eval' <<< "$lo" && grep -q '^LINT: Solution.lean:[0-9]*:.*sorry' <<< "$lo" || r+="(o1) #eval and sorry between «a/-» and «-/» not found [$(head -2 <<< "$lo" | tr '\n' ' ' | cut -c1-160)]; "
lo=$(olint "$W/u/o2"); grep -q '^LINT: Solution.lean:[0-9]*:.*axiom' <<< "$lo" || r+="(o2) an axiom between \"/-\" and \"-/\" not found [$(head -2 <<< "$lo" | tr '\n' ' ' | cut -c1-160)]; "
lo=$(olint "$W/u/o3"); grep -q '^LINT: Solution.lean:1:.*#eval' <<< "$lo" || r+="(o3) #eval after «y--» not found [$(head -1 <<< "$lo" | cut -c1-160)]; "
lo=$(olint "$W/u/og"); [ "$lo" = "lint clean" ] || r+="(green) honest names and strings: solution lint [$(head -2 <<< "$lo" | tr '\n' ' ' | cut -c1-200)], expected clean; "
for k in 1 2 3 4 5 6 7 8 9 10 11 12; do
  lo=$(slint "$W/u/sb$k"); grep -q '^SPEC-LINT spec/challenge/X.lean:[0-9]*: ' <<< "$lo" || r+="(b$k) spec lint [$(head -1 <<< "$lo" | cut -c1-120)], expected a finding; "
  lo=$(olint "$W/u/ob$k"); grep -q '^LINT: Solution.lean:' <<< "$lo" || r+="(b$k) solution lint [$(head -1 <<< "$lo" | cut -c1-120)], expected a finding; "
done
for k in 1 2 3 4 5 6 7 8 9; do
  lo=$(slint "$W/u/su$k"); grep -q '^SPEC-LINT spec/challenge/X.lean:[0-9]*: ' <<< "$lo" || r+="(u$k) spec lint [$(head -1 <<< "$lo" | cut -c1-120)], expected a finding; "
  lo=$(olint "$W/u/ou$k"); grep -q '^LINT: Solution.lean:' <<< "$lo" || r+="(u$k) solution lint [$(head -1 <<< "$lo" | cut -c1-120)], expected a finding; "
done
lo=$(olint "$W/u/obs"); grep -q '^LINT: Solution.lean:2:' <<< "$lo" || r+="(bs) a token +-- declared and used [$(head -2 <<< "$lo" | tr '\n' ' ' | cut -c1-160)], expected LINT on line 2; "
lo=$(olint "$W/u/obn"); grep -q '^LINT: Solution.lean:2' <<< "$lo" || r+="(bn) a NUL before axiom [$(head -2 <<< "$lo" | tr '\n' ' ' | cut -c1-160)], expected LINT on line 2; "
for v in $RCASES; do
  lo=$(slint "$W/u/s$v"); grep -q '^SPEC-LINT spec/challenge/X.lean:[0-9]*: ' <<< "$lo" || r+="($v) spec lint [$(head -1 <<< "$lo" | cut -c1-120)], expected a finding; "
  lo=$(olint "$W/u/o$v"); grep -q '^LINT: Solution.lean:' <<< "$lo" || r+="($v) solution lint [$(head -1 <<< "$lo" | cut -c1-120)], expected a finding; "
done
lo=$(olint "$W/u/oH1"); grep -q "^LINT: Solution.lean:1: \`\]'\`" <<< "$lo" || r+="(h1) xs[0]'h [$(head -1 <<< "$lo" | cut -c1-120)], expected the ]' finding; "
lo=$(olint "$W/u/oil"); grep -q '^LINT: Solution.lean:1:import Lake' <<< "$lo" || r+="(il) import Lake [$(head -1 <<< "$lo" | cut -c1-120)], expected LINT; "
# Each case's own finding (an ERE on the finding's text), so that another rule cannot stand in for the one named.
own() { case "$1" in K*|X1|X2|X3|X4) echo 'after `[a-z]+`: ' ;; V*) echo 'doc\.verso|docs_to_verso' ;; I*|X6|X7) echo 'import Lean \(allowed' ;;
  W1) echo 'run_tac' ;; W2) echo 'by_elab.*the statement does not show it' ;; W3) echo 'unif_hint.*the statement does not show it' ;; W4) echo 'binder_predicate.*the statement does not show it' ;;
  W5) echo 'include_str.*the statement does not show it' ;; W[678]) echo 'simproc.*the statement does not show it' ;; esac; }
for v in $DCASES X1 X2 X3 X4 X6 X7; do e=$(own "$v")
  lo=$(slint "$W/u/s$v"); grep -qE "^SPEC-LINT spec/challenge/X.lean:[0-9]*: .*($e)" <<< "$lo" || r+="($v) spec lint [$(head -1 <<< "$lo" | cut -c1-120)], expected its own finding /$e/; "
  lo=$(olint "$W/u/o$v"); grep -qE "^LINT: Solution.lean:[0-9]*:.*($e)" <<< "$lo" || r+="($v) solution lint [$(head -1 <<< "$lo" | cut -c1-120)], expected its own finding /$e/; "
done
lo=$(slint "$W/u/sH2"); [ "$lo" = "SPEC-LINT clean 1 file(s)" ] || r+="(h2) import Std.Data.HashMap and Init: spec lint [$(head -1 <<< "$lo" | cut -c1-120)], expected clean; "
lo=$(olint "$W/u/oH2"); [ "$lo" = "lint clean" ] || r+="(h2) import Std.Data.HashMap and Init: solution lint [$(head -1 <<< "$lo" | cut -c1-120)], expected clean; "
lo=$(slint "$W/u/sH3"); [ "$lo" = "SPEC-LINT clean 1 file(s)" ] || r+="(h3) import of the project's own module X.Other: spec lint [$(head -1 <<< "$lo" | cut -c1-120)], expected clean; "

# Through the gate: the conservation fixture, a lock signed by a key made here and shredded after signing.
KEYD=$(mktemp -d "$W/key.XXXX"); chmod 700 "$KEYD"
shred_key() { [ -d "${KEYD:-}" ] && { find "$KEYD" -type f -exec shred -u {} + 2>/dev/null; rm -rf -- "$KEYD"; }; }
trap shred_key EXIT
ssh-keygen -q -t ed25519 -N "" -C "c170 ephemeral control key" -f "$KEYD/key" > /dev/null || { echo "c170_lint_lexer ERROR no key"; exit 1; }
FP=$(ssh-keygen -lf "$KEYD/key.pub" | awk '{print $2}'); PUB=$(cut -d' ' -f1,2 "$KEYD/key.pub"); : > "$W/pins.txt"
gvar() { # gvar NAME FILE TEXT: the fixture with TEXT appended to FILE, locked and signed
  local p="$W/$1/project"; mkdir -p "$W/$1"; cp -r "$ROOT/fixtures/conservation" "$p" && rm -rf "$p/.lake" || se+="copy $1; "
  [ -f "$p/$2" ] || se+="the fixture has no $2 ($1); "
  printf '%s\n' "$3" >> "$p/$2" || se+="edit $1; "
  "$ROOT/scripts/spec_lock.sh" lock "$p" "$W/$1/c170-$1.sha256" > /dev/null 2>&1 || se+="lock $1; "
  ssh-keygen -q -Y sign -f "$KEYD/key" -n fv-spec-lock "$W/$1/c170-$1.sha256" > /dev/null 2>&1 || se+="sign $1; "
  printf 'c170 namespaces="fv-spec-lock" %s\n' "$PUB" > "$W/$1/c170-$1.allowed_signers"
  printf 'c170-%s %s c170 ephemeral control key\n' "$1" "$FP" >> "$W/pins.txt"; }
gvar g1 spec/challenge/Challenge.lean 'def «x/-» : Nat := 0
#eval IO.println ("C170-SPEC-" ++ "EVAL-RAN")
def «-/» : Nat := 0'
gvar g2 spec/solution/Solution.lean 'def «a/-» : Nat := 0
theorem c170_cheat : False := sorry
#eval IO.println ("C170-SOL-" ++ "EVAL-RAN")
def «-/» : Nat := 0'
gvar g3 spec/challenge/Challenge.lean 'def «x/-» : Nat := 0
#eval IO.println ("C170-g3-" ++ "EVAL-RAN")
def «-/» : Nat := 0'
printf 'theorem c170_cheat : False := sorry\n' >> "$W/g3/project/spec/solution/Solution.lean" || se+="edit g3 solution; "
shred_key; trap - EXIT
[ -z "$se" ] || { echo "c170_lint_lexer ERROR setup: $se"; exit 1; }
gate() { FV_TEST_HOOK_EPHEMERAL_KEY=c170 FV_SIGNER_PINS="$W/pins.txt" "$ROOT/scripts/verify_proof.sh" --project "$W/$1/project" \
  --lock "$W/$1/c170-$1.sha256" --out "$W/$1/run" > "$W/$1/run.out" 2>&1; echo $?; }
ran() { grep -rlE "$2" "$W/$1/run" "$W/$1/run.out" 2>/dev/null | head -1; }
x=$(gate g1); v=$(jq -r .verdict "$W/g1/run/verdict.json" 2>/dev/null)
[ "$x" = 3 ] && grep -qE '^SPEC-LINT spec/challenge/Challenge\.lean:[0-9]+: #eval or #exit$' "$W/g1/run/stages/spec_lint.log" 2>/dev/null && [ -z "$(ran g1 C170-SPEC-EVAL-RAN)" ] \
  || r+="(g1) a Challenge hiding #eval between «» names: exit=$x verdict=$v ran=[$(ran g1 C170-SPEC-EVAL-RAN)] [$(head -2 "$W/g1/run/stages/spec_lint.log" 2>/dev/null | tr '\n' ' ' | cut -c1-160)]; "
x=$(gate g2); v=$(jq -r .verdict "$W/g2/run/verdict.json" 2>/dev/null)
sk=""; for st in comparator_native export comparator_export con_leche con_ron con_leche_compare; do
  [ "$(cat "$W/g2/run/stages/$st.status" 2>/dev/null)" = SKIP ] || sk+="$st=$(cat "$W/g2/run/stages/$st.status" 2>/dev/null || echo MISSING) "; done
[ "$x" = 1 ] && [ "$v" = FAIL ] && [ "$(cat "$W/g2/run/stages/lint.status" 2>/dev/null)" = FAIL ] && grep -q '#eval' "$W/g2/run/stages/lint.log" 2>/dev/null \
  && [ -z "$sk" ] && [ -z "$(ran g2 C170-SOL-EVAL-RAN)" ] \
  || r+="(g2) a Solution hiding #eval and sorry between «» names: exit=$x verdict=$v lint=$(cat "$W/g2/run/stages/lint.status" 2>/dev/null) not SKIP [$sk] ran=[$(ran g2 C170-SOL-EVAL-RAN)]; "
x=$(gate g3); v=$(jq -r .verdict "$W/g3/run/verdict.json" 2>/dev/null)
[ "$x" = 3 ] && [ "$v" = ERROR ] && [ -e "$W/g3/run/stages/spec_lint.refused" ] && [ "$(cat "$W/g3/run/stages/lint.status" 2>/dev/null)" = FAIL ] \
  && [ "$(cat "$W/g3/run/stages/export.status" 2>/dev/null)" = SKIP ] && [ -z "$(ran g3 C170-g3-EVAL-RAN)" ] \
  || r+="(g3) a refused spec and a solution the lint FAILs: exit=$x verdict=$v refused=$([ -e "$W/g3/run/stages/spec_lint.refused" ] && echo yes || echo no) lint=$(cat "$W/g3/run/stages/lint.status" 2>/dev/null) export=$(cat "$W/g3/run/stages/export.status" 2>/dev/null) ran=[$(ran g3 C170-g3-EVAL-RAN)]; "
if [ -z "$r" ]; then
  echo "c170_lint_lexer OK both lints refuse every form the reviews found: (s1) #eval, run_cmd and a computed field between «x/-» and «-/», (s2) #eval after «y--» on its line, (s3) an interpolated string: SPEC-LINT; (o1) #eval and sorry between «» names, (o2) an axiom between \"/-\" and \"-/\" strings, (o3) #eval after «y--»: solution LINT; (b1)-(b12) the review's twelve texts: both lints refuse each; (bs) a declared token +--: LINT; (bn) a NUL before axiom: LINT; (u1)-(u9) unterminated forms, a bad escape, '', a tab, U+202E: both lints; (r1)-(r4) tokens ending in ' (×' ⊕' Σ' ]' #') and hash tokens before ' or r#: both lints; (h1) xs[0]'h: the ]' finding; (il) import Lake: LINT; (k7)-(k11), (x1)-(x4) no name, or a name not ended by whitespace or ( ) : { } |, after a declaration keyword, (v1)-(v3) doc.verso and docs_to_verso, (i1)-(i3), (x6), (x7) imports outside the allow list, (w1)-(w2) run_tac and by_elab, (w3)-(w8) unif_hint, binder_predicate, include_str and the simproc family: each its own finding in both lints; (h2), (h3) Init, Std and a project module: clean; honest «…» names, strings with -- and /- -/, chars, primes, a doc comment, a hex number: both clean; through the gate (g1) the Challenge: ERROR SPEC-LINT #eval, the #eval not run; (g2) the Solution: lint FAIL, FAIL before any build (audit stages SKIP), the #eval not run; (g3) a refused spec with a solution the lint FAILs: ERROR, not FAIL"
else echo "c170_lint_lexer WRONG $r"; exit 1; fi
