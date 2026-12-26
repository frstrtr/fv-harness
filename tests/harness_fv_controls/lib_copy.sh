#!/usr/bin/env bash
# lib_copy.sh TO [--exclude=./PATH...]: a copy of this harness in the new or empty directory TO, for a control that changes it or
# runs it elsewhere. A script to run, not to source. Every such copy is made here, because of scripts/freeze_table.py: under its
# "watch" (HARNESS_COPIES is set then) the files come from the watcher's own copy of this tree, so that a copy reads nothing here,
# and the script goes on only when the watcher has its notes on every directory of TO: what is opened there counts as read.
# Exit 1: no copy, or no answer from the watcher; TO is empty then, so that a script that does not look at the exit has no copy to use.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd -P)"; to="${1:?usage: $0 TO [--exclude=./PATH...]}"; shift
for a; do [[ "$a" == --exclude=./?* ]] || { echo "lib_copy.sh: not understood: $a" >&2; exit 1; }; done
C="${HARNESS_COPIES:-}"; from="$ROOT"
if [ -n "$C" ] && [ "$(cat "$C/root" 2>/dev/null)" = "$ROOT" ]; then from="$C/tree"; else C=""; fi   # else a copy runs this
mkdir -p "$to" && to="$(cd "$to" && pwd -P)" && [ -z "$(ls -A "$to")" ] || { echo "lib_copy.sh: not an empty directory: $to" >&2; exit 1; }
(cd "$from" && exec tar "$@" -cf - .) | (cd "$to" && exec tar -xf -) && chmod -R u+w "$to" || { echo "lib_copy.sh: the copy to $to failed" >&2; exit 1; }
[ -n "$C" ] || exit 0
no() { echo "lib_copy.sh: $1; the copy is taken away again" >&2; find "${to:?}" -mindepth 1 -delete; exit 1; }
n="$(mktemp "$C/new.XXXXXXXX")" && printf '%s' "$to" > "$n" && mv "$n" "$C/ask.${n##*.}" || no "the watcher cannot be asked"
for _ in $(seq 600); do [ -e "$C/ok.${n##*.}" ] && exit 0; sleep 0.1; done
no "freeze_table.py watch gave no answer in 60 s"
