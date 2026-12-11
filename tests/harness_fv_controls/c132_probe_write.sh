#!/usr/bin/env bash
# c132_probe_write.sh — the one-line suite of control c132 (h), (i), (j): inside a pre-sign rehearsal whose only
# hard-linked tree is c132's scratch tree (FV_REHEARSAL_LINK_DIRS), through the rehearsal's hard link to its file f:
#   FV_C132_PROBE_MODE=append  (h) append a line (size and mtime change);
#   FV_C132_PROBE_MODE=restore (i) rewrite one byte in place, same size, then set the mtime back (ctime only, content
#                                  different);
#   FV_C132_PROBE_MODE=link    (j) make a second hard link beside it in the rehearsal root and remove it (ctime and link
#                                  count only, content equal: what a suite step's cp -al of a toolchain does).
# Prints "c132-probe-write OK|WRONG ...".
set -uo pipefail
d="${FV_REHEARSAL_LINK_DIRS:-}"; m="${FV_C132_PROBE_MODE:-append}"; r=""
[ -n "${FV_TEST_HOOK_REHEARSAL_KEY:-}" ] || r+="no hook; "
case "$FV_ROOT" in */presign-rehearsal.*/root) ;; *) r+="FV_ROOT $FV_ROOT is not the rehearsal's; " ;; esac
case "$d" in c132-scratch.*) ;; *) r+="the linked tree '$d' is not c132's scratch tree; " ;; esac
f="$FV_ROOT/$d/f"
[ -z "$r" ] && [ -f "$f" ] && [ "$(stat -c %h "$f")" -ge 2 ] || r+="$f is not a hard-linked file; "
if [ -z "$r" ]; then
  case "$m" in
    append) printf 'c132 (h): written through the rehearsal root\n' >> "$f" || r+="the append failed; " ;;
    restore) python3 -I -c 'import os, sys
p = sys.argv[1]; st = os.stat(p)
with open(p, "r+b") as h: b = h.read(1); h.seek(0); h.write(b"C" if b != b"C" else b"D")
os.utime(p, ns=(st.st_atime_ns, st.st_mtime_ns))' "$f" || r+="the in-place write failed; " ;;
    link) ln -- "$f" "$f.c132-extra" && rm -f -- "$f.c132-extra" || r+="the extra link could not be made and removed; " ;;
    *) r+="unknown FV_C132_PROBE_MODE $m; " ;;
  esac
fi
if [ -z "$r" ]; then echo "c132-probe-write OK $m on $f (links $(stat -c %h "$f"))"; exit 0; fi
echo "c132-probe-write WRONG $r"; exit 1
