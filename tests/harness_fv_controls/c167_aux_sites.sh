#!/usr/bin/env bash
# c167_aux_sites.sh OUTDIR — control c167: the mutant check reads a function together with its auxiliary definitions.
# Lean keeps the body of many definitions in auxiliary constants: structural recursion defines `f` as `T.brecOn ...
# f._f`, well-founded recursion with several varying arguments as a call of `f._unary`, a where- or let-rec helper is
# `f.go`. The checker (prover/FvMutCheck.lean, `auxDefs`) pairs each such `f.x` with the mutant's `f_mutK.x`, counts the
# sites over `f` and its auxiliaries, and requires the one change in exactly one pair. On the spec-methods control spec
# (sealed per run with an ephemeral key, as c129) with these model functions, each `+ 1` mutated by drop-plus1 and
# plus-minus and each mutant killed by a listed statement:
#   (a) lw, list recursion with `+ 1` after the recursive call; (b) sa, Nat recursion on its last argument, after a fixed
#   parameter and a varying one, with `+ 1` in the varying argument of the recursive call; (c) kk, not recursive (the
#   control); (d) wb, a where-helper; (e) lb, a let-rec helper; (f) ww, well-founded recursion on two varying arguments (`ww._unary`): the gate PASSes and every
#   mutant is KILLED.
#   (g) An auxiliary without a counterpart fails closed: a harness copy whose generator gives every mutant a where-helper
#   of its own (`fvextra`): lw_mut1 and lw_mut2 are ERROR AUX.
#   (h) The auxiliaries that repeat a body are excluded by name: a harness copy whose checker keeps `_sunfold` counts the
#   `+ 1` of lw twice: SPEC-MUT-CONFIG SITES "has 2 occurrence(s)".
#   (i) Two pairs differ: a harness copy whose generator also changes sp's helper in every mutant of sp: its mutants
#   whose own change is in sp itself are BADCOPY, "2 of SM.sp and its auxiliary definitions differ".
#   (j) sp: two `+ 1` of one kind, one in sp and one in its helper: numbered over both (sp first), all four mutants KILLED.
#   (k) ql: a helper of the spec's own named eq_len (only the exact forms eq_<n>, match_<n>, ... are Lean's): paired,
#   both mutants KILLED.
#   (l) fd and a model function of its own named fd.helper (a top-level def, not a helper of fd): not taken as fd's
#   auxiliary, both mutants of fd KILLED.
#   (m) The same in a namespace: Pt.step beside a model function Pt.step.go (the generator renamed Pt.step in
#   Pt.step.go and copied Pt.step.go as a caller, so the mutants module did not build): both mutants KILLED.
#   (n) A caller reaching f only through f's helper (ga := fa.go n * 3) must be copied: a harness copy whose generator
#   copies no caller gives BADCOPY "CALLER SM.ga reaches SM.fa.go but is not copied".
#   (o) fa with `where @[simp] go` and its caller ga (killed through ga's copy), fb with a doc-commented helper: both
#   copied and renamed (fa_mut1.go), all mutants KILLED.
#   (p) fm and hm, a function of the same match shape that does not call fm (Lean may give both one matcher): not a
#   caller, fm's mutants KILLED.
#   (q) A copied caller whose body is its where-helper, copied wrong (gq's helper shadows fq in a have the generator
#   misreads, so its copy keeps calling fq): each pair of auxiliary definitions of a caller is compared, BADCOPY "COPY
#   SM.gq_fq_mutK.go is not SM.gq.go with the substitution" (before, only gq's own value: a false KILLED).
#   (r) A Challenge definition fa.extra is not fa's auxiliary (only fa's own module's are).
#   (s) A helper outside the model (hw, in a module SM.Helper) using fw's where-helper fw.go: BADCOPY HELPER (before, only
#   the exact mapped names counted: a false KILLED).
#   (t) fd.helper has a where-helper of its own (fd.helper.go) and fd an instance named under it (fd.inst): neither is
#   fd's auxiliary (what lies under a separate declaration belongs to it; the gate passes every declaration of the
#   model file to the checker), fd's mutants KILLED.
#   (u) fn2 and `def helper` (with its own where-helper) inside `namespace fn2`: fn2.helper is a declaration of its own,
#   not fn2's auxiliary, fn2's mutants KILLED.
#   (v) The (q) model with theorems gq.go, gq_fq_mut1.go, gq_fq_mut2.go at the root before namespace SM: the
#   declarations the gate passes are full names, and the copy's side is never skipped, so gq.go is still compared:
#   BADCOPY COPY (before, a false KILLED). (w) The same names inside namespace SM after #exit: the spec lint refuses
#   #exit (it always has), SPEC-LINT.
#   (o2) fo, a match on a four-constructor type with a catch-all (fo's matcher uses a sparse casesOn that Lean tagged,
#   checked in Lean; the checker requires such a tag to read so, else SPEC-MUT-CONFIG): in the main model, KILLED.
#   (z) The (q) model with gz's helper named «_sparseCasesOn_1» and its body in a let rec go under it; (z2) a helper
#   named _sparseCasesOn_1 with the body itself (not tagged by Lean, checked). Through the generator copy that does not
#   refuse the names: only a name's last component and Lean's own records exclude it, nothing hides what lies under it:
#   BADCOPY COPY (before, both read a false KILLED).
#   (x) gq-like model whose helper is named match_1: the generator refuses a model name with a component that is one of
#   Lean's compiler forms (match_<n>, _sunfold, _unsafe_rec, ...). (y) The same through a generator copy that does not
#   refuse it: the copy check leaves out only registered matchers, so match_1 is compared: BADCOPY COPY (before, it was
#   left out by its name and the mutant read a false KILLED).
#   (c1) g1 := Nat.add (f1 n) (HasF.val n) with `instance instHasF : HasF := ⟨fun n => f1 n⟩`; (c2) g2 := Nat.add (f2 n)
#   (a2 n) with a root-level `def a2 (n) := go n where go (k) := SM.f2 k`: what the mapped functions use, through any
#   constant of the spec's own modules, must not use a mapped function unless it is copied: BADCOPY CALLER (before,
#   both mutants of each read a false KILLED: the copies kept the original instance / root definition). (c3) As (c1),
#   with the class declared in another module of the spec (SM.Cls, imported by the model), not in the model file.
# Mutual blocks are not mutated (the generator copies each definition of a block on its own, outside `mutual`), so they
# are no case here.
# Red: on v0.4.2 before this control (3b779be) the main model's mutants module does not build (that generator's rename
# defect), so the main model's cases read empty; (g), lw alone, gives ERROR SITES "has 0 occurrence(s)": the checker
# reads only lw's own value, not its body lw._f (red-v042.txt). Prints one line "c167_aux_sites OK|WRONG|ERROR ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$ROOT/scripts/lib.sh"   # LEAN_TC (case (p)'s matcher check)
OUT="${1:?usage: c167_aux_sites.sh OUTDIR}"; mkdir -p "$OUT" || { echo "c167_aux_sites ERROR cannot make $OUT"; exit 1; }
W=$(mktemp -d "$OUT/c167.XXXX") || { echo "c167_aux_sites ERROR mktemp failed"; exit 1; }
SP="$ROOT/tests/harness_fv_controls/spec_methods/project"
KEYD=$(mktemp -d "$W/key.XXXX"); chmod 700 "$KEYD"
shred_key() { [ -d "${KEYD:-}" ] && { find "$KEYD" -type f -exec shred -u {} + 2>/dev/null; rm -rf -- "$KEYD"; }; }
trap shred_key EXIT
ssh-keygen -q -t ed25519 -N "" -C "c167 ephemeral control key" -f "$KEYD/key" > /dev/null || { echo "c167_aux_sites ERROR no key"; exit 1; }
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
variant() { # variant NAME: a copy of the control spec (its bump, statements and kills kept)
  local p="$W/$1/project"; mkdir -p "$W/$1"; cp -r "$SP" "$p" && rm -rf "$p/.lake" || se+="copy $1; "; }
