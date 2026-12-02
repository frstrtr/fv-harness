#!/bin/bash -p
# bash -p (no BASH_ENV, ENV, SHELLOPTS or exported functions); TMOUT, FUNCNEST and POSIXLY_CORRECT unset, posix mode off.
unset -v TMOUT FUNCNEST POSIXLY_CORRECT; set +o posix
# disk_guard.sh start | check | watch PID MARKER — free space on the filesystem of FV_ROOT, for a full evidence run and
# the gate. A run on a full disk loses writes (artifacts, corpus, logs) and is never countable.
#   start          exit 0 iff at least FV_DISK_START_GB (default 30) GiB are free; else print why and exit 2;
#   check          exit 0 iff at least FV_DISK_FLOOR_GB (default 10) GiB are free; else print why and exit 2;
#   watch PID M    every FV_DISK_INTERVAL_S (default 30) seconds while PID lives: below the floor, write marker M
#                  ("not countable: ..."), stop PID's whole process tree (TERM, then KILL) and exit 2.
# Test hooks (controls only; every caller records FV_TEST_HOOK_*): FV_TEST_HOOK_FREE_KB=N reports N KiB free;
# FV_TEST_HOOK_FREE_KB_FILE=F reads that number from F at each check (so a control can lower it mid-run).
set -uo pipefail
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"
free_kb() {
  if [ -n "${FV_TEST_HOOK_FREE_KB_FILE:-}" ]; then   # one value per check: the first line, consumed while others follow
    head -1 "$FV_TEST_HOOK_FREE_KB_FILE" 2>/dev/null || echo 0
    [ "$(wc -l < "$FV_TEST_HOOK_FREE_KB_FILE" 2>/dev/null || echo 0)" -le 1 ] || sed -i 1d "$FV_TEST_HOOK_FREE_KB_FILE"
  elif [ -n "${FV_TEST_HOOK_FREE_KB:-}" ]; then echo "$FV_TEST_HOOK_FREE_KB"
  else df -Pk "$FV_ROOT" 2>/dev/null | awk 'NR == 2 { print $4 }'; fi
}
need() { # need GIB: exit 0 iff at least GIB GiB are free (GIB a whole number from 1 with no leading zero, else the guard
  # refuses: a floor of 0 would switch the check off, and a leading zero would be read as octal). Base 10 throughout.
  [[ "$1" =~ ^[1-9][0-9]{0,5}$ ]] || { echo "disk guard: the floor '$1' GiB is not a whole number from 1"; return 2; }
  local f; f=$(free_kb); [[ "$f" =~ ^[0-9]{1,18}$ ]] || { echo "disk guard: cannot read the free space of $FV_ROOT"; return 2; }
  [ $(( 10#$f )) -ge $(( 10#$1 * 1048576 )) ] \
    || { echo "disk guard: $(( 10#$f / 1048576 )) GiB free on the filesystem of $FV_ROOT, below $1 GiB"; return 2; }
}
tree_pids() { local p; for p in $(ps -o pid= --ppid "$1" 2>/dev/null); do [ "$p" = "$$" ] && continue; tree_pids "$p"; echo "$p"; done; }
case "${1:-}" in
  start) need "${FV_DISK_START_GB:-30}" ;;
  check) need "${FV_DISK_FLOOR_GB:-10}" ;;
  watch)
    pid="${2:?}"; mark="${3:?}"
    iv="${FV_DISK_INTERVAL_S:-30}"
    { [[ "$iv" =~ ^[1-9][0-9]{0,3}$ ]] && [ "$iv" -le 600 ]; } \
      || { echo "not countable: disk guard: the interval '$iv' s is not a whole number from 1 to 600" > "$mark"; exit 2; }
    while kill -0 "$pid" 2>/dev/null; do
      if ! why=$(need "${FV_DISK_FLOOR_GB:-10}"); then
        echo "not countable: $why (stopped at $(date -Is))" > "$mark"
        pids="$(tree_pids "$pid") $pid"; kill -TERM $pids 2>/dev/null; sleep 5; kill -KILL $pids 2>/dev/null
        exit 2
      fi
      sleep "$iv"
    done ;;
  *) echo "usage: $0 start | check | watch PID MARKER" >&2; exit 3 ;;
esac
