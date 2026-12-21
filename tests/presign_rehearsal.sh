#!/bin/bash -p
# presign_rehearsal.sh — the pre-sign rehearsal: the full acceptance suite (and its reds) on the final specs before the
# owner signs them, with the 9 locks signed by a ONE-TIME rehearsal key, so that the owner signs only what has already
# run green. NOTHING FROM A REHEARSAL IS COUNTABLE.
#
#   tests/presign_rehearsal.sh [SUITE_SCRIPT...]     on the gate host, from a clean deployment (or checkout) of the commit
#
# Conditions (all mandatory; each is checked by this runner or by the harness, and reported at the end):
#   1. Its own FV_ROOT copy: R=$FV_ROOT/runs/presign-rehearsal.XXXXXX (mode 700). The harness is a fresh deployment of
#      HEAD (git archive + scripts/deploy_manifest.sh) in R/root/harness; the toolchain trees are hard-linked copies
#      (cp -al, same inodes, so their pinned digests are unchanged; not made read-only, since a mode change would reach
#      the real trees through the shared inodes; instead the runner lists every file of the real trees (inode, size,
#      mode, mtime, owner, group, link count, ctime) after linking and again at the end; a difference in anything but
#      ctime and the link count is WRONG, and one in those alone is settled by content: every tree is hashed after
#      linking (a tree that cannot be hashed then aborts the run, before the key), the affected trees again at the
#      end, equal is unchanged and anything else, a hash that fails included, is WRONG); tasks, work, runs and the
#      lock store are new and empty. Nothing outside R is written, except the scratch
#      of the real harness's record (formal_task.py harness makes and removes FV_ROOT/tmp/harness.XXXXXX).
#      The root (its hard links into the real trees) is removed when the runner ends, however it ends; R keeps the
#      logs and the tree listings (FV_REHEARSAL_KEEP_ROOT=1 keeps the root, on purpose).
#   2. The key is generated in a mktemp mode-700 directory inside R/root, and shredded by an EXIT trap (on success,
#      failure or a signal) right after the 9 locks are signed; the runner then checks that no key file remains.
#   3. It is trusted only via the copy's own config/signer_pins.txt and locks/*.allowed_signers, written in R. The real
#      config/signer_pins.txt and locks/* (sha256 before and after) must be unchanged.
#   4. The rehearsal key must be distinct: its fingerprint is in neither the real config/signer_pins.txt nor any real
#      locks/*.allowed_signers, else the runner aborts before anything runs (and CLOSE refuses it again, guard (f)).
#   5. FV_TEST_HOOK_REHEARSAL_KEY=ID is set in this runner's own environment only. The gate and every campaign record
#      ID ("rehearsal" in verdict.json and fuzz.json); CLOSE then ends in REHEARSED, never CLOSED, writing a bundle
#      whose first key is "rehearsal" and whose closure.md starts "REHEARSAL — NOT COUNTABLE". A record with ID is
#      refused by any CLOSE without the same ID in its own environment, and the reverse (guards (b), (g)).
#   6. The rehearsal's lock signatures and outputs never leave R. scripts/evidence_guard.py refuses rehearsal material
#      in evidence, a PR body or a release copy (guard (e)). R is kept for reading; this runner never removes it.
# Every log line this runner writes starts with "PRESIGN-REHEARSAL " (the evidence guard refuses such lines).
# Controls only (c132): FV_REHEARSAL_DIR=DIR puts R under DIR (same file system as FV_ROOT, for the hard links);
# FV_TEST_HOOK_REHEARSAL_PAUSE=S sleeps S seconds right after the key is made, before any signature (an abort there must
# still leave no key).
set -uo pipefail
H="$(cd "$(dirname "$0")/.." && pwd)"   # the real harness (a deployment or a checkout)
. "$H/scripts/lib.sh"
say() { printf 'PRESIGN-REHEARSAL %s\n' "$*"; }
die() { say "ABORT: $*"; exit 2; }
LOCKS=(conservation:fixtures/conservation risk-limit:examples/risk-limit/lean
       token-faucet:examples/token-faucet-tron-tvm/lean
       wallet-v1r3:examples/wallet-v1r3-ton-tvm/lean wallet-v2r2:examples/wallet-v2r2-ton-tvm/lean
       wallet-v3r2:examples/wallet-v3r2-ton-tvm/lean wallet-v4r2:examples/wallet-v4r2-ton-tvm/lean
       wallet-v5r1:examples/wallet-v5r1-ton-tvm/lean highload-v3:examples/highload-v3-ton-tvm/lean)
