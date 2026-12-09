#!/usr/bin/env bash
# c154_cpuset_scope.sh OUTDIR — control c154: the CPU cap stays inside the caller's affinity. Value-only: every case
# runs with a recording `taskset` first on PATH that logs its arguments and executes nothing, so no process of the
# control ever runs outside the CPUs it was given. The one real taskset narrows the control to the last CPU it
# inherited (C). config/hosts.env is moved aside in a copy of the harness, so only pins.env's default applies.
#   (a) under C, FV_CPUSET unset: lib.sh gives FV_CPUSET = FV_CPUSET_INHERITED = C;
#   (b) under C, FV_CPUSET=0-1 exported: `capped true` returns 125 with "CONFIG FAIL", and the recorder saw no call;
#   (c) under C, FV_CPUSET=0-1 exported: verify_proof.sh exits 3 with "CONFIG FAIL" before reading its arguments;
#   (d) under C, TIER2_CPUSET unset: config/tier2.env gives TIER2_CPUSET = C;
#   (e) under C, TIER2_CPUSET=0-1: prover/tier2_server.sh start exits 3 with "CONFIG FAIL" before anything else
#       (FV_ROOT a scratch directory and TIER2_SERVER_BIN absent, so nothing could start in any case).
# Red (v0.4.1): (a) gives 0-0 (nproc 1), outside C; (b) calls taskset -c 0-1; (c) goes on to its usage error; (d) gives
# 12-15; (e) dies on the missing server instead.
# Prints one line "c154_cpuset_scope OK|WRONG ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$1"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c154.XXXX")" && pwd); why=""
H="$W/h"; mkdir -p "$H"; (cd "$ROOT" && tar -c --exclude=./.git .) | tar -x -C "$H"; rm -f "$H/config/hosts.env"
mkdir -p "$W/bin"; printf '#!/bin/sh\necho "taskset $*" >> "%s/taskset.log"\nexit 0\n' "$W" > "$W/bin/taskset"; chmod +x "$W/bin/taskset"
: > "$W/taskset.log"
C=$(sed -n 's/^Cpus_allowed_list:[[:space:]]*//p' /proc/self/status | tr ',' '\n' | tail -1); C=${C##*-}
under() { /usr/bin/taskset -c "$C" env -u FV_CPUSET -u FV_CPUSET_INHERITED -u TIER2_CPUSET PATH="$W/bin:$PATH" "$@"; }
a=$(under bash -c ". '$H/scripts/lib.sh'; echo \"\$FV_CPUSET \${FV_CPUSET_INHERITED:-unset}\"" 2>&1)
[ "$a" = "$C $C" ] || why+="(a) under CPU $C, FV_CPUSET unset: [$a] (want \"$C $C\"); "
b=$(under env FV_CPUSET=0-1 bash -c ". '$H/scripts/lib.sh'; capped true; echo \"rc=\$?\"" 2>&1)
grep -q 'CONFIG FAIL' <<< "$b" && grep -q 'rc=125' <<< "$b" && [ ! -s "$W/taskset.log" ] \
  || why+="(b) capped with FV_CPUSET=0-1 under CPU $C: [$(tr '\n' ' ' <<< "$b" | cut -c1-160)], taskset calls [$(tr '\n' ' ' < "$W/taskset.log")]; "
c=$(under env FV_CPUSET=0-1 bash "$H/scripts/verify_proof.sh" 2>&1); crc=$?
[ $crc = 3 ] && grep -q 'CONFIG FAIL' <<< "$c" || why+="(c) verify_proof.sh with FV_CPUSET=0-1 under CPU $C: exit $crc [$(tr '\n' ' ' <<< "$c" | cut -c1-160)]; "
d=$(under bash -c ". '$H/scripts/lib.sh'; . '$H/config/tier2.env'; echo \"\$TIER2_CPUSET\"" 2>&1)
[ "$d" = "$C" ] || why+="(d) under CPU $C, TIER2_CPUSET unset: [$d] (want $C); "
mkdir -p "$W/root"
e=$(under env FV_ROOT="$W/root" TIER2_CPUSET=0-1 TIER2_SERVER_BIN="$W/absent" bash "$H/prover/tier2_server.sh" start fast 2>&1); erc=$?
[ $erc = 3 ] && grep -q 'CONFIG FAIL: TIER2_CPUSET 0-1' <<< "$e" && [ ! -s "$W/taskset.log" ] \
  || why+="(e) tier2_server.sh start with TIER2_CPUSET=0-1: exit $erc [$(tr '\n' ' ' <<< "$e" | cut -c1-160)]; "
if [ -z "$why" ]; then
  echo "c154_cpuset_scope OK (a) under CPU $C the default is $C; (b) capped refuses FV_CPUSET=0-1 (125, CONFIG FAIL, taskset never called); (c) verify_proof.sh exits 3 CONFIG FAIL; (d) TIER2_CPUSET defaults to $C; (e) tier2_server.sh start refuses TIER2_CPUSET=0-1 (3, CONFIG FAIL)"
else echo "c154_cpuset_scope WRONG $why"; exit 1; fi
