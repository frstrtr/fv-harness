#!/usr/bin/env bash
# c171_sbx_run_var.sh OUTDIR — control c171: the harness's bwrap jail (scripts/lib.sh sbx) shows no host Unix socket.
# A read-only bind does not stop connect() on a Unix socket, so a socket the jail can see is one its code can talk to
# (a container daemon's socket under /run, for a user in its group, is control of the host). Nothing here connects to
# any socket: the cases only list and test paths.
#   (p) precondition: the host has at least one Unix socket under /run or /var (SKIP otherwise: nothing to hide);
#   (a) `sbx -- find / -type s` (all of the jail's file system but /proc, /sys and /dev) lists no socket, and /run/docker.sock, /var/run/docker.sock and
#       /run/dbus/system_bus_socket do not exist in the jail;
#   (b) the same with --share-net (the synthesis form), and when /etc/resolv.conf resolves under /run or /var on the
#       host, the jail can read /etc/resolv.conf (its target bound back alone);
#   (c) the jail still runs the toolchain: `sbx -- lean --version` prints the pinned version line.
#   (d) the jailed process, read from the host's /proc: NoNewPrivs 1, and no docker group in its Groups. No red can
#       be built for (d): bwrap always sets no_new_privs, and the group is the caller's.
# Red (sbx before this fix): sbx masks /run/user only: (a) and (b) list the host's sockets.
# Prints one line "c171_sbx_run_var OK|WRONG|SKIP ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:?usage: c171_sbx_run_var.sh OUTDIR}"; mkdir -p "$OUT"; why=""
L="$ROOT/scripts/lib.sh"
hs=$(find /run /var -type s 2>/dev/null | wc -l)
[ "$hs" -gt 0 ] || { echo "c171_sbx_run_var SKIP (p) the host has no Unix socket under /run or /var"; exit 0; }
jail() { bash -c ". '$L'; sbx $1 -- $2" 2>&1; }
for m in "" "--share-net"; do
  tag=$([ -z "$m" ] && echo a || echo b)
  s=$(jail "$m" "find / \\( -path /proc -o -path /sys -o -path /dev \\) -prune -o -type s -print" | grep -v "^find: .*: Permission denied$")   # what the jail cannot read is not a finding
  [ -z "$s" ] || why+="($tag) sockets in the jail: $(wc -l <<< "$s") [$(head -4 <<< "$s" | tr '\n' ' ' | cut -c1-200)]; "
  for p in /run/docker.sock /var/run/docker.sock /run/dbus/system_bus_socket; do
    t=$(jail "$m" "test -e $p && echo present")
    [ "$t" != present ] || why+="($tag) $p present in the jail; "
  done
done
rv=$(realpath -e /etc/resolv.conf 2>/dev/null || true); rvn="no"
case "$rv" in /run/*|/var/*) rvn="yes"
  r=$(jail "--share-net" "head -c 1 /etc/resolv.conf > /dev/null && echo readable")
  [ "$r" = readable ] || why+="(b) /etc/resolv.conf ($rv) not readable with --share-net [$(cut -c1-120 <<< "$r")]; " ;;
esac
# The jailed process's credentials as the HOST sees them (/proc/PID/status of a `sleep` inside the jail; inside the
# jail's user namespace a group it holds but cannot map shows as 65534, so `id -G` there proves nothing): NoNewPrivs
# must be 1 (no setuid program, sudo included, gains anything) and Groups must not hold the docker group's gid (bwrap
# keeps the caller's supplementary groups; a docker group is control of the host through its socket).
dgid=$(getent group docker 2>/dev/null | cut -d: -f3)
jail_creds() { # jail_creds TAG COMMAND-PREFIX...: run PREFIX sleep 30 in the background, judge the sleep's status
  local tag="$1" bp p q s="" k; shift
  "$@" sleep 30 > /dev/null 2>&1 & bp=$!
  for k in $(seq 100); do
    for p in $(pgrep -x sleep); do q=$p
      while [ -n "$q" ] && [ "$q" -gt 1 ]; do [ "$q" = "$bp" ] && { s=$p; break 2; }; q=$(awk '/^PPid:/{print $2}' "/proc/$q/status" 2>/dev/null); done
    done; [ -n "$s" ] && break; sleep 0.1
  done
  if [ -z "$s" ]; then why+="($tag) the jailed sleep was not found; "
  else
    local nnp grp; nnp=$(awk '/^NoNewPrivs:/{print $2}' "/proc/$s/status"); grp=$(awk '/^Groups:/{$1=""; print}' "/proc/$s/status")
    [ "$nnp" = 1 ] || why+="($tag) NoNewPrivs in the jail is '$nnp', not 1; "
    [ -z "$dgid" ] || ! grep -qw -- "$dgid" <<< "$grp" || why+="($tag) the jail holds the docker group ($dgid) [Groups:$grp]; "
    kill "$s" 2>/dev/null
  fi
  kill "$bp" 2>/dev/null; wait "$bp" 2>/dev/null; }
jail_creds d bash -c ". '$L'; sbx -- \"\$@\"" _
v=$(jail "" "lean --version")
grep -q '^Lean (version ' <<< "$v" || why+="(c) lean --version in the jail: [$(head -2 <<< "$v" | tr '\n' ' ' | cut -c1-160)]; "
if [ -z "$why" ]; then
  echo "c171_sbx_run_var OK (a) sbx shows no socket anywhere (the host has $hs under /run and /var), no docker or dbus socket; (b) the same with --share-net (resolver under /run bound back: $rvn); (c) the toolchain runs; (d) NoNewPrivs 1, no docker group${dgid:+ ($dgid)} in the jail"
else
  echo "c171_sbx_run_var WRONG $why"; exit 1
fi