# Toolchain trees under FV_ROOT the suite reads (hard-linked); never keys/ or private/. An entry that is a symlink is
# copied as the link: its target (a sibling under FV_ROOT) must be listed too (tron-tvm -> tvm), else the runner stops.
LINK_DIRS=(${FV_REHEARSAL_LINK_DIRS:-bin elan src py uv rust evm tron-tvm tvm ton go-1.27.4 jdk-21.0.13.1+2 kotlinc-2.4.21 node-24.22.3 npm-cache jazzer-0.30.0 jazzer.js-4.0.0 sysroots})
SUITE=("$@"); [ ${#SUITE[@]} -gt 0 ] || SUITE=(tests/harness_fv_controls/run_controls.sh tests/state_machine_rehearsal.sh
  "tests/lang_rehearsal.sh cpp rust python evm tron-tvm ton-v1r3 ton-v2r2 ton-v3r2 ton-v4r2 ton-v5r1 ton-hl3"
  tests/harness_fv_controls/run_fuzz_controls.sh tests/harness_fv_controls/run_lang_controls.sh
  tests/harness_fv_controls/run_classify_controls.sh tests/harness_fv_controls/run_ton_controls.sh)

# --- preconditions: a clean harness; the real trust files recorded -------------------------------------------------
# The linked trees first (they read only FV_ROOT): checked before anything else, so a nested run (control c140 in a
# rehearsal, whose harness copy carries the rehearsal's locks) reaches them too.
for d in keys private; do case " ${LINK_DIRS[*]} " in *" $d "*) die "FV_REHEARSAL_LINK_DIRS names $d" ;; esac; done
for d in "${LINK_DIRS[@]}"; do
  # every entry present is a directory or a symlink accepted below (a regular file would never be listed or hashed)
  [ ! -e "$FV_ROOT/$d" ] || [ -L "$FV_ROOT/$d" ] || [ -d "$FV_ROOT/$d" ] || die "FV_REHEARSAL_LINK_DIRS names $d, which is neither a directory nor a symlink"
  [ -L "$FV_ROOT/$d" ] || continue
  t=$(readlink -- "$FV_ROOT/$d")
  case "$t" in ''|.|..|*/*) die "FV_REHEARSAL_LINK_DIRS: $d is a symlink to '$t', not to a sibling under FV_ROOT" ;; esac
  case " ${LINK_DIRS[*]} " in *" $t "*) ;; *) die "FV_REHEARSAL_LINK_DIRS names $d, a symlink to $t, but not $t: the copy would dangle" ;; esac
  # a symlinked entry is left out of the tree listing and hashes: allowed only when it resolves to a listed entry that
  # is no symlink (whose listing covers it); a chain or a cycle of symlinks is refused
  # a cycle (a -> b -> a, both listed) passes the name check above and ends here
  rd=$(realpath -e -- "$FV_ROOT/$d" 2>/dev/null) || die "FV_REHEARSAL_LINK_DIRS: $d does not resolve (a dangling link or a cycle)"
  cov=""; for e in "${LINK_DIRS[@]}"; do [ -e "$FV_ROOT/$e" ] && [ ! -L "$FV_ROOT/$e" ] && [ "$(realpath -e -- "$FV_ROOT/$e")" = "$rd" ] && cov=$e; done
  [ -n "$cov" ] || die "FV_REHEARSAL_LINK_DIRS names $d, a symlink that resolves to no listed entry that is not a symlink: its tree would go unchecked"
done
hrec=$(python3 -I -B "$H/scripts/formal_task.py" harness) || die "no harness record"
commit=$(jq -r .commit <<< "$hrec"); [ "$(jq -r .dirty <<< "$hrec")" = false ] && [ -n "$commit" ] \
  || die "the harness is not a clean deployment or checkout: $hrec"
# hosts.env is read before pins.env's FV_ROOT default: one that sets FV_ROOT would send the suite to the real root.
[ -f "$H/config/hosts.env" ] && grep -qE '^[[:space:]]*(export[[:space:]]+)?FV_ROOT=' "$H/config/hosts.env" \
  && die "config/hosts.env sets FV_ROOT; the rehearsal needs its own"
real_sums() { (cd "$H" && sha256sum config/signer_pins.txt locks/*) | LC_ALL=C sort -k2; }
BEFORE=$(real_sums)

RD="${FV_REHEARSAL_DIR:-$FV_ROOT/runs}"; mkdir -p "$RD"
R=$(mktemp -d "$RD/presign-rehearsal.XXXXXX") || die "mktemp"; chmod 700 "$R"
ID="rh-$(date +%Y%m%dT%H%M%S)-$(basename "$R" | cut -d. -f2)"
LOG="$R/rehearsal.log"; exec > >(tee -a "$LOG") 2>&1
say "RUN $ID commit $commit root $R"
say "real trust files before: $(sha256sum <<< "$BEFORE" | cut -c1-16) ($(wc -l <<< "$BEFORE") files)"

# --- the FV_ROOT copy ----------------------------------------------------------------------------------------------
RT="$R/root"; mkdir -p "$RT/harness" "$RT/tasks" "$RT/work" "$RT/runs" "$RT/run" "$RT/logs" "$RT/lock-store"
# The root holds hard links into the real toolchain trees: it is removed when the runner ends, however it ends
# (FV_REHEARSAL_KEEP_ROOT=1 keeps it, on purpose), so no retained root keeps a live link a later tool could write
# through. Only the root: R keeps the logs and the tree listings. Directories are made writable first, never a file
# (a chmod of a linked file changes the real inode). The EXIT trap shreds the key first (shred_key, below).
remove_root() { local rr rd rb; rr=$(realpath -e -- "${RT:?}" 2>/dev/null) || return 0
  rd=$(realpath -e -- "${R:?}" 2>/dev/null) && rb=$(realpath -e -- "${RD:?}" 2>/dev/null) || return 1
  # only R/root, R a presign-rehearsal.* directory directly under the rehearsal directory (FV_REHEARSAL_DIR or runs/)
  [ "$rr" = "$rd/root" ] && [ "$(dirname "$rd")" = "$rb" ] && [[ "$(basename "$rd")" == presign-rehearsal.* ]] \
    || { say "WRONG: the root $RT does not resolve to <rehearsal dir>/presign-rehearsal.*/root; not removed"; return 1; }
  find "$rr" -type d ! -perm -u+w -exec chmod u+w -- {} + 2>/dev/null
  rm -rf -- "${rr:?}"; [ ! -e "$rr" ]; }
