#!/usr/bin/env bash
# c132_probe.sh — the one-line suite control c132 gives tests/presign_rehearsal.sh: inside the rehearsal, the hook and
# the one-time signer are set, FV_ROOT is the rehearsal's own, the 9 locks check against the copy's pins only, the key
# is gone, and the real harness does not know the signer. Prints "c132-probe OK|WRONG ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; r=""
[ -n "${FV_TEST_HOOK_REHEARSAL_KEY:-}" ] || r+="no hook; "
case "$FV_ROOT" in */presign-rehearsal.*/root) ;; *) r+="FV_ROOT $FV_ROOT is not the rehearsal's; " ;; esac
[ "$ROOT" = "$FV_ROOT/harness" ] || r+="harness $ROOT is not the copy; "
[ -z "$(find "$FV_ROOT" -maxdepth 1 -name 'key.*')" ] || r+="a key directory remains; "
n=0
for l in "$ROOT"/locks/*.sha256; do
  b=$(basename "$l" .sha256); p=$(awk -v b="$b" '$1 == b {print $2}' "$ROOT/config/signer_pins.txt")
  [ "$p" = "${FV_REHEARSAL_SIGNER_FP:-x}" ] || { r+="$b pinned ${p:-none}; "; continue; }
  grep -qF -- "$p" "$FV_REHEARSAL_REAL_HARNESS/config/signer_pins.txt" && r+="$b: the real pins know the signer; "
  n=$((n + 1))
done
[ "$n" -eq 9 ] || r+="$n locks with the one-time pin (want 9); "
if [ -z "$r" ]; then echo "c132-probe OK hook $FV_TEST_HOOK_REHEARSAL_KEY, signer $FV_REHEARSAL_SIGNER_FP on 9 locks, own FV_ROOT, no key"
else echo "c132-probe WRONG $r"; exit 1; fi
