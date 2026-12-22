#!/usr/bin/env bash
# c132_rehearsal.sh OUTDIR C1DIR — control c132: the pre-sign rehearsal is never a closure (tests/presign_rehearsal.sh,
# formal_task.py rehearsal_check, scripts/evidence_guard.py). C1DIR is run_controls.sh's c1_clean (project/, run/: a gate
# PASS on the conservation fixture). From it, a git copy of the project, copies of the C++ implementation and binding, and
# records as the gate and a campaign write them, with the rehearsal fields set per case (every CLOSE runs with the hook
# removed from its environment and set only where the case says):
#   (a) the hook ID in CLOSE's environment and in both records, a one-time signer the real harness does not know: exit 0,
#       state REHEARSED (never CLOSED); closure.json's first key "rehearsal" (id, not countable), closure.md's first line
#       "REHEARSAL — NOT COUNTABLE"; status says not closed; audit, set and run are refused from REHEARSED;
#   (b) the same records, CLOSE without the hook: refused (a rehearsal record outside its rehearsal);
#   (g) the hook in CLOSE's environment, the gate record without it; and another ID in the environment: each refused;
#   (f) the signer pinned in the real harness's signer_pins.txt; the signer allowed in one of its locks/*.allowed_signers;
#       FV_REHEARSAL_REAL_HARNESS unset; and naming this harness: each refused;
#   (e) scripts/evidence_guard.py refuses (a)'s task directory (closure.json, closure.md, state.json) and passes a
#       closure without the rehearsal key; it refuses a rehearsal's locks copied elsewhere (an allowed signer
#       rehearsal-ID@fv-harness, its signer pins, the signature beside them) and passes the fixture's real ones;
#   (c)/(d) the runner (tests/presign_rehearsal.sh, a one-line probe suite): a run aborted (TERM) right after the key is
#       made leaves no key file; a complete run reports the key shredded, no key file, the real trust files unchanged,
#       no task CLOSED; the real config/signer_pins.txt and locks/* have the same sha256 before and after both runs.
#       (d) also: the real toolchain trees unchanged (listed under the real root, not the rehearsal's copy).
#   (h) a write through a hard link: the runner's only linked tree is a scratch tree of this control under the real
#       FV_ROOT, and its suite (c132_probe_write.sh) appends to that tree's one file through the rehearsal's hard link:
#       the runner fails, and its WRONG names exactly that file (1 path differs). (i) the same file rewritten in place
#       with its mtime set back (only ctime differs): the runner hashes that tree again and fails, the content changed.
#       (j) a second hard link made and removed (ctime and link count only, as a suite step's cp -al of a toolchain): the
#       content is equal, the runner passes. (k) a tree the runner cannot hash completely (a file of mode 0200): it
#       aborts before the suite (before the key), naming the tree. Each scratch tree is removed after. (c) runs with
#       FV_REHEARSAL_KEEP_ROOT=1 (the key directory absent from the kept root), (c2) without it (the root gone). (l) the
#       only linked entry a symlink to a scratch tree that is not listed: ABORT naming it (never skipped unchecked).
#       (m) a chain x -> y -> an unlisted scratch tree, x and y listed: x passes the name check and is refused as
#       resolving to no listed entry that is not a symlink.
#       Not run inside a rehearsal (its own runner reports the same of itself): "(c)/(c2)/(d)/(h)-(m) skipped (nested)".
# No key is made by this control outside the runner: the fingerprints of (a)-(g) are strings and public keys.
# Prints one line "c132_rehearsal OK|WRONG ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$ROOT/scripts/lib.sh"
OUT="$1"; C1="$2"; mkdir -p "$OUT"; W=$(mktemp -d "$OUT/c132.XXXX"); r=""
LOCK="$ROOT/locks/conservation.sha256"; LD=$(sha256sum < "$LOCK" | cut -d' ' -f1)
ID_A="c132-rehearsal-a"; ID_B="c132-rehearsal-b"
FP_ONE="SHA256:c132OneTimeRehearsalKeyNotKnownToTheRealHarness0"
FP_PIN="SHA256:c132PinnedInTheRealHarnessSignerPins000000000000"
# The "real harness" of (f): its pins name FP_PIN; its allowed_signers hold this harness's conservation key.
RH="$W/real"; mkdir -p "$RH/config" "$RH/locks"
echo "conservation $FP_PIN c132 real pin" > "$RH/config/signer_pins.txt"
cp "$ROOT/locks/conservation.allowed_signers" "$RH/locks/"
FP_ALW=$(grep -v '^#' "$ROOT/locks/conservation.allowed_signers" | head -1 | awk '{for (i=1;i<NF;i++) if ($i ~ /^ssh-/) {print $i, $(i+1); exit}}' \
         | ssh-keygen -lf - | awk '{print $2}')