on_exit() { declare -F shred_key > /dev/null && shred_key; [ "${FV_REHEARSAL_KEEP_ROOT:-0}" = 1 ] || remove_root > /dev/null 2>&1; return 0; }
trap on_exit EXIT; trap 'exit 130' INT TERM HUP
if [ -f "$H/DEPLOYED_COMMIT" ]; then   # a deployment: exactly its manifest's files (clean, checked above)
  (cd "$H" && cut -d' ' -f3- DEPLOYED_MANIFEST.sha256 | tr '\n' '\0' | xargs -0 cp --parents -p -t "$RT/harness" --) || die "copy"
  cp -p "$H/DEPLOYED_COMMIT" "$H/DEPLOYED_MANIFEST.sha256" "$RT/harness/"
else
  git -C "$H" archive "$commit" | tar -x -C "$RT/harness" || die "git archive"
  (cd "$RT/harness" && bash scripts/deploy_manifest.sh "$commit") | sed 's/^/PRESIGN-REHEARSAL /'
fi
[ "$(cd "$RT/harness" && python3 -I -B scripts/formal_task.py harness | jq -r .dirty)" = false ] || die "the copy is not clean"
[ -f "$H/config/hosts.env" ] && cp "$H/config/hosts.env" "$RT/harness/config/hosts.env"   # site data, as a deployment
for d in "${LINK_DIRS[@]}"; do
  [ -e "$FV_ROOT/$d" ] || { say "link: no $FV_ROOT/$d (skipped)"; continue; }
  cp -al "$FV_ROOT/$d" "$RT/$d" || die "cp -al $d"
