#!/usr/bin/env bash
# c168_mutate_reparse.sh OUTDIR — control c168: the generator (scripts/spec_mutate.py) does not mutate an `&&` or `||`
# whose swap would change how its expression parses. `&&` binds tighter than `||`, so with another `&&` or `||` in the
# same expression (same bracket group, same depth, same separators) a swapped operator can regroup the chain:
# `a && b && c` with its first `&&` swapped reads `a || (b && c)`, not the function with one operator changed. Such a
# site is listed in the header line `-- unmutated: ...` (every model function's) and counted in the coverage; the gate
# counts it with the function's mutants of its kind. On a model with:
#   (a) `a && b && c`: both sites unmutated, listed, coverage 2;
#   (b) `(a && b) && c`: both mutated, as `(a || b) && c` and `(a && b) || c`;
#   (c) `a || b && c`: both unmutated (the `||` is not a separator of the `&&` through either of its bars);
#   (d) `if a && b then true else c && d`: both mutated (`then` and `else` separate them);
#   (e) a chain over three lines (`a &&` / `b ||` / `c`): both unmutated;
#   (f) `xs.any (fun x => x && a) && a`: both mutated (different depths);
#   (g) the shipped specs: the generator's output for fixtures/conservation, every examples/*/lean spec and the
#       spec-methods control project equals its locked Mutants.lean byte for byte (none has such a chain).
#   (h) sibling groups `(a && b) || (c && d)`, `(a || b) && (c || d)`, `both2 (a && b) (c && d)`: every site mutated;
#   (i) `if x && y then (a && b && c) else false`: the first && mutated, the chain's two unmutated; (j) `a && s == '(' &&
#   b`: the == mutated, the chain unmutated; (k) `s == '\\' && a`: a character literal (an escape) is read as one, the && is mutated;
#   an undeclared function's chain is listed too; (o) `a && b ^^ c`: ^^ (33) is a chain operator, the && unmutated; (p)
#   `x && fun' && y`: fun' is a name, not the separator fun, both unmutated; (q)-(t) names and brackets (below); (u)
#   closure.md's lines for the unmutated sites. Then (l)-(n) through the gate (below). Red: the generator of v0.4.2 before this control (3b779be) mutates every site:
# (a), (c) and (e) give mutants that regroup, red-v042.txt. Prints one line "c168_mutate_reparse OK|WRONG|ERROR ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:?usage: c168_mutate_reparse.sh OUTDIR}"; mkdir -p "$OUT" || { echo "c168_mutate_reparse ERROR cannot make $OUT"; exit 1; }
W=$(mktemp -d "$OUT/c168.XXXX") || { echo "c168_mutate_reparse ERROR mktemp failed"; exit 1; }
P="$W/project"; cp -r "$ROOT/tests/harness_fv_controls/spec_methods/project" "$P" && rm -rf "$P/.lake" || { echo "c168_mutate_reparse ERROR copy"; exit 1; }
M="$P/spec/challenge/SM/Model.lean"
python3 -I - "$M" <<'PY' || { echo "c168_mutate_reparse ERROR model edit"; exit 1; }
import sys
p = sys.argv[1]; s = open(p).read()
add = """def ga (a b c : Bool) : Bool :=
  a && b && c

def gb (a b c : Bool) : Bool :=
  (a && b) && c

def gc (a b c : Bool) : Bool := a || b && c

def gd (a b c d : Bool) : Bool := if a && b then true else c && d

def ge (a b c : Bool) : Bool :=
  a &&
    b ||
    c

def gf (xs : List Bool) (a : Bool) : Bool := xs.any (fun x => x && a) && a

def gs1 (a b c d : Bool) : Bool := (a && b) || (c && d)

def gs2 (a b c d : Bool) : Bool := (a || b) && (c || d)

def both2 (x _y : Bool) : Bool := x

def gs3 (a b c d : Bool) : Bool := both2 (a && b) (c && d)

def gm (x y a b c : Bool) : Bool := if x && y then (a && b && c) else false

def gq (a b : Bool) (s : Char) : Bool := a && s == '(' && b

def gr (a : Bool) (s : Char) : Bool := s == '\\\\' && a

def gu (a b c : Bool) : Bool := a && b && c

def gx (a b c : Bool) : Bool := a && b ^^ c

def gw (x y fun' : Bool) : Bool := x && fun' && y

theorem gt.one : 1 = 1 := rfl

def gt (n : Nat) (h : 1 = 1 := gt.one) : Nat := n + 1

def Gp.step.go (k : Nat) : Nat := k * 2

def Gp.step (n : Nat) : Nat := Gp.step.go n + 1

def gn (s : List (Nat × Nat)) (i j : Nat) (p q : Bool) : Bool := p && s.contains ⟨i, j⟩ && q

def gk (ok : Nat × Bool → Bool) (n : Nat) (a b : Bool) : Bool := ok ⟨n, a && b⟩ && a

def gl (a b c : Bool) : Bool :=
  let x := a && b
  x && c

namespace gz2
theorem pos : True := trivial
end gz2

def gz2 (n : Nat) : Nat := n + 1

def gy (n : Nat) (h : True := gz2.pos) : Nat := gz2 n

namespace gz3
noncomputable section
end
theorem pos : True := trivial
end gz3

def gz3 (n : Nat) : Nat := n + 1

def gy3 (n : Nat) (h : True := gz3.pos) : Nat := gz3 n

def gl2 (a b c : Bool) : Bool :=
  let ok := a &&
    b && c
  ok

end SM
"""
assert s.count("\nend SM\n") == 1
add = add.replace("end SM\n", "def gr2 (n : Nat) : Nat := n + 1\n\ndef gy4 (n : Nat) (h : True := gr2.pos) : Nat := gr2 n\n\nend SM\n")
open(p, "w").write(s.replace("\nend SM\n", "\n" + add) + "\ntheorem gr2.pos : True := trivial\n")   # root level, after the namespace
PY
jq '.mutation.functions += ["ga","gb","gc","gd","ge","gf","gs1","gs2","gs3","gm","gq","gr","gx","gw","gt","Gp.step","gn","gk","gl","gz2","gz3","gl2","gr2"]' "$P/comparator.json" > "$P/c.json" && mv "$P/c.json" "$P/comparator.json"
G="$W/Mutants.lean"
python3 -I -B "$ROOT/scripts/spec_mutate.py" "$P" > "$G" 2> "$W/gen.err" || { echo "c168_mutate_reparse ERROR generator: $(tail -1 "$W/gen.err")"; exit 1; }
why=""
cov=$(sed -n 's/^-- coverage: //p' "$G"); un=$(sed -n 's/^-- unmutated: //p' "$G")
want_cov="ga:2 gb:2 gc:2 gd:2 ge:2 gf:2 gs1:3 gs2:3 gs3:2 gm:3 gq:3 gr:2 gu:2 gx:1 gw:2 gt:2 Gp.step.go:0 Gp.step:2 gn:2 gk:2 gl:2 gz2:2 gy:0"
for c in $want_cov; do grep -qw -- "$c" <<< "$cov" || why+="coverage wants $c [$cov]; "; done
want_un="ga:and-or@spec/challenge/SM/Model.lean:10 ga:and-or@spec/challenge/SM/Model.lean:10 gc:or-and@spec/challenge/SM/Model.lean:15 gc:and-or@spec/challenge/SM/Model.lean:15 ge:and-or@spec/challenge/SM/Model.lean:20 ge:or-and@spec/challenge/SM/Model.lean:21 gm:and-or@spec/challenge/SM/Model.lean:34 gm:and-or@spec/challenge/SM/Model.lean:34 gq:and-or@spec/challenge/SM/Model.lean:36 gq:and-or@spec/challenge/SM/Model.lean:36 gu:and-or@spec/challenge/SM/Model.lean:40 gu:and-or@spec/challenge/SM/Model.lean:40 gx:and-or@spec/challenge/SM/Model.lean:42 gw:and-or@spec/challenge/SM/Model.lean:44 gw:and-or@spec/challenge/SM/Model.lean:44 gn:and-or@spec/challenge/SM/Model.lean:54 gn:and-or@spec/challenge/SM/Model.lean:54 gl2:and-or@spec/challenge/SM/Model.lean:81 gl2:and-or@spec/challenge/SM/Model.lean:82"
[ "${un% (would reparse*}" = "$want_un" ] || why+="unmutated [$un], want [$want_un]; "
grep -q '(would reparse: another && or || in the same expression; parenthesize to mutate it)$' <<< "$un" || why+="the unmutated line has no reason; "
for t in '(a || b) && c' '(a && b) || c'; do grep -qF "  $t" "$G" || why+="(b) no mutant [$t]; "; done
for t in 'if a || b then true else c && d' 'if a && b then true else c || d' 'xs.any (fun x => x || a) && a' 'xs.any (fun x => x && a) || a'; do
  grep -qF "$t" "$G" || why+="(d)/(f) no mutant [$t]; "; done
