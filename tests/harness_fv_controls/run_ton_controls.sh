#!/usr/bin/env bash
# run_ton_controls.sh OUTDIR — controls for --lang ton-tvm (the TON-TVM reference executor: ton's
# libemulator v2026.10, fuzz/ton-tvm/fv_ton_tvm.py) on the wallet v3 r2 example
# (examples/wallet-v3r2-ton-tvm). Its spec is run as a DRAFT (an unsigned manifest written here):
# every verdict reads "DRAFT ...", which is enough to show what each control shows; nothing is countable.
#
#   c76_ton_tvm_clean   the pinned wallet v3 r2 code against the model, an execution budget: DRAFT PASS;
#                       fuzz.json records the emulator's and the install tree's sha256, the config
#                       profile's cell hash, the code cell hash 84dafa44…d599, only lo in every fuzz
#                       process, and at least one process with a transaction
#   c77_ton_tvm_drift   three wrong wallets built from patched copies of the same source, each pinned to its
#                       OWN code hash (so it is built and run, never stopped by the pin), each must FAIL as
#                       an oracle/implementation mismatch within its execution budget: (a) the seqno is
#                       not incremented; (b) ACCEPT before the signature check (a badly signed external
#                       is accepted); (c) every send's mode replaced by 3; (d) the get-methods seqno and
#                       get_public_key swapped (only the S7 comparison sees it); (e) bits after the last
#                       message ignored (only a malformed body, shape 2, shows it); each variant's spec copy carries
#                       the variant's own coupling pins (scripts/coupling_pins.sh), so it reaches the comparison;
#                       (m) drift (a) against the example's committed pins: BLOCKED at the pin check, before any build
#   c78_ton_tvm_pins    (a) a code that assembles to another hash than expect_code_hash: BLOCKED before
#                       the oracle is built; (b) a config profile whose bytes differ from its record,
#                       (c) another emulator sha256 pin, (d) another install-tree pin: each ERROR; (e) a caller's
#                       LD_PRELOAD never reaches the run (the v0.3.4 environment guard): the normal DRAFT PASS,
#                       a canary library loaded only before run_fuzz.sh's clean re-exec; red: with LD_PRELOAD kept by
#                       the allowlist the clean child loads it, and a second check in run_fuzz.sh refuses the run (ERROR)
#                       Signed coupling pins (spec/coupling.pins in the locked project): (f) every item pinned as
#                       used: DRAFT PASS, the keys recorded; (g) another binding.py hash, (h) another code hash, (i) a
#                       missing key, (j) an unknown key, (m) a key with no value, and with the venv lock itself missing
#                       (n) its pin empty ("has no value") and (o) its pin set ("could not be measured"): each BLOCKED
#                       before the build; (k)
#                       a signed lock without coupling pins: BLOCKED (c5d pattern: an ephemeral key made in the control's own mktemp dir,
#                       shredded after signing or by an EXIT trap, trusted only through the control's temporary pins
#                       file, the run marked by the recorded hook FV_TEST_HOOK_EPHEMERAL_KEY so CLOSE refuses it; then
#                       no key file left and the real pins and allowed_signers unchanged); (l) red: (g) through a
#                       harness copy without the pin check: DRAFT PASS
#   c79_ton_tvm_refusals (a) a binding that answers every step from the oracle and never sends to the
#                       emulator: ERROR (every implementation step must run on the reference), not PASS;
#                       (b) a binding raising in make_op: ERROR naming the phase, the input kept as
#                       artifacts/binding-error-* (both with the patched binding's own coupling pins)
#   c80_ton_tvm_known_answers  ten TON-TVM programs whose results the TON-TVM specification fixes (arithmetic, a
#                       257-bit overflow, floor division and modulo, the empty cell's hash, Ed25519 valid and
#                       with one bit flipped, THROW 42, DEPTH), assembled by the pinned fift and run as a
#                       get-method: the reference and the second reading (tycho-vm) each give every answer
#   c81_ton_tvm_vendored_tamper a vendored copy of fv_ton_tvm.py passes untampered; tampered (a rejected
#                       external reported as accepted), the run FAILs before any build
#   c82_ton_tvm_second_reading  on every wallet (v1 r3, v2 r2, v3 r2, highload v3, v4 r2, v5 r1), the externals of 300
#                       steps drawn by its own binding from a fixed seed (malformed bodies, other keys, signatures over
#                       another cell, every send mode it makes): tycho-vm and the reference agree on acceptance, exit
#                       code, new data, the action list and the integer get-methods
#   c83_ton_tvm_wallet_v2r2, c84_ton_tvm_wallet_v1r3  the wallet v2 r2 and v1 r3 code blocks of the release's
#                       own scripts (@release/...#code, assembled to their published hashes fe9530d3… and
#                       587cc789…) against their models: DRAFT PASS; and two wrong wallets each, built from
#                       patched copies and pinned to their own hashes, FAIL as mismatches: (a) the seqno not
#                       incremented, (b) the signature verdict ignored
#   c85_ton_tvm_highload_v3  highload wallet v3 compiled by the release's func from the read-only source
#                       cache (@cache/..., code hash 11acad79… as published) against its model: DRAFT PASS;
#                       and three wrong wallets, made by patching the compiled assembly in this run's
#                       directory (no source is copied) and pinned to their own hashes, FAIL as mismatches:
#                       (a) a query already in `queries` accepted again, (b) the timeout check dropped,
#                       (c) no commit before the message check (a refusal 37 then drops the recorded query)
#   c110_ton_tvm_action_phase  wallet v3 r2's action phase (sends performed in order, forward fees from the pinned
#                       config's msg_forward_prices, +1, +2, +128; a send that does not fit fails the phase with 37
#                       and the new c4 is discarded): (a) c76's classification has no error and exercises the
#                       action-phase classes (37, a skipped +2 send, +128 then a later send, both sides of the fit
#                       boundary, a value at its forward fee, +1 on a send that fits); a model that (b) keeps the new
#                       c4 when the phase fails, (c) fails on a +2 send that does not fit: each FAIL mismatch; (d) the
#                       clean runs of v2 r2, v1 r3 and v4 r2 (same model; v4 r2's committed seqno is discarded too)
#                       have no classification error and exercise result 37; (e) the
#                       clean runs of v3 r2, v2 r2 and v4 r2 exercise the fit boundary after an earlier +64 send (wallet
#                       v1 r3 accepts one send); (f) on all four, the binding's
#                       generator makes no send whose fit differs between the model's balance and the most the
#                       emulator can have (ton_band_check.py, 3000 operations, and three fixed lists), and the
#                       largest compute-phase gas fee seen (300 operations and the binding's most expensive
#                       external) stays below GAS64 / 2
#   c111_ton_tvm_classes_seen  every clean control above also requires a complete classification (classes_ok,
#                       lib_classes.sh); the red for that check: each wallet's classes.py made to raise, a short run:
#                       the verdict stays PASS and classes_ok refuses it, classes.error naming the error
#   c86_ton_tvm_wallet_v4r2  wallet v4 r2 compiled, unchanged, by the pinned FunC 0.2.0 build (the version its
#                       source pins) from the source cache (code hash feb5ff68… as published) against its model,
#                       externals and plugin internals: DRAFT PASS; three wrong wallets patched as in c85: (a) the
#                       seqno check dropped, (b) no commit, (c) a funds request never refused: FAIL mismatch
#   c148_ton_tvm_func_pin  a FunC 0.2.0 binary other than the pinned build: ERROR before any build
#   c87_ton_tvm_wallet_v5r1  wallet v5 r1 (W5) compiled by the release's func from the source cache (code hash
#                       20834b7b… as published) against its model: signed externals and internals, extension
#                       actions: DRAFT PASS; three wrong wallets patched as in c85: (a) the seqno check dropped,
#                       (b) no commit, (c) an external send without the ignore-errors bit allowed: FAIL mismatch
#
# Prints one "ID RESULT DETAIL" line per control; SKIP when the TON-TVM is not installed (WRONG when
# ton-tvm is in FV_REQUIRE_LANGS). Exit 0 iff none is WRONG.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$ROOT/scripts/lib.sh"
OUT="$1"; mkdir -p "$OUT"
EX="$ROOT/examples/wallet-v3r2-ton-tvm"
TH="${FV_TON_TVM_HOME:-$FV_ROOT/ton}/${FV_TON_TVM_RELEASE:-v2026.10}"
PY="${FV_TON_PY:-$FV_ROOT/ton/venv/bin/python}"
ALL="c76_ton_tvm_clean c77_ton_tvm_drift c78_ton_tvm_pins c79_ton_tvm_refusals c80_ton_tvm_known_answers c81_ton_tvm_vendored_tamper c82_ton_tvm_second_reading c83_ton_tvm_wallet_v2r2 c84_ton_tvm_wallet_v1r3 c85_ton_tvm_highload_v3 c86_ton_tvm_wallet_v4r2 c148_ton_tvm_func_pin c87_ton_tvm_wallet_v5r1 c110_ton_tvm_action_phase c111_ton_tvm_classes_seen"
fails=0

if ! { [ -f "$TH/emulator/libemulator.so" ] && [ -x "$PY" ]; }; then
  for c in $ALL; do
    if [[ " ${FV_REQUIRE_LANGS:-} " == *" ton-tvm "* ]]; then echo "$c WRONG required language ton-tvm but no TON-TVM at $TH"; fails=1
    else echo "$c SKIP ton-tvm not installed ($TH; docs/TON-TVM-REFERENCE.md)"; fi
  done
  exit $fails
fi

