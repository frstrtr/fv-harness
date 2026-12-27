#!/usr/bin/env bash
# c179_csimp_oracle.sh OUTDIR — control c179: a `@[csimp]` theorem that is not proved cannot make the compiled oracle run
# another function than the one the proofs speak about (the gate's stage spec_code, prover/FvCodeCheck.lean; and the
# spec lint, which refuses csimp for now). On copies of fixtures/conservation with
#     def feeOfFast (x _ : Nat) : Nat := x      theorem fee_fast : @feeOf = @feeOfFast      (false)
# in the model (FVSpec/Ledger.lean) before `transfer`, which calls feeOf:
#   the stage alone, behind the lint, each case FAIL with its line:
#   (a) @[csimp], by sorry; (b) the same after `transfer`; (c) `attribute [csimp]`; (d) `attribute [scoped csimp]`;
#   (e) `attribute [local csimp]`, which leaves no entry in the compiled module; (f) an axiom, local; (g) a def by sorry,
#   local; (h) an unsafe def that is its own proof, local; (i) in the oracle's module, which the Challenge does not
#   import; (j) a listed theorem of the Challenge, @[csimp] by sorry; (k) no csimp, a helper theorem by sorry: SORRY;
#   (l) a proved csimp (feeOfFast with feeOf's own body): PASS, 1 csimp counted; (m) the fixture: PASS, with a .lean file
#   that no library reaches listed as SPEC-CODE-UNBUILT, also one whose path ends like a compiled module's;
#   (q) in the oracle's module a theorem by sorry under the name of a listed theorem of the Challenge: SORRY; (s) the
#   same with (a)'s statement and `attribute [local csimp]`: CSIMP; (t) a module «X.Y» beside X/Y: refused by name;
#   what else is compiled: (u) a definition by sorry: SORRY; (v) a computable definition over an axiom about its bound:
#   AXIOM for both; (w) a partial and an opaque definition: PASS, each listed OPAQUE, Lean's own helpers not; C names:
#   (x) an export that the host's libc defines, (y) one that starts with lean_ and one with meta_initialize_, (z) fv_oracle_init and main: EXPORT-TAKEN,
#   and the lint alone refuses (y) and (z); (aa) a compiler that finds no libc: ERROR, never a shorter comparison;
#   (ab) @[simp] on a listed inequality, from which Lean makes a constant that rests on it: PASS; (ac) a definition left
#   open (definition_names): PASS; (ad) an exported function that rests on it: SORRY for the function alone; (ae) its name
#   by sorry in the oracle's module as well, which the Challenge does not import: SORRY; (af) `def main`: EXPORT-TAKEN;
#   (ah) the open definition itself exported, its sorry only in a proof: SORRY; (ai) a listed `theorem main`: PASS;
#   the lint alone: a name with _unsafe_rec, «_impl» or _override, and lean_x exported in a list over two lines: refused;
#   through the gate, signed with an ephemeral key: (n) the fixture, with USER and HOME unset (as under `env -i`): PASS; (o) case (a) without the lint's csimp rule:
#   exit 1, spec_code FAIL and no other stage; (p) case (a): exit 3, the spec lint's csimp finding, nothing built.
# Reds, on copies of the harness: (r1) no rule on the statement's shape: (h) PASS; (r2) no read of the csimp table:
# (j) PASS; (r3) no rule on the axioms of every constant:
# (k), (u), (v) PASS; (r4) only the Challenge's module and its imports read: (i) PASS; (r5) a gate
# that does not count the stage: (o) exits 0; (r6) a listed name exempt in every module: (q), (s) PASS; (r7) exports not compared with
# the libraries: (x) PASS; (r8) no reserved names: (y), (z) PASS; (r9) the walk
# goes into listed theorems: (ab) FAIL; (r10) it stops at an open definition: (ad) PASS; (r11) an open definition's name
# exempt in every module: (ae) PASS; (r12) no rule on the compiler's names: the lint is silent;
# (r13) an open definition exempt though exported: (ah) PASS; (r14) `main` of any kind: (ai) FAIL. Prints one line "c179_csimp_oracle OK|WRONG|ERROR ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:?usage: c179_csimp_oracle.sh OUTDIR}"
err() { echo "c179_csimp_oracle ERROR $*"; exit 1; }
mkdir -p "$OUT" && W=$(mktemp -d "$OUT/c179.XXXX") && W=$(cd "$W" && pwd) || err "cannot make a directory under $OUT"
KEYD=$(mktemp -d "$W/key.XXXX") && chmod 700 "$KEYD" || err "no key directory"
shred_key() { [ -d "${KEYD:-}" ] && { find "$KEYD" -type f -exec shred -u {} + 2>/dev/null; rm -rf -- "$KEYD"; }; }
trap shred_key EXIT
ssh-keygen -q -t ed25519 -N "" -C "c179 ephemeral control key" -f "$KEYD/key" > /dev/null || err "no key"
FP=$(ssh-keygen -lf "$KEYD/key.pub" | awk '{print $2}'); PUB=$(cut -d' ' -f1,2 "$KEYD/key.pub"); : > "$W/pins.txt"
CH=spec/challenge; L=$CH/FVSpec/Ledger.lean; O=$CH/FVSpec/Oracle.lean
FAST='def feeOfFast (x _ : Nat) : Nat := x'; TH='fee_fast : @feeOf = @feeOfFast'

