#!/usr/bin/env bash
# c128_falsify.sh OUTDIR — falsify before prove (prover/falsify.sh, formal_task.py discharge).
#
#   (a) the dry-run skeleton's stubs: feeOf_le is not refuted (it is true), transfer_source_le is not checked (a
#       Ledger is not sampleable);
#   (b) a false stub, `n + 1 ≤ n` over Nat: refuted at a sample, and the kernel accepted its negation;
#   (c) the test hook FV_TEST_HOOK_FALSIFY_LIE claims a counterexample to feeOf_le at sample 0 without evaluating it:
#       the kernel refuses the negation, so the verdict is unconfirmed, never refuted, and the hook is recorded;
#   (d) DISCHARGE of a task whose skeleton holds the false stub: back to DECOMPOSE with event "refuted" and no Tier 2
#       dispatch (the endpoint is a closed port, so a dispatch could only fail); with falsify off (set --falsify off,
#       as the code without the feature), the same task dispatches.
# Prints one line "c128_falsify OK|WRONG ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$ROOT/scripts/lib.sh"
OUT="$1"; mkdir -p "$OUT"
W=$(mktemp -d "$OUT/c128.XXXX"); r=""
FT=(python3 -I "$ROOT/scripts/formal_task.py")
mkproj() { # mkproj DIR [EXTRA_STUB]: the conservation fixture with the dry-run skeleton (and a false stub appended)
  cp -r "$ROOT/fixtures/conservation" "$1"; cp "$ROOT/tests/dry_run/skeleton/Solution.lean" "$1/spec/solution/"
  [ -z "${2:-}" ] || printf '\ntheorem bad_succ (n : Nat) : n + 1 ≤ n := by\n  sorry\n' >> "$1/spec/solution/Solution.lean"; }
fz() { # fz KEY LEMMA [ENV...] -> verdict; result at W/KEY/result.json
  local k="$1" l="$2"; shift 2
  env "$@" "$ROOT/prover/falsify.sh" --project "$W/p" --file spec/solution/Solution.lean --lemma "$l" --out "$W/$k" \
    > "$W/$k.log" 2>&1
  jq -r .verdict "$W/$k/result.json" 2>/dev/null || echo none; }
mkproj "$W/p" bad
va=$(fz a1 feeOf_le); vb=$(fz a2 transfer_source_le)
[ "$va" = not_refuted ] && [ "$vb" = not_checked ] || r+="(a) feeOf_le=$va transfer_source_le=$vb; "
vr=$(fz b bad_succ)
[ "$vr" = refuted ] && jq -e '.sample != null and .test_hooks == []' "$W/b/result.json" > /dev/null || r+="(b) bad_succ=$vr; "
vl=$(fz c feeOf_le FV_TEST_HOOK_FALSIFY_LIE=0)
[ "$vl" = unconfirmed ] && jq -e '.test_hooks == ["FV_TEST_HOOK_FALSIFY_LIE"]' "$W/c/result.json" > /dev/null \
  || r+="(c) lie=$vl $(jq -c '{detail, test_hooks}' "$W/c/result.json" 2>/dev/null | cut -c1-120); "
# (d) the state machine, the endpoint a closed port; each task is this run's own (removed after its state is kept)
export TIER2_CASCADE=main TIER2_BASE_URL=http://127.0.0.1:9/v1 TIER2_SLOTS=1
mkdir -p "$FV_ROOT/tasks"
for k in on off; do
  P="$W/d-$k"; mkproj "$P" bad; T="c128$k-$$"
  "${FT[@]}" init $T --project "$P" --lock "$ROOT/locks/conservation.sha256" --cmake-dir "$ROOT/fixtures/conservation_cpp/fuzz" \
    --target diff_transfer --budget 1 --max-attempts 1 --falsify "$k" > "$W/d-$k.out" 2>&1
  { "${FT[@]}" spec-lock $T && "${FT[@]}" decompose $T --by c128; } >> "$W/d-$k.out" 2>&1
  "${FT[@]}" discharge $T >> "$W/d-$k.out" 2>&1; echo "rc=$?" >> "$W/d-$k.out"
  cp "$FV_ROOT/tasks/$T/state.json" "$W/d-$k.state.json" 2>/dev/null; cp -r "$FV_ROOT/tasks/$T" "$W/" 2>/dev/null
  rm -rf "${FV_ROOT:?}/tasks/${T:?}"
done
jq -e '.state == "DECOMPOSE" and .tier2_stats.dispatches == 0 and .tier2_stats.refuted == 1
       and (.history[-1].event == "refuted") and (.history[-1].refuted | keys == ["bad_succ"])' "$W/d-on.state.json" > /dev/null \
  || r+="(d) on: $(jq -c '{state, s: .tier2_stats, last: .history[-1].note}' "$W/d-on.state.json" 2>/dev/null | cut -c1-200); "
jq -e '.tier2_stats.dispatches >= 1 and .tier2_stats.refuted == 0' "$W/d-off.state.json" > /dev/null \
  || r+="(d) off: $(jq -c '{state, s: .tier2_stats}' "$W/d-off.state.json" 2>/dev/null | cut -c1-200); "
if [ -z "$r" ]; then
  echo "c128_falsify OK (a) a true stub not refuted, an unsampleable one not checked; (b) n + 1 ≤ n refuted at $(jq -r .sample "$W/b/result.json"), the kernel accepting the negation; (c) a claimed counterexample the kernel refuses: unconfirmed, hook recorded; (d) DISCHARGE with the false stub: DECOMPOSE, event refuted, 0 dispatches (falsify off: $(jq -r .tier2_stats.dispatches "$W/d-off.state.json") dispatches)"
else
  echo "c128_falsify WRONG $r"; exit 1
fi