grep -qE '^def (ga|gc|ge)_mut' "$G" && why+="a mutant of ga, gc or ge was made: [$(grep -oE '^def (ga|gc|ge)_mut[0-9]+' "$G" | tr '\n' ' ')]; "
# (h) sibling groups: every site mutated
for t in '(a || b) || (c && d)' '(a && b) && (c && d)' '(a && b) || (c || d)' '(a && b) || (c && d)' '(a || b) || (c || d)' '(a || b) && (c && d)' \
    'both2 (a || b) (c && d)' 'both2 (a && b) (c || d)'; do grep -qF "$t" "$G" || why+="(h) no mutant [$t]; "; done
# (i) gm: its first && mutated, the chain's two unmutated (listed above); (j) gq: its == mutated, its chain unmutated
grep -qF 'if x || y then (a && b && c) else false' "$G" || why+="(i) no mutant of gm's first &&; "
[ "$(grep -c '^/-- mutant [0-9]* of `gm`' "$G")" = 1 ] || why+="(i) gm has not exactly one mutant; "
grep -qF "a && s != '(' && b" "$G" && [ "$(grep -c '^/-- mutant [0-9]* of `gq`' "$G")" = 1 ] || why+="(j) gq: not one eq-ne mutant; "
# (q) a theorem gt.one beside gt, and a model function Gp.step.go beside Gp.step: neither is a reference to gt or
# Gp.step (only a helper declared in the function's own block is), so no rename and no copy
grep -qxF "def gt_mut1 (n : Nat) (h : 1 = 1 := gt.one) : Nat := n" "$G" || why+="(q) gt_mut1 [$(grep -m1 '^def gt_mut1' "$G")]; "
grep -qxF "def Gp.step_mut1 (n : Nat) : Nat := Gp.step.go n" "$G" || why+="(q) Gp.step_mut1 [$(grep -m1 '^def Gp.step_mut1' "$G")]; "
grep -q 'Gp\.step\.go_step_mut\|gt_mut[0-9]*\.one\|Gp\.step_mut[0-9]*\.go' "$G" && why+="(q) a false copy or rename: [$(grep -o 'Gp\.step\.go_step_mut[0-9]*\|gt_mut[0-9]*\.one\|Gp\.step_mut[0-9]*\.go' "$G" | sort -u | tr '\n' ' ')]; "
# (r) brackets of every kind: p && s.contains ⟨i, j⟩ && q is one chain (unmutated); ok ⟨n, a && b⟩ && a: two
# expressions (both mutated); (s) the end of a let line separates: let x := a && b / x && c, both mutated; (t) a
# theorem pos inside namespace gz2 is gz2.pos, not a reference to gz2: gy's copy keeps it
for t in "ok ⟨n, a || b⟩ && a" "ok ⟨n, a && b⟩ || a" "  let x := a || b" "  x || c" "def gy_gz2_mut1 (n : Nat) (h : True := gz2.pos) : Nat := gz2_mut1 n"; do
  grep -qF -- "$t" "$G" || why+="(r)-(t) no [$t]; "; done