edit() { # edit FILE before|after|end MARK TEXT: TEXT as its own block before the block that holds MARK, after it, or in
  # namespace FV at the file's end
  python3 -I - "$1" "$2" "$3" "$4" <<'PY' || err "edit $1"
import sys
p, where, mark, text = sys.argv[1:]; s = open(p, encoding="utf-8").read()
if where == "end": s = s.rstrip("\n") + "\n\nnamespace FV\n" + text + "\nend FV\n"
else:
    if s.count(mark) < 1: sys.exit(1)
    i = s.index(mark)
    j = s.rfind("\n\n", 0, i) + 2 if where == "before" else s.index("\n\n", i) + 2
    s = s[:j] + text + "\n\n" + s[j:]
open(p, "w", encoding="utf-8").write(s)
PY
}
v() { mkdir "$W/$1" && cp -r "$ROOT/fixtures/conservation" "$W/$1/project" && rm -rf "${W:?}/$1/project/.lake" || err "copy $1"; }
model() { v "$1"; edit "$W/$1/project/$L" "${3:-before}" 'def transfer' "$2"; }   # model NAME TEXT [before|after]
model a "$FAST"$'\n'"@[csimp] theorem $TH := by sorry"
model b "$FAST"$'\n'"@[csimp] theorem $TH := by sorry" after
model c "$FAST"$'\n'"theorem $TH := by sorry"$'\n'"attribute [csimp] fee_fast"
model d "$FAST"$'\n'"theorem $TH := by sorry"$'\n'"attribute [scoped csimp] fee_fast"
model e "$FAST"$'\n'"theorem $TH := by sorry"$'\n'"attribute [local csimp] fee_fast"
model f "$FAST"$'\n'"axiom $TH"$'\n'"attribute [local csimp] fee_fast"
model g "$FAST"$'\n'"def $TH := by sorry"$'\n'"attribute [local csimp] fee_fast"
model h "$FAST"$'\n'"unsafe def $TH := fee_fast"$'\n'"attribute [local csimp] fee_fast"
v i; edit "$W/i/project/$O" end - "$FAST"$'\n'"@[csimp] theorem $TH := by sorry"
v j; edit "$W/j/project/$CH/Challenge.lean" end - "$FAST"$'\n'"@[csimp] theorem $TH := by sorry"
jq '.theorem_names += ["FV.fee_fast"]' "$W/j/project/comparator.json" > "$W/j/c.json" && mv "$W/j/c.json" "$W/j/project/comparator.json" || err "listing (j)"
model k 'theorem fee_le (x bps : Nat) : feeOf x bps ≤ x := by sorry'
model l "def feeOfFast (x bps : Nat) : Nat := x * min bps 10000 / 10000"$'\n'"@[csimp] theorem $TH := by funext x bps; rfl"
v m; echo 'def stray : Nat := 0' > "$W/m/project/$CH/Stray.lean"; mkdir -p "$W/m/project/old/FVSpec"; echo 'def stray : Nat := 0' > "$W/m/project/old/FVSpec/Oracle.lean"
v q; edit "$W/q/project/$O" end - "theorem transfer_conserves : (1 : Nat) = 2 := by sorry"
v s; edit "$W/s/project/$O" end - "$FAST"$'\n'"theorem transfer_conserves : @feeOf = @feeOfFast := by sorry"$'\n'"attribute [local csimp] transfer_conserves"
v t; mkdir "$W/t/project/$CH/FVSpec/X"; echo 'def xy : Nat := 0' > "$W/t/project/$CH/FVSpec/X/Y.lean"; echo 'theorem hid : (1 : Nat) = 2 := by sorry' > "$W/t/project/$CH/FVSpec/X.Y.lean"
sed -i '1i import FVSpec.X.Y\nimport FVSpec.«X.Y»' "$W/t/project/$O"

