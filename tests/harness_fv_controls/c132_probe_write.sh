#!/usr/bin/env bash
# c132_probe_write.sh — the one-line suite of control c132 (h): inside a pre-sign rehearsal whose only hard-linked tree is
# c132's scratch tree (FV_REHEARSAL_LINK_DIRS), append one line to that tree's file f through the rehearsal's hard
# link, as a suite step that wrote into a pinned tree would. Prints "c132-probe-write OK|WRONG ...".
set -uo pipefail
d="${FV_REHEARSAL_LINK_DIRS:-}"; r=""
[ -n "${FV_TEST_HOOK_REHEARSAL_KEY:-}" ] || r+="no hook; "
case "$FV_ROOT" in */presign-rehearsal.*/root) ;; *) r+="FV_ROOT $FV_ROOT is not the rehearsal's; " ;; esac
case "$d" in c132-scratch.*) ;; *) r+="the linked tree '$d' is not c132's scratch tree; " ;; esac
f="$FV_ROOT/$d/f"
[ -z "$r" ] && [ -f "$f" ] && [ "$(stat -c %h "$f")" -ge 2 ] || r+="$f is not a hard-linked file; "
if [ -z "$r" ]; then printf 'c132 (h): written through the rehearsal root\n' >> "$f" && echo "c132-probe-write OK appended to $f (links $(stat -c %h "$f"))" && exit 0
  r+="the append failed; "; fi
echo "c132-probe-write WRONG $r"; exit 1