regen() { python3 -I -B "${2:-$ROOT}/scripts/spec_mutate.py" "$W/$1/project" > "$W/$1/project/spec/challenge/Mutants.lean" 2> "$W/$1/gen.err" || se+="generator on $1: $(tail -1 "$W/$1/gen.err"); "; }
seal() {
  local n="$1" L="$W/$1/c167-$1.sha256"
  "$ROOT/scripts/spec_lock.sh" lock "$W/$n/project" "$L" > /dev/null 2>&1 || se+="lock $n; "
  ssh-keygen -q -Y sign -f "$KEYD/key" -n fv-spec-lock "$L" > /dev/null 2>&1 || se+="sign $n; "
  printf 'c167 namespaces="fv-spec-lock" %s\n' "$PUB" > "$W/$n/c167-$n.allowed_signers"
  printf 'c167-%s %s c167 ephemeral control key\n' "$n" "$FP" >> "$W/pins.txt"; }
gate() { # gate NAME [HARNESS]
  local h="${2:-$ROOT}"
  FV_TEST_HOOK_EPHEMERAL_KEY=c167 FV_SIGNER_PINS="$W/pins.txt" "$h/scripts/verify_proof.sh" --project "$W/$1/project" \
    --lock "$W/$1/c167-$1.sha256" --out "$W/$1/run" > "$W/$1/run.out" 2>&1; echo $?; }
mut() { grep -h '^SPEC-MUT ' "$W/$1/run/stages/spec_mutation.log" 2>/dev/null; }

# The main variant: (a)-(f) in one model.
variant m; P="$W/m/project"
model "$P" '["lw","sa","kk","wb","lb","ww","sp","ql","fd","Pt.step","fa","fb","fm","fn2","fo"]' "$(cat <<'LEAN'
def lw : List Nat → Nat
  | [] => 0
  | _ :: xs => lw xs + 1

def sa (k : Nat) : Nat → Nat → Nat
  | a, 0 => a
  | a, n + 1 => sa k (a + 1) n

def kk (i : Nat) : Nat := i + 1

def wb (n : Nat) : Nat := go n
where go (k : Nat) : Nat := k + 1

def lb (n : Nat) : Nat :=
  let rec go (k : Nat) : Nat := k + 1
  go n

def ww (a b : Nat) : Nat := if h : a = 0 then b + 1 else ww (a / 2) (b * 1)
termination_by a
decreasing_by omega

def sp (n : Nat) : Nat := go n + 1
where go (k : Nat) : Nat := k + 1

def ql (n : Nat) : Nat := eq_len n
where eq_len (k : Nat) : Nat := k + 1

def fd.helper (k : Nat) : Nat := go k
where go (j : Nat) : Nat := j * 2

instance fd.inst : Inhabited Nat := ⟨0⟩

namespace fn2
def helper (k : Nat) : Nat := go k
where go (j : Nat) : Nat := j * 2
end fn2

def fn2 (n : Nat) : Nat := fn2.helper n + 1

def fd (n : Nat) : Nat := fd.helper n + 1

def Pt.step.go (k : Nat) : Nat := k * 2

