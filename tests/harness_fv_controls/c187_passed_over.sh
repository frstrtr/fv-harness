#!/usr/bin/env bash
# c187_passed_over.sh OUTDIR — control c187: the gate says which places of a model its mutants never change.
#   (a) for each shipped spec the generator's module is the locked one, byte for byte, and holds no word of the new line;
#   (b) `spec_mutate.py --passed` on a model written for its reading: each kind counted once per place; a place that a
#       pattern changes, a comment, a string, a projection `x.1`, `<*>`, `/\` and the header's numbers not counted;
#   (c) scripts/spec_check.sh on fixtures/conservation: exit 20 as before; the line SPEC-MUT-PASSED-OVER and passed_over
#       in spec_mutation.json say feeOf's `*`, `/` and two numbers; no hint;
#   (d) a model with only `*`, `/` and a number, declared and not declared: exit 21 with the reasons of before ("no
#       mutation site", "no mutant index"), the line, and the line SPEC-MUT-HINT;
#   (e) closure.md's lines for passed_over, and none for a verdict without the field (that CLOSE writes them: c174 (a)).
# Reds, each on a copy of the harness: (r1) the stage without its line: (c) finds no line and an empty passed_over; (r2)
# no hint: (d) finds none; (r3) a count that reads comments and strings: (b) finds other numbers.
# Prints one line "c187_passed_over OK|WRONG|ERROR ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:?usage: c187_passed_over.sh OUTDIR}"
err() { echo "c187_passed_over ERROR $*"; exit 1; }
mkdir -p "$OUT" && W=$(mktemp -d "$OUT/c187.XXXX") && W=$(cd "$W" && pwd) || err "cannot make a directory under $OUT"
why=""
gen() { python3 -I -B "$1/scripts/spec_mutate.py" "${@:2}"; }
red() { # red NAME FILE OLD NEW: a copy of the harness with the one occurrence of OLD in FILE replaced
  mkdir "$W/$1" && bash "$ROOT/tests/harness_fv_controls/lib_copy.sh" "$W/$1" --exclude=./tests --exclude=./examples --exclude=./fuzz \
    && python3 -I - "$W/$1/$2" "$3" "$4" <<'PY' || err "the red $1 did not apply"
import sys
p, a, b = sys.argv[1:]; s = open(p, encoding="utf-8").read()
if s.count(a) != 1: sys.exit(1)
open(p, "w", encoding="utf-8").write(s.replace(a, b))
PY
}

# (a)
n=0
while IFS= read -r c; do
  p=$(dirname "$c"); m=$(jq -r '.mutation.module // empty' "$c"); [ -n "$m" ] || continue
  n=$((n + 1)); f="$p/spec/challenge/${m//.//}.lean"
  gen "$ROOT" "$p" > "$W/gen.lean" 2> "$W/gen.err" && cmp -s "$W/gen.lean" "$f" || why+="(a) ${p#"$ROOT"/}: not the locked module [$(head -c 200 "$W/gen.err")]; "
  grep -qi 'passed.over' "$W/gen.lean" && why+="(a) ${p#"$ROOT"/}: the module speaks of the places passed over; "
done < <(find "$ROOT/fixtures" "$ROOT/examples" -name comparator.json -not -path '*/.lake/*' | LC_ALL=C sort)
[ "$n" = 9 ] || why+="(a) $n specs with a mutation section, expected 9; "

# (b)
mkdir -p "$W/b/spec/challenge/B"
cat > "$W/b/spec/challenge/B/Model.lean" <<'L'
namespace B

/-- 7 * 7 / 7 % 7 in a comment. -/
def plain (x y : Nat) : Nat := x * y / 10000 -- 5 * 5
def none1 (x y : Nat) : Nat := x + y + 1
def head (x : Nat := 77) : Nat := x
def proj (p : Nat × Nat) (s : String) : Bool := p.1 == p.2 && s == "8 * 8 / 8"
def pow (x : Nat) : Nat := 2 ^ 64 - x % 0x10
def bits (x y : Nat) : Nat := (x &&& y) ||| (x <<< 3) ^^^ y
def flag (b c : Bool) (x : Nat) : Nat := if b then 0 else if x < 5 then x + 10 else 1
def arms (o : Option Nat) : Nat :=
  match o with
  | some 9 => 9
  | some n => n
  | none => 0