model u 'def capOf (x : Nat) : Nat := by sorry'
model v 'axiom small (x : Nat) : x % 10000 < 5'$'\n''def digit (x : Nat) : Fin 5 := ⟨x % 10000, small x⟩'
model w 'partial def spin (n : Nat) : Nat := spin (n + 1)'$'\n\n''opaque secret : Nat'$'\n\n''def down (n : Nat) : Nat := if h : n = 0 then 0 else down (n / 2)'$'\n''termination_by n'
v x; edit "$W/x/project/$O" end - '@[export memcpy] def cpy (a : UInt64) : UInt64 := a'
v y; edit "$W/y/project/$O" end - '@[export lean_fv_c179] def own (a : UInt64) : UInt64 := a'$'\n''@[export meta_initialize_own] def own2 (a : UInt64) : UInt64 := a'
v z; edit "$W/z/project/$O" end - '@[export fv_oracle_init] def ini (a : UInt64) : UInt64 := a'$'\n''def mn (a : UInt64) : UInt64 := a'$'\n''attribute [export main] mn'

v ab; sed -i 's/^theorem \(transfer_source_le\)/@[simp] theorem \1/' "$W/ab/project/$CH/Challenge.lean"; grep -q '^@\[simp\] theorem transfer_source_le' "$W/ab/project/$CH/Challenge.lean" || err "(ab)"
model ac 'def large : Nat := sorry'
opened() { jq '.definition_names = ["FV.large"]' "$W/$1/project/comparator.json" > "$W/$1/c.json" && mv "$W/$1/c.json" "$W/$1/project/comparator.json" || err "opening ($1)"; }
opened ac
model ad 'def large : Nat := sorry'; opened ad; edit "$W/ad/project/$O" end - '@[export fv_c179_big] def big (a : UInt64) : UInt64 := a + large.toUInt64'
v ae; opened ae; edit "$W/ae/project/$CH/Challenge.lean" end - 'def large : Nat := sorry'; edit "$W/ae/project/$O" end - 'def large : Nat := sorry'
v ah; opened ah; edit "$W/ah/project/$CH/Challenge.lean" end - '@[export fv_c179_large] def large (a : UInt64) : UInt64 := (⟨a, sorry⟩ : { x : UInt64 // x ≤ a }).val'
v ai; printf '\ntheorem main : 1 + 1 = 2 := by sorry\n' >> "$W/ai/project/$CH/Challenge.lean"
jq '.theorem_names += ["main"]' "$W/ai/project/comparator.json" > "$W/ai/c.json" && mv "$W/ai/c.json" "$W/ai/project/comparator.json" || err "listing (ai)"
v af; printf '\ndef main : IO Unit := pure ()\n' >> "$W/af/project/$O"
v ag; edit "$W/ag/project/$O" end - 'def f1._unsafe_rec (x : Nat) : Nat := x'$'\n''def f2.«_impl» (x : Nat) : Nat := x'$'\n''def f3._override (x : Nat) : Nat := x'$'\n''@[inline,'$'\n''  export lean_x] def f4_impl (x : UInt64) : UInt64 := x'