def Pt.step (n : Nat) : Nat := Pt.step.go n + 1

def fa (n : Nat) : Nat := go n
where @[simp] go (k : Nat) : Nat := k + 1

def ga (n : Nat) : Nat := fa.go n * 3

def fb (n : Nat) : Nat := go n
where
  /-- the helper -/
  go (k : Nat) : Nat := k + 1

def fm : Nat → Nat
  | 0 => 1
  | n + 1 => fm n + 1

def hm : Nat → Nat
  | 0 => 5
  | n + 1 => hm n

inductive Op where
  | a | b | c | d

def fo (o : Op) (n : Nat) : Nat :=
  match o with
  | .a => n + 1
  | _ => n
LEAN
)"
thm "$P" lw_two "lw_two : lw [5, 7] = 2" "decide"
thm "$P" sa_three "sa_three : sa 5 0 3 = 3" "decide"
thm "$P" kk_zero "kk_zero : kk 0 = 1" "decide"
thm "$P" wb_zero "wb_zero : wb 0 = 1" "decide"
thm "$P" lb_zero "lb_zero : lb 0 = 1" "decide"
thm "$P" ww_zero "ww_zero (b : Nat) : ww 0 b = b + 1" "rw [ww]; simp"
kill2 "$P" lw "%M [5, 7] = 2" "by decide"
kill2 "$P" sa "%M 5 0 3 = 3" "by decide"
kill2 "$P" kk "%M 0 = 1" "by decide"
kill2 "$P" wb "%M 0 = 1" "by decide"
kill2 "$P" lb "%M 0 = 1" "by decide"
kill2 "$P" ww "∀ (b : Nat), %M 0 b = b + 1" "fun h => by have e := h 0; rw [%M] at e; simp at e"
thm "$P" sp_zero "sp_zero : sp 0 = 2" "decide"
thm "$P" ql_zero "ql_zero : ql 0 = 1" "decide"
for k in 1 2 3 4; do before_end "$P/$C" "theorem kill_sp_mut$k : ¬ sp_mut$k 0 = 2 :=
  by decide"; done
kill2 "$P" ql "%M 0 = 1" "by decide"
thm "$P" fd_zero "fd_zero : fd 0 = 1" "decide"
kill2 "$P" fd "%M 0 = 1" "by decide"
before_end "$P/$C" "/-- not a model definition: under fa by name only, in the Challenge (case (r)) -/
def fa.extra : Nat := 1"
thm "$P" ga_zero "ga_zero : ga 0 = 3" "decide"
for k in 1 2; do before_end "$P/$C" "theorem kill_fa_mut$k : ¬ ga_fa_mut$k 0 = 3 :=
  by decide"; done
thm "$P" fm_two "fm_two : fm 2 = 3" "decide"
kill2 "$P" fm "%M 2 = 3" "by decide"
thm "$P" fb_zero "fb_zero : fb 0 = 1" "decide"
kill2 "$P" fb "%M 0 = 1" "by decide"
thm "$P" fo_a "fo_a : fo .a 1 = 2" "decide"
kill2 "$P" fo "%M .a 1 = 2" "by decide"
thm "$P" fn2_zero "fn2_zero : fn2 0 = 1" "decide"
kill2 "$P" fn2 "%M 0 = 1" "by decide"
thm "$P" pt_zero "pt_zero : Pt.step 0 = 1" "decide"
for k in 1 2; do before_end "$P/$C" "theorem Pt.kill_step_mut$k : ¬ Pt.step_mut$k 0 = 1 :=
  by decide"; done
regen m; seal m
# (g): a harness copy whose generator gives every mutant a where-helper of its own; (h): a checker that keeps _sunfold.
HG="$W/h-mutant-helper"; HS="$W/h-sunfold-kept"
for h in "$HG" "$HS"; do mkdir -p "$h"; (cd "$ROOT" && tar --exclude=./tests/harness_fv_controls/logs -cf - .) | (cd "$h" && tar -xf -) || se+="copy $h; "; chmod -R u+w "$h"; done
python3 -I -B - "$HG/scripts/spec_mutate.py" <<'PY' || se+="(g) patch; "
import sys
p = sys.argv[1]; s = open(p).read()
old = '            body += [f"/-- mutant {k} of `{fn}`: {pid} at {mu[\'model_file\']}:{ln}: `{snippet}` -/", mut]'
assert s.count(old) == 1
s = s.replace(old, old[:-1] + '.rstrip() + "\\nwhere fvextra (k : Nat) : Nat := k\\n"]   # c167 (g): a helper of the mutant\'s own')
open(p, "w").write(s)
PY
python3 -I -B - "$HS/prover/FvMutCheck.lean" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
for old, new in (('    c == "_sunfold" || c == "_unsafe_rec" ||', '    /- c167 (h) red: _sunfold kept -/ c == "_unsafe_rec" ||'),
                 ('(!strict && (c == "_sunfold" || ', '(!strict && (/- c167 (h) red: _sunfold kept -/ ')):
    s = s.replace(old, new)
