# lib_unpinned.sh — sourced by the controls that run a CHANGED binding (another fv.toml, an edited binding, a --cmake-arg, extra
# files) under a shipped spec. The shipped locks sign their bindings (spec/coupling.pins), so such a run is BLOCKED before any
# build (control c174), and the control would test that instead of its own question. unpinned_specs gives it the same spec
# without the pin file:
#   unpinned_specs DIR NAME=PROJECT...   for each NAME, DIR/NAME/lean is PROJECT without .lake and spec/coupling.pins, locked to
#                                        DIR/NAME/u.sha256; sets UP_ENV, the environment every run with them must carry.
#   up_lean NAME, up_lock NAME           print DIR/NAME/lean and DIR/NAME/u.sha256 (DIR of the last unpinned_specs call).
# On the c5d pattern: the locks are signed by one key made in a mktemp directory inside DIR and shredded right after signing (by
# an EXIT trap too); it is trusted only through DIR/pins.txt (FV_SIGNER_PINS, pin name "u") and the allowed_signers beside each
# lock, never through config/ or locks/; and every run carries the test hook FV_TEST_HOOK_EPHEMERAL_KEY, recorded in fuzz.json
# test_hooks (FV_SIGNER_PINS in env.overrides), so that CLOSE refuses it and no such run is countable.
# UP_KEEP=" NAME ... ": these keep their spec/coupling.pins, which is locked and signed with the rest (a control that writes its own).
# The specs are made once per DIR, all in one call. A failure prints a line on stderr and returns 1; UP_ENV is then empty.
UP_DIR=""; UP_ENV=()
up_lean() { printf '%s\n' "$UP_DIR/$1/lean"; }
up_lock() { printf '%s\n' "$UP_DIR/$1/u.sha256"; }
unpinned_specs() {
  local d="$1" kv n p k prev fp="" ok=1; shift; UP_DIR=""; UP_ENV=()
  if [ ! -f "$d/pins.txt" ]; then
    rm -rf -- "${d:?}" && mkdir -p "$d" || { echo "unpinned_specs: $d cannot be made" >&2; return 1; }
    for kv in "$@"; do
      n=${kv%%=*}; p=${kv#*=}
      [[ "$n" =~ ^[a-z0-9-]+$ ]] && [ -d "$p" ] && mkdir "$d/$n" && cp -r "$p" "$d/$n/lean" && rm -rf -- "$d/$n/lean/.lake" && { [[ "${UP_KEEP:-}" == *" $n "* ]] || rm -f -- "$d/$n/lean/spec/coupling.pins"; } \
        && "$ROOT/scripts/spec_lock.sh" lock "$d/$n/lean" "$d/$n/u.sha256" > /dev/null 2>&1 || { echo "unpinned_specs: $n: the copy or its lock failed" >&2; return 1; }
    done
    k=$(mktemp -d "$d/key.XXXX") && chmod 700 "$k" || return 1
    prev=$(trap -p EXIT)   # the caller's own EXIT trap, put back below
    trap 'find "'"$k"'" -type f -exec shred -u {} + 2>/dev/null; rm -rf -- "'"$k"'"' EXIT
    if ssh-keygen -q -t ed25519 -N "" -C "unpinned specs: ephemeral control key" -f "$k/key" > /dev/null; then
      ok=0; fp=$(ssh-keygen -lf "$k/key.pub" | awk '{print $2}')
      for kv in "$@"; do
        n=${kv%%=*}
        ssh-keygen -q -Y sign -f "$k/key" -n fv-spec-lock "$d/$n/u.sha256" > /dev/null 2>&1 || ok=1
        printf 'unpinned namespaces="fv-spec-lock" %s\n' "$(cut -d' ' -f1,2 "$k/key.pub")" > "$d/$n/u.allowed_signers"
      done
    fi
    find "$k" -type f -exec shred -u {} + 2>/dev/null; rm -rf -- "$k"; trap - EXIT; [ -z "$prev" ] || eval "$prev"
    [ $ok -eq 0 ] && [ ! -e "$k" ] && [ -n "$fp" ] || { echo "unpinned_specs: the locks could not be signed" >&2; return 1; }
    printf 'u %s unpinned specs: ephemeral control key\n' "$fp" > "$d/pins.txt"
  fi
  for kv in "$@"; do [ -f "$d/${kv%%=*}/u.sha256.sig" ] || { echo "unpinned_specs: ${kv%%=*} was not made in $d" >&2; return 1; }; done
  UP_DIR="$d"; UP_ENV=(FV_TEST_HOOK_EPHEMERAL_KEY=unpinned FV_SIGNER_PINS="$d/pins.txt")
}