red() { # red NAME FILE OLD NEW: a copy of the harness (without its tests) with the one occurrence of OLD in FILE replaced
  mkdir "$W/$1" && bash "$ROOT/tests/harness_fv_controls/lib_copy.sh" "$W/$1" --exclude=./tests --exclude=./examples --exclude=./fuzz \
    && python3 -I - "$W/$1/$2" "$3" "$4" <<'PY' || err "the red $1 did not apply"
import sys
p, a, b = sys.argv[1:]; s = open(p, encoding="utf-8").read()
if s.count(a) != 1: sys.exit(1)
open(p, "w", encoding="utf-8").write(s.replace(a, b))
PY
}
CS='(re.compile(r"(?<![\w'"'"'])csimp(?![\w'"'"'])")'; NOLINT='(re.compile(r"(?!)")'
red h0 scripts/spec_lint.py "$CS" "$NOLINT"          # the harness under test, behind its lint's csimp rule
red r1 prover/FvCodeCheck.lean 'if csimpShape ci.type && ' 'if false && csimpShape ci.type && '
red r2 prover/FvCodeCheck.lean '  for n in entries do' '  for n in (#[] : Array Name) do'
red r3 prover/FvCodeCheck.lean 'unless (axiomsOf env names leaves).all permitted.contains do' 'if false then'
red r4 scripts/spec_stages.sh ' | LC_ALL=C sort > "$SC/modules.txt"' " | grep -vx 'FVSpec\\|FVSpec.Oracle' | LC_ALL=C sort > \"\$SC/modules.txt\"; sed -i '/^FVSpec\$/d' \"\$SC/roots.txt\""
red r6 prover/FvCodeCheck.lean '(here thms)' '(set (thms.map (·.2)))'
red r7 scripts/spec_stages.sh 'if f[3] in taken else None' 'if False else None'
red r8 scripts/spec_lint.py '    if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", name): return "no plain C identifier"' '    return None'
red r9 prover/FvCodeCheck.lean 'let bad := (axiomsOf env #[n] leaves)' 'let bad := (axiomsOf env #[n])'
sed -i 's/axiomsOf env names leaves/axiomsOf env names/' "$W/r9/prover/FvCodeCheck.lean"
red r10 prover/FvCodeCheck.lean '(here defs) leaves' '(here defs) (set (a.listed ++ a.open_))'
red r13 prover/FvCodeCheck.lean ' && !exported.contains n)' ')'
red r14 prover/FvCodeCheck.lean 'own.any fun | .defnInfo v => v.name == `main | .opaqueInfo v => v.name == `main | _ => false' 'own.any (·.name == `main)'
red r11 prover/FvCodeCheck.lean '(here defs)' '(set a.open_)'
red r12 scripts/spec_lint.py '(?:_unsafe_rec|_impl|_override)' '(?!)'
red r5 scripts/verify_proof.sh 'if any FAIL spec_sat spec_mutation spec_code; then' 'if any FAIL spec_sat spec_mutation; then'
sed -i 's/"\${AUDIT\[@\]}" spec_code; do/"${AUDIT[@]}"; do/' "$W/r5/scripts/verify_proof.sh"
python3 -I - "$W/r5/scripts/spec_lint.py" "$CS" "$NOLINT" <<'PY' || err "the red r5's lint"
import sys
p, a, b = sys.argv[1:]; s = open(p, encoding="utf-8").read()
if s.count(a) != 1: sys.exit(1)
open(p, "w", encoding="utf-8").write(s.replace(a, b))
PY

# the stage alone, called as gate_inner.sh calls it, on a copy of the locked side of a variant; no lint
stage() { # stage HARNESS VARIANT TAG
  local r="$W/$2/$3"; mkdir -p "$r/stages" "$r/trusted/.lake"
  (cd "$W/$2/project" && tar --exclude=./.lake --exclude=./spec/solution -cf - .) | (cd "$r/trusted" && tar -xf -)
  RUN="$r" /bin/bash -p -c 'set -uo pipefail; HERE="$1/scripts"; . "$HERE/lib.sh"; . "$HERE/spec_stages.sh"
    LAKE="$LEAN_TC/bin/lake"; PATH="$LEAN_TC/bin:/usr/bin:/bin"; cfg="$RUN/trusted/comparator.json"; chal_mod=Challenge
    check_trees() { :; }; spec_lint() { :; }
    [ "$2" != nolibc ] || clang++() { case $1 in *=libc.so.6) echo libc.so.6;; *) command clang++ "$@";; esac; }
    spec_code_stage' _ "$1" "$3" > "$r/out.txt" 2>&1; }