fresh() { rm -rf "${1:?}"; mkdir -p "$1"; }
. "$ROOT/tests/harness_fv_controls/lib_classes.sh"   # classes_ok: every clean run's classification ran to the end
LOCK="$OUT/wallet-v3r2.draft.sha256"
"$ROOT/scripts/spec_lock.sh" lock "$EX/lean" "$LOCK" > /dev/null 2>&1 || echo "setup: draft manifest not written" >&2
own_lock() { # own_lock RUNDIR FUZZDIR: RUNDIR/lean (a copy of a spec) gets FUZZDIR's own coupling pins and is
  # draft-locked to RUNDIR/l.sha256 (printed): a patched wallet then reaches the comparison, not the pin check.
  mkdir -p "$1/pins-ex"; ln -sfn "$2" "$1/pins-ex/fuzz"
  "$ROOT/scripts/coupling_pins.sh" "$1/pins-ex" > "$1/lean/spec/coupling.pins" 2> "$1/pins.err" \
    || echo "setup: coupling_pins.sh failed for $1: $(tail -1 "$1/pins.err")" >&2
  "$ROOT/scripts/spec_lock.sh" lock "$1/lean" "$1/l.sha256" > /dev/null 2>&1; echo "$1/l.sha256"
}
ton() { # ton ID FUZZDIR IMPLDIR ARGS...: a draft run of the example's spec against FUZZDIR. With OWN_PINS=1, the
  # spec copy carries FUZZDIR's own coupling pins (scripts/coupling_pins.sh) and is draft-locked here: a patched wallet
  # (its own fv.toml or binding.py) then reaches the comparison instead of the coupling-pin check. Without it, the
  # example's committed pins and LOCK.
  local id="$1" fz="$2" im="$3" lk="$LOCK"; shift 3
  fresh "$OUT/$id"
  cp -r "$EX/lean" "$OUT/$id/lean"; rm -rf "${OUT:?}/${id:?}/lean/.lake"; cp -r "$fz/corpus" "$OUT/$id/corpus"
  [ "${OWN_PINS:-}" != 1 ] || lk=$(own_lock "$OUT/$id" "$fz")
  "$ROOT/fuzz/run_fuzz.sh" --draft --lang ton-tvm --lean-project "$OUT/$id/lean" --lock "$lk" --cmake-dir "$fz" \
    --target diff_wallet --impl-dir "$im" --corpus "$OUT/$id/corpus" --no-merge --out "$OUT/$id/run" "$@" \
    > "$OUT/$id/run_fuzz.out" 2>&1
}
variant_fuzz() { # variant_fuzz DIR SOURCE [HASH]: a copy of the example's fuzz dir naming SOURCE in the implementation
  # dir; with HASH, expect_code_hash is that hash; without, it stays the example's (wallet v3 r2) pin
  fresh "$1"; cp -r "$EX/fuzz/." "$1/"
  sed -i "s|^source = .*|source = \"$2\"|" "$1/fv.toml"
  [ -z "${3:-}" ] || sed -i "s|^expect_code_hash = .*|expect_code_hash = \"$3\"|" "$1/fv.toml"
}
code_hash() { # code_hash FIF: the code cell hash the pinned fift assembles FIF to
  local d; d=$(mktemp -d "$OUT/hash.XXXX")
  printf '"%s" include 2 boc+>B "%s" B>file\n' "$1" "$d/c.boc" > "$d/b.fif"
  bwrap --dev-bind / / --unshare-net -- "$TH/bin/fift" -I "$TH/lib" -s "$d/b.fif" > /dev/null 2>&1
  "$PY" -B -I -c 'import sys; from pytoniq_core import Cell; print(Cell.one_from_boc(open(sys.argv[1], "rb").read()).hash.hex())' "$d/c.boc" 2>/dev/null
}
patch_src() { # patch_src DIR NAME PYTHON-REPLACEMENTS: a patched copy of the release's wallet v3 source
  fresh "$1"; cp "$TH/smartcont/wallet-v3-code.fif" "$1/$2"; chmod u+w "$1/$2"
  python3 -I - "$1/$2" "$3" <<'PY'
import sys
p, spec = sys.argv[1], sys.argv[2]
s = open(p).read()
for pair in spec.split("|||"):
    old, new = pair.split(">>>")
    assert s.count(old) == 1, f"patch anchor not found once: {old!r}"
    s = s.replace(old, new)
open(p, "w").write(s)
PY
}

# --- c76: clean ---
ton c76_ton_tvm_clean "$EX/fuzz" "$EX/contract" --runs 20000 --time 3600   # time only as a hang guard (shared cores)
rc=$?; j="$OUT/c76_ton_tvm_clean/run/fuzz.json"
if [ $rc -eq 0 ] && jq -e --arg e "$FV_TON_TVM_EMULATOR_SHA256" --arg t "$FV_TON_TVM_TREE_SHA256" '
     (.verdict | test("PASS")) and .ton_tvm.emulator_sha256 == $e and .ton_tvm.install_tree_sha256 == $t
     and .ton_tvm.code_hash == "84dafa449f98a6987789ba232358072bc0f76dc4524002a5d0918b9a75d2d599"
     and .ton_tvm.config_profile.config_cell_hash == "08dfbc4a60c5d31a5a462fbade7074b0cc26a740c60c4382d3e00b07e6b4d251"
     and (.ton_tvm.network | startswith("none")) and .ton_tvm.processes.with_transactions >= 1' "$j" > /dev/null && classes_ok "$j"; then
  echo "c76_ton_tvm_clean OK $(jq -r '"\(.verdict) runs=\(.runs) code=\(.ton_tvm.code_hash[0:12]) config=\(.ton_tvm.config_profile.config_cell_hash[0:12]) emulator=\(.ton_tvm.emulator_sha256[0:12]) starts=\(.ton_tvm.processes.emulator_starts) \(.stats)"' "$j")"
else
  echo "c76_ton_tvm_clean WRONG exit=$rc $(jq -c '{verdict, detail, ton_tvm: (.ton_tvm | {code_hash, network, processes})}' "$j" 2>/dev/null | cut -c1-400) $(classes_why "$j")"; fails=1
fi

