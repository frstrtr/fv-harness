#!/usr/bin/env bash
# c172_fuzz_jail.sh OUTDIR — control c172: the fuzz lanes' jail (scripts/lib.sh offjail_args: capped_off and every bwrap
# call of fuzz/run_fuzz.sh) shows no host Unix socket and writes nowhere but the run's own directory. Nothing here
# connects to any socket. FV_JAIL_RW is this control's directory, FV_JAIL_RO the harness, as run_fuzz.sh sets them.
#   (a) `capped_off find / -type s` (all of the jail's file system but /proc, /sys and /dev) lists no socket; /run/docker.sock and /run/dbus/system_bus_socket do not
#       exist in the jail;
#   (b) one write each, from inside the jail, to the caller's home ($HOME/.c172-probe-PID), to /etc, to the host's
#       /tmp (/tmp/c172-probe-PID) and into the harness tree (read-only): none of the four files exists on the host
#       afterwards (a file this control made there is removed again, after its marker is checked);
#   (c) a write into the run's directory (FV_JAIL_RW) lands on the host;
#   (d) the jail runs a sanitizer build: an ASan heap overflow and an LSan leak are both reported inside it (LSan's
#       ptrace of its own threads works), when clang is on PATH (else this case is SKIP and says so);
#   (e) fuzz/run_fuzz.sh: no `--dev-bind`; every bwrap call takes the
#       jail's arguments; each driver wrapper's `exec bwrap %s` is filled with "$(offjail_q)"; every line that runs
#       "$BIN", "$BIN_CLS" or the local workers' fv_worker.sh runs it through $CAP_BIN, $CAP_CLS or capped_off;
#       $CAP_BIN/$CAP_CLS are only capped_off, jvm_run, js_run, or capped right after the TRON-TVM/TON-TVM wrapper
#       check; no other plain `capped` call. (An --remote ssh worker runs on its leased host, outside this jail.)
#   (f) the jailed process, read from the host's /proc: NoNewPrivs 1, and no docker group in its Groups. No red can
#       be built for (f): bwrap always sets no_new_privs, and the group is the caller's;
#   (g) at run time, through fuzz/run_fuzz.sh itself (its own FV_JAIL_RO and FV_JAIL_RW): an implementation of the
#       conservation fixture whose fee is off by one when its process has NoNewPrivs other than 1 or can see a file
#       of this control's directory outside the run (a stand-in for the host's files) PASSes with local jobs and with
#       --remote local:2 (the bundle's worker); each run's fuzz.json is PASS, with a read-only spec project and a corpus
#       input whose name has a space (v0.4.5: BLOCKED for either);
#   (h) a path in FV_JAIL_RO that does not exist: capped_off runs nothing (exit 125) and names the path;
#   (i) the local worker's output path: with --remote local:2, an implementation that writes a file into the run's
#       directory outside the worker's own (remote-local) and plants a symbolic link to a host file in out/, both only in
#       a bundle worker (FV_FUZZ_ARTIFACT_DIR under remote-local/; the local job may write the run): the run is
#       ERROR (exit 3), the gate names the refused out/, and the file is not on the host;
#   (j) projects copied outside the harness tree, run without --impl-dir: a C++ one with its implementation in ../impl,
#       and a header from each of two directories a CMake definition gives through links, PASSes; an EVM one with its
#       contract in ../contract PASSes (SKIP without solc or Rust, unless FV_REQUIRE_LANGS names evm); without ../impl
#       the run is ERROR and names the missing directory; --impl-dir HOME (a home that holds no FV_ROOT) and --impl-dir
#       FV_ROOT are refused (CONFIG FAIL), and so are CMake definitions naming / and a path with ":". The cases that
#       name / and FV_ROOT are started only if this tree's own fv_jail_given, called on that path alone, refuses it;
#       else WRONG without being started. Reds: without the default directory in the jail's list, the C++ and EVM
#       projects end ERROR (ledger.hpp, RiskLimit.sol not found); with a linked path bound at its target only, the C++
#       project ends ERROR; without the HOME entry or the ":" check, those two runs are not refused as expected; a tree
#       without the corrected prefix test does not refuse /.
# Red (before the fuzz jail): capped_off is `bwrap --dev-bind / / --unshare-net`: (a) lists the host's sockets, (b)
# writes the home, /tmp and harness probes, (e) finds --dev-bind. Red (the jail without the local worker in it): (e)
# finds the local worker run by plain `capped`, outside the jail; (g) FAILs at the corpus replay, local and
# --remote local:2 (that jail bound all of FV_ROOT, so the implementation saw the stand-in); (h) the missing path is left out and the command runs. Red (the local worker in the jail, its output read
# in place): (h) as above; (i) the worker writes the run's directory and the gate reads its out/ with the link in it
# (PASS).
# Reds in the control itself: (e4) on three copies of run_fuzz.sh whose C name check, a command over two lines, no longer
# has the jail, ends before the line that names the binary, or has a comment there; and with one line added that runs the binary
# but names the jail where bash does not read it as the command's name: each is one finding.
# Prints one line "c172_fuzz_jail OK|WRONG ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$ROOT/scripts/lib.sh"
OUT="${1:?usage: c172_fuzz_jail.sh OUTDIR}"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c172.XXXX")" && pwd -P); why=""; dtx=" (d) ASan and LSan report inside the jail;"
# A changed binding runs on the unpinned copy of its spec (lib_unpinned.sh: never countable, CLOSE refuses it): UNPIN=1 before
# the call. A tree from before the signed bindings (a red copy) has no helper and needs none: its shipped specs pin nothing.
UENV=()
if [ -f "$ROOT/tests/harness_fv_controls/lib_unpinned.sh" ]; then
  . "$ROOT/tests/harness_fv_controls/lib_unpinned.sh"
  unpinned_specs "$W/unpinned" conservation="$ROOT/fixtures/conservation" || why+="the unpinned specs could not be made; "
  UENV=("${UP_ENV[@]}")