open(p, "w").write(s)
PY
# a copy whose patch did not apply leaves its case unjudged (ERROR), the other cases still run
sg=""; grep -q 'c167 (g): a helper' "$HG/scripts/spec_mutate.py" || sg="(g) the generator patch was not applied; "
sh=""; grep -q 'c167 (h) red: _sunfold kept' "$HS/prover/FvMutCheck.lean" || sh="(h) the checker patch was not applied (no auxDefs here); "
HI="$W/h-two-pairs"; mkdir -p "$HI"; (cd "$ROOT" && tar --exclude=./tests/harness_fv_controls/logs -cf - .) | (cd "$HI" && tar -xf -) || se+="copy $HI; "; chmod -R u+w "$HI"
python3 -I -B - "$HI/scripts/spec_mutate.py" <<'PY' || se+="(i) patch; "
import sys
p = sys.argv[1]; s = open(p).read()
old = '            body += [f"/-- mutant {k} of `{fn}`: {pid} at {mu[\'model_file\']}:{ln}: `{snippet}` -/", mut]'
assert s.count(old) == 1
s = s.replace(old, old[:-1] + '.replace("where go (k : Nat) : Nat := k + 1", "where go (k : Nat) : Nat := k + 7")]   # c167 (i): the helper changed too (+ 7: each mutant still differs at 0)')
open(p, "w").write(s)
PY
si=""; grep -q 'c167 (i): the helper changed too' "$HI/scripts/spec_mutate.py" || si="(i) the generator patch was not applied; "
variant i; model "$W/i/project" '["sp"]' "$(printf 'def sp (n : Nat) : Nat := go n + 1\nwhere go (k : Nat) : Nat := k + 1')"
thm "$W/i/project" sp_zero "sp_zero : sp 0 = 2" "decide"
for k in 1 2 3 4; do before_end "$W/i/project/$C" "theorem kill_sp_mut$k : ¬ sp_mut$k 0 = 2 :=
  by decide"; done
regen i "$HI"; seal i
HN="$W/h-no-callers"; mkdir -p "$HN"; (cd "$ROOT" && tar --exclude=./tests/harness_fv_controls/logs -cf - .) | (cd "$HN" && tar -xf -) || se+="copy $HN; "; chmod -R u+w "$HN"
sed -i 's/^        cl = callers(src, allf, fn)$/        cl = []   # c167 (n): no caller copied/' "$HN/scripts/spec_mutate.py"
sn=""; grep -q 'c167 (n): no caller copied' "$HN/scripts/spec_mutate.py" || sn="(n) the generator patch was not applied; "
variant n; model "$W/n/project" '["fa"]' "$(printf 'def fa (n : Nat) : Nat := go n\nwhere @[simp] go (k : Nat) : Nat := k + 1\n\ndef ga (n : Nat) : Nat := fa.go n * 3')"
thm "$W/n/project" fa_zero "fa_zero : fa 0 = 1" "decide"; kill2 "$W/n/project" fa "%M 0 = 1" "by decide"
regen n "$HN"; seal n
variant q; model "$W/q/project" '["fq"]' "$(printf 'def fq (n : Nat) : Nat := n + 1\n\ndef gq (n : Nat) : Nat := go n\nwhere go (k : Nat) : Nat :=\n  Nat.add (fq 0 * 0) (have q := fun fq : Nat => fq; q (fq k))')"
thm "$W/q/project" gq_eq "gq_eq : ∀ n, gq n = fq n" "intro n; simp [gq, gq.go, fq]"
kill2 "$W/q/project" fq "∀ n, gq_%M n = %M n" "fun h => absurd (h 0) (by decide)"
sed -i 's/gq_fq_mut\([12]\)/gq_fq_mut\1/g' "$W/q/project/$C"
regen q; seal q
# (v) the (q) model with theorems named like gq's helper and its copies' at the root, before namespace SM; (w) the same
# names inside namespace SM after #exit (Lean reads no further): neither may take gq.go out of the comparison
for v in v w; do
  variant $v; model "$W/$v/project" '["fq"]' "$(printf 'def fq (n : Nat) : Nat := n + 1\n\ndef gq (n : Nat) : Nat := go n\nwhere go (k : Nat) : Nat :=\n  Nat.add (fq 0 * 0) (have q := fun fq : Nat => fq; q (fq k))')"
  thm "$W/$v/project" gq_eq "gq_eq : ∀ n, gq n = fq n" "intro n; simp [gq, gq.go, fq]"
  kill2 "$W/$v/project" fq "∀ n, gq_%M n = %M n" "fun h => absurd (h 0) (by decide)"
done
dec='theorem gq.go : True := trivial\ntheorem gq_fq_mut1.go : True := trivial\ntheorem gq_fq_mut2.go : True := trivial\n'
{ printf "$dec\n"; cat "$W/v/project/$M"; } > "$W/v/m.t" && mv "$W/v/m.t" "$W/v/project/$M" || se+="(v) model; "
printf "\n#exit\n\nnamespace SM\n$dec""end SM\n" >> "$W/w/project/$M" || se+="(w) model; "
regen v; seal v; regen w; seal w
# (x), (y) the (q) model with gq's helper named match_1 (a name Lean's matchers have): (x) the generator refuses the
# name; (y) a harness copy whose generator does not refuse it: the copy check compares every auxiliary but the
# registered matchers, so the helper is compared: BADCOPY COPY (before, excluded by its name: a false KILLED)
HY="$W/h-no-name-refusal"; mkdir -p "$HY"; (cd "$ROOT" && tar --exclude=./tests/harness_fv_controls/logs -cf - .) | (cd "$HY" && tar -xf -) || se+="copy $HY; "; chmod -R u+w "$HY"
sed -i 's/^    refuse_compiler_names(src, allf, TOP_DECLS)$/    pass   # c167 (y): names not refused/' "$HY/scripts/spec_mutate.py"
sed -i 's/^    refuse_misread_text(src)$/    pass   # c167 (y): the text refusals off too (the «quoted» name of (z))/' "$HY/scripts/spec_mutate.py"
sy=""; grep -q 'c167 (y): names not refused' "$HY/scripts/spec_mutate.py" || ! grep -q 'refuse_compiler_names(' "$HY/scripts/spec_mutate.py" \
  || sy="(y) the generator patch was not applied; "   # a tree without the refusal needs no patch
