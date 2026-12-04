#!/usr/bin/env bash
# c144_fetch_pinned.sh OUTDIR — control c144: scripts/fetch_pinned.sh (the elan and Lean release tarballs of A1 and CI)
# writes OUT only when the download's sha256 equals the pin, and fails closed otherwise. Offline, with file:// URLs:
#   (a) the right digest: exit 0, OUT byte-equal to the payload, no temporary file left;
#   (b) one byte of the payload flipped: exit 1, "digest mismatch", no OUT, no temporary file;
#   (c) a truncated payload: as (b);
#   (d) a URL that does not exist: exit 1, no OUT, no temporary file;
#   (e) an existing OUT with other content: exit 1, OUT unchanged (never overwritten);
#   (f) bad arguments (a digest that is not 64 lowercase hex digits, an http:// URL): exit 2 before any download.
# Red (v0.4.0 at 6807de1 + the fix, with the digest comparison removed from fetch_pinned.sh): (b) and (c) write OUT.
# Prints one line "c144_fetch_pinned OK|WRONG ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$1"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c144.XXXX")" && pwd); why=""
F="$ROOT/scripts/fetch_pinned.sh"
head -c 65536 /dev/urandom > "$W/payload"; want=$(sha256sum < "$W/payload" | cut -d' ' -f1)
cp "$W/payload" "$W/flipped"; printf '\x00' | dd of="$W/flipped" bs=1 seek=4096 conv=notrunc status=none
cmp -s "$W/payload" "$W/flipped" && printf '\x01' | dd of="$W/flipped" bs=1 seek=4096 conv=notrunc status=none
head -c 40000 "$W/payload" > "$W/short"
left() { find "$W/d" -name '*.partial.*' 2>/dev/null | head -3 | tr '\n' ' '; }
run() { # run LABEL WANT_RC URL SHA OUTNAME: one call in a fresh directory W/d
  local l="$1" wrc="$2" url="$3" sha="$4" o="$W/d/$5" rc; rm -rf "$W/d"; mkdir "$W/d"
  [ -n "${PRE:-}" ] && printf '%s' "$PRE" > "$o"
  bash "$F" "$url" "$sha" "$o" > "$W/$l.out" 2>&1; rc=$?
  [ "$rc" = "$wrc" ] || why+="($l) exit $rc (want $wrc): $(tail -1 "$W/$l.out" | cut -c1-120); "
  [ -z "$(left)" ] || why+="($l) temporary file left: $(left); "
}
run a 0 "file://$W/payload" "$want" t.bin
cmp -s "$W/payload" "$W/d/t.bin" || why+="(a) OUT is not the payload; "
for c in b:flipped c:short; do
  run "${c%%:*}" 1 "file://$W/${c#*:}" "$want" t.bin
  [ ! -e "$W/d/t.bin" ] || why+="(${c%%:*}) OUT written although the digest differs; "
  grep -q "digest mismatch" "$W/${c%%:*}.out" || why+="(${c%%:*}) no 'digest mismatch' line; "
done
run d 1 "file://$W/missing" "$want" t.bin; [ ! -e "$W/d/t.bin" ] || why+="(d) OUT written; "
PRE=other run e 1 "file://$W/payload" "$want" t.bin
[ "$(cat "$W/d/t.bin" 2>/dev/null)" = other ] || why+="(e) an existing OUT was overwritten; "
for bad in "xyz" "${want^^}" "${want:1}" ""; do
  run f 2 "file://$W/payload" "$bad" t.bin; [ ! -e "$W/d/t.bin" ] || why+="(f) OUT written for digest [$bad]; "
done
run f 2 "http://127.0.0.1:9/x" "$want" t.bin
if [ -z "$why" ]; then
  echo "c144_fetch_pinned OK     right digest: written; flipped byte, truncated, missing: exit 1, nothing written, no temporary file; existing OUT kept; bad digest or http://: exit 2"
else
  echo "c144_fetch_pinned WRONG  $why"
fi