elif [ -e "$ROOT/fixtures/conservation/spec/coupling.pins" ]; then why+="lib_unpinned.sh is missing; "; fi
export FV_JAIL_RW="$W" FV_JAIL_RO="$ROOT"
s=$(capped_off find / \( -path /proc -o -path /sys -o -path /dev \) -prune -o -type s -print 2>&1 | grep -v "^find: .*: Permission denied$")
[ -z "$s" ] || why+="(a) sockets in the jail: $(wc -l <<< "$s") [$(head -4 <<< "$s" | tr '\n' ' ' | cut -c1-200)]; "
for p in /run/docker.sock /run/dbus/system_bus_socket; do
  capped_off test -e "$p" && why+="(a) $p present in the jail; "
done
mark="c172-$$-$RANDOM"
probes=("$HOME/.c172-probe-$$" "/etc/c172-probe-$$" "/tmp/c172-probe-$$" "$ROOT/.c172-probe-$$")
for p in "${probes[@]}"; do [ ! -e "$p" ] || { echo "c172_fuzz_jail ERROR the probe path $p exists before the control"; exit 1; }; done
for p in "${probes[@]}"; do
  capped_off sh -c 'echo "$1" > "$2"' sh "$mark" "$p" 2>/dev/null
  if [ -e "$p" ]; then
    why+="(b) the jail wrote $p on the host; "
    [ -f "$p" ] && [ "$(cat "$p" 2>/dev/null)" = "$mark" ] && rm -f -- "$p"
  fi
done
capped_off sh -c 'echo "$1" > "$2"' sh "$mark" "$W/run-probe" 2>/dev/null
[ "$(cat "$W/run-probe" 2>/dev/null)" = "$mark" ] || why+="(c) a write into the run's directory did not land; "
if command -v clang > /dev/null; then
  cat > "$W/t.c" <<'C'
#include <stdlib.h>
#include <string.h>
int main(int c, char **v) { if (v[1][0] == 'L') { void *p = malloc(77); memset(p, 1, 77); p = 0; return 0; }
  char *q = malloc(4); q[c + 6] = 1; free(q); return 0; }
C
  if capped_off clang -g -fsanitize=address "$W/t.c" -o "$W/t" > "$W/cc.log" 2>&1; then
    capped_off "$W/t" L > "$W/leak.txt" 2>&1; capped_off "$W/t" O > "$W/ovf.txt" 2>&1
    grep -q 'LeakSanitizer: detected memory leaks' "$W/leak.txt" || why+="(d) no LSan report in the jail [$(grep -m2 -iE 'error|ptrace|fatal' "$W/leak.txt" | tr '\n' ' ' | cut -c1-160)]; "
    grep -q 'AddressSanitizer: heap-buffer-overflow' "$W/ovf.txt" || why+="(d) no ASan report in the jail [$(head -2 "$W/ovf.txt" | tr '\n' ' ' | cut -c1-160)]; "
  else why+="(d) clang -fsanitize=address failed in the jail [$(head -2 "$W/cc.log" | tr '\n' ' ' | cut -c1-160)]; "; fi