for v in x y; do
  variant $v; model "$W/$v/project" '["fx"]' "$(printf 'def fx (n : Nat) : Nat := n + 1\n\ndef gx (n : Nat) : Nat := match_1 n\nwhere match_1 (k : Nat) : Nat :=\n  Nat.add (fx 0 * 0) (have q := fun fx : Nat => fx; q (fx k))')"
  thm "$W/$v/project" gx_eq "gx_eq : ∀ n, gx n = fx n" "intro n; simp [gx, gx.match_1, fx]"
  kill2 "$W/$v/project" fx "∀ n, gx_%M n = %M n" "fun h => absurd (h 0) (by decide)"
done
python3 -I -B "$HY/scripts/spec_mutate.py" "$W/x/project" > "$W/x/project/spec/challenge/Mutants.lean" 2> /dev/null || se+="(x) the unrefusing generator; "
seal x; regen y "$HY"; seal y
# (z) gz's helper named «_sparseCasesOn_1» (as Lean's sparse casesOn are), its body one level down in a let rec go that
# keeps calling fz through the shadowing; (z2) the same name with the body in the helper itself. Through HY: what a
# name like Lean's forms is never hides what lies under it (z), and a helper of the spec is never taken for Lean's own
# sparse casesOn (Lean's tag decides, z2): BADCOPY COPY (before, both left out: a false KILLED)
variant z; model "$W/z/project" '["fz"]' "$(printf 'def fz (n : Nat) : Nat := n + 1\n\ndef gz (n : Nat) : Nat := «_sparseCasesOn_1» n\nwhere\n  «_sparseCasesOn_1» (k : Nat) : Nat :=\n    let rec go (j : Nat) : Nat := (Nat.add (fz 0 * 0) (have q := fun fz : Nat => fz; q (fz j)))\n    go k')"
thm "$W/z/project" gz_eq "gz_eq : ∀ n, gz n = fz n" "intro n; simp [gz, gz._sparseCasesOn_1, gz._sparseCasesOn_1.go, fz]"
kill2 "$W/z/project" fz "∀ n, gz_%M n = %M n" "fun h => absurd (h 0) (by decide)"
variant z2; model "$W/z2/project" '["fy"]' "$(printf 'def fy (n : Nat) : Nat := n + 1\n\ndef gy (n : Nat) : Nat := _sparseCasesOn_1 n\nwhere _sparseCasesOn_1 (k : Nat) : Nat :=\n  Nat.add (fy 0 * 0) (have q := fun fy : Nat => fy; q (fy k))')"
thm "$W/z2/project" gy_eq "gy_eq : ∀ n, gy n = fy n" "intro n; simp [gy, gy._sparseCasesOn_1, fy]"
kill2 "$W/z2/project" fy "∀ n, gy_%M n = %M n" "fun h => absurd (h 0) (by decide)"
regen z "$HY"; seal z; regen z2 "$HY"; seal z2
# (c1) g1 calls f1 directly and through an instance (instHasF := ⟨fun n => f1 n⟩): the copy of g1 keeps the original
# instance; (c2) g2 calls f2 directly and through a root-level definition a2 whose where-helper calls SM.f2. What the
# mapped functions use, through any constant of the spec's own modules, must not use a mapped function unless it is
# copied: BADCOPY CALLER (before, both mutants read a false KILLED; an ordinary spec can be written so)
variant c1; model "$W/c1/project" '["f1"]' "$(printf 'class HasF where\n  val : Nat → Nat\n\ndef f1 (n : Nat) : Nat := n + 1\n\ninstance instHasF : HasF := ⟨fun n => f1 n⟩\n\ndef g1 (n : Nat) : Nat := Nat.add (f1 n) (HasF.val n)')"
thm "$W/c1/project" g1_two "g1_two : ∀ n, g1 n = 2 * f1 n" "intro n; show Nat.add (f1 n) (f1 n) = 2 * f1 n; rw [Nat.add_eq]; omega"
kill2 "$W/c1/project" f1 "∀ n, g1_%M n = 2 * %M n" "fun h => absurd (h 0) (by decide)"
regen c1; seal c1
variant c2; model "$W/c2/project" '["f2"]' "$(printf 'def f2 (n : Nat) : Nat := n + 1\n\nend SM\n\ndef a2 (n : Nat) : Nat := go n\nwhere go (k : Nat) : Nat := SM.f2 k\n\nnamespace SM\n\ndef g2 (n : Nat) : Nat := Nat.add (f2 n) (a2 n)')"
thm "$W/c2/project" g2_two "g2_two : ∀ n, g2 n = 2 * f2 n" "intro n; show Nat.add (f2 n) (f2 n) = 2 * f2 n; rw [Nat.add_eq]; omega"
kill2 "$W/c2/project" f2 "∀ n, g2_%M n = 2 * %M n" "fun h => absurd (h 0) (by decide)"
regen c2; seal c2
# (c3) the same through an instance of a class declared outside the model file (SM.HasF3 in a module SM.Cls that the
# model imports): BADCOPY CALLER (before, a false KILLED)
variant c3; P3="$W/c3/project"
printf 'namespace SM\n\n/-- a class outside the model file (case (c3)) -/\nclass HasF3 where\n  val : Nat → Nat\n\nend SM\n' > "$P3/spec/challenge/SM/Cls.lean" || se+="(c3) class module; "
sed -i 's|^roots = \["SM.Model", "Mutants"\]$|roots = ["SM.Cls", "SM.Model", "Mutants"]|' "$P3/lakefile.toml"
grep -q '"SM.Cls"' "$P3/lakefile.toml" || se+="(c3) roots; "
sed -i '1s|^|import SM.Cls\n|' "$P3/$M" || se+="(c3) import; "
model "$P3" '["f3"]' "$(printf 'def f3 (n : Nat) : Nat := n + 1\n\ninstance instHasF3 : HasF3 := ⟨fun n => f3 n⟩\n\ndef g3 (n : Nat) : Nat := Nat.add (f3 n) (HasF3.val n)')"
thm "$P3" g3_two "g3_two : ∀ n, g3 n = 2 * f3 n" "intro n; show Nat.add (f3 n) (f3 n) = 2 * f3 n; rw [Nat.add_eq]; omega"
kill2 "$P3" f3 "∀ n, g3_%M n = 2 * %M n" "fun h => absurd (h 0) (by decide)"
regen c3; seal c3
variant s; model "$W/s/project" '["fw"]' "$(printf 'def fw (n : Nat) : Nat := go n\nwhere go (k : Nat) : Nat := k + 1')"
# hw in a module of its own (SM.Helper, outside the model), imported by the Challenge and the Solution
sed -i 's|^roots = \["SM.Model", "Mutants"\]$|roots = ["SM.Model", "Mutants", "SM.Helper"]|' "$W/s/project/lakefile.toml"
grep -q '"SM.Helper"' "$W/s/project/lakefile.toml" || se+="(s) roots; "
printf 'import SM.Model\n\nnamespace SM\n\n/-- a helper outside the model that uses fw'"'"'s where-helper (case (s)) -/\ndef hw (n : Nat) : Nat := fw.go n\n\nend SM\n' > "$W/s/project/spec/challenge/SM/Helper.lean"
sed -i '1s|^|import SM.Helper\n|' "$W/s/project/$C" "$W/s/project/$S"
thm "$W/s/project" hw_eq "hw_eq : ∀ n, hw n = fw n" "intro n; rfl"
kill2 "$W/s/project" fw "∀ n, hw n = %M n" "fun h => absurd (h 0) (by decide)"
regen s; seal s
for v in g h; do
  variant $v; model "$W/$v/project" '["lw"]' "$(printf 'def lw : List Nat → Nat\n  | [] => 0\n  | _ :: xs => lw xs + 1')"
  thm "$W/$v/project" lw_two "lw_two : lw [5, 7] = 2" "decide"; kill2 "$W/$v/project" lw "%M [5, 7] = 2" "by decide"
