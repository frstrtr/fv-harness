#!/usr/bin/env bash
# c146_close_ton_pins.sh OUTDIR C1DIR — control c146: CLOSE's TON-TVM coupling refusals (scripts/formal_task.py), with
# crafted campaign records and real gate runs; no TON-TVM runtime is needed. C1DIR is run_controls.sh's c1_clean
# (project/, run/: a gate PASS of the conservation fixture under its signed lock).
#   (a) a ton-tvm task under a signed lock whose spec/coupling.pins (the conservation fixture's) has no ton-tvm section, the
#       campaign record naming that pins file: BLOCKED, "has no section for ..., which a TON-TVM spec must carry";
#   (b) wallet v3 r2 under its signed lock, the campaign record naming other coupling pins: ERROR, "checked coupling pins";
#   (c) the same with the fuzzed binding (binding.py) differing from its signed pins: BLOCKED, even with a reason, "differs from its signed
#       coupling pins: binding.py";
#   (d) the same, all consistent: CLOSED (REHEARSED in a pre-sign rehearsal), the closure naming the pins file
#       (closure.json .fuzz.ton_tvm.coupling_pins.file_sha256 is the signed spec/coupling.pins). Its record names no
#       expect_code_hash, and the receipt says that no deployed bytecode hash was given (control c176's TON-TVM case);
#   (e) as (d), with expect_code_hash: the receipt says the hash was given, and not read from the chain;
#   (f) a ton-tvm task whose signed lock has no spec/coupling.pins at all (the conservation fixture without it): BLOCKED,
#       "must carry spec/coupling.pins". That lock is signed by a key made and shredded here, pinned only in this control's
#       own deployments (a green one and the red one below, each with a clean harness record), which gate and close (f).
# Red: formal_task.py without its TON-TVM coupling block: (a), (b), (c) and (f) each close (exit 0, CLOSED or REHEARSED),
# so a red copy that fails for another reason is not read as a red.
# Prints one line "c146_close_ton_pins OK|WRONG ...". The tasks are removed at the end.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$ROOT/scripts/lib.sh"
OUT="$1"; C1="$2"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c146.XXXX")" && pwd); r=""
CLOSED_STATE=CLOSED; [ -n "${FV_TEST_HOOK_REHEARSAL_KEY:-}" ] && CLOSED_STATE=REHEARSED
EX="$ROOT/examples/wallet-v3r2-ton-tvm"; L3="$ROOT/locks/wallet-v3r2.sha256"; LC="$ROOT/locks/conservation.sha256"
ID="c146-$(basename "$W" | cut -d. -f2 | tr -c 'A-Za-z0-9\n' '-')"; TASKS=()
trap 'for t in "${TASKS[@]}"; do rm -rf "${FV_ROOT:?}/tasks/${t:?}"; done; find "$W" -path "$W/key.*" -type f -exec shred -u {} + 2> /dev/null' EXIT
# wallet v3 r2: the signed spec in a committed copy, a gate run of it, the contract and fuzz directories
P3="$W/v3/lean"; mkdir -p "$W/v3"; cp -r "$EX/lean" "$P3"; rm -rf "$P3/.lake"; cp -r "$EX/contract" "$W/v3/contract"
cp -r "$EX/fuzz" "$W/v3/fuzz"; cp -r "$EX/fuzz" "$W/v3/fuzz-edited"; printf '\n# c146: edited after the pins were signed\n' >> "$W/v3/fuzz-edited/binding.py"
(cd "$P3" && git init -q && git add -A && git -c user.name=c146 -c user.email=c146@localhost commit -qm c146)
"$ROOT/scripts/verify_proof.sh" --project "$P3" --lock "$L3" --out "$W/v3/run" > "$W/v3/gate.out" 2>&1
[ "$(jq -r .verdict "$W/v3/run/verdict.json" 2>/dev/null)" = PASS ] || r+="setup: the wallet v3 r2 gate run is $(jq -r .verdict "$W/v3/run/verdict.json" 2>/dev/null) [$(tail -1 "$W/v3/gate.out" | cut -c1-120)]; "
PINS=$(sha256sum < "$P3/spec/coupling.pins" | cut -d' ' -f1)
src() { python3 -I "$ROOT/scripts/source_digests.py" --impl-dir "$1" --binding-dir "$2" --exclude "$2/corpus"; }
# A campaign record of the kind run_fuzz.sh writes for a ton-tvm PASS (only the fields CLOSE reads).
fzrec() { # fzrec DIR LOCK SOURCE_RECORD PINS_SHA|null [EXPECT_CODE_HASH]
  mkdir -p "$1"; jq -n --arg d "$(sha256sum < "$2" | cut -d' ' -f1)" --argjson src "$3" --arg p "$4" --arg x "${5:-}" \
    --arg e "$FV_TON_TVM_EMULATOR_SHA256" --arg t "$FV_TON_TVM_TREE_SHA256" \
    '{lang: "ton-tvm", verdict: "PASS", lock_digest: $d, source_digests: $src, corpus: ($src.binding_dir + "/corpus"),
      classes: {inputs: 10, retention: {complete: true, runs: 200000, retained: []}}, env: {overrides: []},
      ton_tvm: {emulator_sha256: $e, install_tree_sha256: $t, config_profile: {config_cell_hash: "c146"},
                code_hash: "c146", expect_code_hash: (if $x == "" then null else $x end), processes: {with_transactions: 1},
                coupling_pins: (if $p == "null" then null else {file_sha256: $p, checked: ["binding.py"]} end)},
      rehearsal: ($ENV.FV_TEST_HOOK_REHEARSAL_KEY // null)}' > "$1/fuzz.json"; }
hrec() { python3 -I "$1" harness | jq -c '{before: ., after: .} | {audit: ., couple: .}'; }   # the harness record AUDIT and COUPLE leave (c173)
ub() { grep -qs "^binding $2 $3\$" "$1/spec/coupling.pins" || echo "--unsigned-binding=$4"; }   # ub PROJECT LANG TARGET REASON: needed until the lock signs this binding
close() { # close KEY PROJECT LOCK AUDIT COUPLE IMPL FUZZ [FORMAL_TASK] -> rc; output in W/KEY.out
  local t="$ID$1"; TASKS+=("$t"); mkdir -p "$FV_ROOT/tasks/$t"
  jq -n --arg t "$t" --arg p "$2" --arg l "$3" --arg d "$(sha256sum < "$3" | cut -d' ' -f1)" --arg a "$4" --arg c "$5" \
    --arg im "$6" --arg cm "$7" --argjson h "$(hrec "${8:-$ROOT/scripts/formal_task.py}")" '{harness: $h, task: $t, state: "CLOSE", project: $p, lock: $l, lock_digest: $d, lang: "ton-tvm",
    cpp: {lang: "ton-tvm", cmake_dir: $cm, impl_dir: $im, target: "diff_wallet"}, last_audit: $a, last_couple: $c,
    history: [], stubs: {}, rounds: 0}' > "$FV_ROOT/tasks/$t/state.json"
  python3 -I "${8:-$ROOT/scripts/formal_task.py}" close "$t" $(ub "$2" ton-tvm diff_wallet c146) > "$W/$1.out" 2>&1; local rc=$?
  cp -r "$FV_ROOT/tasks/$t" "$W/task-$1"; return $rc
}
SRC3=$(src "$W/v3/contract" "$W/v3/fuzz"); SRC3E=$(src "$W/v3/contract" "$W/v3/fuzz-edited")
SRCC=$(src "$W/v3/contract" "$W/v3/fuzz")
fzrec "$W/b" "$L3" "$SRC3" "$(printf 'f%.0s' $(seq 64))"
fzrec "$W/c" "$L3" "$SRC3E" "$PINS"; fzrec "$W/d" "$L3" "$SRC3" "$PINS"; fzrec "$W/e" "$L3" "$SRC3" "$PINS" c146
PC="$W/cons"; cp -r "$C1/project" "$PC"; rm -rf "$PC/.lake"
(cd "$PC" && git init -q && git add -A && git -c user.name=c146 -c user.email=c146@localhost commit -qm c146)
PINSC=$(sha256sum < "$PC/spec/coupling.pins" | cut -d' ' -f1)
fzrec "$W/a" "$LC" "$SRCC" "$PINSC"
# (f): the conservation project without spec/coupling.pins, locked here and signed by a one-time key
PN="$W/nopins/lean"; mkdir -p "$W/nopins"; cp -r "$PC" "$PN"; rm -rf "$PN/.git" "$PN/spec/coupling.pins"
(cd "$PN" && git init -q && git add -A && git -c user.name=c146 -c user.email=c146@localhost commit -qm c146)
LN="$W/nopins/c146-nopins.sha256"; bash "$ROOT/scripts/spec_lock.sh" lock "$PN" "$LN" > /dev/null
K=$(mktemp -d "$W/key.XXXX"); ssh-keygen -q -t ed25519 -N "" -C "c146: one-time control key" -f "$K/key" > /dev/null
ssh-keygen -q -Y sign -f "$K/key" -n fv-spec-lock "$LN" > /dev/null 2>&1
NPIN="c146-nopins $(ssh-keygen -lf "$K/key.pub" | awk '{print $2}')"
printf 'c146 namespaces="fv-spec-lock" %s\n' "$(cut -d' ' -f1,2 "$K/key.pub")" > "$W/nopins/c146-nopins.allowed_signers"
find "$K" -type f -exec shred -u {} +; rmdir "$K"
[ -s "$LN.sig" ] && ! grep -q coupling.pins "$LN" || r+="setup: the (f) lock is unsigned or names coupling pins; "
mkh() { # mkh DIR: a deployment of this harness of its own, which pins the (f) key; deploy_manifest after any change
  mkdir -p "$1/scripts"; cp -r "$ROOT/scripts/." "$1/scripts/"; for d in config prover fuzz; do cp -r "$ROOT/$d" "$1/$d"; done
  for d in locks fixtures examples; do ln -s "$ROOT/$d" "$1/$d"; done; echo "$NPIN" >> "$1/config/signer_pins.txt"; }
HG="$W/green"; mkh "$HG"; bash "$HG/scripts/deploy_manifest.sh" c146-green > /dev/null
"$HG/scripts/verify_proof.sh" --project "$PN" --lock "$LN" --out "$W/nopins/run" > "$W/nopins/gate.out" 2>&1
[ "$(jq -r .verdict "$W/nopins/run/verdict.json" 2>/dev/null)" = PASS ] || r+="setup: the (f) gate run is $(jq -r .verdict "$W/nopins/run/verdict.json" 2>/dev/null) [$(tail -1 "$W/nopins/gate.out" | cut -c1-120)]; "
fzrec "$W/f" "$LN" "$SRCC" null
run_all() { # run_all SUFFIX [FORMAL_TASK]
  close "a$1" "$PC" "$LC" "$C1/run" "$W/a" "$W/v3/contract" "$W/v3/fuzz" "${2:-}"; RA=$?
  close "f$1" "$PN" "$LN" "$W/nopins/run" "$W/f" "$W/v3/contract" "$W/v3/fuzz" "${2:-$HG/scripts/formal_task.py}"; RF=$?
  close "b$1" "$P3" "$L3" "$W/v3/run" "$W/b" "$W/v3/contract" "$W/v3/fuzz" "${2:-}"; RB=$?
  close "c$1" "$P3" "$L3" "$W/v3/run" "$W/c" "$W/v3/contract" "$W/v3/fuzz-edited" "${2:-}"; RC=$?
}
run_all ""
{ [ $RA = 11 ] && grep -qE 'has no section for .*, which a TON-TVM spec must carry$' "$W/a.out"; } || r+="(a) exit=$RA [$(tail -1 "$W/a.out" | cut -c1-120)]; "
{ [ $RF = 11 ] && grep -q 'a TON-TVM spec must carry spec/coupling.pins in its signed lock' "$W/f.out"; } || r+="(f) exit=$RF [$(tail -1 "$W/f.out" | cut -c1-120)]; "
{ [ $RB = 3 ] && grep -q 'the campaign checked coupling pins' "$W/b.out"; } || r+="(b) exit=$RB [$(tail -1 "$W/b.out" | cut -c1-120)]; "
{ [ $RC = 11 ] && grep -q 'differs from its signed coupling pins: binding.py' "$W/c.out"; } || r+="(c) exit=$RC [$(tail -1 "$W/c.out" | cut -c1-120)]; "
close d "$P3" "$L3" "$W/v3/run" "$W/d" "$W/v3/contract" "$W/v3/fuzz"; RD=$?
DP=$(jq -r .fuzz.ton_tvm.coupling_pins.file_sha256 "$W/task-d/closure.json" 2>/dev/null)
{ [ $RD = 0 ] && [ "$(jq -r .state "$W/task-d/state.json" 2>/dev/null)" = "$CLOSED_STATE" ] && [ "$DP" = "$PINS" ]; } \
  || r+="(d) exit=$RD state=$(jq -r .state "$W/task-d/state.json" 2>/dev/null) closure pins=${DP:0:16} (want ${PINS:0:16}) [$(tail -1 "$W/d.out" | cut -c1-140)]; "
close e "$P3" "$L3" "$W/v3/run" "$W/e" "$W/v3/contract" "$W/v3/fuzz"; RE=$?
rl() { sed '/^# Closure report/,$d' "$W/task-$1/closure.md" 2>/dev/null | grep '^DEPLOYED CODE: '; }
{ jq -e '.deployed_code.hash_given == false' "$W/task-d/closure.json" > /dev/null 2>&1 && [[ "$(rl d)" == "DEPLOYED CODE: NO DEPLOYED BYTECODE HASH GIVEN: "* ]]; } \
  || r+="(d) the receipt does not say that no deployed bytecode hash was given [$(rl d | cut -c1-80)]; "
{ [ $RE = 0 ] && jq -e '.deployed_code.hash_given == true' "$W/task-e/closure.json" > /dev/null 2>&1 && [[ "$(rl e)" == *"equals the hash given in fv.toml"* ]]; } \
  || r+="(e) exit=$RE [$(rl e | cut -c1-80)] [$(tail -1 "$W/e.out" | cut -c1-140)]; "
# red: the same records under a formal_task.py without its TON-TVM coupling block
HR="$W/red"; mkh "$HR"
python3 -I - "$HR/scripts/formal_task.py" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
a = s.index("    # The signed binding (spec/coupling.pins, in the lock;")
b = s.index("    # Test hooks (controls only", a)
open(p, "w").write(s[:a] + """    # c146 red: no TON-TVM coupling check
    pin_sha, bsig = None, {"state": "signed", "section": "-", "file_sha256": None, "checked": [], "uncovered": []}
""" + s[b:])
PY
bash "$HR/scripts/deploy_manifest.sh" c146-red > /dev/null   # a deployment of its own: its harness record is clean
if grep -q 'c146 red: no TON-TVM coupling check' "$HR/scripts/formal_task.py"; then
  run_all "-red" "$HR/scripts/formal_task.py"
  grep -q 'which a TON-TVM spec must carry' "$W/a-red.out" && r+="(red a) still refused for the pins; "
  grep -q 'must carry spec/coupling.pins' "$W/f-red.out" && r+="(red f) still refused for the pins; "
  grep -q 'the campaign checked coupling pins' "$W/b-red.out" && r+="(red b) still refused for the pins; "
  grep -q 'differs from its signed coupling pins' "$W/c-red.out" && r+="(red c) still refused for the pins; "
  for k in a b c f; do eval "rc=\$R${k^^}"
    sr=$(jq -r .state "$W/task-$k-red/state.json" 2>/dev/null)
    { [ "$rc" = 0 ] && [ "$sr" = "$CLOSED_STATE" ]; } || r+="(red $k) the red did not close: exit $rc, state $sr (want 0, $CLOSED_STATE) [$(tail -1 "$W/$k-red.out" | cut -c1-120)]; "
  done
else r+="(red) the red patch did not apply; "; fi
if [ -z "$r" ]; then
  echo "c146_close_ton_pins OK CLOSE of a ton-tvm task: (a) no ton-tvm section in the signed coupling pins: BLOCKED; (b) the campaign checked other pins: ERROR; (c) the fuzzed binding differs from the signed pins: BLOCKED, a reason given; (d) all consistent: $CLOSED_STATE, the closure naming the signed pins file and saying that no deployed bytecode hash was given; (e) with expect_code_hash: the receipt says it was given; (f) no spec/coupling.pins in the signed lock: BLOCKED; red: without the coupling check, (a)-(c) and (f) each close ($CLOSED_STATE)"
else
  echo "c146_close_ton_pins WRONG ${r% } (see $W)"; exit 1
fi