# The layout (as c119): a git copy of c1's project, the implementation and the binding, their source record.
P="$W/project"; cp -r "$C1/project" "$P"; rm -rf "$P/.lake"
(cd "$P" && git init -q && git add -A && git -c user.name=c132 -c user.email=c132@localhost commit -qm c132)
cp -r "$ROOT/fixtures/conservation_cpp/impl" "$W/impl"; mkdir -p "$W/fuzz"; cp -r "$ROOT/fixtures/conservation_cpp/fuzz/." "$W/fuzz/"
SRC=$(python3 -I "$ROOT/scripts/source_digests.py" --impl-dir "$W/impl" --binding-dir "$W/fuzz" --exclude "$W/fuzz/corpus")
records() { # records KEY GATE_ID COUPLE_ID SIGNER_FP: W/KEY/audit (c1's run, rehearsal fields set) and W/KEY/couple
  mkdir -p "$W/$1"; cp -r "$C1/run" "$W/$1/audit"
  jq --arg g "$2" --arg f "$4" '.rehearsal = (if $g == "" then null else $g end) | .spec_lock_signer.fingerprint = $f' \
    "$C1/run/verdict.json" > "$W/$1/audit/verdict.json"
  mkdir -p "$W/$1/couple"; jq -n --arg d "$LD" --argjson src "$SRC" --arg c "$3" --arg ps "$(sha256sum < "$P/spec/coupling.pins" 2> /dev/null | cut -d' ' -f1)" \
    '{lang: "cpp", verdict: "PASS", lock_digest: $d, source_digests: $src, corpus: ($src.binding_dir + "/corpus"), env: {overrides: []},
      classes: {inputs: 10, retention: {complete: true, runs: 200000, retained: []}}, rehearsal: (if $c == "" then null else $c end),
      binding_signature: (if $ps == "" then null else {file_sha256: $ps} end)}' \
    > "$W/$1/couple/fuzz.json"; }
HREC=$(python3 -I "$ROOT/scripts/formal_task.py" harness | jq -c '{before: ., after: .} | {audit: ., couple: .}')   # the harness record AUDIT and COUPLE leave (c173)
ub() { grep -qs "^binding $2 $3\$" "$1/spec/coupling.pins" || echo "--unsigned-binding=$4"; }   # ub PROJECT LANG TARGET REASON: needed until the lock signs this binding
close() { # close KEY [ENV...] -> rc; the task in W/KEY/task (FV_ROOT/tasks is left as found)
  local k="$1" t="c132$1-$$"; shift; mkdir -p "$FV_ROOT/tasks/$t"
  jq -n --arg t "$t" --arg a "$W/$k/audit" --arg c "$W/$k/couple" --arg p "$P" --arg l "$LOCK" --arg d "$LD" --arg cm "$W/fuzz" \
    --arg im "$W/impl" --argjson h "$HREC" '{harness: $h, task: $t, state: "CLOSE", project: $p, lock: $l, lock_digest: $d, lang: "cpp",
    cpp: {lang: "cpp", cmake_dir: $cm, impl_dir: $im, target: "diff_transfer"}, last_audit: $a, last_couple: $c, history: [],
    stubs: {}, rounds: 0}' > "$FV_ROOT/tasks/$t/state.json"
  env -u FV_TEST_HOOK_REHEARSAL_KEY -u FV_REHEARSAL_REAL_HARNESS "$@" python3 -I "$ROOT/scripts/formal_task.py" close "$t" $(ub "$P" cpp diff_transfer c132) \
    --reduced-coverage "c132: the rehearsal guards (c1's gate may predate a stage)" > "$W/$k/close.out" 2>&1; local rc=$?
  # (a) only: the commands from REHEARSED, before the task leaves FV_ROOT/tasks
  if [ "$k" = a ]; then
    for c in status "audit" "set --budget 1" run; do
      env -u FV_TEST_HOOK_REHEARSAL_KEY python3 -I "$ROOT/scripts/formal_task.py" $c "$t" > "$W/a/${c%% *}.out" 2>&1
      echo $? > "$W/a/${c%% *}.rc"
    done
  fi
  mkdir -p "$W/$k/task"; cp -r "$FV_ROOT/tasks/$t/." "$W/$k/task/"; rm -rf "${FV_ROOT:?}/tasks/${t:?}"; return $rc; }