# --- c77: drift (patched copies; no code pin, so they are built and compared) ---
bad=""; hashes=""
for v in "a:ENDS SWAP INC>>>ENDS SWAP" \
         "b:"$'\n'"   ACCEPT"$'\n'">>>"$'\n'"|||   s0 s4 XCHG HASHSU>>>   ACCEPT s0 s4 XCHG HASHSU" \
         "c:     SENDRAWMSG>>>     DROP 3 INT SENDRAWMSG" \
         "d:1 INT AND c4 PUSHCTR>>>1 INT AND 1 INT XOR c4 PUSHCTR" \
         "e:   ENDS SWAP INC>>>   SWAP INC" \
         "f:s3 s2 XCPU EQUAL 33 THROWIFNOT>>>s3 s2 XCPU 2DROP" \
         "g:NOW s1 s3 XCHG LEQ 35 THROWIF>>>NOW s1 s3 XCHG 2DROP" \
         "h:NOW s1 s3 XCHG LEQ 35 THROWIF>>>NOW s1 s3 XCHG LESS 35 THROWIF" \
         "i:s4 s4 XCPU EQUAL 34 THROWIFNOT>>>s4 s4 XCPU 2DROP" \
         "j:     SENDRAWMSG>>>     3 INT AND SENDRAWMSG" \
         "k:SETCP0 DUP IFNOTRET>>>SETCP0" \
         "l:256 STU ENDC c4 POP>>>256 STU STONE ENDC c4 POP"; do
  k=${v%%:*}; spec=${v#*:}
  patch_src "$OUT/c77$k-impl" wallet-drift.fif "$spec" || { bad+="($k) patch failed; "; continue; }
  own=$(code_hash "$OUT/c77$k-impl/wallet-drift.fif")   # the drifted wallet is pinned to its OWN hash: it builds and
  variant_fuzz "$OUT/c77$k-fuzz" wallet-drift.fif "$own"  # runs, so only the model-vs-emulator comparison can fail it
  OWN_PINS=1 ton "c77${k}_drift" "$OUT/c77$k-fuzz" "$OUT/c77$k-impl" --runs 60000 --time 3600  # time: a hang guard (~30 exec/s)
  rc=$?; j="$OUT/c77${k}_drift/run/fuzz.json"
  if [ $rc -eq 1 ] && [[ "$own" =~ ^[0-9a-f]{64}$ ]] && [ "$own" != 84dafa449f98a6987789ba232358072bc0f76dc4524002a5d0918b9a75d2d599 ] \
     && jq -e --arg h "$own" '(.detail | contains("oracle/implementation mismatch")) and .ton_tvm.code_hash == $h and .ton_tvm.expect_code_hash == $h' "$j" > /dev/null; then
    hashes+="$k=${own:0:12} "
  else bad+="($k) exit=$rc own=${own:0:12} [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)] record=$(jq -r '.ton_tvm.code_hash // "none" | .[0:12]' "$j" 2>/dev/null); "; fi
done
# (m) the defence the coupling pins add: drift (a) run against the EXAMPLE's pins (its own fv.toml differs from the
# pinned one) is BLOCKED at the pin check, before any build.
ton c77m_example_pins "$OUT/c77a-fuzz" "$OUT/c77a-impl" --runs 100; rc=$?; j="$OUT/c77m_example_pins/run/fuzz.json"
{ [ $rc -eq 2 ] && jq -e '.detail | contains("spec/coupling.pins: fv.toml pinned")' "$j" > /dev/null \
  && [ ! -e "$OUT/c77m_example_pins/run/build" ]; } \
  || bad+="(m) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)] build=$([ -e "$OUT/c77m_example_pins/run/build" ] && echo yes || echo no); "
if [ -z "$bad" ]; then
  echo "c77_ton_tvm_drift OK (a) no increment, (b) accept before the signature check, (c) send mode forced, (d) the two get-methods swapped, (e) bits after the last message ignored, (f) the seqno check dropped (replays accepted), (g) the expiry check dropped, (h) expiry at now accepted (LEQ to LESS), (i) the subwallet check dropped, (j) send modes masked to 0..3, (k) internal messages no longer ignored, (l) one bit after the stored data: each pinned to its own code hash ($hashes), built and run, FAIL mismatch (each with its own coupling pins); (m) drift (a) against the example's pins: BLOCKED before any build; $(for k in a b c d e f g h i j k l; do grep -A4 -m1 'diff-oracle: MISMATCH' "$OUT/c77${k}_drift/run/campaign.log" "$OUT/c77${k}_drift/run/replay.log" 2>/dev/null | grep -m1 -E 'oracle ' | sed 's/^[^:]*-//' | tr -s ' ' | cut -c1-90; done | tr '\n' ';')"
else
  echo "c77_ton_tvm_drift WRONG $bad"; fails=1
fi

# --- c78: pins ---
r=""
patch_src "$OUT/c78a-impl" wallet-drift.fif "ENDS SWAP INC>>>ENDS SWAP"; variant_fuzz "$OUT/c78a-fuzz" wallet-drift.fif  # keeps the v3 r2 pin
ton c78a_code_pin "$OUT/c78a-fuzz" "$OUT/c78a-impl" --runs 100; rc=$?; j="$OUT/c78a_code_pin/run/fuzz.json"
{ [ $rc -eq 2 ] && jq -e '.detail | contains("differs from expect_code_hash")' "$j" > /dev/null && [ ! -e "$OUT/c78a_code_pin/run/build" ]; } \
  || r+="(a) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)] build=$([ -e "$OUT/c78a_code_pin/run/build" ] && echo yes || echo no); "
hcopy() { fresh "$1"; bash "$ROOT/tests/harness_fv_controls/lib_copy.sh" "$1" --exclude=./tests/harness_fv_controls/logs || { echo "run_ton_controls WRONG no copy of the harness in $1"; exit 1; }; }
hrun() { # hrun HARNESS ID ENV... : the example through another harness copy's run_fuzz.sh
  local h="$1" id="$2"; shift 2
  fresh "$OUT/$id"; cp -r "$EX/lean" "$OUT/$id/lean"; rm -rf "${OUT:?}/${id:?}/lean/.lake"; cp -r "$EX/fuzz/corpus" "$OUT/$id/corpus"
  env "$@" "$h/fuzz/run_fuzz.sh" --draft --lang ton-tvm --lean-project "$OUT/$id/lean" --lock "$LOCK" --cmake-dir "$EX/fuzz" \
    --target diff_wallet --impl-dir "$EX/contract" --corpus "$OUT/$id/corpus" --no-merge --out "$OUT/$id/run" --runs 100 > "$OUT/$id/out" 2>&1
}
Z=$(printf '0%.0s' {1..64})
H="$OUT/c78b-harness"; hcopy "$H"; printf 'x' >> "$H/fuzz/ton-tvm/profiles/mainnet-key107303851.boc"; hrun "$H" c78b_profile
H="$OUT/c78c-harness"; hcopy "$H"; sed -i "s/^FV_TON_TVM_EMULATOR_SHA256=.*/FV_TON_TVM_EMULATOR_SHA256=\"$Z\"/" "$H/config/pins.env"; hrun "$H" c78c_emulator_pin
H="$OUT/c78d-harness"; hcopy "$H"; sed -i "s/^FV_TON_TVM_TREE_SHA256=.*/FV_TON_TVM_TREE_SHA256=\"$Z\"/" "$H/config/pins.env"; hrun "$H" c78d_tree_pin
# (e) a canary library in the caller's LD_PRELOAD: each process that loads it appends its pid, parent, program and
# arguments to a marker file.
canary() { # canary OUT.so MARKER_FILE
  : > "$2"
  clang -shared -fPIC -O1 -DMARK="\"$2\"" -x c -o "$1" - <<'C'
#include <fcntl.h>
#include <stdio.h>
#include <unistd.h>
__attribute__((constructor)) static void canary(void) {
  char cmd[4096], exe[512] = {0}, line[4800]; ssize_t k = 0, e; int f = open("/proc/self/cmdline", O_RDONLY), n;
  if (f >= 0) { k = read(f, cmd, sizeof cmd - 1); close(f); }
  if (k < 0) k = 0;
  cmd[k] = 0; for (ssize_t i = 0; i < k; i++) if (cmd[i] == 0 || cmd[i] == '\n') cmd[i] = ' ';
  e = readlink("/proc/self/exe", exe, sizeof exe - 1); if (e > 0) exe[e] = 0;
  n = snprintf(line, sizeof line, "%d %d %s %s\n", getpid(), getppid(), exe, cmd);
  f = open(MARK, O_WRONLY | O_APPEND); if (f >= 0) { (void)!write(f, line, n); close(f); } else (void)!write(2, "CANARY-NOWRITE\n", 15);
}
C
}
canary "$OUT/c78e.so" "$OUT/c78e.markers" 2> "$OUT/c78e.cc"; hrun "$ROOT" c78e_ld_preload LD_PRELOAD="$OUT/c78e.so"
H="$OUT/c78e-harness"; hcopy "$H"; echo LD_PRELOAD >> "$H/fuzz/env-allowlist"   # red: the re-exec keeps the variable
canary "$OUT/c78e-red.so" "$OUT/c78e-red.markers" 2>> "$OUT/c78e.cc"; hrun "$H" c78e_red LD_PRELOAD="$OUT/c78e-red.so"
for c in "b:is not the recorded one" "c:is not the pinned build" "d:is not the pinned one"; do
  k=${c%%:*}; want=${c#*:}; j=$(ls "$OUT"/c78${k}_*/run/fuzz.json 2>/dev/null | head -1); rc=$(jq -r .exit "$j" 2>/dev/null)
  { [ "$rc" = 3 ] && jq -e --arg w "$want" '.detail | contains($w)' "$j" > /dev/null; } || r+="($k) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)]; "
done
# (e) since v0.3.4 the caller's environment never reaches the run (fuzz/env-allowlist): an LD_PRELOAD the caller
# sets changes nothing, the run is the normal draft PASS, with the pinned emulator observed in every process. Only the
# caller's side of run_fuzz.sh's clean re-exec loads the library, each once: the first bash, its "env -0", and the
# "env -i" that performs the re-exec. Red: with LD_PRELOAD kept by the allowlist, the clean child loads it, and the
# run is refused (ERROR) before anything is built.
je="$OUT/c78e_ld_preload/run/fuzz.json"; rce=$(jq -r .exit "$je" 2>/dev/null)
{ [ "$rce" = 0 ] && jq -e '.verdict == "DRAFT PASS" and (.ton_tvm.processes.emulator_starts // 0) >= 1' "$je" > /dev/null \
  && ! grep -q 'CANARY-NOWRITE' "$OUT/c78e_ld_preload/out"; } \
  || r+="(e) exit=$rce [$(jq -r .detail "$je" 2>/dev/null | cut -c1-90)]; "
kinds=$(awk 'NR == 1 { p = $1 }
  $1 == p && $3 ~ /\/bash$/ && !/ --fv-clean-child / { print "bash"; next }
  $2 == p && $4 == "/usr/bin/env" && $5 == "-0" && NF == 5 { print "env-0"; next }
  $1 == p && $4 == "/usr/bin/env" && $5 == "-i" { print "env-i"; next }
  { print "OTHER:" $3 }' "$OUT/c78e.markers" | sort | tr '\n' ' ')
[ "$kinds" = "bash env-0 env-i " ] || r+="(e) the caller's library was loaded by [$(cut -c1-200 <<< "$kinds")], want [bash env-0 env-i] ($(head -1 "$OUT/c78e.cc" | cut -c1-80)); "
jr="$OUT/c78e_red/run/fuzz.json"
{ [ "$(jq -r .exit "$jr" 2>/dev/null)" = 3 ] && jq -e '.detail | contains("LD_PRELOAD is set")' "$jr" > /dev/null && [ ! -e "$OUT/c78e_red/run/build" ] \
  && awk '$3 ~ /\/bash$/ && / --fv-clean-child / { n++ } END { exit !n }' "$OUT/c78e-red.markers"; } \
  || r+="(e) red: exit=$(jq -r .exit "$jr" 2>/dev/null) [$(jq -r .detail "$jr" 2>/dev/null | cut -c1-90)], markers $(wc -l < "$OUT/c78e-red.markers"); "
# (f)-(l) the signed coupling pins (spec/coupling.pins in the locked project). pins_for DIR: the pins of the example
# as this harness would use it; pin_run ID PINS [HARNESS]: a draft run whose manifest includes PINS.
pins_for() {
  local fz="$EX/fuzz" h; h() { sha256sum < "$1" | cut -d' ' -f1; }
  printf 'binding.py %s\nclasses.py %s\nfv.toml %s\n' "$(h "$fz/binding.py")" "$(h "$fz/classes.py")" "$(h "$fz/fv.toml")"
  printf 'code_hash %s\nsource %s\nfunc release\n' "$(sed -n 's/^expect_code_hash = "\([0-9a-f]*\)".*/\1/p' "$fz/fv.toml")" \
    "$(sed -n 's/^source = "\([^"]*\)".*/\1/p' "$fz/fv.toml")"
  printf 'emulator_sha256 %s\ninstall_tree_sha256 %s\n' "$FV_TON_TVM_EMULATOR_SHA256" "$FV_TON_TVM_TREE_SHA256"
  printf 'profile_boc_sha256 %s\nvenv_requirements_lock_sha256 %s\n' "$(h "$ROOT/fuzz/ton-tvm/profiles/mainnet-key107303851.boc")" \
    "$(h "${FV_TON_TVM_HOME:-$FV_ROOT/ton}/requirements.lock")"
}
pin_run() { # pin_run ID PINS_FILE [HARNESS]
  local id="$1" pf="$2" h="${3:-$ROOT}"
  fresh "$OUT/$id"; cp -r "$EX/lean" "$OUT/$id/lean"; rm -rf "${OUT:?}/${id:?}/lean/.lake"; cp -r "$EX/fuzz/corpus" "$OUT/$id/corpus"
  cp "$pf" "$OUT/$id/lean/spec/coupling.pins"
  "$ROOT/scripts/spec_lock.sh" lock "$OUT/$id/lean" "$OUT/$id/l.sha256" > /dev/null 2>&1
  "$h/fuzz/run_fuzz.sh" --draft --lang ton-tvm --lean-project "$OUT/$id/lean" --lock "$OUT/$id/l.sha256" --cmake-dir "$EX/fuzz" \
    --target diff_wallet --impl-dir "$EX/contract" --corpus "$OUT/$id/corpus" --no-merge --out "$OUT/$id/run" --runs 100 > "$OUT/$id/out" 2>&1
}
P78="$OUT/c78-pins"; fresh "$P78"; pins_for > "$P78/good"
sed 's/^binding.py .*/binding.py '"$Z"'/' "$P78/good" > "$P78/g"; sed 's/^code_hash .*/code_hash '"$Z"'/' "$P78/good" > "$P78/h"
grep -v '^fv.toml ' "$P78/good" > "$P78/i"; { cat "$P78/good"; echo "extra_key 1"; } > "$P78/j"
sed 's/^venv_requirements_lock_sha256 .*/venv_requirements_lock_sha256/' "$P78/good" > "$P78/m"   # (m) a key with no value
pin_run c78f_pins_good "$P78/good"
for k in g h i j m; do pin_run "c78${k}_pins" "$P78/$k"; done
jf="$OUT/c78f_pins_good/run/fuzz.json"
jq -e '.verdict == "DRAFT PASS" and (.ton_tvm.coupling_pins.checked | length) >= 9' "$jf" > /dev/null 2>&1 \
  || r+="(f) exit=$(jq -r .exit "$jf" 2>/dev/null) [$(jq -r .detail "$jf" 2>/dev/null | cut -c1-90)]; "
# (n), (o): the item a pin names is missing (here the venv lock: a TON-TVM home, hard-linked from the real one, without
# requirements.lock). (n) its pin empty: refused as "has no value" (before v0.4.0's fix an empty pin equalled the empty
# measurement and the run went on); (o) its pin set: "could not be measured" (before: a mismatch against an empty value).
TH78="$OUT/c78-tonhome"; fresh "$TH78"; tsrc="${FV_TON_TVM_HOME:-$FV_ROOT/ton}"
for d in "${FV_TON_TVM_RELEASE:-v2026.10}" func-0.2.0; do [ -e "$tsrc/$d" ] && cp -al "$tsrc/$d" "$TH78/$d"; done
FV_TON_TVM_HOME="$TH78" pin_run c78n_pins "$P78/m"; FV_TON_TVM_HOME="$TH78" pin_run c78o_pins "$P78/good"
for c in "g:binding.py pinned" "h:code_hash pinned" "i:fv.toml not pinned" "j:unknown key extra_key" "m:venv_requirements_lock_sha256 has no value" \
         "n:venv_requirements_lock_sha256 has no value" "o:venv_requirements_lock_sha256 could not be measured"; do
  k=${c%%:*}; want=${c#*:}; j="$OUT/c78${k}_pins/run/fuzz.json"
  { [ "$(jq -r .exit "$j" 2>/dev/null)" = 2 ] && jq -e --arg w "$want" '.detail | contains($w)' "$j" > /dev/null && [ ! -e "$OUT/c78${k}_pins/run/build" ]; } \
    || r+="($k) exit=$(jq -r .exit "$j" 2>/dev/null) [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)]; "
done
# (k) a signed (countable) TON-TVM lock without coupling pins: BLOCKED. On the c5d pattern, and only so:
#   - the key is ephemeral, made inside this control's own fresh directory (mktemp), written nowhere else, and shredded
#     right after signing, and by an EXIT trap if anything fails before that;
#   - it is trusted only through this control's temporary pins file (FV_SIGNER_PINS) and the allowed_signers next to the
#     temporary lock, never through config/signer_pins.txt, the locks/ files or the lock store;
#   - the run carries the test hook FV_TEST_HOOK_EPHEMERAL_KEY, recorded in fuzz.json, so CLOSE refuses it.
# Afterwards: no key file is left, and the real pins and allowed_signers are byte for byte unchanged.
real_pins() { cat "$ROOT/config/signer_pins.txt" "$ROOT"/locks/*.allowed_signers 2>/dev/null | sha256sum | cut -d' ' -f1; }
pins0=$(real_pins)
K78=$(mktemp -d "$OUT/c78k.XXXX"); KEYD=$(mktemp -d "$K78/key.XXXX"); chmod 700 "$KEYD"
c78k_shred() { [ -n "${KEYD:-}" ] && [ -d "$KEYD" ] && { find "$KEYD" -type f -exec shred -u {} + 2>/dev/null; rm -rf -- "$KEYD"; }; }
trap c78k_shred EXIT
cp -r "$EX/lean" "$K78/lean"; rm -rf "$K78/lean/.lake"; cp -r "$EX/fuzz/corpus" "$K78/corpus"
rm -f "$K78/lean/spec/coupling.pins"   # the case: a signed TON-TVM spec WITHOUT coupling pins (the example carries them)
ssh-keygen -q -t ed25519 -N "" -C "c78k ephemeral control key" -f "$KEYD/key" > /dev/null
"$ROOT/scripts/spec_lock.sh" lock "$K78/lean" "$K78/wallet-k.sha256" > /dev/null 2>&1
ssh-keygen -q -Y sign -f "$KEYD/key" -n fv-spec-lock "$K78/wallet-k.sha256" > /dev/null 2>&1
printf 'c78k namespaces="fv-spec-lock" %s\n' "$(cut -d' ' -f1,2 "$KEYD/key.pub")" > "$K78/wallet-k.allowed_signers"
printf 'wallet-k %s c78k ephemeral control key\n' "$(ssh-keygen -lf "$KEYD/key.pub" | awk '{print $2}')" > "$K78/pins.txt"
c78k_shred; trap - EXIT
FV_TEST_HOOK_EPHEMERAL_KEY=c78k FV_SIGNER_PINS="$K78/pins.txt" "$ROOT/fuzz/run_fuzz.sh" --lang ton-tvm --lean-project "$K78/lean" \
  --lock "$K78/wallet-k.sha256" --cmake-dir "$EX/fuzz" --target diff_wallet --impl-dir "$EX/contract" --corpus "$K78/corpus" \
  --no-merge --out "$K78/run" --runs 100 > "$K78/out" 2>&1
jk="$K78/run/fuzz.json"
{ [ "$(jq -r .exit "$jk" 2>/dev/null)" = 2 ] && jq -e '(.detail | contains("must carry spec/coupling.pins"))
    and (.test_hooks | index("FV_TEST_HOOK_EPHEMERAL_KEY"))' "$jk" > /dev/null; } \
  || r+="(k) exit=$(jq -r .exit "$jk" 2>/dev/null) [$(jq -r .detail "$jk" 2>/dev/null | cut -c1-90)] hooks=$(jq -c .test_hooks "$jk" 2>/dev/null); "
grep -q 'spec/coupling.pins' "$K78/wallet-k.sha256" && r+="(k) the signed manifest still lists spec/coupling.pins; "
left=$(find "$K78" \( -name 'key' -o -name 'key.pub' -o -name 'key.*' \) -print 2>/dev/null)
[ -z "$left" ] || r+="(k) key material left: $(echo $left | cut -c1-120); "
[ "$(real_pins)" = "$pins0" ] || r+="(k) the real pins or allowed_signers changed; "
# (l) red: the same wrong binding pin through a harness copy whose pin check is removed must PASS, so (g) is the
# check's own refusal.
H="$OUT/c78l-harness"; hcopy "$H"
sed -i 's@^  \[ "\$(jq -r .state <<< "\$BSIG_JSON")" != mismatch \] \\$@  : "c78 (l) red: the pin check removed" \\@' "$H/fuzz/run_fuzz.sh"
if grep -q 'c78 (l) red: the pin check removed' "$H/fuzz/run_fuzz.sh"; then
  pin_run c78l_red "$P78/g" "$H"; jl="$OUT/c78l_red/run/fuzz.json"
  jq -e '.verdict == "DRAFT PASS"' "$jl" > /dev/null 2>&1 || r+="(l) red did not pass without the check: exit=$(jq -r .exit "$jl" 2>/dev/null); "
else r+="(l) the red patch did not apply; "; fi
if [ -z "$r" ]; then
  echo "c78_ton_tvm_pins OK (a) another code hash: BLOCKED before any build; (b) profile bytes, (c) emulator pin, (d) tree pin: each ERROR; (e) the caller's LD_PRELOAD never reaches the run (DRAFT PASS, the pinned emulator observed; a canary library is loaded only by the three processes before the clean re-exec; red: kept by the allowlist, the clean child loads it and the run is ERROR); coupling pins: (f) all pinned, DRAFT PASS; (g) the binding, (h) the code hash, (i) a missing key, (j) an unknown key, (m) a key with no value, the venv lock missing with (n) an empty pin and (o) a set pin: each BLOCKED before the build; (k) a signed lock without pins (ephemeral key, shredded, hook recorded; no key left, real pins unchanged): BLOCKED; (l) red: without the check, (g) passes"
else
  echo "c78_ton_tvm_pins WRONG $r"; fails=1
fi

# --- c79: refusals ---
r=""
F79="$OUT/c79a-fuzz"; fresh "$F79"; cp -r "$EX/fuzz/." "$F79/"
python3 -I - "$F79/binding.py" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
old = "def impl_step(impl, s, op):\n"
assert s.count(old) == 1
s = s.replace(old, "def impl_step(impl, s, op):  # c79 (a): answers from the oracle, never sends\n    return _ORACLE_ANSWER[0]\n\n\ndef _unused_impl_step(impl, s, op):\n")
s = s.replace("def oracle_step(lib, s, op):\n", "_ORACLE_ANSWER = [None]\n\n\ndef oracle_step(lib, s, op):\n    _ORACLE_ANSWER[0] = _oracle_step(lib, s, op)\n    return _ORACLE_ANSWER[0]\n\n\ndef _oracle_step(lib, s, op):\n")
open(p, "w").write(s)
PY
OWN_PINS=1 ton c79a_no_send "$F79" "$EX/contract" --runs 2000; rc=$?; j="$OUT/c79a_no_send/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("sent no transaction to the TON-TVM")' "$j" > /dev/null; } || r+="(a) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)]; "
F79b="$OUT/c79b-fuzz"; fresh "$F79b"; cp -r "$EX/fuzz/." "$F79b/"
python3 -I - "$F79b/binding.py" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
i = s.index('def make_op(inp, s):\n')
j = s.index('"""', s.index('"""', i) + 3) + 4     # the end of make_op's docstring line (it may span lines)
s = s[:j] + "    if inp.byte() == 7:\n        raise KeyError('c79 (b)')\n" + s[j:]
open(p, "w").write(s)
PY
OWN_PINS=1 ton c79b_raise "$F79b" "$EX/contract" --runs 20000; rc=$?; j="$OUT/c79b_raise/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("make_op") and contains("KeyError")' "$j" > /dev/null \
  && grep -q '^binding-error-' <<< "$(ls "$OUT/c79b_raise/run/artifacts/" 2>/dev/null)"; } \
  || r+="(b) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-100)] artifacts=[$(ls "$OUT/c79b_raise/run/artifacts/" 2>/dev/null | head -2 | tr '\n' ' ')]; "
if [ -z "$r" ]; then
  echo "c79_ton_tvm_refusals OK (a) a binding that never sends: ERROR ($(jq -r '.detail | .[0:90]' "$OUT/c79a_no_send/run/fuzz.json")); (b) a raise in make_op: ERROR naming the phase, input kept"
else
  echo "c79_ton_tvm_refusals WRONG $r"; fails=1
fi

# --- the second reading: fv-tycho-driver, built offline from the committed Cargo.lock ---
TYB="$OUT/tycho-target"
# cargo's writable files here, the pinned Rust tree read-only (scripts/lib.sh): without the binds there is no build
# (a build without them would write into the pinned tree), and c80 and c82 read WRONG on the missing driver
if cargo_home_binds "${FV_RUST_HOME:-$FV_ROOT/rust}" "$OUT/tycho-cargo-home"; then
  ( cd "$ROOT/fuzz/ton-tvm/tycho-driver" && bwrap --dev-bind / / --unshare-net "${CARGO_BINDS[@]}" -- env RUSTUP_HOME="${FV_RUST_HOME:-$FV_ROOT/rust}/rustup" CARGO_HOME="${FV_RUST_HOME:-$FV_ROOT/rust}/cargo" \
      PATH="${FV_RUST_HOME:-$FV_ROOT/rust}/cargo/bin:$PATH" CARGO_NET_OFFLINE=true \
      cargo build --release --locked --offline --target-dir "$TYB" ) > "$OUT/tycho-build.log" 2>&1
else echo "setup: the cargo binds are unavailable (scripts/lib.sh cargo_home_binds): fv-tycho-driver not built" | tee "$OUT/tycho-build.log" >&2; fi
TY="$TYB/release/fv-tycho-driver"
[ -x "$TY" ] || echo "setup: fv-tycho-driver did not build (see $OUT/tycho-build.log)" >&2
# The driver as pinned (config/pins.env): its sources before the build, its binary after (when a pin is set).
# A driver that is not the pinned one makes c80 and c82 WRONG, and its digest is in their summary lines.
TY_SRC=$( cd "$ROOT/fuzz/ton-tvm/tycho-driver" && sha256sum Cargo.lock Cargo.toml src/main.rs | cut -d' ' -f1 | tr '\n' ' ' | sed 's/ $//')
TY_BIN=$(sha256sum < "$TY" 2>/dev/null | cut -d' ' -f1)
TY_PIN=""
[ "$TY_SRC" = "${FV_TON_TVM_TYCHO_SRC_SHA256:-}" ] || TY_PIN+="sources $TY_SRC != pinned ${FV_TON_TVM_TYCHO_SRC_SHA256:-none}; "
[ -z "${FV_TON_TVM_TYCHO_BIN_SHA256:-}" ] || [ "$TY_BIN" = "$FV_TON_TVM_TYCHO_BIN_SHA256" ] \
  || TY_PIN+="binary ${TY_BIN:-none} != pinned $FV_TON_TVM_TYCHO_BIN_SHA256; "
TY_NOTE="driver bin ${TY_BIN:0:16}$( [ -n "${FV_TON_TVM_TYCHO_BIN_SHA256:-}" ] && echo ' (pinned)' || echo ' (recorded, no binary pin)')"
tenv() { # the client's environment for a script run on the wallet v3 r2 code
  local d; d=$(mktemp -d "$OUT/env.XXXX")
  printf '"%s/smartcont/wallet-v3-code.fif" include 2 boc+>B "%s/code.boc" B>file\n' "$TH" "$d" > "$d/b.fif"
  bwrap --dev-bind / / --unshare-net -- "$TH/bin/fift" -I "$TH/lib" -s "$d/b.fif" > /dev/null 2>&1
  echo FV_TON_TVM_EMULATOR="$TH/emulator/libemulator.so" FV_TON_TVM_CONFIG="$ROOT/fuzz/ton-tvm/profiles/mainnet-key107303851.boc" \
    FV_TON_TVM_CONFIG_HASH=08dfbc4a60c5d31a5a462fbade7074b0cc26a740c60c4382d3e00b07e6b4d251 FV_TON_TVM_CODE="$d/code.boc" \
    FV_TON_TVM_CODE_HASH=84dafa449f98a6987789ba232358072bc0f76dc4524002a5d0918b9a75d2d599 FV_TON_TVM_NOW=1795444548 \
    FV_HARNESS_TON="$ROOT/fuzz/ton-tvm" FV_TON_TVM_TYCHO="${TY_CMD:-$TY}"
}

# --- c80: known answers on both executors ---
K="$OUT/c80"; fresh "$K"
env $(tenv) bwrap --dev-bind / / --unshare-net -- "$PY" -B -I "$ROOT/tests/harness_fv_controls/ton_known_answers.py" \
  "$TH/bin/fift" "$TH/lib" "$K" > "$OUT/c80.out" 2>&1; rc=$?
if [ -z "$TY_PIN" ] && [ $rc -eq 0 ] && grep -q '^KNOWN-ANSWERS ok=20 bad=0$' "$OUT/c80.out"; then
  echo "c80_ton_tvm_known_answers OK 10 probes x 2 executors: $(grep -c '^OK  reference' "$OUT/c80.out") reference, $(grep -c '^OK  second' "$OUT/c80.out") second reading (tycho-vm) give the specified answers; $TY_NOTE"
else
  echo "c80_ton_tvm_known_answers WRONG ${TY_PIN:+[$TY_PIN] }exit=$rc $(grep -E '^(BAD|KNOWN)' "$OUT/c80.out" | head -4 | tr '\n' ';' | cut -c1-400)"; fails=1
fi

# --- c81: a vendored copy of the client is pinned ---
V81="$OUT/c81-fuzz"; fresh "$V81"; cp -r "$EX/fuzz/." "$V81/"
rid=$(awk -v h="$(sha256sum < "$ROOT/fuzz/ton-tvm/fv_ton_tvm.py" | cut -d' ' -f1)" '!/^#/ && $2 == "fv_ton_tvm.py" && $3 == h { print $1; exit }' "$ROOT/fuzz/VENDORED.sha256")
{ echo "# Vendored from fv-harness ${rid:-UNPINNED} (fv_ton_tvm.py), unchanged below this header."; echo "#"; cat "$ROOT/fuzz/ton-tvm/fv_ton_tvm.py"; } > "$V81/fv_ton_tvm.py"
"$ROOT/fuzz/check_vendored.sh" "$V81" > "$OUT/c81_untampered.json" 2>/dev/null; rc0=$?
python3 -I - "$V81/fv_ton_tvm.py" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
old = '                return Outcome("rejected", r["vm_exit_code"])'
assert s.count(old) == 1
open(p, "w").write(s.replace(old, '                return Outcome("accepted", 0)  # tampered'))
PY
ton c81_vendored "$V81" "$EX/contract" --runs 100; rc=$?; j="$OUT/c81_vendored/run/fuzz.json"
if [ -n "$rid" ] && [ $rc0 -eq 0 ] && [ $rc -eq 1 ] && jq -e '.detail | contains("fv_ton_tvm.py")' "$j" > /dev/null && [ ! -e "$OUT/c81_vendored/run/build" ]; then
  echo "c81_ton_tvm_vendored_tamper OK untampered vendored client (pin $rid) passes; tampered: FAIL before build ($(jq -r '.detail | .[0:110]' "$j"))"
else
  echo "c81_ton_tvm_vendored_tamper WRONG pin=${rid:-none} untampered_rc=$rc0 tampered exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-110)]"; fails=1
fi

# c82 (the second reading on every wallet) runs at the end, after each wallet's clean run has built its code.

# --- c83, c84: wallets v2 r2 and v1 r3 ---
wallet_suite() { # wallet_suite ID VERSION RELEASE_FILE PIN "DESCRIPTION" SPEC...: drift (a), (b), ... from the SPECs
  local id="$1" v="$2" rf="$3" pin="$4" desc="$5" ex="$ROOT/examples/wallet-$2-ton-tvm" r="" k spec own n=0 ABC=abcdefghij
  shift 5
  fresh "$OUT/$id-lock"; "$ROOT/scripts/spec_lock.sh" lock "$ex/lean" "$OUT/$id-lock/l.sha256" > /dev/null 2>&1
  tonw() { # tonw RUNID FUZZDIR IMPLDIR ARGS...: with OWN_PINS=1, FUZZDIR's own coupling pins (own_lock)
    local rid="$1" fz="$2" im="$3" lk="$OUT/$id-lock/l.sha256"; shift 3; fresh "$OUT/$rid"
    cp -r "$ex/lean" "$OUT/$rid/lean"; rm -rf "${OUT:?}/${rid:?}/lean/.lake"; cp -r "$fz/corpus" "$OUT/$rid/corpus"
    [ "${OWN_PINS:-}" != 1 ] || lk=$(own_lock "$OUT/$rid" "$fz")
    "$ROOT/fuzz/run_fuzz.sh" --draft --lang ton-tvm --lean-project "$OUT/$rid/lean" --lock "$lk" --cmake-dir "$fz" \
      --target diff_wallet --impl-dir "$im" --corpus "$OUT/$rid/corpus" --no-merge --out "$OUT/$rid/run" "$@" > "$OUT/$rid/run_fuzz.out" 2>&1
  }
  tonw "${id}_clean" "$ex/fuzz" "$ex/contract" --runs 20000 --time 3600; local rc=$?
  jq -e --arg h "$pin" '(.verdict | test("PASS")) and .ton_tvm.code_hash == $h and .ton_tvm.processes.with_transactions >= 1' \
    "$OUT/${id}_clean/run/fuzz.json" > /dev/null && [ $rc -eq 0 ] && classes_ok "$OUT/${id}_clean/run/fuzz.json" \
    || r+="clean exit=$rc [$(jq -r .detail "$OUT/${id}_clean/run/fuzz.json" 2>/dev/null | cut -c1-90)] $(classes_why "$OUT/${id}_clean/run/fuzz.json"); "
  for spec in "$@"; do
    k=${ABC:$n:1}; n=$((n + 1))
    fresh "$OUT/$id$k-impl"
    { echo '"Asm.fif" include'; awk '/^<\{ SETCP0/ { f = 1 } f { sub(/\}>c .*/, "}>c"); print } f && /^\}>c/ { exit }' "$TH/smartcont/$rf"; } > "$OUT/$id$k-impl/wallet-drift.fif"
    python3 -I - "$OUT/$id$k-impl/wallet-drift.fif" "$spec" <<'PY'
import sys
p, spec = sys.argv[1], sys.argv[2]; s = open(p).read()
old, new = spec.split(">>>"); assert s.count(old) == 1, old
open(p, "w").write(s.replace(old, new))
PY
    own=$(code_hash "$OUT/$id$k-impl/wallet-drift.fif")
    fresh "$OUT/$id$k-fuzz"; cp -r "$ex/fuzz/." "$OUT/$id$k-fuzz/"
    sed -i "s|^source = .*|source = \"wallet-drift.fif\"|; s|^expect_code_hash = .*|expect_code_hash = \"$own\"|" "$OUT/$id$k-fuzz/fv.toml"
    OWN_PINS=1 tonw "$id${k}_drift" "$OUT/$id$k-fuzz" "$OUT/$id$k-impl" --runs 60000 --time 3600; rc=$?
    { [ $rc -eq 1 ] && [ "$own" != "$pin" ] && jq -e --arg h "$own" '(.detail | contains("oracle/implementation mismatch")) and .ton_tvm.code_hash == $h' \
        "$OUT/$id${k}_drift/run/fuzz.json" > /dev/null; } || r+="($k) exit=$rc own=${own:0:12} [$(jq -r .detail "$OUT/$id${k}_drift/run/fuzz.json" 2>/dev/null | cut -c1-90)]; "
  done
  # pins: drift (a) against the example's own coupling pins (its fv.toml differs from the pinned one): BLOCKED at
  # the pin check, before any build
  if [ -d "$OUT/${id}a-fuzz" ]; then
    tonw "${id}_example_pins" "$OUT/${id}a-fuzz" "$OUT/${id}a-impl" --runs 100; rc=$?
    { [ $rc -eq 2 ] && jq -e '.detail | contains("spec/coupling.pins: fv.toml pinned")' "$OUT/${id}_example_pins/run/fuzz.json" > /dev/null \
        && [ ! -e "$OUT/${id}_example_pins/run/build" ]; } \
      || r+="(pins) exit=$rc [$(jq -r .detail "$OUT/${id}_example_pins/run/fuzz.json" 2>/dev/null | cut -c1-90)] build=$([ -e "$OUT/${id}_example_pins/run/build" ] && echo yes || echo no); "
  else r+="(pins) no drift (a) to run; "; fi
  if [ -z "$r" ]; then
    echo "$id OK clean: $(jq -r '"\(.verdict) code=\(.ton_tvm.code_hash[0:12])"' "$OUT/${id}_clean/run/fuzz.json"); $desc, each pinned to its own hash and its own coupling pins: FAIL mismatch; (pins) drift (a) against the example's pins: BLOCKED before any build"
  else
    echo "$id WRONG $r"; fails=1
  fi
}
wallet_suite c83_ton_tvm_wallet_v2r2 v2r2 new-wallet-v2.fif fe9530d3243853083ef2ef0b4c2908c0abf6fa1c31ea243aacaa5bf8c7d753f1 \
  "(a) no seqno increment, (b) the signature verdict ignored, (c) the seqno check dropped (replays accepted), (d) the expiry check dropped, (e) expiry at now accepted (LEQ to LESS), (f) send modes masked to 0..3, (g) internal messages no longer ignored, (h) one bit after the stored data" \
  "ENDS INC>>>ENDS" "CHKSIGNU 34 THROWIFNOT>>>CHKSIGNU DROP" "EQUAL 33 THROWIFNOT>>>2DROP" \
  "SWAP NOW LEQ 35 THROWIF>>>SWAP NOW 2DROP" "SWAP NOW LEQ 35 THROWIF>>>SWAP NOW LESS 35 THROWIF" "SENDRAWMSG>>>3 INT AND SENDRAWMSG" \
  "SETCP0 DUP IFNOTRET>>>SETCP0" "256 STU ENDC c4 POP>>>256 STU STONE ENDC c4 POP"
wallet_suite c84_ton_tvm_wallet_v1r3 v1r3 new-wallet.fif 587cc789eff1c84f46ec3797e45fc809a14ff5ae24f1e0c7a6a99cc9dc9061ff \
  "(a) no seqno increment, (b) the signature verdict ignored, (c) the seqno check dropped (replays accepted), (d) the send mode masked to 0..3, (e) internal messages no longer ignored, (f) one bit after the stored data" \
  "INC NEWC 32 STU>>>NEWC 32 STU" "   34 THROWIFNOT>>>   DROP" "EQUAL 33 THROWIFNOT>>>2DROP" "SENDRAWMSG>>>3 INT AND SENDRAWMSG" \
  "SETCP0 DUP IFNOTRET>>>SETCP0" "256 STU ENDC c4 POPCTR>>>256 STU STONE ENDC c4 POPCTR"

# --- c85, c86, c87: highload wallet v3, wallet v4 r2 and wallet v5 r1 (FunC, from the source cache) ---
# A drift that the campaign needs minutes to find (3 to 20 of the 60 that the time guard allows) starts with an input that
# shows it, catching/ID+LETTER, a reproducer of an earlier run of this suite. The replay of the corpus must then fail on it: an
# input that shows nothing any more is WRONG, and no reason to search instead.
CATCH="$ROOT/tests/harness_fv_controls/catching"
func_suite() { # func_suite ID EXAMPLE PIN NOTE_PREFIX "DESCRIPTION" SPEC...; a SPEC is OPCODE#N>>>REPLACEMENT: the Nth line
  # of the compiled assembly (this run's own func output) whose instruction (before any comment) is OPCODE
  # becomes REPLACEMENT. No source is copied: the variants are patched assembly in this run's directory.
  local id="$1" ex="$ROOT/examples/$2" pin="$3" note="$4" desc="$5" r="" k spec own want n=0 asm ABC=abcdefgh
  shift 5
  fresh "$OUT/$id-lock"; "$ROOT/scripts/spec_lock.sh" lock "$ex/lean" "$OUT/$id-lock/l.sha256" > /dev/null 2>&1
  tonf() { # tonf RUNID FUZZDIR IMPLDIR ARGS...: with OWN_PINS=1, FUZZDIR's own coupling pins (own_lock)
    local rid="$1" fz="$2" im="$3" lk="$OUT/$id-lock/l.sha256"; shift 3; fresh "$OUT/$rid"
    cp -r "$ex/lean" "$OUT/$rid/lean"; rm -rf "${OUT:?}/${rid:?}/lean/.lake"; cp -r "$fz/corpus" "$OUT/$rid/corpus"
    [ "${OWN_PINS:-}" != 1 ] || lk=$(own_lock "$OUT/$rid" "$fz")
    "$ROOT/fuzz/run_fuzz.sh" --draft --lang ton-tvm --lean-project "$OUT/$rid/lean" --lock "$lk" --cmake-dir "$fz" \
      --target diff_wallet --impl-dir "$im" --corpus "$OUT/$rid/corpus" --no-merge --out "$OUT/$rid/run" "$@" > "$OUT/$rid/run_fuzz.out" 2>&1
  }
  tonf "${id}_clean" "$ex/fuzz" "$ex/contract" --runs 20000 --time 7200; local rc=$?   # about 10 exec/s: time only as a hang guard
  jq -e --arg h "$pin" --arg nt "$note" '(.verdict | test("PASS")) and .ton_tvm.code_hash == $h and .ton_tvm.processes.with_transactions >= 1
      and (.ton_tvm.source_note | startswith($nt))' "$OUT/${id}_clean/run/fuzz.json" > /dev/null && [ $rc -eq 0 ] \
    && classes_ok "$OUT/${id}_clean/run/fuzz.json" \
    || r+="clean exit=$rc [$(jq -r .detail "$OUT/${id}_clean/run/fuzz.json" 2>/dev/null | cut -c1-90)] $(classes_why "$OUT/${id}_clean/run/fuzz.json"); "
  [ ! -e "$OUT/${id}_clean/run/ton-tvm/src" ] || r+="the source copy was kept in the run; "
  asm="$OUT/${id}_clean/run/ton-tvm/func-out.fif"
  for spec in "$@"; do
    k=${ABC:$n:1}; n=$((n + 1))
    fresh "$OUT/$id$k-impl"
    python3 -I - "$asm" "$OUT/$id$k-impl/wallet-drift.fif" "$spec" <<'PY' || { r+="($k) patch failed; "; continue; }
import sys
src, dst, spec = sys.argv[1:4]
lhs, new = spec.split(">>>"); op, nth = lhs.rsplit("#", 1)
lines = open(src).read().split("\n"); hits = [i for i, l in enumerate(lines) if l.split("//")[0].strip() == op]
assert len(hits) >= int(nth), f"{op}: {len(hits)} lines"
i = hits[int(nth) - 1]; lines[i] = lines[i][:len(lines[i]) - len(lines[i].lstrip())] + new
open(dst, "w").write("\n".join(lines))
PY
    own=$(code_hash "$OUT/$id$k-impl/wallet-drift.fif")
    fresh "$OUT/$id$k-fuzz"; cp -r "$ex/fuzz/." "$OUT/$id$k-fuzz/"
    sed -i "s|^source = .*|source = \"wallet-drift.fif\"|; s|^expect_code_hash = .*|expect_code_hash = \"$own\"|; /^func = /d" "$OUT/$id$k-fuzz/fv.toml"  # assembly: no FunC version
    want="oracle/implementation mismatch"; [ ! -f "$CATCH/$id$k" ] || { cp "$CATCH/$id$k" "$OUT/$id$k-fuzz/corpus/catching"; want="regression replay failed on the persisted corpus: $want"; }
    OWN_PINS=1 tonf "$id${k}_drift" "$OUT/$id$k-fuzz" "$OUT/$id$k-impl" --runs 60000 --time 3600; rc=$?
    { [ $rc -eq 1 ] && [ -n "$own" ] && [ "$own" != "$pin" ] && jq -e --arg h "$own" --arg w "$want" '(.detail | contains($w)) and .ton_tvm.code_hash == $h' \
        "$OUT/$id${k}_drift/run/fuzz.json" > /dev/null; } || r+="($k) exit=$rc own=${own:0:12} [$(jq -r .detail "$OUT/$id${k}_drift/run/fuzz.json" 2>/dev/null | cut -c1-90)]; "
  done
  # pins: drift (a) against the example's own coupling pins (its fv.toml differs from the pinned one): BLOCKED at
  # the pin check, before any build
  if [ -d "$OUT/${id}a-fuzz" ]; then
    tonf "${id}_example_pins" "$OUT/${id}a-fuzz" "$OUT/${id}a-impl" --runs 100; rc=$?
    { [ $rc -eq 2 ] && jq -e '.detail | contains("spec/coupling.pins: fv.toml pinned")' "$OUT/${id}_example_pins/run/fuzz.json" > /dev/null \
        && [ ! -e "$OUT/${id}_example_pins/run/build" ]; } \
      || r+="(pins) exit=$rc [$(jq -r .detail "$OUT/${id}_example_pins/run/fuzz.json" 2>/dev/null | cut -c1-90)] build=$([ -e "$OUT/${id}_example_pins/run/build" ] && echo yes || echo no); "
  else r+="(pins) no drift (a) to run; "; fi
  if [ -z "$r" ]; then
    echo "$id OK clean: $(jq -r '"\(.verdict) code=\(.ton_tvm.code_hash[0:12]) source=\(.ton_tvm.source_note[0:60])"' "$OUT/${id}_clean/run/fuzz.json"), source copy not kept; $desc, each pinned to its own hash and its own coupling pins: FAIL mismatch; (pins) drift (a) against the example's pins: BLOCKED before any build"
  else
    echo "$id WRONG $r"; fails=1
  fi
}
func_suite c85_ton_tvm_highload_v3 highload-v3-ton-tvm 11acad7955844090f283bf238bc1449871f783e7cc0979408d3f4859483e8525 \
  "highload-wallet-contract-v3@3d2843747b14" "(a) a stored query accepted again, (b) the timeout check dropped, (c) no commit, (d) the signature check dropped, (e) the subwallet check dropped, (f) the created_at lower bound dropped" \
  "36 THROWIF#2>>>DROP" "38 THROWIFNOT#1>>>DROP" "COMMIT#1>>>NOP" "33 THROWIFNOT#1>>>DROP" "34 THROWIFNOT#1>>>DROP" "35 THROWIFNOT#1>>>DROP"
func_suite c86_ton_tvm_wallet_v4r2 wallet-v4r2-ton-tvm feb5ff6820e2ff0d9483e7e0d62c817d846789fb4ae580c878866d959dabd5c0 \
  "wallet-contract@4111fd9e3313" "(a) the seqno check dropped, (b) no commit, (c) a funds request never refused, (d) the expiry check dropped, (e) the subwallet check dropped, (f) the signature check dropped" \
  "33 THROWIFNOT#1>>>DROP" "COMMIT#1>>>NOP" "80 THROWIFNOT#1>>>DROP" "36 THROWIF#1>>>DROP" "34 THROWIFNOT#1>>>DROP" "35 THROWIFNOT#1>>>DROP"
func_suite c87_ton_tvm_wallet_v5r1 wallet-v5r1-ton-tvm 20834b7b72b112147e1b2fb457b84e74d1a30f04f737d4f62a668e9552d2b72f \
  "wallet-contract-v5@88557ebc3304" "(a) the seqno check dropped, (b) no commit, (c) an external send without ignore-errors allowed, (d) the wallet id check dropped, (e) the expiry check dropped, (f) the signature-disabled lockout dropped" \
  "133 THROWIFNOT#1>>>DROP" "COMMIT#1>>>NOP" "137 THROWIF#1>>>DROP" "134 THROWIFNOT#1>>>DROP" "136 THROWIF#1>>>DROP" "132 THROWIF#1>>>DROP"

# c148 (before v0.4.1: a second c86 line): FunC 0.2.0 that is not the pinned build is refused before any build
H="$OUT/c86d-harness"; hcopy "$H"; sed -i "s/^FV_TON_TVM_FUNC_0_2_0_SHA256=.*/FV_TON_TVM_FUNC_0_2_0_SHA256=\"$Z\"/" "$H/config/pins.env"
fresh "$OUT/c86d"; cp -r "$ROOT/examples/wallet-v4r2-ton-tvm/lean" "$OUT/c86d/lean"; rm -rf "$OUT/c86d/lean/.lake"
cp -r "$ROOT/examples/wallet-v4r2-ton-tvm/fuzz/corpus" "$OUT/c86d/corpus"
"$H/fuzz/run_fuzz.sh" --draft --lang ton-tvm --lean-project "$OUT/c86d/lean" --lock "$OUT/c86_ton_tvm_wallet_v4r2-lock/l.sha256" \
  --cmake-dir "$ROOT/examples/wallet-v4r2-ton-tvm/fuzz" --target diff_wallet --impl-dir "$ROOT/examples/wallet-v4r2-ton-tvm/contract" \
  --corpus "$OUT/c86d/corpus" --no-merge --out "$OUT/c86d/run" --runs 100 > "$OUT/c86d/run_fuzz.out" 2>&1; rc=$?
if [ $rc -eq 3 ] && jq -e '.detail | contains("is not the pinned build")' "$OUT/c86d/run/fuzz.json" > /dev/null && [ ! -e "$OUT/c86d/run/build" ]; then
  echo "c148_ton_tvm_func_pin OK FunC 0.2.0 with another sha256 pinned: ERROR before any build ($(jq -r '.detail | .[0:80]' "$OUT/c86d/run/fuzz.json"))"
else
  echo "c148_ton_tvm_func_pin WRONG exit=$rc [$(jq -r .detail "$OUT/c86d/run/fuzz.json" 2>/dev/null | cut -c1-100)] build=$([ -e "$OUT/c86d/run/build" ] && echo yes || echo no)"; fails=1
fi

sr_env() { # sr_env CODE_BOC HASH: the client's environment for one wallet's code (c110 (f), c82)
  echo FV_TON_TVM_EMULATOR="$TH/emulator/libemulator.so" FV_TON_TVM_CONFIG="$ROOT/fuzz/ton-tvm/profiles/mainnet-key107303851.boc" \
    FV_TON_TVM_CONFIG_HASH=08dfbc4a60c5d31a5a462fbade7074b0cc26a740c60c4382d3e00b07e6b4d251 FV_TON_TVM_CODE="$1" \
    FV_TON_TVM_CODE_HASH="$2" FV_TON_TVM_NOW=1795444548 FV_HARNESS_TON="$ROOT/fuzz/ton-tvm" FV_PYTHON_DIR="$ROOT/fuzz/python" \
    FV_TON_TVM_TYCHO="${TY_CMD:-$TY}"
}

# --- c110: the action phase (an accepted external whose action phase fails stores nothing) ---
r=""; j="$OUT/c76_ton_tvm_clean/run/fuzz.json"
classes_ok "$j" || r+="(a) $(classes_why "$j"); "
for c in "action phase failed (37): accepted, c4 discarded" "a send that does not fit skipped (+2), the phase succeeds" \
         "+128 then a later send" "fit boundary: the last send leaves exactly 0 of the model's balance" \
         "fit boundary: the last send is GAS_MARGIN above what is left (fails)" \
         "a value equal to its forward fee, or one less (no +1)" "fees paid separately (+1) on a send that fits"; do
  jq -e --arg c "domain: $c" '[.classes.classes[]? | select(.class == $c and .steps > 0)] | length == 1' "$j" > /dev/null \
    || r+="(a) not exercised: $c; "
done
for w in c83_ton_tvm_wallet_v2r2 c84_ton_tvm_wallet_v1r3 c86_ton_tvm_wallet_v4r2; do  # (d) the same on v2 r2, v1 r3, v4 r2
  jw="$OUT/${w}_clean/run/fuzz.json"
  { classes_ok "$jw" && jq -e '[.classes.classes[]? | select((.class | startswith("domain: action phase failed (37): accepted, c4 discarded")) and .steps > 0)] | length == 1' "$jw" > /dev/null; } \
    || r+="(d) $w: $(classes_why "$jw"), or the action-phase failure not exercised; "
done
# (e) the fit boundary after an earlier +64 send is exercised on v3 r2, v2 r2 and v4 r2 (wallet v1 r3 accepts one send, so
# no send can follow another there), by two corpus seeds each: "fill" fits, "over" fails with 37; (f) the four wallets'
# generators never make a send inside the band (ton_band_check.py: what the guard moved or dropped, per wallet)
s110=""
for w in "wallet-v3r2-ton-tvm c76_ton_tvm_clean 84dafa449f98a6987789ba232358072bc0f76dc4524002a5d0918b9a75d2d599" \
         "wallet-v2r2-ton-tvm c83_ton_tvm_wallet_v2r2_clean fe9530d3243853083ef2ef0b4c2908c0abf6fa1c31ea243aacaa5bf8c7d753f1" \
         "wallet-v1r3-ton-tvm c84_ton_tvm_wallet_v1r3_clean 587cc789eff1c84f46ec3797e45fc809a14ff5ae24f1e0c7a6a99cc9dc9061ff" \
         "wallet-v4r2-ton-tvm c86_ton_tvm_wallet_v4r2_clean feb5ff6820e2ff0d9483e7e0d62c817d846789fb4ae580c878866d959dabd5c0"; do
  set -- $w; jw="$OUT/$2/run/fuzz.json"
  [ "$1" = wallet-v1r3-ton-tvm ] || jq -e '[.classes.classes[]? | select((.class | startswith("domain: fit boundary after at least one earlier +64 send")) and .steps > 0)] | length == 1' "$jw" > /dev/null \
    || r+="(e) $1: the fit boundary after a +64 send not exercised; "
  cb="$OUT/$2/run/ton-tvm/code.boc"
  if [ -f "$cb" ]; then
    env $(sr_env "$cb" "$3") bwrap --dev-bind / / --unshare-net -- "$PY" -B -I "$ROOT/tests/harness_fv_controls/ton_band_check.py" \
      "$ROOT/examples/$1/fuzz/binding.py" 3000 20261204 > "$OUT/c110f-$1.out" 2>&1 || r+="(f) $1: $(tail -1 "$OUT/c110f-$1.out" | cut -c1-300); "
    s110+="${1%%-ton-tvm} $(grep -m1 '^BAND-CHECK' "$OUT/c110f-$1.out" | grep -oE '(lists|moved|dropped|after64|large_in|large_out|gas_max|heavy|gas_margin)=[^ ]+' | tr '\n' , | sed 's/,$//'); "
  else r+="(f) $1: no code.boc from $2; "; fi
done
red_model() { # red_model ID PATCH: the example's model patched (its own draft lock) against the pinned wallet v3 r2
  local id="$1"; fresh "$OUT/$id"; cp -r "$EX/lean" "$OUT/$id/lean"; rm -rf "${OUT:?}/${id:?}/lean/.lake"
  python3 -I - "$OUT/$id/lean/spec/challenge/WalletV3Spec/Model.lean" "$2" <<'PY' || return 9
import sys
p, spec = sys.argv[1], sys.argv[2]; s = open(p).read()
old, new = spec.split(">>>"); assert s.count(old) == 1, old
open(p, "w").write(s.replace(old, new))
PY
  "$ROOT/scripts/spec_lock.sh" lock "$OUT/$id/lean" "$OUT/$id/l.sha256" > /dev/null 2>&1
  cp -r "$EX/fuzz/corpus" "$OUT/$id/corpus"
  "$ROOT/fuzz/run_fuzz.sh" --draft --lang ton-tvm --lean-project "$OUT/$id/lean" --lock "$OUT/$id/l.sha256" --cmake-dir "$EX/fuzz" \
    --target diff_wallet --impl-dir "$EX/contract" --corpus "$OUT/$id/corpus" --no-merge --out "$OUT/$id/run" \
    --runs 60000 --time 3600 > "$OUT/$id/run_fuzz.out" 2>&1   # time only as a hang guard
}
red_model c110b_no_discard "else ({ recvExternal s now m with state := s }, actionPhase avail sends))>>>else (recvExternal s now m, actionPhase avail sends))"; rc=$?
{ [ $rc -eq 1 ] && jq -e '.detail | contains("oracle/implementation mismatch")' "$OUT/c110b_no_discard/run/fuzz.json" > /dev/null; } \
  || r+="(b) exit=$rc [$(jq -r .detail "$OUT/c110b_no_discard/run/fuzz.json" 2>/dev/null | cut -c1-90)]; "
red_model c110c_no_ignore "| none => if x.mode % 4 / 2 = 1 then actionPhase avail xs else 37>>>| none => 37"; rc=$?
{ [ $rc -eq 1 ] && jq -e '.detail | contains("oracle/implementation mismatch")' "$OUT/c110c_no_ignore/run/fuzz.json" > /dev/null; } \
  || r+="(c) exit=$rc [$(jq -r .detail "$OUT/c110c_no_ignore/run/fuzz.json" 2>/dev/null | cut -c1-90)]; "
if [ -z "$r" ]; then
  echo "c110_ton_tvm_action_phase OK (e)(f) +64 band guard on v3r2 v2r2 v1r3 v4r2: $s110; (a) the clean run exercises the action phase's classes ($(jq -r '[.classes.classes[]? | select(.class | test("action phase failed|skipped \\(\\+2\\)|fit boundary|forward fee|\\+128 then|\\(\\+1\\)")) | "\(.class | sub("domain: "; "") | .[0:28])=\(.steps)"] | join(", ")' "$j")); a model that (b) keeps the new c4 when the action phase fails, (c) fails on a +2 send that does not fit: each FAIL mismatch; (d) v2 r2, v1 r3 and v4 r2 exercise the action-phase failure too ($(for k in b_no_discard c_no_ignore; do grep -A4 -m1 'diff-oracle: MISMATCH' "$OUT/c110${k}/run/campaign.log" "$OUT/c110${k}/run/replay.log" 2>/dev/null | grep -m1 -E 'oracle ' | sed 's/^[^:]*-//' | tr -s ' ' | cut -c1-90; done | tr '\n' ';'))"
else
  echo "c110_ton_tvm_action_phase WRONG $r"; fails=1
fi

# --- c82: the second reading agrees with the reference, on all six wallets, through each binding's generator ---
# (malformed heads and tails, other keys, signatures over another cell, every send mode the binding makes)
r82=""; s82=""
for w in "wallet-v3r2-ton-tvm c76_ton_tvm_clean 84dafa449f98a6987789ba232358072bc0f76dc4524002a5d0918b9a75d2d599" \
         "wallet-v2r2-ton-tvm c83_ton_tvm_wallet_v2r2_clean fe9530d3243853083ef2ef0b4c2908c0abf6fa1c31ea243aacaa5bf8c7d753f1" \
         "wallet-v1r3-ton-tvm c84_ton_tvm_wallet_v1r3_clean 587cc789eff1c84f46ec3797e45fc809a14ff5ae24f1e0c7a6a99cc9dc9061ff" \
         "highload-v3-ton-tvm c85_ton_tvm_highload_v3_clean 11acad7955844090f283bf238bc1449871f783e7cc0979408d3f4859483e8525" \
         "wallet-v4r2-ton-tvm c86_ton_tvm_wallet_v4r2_clean feb5ff6820e2ff0d9483e7e0d62c817d846789fb4ae580c878866d959dabd5c0" \
         "wallet-v5r1-ton-tvm c87_ton_tvm_wallet_v5r1_clean 20834b7b72b112147e1b2fb457b84e74d1a30f04f737d4f62a668e9552d2b72f"; do
  set -- $w; cb="$OUT/$2/run/ton-tvm/code.boc"
  [ -f "$cb" ] || { r82+="($1) no code.boc from $2; "; continue; }
  env $(sr_env "$cb" "$3") ${FV_SR_RED_CODE:+FV_SR_RED_CODE=$FV_SR_RED_CODE} bwrap --dev-bind / / --unshare-net -- "$PY" -B -I \
    "$ROOT/tests/harness_fv_controls/ton_second_reading_all.py" "$ROOT/examples/$1/fuzz/binding.py" 300 20261125 > "$OUT/c82-$1.out" 2>&1; rc=$?
  l=$(grep -m1 '^SECOND-READING' "$OUT/c82-$1.out")
  if [ $rc -eq 0 ] && [[ "$l" =~ agree=([0-9]+)\ disagree=0\ externals=([0-9]+)$ ]] && [ "${BASH_REMATCH[1]}" = "${BASH_REMATCH[2]}" ]; then s82+="$1 ${BASH_REMATCH[1]}/${BASH_REMATCH[2]}; "
  else r82+="($1) exit=$rc [$l] $(grep -m1 '^DISAGREE' "$OUT/c82-$1.out" | cut -c1-200) $(tail -1 "$OUT/c82-$1.out" | cut -c1-120); "; fi
done
if [ -z "$r82" ] && [ -z "$TY_PIN" ]; then
  echo "c82_ton_tvm_second_reading OK tycho-vm and the reference agree on acceptance, exit, data, actions and the integer get-methods, every external of 300 generated steps per wallet: $s82; $TY_NOTE"
else
  echo "c82_ton_tvm_second_reading WRONG ${TY_PIN:+[$TY_PIN] }$r82"; fails=1
fi

# --- c111: a classes.py that raises is seen by the clean check (the red for classes_ok, on all six wallets) ---
r=""; s111=""
for w in wallet-v3r2-ton-tvm wallet-v2r2-ton-tvm wallet-v1r3-ton-tvm highload-v3-ton-tvm wallet-v4r2-ton-tvm wallet-v5r1-ton-tvm; do
  ex="$ROOT/examples/$w"; id="c111-$w"; fresh "$OUT/$id"
  cp -r "$ex/fuzz" "$OUT/$id/fuzz"; cp -r "$ex/lean" "$OUT/$id/lean"; rm -rf "${OUT:?}/${id:?}/lean/.lake"
  printf '\n\ndef describe(k, before, op, after):  # c111: a labels file that raises on every step\n    raise ValueError("c111")\n' >> "$OUT/$id/fuzz/classes.py"
  lk111=$(own_lock "$OUT/$id" "$OUT/$id/fuzz")   # classes.py is pinned: the changed one needs its own coupling pins
  "$ROOT/fuzz/run_fuzz.sh" --draft --lang ton-tvm --lean-project "$OUT/$id/lean" --lock "$lk111" --cmake-dir "$OUT/$id/fuzz" \
    --target diff_wallet --impl-dir "$ex/contract" --corpus "$OUT/$id/fuzz/corpus" --no-merge --out "$OUT/$id/run" --runs 300 --time 3600 \
    > "$OUT/$id/run_fuzz.out" 2>&1; rc=$?
  jw="$OUT/$id/run/fuzz.json"
  if [ $rc -eq 0 ] && jq -e '.verdict | test("PASS")' "$jw" > /dev/null && ! classes_ok "$jw" && jq -e '.classes.error | contains("c111")' "$jw" > /dev/null; then
    s111+="$w; "
  else r+="($w) exit=$rc verdict=$(jq -r .verdict "$jw" 2>/dev/null) $(classes_why "$jw"); "; fi
done
if [ -z "$r" ]; then
  echo "c111_ton_tvm_classes_seen OK a classes.py that raises: the verdict stays PASS (labels never decide it) and classes_ok refuses the run, classes.error naming the error, on $s111"
else
  echo "c111_ton_tvm_classes_seen WRONG $r"; fails=1
fi

exit $fails