def lift (f : Option (Nat → Nat)) (x : Option Nat) : Option Nat := f <*> x
def bv (x : BitVec 8) : BitVec 8 := x + 5#8
def calls (x y : Nat) : Nat := (x.div y).mul (Nat.sub x y)
def logic (b c : Bool) (x : Nat) : Bool := !b ^^ (Nat.ble x 7) || (bif c then b else !c) && x != 3
def neg (x : Int) : Int := if x < 0 then -x else x - 2
def dvd (x : Nat) : Bool := decide (3 ∣ x)
def real : Float := 1.5

end B
L
jq -n '{mutation: {module: "Mutants", imports: ["B.Model"], model_file: "spec/challenge/B/Model.lean", namespace: "B", functions: []}}' > "$W/b/comparator.json"
cat > "$W/b.want" <<'L'
plain:*=1,/=1,number=1
pow:%=1,^=1,number=3
bits:bits=4,number=1
flag:number=2,zero-or-one=2,if=1
arms:number=1,zero-or-one=1,arm=3
bv:number=1
calls:call=3
logic:number=2,!=2,^^=1,bif=1,call=1
neg:number=1,zero-or-one=1,unary-minus=1
dvd:number=1,dvd=1
real:number=1
L
gen "$ROOT" --passed "$W/b" > "$W/b.out" 2>&1; cmp -s "$W/b.want" "$W/b.out" || why+="(b) other counts: $(diff "$W/b.want" "$W/b.out" | grep '^[<>]' | tr '\n' ' ' | cut -c1-400); "

# (c), (d): the gate's spec stages on drafts
draft() { mkdir "$W/$1" && cp -r "$ROOT/fixtures/conservation" "$W/$1/project" && rm -rf "${W:?}/$1/project/.lake" || err "copy $1"; }
draft c
rate() { # rate NAME FUNCTIONS: the fixture, its mutation section about a second model file that only multiplies and divides
  draft "$1"; local p="$W/$1/project" s
  printf 'namespace FV\n\n/-- The fee on `x`. -/\ndef rate (x b : Nat) : Nat := x * b / 10000\n\nend FV\n' > "$p/spec/challenge/FVSpec/Rate.lean"
  jq --argjson f "$2" '.mutation.model_file = "spec/challenge/FVSpec/Rate.lean" | .mutation.imports = ["FVSpec.Rate"] | .mutation.functions = $f' "$p/comparator.json" > "$W/$1/c.json" \
    && mv "$W/$1/c.json" "$p/comparator.json" && gen "$ROOT" "$p" > "$W/$1/m.lean" && mv "$W/$1/m.lean" "$p/spec/challenge/Mutants.lean" || err "the draft $1"
  s="$p/spec/challenge/Challenge.lean"
  python3 -I - "$s" <<'PY' || err "the Challenge of $1"
import sys
s = open(sys.argv[1], encoding="utf-8").read(); i = s.index("/-! ## Spec methods")
open(sys.argv[1], "w", encoding="utf-8").write(s[:i] + "end FV\n")
PY
}
rate d1 '["rate"]'; rate d2 '[]'
red r1 scripts/spec_stages.sh '    echo "SPEC-MUT-PASSED-OVER $(' '    : "SPEC-MUT-PASSED-OVER $('
red r2 scripts/spec_stages.sh '    echo "SPEC-MUT-HINT this check' '    : "SPEC-MUT-HINT this check'
red r3 scripts/spec_mutate.py '    code, arms = code_mask(body), pattern_mask(body, code_mask(body))' '    code, arms = [True] * len(body), pattern_mask(body, code_mask(body))'
sc() { mkdir "$W/$1/$3" || return 99; LC_ALL=C "$2/scripts/spec_check.sh" --project "$W/$1/project" --out "$W/$1/$3" > "$W/$1/$3.txt" 2>&1; echo $? > "$W/$1/$3.exit"; }
export -f sc; export W
printf '%s\n' "c $ROOT out" "d1 $ROOT out" "d2 $ROOT out" "c $W/r1 r1" "d1 $W/r2 r2" | xargs -P 2 -L 1 bash -c 'sc "$@"' _
ex() { cat "$W/$1/$2.exit" 2>/dev/null || echo none; }
rd() { sed -n 's/^run //p' "$W/$1/$2.txt"; }
WANT='[{"function":"feeOf","places":{"*":1,"/":1,"number":2}}]'
check_c() { # check_c TAG: what is wrong with a run on (c)
  local x; x=$(ex c "$1"); [ "$x" = 20 ] || echo -n "exit $x, expected 20 [$(tail -1 "$W/c/$1.txt" | cut -c1-200)]; "
  grep -qxF 'SPEC-MUT-PASSED-OVER feeOf:*=1,/=1,number=2 (calls of other library functions are not counted)' "$W/c/$1.txt" || echo -n "no line of the places passed over; "
  x=$(jq -c .passed_over "$(rd c "$1")/spec_mutation.json" 2>&1); [ "$x" = "$WANT" ] || echo -n "passed_over is $(cut -c1-160 <<< "$x"); "
  ! grep -q '^SPEC-MUT-HINT' "$W/c/$1.txt" || echo -n "a hint without need; "; }