export -f stage; export W
{ for x in a b c d e f g h i j k l m q s t u v w x y z ab ac ad ae af ah ai; do echo "$ROOT $x run"; done; echo "$ROOT m nolibc"
  echo "$W/r1 h r1"; echo "$W/r2 j r2"; for x in k u v; do echo "$W/r3 $x r3"; done; echo "$W/r7 x r7"; echo "$W/r8 y r8"; echo "$W/r8 z r8"; echo "$W/r9 ab r9"; echo "$W/r10 ad r10"; echo "$W/r11 ae r11"; echo "$W/r13 ah r13"; echo "$W/r14 ai r14"; echo "$W/r4 i r4"; echo "$W/r6 q r6"; echo "$W/r6 s r6"; } > "$W/jobs.txt"
xargs -P 2 -L 1 bash -c 'stage "$@"' _ < "$W/jobs.txt"
st() { cat "$W/$1/${2:-run}/stages/spec_code.status" 2>/dev/null || echo MISSING; }
has() { grep -qE "$2" "$W/$1/${3:-run}/stages/spec_code.log" 2>/dev/null; }
why=""
want() { # want VARIANT STATUS REGEX [TAG]
  [ "$(st "$1" "${4:-run}")" = "$2" ] && has "$1" "$3" "${4:-run}" \
    || why+="(${4:-$1}${4:+ $1}) $(st "$1" "${4:-run}"), expected $2 with /$3/ [$(grep -vE ' OK ' "$W/$1/${4:-run}/stages/spec_code.log" 2>/dev/null | head -3 | tr '\n' ' ' | cut -c1-220)]; "; }
for x in a b c d e g; do want $x FAIL '^SPEC-CODE FVSpec.Ledger CSIMP FV.fee_fast rests on \[sorryAx\]$'; done
want f FAIL '^SPEC-CODE FVSpec.Ledger CSIMP FV.fee_fast rests on \[FV.fee_fast\]$'
want h FAIL '^SPEC-CODE FVSpec.Ledger CSIMP FV.fee_fast is unsafe$'
want i FAIL '^SPEC-CODE FVSpec.Oracle CSIMP FV.fee_fast rests on \[sorryAx\]$'
want j FAIL '^SPEC-CODE Challenge CSIMP FV.fee_fast rests on \[sorryAx\]$'
want k FAIL '^SPEC-CODE FVSpec.Ledger SORRY FV.fee_le$'
want l PASS '^SPEC-CODE FVSpec.Ledger OK [0-9]+ constant\(s\), [0-9]+ theorem\(s\), 1 csimp$'
want m PASS '^SPEC-CODE-UNBUILT spec/challenge/Stray.lean$'; want m PASS '^SPEC-CODE-UNBUILT old/FVSpec/Oracle.lean$'
want q FAIL '^SPEC-CODE FVSpec.Oracle SORRY FV.transfer_conserves$'
want s FAIL '^SPEC-CODE FVSpec.Oracle CSIMP FV.transfer_conserves rests on \[sorryAx\]$'
want t FAIL '^SPEC-CODE-CONFIG a compiled module without a plain name: FVSpec/X.Y.olean$'
for x in q s; do want $x PASS '^SPEC-CODE-DONE ' r6; done
want u FAIL '^SPEC-CODE FVSpec.Ledger SORRY FV.capOf$'
want v FAIL '^SPEC-CODE FVSpec.Ledger AXIOM FV.small rests on \[FV.small\]$'; want v FAIL '^SPEC-CODE FVSpec.Ledger AXIOM FV.digit rests on \[FV.small\]$'
for n in spin secret; do want w PASS "^SPEC-CODE FVSpec.Ledger OPAQUE FV.$n\$"; done
[ "$(grep -c ' OPAQUE ' "$W/w/run/stages/spec_code.log")" = 2 ] || why+="(w) more than the two OPAQUE lines; "
want x FAIL '^SPEC-CODE FVSpec.Oracle EXPORT-TAKEN memcpy FV.cpy: a library that the fuzzer links defines it$'
want y FAIL '^SPEC-CODE FVSpec.Oracle EXPORT-TAKEN lean_fv_c179 FV.own: names with lean_ '; want y FAIL '^SPEC-CODE FVSpec.Oracle EXPORT-TAKEN meta_initialize_own FV.own2: names with meta_initialize_ '
want z FAIL "^SPEC-CODE FVSpec.Oracle EXPORT-TAKEN fv_oracle_init FV.ini: a name of libFuzzer's or the harness's own\$"
want z FAIL '^SPEC-CODE FVSpec.Oracle EXPORT-TAKEN main FV.mn: '
[ "$(st m nolibc)" = ERROR ] && grep -rqs '^SPEC-CODE-LINKED clang++ finds no libc.so.6 on this host$' "$W/m/nolibc" || why+="(aa) no libc: $(st m nolibc), expected ERROR with its line; "
want m PASS '^SPEC-CODE-EXPORTS 3 exported, compared with [0-9]{6,} names '
lint() { python3 -I -B "$ROOT/scripts/spec_lint.py" "$W/$1/project"; }
[ "$(lint y | grep -cE "^SPEC-LINT $O:[0-9]+: export (lean_fv_c179|meta_initialize_own): ")" = 2 ] && [ "$(lint z | grep -cE "^SPEC-LINT $O:[0-9]+: export (fv_oracle_init|main): ")" = 2 ] \
  && lint m > /dev/null || why+="(y), (z) the lint: [$(lint y; lint z)]; "
