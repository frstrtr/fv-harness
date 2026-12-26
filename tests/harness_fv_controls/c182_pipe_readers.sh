#!/usr/bin/env bash
# c182_pipe_readers.sh OUTDIR — control c182: no shell script of the harness ends a pipeline in "grep -q".
# Under pipefail grep leaves at the first match, the writer before it may die of SIGPIPE (141), and a match is then read
# as none: "! cmd | grep -q X" passes although X is there. The form to use is grep -q X <<< "$(cmd)". Read by text: a comment is cut
# off, lines that a \ or a | joins are one, and -q is found among the other words too (--quiet, -e X -q, |&); one line of fuzz/run_fuzz.sh is a command for the remote shell, which sets no pipefail.
# (a) the harness's scripts hold no such line; (b) the red: the same reading of a copy with seven planted lines names each, and not
# the honest ones between them;
# (c) what it is about, run: with a long writer the form reads a match as a failure, and the other form does not. Run twice, with SIGPIPE at
# its default and ignored, whatever the caller of this control does: ignored, the writer ends with an error of its own and not with 141.
# Prints one line "c182_pipe_readers OK|WRONG ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$1"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c182.XXXX")" && pwd); why=""
scan() { python3 -I - "$1" <<'P'   # scan DIR: the lines, as FILE:LINE
import os, re, sys
def code(l):
    """l without its comment: from a # at a word's start outside quotes."""
    q = ""
    for i, c in enumerate(l):
        if q:
            q = "" if c == q and (q == "'" or l[i - 1] != "\\") else q
        elif c in "'\"" and l[i - 1:i] != "\\":
            q = c
        elif c == "#" and (i == 0 or l[i - 1] in " \t;"):
            return l[:i]
    return l
top = sys.argv[1]
for d, ds, fs in os.walk(top):
    ds[:] = sorted(x for x in ds if x not in (".git", "evidence"))
    for f in sorted(x for x in fs if x.endswith(".sh")):
        joined, at = "", 0
        with open(os.path.join(d, f), errors="replace") as h:
            lines = h.read().split("\n")
        for n, l in enumerate(lines, 1):
            l = code(l).rstrip(); at = at if joined else n; more = l.endswith("\\") and n < len(lines); joined += " " + (l[:-1] if more else l)
            if more or joined.endswith("|") or n < len(lines) and re.match(r"\s*\|(?!\|)", lines[n]):
                continue
            s, joined = joined, ""
            for m in re.finditer(r"(?<!\|)\|&?\s*(?:\w+=\S*\s+|command\s+)*[efz]?grep\s", s):
                rest = re.split(r"[|;&)]", re.sub(r"'[^']*'|\"(?:\\.|[^\"\\])*\"", "Q", s[m.end():]))[0]
                if "systemctl --user list-units" not in s and any(re.fullmatch(r"-[A-Za-z0-9]*q[A-Za-z0-9]*|--quiet|--silent", w) for w in rest.split()):
                    print(f"./{os.path.relpath(os.path.join(d, f), top)}:{at}"); break
P
}
x=$(scan "$ROOT" | grep -v '/c182_pipe_readers.sh:' | tr '\n' ' '); [ -z "$x" ] || why+="(a) a pipeline that ends in grep -q: $x; "
n=$(find "$ROOT/scripts" "$ROOT/tests" "$ROOT/fuzz" -name '*.sh' | wc -l); [ "$n" -ge 50 ] || why+="(a) only $n scripts found; "
mkdir -p "$W/b/scripts"; cp "$ROOT/scripts/lib.sh" "$W/b/scripts/"; l=$(($(wc -l < "$W/b/scripts/lib.sh") + 1)); cat >> "$W/b/scripts/lib.sh" <<'S'
if ! seq 9 | grep -q 3; then echo none; fi
if ! seq 9 | grep -q 3; then echo none; fi   # why it isn't so
seq 9 | grep --quiet 3   # 3
seq 9 | grep -q 3 <<< "" || echo "a # b"
seq 9 | grep -e 3 -q
seq 9 |& grep -q 3
seq 9 |
  LC_ALL=C grep -q 3
seq 9 | grep 3 > /dev/null   # not: seq 9 | grep -q 3
seq 9 || grep -q 3 "$0"
n="$(seq 9 | grep -c 3)"; [ "$n" = 1 ] || grep -q 3 "$0"
S
want=$(for k in 0 1 2 3 4 5 6; do echo "./scripts/lib.sh:$((l + k))"; done | tr '\n' ' ')
x=$(scan "$W/b" | tr '\n' ' '); [ "$x" = "$want" ] || why+="(b) the planted lines: [$x], want $want; "
piped='set -o pipefail; if seq 2000000 | grep -q 3; then echo match; else echo "none ($?)"; fi' other='set -o pipefail; if grep -q 3 <<< "$(seq 2000000)"; then echo match; else echo "none ($?)"; fi' got=""
for how in default ignore; do
  c1=$(env --$how-signal=PIPE bash -c "$piped" 2> /dev/null); c2=$(env --$how-signal=PIPE bash -c "$other" 2> /dev/null); got+="${got:+, }SIGPIPE $how $c1"
  [[ "$c1" =~ ^none\ \([1-9][0-9]*\)$ ]] && [ "$c2" = match ] || why+="(c) SIGPIPE $how: the piped form: ${c1:-nothing}, want none; the other: ${c2:-nothing}, want match; "
done
if [ -z "$why" ]; then
  echo "c182_pipe_readers OK (a) $n scripts, no pipeline ends in grep -q; (b) seven planted in a copy are named, the honest lines beside them not; (c) run: the piped form reads a match as none ($got), the other form finds it both times"
else echo "c182_pipe_readers WRONG $why"; exit 1; fi
