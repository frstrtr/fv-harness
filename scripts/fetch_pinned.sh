#!/bin/bash -p
# bash -p (no BASH_ENV, ENV, SHELLOPTS or exported functions); TMOUT, FUNCNEST and POSIXLY_CORRECT unset, posix mode off.
unset -v TMOUT FUNCNEST POSIXLY_CORRECT; set +o posix
# fetch_pinned.sh URL SHA256 OUT — download URL to OUT only if its sha256 equals SHA256 (64 lowercase hex digits).
# The download goes to a temporary file next to OUT and is renamed to OUT only after the digest matches; on a
# mismatch, a failed or short download, the temporary file is removed and nothing is left at OUT ("fail closed").
# An existing OUT is never overwritten: it is accepted when its digest matches, refused otherwise.
# Only https:// and file:// URLs are accepted, and a redirect may go only to https://. Exit 0 on success;
# 1 on a digest mismatch or a failed download; 2 on bad arguments. Used by docs/USAGE.md A1 and the CI workflows
# for the elan and Lean release tarballs (pins in config/pins.env); control c144 covers it.
set -uo pipefail
export LC_ALL=C
url="${1:-}" want="${2:-}" out="${3:-}"
[ $# -eq 3 ] || { echo "usage: fetch_pinned.sh URL SHA256 OUT" >&2; exit 2; }
[[ "$want" =~ ^[0-9a-f]{64}$ ]] || { echo "fetch_pinned: SHA256 must be 64 lowercase hex digits, got [$want]" >&2; exit 2; }
case "$url" in https://*|file:///*) ;; *) echo "fetch_pinned: only https:// or file:/// URLs: [$url]" >&2; exit 2 ;; esac
[ -n "$out" ] && [ -d "$(dirname -- "$out")" ] || { echo "fetch_pinned: the directory of OUT [$out] does not exist" >&2; exit 2; }
if [ -e "$out" ] || [ -L "$out" ]; then
  have=$(sha256sum < "$out" 2>/dev/null | cut -d' ' -f1)
  [ "$have" = "$want" ] && [ -f "$out" ] && [ ! -L "$out" ] && { echo "fetch_pinned: $out already present, sha256 $want"; exit 0; }
  echo "fetch_pinned: $out exists and its sha256 is [$have], not $want; refusing to overwrite" >&2; exit 1
fi
tmp=$(mktemp "$out.partial.XXXXXX") || { echo "fetch_pinned: cannot create a temporary file next to $out" >&2; exit 1; }
trap 'rm -f -- "$tmp"' EXIT
if ! curl -sSfL --proto '=https,file' --proto-redir '=https' --retry 3 -o "$tmp" -- "$url"; then
  echo "fetch_pinned: download failed: $url" >&2; exit 1
fi
have=$(sha256sum < "$tmp" | cut -d' ' -f1)
if [ "$have" != "$want" ]; then
  echo "fetch_pinned: digest mismatch for $url: got $have, want $want; nothing written" >&2; exit 1
fi
mv -f -- "$tmp" "$out" || { echo "fetch_pinned: cannot move the download to $out" >&2; exit 1; }
trap - EXIT
echo "fetch_pinned: $out sha256 $want"