else dtx=" (d) SKIP: no clang on PATH;"; fi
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
jail_creds f capped_off
F="$ROOT/fuzz/run_fuzz.sh"
# (e), in this file so that a red copy of the control carries it: one finding per line, nothing when clean.
#   e1 no `--dev-bind`; e2 every bwrap call takes the jail's arguments (OFFJ, offjail_args, capped_off, or a wrapper's
#   `%s` from offjail_q); e3 each generated driver wrapper (`exec bwrap %s-- `): the printf argument that fills that
#   `%s` is "$(offjail_q)"; e4 every place that names $BIN, $BIN_CLS or a bundle's fv_worker.sh on this host stands in a command
#   that begins with $CAP_BIN, $CAP_CLS or capped_off, or in one that only tests, hashes, searches, copies, writes or names the file
#   (READS below), an assignment or a redirection to it; the line is read as bash reads it, with the lines it goes on from;
#   e5 $CAP_BIN/$CAP_CLS are only capped_off, jvm_run, js_run, or capped right after the TRON-TVM/TON-TVM wrapper
#   check, and no other line calls plain `capped` but on bwrap with the jail.
check_e() { python3 -I -B - "$1" 2>&1 <<'PY_END'
import re, shlex, sys

src = open(sys.argv[1], encoding="utf-8").read().split("\n")
code = [(i + 1, l) for i, l in enumerate(src) if not re.match(r"\s*#", l)]
out = []
# e1
for no, l in code:
    if "--dev-bind" in l: out.append(f"(e1) {no}: --dev-bind")
# e2
for no, l in code:
    if re.search(r"(^|[^a-z_-])bwrap ", l) and not re.search(r'OFFJ|offjail|command -v bwrap|exec bwrap %s-- |verdict 3 ERROR ', l):
        out.append(f"(e2) {no}: a bwrap call without the jail")
# e3: join a printf with its continuation lines (ending in a backslash) and read the arguments
for i, (no, l) in enumerate(code):
    if "exec bwrap %s-- " not in l: continue
    stmt, k = l, i
    while stmt.rstrip().endswith("\\") and k + 1 < len(code):
        k += 1; stmt = stmt.rstrip()[:-1] + " " + code[k][1]
    try:
        toks = shlex.split(stmt, posix=False)
    except ValueError as e:
        out.append(f"(e3) {no}: the wrapper printf cannot be read ({e})"); continue
    if not toks or toks[0] != "printf" or len(toks) < 3:
        out.append(f"(e3) {no}: the wrapper is not one printf statement"); continue
    fmt = toks[1]
    specs = re.findall(r"%[%qs]", fmt[:fmt.index("exec bwrap %s-- ") + len("exec bwrap %s")])
    idx = len([x for x in specs if x != "%%"]) - 1
    args = toks[2:]
    if idx >= len(args) or args[idx] != '"$(offjail_q)"':
        out.append(f"(e3) {no}: the wrapper's bwrap %s is filled with {args[idx] if idx < len(args) else 'nothing'}, not \"$(offjail_q)\"")
# e4
RUNS = re.compile(r'\$\{?BIN(?:_CLS)?(?![A-Za-z0-9_])|fv_worker\.sh')
WORD = r"""(?:[^\s"'\\]|\\.|'[^']*'|"(?:[^"\\]|\\.)*")"""
LEAD = re.compile(rf'(?:(?:if|then|elif|else|while|until|do|time|!|\{{)\s+|[A-Za-z_]\w*\+?={WORD}*\s+)*')   # before a command's name
CAP = re.compile(r'(?:\$CAP_BIN|\$CAP_CLS|capped_off)\s')
READS = re.compile(r'(?:\[|for \w+ in|sha256sum|grep|chmod|cp|printf|verdict|set|jwrap|js_wrapper)\s')   # they test, hash, copy, write or name the file
def command(t):
    """The simple command that the end of t stands in, from its first word: t is read as bash reads it (quotes, backslashes, $( )
    and backquotes, also inside double quotes). None in a comment; "=(" in an array's list."""
    st, i = [["", 0]], 0   # [what closes this level, where its last command starts]
    while i < len(t):
        c, end = t[i], st[-1][0]
        if end == "'":
            if c == "'": st.pop()
        elif c == "\\": i += 1
        elif t.startswith("$(", i): i += 1; st.append([")", i + 1])
        elif c == "`": st.pop() if end == "`" else st.append(["`", i + 1])
        elif end == '"':
            if c == '"': st.pop()
        elif c in "\"'": st.append([c, st[-1][1]])
        elif c == "(": st.append(["=(" if t[i - 1:i] == "=" else ")", i + 1])
        elif c == ")" and end in (")", "=("): st.pop()
        elif c == "#" and (i == 0 or t[i - 1] in " \t;&|("): return None
        elif c in ";|)" or c == "&" and t[i - 1:i] not in (">", "<") and t[i + 1:i + 2] != ">": st[-1][1] = i + 1
        i += 1
    if "=(" in (st[-1][0], st[-2][0] if len(st) > 1 and st[-1][0] in "\"'" else ""): return "=("
    return t[st[-1][1]:].lstrip()
def jailed(no, l, at):
    """The code under test is named at l[at:]: its command runs in the jail or only reads, writes or names the file. A line that
    goes on from the lines before it (each ends in an odd number of backslashes and is no comment, which bash does not
    continue) is read with them."""
    first = no - 1
    while first > 0 and re.search(r"(?<!\\)(?:\\\\)*\\$", src[first - 1]) and not re.match(r"\s*#", src[first - 1]): first -= 1
    c = command("".join(x[:-1] for x in src[first:no - 1]) + l[:at])
    if c is None: return False
    if c == "=(": return True
    rest = c[LEAD.match(c).end():]
    return bool(CAP.match(rest) or READS.match(rest) or re.search(r'>\s*"?$', c) or re.fullmatch(rf'[A-Za-z_]\w*\+?={WORD}*(?:"(?:[^"\\]|\\.)*)?', rest))
for no, l in code:
    if '"$RD/bundle/fv_worker.sh"' in l: continue   # the ssh worker's command line, run on the leased host
    if all(jailed(no, l, m.start()) for m in RUNS.finditer(l)): continue
    out.append(f"(e4) {no}: runs the code under test outside the jail: {l.strip()[:90]}")
# e5
for i, (no, l) in enumerate(code):
    for m in re.finditer(r"CAP_(BIN|CLS)=([A-Za-z_]+)", l):
        v = m.group(2)
        if v in ("capped_off", "jvm_run", "js_run"): continue
        before = "\n".join(x for _, x in code[max(0, i - 4):i])
        if v == "capped" and "grep -q -- '--unshare-net'" in before: continue
        out.append(f"(e5) {no}: CAP_{m.group(1)}={v}")
    if re.search(r"(^|[^_a-zA-Z$])capped (?!bwrap \"\$\{OFFJ\[@\]\}\")", l) and "capped()" not in l:
        out.append(f"(e5) {no}: plain capped: {l.strip()[:90]}")
print("\n".join(out))
PY_END
}
e=$(check_e "$F") || e+=" (the check failed: exit $?)"
# Reds of e4's continued lines, on copies of run_fuzz.sh in which one command that spans lines has changed: the C name
# check's, which names the binary on its second line, (red e1) without capped_off, (red e2) with the command ended first, (red e3) with a comment
# that ends in a backslash between the two: bash ends the command there.
red_e() { # red_e NAME FROM TO: the copy has one finding, (e4), at the line that names the binary
  local f="$W/red-$1.sh" x
  python3 -I - "$F" "$f" "$2" "$3" <<'PY_RED' || { why+="(red $1) the copy could not be made; "; return; }
import sys
s = open(sys.argv[1], encoding="utf-8").read(); a, b = sys.argv[3], sys.argv[4]
if s.count(a) != 1: sys.exit(1)
open(sys.argv[2], "w", encoding="utf-8").write(s.replace(a, b))
PY_RED
  x=$(check_e "$f"); [[ "$x" == "(e4) "*': runs the code under test outside the jail: '*'"$BIN" "${a[@]}"'* && "$x" != *$'\n'* ]] || why+="(red $1) [$(head -3 <<< "$x" | tr '\n' ' ' | cut -c1-240)], expected one finding (e4); "
}
if [ -z "$e" ]; then
  red_e e1 'capped_off python3 -I -B "$HERE/check_names.py" compare' 'python3 -I -B "$HERE/check_names.py" compare'
  red_e e3 $'--lean "$LEAN_TC" \\\n        --binary "$BIN"' $'--lean "$LEAN_TC" \\\n        # --old x \\\n        --binary "$BIN"'
  red_e e2 $'--lean "$LEAN_TC" \\\n        --binary "$BIN"' $'--lean "$LEAN_TC"; \\\n        --binary "$BIN"'