grep -qE '^def gn_mut' "$G" && why+="(r) gn mutated; "
# (s2) a let value going on to the next line (`let ok := a &&` / `b && c`): one expression, both unmutated
grep -qE '^def gl2_mut' "$G" && why+="(s2) gl2 mutated; "
# (t2) `noncomputable section` ... `end` inside namespace gz3 does not end the namespace: gz3.pos is kept
grep -qxF "def gy3_gz3_mut1 (n : Nat) (h : True := gz3.pos) : Nat := gz3_mut1 n" "$G" || why+="(t2) [$(grep -m1 '^def gy3_gz3_mut1' "$G")]; "
# (v) the declarations the gate passes to the checker (spec_mutate.py --decls): full names (a root-level one stays at
# the root), one-line `set_option ... in def`, `open ... in def`, `instance (priority := ...)`, nothing after #exit
DP="$W/decls"; cp -r "$ROOT/tests/harness_fv_controls/spec_methods/project" "$DP" && rm -rf "$DP/.lake"
printf 'theorem g.go : True := trivial\n\n' | cat - "$DP/spec/challenge/SM/Model.lean" > "$DP/m.t" && mv "$DP/m.t" "$DP/spec/challenge/SM/Model.lean"
python3 -I - "$DP/spec/challenge/SM/Model.lean" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
s = s.replace("\nend SM\n", "\nset_option maxRecDepth 1000 in def gv.a : Nat := 1\nopen Nat in def gv.b : Nat := 2\n"
              "instance (priority := low) gv.i : Inhabited Nat := ⟨0⟩\n\nend SM\n\n#exit\n\ntheorem SM.late : True := trivial\n")