done
# The TRON-TVM install records its classpath as absolute paths into the real tree; the copy gets its own file (the
# hard link replaced, the real file untouched) naming the same entries under R, so run_fuzz.sh's check that every
# entry lies under the TRON-TVM home holds in R too. The pinned classpath manifest uses home-relative paths.
for d in "${LINK_DIRS[@]}"; do
  f="$RT/$d/framework-test-classpath.txt"; [ ! -L "$RT/$d" ] && [ -f "$f" ] || continue
  real=$(readlink -f "$FV_ROOT/$d"); new="$RT/$d.classpath.$$"
  sed "s|$real/|$RT/$d/|g" "$f" > "$new" && rm -f -- "$f" && mv -- "$new" "$f" || die "classpath copy for $d"
  [ -n "$(tr ':' '\n' < "$f" | grep -v "^$RT/$d/")" ] && die "$d/framework-test-classpath.txt names paths outside $FV_ROOT/$d"
  say "link: $d/framework-test-classpath.txt rewritten for R ($(tr ':' '\n' < "$f" | grep -c .) entries)"
done

# The real toolchain trees, as the suite must leave them: any write through a hard link changes a listed field (inode,
# size, mode, mtime and ctime of every entry; ctime cannot be set back). They are listed under the REAL root: the suite
# runs with FV_ROOT set to the copy, whose entries are the same inodes under other paths. Both listings are kept in R;
# a difference names the paths that differ. Control c132 (d) (nothing written: unchanged) and (h) (a write through a
# hard link: the path named).
# A difference in ctime or the link count alone (another hard link made or removed: a suite step's own cp -al of a
# toolchain, inode, size, mode and mtime all equal) is settled by content: each tree is hashed here (scripts/
# tree_digest.sh) and the affected trees again at the end; equal is unchanged, anything else is WRONG.
REAL_ROOT="$FV_ROOT"
# A symlinked entry (tron-tvm -> tvm) is neither listed nor hashed: its target is in LINK_DIRS too (checked above).
tree_list() { local d; for d in "${LINK_DIRS[@]}"; do [ -e "$REAL_ROOT/$d" ] && [ ! -L "$REAL_ROOT/$d" ] || continue
  find "$REAL_ROOT/$d/" -printf '%p\t%i %s %m %T@ %U %G %n %C@\n' 2>&1; done | LC_ALL=C sort > "$1"; }
# tree_hash TREE...: "TREE DIGEST" per tree; a tree tree_digest.sh cannot hash completely (non-zero exit, or no
# 64-hex digest) is "TREE FAILED <its message>", and the status is 1.
tree_hash() { local d o rc=0; for d in "$@"; do [ -d "$REAL_ROOT/$d" ] && [ ! -L "$REAL_ROOT/$d" ] || continue
  if o=$("$H/scripts/tree_digest.sh" "$REAL_ROOT/$d" 2>&1) && [[ "$o" =~ ^[0-9a-f]{64}$ ]]; then printf '%s %s\n' "$d" "$o"
  else printf '%s FAILED %s\n' "$d" "$(tail -1 <<< "$o" | cut -c1-200)"; rc=1; fi; done; return $rc; }
