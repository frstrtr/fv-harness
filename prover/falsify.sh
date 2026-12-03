#!/usr/bin/env bash
# falsify.sh --project DIR --file REL --lemma NAME --out DIR — falsify before prove (v0.4.0 method (c)): look for a
# counterexample to the stub NAME (in solution file REL) by evaluation on samples, confirmed in the kernel, before any
# Tier 2 budget is spent on it. Writes OUT/result.json:
#   {"lemma", "verdict": refuted | not_refuted | not_checked | unconfirmed | error, "sample", "detail", "seed",
#    "budget", "test_hooks"}
# A refutation counts only when the Lean run that added `NAME.fv_refuted : ¬ T` exits 0 with no error (the kernel
# accepted it). Runs in the same jail as the Tier 2 dispatcher: the project read-only but .lake/, no network.
# Test hook (controls only, recorded in result.json): FV_TEST_HOOK_FALSIFY_LIE=I,J,... claims that sample without
# evaluating it, so that only the kernel decides.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../scripts/lib.sh"
proj=""; file=""; lemma=""; out=""
while [ $# -gt 0 ]; do case "$1" in
  --project) proj="$2"; shift 2 ;; --file) file="$2"; shift 2 ;; --lemma) lemma="$2"; shift 2 ;; --out) out="$2"; shift 2 ;;
  *) die "unknown argument $1" ;; esac; done
[ -d "$proj" ] && [ -f "$proj/$file" ] && [ -n "$lemma" ] && [ -n "$out" ] || die "usage: $0 --project DIR --file REL --lemma NAME --out DIR"
proj="$(cd "$proj" && pwd)"; mkdir -p "$out/olean"; out="$(cd "$out" && pwd)"
seed="${FV_FALSIFY_SEED:-1}"; budget="${FV_FALSIFY_BUDGET:-4096}"
hooks="[]"; [ -n "${FV_TEST_HOOK_FALSIFY_LIE:-}" ] && hooks='["FV_TEST_HOOK_FALSIFY_LIE"]'
result() { # result VERDICT SAMPLE DETAIL
  jq -n --arg l "$lemma" --arg v "$1" --arg s "$2" --arg d "$3" --arg seed "$seed" --arg b "$budget" --argjson h "$hooks" \
    '{lemma: $l, verdict: $v, sample: (if $s == "" then null else $s end), detail: $d, seed: ($seed | tonumber),
      budget: ($b | tonumber), test_hooks: $h}' > "$out/result.json"
  exit 0
}
rel="${file#"$FV_SOLUTION_REL"/}"; mod="${rel%.lean}"; mod="${mod//\//.}"
LAKE="$LEAN_TC/bin/lake"; mkdir -p "$proj/.lake"
sbx --ro "$proj" --rw "$proj/.lake" --chdir "$proj" -- "$LAKE" build "$mod" > "$out/build.log" 2>&1 \
  || result error "" "the solution module $mod does not build (see $out/build.log)"
cp "$HERE/FvFalsify.lean" "$out/FvFalsify.lean"
# --chdir: Lean takes the module root from its working directory; without it the jail starts in /tmp/home and lean
# refuses the input ("must be contained in root directory").
sbx --ro "$out/FvFalsify.lean" --rw "$out/olean" --chdir "$out" -- "$LEAN_TC/bin/lean" -o "$out/olean/FvFalsify.olean" "$out/FvFalsify.lean" \
  > "$out/falsifier.log" 2>&1 || result error "" "the falsifier does not build (see $out/falsifier.log)"
lp=$(sbx --ro "$proj" --chdir "$proj" -- "$LAKE" env printenv LEAN_PATH) || result error "" "lake env failed"
{ echo "import $mod"; echo "import FvFalsify"
  grep -E '^namespace [A-Za-z0-9_.]+' "$proj/$file" | awk '{print "open " $2}' | sort -u
  echo "#fv_falsify $lemma"; } > "$out/check.lean"
envs=(--env LEAN_PATH "$out/olean:$lp" --env FV_FALSIFY_SEED "$seed" --env FV_FALSIFY_BUDGET "$budget")
[ -n "${FV_TEST_HOOK_FALSIFY_LIE:-}" ] && envs+=(--env FV_TEST_HOOK_FALSIFY_LIE "$FV_TEST_HOOK_FALSIFY_LIE")
rc=0; sbx --ro "$proj" --ro "$out" --chdir "$proj" "${envs[@]}" -- "$LEAN_TC/bin/lean" "$out/check.lean" > "$out/falsify.log" 2>&1 || rc=$?
line=$(grep -m1 '^FV-FALSIFY ' "$out/falsify.log" || true)
case "$line" in
  "FV-FALSIFY CANDIDATE "*)
    sample="${line#FV-FALSIFY CANDIDATE * }"
    if [ "$rc" -eq 0 ] && ! grep -q 'error' "$out/falsify.log"; then result refuted "$sample" "the kernel accepted ¬ $lemma at the sample"
    else result unconfirmed "$sample" "the kernel did not accept the counterexample: $(grep -m1 error "$out/falsify.log" | cut -c1-200)"; fi ;;
  "FV-FALSIFY NOT-REFUTED "*) result not_refuted "" "${line#FV-FALSIFY NOT-REFUTED }" ;;
  "FV-FALSIFY NOT-CHECKED "*) result not_checked "" "${line#FV-FALSIFY NOT-CHECKED * }" ;;
  "FV-FALSIFY UNCONFIRMED "*) result unconfirmed "" "${line#FV-FALSIFY UNCONFIRMED }" ;;
  *) result error "" "no falsifier verdict (exit $rc; see $out/falsify.log)" ;;
esac