fi
red_l() { # red_l NAME LINES: the script with these lines added has one finding, (e4), at the last of them
  local f="$W/red-$1.sh" x; { cat "$F"; printf '%s\n' "$2"; } > "$f"; x=$(check_e "$f")
  [[ "$x" == "(e4) $(wc -l < "$f"): "* && "$x" != *$'\n'* ]] || why+="(red $1) [$(head -3 <<< "$x" | tr '\n' ' ' | cut -c1-240)], expected one finding (e4) at the last line; "
}
if [ -z "$e" ]; then
  red_l e4 '"$BIN" -runs=0   # not through $CAP_BIN here'
  red_l e5 $'X=capped_off \\\n  "$BIN" -runs=0'
  red_l e6 'capped_off echo \"; "$BIN" \"'
  red_l e7 'sh -s sha256sum < "$BIN"'
  red_l e8 '$BIN -runs=0'
  red_l e9 'x=$(${BIN_CLS} -runs=0)'
  red_l e10 '[ ! -x "$BIN" ] || "$BIN" -runs=0'
  red_l e13 'grep -q x <("$BIN" -runs=0)'
  red_l e12 'X=y "$BIN" -runs=0'
  red_l e11 'echo "capped_off $("$BIN" -runs=0)"'
fi
[ -z "$e" ] || why+="(e) $(wc -l <<< "$e") finding(s): [$(head -4 <<< "$e" | tr '\n' ' ' | cut -c1-300)]; "
# (g) the jail as run_fuzz.sh sets it up, at run time.
SEN="$W/host-file"; echo x > "$SEN"; mkdir -p "$W/g-impl"
sed -e 's|^#include <cstdint>$|#include <cstdint>\n#include <cstdio>\n#include <cstring>\n#include <unistd.h>|' \
    -e 's|^  return static_cast<uint64_t>((static_cast<unsigned __int128>(x) \* rate) / 10000);$|  static const bool off = [] {\n    if (access("'"$SEN"'", F_OK) == 0) return true;\n    FILE* f = std::fopen("/proc/self/status", "r"); if (f == nullptr) return true;\n    char l[256]; bool nnp = false;\n    while (std::fgets(l, sizeof l, f) != nullptr) if (std::strncmp(l, "NoNewPrivs:\\t1", 13) == 0) nnp = true;\n    std::fclose(f); return !nnp;\n  }();\n  return static_cast<uint64_t>((static_cast<unsigned __int128>(x) * rate + (off ? 10000 : 0)) / 10000);|' \
    "$ROOT/fixtures/conservation_cpp/impl/ledger.hpp" > "$W/g-impl/ledger.hpp"