open(p, "w").write(s)
PY
dl=$(python3 -I -B "$ROOT/scripts/spec_mutate.py" --decls "$DP" 2>&1 | paste -sd' ' -)
[ "$dl" = "g.go SM.bump SM.gv.a SM.gv.b SM.gv.i" ] || why+="(v) --decls [$dl], want [g.go SM.bump SM.gv.a SM.gv.b SM.gv.i]; "
# (x) a model name with a component like Lean's forms is refused also when «quoted» or when the helper's binders
# follow on the next line; (y) the generator reads a definition with a doc comment on its line, two attributes, an
# indented one, a nonrec one and an abbrev in a section: in the coverage and in --defs (the checker's cross-check)
for c in 'x1:_sparseCasesOn_1:def gq1 (n : Nat) : Nat := «_sparseCasesOn_1» n\nwhere «_sparseCasesOn_1» (k : Nat) : Nat := k' \
         'x2:_sunfold:def gq2 (n : Nat) : Nat := _sunfold n\nwhere\n  _sunfold\n    (k : Nat) : Nat := k'; do
  id=${c%%:*}; r=${c#*:}; comp=${r%%:*}; txt=${r#*:}
  RP="$W/$id"; cp -r "$ROOT/tests/harness_fv_controls/spec_methods/project" "$RP" && rm -rf "$RP/.lake"
  awk -v t="$(printf "$txt")" '/^end SM$/{print t; print ""} {print}' "$RP/spec/challenge/SM/Model.lean" > "$RP/m.t" && mv "$RP/m.t" "$RP/spec/challenge/SM/Model.lean"
  e=$(python3 -I -B "$ROOT/scripts/spec_mutate.py" "$RP" 2>&1 > /dev/null | tail -1)
  grep -qF "has the component $comp, a form Lean and its compiler make" <<< "$e" || why+="($id) no refusal of $comp [$(cut -c1-160 <<< "$e")]; "
done
YP="$W/defs"; cp -r "$ROOT/tests/harness_fv_controls/spec_methods/project" "$YP" && rm -rf "$YP/.lake"
awk -v t="$(printf '/-- the step -/ def st1 (n : Nat) : Nat := n + 1\n\n@[simp] @[inline] def st2 (n : Nat) : Nat := n + 1\n\n  def st3 (n : Nat) : Nat := n + 1\n\nnonrec def st4 (n : Nat) : Nat := n + 1\n\nsection\nabbrev ab1 (n : Nat) : Nat := n\nend')" \
  '/^end SM$/{print t; print ""} {print}' "$YP/spec/challenge/SM/Model.lean" > "$YP/m.t" && mv "$YP/m.t" "$YP/spec/challenge/SM/Model.lean"
yc=$(python3 -I -B "$ROOT/scripts/spec_mutate.py" "$YP" 2>&1 | sed -n 's/^-- coverage: //p')
for f in st1 st2 st3 st4; do grep -qE "(^| )$f:[1-9]" <<< "$yc" || why+="(y) $f not in the coverage [$yc]; "; done
grep -qE "(^| )ab1:0( |$)" <<< "$yc" || why+="(y) ab1 not in the coverage [$yc]; "
yd=$(python3 -I -B "$ROOT/scripts/spec_mutate.py" --defs "$YP" 2>&1 | paste -sd' ' -)
[ "$yd" = "SM.bump SM.st1 SM.st2 SM.st3 SM.st4 SM.ab1" ] || why+="(y) --defs [$yd], want [SM.bump SM.st1 SM.st2 SM.st3 SM.st4 SM.ab1]; "
# (u) closure.md lists the unmutated sites (scripts/formal_task.py unmutated_md)
um=$(python3 -I -B -c 'import sys; sys.path.insert(0, sys.argv[1]); import formal_task; print("\n".join(formal_task.unmutated_md([{"function": "gm", "kind": "and-or", "at": "spec/challenge/SM/Model.lean:11"}])))' "$ROOT/scripts" 2>&1)
[ "$um" = "- spec_mutation, unmutated site (would reparse): gm and-or at spec/challenge/SM/Model.lean:11" ] || why+="(u) closure.md line [$um]; "
# (w) a root-level theorem gr2.pos (outside namespace SM) is no reference to gr2 either: gy4's copy keeps it
grep -qxF "def gy4_gr2_mut1 (n : Nat) (h : True := gr2.pos) : Nat := gr2_mut1 n" "$G" || why+="(w) [$(grep -m1 '^def gy4_gr2_mut1' "$G")]; "
# (k) gr: the character literal '\\' (an escape) is read as one: its && is a site of its own (a literal holding a quote
# is refused: c169)
grep -qF "s == '\\\\' || a" "$G" || why+="(k) gr's && not mutated; "
# (g) the shipped specs, byte for byte
g=""; n=0
for d in "$ROOT/fixtures/conservation" "$ROOT"/examples/*/lean "$ROOT/tests/harness_fv_controls/spec_methods/project"; do
  [ -f "$d/comparator.json" ] && jq -e '.mutation | type == "object"' "$d/comparator.json" > /dev/null 2>&1 || continue
  n=$((n + 1)); r=${d#"$ROOT"/}
  if python3 -I -B "$ROOT/scripts/spec_mutate.py" "$d" 2> "$W/g.err" | cmp -s - "$d/spec/challenge/Mutants.lean"; then
    g+="$r $(sha256sum < "$d/spec/challenge/Mutants.lean" | cut -c1-12); "
  else why+="(g) $r: the output differs from its locked Mutants.lean [$(tail -1 "$W/g.err")]; "; fi
done
[ "$n" -ge 10 ] || why+="(g) only $n shipped specs found (want 10: conservation, 8 examples, spec-methods); "
echo "info c168 (g) byte-equal: ${g%; }"
gen_why="$why"
# Through the gate (the spec-methods control spec, sealed per run with an ephemeral key, as c129): (l) sibling groups
# and a function with a mutated and two unmutated sites of one kind: PASS, every mutant KILLED, the unmutated sites in
# the stage's SPEC-MUT-UNMUTATED line (counted with the mutants of their kind); (m) an undeclared function whose sites
# are all unmutated: SPEC-MUT-CONFIG "not in mutation.functions"; (n) a declared one whose sites are all unmutated:
# SPEC-MUT-CONFIG "has no mutant ... parenthesize".
SP="$ROOT/tests/harness_fv_controls/spec_methods/project"
KEYD=$(mktemp -d "$W/key.XXXX"); chmod 700 "$KEYD"
shred_key() { [ -d "${KEYD:-}" ] && { find "$KEYD" -type f -exec shred -u {} + 2>/dev/null; rm -rf -- "$KEYD"; }; }
trap shred_key EXIT
ssh-keygen -q -t ed25519 -N "" -C "c168 ephemeral control key" -f "$KEYD/key" > /dev/null || { echo "c168_mutate_reparse ERROR no key"; exit 1; }
FP=$(ssh-keygen -lf "$KEYD/key.pub" | awk '{print $2}'); PUB=$(cut -d' ' -f1,2 "$KEYD/key.pub"); : > "$W/pins.txt"
C=spec/challenge/Challenge.lean; S=spec/solution/Solution.lean; MM=spec/challenge/SM/Model.lean; se=""
before_end() { awk -v t="$2" '/^end SM$/{print t; print ""} {print}' "$1" > "$1.t" && mv "$1.t" "$1" || se+="edit $1; "; }
gvariant() { # gvariant NAME FUNCS MODEL-TEXT
  local p="$W/$1/project"; mkdir -p "$W/$1"; cp -r "$SP" "$p" && rm -rf "$p/.lake" || se+="copy $1; "
  before_end "$p/$MM" "$3"
  jq --argjson f "$2" '.mutation.functions += $f' "$p/comparator.json" > "$p/c.json" && mv "$p/c.json" "$p/comparator.json" || se+="functions $1; "; }
gthm() { # gthm NAME THM STATEMENT PROOF
  local p="$W/$1/project"; before_end "$p/$C" "theorem $3 := by
  sorry"; before_end "$p/$S" "theorem $3 := by
  $4"
  jq --arg t "SM.$2" '.theorem_names += [$t]' "$p/comparator.json" > "$p/c.json" && mv "$p/c.json" "$p/comparator.json" || se+="theorem $2; "; }
gkill() { before_end "$W/$1/project/$C" "theorem kill_$2 : ¬ $3 :=
  $4"; }
gseal() {
  local p="$W/$1/project" L="$W/$1/c168-$1.sha256"
  python3 -I -B "$ROOT/scripts/spec_mutate.py" "$p" > "$p/spec/challenge/Mutants.lean" 2> "$W/$1/gen.err" || se+="generator $1; "
  "$ROOT/scripts/spec_lock.sh" lock "$p" "$L" > /dev/null 2>&1 || se+="lock $1; "
  ssh-keygen -q -Y sign -f "$KEYD/key" -n fv-spec-lock "$L" > /dev/null 2>&1 || se+="sign $1; "
  printf 'c168 namespaces="fv-spec-lock" %s\n' "$PUB" > "$W/$1/c168-$1.allowed_signers"
  printf 'c168-%s %s c168 ephemeral control key\n' "$1" "$FP" >> "$W/pins.txt"; }
ggate() { FV_TEST_HOOK_EPHEMERAL_KEY=c168 FV_SIGNER_PINS="$W/pins.txt" "$ROOT/scripts/verify_proof.sh" --project "$W/$1/project" \
    --lock "$W/$1/c168-$1.sha256" --out "$W/$1/run" > "$W/$1/run.out" 2>&1; echo $?; }
glog() { cat "$W/$1/run/stages/spec_mutation.log" 2>/dev/null; }
gvariant l '["gs1","gm"]' "$(printf 'def gs1 (a b c d : Bool) : Bool := (a && b) || (c && d)\n\ndef gm (x y a b c : Bool) : Bool := if x && y then (a && b && c) else false')"
gthm l gs1_def "gs1_def : ∀ a b c d : Bool, gs1 a b c d = ((a && b) || (c && d))" "intro a b c d; rfl"
gthm l gm_def "gm_def : ∀ x y a b c : Bool, gm x y a b c = (if x && y then (a && b && c) else false)" "intro x y a b c; rfl"
for kw in "1:true false false false" "2:true true false false" "3:false false true false"; do
  gkill l "gs1_mut${kw%%:*}" "∀ a b c d : Bool, gs1_mut${kw%%:*} a b c d = ((a && b) || (c && d))" "fun h => absurd (h ${kw#*:}) (by decide)"; done
gkill l gm_mut1 "∀ x y a b c : Bool, gm_mut1 x y a b c = (if x && y then (a && b && c) else false)" "fun h => absurd (h true false true true true) (by decide)"
gvariant m '[]' "$(printf 'def gu (a b c : Bool) : Bool := a && b && c')"
gvariant n '["ga","gz"]' "$(printf 'def ga (a b c : Bool) : Bool :=\n  a && b && c\n\ndef gz (a : Nat) : Nat :=\n  -- /-- mutant 1 of `ga`: and-or at a comment of gz, copied into the mutants module\n  a + 1')"
for v in l m n; do gseal $v; done
[ -z "$se" ] || { echo "c168_mutate_reparse ERROR setup: ${se%; }"; exit 1; }
x=$(ggate l); lg=$(glog l)
for k in 1 2 3; do grep -qE "^SPEC-MUT SM\.gs1_mut$k KILLED " <<< "$lg" || why+="(l) gs1_mut$k [$(grep -E "^SPEC-MUT SM\.gs1_mut$k " <<< "$lg" | cut -c1-200)]; "; done
grep -qE "^SPEC-MUT SM\.gm_mut1 KILLED " <<< "$lg" || why+="(l) gm_mut1 [$(grep -E '^SPEC-MUT SM\.gm_mut1 ' <<< "$lg" | cut -c1-200)]; "
grep -qxF "SPEC-MUT-UNMUTATED gm:and-or@spec/challenge/SM/Model.lean:11 gm:and-or@spec/challenge/SM/Model.lean:11" <<< "$lg" \
  || why+="(l) the stage's unmutated line [$(grep '^SPEC-MUT-UNMUTATED' <<< "$lg")]; "
jq -e '.unmutated_sites == [{"function": "gm", "kind": "and-or", "at": "spec/challenge/SM/Model.lean:11"},
                            {"function": "gm", "kind": "and-or", "at": "spec/challenge/SM/Model.lean:11"}]' "$W/l/run/spec_mutation.json" > /dev/null 2>&1 \
  || why+="(l) spec_mutation.json unmutated_sites [$(jq -c .unmutated_sites "$W/l/run/spec_mutation.json" 2>&1 | cut -c1-200)]; "
jq -e '.spec_mutation.unmutated_sites | length == 2' "$W/l/run/verdict.json" > /dev/null 2>&1 || why+="(l) verdict.json has no unmutated_sites; "
[ "$x" = 0 ] || why+="(l) gate exit $x (want 0, PASS) [$(grep -E '^SPEC-MUT(-CONFIG| SM)' <<< "$lg" | grep -vE ' KILLED ' | head -3 | tr '\n' ' ' | cut -c1-300)]; "
x=$(ggate m); grep -qxF "SPEC-MUT-CONFIG model function gu has 2 mutation site(s) but is not in mutation.functions" <<< "$(glog m)" \
  || why+="(m) gate exit $x [$(grep '^SPEC-MUT' <<< "$(glog m)" | head -3 | tr '\n' ' ' | cut -c1-200)]; "
x=$(ggate n); grep -qxF "SPEC-MUT-CONFIG declared function ga has no mutant (its 2 site(s) are all unmutated: parenthesize them)" <<< "$(glog n)" \
  || why+="(n) gate exit $x [$(grep '^SPEC-MUT' <<< "$(glog n)" | head -3 | tr '\n' ' ' | cut -c1-200)]; "
if [ -z "$why" ]; then
  echo "c168_mutate_reparse OK (a) a && b && c, (c) a || b && c, (e) a chain over three lines: unmutated, listed, counted in the coverage; (b), (d), (f), (h) sibling groups: mutated as one change each; (i), (j) a mutated site beside unmutated ones; (k) a character literal; (g) $n shipped specs byte-equal to their locked Mutants.lean; through the gate: (l) PASS, all KILLED, unmutated sites counted and in spec_mutation.json and verdict.json; (m) undeclared: refused; (n) declared, all unmutated, a comment elsewhere reading like its mutant's doc line: refused; (o) a && b ^^ c and (p) x && fun' && y: unmutated; (q) a theorem gt.one and a model function Gp.step.go: no reference to gt or Gp.step; (r) brackets of every kind, (s) let lines, (t) a theorem in a namespace block; (u) closure.md's unmutated lines; (v) the declaration list: full names, one-line in-forms, instance priority, #exit; (w) a root-level theorem gr2.pos; (x) names like Lean's forms refused, «quoted» or with binders on the next line; (y) a same-line doc comment, two attributes, an indented def, nonrec, an abbrev in a section: read (coverage, --defs)"
else
  echo "c168_mutate_reparse WRONG ${why%; }"; exit 1
fi