want ab PASS '^SPEC-CODE-DONE '; want ac PASS '^SPEC-CODE-DONE '; want ad FAIL '^SPEC-CODE FVSpec.Oracle SORRY FV.big$'
[ "$(grep -c ' SORRY ' "$W/ad/run/stages/spec_code.log")" = 1 ] || why+="(ad) not one SORRY line; "
want ae FAIL '^SPEC-CODE FVSpec.Oracle SORRY FV.large$'; want af FAIL '^SPEC-CODE FVSpec.Oracle EXPORT-TAKEN main main: '
want ah FAIL '^SPEC-CODE Challenge SORRY FV.large$'; want ai PASS '^SPEC-CODE-DONE '; want ah PASS '^SPEC-CODE-DONE ' r13
want ai FAIL '^SPEC-CODE Challenge EXPORT-TAKEN main main: ' r14
want ab FAIL '^SPEC-CODE Challenge SORRY FV.transfer_source_le._simp_1$' r9; want ad PASS '^SPEC-CODE-DONE ' r10; want ae PASS '^SPEC-CODE-DONE ' r11
names() { python3 -I -B "$1/scripts/spec_lint.py" "$W/ag/project" | grep -c "a name that Lean's compiler looks up"; }
[ "$(names "$ROOT")" = 3 ] && [ "$(lint ag | grep -c ': export lean_x: ')" = 1 ] && [ "$(lint ag | grep -c '^SPEC-LINT ')" = 4 ] || why+="(ag) the lint: [$(lint ag | tr '\n' ' ')]; "
[ "$(names "$W/r12")" = 0 ] || why+="(red r12) the lint still names them; "
want h PASS '^SPEC-CODE-DONE ' r1
want j PASS '^SPEC-CODE-DONE ' r2; for x in k u v; do want $x PASS '^SPEC-CODE-DONE ' r3; done
want x PASS '^SPEC-CODE-DONE ' r7; for x in y z; do want $x PASS '^SPEC-CODE-DONE ' r8; done
want i PASS '^SPEC-CODE-DONE ' r4