done
regen g "$HG"; seal g; regen h; seal h
[ -z "$se" ] || { echo "c167_aux_sites ERROR setup: ${se%; }"; exit 1; }

why=""
xm=$(gate m); l=$(mut m)
for f in lw sa kk wb lb ww ql fd fn2 fa fb fm sp fo; do for k in 1 2; do
  grep -qE "^SPEC-MUT SM\.${f}_mut$k KILLED " <<< "$l" || why+="(main) ${f}_mut$k: [$(grep -E "^SPEC-MUT SM\.${f}_mut$k " <<< "$l" | cut -c1-160)]; "
done; done
for k in 1 2; do grep -qE "^SPEC-MUT SM\.Pt\.step_mut$k KILLED " <<< "$l" || why+="(m) Pt.step_mut$k: [$(grep -E "^SPEC-MUT SM\.Pt\.step_mut$k " <<< "$l" | cut -c1-160)]; "; done
for k in 3 4; do grep -qE "^SPEC-MUT SM\.sp_mut$k KILLED " <<< "$l" || why+="(j) sp_mut$k: [$(grep -E "^SPEC-MUT SM\.sp_mut$k " <<< "$l" | cut -c1-160)]; "; done
x=$(gate q); l=$(mut q)
for k in 1 2; do grep -qxF "SPEC-MUT SM.fq_mut$k BADCOPY COPY SM.gq_fq_mut$k.go is not SM.gq.go with the substitution" <<< "$l" \
  || why+="(q) fq_mut$k: [$(grep -E "^SPEC-MUT SM\.fq_mut$k " <<< "$l" | cut -c1-200)]; "; done
for v in v; do x=$(gate $v); l=$(mut $v)
  for k in 1 2; do grep -qxF "SPEC-MUT SM.fq_mut$k BADCOPY COPY SM.gq_fq_mut$k.go is not SM.gq.go with the substitution" <<< "$l" \
    || why+="($v) fq_mut$k: [$(grep -E "^SPEC-MUT SM\.fq_mut$k " <<< "$l" | cut -c1-200)]; "; done
done
x=$(gate x); grep -qF "has the component match_1, a form Lean and its compiler make" "$W/x/run/stages/spec_mutation.log" "$W/x/run.out" 2>/dev/null \
  || why+="(x) gate exit $x, no refusal of the name match_1 [$(grep -h '^SPEC-MUT\|spec_mutate' "$W/x/run/stages/spec_mutation.log" 2>/dev/null | head -2 | tr '\n' ' ' | cut -c1-200)]; "
if [ -z "$sy" ]; then x=$(gate y "$HY"); l=$(mut y)
  for k in 1 2; do grep -qxF "SPEC-MUT SM.fx_mut$k BADCOPY COPY SM.gx_fx_mut$k.match_1 is not SM.gx.match_1 with the substitution" <<< "$l" \
    || why+="(y) fx_mut$k: [$(grep -E "^SPEC-MUT SM\.fx_mut$k " <<< "$l" | cut -c1-200)]; "; done