tree_list "$R/trees-before.txt"; TREES_BEFORE=$(sha256sum < "$R/trees-before.txt" | cut -d' ' -f1)
tree_hash "${LINK_DIRS[@]}" > "$R/trees-digest-before.txt" \
  || die "a real toolchain tree cannot be hashed before the suite: $(grep ' FAILED ' "$R/trees-digest-before.txt" | head -3 | tr '\n' ' ')"
say "real toolchain trees listed: $TREES_BEFORE ($(wc -l < "$R/trees-before.txt") entries under $REAL_ROOT; $R/trees-before.txt); $(wc -l < "$R/trees-digest-before.txt") tree(s) hashed ($R/trees-digest-before.txt)"

# --- the one-time key: made, used for the 9 signatures, shredded -----------------------------------------------------
K=$(mktemp -d "$RT/key.XXXXXX") || die "mktemp key"; chmod 700 "$K"
shred_key() { [ -d "$K" ] && { find "$K" -type f -exec shred -u -- {} + 2>/dev/null; rmdir "$K" 2>/dev/null; }; return 0; }
trap on_exit EXIT; trap 'exit 130' INT TERM HUP   # on_exit: the key shredded, then the root removed
ssh-keygen -q -t ed25519 -N "" -C "pre-sign rehearsal $ID (one-time)" -f "$K/key" || die "ssh-keygen"
FP=$(ssh-keygen -lf "$K/key.pub" | awk '{print $2}'); PUB=$(cat "$K/key.pub")
say "rehearsal key $FP (one-time, in $K)"
if [[ "${FV_TEST_HOOK_REHEARSAL_PAUSE:-}" =~ ^[0-9]{1,4}$ ]]; then say "paused ${FV_TEST_HOOK_REHEARSAL_PAUSE}s (test hook)"; sleep "$FV_TEST_HOOK_REHEARSAL_PAUSE" & wait $!; fi
# Guard (f) before anything runs: the key must be unknown to the real harness.
grep -qF -- "$FP" "$H/config/signer_pins.txt" && die "the rehearsal key's fingerprint is in the real signer_pins.txt"
for a in "$H"/locks/*.allowed_signers; do
  while read -r f; do [ "$f" = "$FP" ] && die "the rehearsal key is allowed in the real $a"; done \
    < <(grep -v '^#' "$a" | awk '{for (i=1;i<NF;i++) if ($i ~ /^(ssh-|ecdsa-|sk-)/) {print $i, $(i+1); break}}' \
        | while read -r t k; do ssh-keygen -lf - <<< "$t $k" | awk '{print $2}'; done)
done
P="$RT/harness/config/signer_pins.txt"
{ echo "# PRE-SIGN REHEARSAL $ID: one-time key, not countable (tests/presign_rehearsal.sh)"
  for e in "${LOCKS[@]}"; do echo "${e%%:*} $FP rehearsal key $ID (one-time)"; done; } > "$P"
for e in "${LOCKS[@]}"; do
  n=${e%%:*}; p="$RT/harness/${e#*:}"; L="$RT/harness/locks/$n.sha256"
  echo "rehearsal-$ID@fv-harness namespaces=\"fv-spec-lock\" $PUB" > "$RT/harness/locks/$n.allowed_signers"
  "$RT/harness/scripts/spec_lock.sh" lock "$p" "$L" > /dev/null || die "lock $n"
  "$RT/harness/scripts/spec_lock.sh" sign "$L" "$K/key" > /dev/null || die "sign $n"
  chk=$("$RT/harness/scripts/spec_lock.sh" check "$p" "$L" 2>&1) || die "check $n: $(head -3 <<< "$chk" | tr '\n' ' ')"
  grep -qF "fingerprint=$FP " <<< "$(head -1 <<< "$chk")" && grep -q "match=yes" <<< "$(head -1 <<< "$chk")" || die "check $n: $(head -1 <<< "$chk")"
done
# The copy's trust files are the rehearsal's now, on purpose: recorded as a deployment of its own, named after the commit
# and this rehearsal, so that CLOSE (which refuses a harness with changed files) sees exactly the files the suite runs.
rm -f "$RT/harness/DEPLOYED_MANIFEST.sha256"; (cd "$RT/harness" && bash scripts/deploy_manifest.sh "$commit+$ID") > /dev/null || die "manifest"
[ "$(cd "$RT/harness" && python3 -I -B scripts/formal_task.py harness | jq -r .dirty)" = false ] || die "the signed copy is not clean"
shred_key; [ -z "$(ls -A "$K" 2>/dev/null)" ] && [ ! -e "$K" ] || die "the key directory $K remains"
say "9 locks signed; key shredded; no key file remains ($K gone)"

# --- the suite, in the copy, under the hook ------------------------------------------------------------------------
export FV_ROOT="$RT" FV_TEST_HOOK_REHEARSAL_KEY="$ID" FV_REHEARSAL_REAL_HARNESS="$H" FV_REHEARSAL_SIGNER_FP="$FP"
fails=0
for s in "${SUITE[@]}"; do
  read -r -a cmd <<< "$s"; name=$(basename "${cmd[0]}" .sh); out="$RT/runs/suite-$name"
  args=("${cmd[@]:1}"); case "${cmd[0]}" in tests/harness_fv_controls/run_*) args=("$out" "${args[@]}") ;; esac
  say "== $name start $(date -Is)"
  (cd "$RT/harness" && bash "${cmd[0]}" "${args[@]}") > "$R/$name.log" 2>&1; rc=$?
  say "== $name exit $rc $(date -Is): $(grep -cE '^(OK|[a-z0-9_-]+ +OK)\b' "$R/$name.log") OK, $(grep -cE '^(WRONG|[a-z0-9_-]+ +(WRONG|FAIL))\b' "$R/$name.log") WRONG"
  [ $rc -eq 0 ] || fails=$((fails + 1))
done
unset FV_TEST_HOOK_REHEARSAL_KEY

# --- after: no closure, real trust files unchanged, no key ---------------------------------------------------------
closed=$(grep -l '"state": "CLOSED"' "$RT"/tasks/*/state.json 2>/dev/null | wc -l)
rehearsed=$(grep -l '"state": "REHEARSED"' "$RT"/tasks/*/state.json 2>/dev/null | wc -l)
say "tasks: $rehearsed REHEARSED, $closed CLOSED (must be 0)"
[ "$closed" -eq 0 ] || { say "WRONG: a rehearsal task ended CLOSED"; fails=$((fails + 1)); }
AFTER=$(real_sums)
if [ "$BEFORE" = "$AFTER" ]; then say "real config/signer_pins.txt and locks/*: unchanged ($(wc -l <<< "$AFTER") files)"
else say "WRONG: the real trust files changed: $(diff <(echo "$BEFORE") <(echo "$AFTER") | head -5 | tr '\n' ' ')"; fails=$((fails + 1)); fi
tree_list "$R/trees-after.txt"; TREES_AFTER=$(sha256sum < "$R/trees-after.txt" | cut -d' ' -f1)
if [ "$TREES_BEFORE" = "$TREES_AFTER" ]; then say "real toolchain trees: unchanged (inode, size, mode, mtime, ctime)"
else
  tdiff=$(LC_ALL=C comm -3 "$R/trees-before.txt" "$R/trees-after.txt" | sed 's/^\t//' | cut -f1 | LC_ALL=C sort -u)
  # only ctime or the link count: every differing path in both listings, inode, size, mode and mtime equal
  hard=$(python3 -I - "$R/trees-before.txt" "$R/trees-after.txt" <<'PY'
import sys
def rd(p):
    d = {}
    for l in open(p, encoding="utf-8", errors="surrogateescape"):
        k, _, v = l.rstrip("\n").rpartition("\t") if "\t" in l else (l.rstrip("\n"), "", "")
        d[k] = v.split()
    return d
b, a = rd(sys.argv[1]), rd(sys.argv[2])
for k in sorted(set(b) | set(a)):
    if b.get(k) == a.get(k): continue
    # inode, size, mode, mtime, owner, group must be equal; only the link count and ctime may differ
    if k not in b or k not in a or len(b[k]) < 8 or len(a[k]) < 8 or b[k][:6] != a[k][:6]: print(k)
PY
)
  if [ -z "$hard" ]; then   # ctime / link count only: the affected trees' content again
    aff=(); for d in "${LINK_DIRS[@]}"; do [ ! -L "$REAL_ROOT/$d" ] && grep -qF -- "$REAL_ROOT/$d/" <<< "$tdiff" && aff+=("$d"); done
    tree_hash "${aff[@]}" > "$R/trees-digest-after.txt"   # a FAILED line can equal no line before: WRONG below
    chg=$(while read -r d h; do [[ "$h" == FAILED* ]] && { echo "$d (cannot be hashed: ${h#FAILED })"; continue; }
          grep -qxF -- "$d $h" "$R/trees-digest-before.txt" || echo "$d"; done < "$R/trees-digest-after.txt")
    if [ ${#aff[@]} -gt 0 ] && [ "$(wc -l < "$R/trees-digest-after.txt")" = ${#aff[@]} ] && [ -z "$chg" ]; then
      say "real toolchain trees: unchanged in content ($(grep -c . <<< "$tdiff") path(s) with a new ctime or link count only; ${aff[*]} hashed again, equal to before)"
    else
      say "WRONG: a real toolchain tree changed during the rehearsal (written through a hard link?): ${chg:-${aff[*]}} hashed again differs from before (${#aff[@]} tree(s) affected); $(grep -c . <<< "$tdiff") path(s) with a new ctime or link count: $(head -10 <<< "$tdiff" | tr '\n' ' ')(listings $R/trees-before.txt, $R/trees-after.txt)"
      fails=$((fails + 1)); fi
  else
    say "WRONG: a real toolchain tree changed during the rehearsal (written through a hard link?): $(grep -c . <<< "$tdiff") path(s) differ: $(head -10 <<< "$tdiff" | tr '\n' ' ')(listings $R/trees-before.txt, $R/trees-after.txt)"
    fails=$((fails + 1)); fi
fi
# Everything in R but the hard-linked toolchains: no file named like a key, none with a private key's first line.
prune=(); for d in "${LINK_DIRS[@]}"; do prune+=(-path "$RT/$d" -prune -o); done
left=$(find "$R" "${prune[@]}" -type f \( -name key -o -name '*.key' -o -name 'id_*' \) ! -name '*.pub' -print 2>/dev/null | head -3)
keyish=$(find "$R" "${prune[@]}" -type f -print0 2>/dev/null | xargs -0 -r grep -lIx -- '-----BEGIN OPENSSH PRIVATE KEY-----' 2>/dev/null | head -3)
if [ -z "$left$keyish" ]; then say "no key file remains under $R"; else say "WRONG: key material remains: $left $keyish"; fails=$((fails + 1)); fi
if [ "${FV_REHEARSAL_KEEP_ROOT:-0}" = 1 ]; then say "root kept (FV_REHEARSAL_KEEP_ROOT=1): $RT holds hard links into the real toolchain trees"
elif remove_root; then say "root removed: $RT (no hard link into a real tree remains under $R)"
else say "WRONG: the rehearsal root $RT could not be removed"; fails=$((fails + 1)); fi
[ "$fails" -eq 0 ] || [ "${FV_REHEARSAL_KEEP_ROOT:-0}" = 1 ] || say "the suite's run directories went with the root; to keep them for a failure, run again with FV_REHEARSAL_KEEP_ROOT=1"
say "DONE $ID fails=$fails (REHEARSAL — never evidence; R=$R)"
exit $((fails > 0))
