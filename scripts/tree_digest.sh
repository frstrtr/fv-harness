#!/bin/bash -p
# bash -p (no BASH_ENV, ENV, SHELLOPTS or exported functions); TMOUT, FUNCNEST and POSIXLY_CORRECT unset, posix mode off.
unset -v TMOUT FUNCNEST POSIXLY_CORRECT; set +o posix
# tree_digest.sh DIR — one sha256 over a toolchain tree: every regular file's sha256 with its path, then every entry
# that is neither a file nor a directory (a link with its target, a fifo, a device), paths relative to DIR, sorted
# bytewise. The same digest the pilot gate's verify_deps.sh pins for its Lean toolchain. DIR itself must be a
# directory reached without a link. Exit 0 and print the digest; exit 2 when DIR cannot be read completely.
set -uo pipefail
export LC_ALL=C
d="${1:-}"
[ -n "$d" ] && [ -d "$d" ] && [ ! -L "$d" ] || { echo "tree_digest: $d is not a directory (or is a link)" >&2; exit 2; }
files=$(cd "$d" && find . -type f -print0 | sort -z | xargs -0 -r sha256sum) || { echo "tree_digest: cannot read the files of $d" >&2; exit 2; }
others=$(cd "$d" && find . ! -type f ! -type d -printf '%y %p %l\n' | sort) || { echo "tree_digest: cannot list $d" >&2; exit 2; }
{ [ -z "$files" ] || printf '%s\n' "$files"; echo --; [ -z "$others" ] || printf '%s\n' "$others"; } | sha256sum | cut -d' ' -f1