refused() { # refused KEY RC PATTERN
  { [ "$2" -eq 3 ] && [ "$(jq -r .state "$W/$1/task/state.json")" = ERROR ] && grep -q -- "$3" "$W/$1/close.out"; } \
    || r+="($1) exit=$2 state=$(jq -r .state "$W/$1/task/state.json" 2>/dev/null) [$(tail -1 "$W/$1/close.out" | cut -c1-120)]; "; }
REAL=(FV_REHEARSAL_REAL_HARNESS="$RH")
# (a)
records a "$ID_A" "$ID_A" "$FP_ONE"; close a FV_TEST_HOOK_REHEARSAL_KEY="$ID_A" "${REAL[@]}"; ra=$?
CJ="$W/a/task/closure.json"; CM="$W/a/task/closure.md"
{ [ $ra -eq 0 ] && [ "$(jq -r .state "$W/a/task/state.json")" = REHEARSED ] \
  && [ "$(jq -r 'keys_unsorted[0]' "$CJ")" = rehearsal ] \
  && jq -e --arg i "$ID_A" --arg f "$FP_ONE" '.rehearsal == {hook: "FV_TEST_HOOK_REHEARSAL_KEY", id: $i, signer_fingerprint: $f, countable: false}' "$CJ" > /dev/null \
  && grep -q "^REHEARSAL — NOT COUNTABLE (FV_TEST_HOOK_REHEARSAL_KEY=$ID_A" <<< "$(head -1 "$CM")" \
  && ! grep -q '"to": "CLOSED"' "$W/a/task/state.json" \
  && sed -n '/^{/,/^}/p' "$W/a/status.out" | jq -e '.closed == false and (.not_closed | contains("rehearsal"))' > /dev/null \
  && [ "$(cat "$W/a/audit.rc")" = 3 ] && grep -q "not legal in state REHEARSED" "$W/a/audit.out" \
  && [ "$(cat "$W/a/set.rc")" = 3 ] && grep -q "the task is REHEARSED" "$W/a/set.out" \
  && [ "$(cat "$W/a/run.rc")" = 3 ]; } \
  || r+="(a) exit=$ra state=$(jq -r .state "$W/a/task/state.json" 2>/dev/null) first=$(jq -r 'keys_unsorted[0]' "$CJ" 2>/dev/null) md=[$(head -1 "$CM" 2>/dev/null | cut -c1-40)] status=[$(tr -d '\n ' < "$W/a/status.out" | cut -c1-80)] audit=$(cat "$W/a/audit.rc" 2>/dev/null) set=$(cat "$W/a/set.rc" 2>/dev/null) run=$(cat "$W/a/run.rc" 2>/dev/null) [$(tail -1 "$W/a/close.out" | cut -c1-100)]; "
