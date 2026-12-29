#!/usr/bin/env bash
# c174_signed_binding.sh OUTDIR C1_DIR — control c174: the binding is under the spec owner's signature (spec/coupling.pins in
# the locked project, a section per binding; scripts/coupling.py), and a task whose binding is not signed closes only with a
# reason of its own. C1_DIR is control c1's directory (its gate PASS). The harness is a copy whose gate is replaced by a
# stand-in (c1's run, under the case's lock); COUPLE, its campaigns and CLOSE are the real ones. Every lock here is signed
# by a key made in this control's directory and shredded after signing; only the copy's signer_pins.txt trusts it.
# The sections are written by this control with sha256sum, not by the code under test (without the corpus files named by
# the hash of their content, as documented).
#   Signed: (a) the binding as signed: CLOSED without a reason, closure.json names the section, all files covered; closure.md has the
#     line of the places the mutants never change, and none about values that rest on `same` alone, which (i) has; (m)
#     coupling_pins.sh prints the same section; (n) a --cmake-arg as signed couples.
#   BLOCKED at COUPLE, nothing built: (b) a binding whose impl_step returns the oracle's own answer, over a wrong
#     implementation; (c) CMakeLists.txt edited; (d) fv.toml edited; (e) a file added; (f) a file removed; (j) a --cmake-arg that
#     the section does not name, (j2) with another value, (j3) signed and not given; (l) the section twice, (l2) lines before
#     the first section, (l3) an unknown key.
#   (k) At CLOSE, a campaign record of another binding than the signed one: BLOCKED with --unsigned-binding too.
#   Not signed: (g) only another language has a section, (h) no pin file: exit 11, the task stays in CLOSE; then closed
#     with --unsigned-binding REASON (a reason of blanks only: exit 2, still in CLOSE), the reason in closure.json and at the
#     head of closure.md; (i) reduced coverage as
#     well: each reason alone leaves the task in CLOSE, both close it, with a line for each. (r) The project, impl/ and fuzz/ in one
#     repository whose .gitignore names fuzz/corpus/x.h, a header the binding could include, and no pins: with --unsigned-binding
#     REASON, CLOSE still refuses the recorded tree (exit 3, ERROR), which leaves out a checked file (on the signed pins the same
#     file is BLOCKED earlier: control c122 (i)).
#   The fuzz directory inside the implementation directory, through the full path: (o) with its section, CLOSED as signed;
#     (p) without pins, exit 11, then closed with a reason. (q) The comparison alone, without pins: the two directories beside
#     each other, the one inside the other both ways, the same, an empty fuzz directory, one that the lock lists (signed).
#     (q2) A fuzz-directory file whose name has whitespace: coupling.py prints no section (exit 2, naming it); with a section,
#     mismatch, the problem saying why.
# Red: the code before this check: (b) to (f), (j) and (l) pass the campaign, and the wrong implementation of (b) is CLOSED.
# Prints one line "c174_signed_binding OK|WRONG|ERROR ...". The tasks are removed at the end.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; . "$ROOT/scripts/lib.sh"
OUT="${1:?usage: c174_signed_binding.sh OUTDIR C1_DIR}"; C1="${2:?C1_DIR}"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c174.XXXX")" && pwd)
r=""; done_=""; TASKS=(); KEYD=""
CLOSED_STATE=CLOSED; [ -n "${FV_TEST_HOOK_REHEARSAL_KEY:-}" ] && CLOSED_STATE=REHEARSED
shred_key() { [ -d "${KEYD:-}" ] && { find "$KEYD" -type f -exec shred -u {} + 2>/dev/null; rm -rf -- "$KEYD"; }; }
trap 'shred_key; for t in "${TASKS[@]}"; do rm -rf "${FV_ROOT:?}/tasks/${t:?}"; done' EXIT
setup() { echo "c174_signed_binding ERROR setup: $1 (see $W)"; exit 2; }
[ "$(jq -r .verdict "$C1/run/verdict.json" 2>/dev/null)" = PASS ] || setup "no gate PASS in $C1/run"
ID="c174-$(basename "$W" | cut -d. -f2)-"; FX="$ROOT/fixtures/conservation_cpp"
real_pins() { cat "$ROOT/config/signer_pins.txt" "$ROOT"/locks/*.allowed_signers | sha256sum; }; pins0=$(real_pins)

# The bindings: each a fuzz directory of its own beside an implementation.
for k in clean b c d e f; do mkdir -p "$W/$k"; cp -r "$FX/impl" "$FX/fuzz" "$W/$k/" || setup "the binding $k"; done
sed -i 's@return ledger::transfer(s, op.amt, op.bps);@return oracle_step(s, op);@' "$W/b/fuzz/binding.hpp"
sed -i 's@/ 10000)@/ 10001)@' "$W/b/impl/ledger.hpp"
echo '# c174: edited' >> "$W/c/fuzz/CMakeLists.txt"; echo '# c174: edited' >> "$W/d/fuzz/fv.toml"
echo '// c174: added' > "$W/e/fuzz/extra.hpp"; rm "$W/f/fuzz/classes.hpp"
cmp -s "$W/b/fuzz/binding.hpp" "$FX/fuzz/binding.hpp" && setup "the edit of (b)'s binding"
cmp -s "$W/b/impl/ledger.hpp" "$FX/impl/ledger.hpp" && setup "the edit of (b)'s implementation"

# The specs: the same project with different pin files, each locked and signed.
section() { echo "binding $1 diff_transfer"; (cd "$FX/fuzz" && find . -type f | grep -vE '[0-9a-f]{40}$' | LC_ALL=C sort | while IFS= read -r f; do
  echo "file ${f#./} $(sha256sum < "$f" | cut -d' ' -f1)"; done); }
declare -A PF=([good]="$(section cpp; section go)" [other]="$(section go)" [arg]="$(section cpp; echo 'cmake_arg C174_ARG 1')"
  [twice]="$(section cpp; section cpp)" [stray]="$(echo "file x $(printf '0%.0s' $(seq 64))"; section cpp)" [key]="$(section cpp; echo 'extra_key 1')" [none]="")
H="$W/harness"; mkdir -p "$H"
(cd "$ROOT" && tar -cf - --exclude=__pycache__ --exclude=./config/hosts.env ./config ./fuzz ./prover ./scripts ./locks) | tar -xf - -C "$H" || setup "the harness copy"
KEYD=$(mktemp -d "$W/key.XXXX"); chmod 700 "$KEYD"
ssh-keygen -q -t ed25519 -N "" -C "c174 ephemeral control key" -f "$KEYD/key" > /dev/null || setup "no key"
FP=$(ssh-keygen -lf "$KEYD/key.pub" | awk '{print $2}'); PUB=$(cut -d' ' -f1,2 "$KEYD/key.pub")
for s in "${!PF[@]}"; do
  P="$W/spec-$s"; cp -r "$C1/project" "$P" && rm -rf "${P:?}/.lake" "$P/spec/coupling.pins" || setup "the project $s"
  [ -z "${PF[$s]}" ] || echo "${PF[$s]}" > "$P/spec/coupling.pins"
  (cd "$P" && rm -rf .git && git init -q && git add -A -f && git -c user.name=c174 -c user.email=c174@localhost -c commit.gpgsign=false commit -qm c174) || setup "the repository of $s"
  "$H/scripts/spec_lock.sh" lock "$P" "$W/c174-$s.sha256" > /dev/null 2>&1 && ssh-keygen -q -Y sign -f "$KEYD/key" -n fv-spec-lock "$W/c174-$s.sha256" > /dev/null 2>&1 \
    || setup "the lock of $s"
  echo "c174 namespaces=\"fv-spec-lock\" $PUB" > "$W/c174-$s.allowed_signers"; echo "c174-$s $FP c174 ephemeral control key" >> "$H/config/signer_pins.txt"
done
shred_key; [ ! -e "$KEYD" ] || setup "the key is still there"
cat > "$H/scripts/verify_proof.sh" <<SH
#!/usr/bin/env bash
# c174 stand-in: the gate run of control c1, for the lock it is given
while [ \$# -gt 0 ]; do case "\$1" in --out) out="\$2"; shift ;; --lock) lock="\$2"; shift ;; esac; shift; done
cp -r "$C1/run" "\$out" && jq --arg d "\$(sha256sum < "\$lock" | cut -d' ' -f1)" '.lock_digest = \$d' "$C1/run/verdict.json" > "\$out/verdict.json"
SH
bash "$H/scripts/deploy_manifest.sh" c174 > /dev/null || setup "the copy's manifest"
[ ! -f "$ROOT/config/hosts.env" ] || cp "$ROOT/config/hosts.env" "$H/config/hosts.env"

FT=(python3 -I "$H/scripts/formal_task.py")
new() { # new KEY SPEC BINDING [IMPL_DIR] [PROJECT] : a task of its own, gated (state COUPLE); sets T, TD
  local im="${4:-$W/$3/impl}"; K="$1"; T="$ID$1"; TD="$FV_ROOT/tasks/$T"; TASKS+=("$T")
  "${FT[@]}" init "$T" --project "${5:-$W/spec-$2}" --lock "$W/c174-$2.sha256" --cmake-dir "$W/$3/fuzz" --impl-dir "$im" \
    --target diff_transfer --fuzz-runs 2000 > "$W/$K.out" 2>&1 || setup "($K) init: $(tail -1 "$W/$K.out" | cut -c1-120)"
  "${FT[@]}" spec-lock "$T" >> "$W/$K.out" 2>&1; [ "$(st)" = DECOMPOSE ] || setup "($K) the signed lock: $(tail -1 "$W/$K.out" | cut -c1-160)"
  # The proof is c1's and the gate a stand-in: the steps between are not this control's subject.
  jq '.state = "AUDIT"' "$TD/state.json" > "$W/$K.state" && cp "$W/$K.state" "$TD/state.json"
  "${FT[@]}" audit "$T" >> "$W/$K.out" 2>&1; [ "$(st)" = COUPLE ] || setup "($K) the stand-in gate: $(tail -1 "$W/$K.out" | cut -c1-160)"; }
st() { jq -r .state "$TD/state.json" 2>/dev/null; }
step() { "${FT[@]}" "$@" >> "$W/$K.out" 2>&1; rc=$?; S=$(st); rm -rf "$W/task-$K"; cp -r "$TD" "$W/task-$K"; }   # step COMMAND TASK ...
say() { r+="($K) $1: exit $rc, state $S [$(tail -1 "$W/$K.out" | cut -c1-170)]; "; }
is() { [ "$rc" = "$1" ] && [ "$S" = "$2" ]; }
ok() { done_+="$K "; }

new a good clean; step couple "$T"; step close "$T"; CA="$W/task-a/couple-1/fuzz.json"
if is 0 "$CLOSED_STATE" && jq -e '.binding_signature.state == "signed" and .binding_signature.section == "cpp diff_transfer" and .binding_signature.uncovered == []
     and (has("unsigned_binding") | not) and .fuzz.verdict == "PASS"' "$TD/closure.json" > /dev/null \
   && jq -e '.fuzz.same_alone == [] and [.gate.passed_over[].function] == ["feeOf"]' "$TD/closure.json" > /dev/null && grep -q '^- spec_mutation, passed over (.*: feeOf 1 x \*, 1 x /, 2 x number$' "$TD/closure.md" \
   && ! grep -q "rest on the binding's" "$TD/closure.md" && grep -q 'every file signed with the spec (section cpp diff_transfer)' "$TD/closure.md"; then ok; else say "the signed binding did not close as signed"; fi
blocked() { # blocked PATTERN RUN_DIR : the campaign's own verdict, with nothing built
  local j="$2/fuzz.json"
  if jq -e --arg w "$1" '.exit == 2 and .verdict == "BLOCKED" and (.detail | contains("spec/coupling.pins: ") and contains($w))' "$j" > /dev/null 2>&1 && [ ! -e "$2/build" ]; then ok
  else r+="($K) the campaign: $(jq -r '"\(.verdict) [\(.detail[0:110])]"' "$j" 2>/dev/null || echo none), build $([ -e "$2/build" ] && echo yes || echo no) (want BLOCKED: $1); "; fi; }
for c in "b|binding.hpp pinned" "c|CMakeLists.txt pinned" "d|fv.toml pinned" "e|extra.hpp not pinned" "f|classes.hpp pinned, but the fuzz directory has no such file"; do
  new "${c%%|*}" good "${c%%|*}"; step couple "$T"
  if [ "$S" = BLOCKED ]; then blocked "${c#*|}" "$TD/couple-1"
  else say "COUPLE did not stop"; [ "$S" = CLOSE ] && { step close "$T"; r+="($K) then CLOSE: exit $rc, state $S; "; }; fi
done
fuzz() { # fuzz KEY SPEC ARGS... : a campaign of the clean binding, without a task
  K="$1"; local s="$2"; shift 2; mkdir -p "$W/run-$K"
  "$H/fuzz/run_fuzz.sh" --lean-project "$W/spec-$s" --lock "$W/c174-$s.sha256" --cmake-dir "$W/clean/fuzz" --impl-dir "$W/clean/impl" --target diff_transfer \
    --corpus "$W/run-$K/corpus" --no-merge --out "$W/run-$K/run" --runs 200 "$@" > "$W/$K.out" 2>&1; rc=$?; }
fuzz j good --cmake-arg -DC174_ARG=1; blocked "cmake_arg C174_ARG not pinned" "$W/run-j/run"
fuzz j2 arg --cmake-arg -DC174_ARG=2; blocked "cmake_arg C174_ARG pinned 1, used 2" "$W/run-j2/run"
fuzz j3 arg; blocked "cmake_arg C174_ARG pinned, but not given" "$W/run-j3/run"
fuzz l twice; blocked "the section cpp diff_transfer twice" "$W/run-l/run"
fuzz l2 stray; blocked "lines before the first 'binding' line" "$W/run-l2/run"
fuzz l3 key; blocked "unknown key extra_key" "$W/run-l3/run"
fuzz n arg --cmake-arg -DC174_ARG=1
{ [ $rc = 0 ] && jq -e '.verdict == "PASS" and .binding_signature.state == "signed" and (.binding_signature.checked | index("cmake_arg C174_ARG"))' "$W/run-n/run/fuzz.json" > /dev/null; } \
  && ok || r+="(n) exit $rc [$(jq -r .detail "$W/run-n/run/fuzz.json" 2>/dev/null | cut -c1-120)]; "

# (k) CLOSE alone: a's record, rewritten to name the edited binding of (c) as the one fuzzed.
new k good c
jq --argjson s "$(python3 -I "$ROOT/scripts/source_digests.py" --impl-dir "$W/c/impl" --binding-dir "$W/c/fuzz" --exclude "$W/c/fuzz/corpus")" \
  '.source_digests = $s | .corpus = $s.binding_dir + "/corpus" | .impl_dir = $s.impl_dir' "$CA" > "$W/k.json"
forge() { # forge RECORD : the task in CLOSE with that campaign record
  mkdir -p "$W/couple-$K" && cp "$1" "$W/couple-$K/fuzz.json" && jq --arg c "$W/couple-$K" '.state = "CLOSE" | .last_couple = $c | .harness.couple = .harness.audit' "$TD/state.json" > "$W/$K.state" \
    && cp "$W/$K.state" "$TD/state.json" || setup "($K) the forged state"; }
forge "$W/k.json"; step close "$T" --unsigned-binding "c174: a reason"
if is 11 BLOCKED && [ ! -e "$TD/closure.json" ] && grep -q 'differs from its signed coupling pins: CMakeLists.txt pinned' "$W/$K.out"; then ok; else say "CLOSE of another binding than the signed one"; fi

mkdir "$W/parent" && cp -r "$FX"/impl/. "$FX/fuzz" "$W/parent/" || setup "the layout of (o)"
new o good parent "$W/parent"; step couple "$T"; step close "$T"
if is 0 "$CLOSED_STATE" && jq -e '.binding_signature.state == "signed" and (.binding_signature.checked | index("file binding.hpp")) and (has("unsigned_binding") | not)' "$TD/closure.json" > /dev/null; then ok
else say "the fuzz directory inside the implementation directory, signed"; fi
new p none parent "$W/parent"; step couple "$T"; step close "$T"; a1="$rc:$S"
{ [ "$a1" = 11:CLOSE ] && [ ! -e "$TD/closure.json" ] && grep -q "CLOSE refused: binding not signed" "$W/$K.out"; } || say "the same, not signed: close without a reason"
[ "$a1" != 11:CLOSE ] || { step close "$T" --unsigned-binding "c174: a reason"
  if is 0 "$CLOSED_STATE" && jq -e '.binding_signature.state == "none" and (.unsigned_binding.uncovered | index("binding.hpp"))' "$TD/closure.json" > /dev/null; then ok; else say "the same, closed with the reason"; fi; }
K=q; mkdir "$W/q" "$W/q/empty" && cp -r "$W/parent" "$W/q/par" && cp -r "$W/parent" "$W/q/in" && mkdir "$W/q/in/fuzz/impl" && mv "$W/q/in/ledger.hpp" "$W/q/in/fuzz/impl/" || setup "the layouts of (q)"
(cd "$W/q/par" && find fuzz -type f -print0 | xargs -0 sha256sum) > "$W/q/lock"
state() { # state IMPL FUZZ [LOCK] : STATE, then the number of files not covered, whether binding.hpp and impl/ledger.hpp are among them
  python3 -I -B "$ROOT/scripts/source_digests.py" --impl-dir "$1" --binding-dir "$2" > "$W/q/rec.json" || return 1
  python3 -I -B "$ROOT/scripts/coupling.py" check --lang cpp --target diff_transfer --src "$W/q/rec.json" --project "$W/q/par" ${3:+--lock "$3"} \
    | jq -r '"\(.state):\(.uncovered | length > 0):\(.uncovered | index("binding.hpp") != null):\(.uncovered | index("impl/ledger.hpp") != null)"'; }
q="$(state "$FX/impl" "$W/q/par/fuzz") $(state "$W/q/par" "$W/q/par/fuzz") $(state "$W/q/in/fuzz/impl" "$W/q/in/fuzz") $(state "$W/q/in/fuzz" "$W/q/in/fuzz") $(state "$FX/impl" "$W/q/empty") $(state "$W/q/par" "$W/q/par/fuzz" "$W/q/lock")"
qw="none:true:true:false none:true:true:false none:true:true:false none:true:true:true none:true:false:false signed:false:false:false"
[ "$q" = "$qw" ] && ok || r+="(q) the layouts give $q (want $qw); "
K=q2   # a fuzz-directory file whose name has whitespace: no section can name it; with a section, mismatch saying why
cp -r "$W/q/par" "$W/q/sp" && echo x > "$W/q/sp/fuzz/my notes.txt" || setup "the layout of (q2)"
python3 -I -B "$ROOT/scripts/source_digests.py" --impl-dir "$W/q/sp" --binding-dir "$W/q/sp/fuzz" > "$W/q/sp.json"
python3 -I -B "$ROOT/scripts/coupling.py" section --lang cpp --target diff_transfer --src "$W/q/sp.json" --project "$W/q/sp" > /dev/null 2> "$W/q/sp.err"; q2=$?
printf 'binding cpp diff_transfer\n' > "$W/q/sp.pins"
q2s=$(python3 -I -B "$ROOT/scripts/coupling.py" check --pins "$W/q/sp.pins" --lang cpp --target diff_transfer --src "$W/q/sp.json" --project "$W/q/sp" \
  | jq -r '"\(.state):\(.problems | map(select(contains("whitespace"))) | length)"')
{ [ $q2 = 2 ] && grep -q "name has whitespace, which spec/coupling.pins cannot name: 'my notes.txt'" "$W/q/sp.err" && [ "$q2s" = mismatch:1 ]; } && ok \
  || r+="(q2) a file name with whitespace: section exit $q2 [$(head -1 "$W/q/sp.err" | cut -c1-100)], check $q2s (want 2, mismatch:1); "
for c in "g other has no section for cpp diff_transfer" "h none the signed lock has no spec/coupling.pins"; do
  read -r k s why <<< "$c"; new "$k" "$s" clean; step couple "$T"; [ "$S" = CLOSE ] || { say "COUPLE"; continue; }
  step close "$T"; { is 11 CLOSE && [ ! -e "$TD/closure.json" ] && grep -q "CLOSE refused: binding not signed (.*$why" "$W/$K.out"; } || { say "close without a reason"; continue; }
  step close "$T" --reduced-coverage "c174: the wrong reason"; is 11 CLOSE || { say "close with the other reason"; continue; }
  step close "$T" --unsigned-binding " 	"; { is 2 CLOSE && grep -q 'needs a reason, not blanks' "$W/$K.out"; } || { say "close with a blank reason"; continue; }
  step close "$T" --unsigned-binding "c174: a reason"
  if is 0 "$CLOSED_STATE" && jq -e --arg w "$why" '.unsigned_binding.reason == "c174: a reason" and (.unsigned_binding.gap | contains($w)) and .binding_signature.state == "none"
       and (.unsigned_binding.uncovered | index("binding.hpp")) and (has("reduced_coverage") | not)' "$TD/closure.json" > /dev/null \
     && grep -q '^BINDING NOT SIGNED: c174: a reason (' <<< "$(sed '/^# Closure report/,$d' "$TD/closure.md")"; then ok; else say "close with the reason"; fi
done
new i none clean; jq '.classes.retention.complete = false | .same_alone = ["`same` alone: C174 (x)"]' "$W/task-h/couple-1/fuzz.json" > "$W/i.json" 2>/dev/null; forge "$W/i.json"
step close "$T" --unsigned-binding "c174: one"; a1="$rc:$S"; step close "$T" --reduced-coverage "c174: two"; a2="$rc:$S"
step close "$T" --unsigned-binding "c174: one" --reduced-coverage "c174: two"
if [ "$a1 $a2" = "11:CLOSE 11:CLOSE" ] && is 0 "$CLOSED_STATE" && jq -e '.unsigned_binding.reason == "c174: one" and .reduced_coverage.reason == "c174: two"' "$TD/closure.json" > /dev/null \
   && [ "$(sed '/^# Closure report/,$d' "$TD/closure.md" | grep -cE '^(BINDING NOT SIGNED: c174: one|REDUCED COVERAGE: c174: two)')" = 2 ] \
   && grep -qxF -- "- comparison: the harness could not check these values itself; they rest on the binding's \`same\` alone: C174 (x)" "$TD/closure.md"; then ok; else say "both gaps (one reason: $a1, $a2)"; fi
mkdir "$W/r" && cp -r "$W/spec-none" "$W/r/lean" && rm -rf "$W/r/lean/.git" && cp -r "$FX/impl" "$FX/fuzz" "$W/r/" && printf 'fuzz/corpus/x.h\n' > "$W/r/.gitignore" \
  && echo '#define FV_C174 1' > "$W/r/fuzz/corpus/x.h" && (cd "$W/r" && git init -q && git add -A && git -c user.name=c174 -c user.email=c174@localhost -c commit.gpgsign=false commit -qm c174) \
  && [ -z "$(git -C "$W/r" ls-files fuzz/corpus/x.h)" ] || setup "the layout of (r)"
new r none r "" "$W/r/lean"
jq --argjson s "$(python3 -I "$ROOT/scripts/source_digests.py" --impl-dir "$W/r/impl" --binding-dir "$W/r/fuzz" --exclude "$W/r/fuzz/corpus")" \
  '.source_digests = $s | .corpus = $s.binding_dir + "/corpus" | .impl_dir = $s.impl_dir' "$W/task-h/couple-1/fuzz.json" > "$W/r.json" 2>/dev/null \
  && jq -e '.source_digests.binding | has("corpus/x.h")' "$W/r.json" > /dev/null || setup "(r) the campaign record"
forge "$W/r.json"; step close "$T" --unsigned-binding "c174: a reason"
if is 3 ERROR && [ ! -e "$TD/closure.json" ] && grep -q 'CLOSE refused: the recorded tree differs from the checked files (fuzz/corpus/x.h)' "$W/$K.out"; then ok
else say "an unsigned binding with a file git ignores"; fi
K=m; "$H/scripts/coupling_pins.sh" --lang cpp --target diff_transfer --fuzz-dir "$FX/fuzz" 2> "$W/m.err" | grep -v '^#' > "$W/m.section"
[ "$(LC_ALL=C sort "$W/m.section")" = "$(section cpp | LC_ALL=C sort)" ] && ok || r+="(m) coupling_pins.sh prints another section [$(head -1 "$W/m.err" | cut -c1-100)]; "
[ "$(real_pins)" = "$pins0" ] || r+="the real pins or allowed signers changed; "
[ -z "$(find "$W" -name 'key' -o -name 'key.pub')" ] || r+="key material left; "
if [ -z "$r" ]; then
  echo "c174_signed_binding OK $(wc -w <<< "$done_") cases: (a) the binding as signed: $CLOSED_STATE without a reason; BLOCKED before any build: (b) impl_step returning the oracle's answer, (c) CMakeLists.txt, (d) fv.toml, (e) a file added, (f) removed, (j) a --cmake-arg not signed, with another value, not given, (l) a malformed pin file; (k) another binding at CLOSE: BLOCKED with a reason too; (g) another language's section, (h) no pins: exit 11, then $CLOSED_STATE with --unsigned-binding, said at the head of closure.md; (i) two gaps need both reasons; (r) an unsigned binding with a file git ignores: ERROR; (m) the printed section; (n) a signed --cmake-arg; the fuzz directory inside the implementation directory: (o) signed, $CLOSED_STATE, (p) not signed, exit 11 without a reason; (q) six layouts; key shredded"
else echo "c174_signed_binding WRONG ${r% } (cases as wanted: ${done_:-none}; see $W)"; exit 1; fi