w=$(check_c out); [ -z "$w" ] || why+="(c) $w"
check_d() { # check_d NAME TAG REASON
  local x; x=$(ex "$1" "$2"); [ "$x" = 21 ] || echo -n "exit $x, expected 21 [$(tail -1 "$W/$1/$2.txt" | cut -c1-200)]; "
  grep -qxF "SPEC-MUT-CONFIG $3" "$W/$1/$2.txt" || echo -n "not the reason \"$3\"; "
  grep -qxF 'SPEC-MUT-PASSED-OVER rate:*=1,/=1,number=1 (calls of other library functions are not counted)' "$W/$1/$2.txt" || echo -n "no line of the places passed over; "
  [ "$(grep -c '^SPEC-MUT-HINT this check changes the model at one place' "$W/$1/$2.txt")" = 1 ] || echo -n "no hint; "; }
w=$(check_d d1 out 'declared function rate has no mutant (no mutation site)'); [ -z "$w" ] || why+="(d) declared: $w"
w=$(check_d d2 out 'the generator produced no mutant index'); [ -z "$w" ] || why+="(d) not declared: $w"

# (e)
md() { python3 -I -B - "$ROOT/scripts" "$1" <<'PY'
import json, sys
sys.path.insert(0, sys.argv[1])
import formal_task
print("\n".join(formal_task.passed_over_md(json.loads(sys.argv[2]))))
PY
}
x=$(md "$WANT" 2>&1); [ "$x" = '- spec_mutation, passed over (no pattern changes these places; no mutant says anything about them): feeOf 1 x *, 1 x /, 2 x number' ] || why+="(e) closure line [$(cut -c1-200 <<< "$x")]; "
x=$(md '[]' 2>&1); [ -z "$x" ] || why+="(e) a line for nothing [$(cut -c1-200 <<< "$x")]; "

# the reds
w=$(check_c r1); grep -q 'no line of the places' <<< "$w" && grep -qF 'passed_over is []' <<< "$w" && ! grep -q 'exit' <<< "$w" || why+="(red r1) the stage without its line is not found [$w]; "
w=$(check_d d1 r2 'declared function rate has no mutant (no mutation site)'); [ "$w" = "no hint; " ] || why+="(red r2) the missing hint is not found [$w]; "
gen "$W/r3" --passed "$W/b" > "$W/b-r3.out" 2>&1; ! cmp -s "$W/b.want" "$W/b-r3.out" && grep -q '^plain:\*=2,/=1,number=3' "$W/b-r3.out" || why+="(red r3) a count over comments is not found [$(head -1 "$W/b-r3.out" | cut -c1-120)]; "

if [ -z "$why" ]; then
  echo "c187_passed_over OK (a) the generator's module is the locked one for $n specs; (b) the places of each kind counted, none in comments, strings, projections or a header; (c) conservation: exit 20, the line and passed_over say feeOf's *, / and two numbers; (d) a model with only * and /: exit 21 with the reasons of before and the hint; (e) the closure's line; reds: no line, no hint, comments counted: found"
else
  echo "c187_passed_over WRONG $why"; exit 1
fi