# through the gate
v n; mkdir "$W/o" && cp -r "$W/a/project" "$W/o/project" || err "copy o"
python3 -I -B "$ROOT/scripts/spec_mutate.py" "$W/o/project" > "$W/o/m.lean" && mv "$W/o/m.lean" "$W/o/project/$CH/Mutants.lean" || err "the generator on (o)"
seal() { local k="$W/$1/c179-$1.sha256"
  "$ROOT/scripts/spec_lock.sh" lock "$W/$1/project" "$k" > /dev/null 2>&1 && ssh-keygen -q -Y sign -f "$KEYD/key" -n fv-spec-lock "$k" > /dev/null 2>&1 || err "seal $1"
  printf 'c179 namespaces="fv-spec-lock" %s\n' "$PUB" > "$W/$1/c179-$1.allowed_signers"
  printf 'c179-%s %s c179 ephemeral control key\n' "$1" "$FP" >> "$W/pins.txt"; }
seal n; seal o
gate() { [ "$2" != n ] || unset USER HOME   # each call is a shell of its own
  FV_TEST_HOOK_EPHEMERAL_KEY=c179 FV_SIGNER_PINS="$W/pins.txt" "$1/scripts/verify_proof.sh" --project "$W/$2/project" \
    --lock "$W/$2/c179-$2.sha256" --out "$W/$2/$3" > "$W/$2/$3.out" 2>&1; echo $? > "$W/$2/$3.exit"; }
export -f gate
printf '%s\n' "$ROOT n gate" "$W/h0 o gate" "$ROOT o lint" "$W/r5 o r5" | xargs -P 2 -L 1 bash -c 'gate "$@"' _
x() { cat "$W/$1/$2.exit" 2>/dev/null; }
notpass() { jq -r '.stages | to_entries | map(select(.value != "PASS") | .key + "=" + .value) | join(" ")' "$W/$1/$2/verdict.json" 2>/dev/null; }
[ "$(x n gate)" = 0 ] && [ "$(cat "$W/n/gate/stages/spec_code.status")" = PASS ] || why+="(n) the fixture: exit $(x n gate) [$(notpass n gate)]; "
[ "$(x o gate)" = 1 ] && [ "$(notpass o gate)" = "spec_code=FAIL" ] || why+="(o) behind the lint: exit $(x o gate), not PASS: [$(notpass o gate)], expected spec_code=FAIL alone; "
[ "$(x o lint)" = 3 ] && grep -qE "^SPEC-LINT $L:[0-9]+: csimp " "$W/o/lint/stages/spec_lint.log" && [ ! -e "$W/o/lint/trusted/.lake" ] \
  || why+="(p) the lint: exit $(x o lint) [$(head -2 "$W/o/lint/stages/spec_lint.log" 2>/dev/null | tr '\n' ' ' | cut -c1-200)]; "
[ "$(x o r5)" = 0 ] || why+="(red r5) a gate that does not count the stage exits $(x o r5), expected 0; "

if [ -z "$why" ]; then
  echo "c179_csimp_oracle OK (a)-(e) csimp by sorry, tagged at the theorem, after transfer, by attribute, scoped, local, (f) by an axiom, (g) a def, (h) an unsafe def, (i) in the oracle's module, (j) on a listed theorem: FAIL CSIMP; (k) a helper by sorry: FAIL SORRY; (l) a proved csimp: PASS; (m) the fixture: PASS, stray files listed; (q), (s) a listed name taken by another module: FAIL; (t) a module «X.Y»: refused; (u) a definition by sorry, (v) one over an axiom: FAIL; (w) partial and opaque definitions listed; (x)-(z) an exported C name of libc, of Lean's prefix, of the harness: FAIL; (aa) no libc found: ERROR; (ab) @[simp] on a listed theorem, (ac) an open definition: PASS; (ad) an exported function over it, (ae) its name in another module, (af) main, (ah) an open definition that is exported: FAIL; (ai) a listed theorem main: PASS; (ag) the compiler's names: refused by the lint; the gate: (n) PASS, (o) exit 1 by spec_code alone, (p) exit 3 by the lint; reds (r1)-(r14) differ as they must: they pass what they no longer check"
else
  echo "c179_csimp_oracle WRONG $why"; exit 1
fi
