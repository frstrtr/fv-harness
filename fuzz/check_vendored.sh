#!/usr/bin/env bash
# check_vendored.sh FUZZ_DIR — check harness files vendored into a project's fuzz directory.
# check_vendored.sh --release vX.Y.Z — the lines of fuzz/VENDORED.sha256 for a release made of this tree, one for each such file.
#
# A project may vendor fuzz/LeanOracle.cmake, fuzz/diff_oracle_template.cpp, fuzz/fv_classify.hpp and the
# Rust driver fuzz/rust/fv_diff.rs (as fv_diff.rs) (the fuzz directory
# lies outside the spec lock, in the agent-writable tree). Each vendored copy must be a regular
# file whose leading comment header names "Vendored from fv-harness <commit or release tag vX.Y.Z>",
# and whose content
# from the harness file's first line on hashes to that commit's line in fuzz/VENDORED.sha256.
# Prints a JSON object {file: {cited_commit, file_sha256, body_sha256, pinned_sha256, match}} for
# the files present (absent files are not vendored: the build then uses the harness's own copy).
# Exit 0 if every present file matches, 1 otherwise.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
NAMES=(LeanOracle.cmake diff_oracle_template.cpp fv_classify.hpp fv_diff.rs fv_diff.py fv_input.py fv_sink.py fv_classify.py
       fv_oracle_bytes.py fv_evm.rs fv_tron_tvm.py FvTronTvmDriver.java fv_ton_tvm.py)
source_of() { # source_of NAME: the harness's own file, whose copy a project vendors under NAME
  case "$1" in
    fv_diff.rs) echo "$HERE/rust/$1" ;;                                                    # the Rust driver
    fv_diff.py|fv_oracle_bytes.py|fv_input.py|fv_sink.py|fv_classify.py) echo "$HERE/python/$1" ;;   # the Python driver, its ByteArray
                                                                                           # oracle ABI, decode, Sink, labels-only replay
    fv_evm.rs) echo "$HERE/evm/$1" ;;                                                      # the EVM executor
    fv_tron_tvm.py|FvTronTvmDriver.java) echo "$HERE/tron-tvm/$1" ;;                       # the TRON-TVM client and reference driver
    fv_ton_tvm.py) echo "$HERE/ton-tvm/$1" ;;                                              # the TON-TVM client
    *) echo "$HERE/$1" ;;
  esac; }
if [ "${1:-}" = --release ]; then
  [[ "${2:-}" =~ ^v[0-9]+(\.[0-9]+)+$ ]] || { echo "usage: $0 --release vX.Y.Z" >&2; exit 2; }
  for name in "${NAMES[@]}"; do x=$(sha256sum < "$(source_of "$name")") || exit 2; echo "$2 $name ${x%% *}"; done; exit 0
fi
dir="${1:?usage: $0 FUZZ_DIR | --release vX.Y.Z}"
out="{}"; rc=0
# The TRON-TVM pack's file names before the rename: a copy under an old name would not be the one the
# build uses, and checking it against nothing would pass silently. Refused.
for old in fv_tvm.py FvTvmDriver.java; do
  if [ -e "$dir/$old" ] || [ -L "$dir/$old" ]; then
    out=$(jq -c --arg n "$old" '. + {($n): {match: false, reason: "old name before the TRON-TVM rename (now fv_tron_tvm.py / FvTronTvmDriver.java)"}}' <<< "$out"); rc=1
  fi
done
for name in "${NAMES[@]}"; do
  f="$dir/$name"
  [ -e "$f" ] || [ -L "$f" ] || continue
  src=$(source_of "$name")
  first=$(head -1 "$src")
  n=""; commit=""; body=""; pinned=""; hdr_ok=0
  if [ -f "$f" ] && [ ! -L "$f" ]; then
    n=$(grep -n -m1 -Fx -- "$first" "$f" | cut -d: -f1)
  fi
  if [ -n "$n" ]; then
    commit=$(head -n $((n - 1)) "$f" | sed -n 's/.*Vendored from fv-harness \([0-9a-f]\{7,40\}\|v[0-9][0-9.]*[0-9]\).*/\1/p' | head -1)
    body=$(tail -n +"$n" "$f" | sha256sum | cut -d' ' -f1)
    [ -z "$(head -n $((n - 1)) "$f" | grep -vE '^[[:space:]]*(#|//)')" ] && hdr_ok=1
    pinned=$(awk -v c="$commit" -v f="$name" '!/^#/ && $2 == f && c != "" && (c ~ /^v/ ? $1 == c : (index($1, c) == 1 || index(c, $1) == 1)) { print $3; exit }' "$HERE/VENDORED.sha256")
  fi
  match=false
  [ -n "$commit" ] && [ "$hdr_ok" = 1 ] && [ -n "$pinned" ] && [ "$body" = "$pinned" ] && match=true
  [ "$match" = true ] || rc=1
  out=$(jq -c --arg k "$name" --arg c "$commit" --arg b "$body" --arg p "$pinned" \
    --arg fs "$(sha256sum "$f" 2>/dev/null | cut -d' ' -f1)" --argjson m "$match" \
    '. + {($k): {cited_commit: $c, file_sha256: $fs, body_sha256: $b, pinned_sha256: $p, match: $m}}' <<< "$out")
  echo "vendored $name: commit=${commit:--} body=${body:--} pinned=${pinned:--} match=$match" >&2
done
echo "$out"
exit $rc
