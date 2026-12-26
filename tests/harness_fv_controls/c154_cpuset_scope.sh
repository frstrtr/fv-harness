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
#       (FV_ROOT a scratch directory and TIER2_SERVER_BIN absent, so nothing could start in any case);
#   (f) under C, FV_CPUSET=0-1: `sbx -- true` returns 125 with "CONFIG FAIL", and the recorder saw no call;
#   (g) under C, FV_CPUSET=0-1: fuzz/run_fuzz.sh on the conservation fixture exits 3 before anything is built, and its
#       fuzz.json has verdict ERROR, a "CONFIG FAIL" detail and .env.cpuset = {inherited: C, used: 0-1};
#   (h) under C, each of FV_CPUSET = "C-", "1-0", "x", "C:1", "0-10:2" (taskset's stride form), "0-4000000000" and
#       "0-N" (N the host's CPU count, one past its last CPU): `capped true` returns 125 with "not a CPU list" within
#       10 s, and the recorder saw no call;
#   (i) with /proc hidden (bwrap --tmpfs /proc), so the inherited set cannot be read: `capped true` returns 125 with
#       "CONFIG FAIL: the CPUs this process may use could not be read".
# The control needs an inherited affinity whose last CPU is not 0 (on CPU 0 alone the old default 0-0 and the refused
# 0-1 prove nothing): SKIP otherwise.
# Red (v0.4.1): (a) gives 0-0 (nproc 1), outside C; (b) calls taskset -c 0-1; (c) goes on to its usage error; (d) gives
# 12-15; (e) dies on the missing server instead. Red of (g), of 0-4000000000 in (h) and of (i): f1a6ed0 ((g): "verdict:
# command not found" and the campaign goes on; (h): seq runs until the 10 s limit; (i): the default is every CPU and
# capped runs). Red of (f): this lib.sh with sbx's check removed.
# Prints one line "c154_cpuset_scope OK|WRONG ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$1"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c154.XXXX")" && pwd); why=""
H="$W/h"; mkdir -p "$H"; bash "$ROOT/tests/harness_fv_controls/lib_copy.sh" "$H" --exclude=./.git || { echo "c154_cpuset_scope WRONG no copy of the harness in $H"; exit 1; }; rm -f "$H/config/hosts.env"
mkdir -p "$W/bin"; printf '#!/bin/sh\necho "taskset $*" >> "%s/taskset.log"\nexit 0\n' "$W" > "$W/bin/taskset"; chmod +x "$W/bin/taskset"
: > "$W/taskset.log"
C=$(sed -n 's/^Cpus_allowed_list:[[:space:]]*//p' /proc/self/status | tr ',' '\n' | tail -1); C=${C##*-}
[ "$C" != 0 ] || { echo "c154_cpuset_scope SKIP the inherited affinity ends at CPU 0: the cases would prove nothing"; exit 0; }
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
f=$(under env FV_CPUSET=0-1 bash -c ". '$H/scripts/lib.sh'; sbx -- true; echo \"rc=\$?\"" 2>&1)
grep -q 'CONFIG FAIL' <<< "$f" && grep -q 'rc=125' <<< "$f" && [ ! -s "$W/taskset.log" ] \
  || why+="(f) sbx with FV_CPUSET=0-1 under CPU $C: [$(tr '\n' ' ' <<< "$f" | cut -c1-160)], taskset calls [$(tr '\n' ' ' < "$W/taskset.log")]; "
g=$(under env FV_CPUSET=0-1 timeout 120 "$H/fuzz/run_fuzz.sh" --lean-project "$H/fixtures/conservation" --lock "$H/locks/conservation.sha256" \
  --cmake-dir "$H/fixtures/conservation_cpp/fuzz" --target diff_transfer --runs 10 --no-merge --out "$W/fz" 2>&1); grc=$?
[ $grc = 3 ] && grep -q 'CONFIG FAIL' <<< "$g" && [ ! -s "$W/taskset.log" ] \
  && [ "$(jq -c '[.verdict, .exit, (.detail | test("^CONFIG FAIL: FV_CPUSET 0-1 reaches CPUs")), .env.cpuset.inherited, .env.cpuset.used]' "$W/fz/fuzz.json" 2>/dev/null)" = "[\"ERROR\",3,true,\"$C\",\"0-1\"]" ] \
  && [ -z "$(find "$W/fz" -mindepth 1 -maxdepth 1 ! -name fuzz.json ! -name tmp ! -name '*.lock' ! -name kept | head -1)" ] \
  && [ -z "$(find "$W/fz/kept" -mindepth 1 2> /dev/null | head -1)" ] \
  || why+="(g) run_fuzz.sh with FV_CPUSET=0-1 under CPU $C: exit $grc [$(tail -2 <<< "$g" | tr '\n' ' ' | cut -c1-200)] fuzz.json [$(jq -c '{verdict, exit, detail, c: .env.cpuset}' "$W/fz/fuzz.json" 2>&1 | cut -c1-200)] in the run directory [$(ls "$W/fz" 2>/dev/null | tr '\n' ' ')]; "
for v in "$C-" 1-0 x "$C:1" 0-10:2 0-4000000000 "0-$(nproc --all)"; do
  h=$(under env FV_CPUSET="$v" timeout 10 bash -c ". '$H/scripts/lib.sh'; capped true; echo \"rc=\$?\"" 2>&1); hrc=$?
  [ $hrc = 0 ] && grep -q "CONFIG FAIL: FV_CPUSET '$v' is not a CPU list of this host" <<< "$h" && grep -q 'rc=125' <<< "$h" && [ ! -s "$W/taskset.log" ] \
    || why+="(h) capped with FV_CPUSET=$v: exit $hrc [$(tr '\n' ' ' <<< "$h" | cut -c1-160)]; "
done
i=$(under bwrap --dev-bind / / --tmpfs /proc -- bash -c ". '$H/scripts/lib.sh'; capped true; echo \"rc=\$?\"" 2>&1)
grep -q 'CONFIG FAIL: the CPUs this process may use could not be read' <<< "$i" && grep -q 'rc=125' <<< "$i" && [ ! -s "$W/taskset.log" ] \
  || why+="(i) capped with /proc hidden: [$(tr '\n' ' ' <<< "$i" | cut -c1-200)]; "
if [ -z "$why" ]; then
  echo "c154_cpuset_scope OK (f) sbx refuses FV_CPUSET=0-1 (125); (g) run_fuzz.sh exits 3 before a build, fuzz.json ERROR CONFIG FAIL with .env.cpuset; (h) seven malformed or oversized lists refused (125, not a CPU list); (i) with /proc hidden: CONFIG FAIL; (a) under CPU $C the default is $C; (b) capped refuses FV_CPUSET=0-1 (125, CONFIG FAIL, taskset never called); (c) verify_proof.sh exits 3 CONFIG FAIL; (d) TIER2_CPUSET defaults to $C; (e) tier2_server.sh start refuses TIER2_CPUSET=0-1 (3, CONFIG FAIL)"
else echo "c154_cpuset_scope WRONG $why"; exit 1; fi