fi
# (w): Lean would read nothing after #exit, and the spec lint refuses it first
x=$(gate w); { grep -qF "#eval or #exit" "$W/w/run/stages/spec_lint.log" 2>/dev/null && ! grep -q " KILLED " <<< "$(mut w)"; } \
  || why+="(w) gate exit $x, no SPEC-LINT refusal of #exit [$(mut w | head -2 | tr '\n' ' ' | cut -c1-200)]; "
if [ -z "$sy" ]; then
  x=$(gate z "$HY"); l=$(mut z)
  for k in 1 2; do grep -qE "^SPEC-MUT SM\.fz_mut$k BADCOPY COPY SM\.gz_fz_mut$k\.«?_sparseCasesOn_1»?\.go is not SM\.gz\.«?_sparseCasesOn_1»?\.go with the substitution$" <<< "$l" \
    || why+="(z) fz_mut$k: [$(grep -E "^SPEC-MUT SM\.fz_mut$k " <<< "$l" | cut -c1-200)]; "; done
  x=$(gate z2 "$HY"); l=$(mut z2)
  # gy's own value matches its copy's under the substitution; the helper is compared as a pair (neither inlined nor left
  # out by its name: only Lean's tag makes a sparse casesOn; before, it was inlined by its name and gy read COPY)
  for k in 1 2; do grep -qE "^SPEC-MUT SM\.fy_mut$k BADCOPY COPY SM\.gy_fy_mut$k\.«?_sparseCasesOn_1»? is not SM\.gy\.«?_sparseCasesOn_1»? with the substitution$" <<< "$l" \
    || why+="(z2) fy_mut$k: [$(grep -E "^SPEC-MUT SM\.fy_mut$k " <<< "$l" | cut -c1-200)]; "; done
fi
x=$(gate c1); l=$(mut c1)
for k in 1 2; do grep -qxF "SPEC-MUT SM.f1_mut$k BADCOPY CALLER SM.instHasF uses SM.f1 but is not copied (the copies would still call the original through it)" <<< "$l" \
  || why+="(c1) f1_mut$k: [$(grep -E "^SPEC-MUT(-CONFIG)? (SM\.f1_mut$k |SITES)" <<< "$l" | head -1 | cut -c1-220)] gate exit $x; "; done
x=$(gate c3); l=$(mut c3)
for k in 1 2; do grep -qxF "SPEC-MUT SM.f3_mut$k BADCOPY CALLER SM.instHasF3 uses SM.f3 but is not copied (the copies would still call the original through it)" <<< "$l" \
  || why+="(c3) f3_mut$k: [$(grep -E "^SPEC-MUT(-CONFIG)? (SM\.f3_mut$k |SITES)" <<< "$l" | head -1 | cut -c1-220)] gate exit $x; "; done
x=$(gate c2); l=$(mut c2)
for k in 1 2; do grep -qE "^SPEC-MUT SM\.f2_mut$k BADCOPY CALLER a2(\.go)? uses SM\.f2 but is not copied" <<< "$l" \
  || why+="(c2) f2_mut$k: [$(grep -E "^SPEC-MUT(-CONFIG)? (SM\.f2_mut$k |SITES)" <<< "$l" | head -1 | cut -c1-220)] gate exit $x; "; done
x=$(gate s); l=$(mut s)
for k in 1 2; do grep -qE "^SPEC-MUT SM\.fw_mut$k BADCOPY HELPER SM\.hw uses SM\.fw\.go, but is not a model function" <<< "$l" \
  || why+="(s) fw_mut$k: [$(grep -E "^SPEC-MUT SM\.fw_mut$k " <<< "$l" | cut -c1-200)]; "; done
# (p): hm really shares fm's matcher (else (p) would pass without testing anything)
cat > "$W/n13.lean" <<'L'
import Lean
import SM.Model
open Lean in
#eval show MetaM Unit from do
  for f in [``SM.hm, ``SM.hm._f] do
    if let some v := ((← getEnv).find? f).bind (·.value?) then IO.println s!"{f} uses {v.getUsedConstants.toList}"
L
mm=$(cd "$P" && "$LEAN_TC/bin/lake" build SM.Model > "$W/n13.build" 2>&1 && "$LEAN_TC/bin/lake" env "$LEAN_TC/bin/lean" "$W/n13.lean" 2>&1)
grep -qF "SM.fm.match_1" <<< "$mm" && ! grep -qF "SM.hm.match_1" <<< "$mm" \
  || why+="(p) hm does not share SM.fm.match_1 [$(tr '\n' ' ' <<< "$mm" | cut -c1-200)]; "