# (b)
records b "$ID_A" "$ID_A" "$FP_ONE"; close b "${REAL[@]}"; refused b $? "a pre-sign rehearsal's record (gate '$ID_A', campaign '$ID_A') outside that rehearsal"
# (g)
records g1 "" "$ID_A" "$FP_ONE"; close g1 FV_TEST_HOOK_REHEARSAL_KEY="$ID_A" "${REAL[@]}"; refused g1 $? "the records were not made in this rehearsal ($ID_A): gate None"
records g2 "$ID_A" "$ID_A" "$FP_ONE"; close g2 FV_TEST_HOOK_REHEARSAL_KEY="$ID_B" "${REAL[@]}"; refused g2 $? "the records were not made in this rehearsal ($ID_B)"
# (f)
records f1 "$ID_A" "$ID_A" "$FP_PIN"; close f1 FV_TEST_HOOK_REHEARSAL_KEY="$ID_A" "${REAL[@]}"; refused f1 $? "the rehearsal signer $FP_PIN is a real key"
records f2 "$ID_A" "$ID_A" "$FP_ALW"; close f2 FV_TEST_HOOK_REHEARSAL_KEY="$ID_A" "${REAL[@]}"; refused f2 $? "the rehearsal signer $FP_ALW is a real key"
records f3 "$ID_A" "$ID_A" "$FP_ONE"; close f3 FV_TEST_HOOK_REHEARSAL_KEY="$ID_A"; refused f3 $? "FV_REHEARSAL_REAL_HARNESS must name the real harness"
records f4 "$ID_A" "$ID_A" "$FP_ONE"; close f4 FV_TEST_HOOK_REHEARSAL_KEY="$ID_A" FV_REHEARSAL_REAL_HARNESS="$ROOT"; refused f4 $? "FV_REHEARSAL_REAL_HARNESS must name the real harness"
# (e)
python3 -I -B "$ROOT/scripts/evidence_guard.py" "$W/a/task" > "$W/e1.out" 2>&1; re1=$?
mkdir -p "$W/e2"; jq 'del(.rehearsal)' "$CJ" > "$W/e2/closure.json"; tail -n +3 "$CM" > "$W/e2/closure.md"
python3 -I -B "$ROOT/scripts/evidence_guard.py" "$W/e2" > "$W/e2.out" 2>&1; re2=$?
# (e3) a rehearsal's locks copied elsewhere: an allowed signer rehearsal-ID@fv-harness, its pins file and a signature
# beside them, each refused; (e4) the real fixture's allowed_signers and signature pass.
mkdir -p "$W/e3" "$W/e4"
echo "rehearsal-$ID_A@fv-harness namespaces=\"fv-spec-lock\" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIc132" > "$W/e3/conservation.allowed_signers"
cp "$ROOT/locks/conservation.sha256.sig" "$W/e3/conservation.sha256.sig"
printf '# PRE-SIGN REHEARSAL %s: one-time key, not countable\nconservation SHA256:c132\n' "$ID_A" > "$W/e3/signer_pins.txt"
cp "$ROOT/locks/conservation.allowed_signers" "$ROOT/locks/conservation.sha256.sig" "$W/e4/"
python3 -I -B "$ROOT/scripts/evidence_guard.py" "$W/e3" > "$W/e3.out" 2>&1; re3=$?
python3 -I -B "$ROOT/scripts/evidence_guard.py" "$W/e4" > "$W/e4.out" 2>&1; re4=$?
# Inside a pre-sign rehearsal root (this suite run by tests/presign_rehearsal.sh) the guard refuses every file by its
# path as well: there the closure without the key must be refused for that reason only (no content finding).
e_note=""
case "/$W/" in
  */presign-rehearsal.*/*)
    e_note=" (inside a pre-sign rehearsal root: the closure without the key refused by its path only)"
    e2ok() { [ $re2 -eq 1 ] && [ "$(grep -c '^REFUSED ' "$W/e2.out")" = 2 ] \
      && [ -z "$(grep '^REFUSED ' "$W/e2.out" | grep -v ': inside a pre-sign rehearsal root$')" ]; } ;;
  *) e2ok() { [ $re2 -eq 0 ] && [ $re4 -eq 0 ]; } ;;
esac
{ [ $re3 -eq 1 ] && grep -q "conservation.allowed_signers: line 1: an allowed signer of a pre-sign rehearsal" "$W/e3.out" \
  && grep -q "signer_pins.txt: line 1: # PRE-SIGN REHEARSAL" "$W/e3.out" && grep -q "conservation.sha256.sig: a signature beside" "$W/e3.out"; } \
  || r+="(e3) guard on copied rehearsal locks exit=$re3 [$(tr '\n' ' ' < "$W/e3.out" | cut -c1-200)], on the fixture's exit=$re4; "
{ [ $re1 -eq 1 ] && grep -q "closure.json: JSON \"rehearsal\"" "$W/e1.out" && grep -q "closure.md: line 1: REHEARSAL — NOT COUNTABLE" "$W/e1.out" \
  && grep -q "state.json: state REHEARSED" "$W/e1.out" && e2ok; } \
  || r+="(e) guard on the rehearsal task exit=$re1 [$(tr '\n' ' ' < "$W/e1.out" | cut -c1-160)], on a closure without it exit=$re2 [$(tr '\n' ' ' < "$W/e2.out" | cut -c1-200)]$e_note; "
# (c)/(d): the runner itself
cd_note=""
if [ -n "${FV_TEST_HOOK_REHEARSAL_KEY:-}" ]; then cd_note="(c)/(c2)/(d)/(h)-(m) skipped (nested: this rehearsal's runner reports them)"
else
  sums() { (cd "$ROOT" && sha256sum config/signer_pins.txt locks/*) | LC_ALL=C sort -k2; }
  S0=$(sums); RDIR="$W/runner"; mkdir -p "$RDIR"
  # (c) aborted, the root kept (FV_REHEARSAL_KEEP_ROOT=1) so that the key directory's absence is seen in it; then
  # (c2) aborted without the keep flag: the root is gone. The kept root is removed here, under the scratch guard.
  abort_run() { # abort_run OUT [ENV...]: a run paused after the key is made, then TERM; sets pc_paused rc_abort R_abort
    env -u FV_TEST_HOOK_REHEARSAL_KEY FV_REHEARSAL_DIR="$RDIR" FV_TEST_HOOK_REHEARSAL_PAUSE=120 "${@:2}" \
      "$ROOT/tests/presign_rehearsal.sh" tests/harness_fv_controls/c132_probe.sh > "$1" 2>&1 & pc=$!
    for _ in $(seq 600); do grep -q "PRESIGN-REHEARSAL paused" "$1" 2>/dev/null && break; kill -0 $pc 2>/dev/null || break; sleep 0.5; done
    pc_paused=$(grep -c "PRESIGN-REHEARSAL paused" "$1"); kill -TERM $pc 2>/dev/null; wait $pc; rc_abort=$?
    R_abort=$(sed -n 's/^PRESIGN-REHEARSAL RUN .* root //p' "$1" | head -1); }
  abort_run "$W/c.out" FV_REHEARSAL_KEEP_ROOT=1; paused=$pc_paused; rcc=$rc_abort; Rc=$R_abort
  keys_c=$( [ -n "$Rc" ] && [ -d "$Rc/root" ] && find "$Rc/root" -maxdepth 1 -name 'key.*' | wc -l)
  croot=$([ -n "$Rc" ] && [ -d "$Rc/root" ] && echo kept || echo absent)
  # the kept root: removed only when it resolves to RDIR/presign-rehearsal.*/root (directories made writable first)
  if [ -n "$Rc" ] && [ -d "$Rc/root" ]; then cr=$(realpath -e -- "$Rc/root"); crd=$(realpath -e -- "$RDIR")
    if [ "$(dirname "$(dirname "$cr")")" = "$crd" ] && [[ "$(basename "$(dirname "$cr")")" == presign-rehearsal.* ]] && [ "$(basename "$cr")" = root ]; then
      find "$cr" -type d ! -perm -u+w -exec chmod u+w -- {} + 2>/dev/null; rm -rf -- "${cr:?}"
    else r+="(c) the kept root $Rc/root was not removed (it does not resolve to RDIR/presign-rehearsal.*/root); "; fi; fi
  abort_run "$W/c2.out"; rcc2=$rc_abort; Rc2=$R_abort
  { [ "$pc_paused" = 1 ] && [ $rcc2 -ne 0 ] && [ -n "$Rc2" ] && [ ! -e "$Rc2/root" ]; } \
    || r+="(c2) aborted without the keep flag: paused=$pc_paused exit=$rcc2 root=${Rc2:-none} $([ -n "$Rc2" ] && [ -e "$Rc2/root" ] && echo 'still present' || echo gone); "
  env -u FV_TEST_HOOK_REHEARSAL_KEY FV_REHEARSAL_DIR="$RDIR" "$ROOT/tests/presign_rehearsal.sh" tests/harness_fv_controls/c132_probe.sh \
    > "$W/d.out" 2>&1; rcd=$?
  Rd=$(sed -n 's/^PRESIGN-REHEARSAL RUN .* root //p' "$W/d.out" | head -1)
  keys_d=$( [ -n "$Rd" ] && find "$Rd/root" -maxdepth 1 -name 'key.*' | wc -l)
  S1=$(sums)
  { [ "$paused" = 1 ] && [ $rcc -ne 0 ] && [ -n "$Rc" ] && [ "$croot" = kept ] && [ "$keys_c" = 0 ] && ! grep -q "locks signed" "$W/c.out"; } \
    || r+="(c) aborted run, root kept: paused=$paused exit=$rcc root=${Rc:-none} ($croot) key dirs left=${keys_c:-?}; "
  { [ $rcd -eq 0 ] && [ "$keys_d" = 0 ] && grep -q "PRESIGN-REHEARSAL 9 locks signed; key shredded; no key file remains" "$W/d.out" \
    && grep -q "^c132-probe OK" "$Rd/c132_probe.log" && grep -q "PRESIGN-REHEARSAL tasks: 0 REHEARSED, 0 CLOSED" "$W/d.out" \
    && grep -q "PRESIGN-REHEARSAL real config/signer_pins.txt and locks/\*: unchanged" "$W/d.out" \
    && grep -q "PRESIGN-REHEARSAL real toolchain trees: unchanged" "$W/d.out" && grep -q "PRESIGN-REHEARSAL root removed: $Rd/root" "$W/d.out" && [ ! -e "$Rd/root" ] \
    && grep -q "PRESIGN-REHEARSAL no key file remains under $Rd" "$W/d.out" && grep -q "PRESIGN-REHEARSAL DONE .* fails=0" "$W/d.out"; } \
    || r+="(d) complete run exit=$rcd key dirs left=${keys_d:-?} [$(grep -E 'ABORT|WRONG|DONE' "$W/d.out" | tr '\n' ' ' | cut -c1-200)]; "
  [ "$S0" = "$S1" ] || r+="(d) the real trust files changed: $(diff <(echo "$S0") <(echo "$S1") | head -3 | tr '\n' ' '); "
  # (h), (i), (j): a scratch tree of this control under the real FV_ROOT is the runner's only hard-linked tree, and the
  # suite (c132_probe_write.sh) writes through it: (h) appends to its file; (i) rewrites a byte in place and sets the
  # mtime back (ctime only, content different); (j) makes and removes a second hard link (ctime and link count only,
  # content equal). (h) and (i): the runner fails, naming that file and the tree; (j): it passes, the tree's content
  # unchanged. Each scratch tree is removed after (only when it resolves to FV_ROOT/c132-scratch.*).
  hcase() { # hcase LETTER MODE
    local k="$1" m="$2" scr out rh hw sr fr
    scr=$(mktemp -d "$FV_ROOT/c132-scratch.XXXX") && printf 'c132 (%s)\n' "$k" > "$scr/f" || { r+="($k) setup: no scratch tree under $FV_ROOT; "; return; }
    out="$W/$k.out"
    env -u FV_TEST_HOOK_REHEARSAL_KEY FV_REHEARSAL_DIR="$RDIR" FV_REHEARSAL_LINK_DIRS="$(basename "$scr")" FV_C132_PROBE_MODE="$m" \
      "$ROOT/tests/presign_rehearsal.sh" tests/harness_fv_controls/c132_probe_write.sh > "$out" 2>&1; rch=$?
    rh=$(sed -n 's/^PRESIGN-REHEARSAL RUN .* root //p' "$out" | head -1)
    hw=$(grep -m1 -E '^PRESIGN-REHEARSAL (WRONG: a real toolchain tree changed|real toolchain trees: )' "$out")
    if ! grep -q "^c132-probe-write OK $m " "$rh/c132_probe_write.log" 2>/dev/null; then
      r+="($k) setup: the probe did not write ($m) [$(head -1 "$rh/c132_probe_write.log" 2>/dev/null | cut -c1-100)]; "
    else case $m in
      append) [ $rch -ne 0 ] && [[ "$hw" == *": 1 path(s) differ: $scr/f (listings "* ]] && [ ! -e "$rh/root" ] \
                || r+="($k) a write through a hard link into the real tree: exit=$rch [${hw:0:200}], expected the runner's WRONG naming $scr/f alone; " ;;
      restore) [ $rch -ne 0 ] && [[ "$hw" == *"$(basename "$scr") hashed again differs from before"*"$scr/f"* ]] && [ ! -e "$rh/root" ] \
                || r+="($k) an in-place write with the mtime set back (ctime only): exit=$rch [${hw:0:200}], expected the runner's WRONG, the tree hashed again different; " ;;
      link) [ $rch -eq 0 ] && [[ "$hw" == "PRESIGN-REHEARSAL real toolchain trees: unchanged in content (1 path(s) with a new ctime or link count only; "* ]] \
              && grep -q "PRESIGN-REHEARSAL DONE .* fails=0" "$out" && [ ! -e "$rh/root" ] \
                || r+="($k) a second hard link made and removed (ctime and link count only): exit=$rch [${hw:0:200}], expected unchanged in content and no failure; " ;;
    esac; fi
    sr=$(realpath -e -- "$scr" 2>/dev/null); fr=$(realpath -e -- "$FV_ROOT" 2>/dev/null)
    if [ -n "$sr" ] && [ -n "$fr" ] && [ "$(dirname "$sr")" = "$fr" ] && [[ "$(basename "$sr")" == c132-scratch.* ]]; then rm -rf -- "${sr:?}"
    else r+="($k) the scratch tree $scr was not removed (it does not resolve to FV_ROOT/c132-scratch.*); "; fi
  }
  hcase h append; hcase i restore; hcase j link
  # (l) the runner's only linked entry a symlink to a scratch tree that is not listed: never skipped unchecked; the
  # runner aborts before anything (naming the entry), and no rehearsal directory is made
  scl=$(mktemp -d "$FV_ROOT/c132-scratch.XXXX") && printf 'c132 (l)\n' > "$scl/f" && ln -s "$(basename "$scl")" "$FV_ROOT/$(basename "$scl").link" \
    || r+="(l) setup: no scratch tree or link under $FV_ROOT; "
  if [ -L "$FV_ROOT/$(basename "$scl").link" ]; then
    env -u FV_TEST_HOOK_REHEARSAL_KEY FV_REHEARSAL_DIR="$RDIR/l" FV_REHEARSAL_LINK_DIRS="$(basename "$scl").link" \
      "$ROOT/tests/presign_rehearsal.sh" tests/harness_fv_controls/c132_probe_write.sh > "$W/l.out" 2>&1; rcl=$?
    lw=$(grep -m1 '^PRESIGN-REHEARSAL ABORT' "$W/l.out")
    { [ $rcl -eq 2 ] && [[ "$lw" == *"names $(basename "$scl").link, a symlink"* ]] && [ ! -e "$RDIR/l" ]; } \
      || r+="(l) a linked entry that is a symlink to an unlisted tree: exit=$rcl [${lw:0:200}], expected ABORT naming it, nothing made; "
    rm -f -- "${FV_ROOT:?}/$(basename "${scl:?}").link"
  fi
  lr=$(realpath -e -- "$FV_ROOT" 2>/dev/null); sr=$(realpath -e -- "$scl" 2>/dev/null)
  if [ -n "$sr" ] && [ "$(dirname "$sr")" = "$lr" ] && [[ "$(basename "$sr")" == c132-scratch.* ]]; then rm -rf -- "${sr:?}"; else r+="(l) the scratch tree $scl was not removed; "; fi
  # (m) a chain: entry x a symlink to y, y (listed too) a symlink to a scratch tree that is not listed. x passes the
  # name check (its target y is listed) and must be refused because it resolves to no listed entry that is not a
  # symlink; nothing is made
  scm=$(mktemp -d "$FV_ROOT/c132-scratch.XXXX") && mx="$(basename "$scm").x" && my="$(basename "$scm").y" \
    && ln -s "$(basename "$scm")" "$FV_ROOT/$my" && ln -s "$my" "$FV_ROOT/$mx" || r+="(m) setup: no scratch tree or links under $FV_ROOT; "
  if [ -L "$FV_ROOT/${mx:-none}" ]; then
    env -u FV_TEST_HOOK_REHEARSAL_KEY FV_REHEARSAL_DIR="$RDIR/m" FV_REHEARSAL_LINK_DIRS="$mx $my" \
      "$ROOT/tests/presign_rehearsal.sh" tests/harness_fv_controls/c132_probe_write.sh > "$W/m.out" 2>&1; rcm=$?
    mw=$(grep -m1 '^PRESIGN-REHEARSAL ABORT' "$W/m.out")
    { [ $rcm -eq 2 ] && [[ "$mw" == *"names $mx, a symlink that resolves to no listed entry that is not a symlink"* ]] && [ ! -e "$RDIR/m" ]; } \
      || r+="(m) a chain of symlinks (x -> y -> an unlisted tree): exit=$rcm [${mw:0:200}], expected ABORT naming $mx as resolving to no listed entry that is not a symlink; "
    rm -f -- "${FV_ROOT:?}/${mx:?}" "${FV_ROOT:?}/${my:?}"
  fi
  mr=$(realpath -e -- "$FV_ROOT" 2>/dev/null); sm=$(realpath -e -- "$scm" 2>/dev/null)
  if [ -n "$sm" ] && [ "$(dirname "$sm")" = "$mr" ] && [[ "$(basename "$sm")" == c132-scratch.* ]]; then rm -rf -- "${sm:?}"; else r+="(m) the scratch tree $scm was not removed; "; fi
  # (k) a tree the runner cannot hash completely (a file of mode 0200 beside f) and the in-place write of (i): the hash
  # taken before the suite fails, so the runner aborts there (before the key), naming the tree; never "unchanged in
  # content" from the same error text twice.
  scr=$(mktemp -d "$FV_ROOT/c132-scratch.XXXX") && printf 'c132 (k)\n' > "$scr/f" && printf 'u\n' > "$scr/u" && chmod 0200 "$scr/u" \
    || r+="(k) setup: no scratch tree under $FV_ROOT; "
  if [ -f "$scr/u" ]; then
    env -u FV_TEST_HOOK_REHEARSAL_KEY FV_REHEARSAL_DIR="$RDIR" FV_REHEARSAL_LINK_DIRS="$(basename "$scr")" FV_C132_PROBE_MODE=restore \
      "$ROOT/tests/presign_rehearsal.sh" tests/harness_fv_controls/c132_probe_write.sh > "$W/k.out" 2>&1; rck=$?
    rk=$(sed -n 's/^PRESIGN-REHEARSAL RUN .* root //p' "$W/k.out" | head -1)
    kw=$(grep -m1 -E '^PRESIGN-REHEARSAL (ABORT|WRONG|real toolchain trees: )' "$W/k.out")
    { [ $rck -eq 2 ] && [[ "$kw" == "PRESIGN-REHEARSAL ABORT: a real toolchain tree cannot be hashed before the suite: $(basename "$scr") FAILED "* ]] \
      && ! grep -q "locks signed" "$W/k.out" && [ -n "$rk" ] && [ ! -e "$rk/root" ]; } \
      || r+="(k) a tree that cannot be hashed completely: exit=$rck [${kw:0:200}], expected ABORT before the suite naming $(basename "$scr"); "
    chmod 0600 "$scr/u" 2>/dev/null
    sr=$(realpath -e -- "$scr" 2>/dev/null); fr=$(realpath -e -- "$FV_ROOT" 2>/dev/null)
    if [ -n "$sr" ] && [ "$(dirname "$sr")" = "$fr" ] && [[ "$(basename "$sr")" == c132-scratch.* ]]; then rm -rf -- "${sr:?}"
    else r+="(k) the scratch tree $scr was not removed; "; fi
  fi
  cd_note="(c) TERM after the key was made, the root kept: no key directory in it, no signature; (c2) the same without the keep flag: the root gone; (d) complete: key shredded, none left, real pins and locks unchanged ($(wc -l <<< "$S0") files), real toolchain trees unchanged, the root (its hard links) removed; (h) a write through a hard link into a real tree: the runner fails naming that file alone; (i) an in-place write with the mtime set back: it fails, the tree hashed again different; (j) a second hard link made and removed: unchanged in content, no failure; (k) a tree that cannot be hashed completely: ABORT before the suite, naming it; (l) a linked entry that is a symlink to an unlisted tree: ABORT naming it, nothing made; (m) a chain of symlinks to an unlisted tree: ABORT, resolving to no listed entry that is not a symlink"
fi
if [ -z "$r" ]; then
  echo "c132_rehearsal OK (a) REHEARSED, rehearsal key first, NOT COUNTABLE line, status not closed, audit/set/run refused; (b) record outside its rehearsal refused; (g) gate record without the ID, another ID: refused; (f) a pinned signer, an allowed signer, no real harness, this harness as the real one: refused; (e) evidence guard refuses the rehearsal task and its locks copied elsewhere, passes a closure$e_note; $cd_note"
else
  echo "c132_rehearsal WRONG $r(see $W)"; exit 1
fi
