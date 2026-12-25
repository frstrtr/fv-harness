#!/usr/bin/env bash
# c182_pipe_readers.sh OUTDIR — control c182: no shell script of the harness ends a pipeline in "grep -q".
# Under pipefail grep leaves at the first match, the writer before it may die of SIGPIPE (141), and a match is then read
# as none: "! cmd | grep -q X" passes although X is there. The form to use is grep -q X <<< "$(cmd)". Read by text, comments
# left out; one line of fuzz/run_fuzz.sh is a command for the remote shell, which sets no pipefail.
# (a) the harness's scripts hold no such line; (b) the red: the same reading of a copy with one planted line names it;
# (c) what it is about, run: with a long writer the form reads a match as a failure, and the other form does not.
# Prints one line "c182_pipe_readers OK|WRONG ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$1"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c182.XXXX")" && pwd); why=""
scan() { # scan DIR: the lines, as FILE:LINE
  (cd "$1" && find . -name '*.sh' -not -path './.git/*' -not -path '*/evidence/*' -print0 | LC_ALL=C sort -z \
    | xargs -0 grep -nE '(^|[^|])\|[[:space:]]*(LC_ALL=C[[:space:]]+)?[ef]?grep[[:space:]]+(-[A-Za-z0-9-]+[[:space:]]+)*-[A-Za-z]*q' /dev/null) \
    | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' | grep -vF 'systemctl --user list-units' | grep -vE '^[^:]+:[0-9]+:[^"#]*[[:space:]]# ' | cut -d: -f1,2
}
x=$(scan "$ROOT" | grep -v '/c182_pipe_readers.sh:' | tr '\n' ' '); [ -z "$x" ] || why+="(a) a pipeline that ends in grep -q: $x; "
n=$(find "$ROOT/scripts" "$ROOT/tests" "$ROOT/fuzz" -name '*.sh' | wc -l); [ "$n" -ge 50 ] || why+="(a) only $n scripts found; "
mkdir -p "$W/b/scripts"; cp "$ROOT/scripts/lib.sh" "$W/b/scripts/"; l=$(($(wc -l < "$W/b/scripts/lib.sh") + 1)); echo 'if ! seq 9 | grep -q 3; then echo none; fi' >> "$W/b/scripts/lib.sh"
x=$(scan "$W/b" | tr '\n' ' '); [ "$x" = "./scripts/lib.sh:$l " ] || why+="(b) the planted line: [$x], want ./scripts/lib.sh:$l; "
c1=match; seq 2000000 | grep -q 3 || c1="none ($?)"; c2=match; grep -q 3 <<< "$(seq 2000000)" || c2="none ($?)"
[ "$c1" = "none (141)" ] && [ "$c2" = match ] || why+="(c) the piped form: $c1, want none (141); the other: $c2, want match; "
if [ -z "$why" ]; then
  echo "c182_pipe_readers OK (a) $n scripts, no pipeline ends in grep -q; (b) one planted in a copy is named; (c) run: the piped form reads a match as none (141), the other form finds it"
else echo "c182_pipe_readers WRONG $why"; exit 1; fi