# (o2): fo's matcher really uses a sparse casesOn that Lean tagged (the main gate's checker requires the tag to read
# so: SPEC-MUT-CONFIG otherwise), and z2's helper of the same name is not tagged
cat > "$W/n14.lean" <<'L'
import Lean
import SM.Model
open Lean in
#eval show MetaM Unit from do
  let env ← getEnv
  match (env.find? `SM.fo.match_1).bind (·.value?) with
  | some v => for c in v.getUsedConstants do
      if (c.toString.splitOn "_sparseCasesOn_").length > 1 then IO.println s!"sparse {c} {isSparseCasesOn env c}"
  | none => IO.println "no matcher SM.fo.match_1"
  if env.contains `SM.gy._sparseCasesOn_1 then IO.println s!"user {isSparseCasesOn env `SM.gy._sparseCasesOn_1}"
L
so=$(cd "$P" && "$LEAN_TC/bin/lake" env "$LEAN_TC/bin/lean" "$W/n14.lean" 2>&1)
grep -qE "^sparse SM\..*_sparseCasesOn_[0-9]+ true$" <<< "$so" || why+="(o2) fo's matcher uses no tagged sparse casesOn [$(tr '\n' ' ' <<< "$so" | cut -c1-200)]; "
su=$(cd "$W/z2/project" && "$LEAN_TC/bin/lake" build SM.Model > "$W/n14.build" 2>&1 && "$LEAN_TC/bin/lake" env "$LEAN_TC/bin/lean" "$W/n14.lean" 2>&1)
grep -qx "user false" <<< "$su" || why+="(z2) the helper gy._sparseCasesOn_1 does not read as untagged [$(tr '\n' ' ' <<< "$su" | cut -c1-200)]; "
if [ -z "$sn" ]; then x=$(gate n "$HN"); l=$(mut n)
  for k in 1 2; do grep -qxF "SPEC-MUT SM.fa_mut$k BADCOPY CALLER SM.ga reaches SM.fa.go but is not copied" <<< "$l" \
    || why+="(n) fa_mut$k: [$(grep -E "^SPEC-MUT SM\.fa_mut$k " <<< "$l" | cut -c1-200)]; "; done
fi
if [ -z "$si" ]; then x=$(gate i "$HI"); l=$(mut i)
  grep -qE "^SPEC-MUT SM\.sp_mut[0-9]+ BADCOPY MUTANT SM\.sp_mut[0-9]+ is not SM\.sp with one (drop-plus1|plus-minus) change \(2 of SM\.sp and its auxiliary definitions differ\)$" <<< "$l" \
    || why+="(i) no two-pair BADCOPY: [$(grep -E '^SPEC-MUT SM\.sp_mut' <<< "$l" | tr '\n' ' ' | cut -c1-300)]; "
fi
[ "$xm" = 0 ] || why+="(main) gate exit $xm (want 0, PASS) [$(tail -2 "$W/m/run.out" | tr '\n' ' ' | cut -c1-200)]; "
if [ -z "$sg" ]; then x=$(gate g "$HG"); l=$(mut g)
for k in 1 2; do grep -qE "^SPEC-MUT SM\.lw_mut$k ERROR AUX SM\.lw_mut$k\.fvextra has no counterpart SM\.lw\.fvextra in SM\.lw$" <<< "$l" \
  || why+="(g) lw_mut$k: [$(grep -E "^SPEC-MUT SM\.lw_mut$k " <<< "$l" | cut -c1-200)]; "; done; fi
if [ -z "$sh" ]; then x=$(gate h "$HS"); l=$(mut h)
grep -qE "^SPEC-MUT-CONFIG SITES SM\.lw has 2 occurrence\(s\) of what (drop-plus1|plus-minus) changes, the text has 1 site\(s\)" <<< "$(grep -h '^SPEC-MUT' "$W/h/run/stages/spec_mutation.log")" \
  || why+="(h) [$(grep -h '^SPEC-MUT' "$W/h/run/stages/spec_mutation.log" | grep -v 'SM\.bump' | head -2 | tr '\n' ' ' | cut -c1-200)]; "; fi
mut m | sed 's/^/info c167 (a)-(f) | /'
if [ -n "$why" ]; then
  echo "c167_aux_sites WRONG ${why%; }${sg:+ [and $sg]}${sh:+ [and $sh]}${si:+ [and $si]}${sn:+ [and $sn]}${sy:+ [and $sy]}"; exit 1
elif [ -n "$sg$sh$si$sn$sy" ]; then
  echo "c167_aux_sites ERROR setup: ${sg}${sh}${si}${sn}${sy}"; exit 1
else
  echo "c167_aux_sites OK (a)-(f) lw, sa, kk, wb, lb, ww, (j) sp (two sites of a kind, one in sp, one in its helper), (k) ql (a helper named eq_len), (l) fd beside a model function fd.helper, (m) Pt.step beside Pt.step.go, (o) fa with a where @[simp] helper and its caller ga, fb with a doc-commented helper, (p) fm beside hm, a non-caller of the same match shape (hm shares SM.fm.match_1, checked), (r) a Challenge definition fa.extra, (t) fd.helper with a where-helper of its own and an instance fd.inst, (u) fn2 beside fn2.helper declared in namespace fn2, (o2) fo, a sparse match (its matcher's sparse casesOn tagged, checked): gate PASS, all 32 mutants KILLED; (q) a caller's helper copied wrong: BADCOPY COPY, (v) also beside root-level theorems named like the helpers; (w) #exit in the model: refused by the spec lint; (x) a helper named match_1: refused by the generator; (y) the same through a generator that does not refuse it: BADCOPY COPY; (z) a helper named «_sparseCasesOn_1» with a let rec go under it, (z2) a helper named _sparseCasesOn_1 (untagged, checked): BADCOPY COPY; (s) a helper outside the model (SM.Helper) using fw.go: BADCOPY HELPER; (n) a caller through a helper not copied: BADCOPY CALLER; (i) a mutant whose helper changed too: BADCOPY, 2 pairs differ; (g) a mutant helper with no counterpart: ERROR AUX (fail closed); (h) _sunfold kept: SPEC-MUT-CONFIG SITES, 2 occurrences against the text's 1; (c1) a caller through an instance (instHasF), (c3) through an instance of a class from another module of the spec (instHasF3), (c2) through a root-level definition's helper (a2.go): BADCOPY CALLER"
fi