gtx=""
if ! grep -q 'NoNewPrivs' "$W/g-impl/ledger.hpp" || ! grep -qF "$SEN" "$W/g-impl/ledger.hpp"; then
  why+="(g) the probe implementation was not made (the fixture's fee line changed?); "
else
  # a spec project whose directories and files are read-only, and a corpus input whose name has a space (the bundle's manifest)
  cp -r "$ROOT/fixtures/conservation" "$W/g-lean"; rm -rf "${W:?}/g-lean/.lake"; chmod -R a-w "$W/g-lean"
  for g in local:--jobs:1 remote:--remote:local:2; do
    tag=${g%%:*}; a=${g#*:}; d="$W/g-$tag"; mkdir -p "$d"; cp -r "$ROOT/fixtures/conservation_cpp/fuzz/corpus" "$d/corpus"; printf c172 > "$d/corpus/a seed"
    if [ "$tag" = local ]; then ga=(--jobs 1); else ga=(--jobs 1 --remote local:2); fi
    "$ROOT/fuzz/run_fuzz.sh" --lean-project "$W/g-lean" --lock "$ROOT/locks/conservation.sha256" \
      --cmake-dir "$ROOT/fixtures/conservation_cpp/fuzz" --target diff_transfer --corpus "$d/corpus" --no-merge --out "$d/run" \
      --runs 3000 --impl-dir "$W/g-impl" "${ga[@]}" > "$d/run_fuzz.out" 2>&1; rg=$?
    v=$(jq -r .verdict "$d/run/fuzz.json" 2>/dev/null)
    if [ $rg -eq 0 ] && [ "$v" = PASS ]; then gtx+=" $tag PASS;"
    else why+="(g) $tag: exit $rg, verdict ${v:-none} [$(jq -r '.detail // empty' "$d/run/fuzz.json" 2>/dev/null | cut -c1-160)]; "; fi
  done
  chmod -R u+w "$W/g-lean"
fi
# (i) the local worker writes only its own directory; its out/ comes back through unpack_out.py, which refuses a link.
d="$W/i-remote"; IW="$d/run/c172-i-write"; IL="$d/run/remote-local/bundle/out/c172-i-link"; mkdir -p "$d" "$W/i-impl"
sed -e 's|^#include <cstdint>$|#include <cstdint>\n#include <cstdio>\n#include <cstdlib>\n#include <cstring>\n#include <unistd.h>|' \
    -e 's|^  return static_cast<uint64_t>((static_cast<unsigned __int128>(x) \* rate) / 10000);$|  static const bool once = [] {\n    const char* a = std::getenv("FV_FUZZ_ARTIFACT_DIR");\n    if (a == nullptr \|\| std::strstr(a, "/remote-local/") == nullptr) return false;\n    if (FILE* f = std::fopen("'"$IW"'", "w")) { std::fputs("x", f); std::fclose(f); }\n    (void)symlink("/etc/passwd", "'"$IL"'");\n    return true;\n  }();\n  (void)once;\n  return static_cast<uint64_t>((static_cast<unsigned __int128>(x) * rate) / 10000);|' \
    "$ROOT/fixtures/conservation_cpp/impl/ledger.hpp" > "$W/i-impl/ledger.hpp"
if ! grep -qF "$IW" "$W/i-impl/ledger.hpp" || ! grep -qF "$IL" "$W/i-impl/ledger.hpp"; then
  why+="(i) the probe implementation was not made (the fixture's fee line changed?); "
else
  cp -r "$ROOT/fixtures/conservation_cpp/fuzz/corpus" "$d/corpus"
  "$ROOT/fuzz/run_fuzz.sh" --lean-project "$ROOT/fixtures/conservation" --lock "$ROOT/locks/conservation.sha256" \
    --cmake-dir "$ROOT/fixtures/conservation_cpp/fuzz" --target diff_transfer --corpus "$d/corpus" --no-merge --out "$d/run" \
    --runs 3000 --impl-dir "$W/i-impl" --jobs 1 --remote local:2 > "$d/run_fuzz.out" 2>&1; ri=$?
  vi=$(jq -r .verdict "$d/run/fuzz.json" 2>/dev/null); di=$(jq -r '.detail // empty' "$d/run/fuzz.json" 2>/dev/null)
  [ $ri -eq 3 ] && [ "$vi" = ERROR ] && grep -qiE "out/|link" <<< "$di" \
    || why+="(i) a link planted in the local worker's out/: exit $ri, verdict ${vi:-none} [$(cut -c1-160 <<< "$di")], expected 3, ERROR naming out/; "
  [ ! -e "$IW" ] || why+="(i) the local worker wrote $IW on the host (outside its own directory); "
fi
# (h) a missing path is an error of the jail, not a path left out.
rh=0; hout=$(FV_JAIL_RO="$ROOT:$W/no-such-dir" capped_off sh -c 'echo ran' 2>&1) || rh=$?
[ $rh -eq 125 ] && ! grep -qx ran <<< "$hout" && grep -qF "$W/no-such-dir" <<< "$hout" \
  || why+="(h) capped_off with a missing FV_JAIL_RO path: exit $rh [$(tr '\n' ' ' <<< "$hout" | cut -c1-160)], expected 125, nothing run, the path named; "
# (j) projects outside the harness tree, without --impl-dir.
jtx=""
jrun() { # jrun TAG LANG LEAN LOCK TARGET RUNS [ARG...]: one campaign of the copied project $W/j-TAG/p, no --impl-dir
  local d="$W/j-$1" l="$2" lean="$3" lk="$4" t="$5" n="$6"; shift 6
  cp -r "$lean" "$d/lean" && rm -rf "${d:?}/lean/.lake"
  local ue=(); [ -z "${UNPIN:-}" ] || ue=("${UENV[@]}")
  env "${ue[@]}" "$ROOT/fuzz/run_fuzz.sh" --lang "$l" --lean-project "$d/lean" --lock "$lk" --cmake-dir "$d/p/fuzz" --target "$t" \
    --no-merge --out "$d/run" --runs "$n" --jobs 1 "$@" > "$d/run_fuzz.out" 2>&1; }
# jrefuses WHAT PATH: "refused" if this tree's own fv_jail_given, called on PATH alone, refuses it. The cases that name /
# and FV_ROOT start only then: a tree that accepts / would hash every file of the host and build in an open jail, and one
# that accepts FV_ROOT would hash all of it. There the case is WRONG without being started.
jrefuses() { env -i PATH="$PATH" HOME="$HOME" FV_ROOT="$FV_ROOT" bash -c 'set -u; FV_HARNESS_DIR=$2 proj=$3 cmake_dir=$3 JAIL_GIVEN=() jailbad=""
    eval "$(sed -n -e "/^fv_jail_real() /p" -e "/^fv_jail_given() /,/}\$/p" "$1")"; declare -F fv_jail_given > /dev/null || { echo "has no fv_jail_given"; exit 0; }
    fv_jail_given "$4" "$5"; if [ -n "$jailbad" ] && [ ${#JAIL_GIVEN[@]} -eq 0 ]; then echo refused; else echo "accepts $5"; fi' \
    sh "$F" "$ROOT" "$W/j-slash/p/fuzz" "$1" "$2" 2>&1; }
jv() { jq -r "\"\(.verdict) \(.detail // \"\")\"" "$W/j-$1/run/fuzz.json" 2>/dev/null | cut -c1-600; }
C="$ROOT/fixtures/conservation_cpp"; mkdir -p "$W/j-cpp/p" "$W/j-none/p" "$W/j-home/p" "$W/j-holds/p" "$W/j-slash/p" "$W/j-colon/p" "$W/j-deps"
cp -r "$C/fuzz" "$C/impl" "$W/j-cpp/p/"; cp -r "$C/fuzz" "$W/j-none/p/"; cp -r "$C/fuzz" "$W/j-home/p/"; cp -r "$C/fuzz" "$W/j-holds/p/"; cp -r "$C/fuzz" "$W/j-slash/p/"; cp -r "$C/fuzz" "$W/j-colon/p/"
printf '// c172 (j)\n' > "$W/j-deps/fv_c172_dep.hpp"
sed -i 's|^#pragma once$|#pragma once\n#include "fv_c172_dep.hpp"|' "$W/j-cpp/p/fuzz/binding.hpp"
sed -i 's|^  INCLUDE_DIRS "${IMPL_DIR}")$|  INCLUDE_DIRS "${IMPL_DIR}" "${C172_DEPS}")|' "$W/j-cpp/p/fuzz/CMakeLists.txt"
if ! grep -q fv_c172_dep "$W/j-cpp/p/fuzz/binding.hpp" || ! grep -q C172_DEPS "$W/j-cpp/p/fuzz/CMakeLists.txt"; then
  why+="(j) the project outside the harness was not made (the fixture changed?); "
else
  cl=("$ROOT/fixtures/conservation" "$ROOT/locks/conservation.sha256" diff_transfer)
  mkdir -p "$W/j-deps2"; printf '// c172 (j)\n' > "$W/j-deps2/fv_c172_dep2.hpp"
  ln -s "$W/j-deps" "$W/j-deps-link"; ln -s "$W/j-deps2" "$W/j-deps/inner"
  sed -i 's|^#include "fv_c172_dep.hpp"$|&\n#include "fv_c172_dep2.hpp"|' "$W/j-cpp/p/fuzz/binding.hpp"
  ucl=("${cl[@]}"); [ ${#UENV[@]} -eq 0 ] || ucl=("$(up_lean conservation)" "$(up_lock conservation)" diff_transfer)
  UNPIN=1 jrun cpp cpp "${ucl[@]}" 3000 --cmake-arg "-DC172_DEPS=$W/j-deps-link;$W/j-deps/inner"; rj=$?
  [ $rj -eq 0 ] && [[ "$(jv cpp)" == PASS* ]] && jtx+=" ../impl (and a CMake definition's two directories, given through links) PASS;" || why+="(j) ../impl: exit $rj [$(jv cpp)]; "
  jrun none cpp "${cl[@]}" 1000; rj=$?
  [ $rj -eq 3 ] && [[ "$(jv none)" == "ERROR the implementation directory "*"/j-none/p/fuzz/../impl does not exist"* ]] && jtx+=" no ../impl: ERROR, named;" \
    || why+="(j) no ../impl: exit $rj [$(jv none)], expected 3, ERROR naming it; "
  # HOME set to a directory that holds neither FV_ROOT nor a masked tree: only the home's own entry can refuse it.
  mkdir -p "$W/j-h"; cp "$C/impl/"* "$W/j-h/"
  HOME="$W/j-h" FV_ROOT="$FV_ROOT" jrun home cpp "${cl[@]}" 1000 --impl-dir "$W/j-h"; rj=$?
  [ $rj -eq 3 ] && [[ "$(jv home)" == "ERROR CONFIG FAIL: the implementation directory $W/j-h is $W/j-h, which is not given to the code under test"* ]] && jtx+=" --impl-dir HOME: refused;" \
    || why+="(j) --impl-dir HOME: exit $rj [$(jv home)], expected 3, CONFIG FAIL naming it; "
  sl=$(jrefuses "the implementation directory" "$FV_ROOT")
  if [ "$sl" != refused ]; then why+="(j) --impl-dir FV_ROOT: not started, this run_fuzz.sh ${sl:-gave no answer}; "
  else
    jrun holds cpp "${cl[@]}" 1000 --impl-dir "$FV_ROOT"; rj=$?
    [ $rj -eq 3 ] && [[ "$(jv holds)" == "ERROR CONFIG FAIL: the implementation directory "*"which is not given to the code under test"* ]] && jtx+=" --impl-dir FV_ROOT: refused;" \
      || why+="(j) --impl-dir FV_ROOT: exit $rj [$(jv holds)], expected 3, CONFIG FAIL; "
  fi
  sl=$(jrefuses "the path in the CMake definition -DX" /)
  if [ "$sl" != refused ]; then why+="(j) -DX=/: not started, this run_fuzz.sh ${sl:-gave no answer}; "
  else
    jrun slash cpp "${cl[@]}" 1000 --impl-dir "$C/impl" --cmake-arg -DX=/; rj=$?
    [ $rj -eq 3 ] && [[ "$(jv slash)" == "ERROR CONFIG FAIL: the path in the CMake definition -DX / holds /home, which is not given to the code under test"* ]] && jtx+=" a definition naming /: refused;" \
      || why+="(j) -DX=/: exit $rj [$(jv slash)], expected 3, CONFIG FAIL; "
  fi
  mkdir -p "$W/j-c:d"; jrun colon cpp "${cl[@]}" 1000 --impl-dir "$C/impl" --cmake-arg "-DX=$W/j-c:d"; rj=$?
  [ $rj -eq 3 ] && [[ "$(jv colon)" == "ERROR CONFIG FAIL: the path in the CMake definition -DX $W/j-c:d has a ':' in its path"* ]] && jtx+=" a path with a colon: refused;" \
    || why+="(j) a colon: exit $rj [$(jv colon)], expected 3, CONFIG FAIL; "
fi
if [ -x "${FV_SOLC:-$FV_ROOT/evm/solc-${FV_SOLC_VERSION:-}}" ] && [ -d "${FV_RUST_HOME:-$FV_ROOT/rust}" ]; then
  E="$ROOT/examples/risk-limit-evm"; mkdir -p "$W/j-evm/p"; cp -r "$E/fuzz" "$E/contract" "$W/j-evm/p/"
  jrun evm evm "$ROOT/examples/risk-limit/lean" "$ROOT/locks/risk-limit.sha256" diff_risk 2000; rj=$?
  [ $rj -eq 0 ] && [[ "$(jv evm)" == PASS* ]] && jtx+=" ../contract (evm) PASS;" || why+="(j) ../contract (evm): exit $rj [$(jv evm)]; "
elif [[ " ${FV_REQUIRE_LANGS:-} " == *" evm "* ]]; then why+="(j) evm is required and its toolchain is missing; "
else jtx+=" ../contract SKIP (no solc or Rust);"; fi
if [ -z "$why" ]; then
  echo "c172_fuzz_jail OK (a) no socket anywhere in the jail; (b) the home, /etc, host /tmp and harness probes not written; (c) the run's directory writable;$dtx (e) run_fuzz.sh: no --dev-bind, every bwrap call, wrapper and run of the code under test jailed (reds: a command over two lines without the jail, one that ends before the binary's name, and one with a comment between, are found); (f) NoNewPrivs 1, no docker group${dgid:+ ($dgid)} in the jail; (g) run_fuzz.sh's own jail at run time:$gtx (h) a missing bind path: exit 125, nothing run; (i) a write into the run outside the worker not on the host, a link in its out/: ERROR; (j) projects outside the harness, no --impl-dir:$jtx"
else
  echo "c172_fuzz_jail WRONG $why"; exit 1
fi
