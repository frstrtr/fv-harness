# Shared helpers for the verification gate. Sourced, not executed.
# shellcheck shell=bash

FV_HARNESS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../config/pins.env
. "$FV_HARNESS_DIR/config/pins.env"

die() { echo "error: $*" >&2; exit 3; }
note() { echo "[$(date +%H:%M:%S)] $*"; }

# Paths of a project that belong to the agent. Everything else is locked.
FV_SOLUTION_REL="spec/solution"

# The CPU cap must lie within the CPUs this process inherited (config/pins.env): taskset could otherwise move the work
# onto CPUs the caller was not given. cpus_expand LIST: one CPU number per line ("" for a malformed list). A list is
# numbers and ranges a-b of at most 6 digits, every number below the host's CPU count (nproc --all), checked for
# the whole list before anything is expanded: 0-4000000000 is refused at once, never expanded. taskset's stride form
# (0-10:2) is not accepted.
cpus_expand() {
  local part a b n
  [[ "$1" =~ ^[0-9]{1,6}(-[0-9]{1,6})?(,[0-9]{1,6}(-[0-9]{1,6})?)*$ ]] || return 1
  n=$(nproc --all 2>/dev/null) && [[ "$n" =~ ^[0-9]+$ ]] || return 1
  for part in ${1//,/ }; do
    a=$((10#${part%-*})); b=$((10#${part#*-})); [ "$a" -le "$b" ] && [ "$b" -lt "$n" ] || return 1
  done
  for part in ${1//,/ }; do seq "$((10#${part%-*}))" "$((10#${part#*-}))"; done
}
cpuset_why() { # cpuset_why [LIST NAME]: nothing if LIST (default FV_CPUSET) is a well-formed subset of
  # FV_CPUSET_INHERITED, else why not
  local list="${1-$FV_CPUSET}" name="${2:-FV_CPUSET}" want have extra
  [ -n "$FV_CPUSET_INHERITED" ] || { echo "the CPUs this process may use could not be read (Cpus_allowed_list in /proc/self/status)"; return; }
  want=$(cpus_expand "$list") || { echo "$name '$list' is not a CPU list of this host ($(nproc --all 2>/dev/null) CPUs)"; return; }
  have=$(cpus_expand "$FV_CPUSET_INHERITED") || { echo "the inherited CPU set '$FV_CPUSET_INHERITED' is not a CPU list"; return; }
  extra=$(comm -23 <(sort -u <<< "$want") <(sort -u <<< "$have") | sort -n | paste -sd, -)
  [ -z "$extra" ] || echo "$name $list reaches CPUs $extra outside the inherited affinity $FV_CPUSET_INHERITED"
}

# Run a command at the configured CPU and priority caps; never on a CPU outside the inherited set.
capped() {
  local w; w=$(cpuset_why); [ -z "$w" ] || { echo "CONFIG FAIL: $w" >&2; return 125; }
  taskset -c "$FV_CPUSET" nice -n "$FV_NICE" "$@"
}
# The same caps inside a fresh network namespace: builds, package managers, toolchain auto-downloads and
# telemetry have no network interface but lo, whatever their environment says. The file system is shared
# (--dev-bind / /), so host Unix sockets stay reachable. Not for a command that enters a namespace itself
# (bwrap cannot nest on the gate host).
capped_off() { capped bwrap --dev-bind / / --unshare-net -- "$@"; }
# cargo_home_binds RUST_HOME RUN_CARGO_HOME: sets CARGO_BINDS, bwrap arguments under which CARGO_HOME keeps its pinned
# path (RUST_HOME/cargo: the paths cargo hands rustc, and so the build, are unchanged) while cargo's own writable files
# (the cache tracker .global-cache with its SQLite journal, the .package-cache locks) land in RUN_CARGO_HOME. The
# registry, cargo's bin and RUSTUP_HOME are bound back read-only: a write into the pinned toolchain tree fails instead
# of happening through it (and through every hard-linked copy of it).
# Every bind is at the resolved path (bwrap cannot make a mount point through a symbolic link; a FV_ROOT or
# FV_RUST_HOME reached through one works). cargo's own config files (config, config.toml) are copied into the run's
# directory, so cargo reads the same configuration; a git/ directory (git dependencies) is bound back read-only like the
# registry. A failure leaves CARGO_BINDS empty and returns 1: the caller then does not build.
cargo_home_binds() { local rh="$1" ch="$2" f c r b u g; CARGO_BINDS=()
  c=$(realpath -e -- "$rh/cargo") && r=$(realpath -e -- "$rh/cargo/registry") && b=$(realpath -e -- "$rh/cargo/bin") \
    && u=$(realpath -e -- "$rh/rustup") || return 1
  mkdir -p "$ch/registry" "$ch/bin" && ch=$(realpath -e -- "$ch") || return 1
  for f in .crates.toml .crates2.json env config config.toml; do [ ! -f "$c/$f" ] || cp -p -- "$c/$f" "$ch/$f" || return 1; done
  local binds=(--bind "$ch" "$c" --ro-bind "$r" "$c/registry" --ro-bind "$b" "$c/bin" --ro-bind "$u" "$u")
  if [ -e "$c/git" ]; then g=$(realpath -e -- "$c/git") && mkdir -p "$ch/git" || return 1; binds+=(--ro-bind "$g" "$c/git"); fi
  CARGO_BINDS=("${binds[@]}"); }

# sbx [--rw DIR] [--ro PATH] [--chdir DIR] [--env NAME VALUE] [--share-net] -- CMD ARGS...
# Unprivileged bwrap jail: whole filesystem read-only, home/tmp masked, no network, no
# namespaces shared, the Lean toolchain bound back read-only. Only --rw paths are writable.
# Always runs at the CPU and priority caps.
sbx() {
  local a=(--unshare-all --die-with-parent --new-session
           --ro-bind / /
           --tmpfs /home --tmpfs /root --tmpfs /tmp --tmpfs /run/user
           --dev /dev --proc /proc
           --dir /tmp/home
           --ro-bind "$LEAN_TC" "$LEAN_TC"
           --clearenv
           --setenv HOME /tmp/home
           --setenv PATH "$LEAN_TC/bin:/usr/bin:/bin"
           --setenv LEAN_ABORT_ON_PANIC 1)
  while [ $# -gt 0 ] && [ "$1" != "--" ]; do
    case "$1" in
      --rw) a+=(--bind "$2" "$2"); shift 2 ;;
      --ro) a+=(--ro-bind "$2" "$2"); shift 2 ;;
      --chdir) a+=(--chdir "$2"); shift 2 ;;
      --env) a+=(--setenv "$2" "$3"); shift 3 ;;
      --share-net) a+=(--share-net); shift ;;   # synthesis only (Tier-2 endpoint); never the gate
      *) die "sbx: unknown option $1" ;;
    esac
  done
  [ "${1:-}" = "--" ] || die "sbx: missing --"
  shift
  local w; w=$(cpuset_why); [ -z "$w" ] || { echo "CONFIG FAIL: $w" >&2; return 125; }
  taskset -c "$FV_CPUSET" nice -n "$FV_NICE" bwrap "${a[@]}" -- "$@"
}

# Stage bookkeeping: each stage writes $RUN/stages/<name>.status (PASS|FAIL|ERROR|SKIP) and
# <name>.log.
stage_set() { printf '%s\n' "$2" > "$RUN/stages/$1.status"; }
stage_get() { cat "$RUN/stages/$1.status" 2>/dev/null || echo "MISSING"; }

json_names() { # json_names FILE KEY -> one name per line (missing key = nothing)
  jq -r --arg k "$2" '(.[$k] // [])[]' "$1"
}
