#!/usr/bin/env bash
# without-docker-group.sh CMD ARGS... — runs CMD as the calling user without the docker group.
# For the hosted CI runner, whose user is in that group; the gate account must not be (docs/USAGE.md A1; controls c171
# (d) and c172 (f)). The same uid and gid, every other group kept, the same directory. sudo resets the environment, so
# the variables listed below are passed on by name, those that are set, and nothing else (no SUDO_* name). No
# no_new_privs: the audit needs sudo for its network namespace. CMD's exit status is the script's.
set -euo pipefail
[ $# -gt 0 ] || { echo "usage: without-docker-group.sh CMD ARGS..." >&2; exit 2; }
d=$(getent group docker | cut -d: -f3 || true)
groups=""
for g in $(id -G); do [ "$g" = "$d" ] || groups+="${groups:+,}$g"; done
[ -n "$groups" ] || { echo "without-docker-group.sh: no group is left" >&2; exit 2; }
vars=()
for n in PATH HOME USER LOGNAME SHELL LANG LC_ALL TERM TMPDIR XDG_RUNTIME_DIR DBUS_SESSION_BUS_ADDRESS \
         CI GITHUB_ACTIONS RUNNER_TEMP FV_ROOT; do
  [ -z "${!n+set}" ] || vars+=("$n=${!n}")
done
exec sudo -n setpriv --reuid="$(id -u)" --regid="$(id -g)" --groups="$groups" -- env -i "${vars[@]}" "$@"
