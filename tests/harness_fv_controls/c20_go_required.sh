#!/usr/bin/env bash
# c20_go_required.sh OUTDIR — control c20's case for the Go runner (run_go_controls.sh), with no Go toolchain
# (FV_GO_HOME names a directory that does not exist):
#   (a) not required (FV_REQUIRE_LANGS empty): one SKIP line per Go control (the runner's ALL list), none WRONG, exit 0,
#       and "cases: all" (every case of c94 selected);
#   (b) required (FV_REQUIRE_LANGS=go): one WRONG "required language go" line per Go control, exit 1;
#   (c) a stray FV_GO_CASES (left exported, e.g. from a red run by hand) never lets c94 read OK: with a stand-in go
#       command (only its presence is read before c94's cases) and c94 alone selected, FV_GO_CASES naming no case
#       of c94 (e10) gives "c94_go_pins ERROR", exit 1, no case run, and the runner prints the selection;
#   (d) the same with a known case name (e1): the case runs (the stand-in go makes it fail) and c94 reads WRONG or
#       ERROR, never OK, exit 1.
# Prints "c20b_go_required_lang OK|WRONG DETAIL". Exit 0 iff OK.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:?usage: c20_go_required.sh OUTDIR}"; mkdir -p "$OUT"
G="$ROOT/tests/harness_fv_controls/run_go_controls.sh"
IDS=$(sed -n 's/^ALL="\(.*\)"$/\1/p' "$G")   # the runner's own list, so a new Go control cannot be missed here
[ -n "$IDS" ] || { echo "c20b_go_required_lang WRONG no ALL= list in $G"; exit 1; }
FV_REQUIRE_LANGS= FV_GO_CONTROLS= FV_GO_CASES= FV_GO_HOME="$OUT/no-go" "$G" "$OUT/opt" > "$OUT/opt.out" 2>&1; r1=$?
FV_REQUIRE_LANGS=go FV_GO_CONTROLS= FV_GO_CASES= FV_GO_HOME="$OUT/no-go" "$G" "$OUT/req" > "$OUT/req.out" 2>&1; r2=$?
bad=""; se=""
for c in $IDS; do
  grep -qE "^$c SKIP " "$OUT/opt.out" || bad+="(a) not required: no SKIP line for $c; "
  grep -qE "^$c WRONG required language go " "$OUT/req.out" || bad+="(b) required: no WRONG line for $c; "
done
grep -q ' WRONG ' "$OUT/opt.out" && bad+="(a) not required: a WRONG line; "
grep -qx 'cases: all' "$OUT/opt.out" || bad+="(a) no \"cases: all\" line; "
[ $r1 -eq 0 ] || bad+="(a) not required: exit $r1 (want 0); "
[ $r2 -eq 1 ] || bad+="(b) required: exit $r2 (want 1); "
# (c) a stand-in go command: run_go_controls.sh reads only that it is executable before c94's case selection
SG="$OUT/stand-in-go"
{ rm -rf "${SG:?}" && mkdir -p "$SG/bin" && printf '#!/bin/sh\nexit 1\n' > "$SG/bin/go" && chmod +x "$SG/bin/go"; } || se+="(c) the stand-in go command could not be made; "
rm -rf "${OUT:?}/stray"
FV_REQUIRE_LANGS=go FV_GO_CONTROLS=c94_go_pins FV_GO_CASES=e10 FV_GO_HOME="$SG" "$G" "$OUT/stray" > "$OUT/stray.out" 2>&1; r3=$?
l3=$(grep -m1 '^c94_go_pins ' "$OUT/stray.out" | cut -c1-160)
ran=$(find "$OUT/stray" -mindepth 1 -maxdepth 1 -name 'c94*' -print -quit 2>/dev/null)
{ [[ "$l3" == "c94_go_pins ERROR "* ]] && [ $r3 -eq 1 ] && [ -z "$ran" ] && grep -q '^cases: e10 ' "$OUT/stray.out"; } \
  || bad+="(c) a stray FV_GO_CASES=e10: c94 line [${l3:-none}], exit $r3 (want ERROR, exit 1), case run [${ran:-none}], selection printed $(grep -q '^cases: e10 ' "$OUT/stray.out" && echo yes || echo no); "
rm -rf "${OUT:?}/stray2"
FV_REQUIRE_LANGS=go FV_GO_CONTROLS=c94_go_pins FV_GO_CASES=e1 FV_GO_HOME="$SG" "$G" "$OUT/stray2" > "$OUT/stray2.out" 2>&1; r4=$?
l4=$(grep -m1 '^c94_go_pins ' "$OUT/stray2.out" | cut -c1-160)
{ [[ "$l4" == "c94_go_pins WRONG "* || "$l4" == "c94_go_pins ERROR "* ]] && [ $r4 -eq 1 ] && grep -q '^cases: e1 ' "$OUT/stray2.out"; } \
  || bad+="(d) a stray FV_GO_CASES=e1: c94 line [${l4:-none}], exit $r4 (want WRONG or ERROR, exit 1), selection printed $(grep -q '^cases: e1 ' "$OUT/stray2.out" && echo yes || echo no); "
if [ -n "$se" ]; then
  echo "c20b_go_required_lang ERROR setup: ${se}${bad:+ also: $bad}"; exit 1
elif [ -z "$bad" ]; then
  echo "c20b_go_required_lang OK no Go toolchain: (a) not required, $(grep -c ' SKIP ' "$OUT/opt.out") SKIP (exit 0), cases: all; (b) required (FV_REQUIRE_LANGS=go), $(grep -c ' WRONG required language go ' "$OUT/req.out") WRONG (exit 1); (c) a stray FV_GO_CASES=e10: [$l3] (exit $r3); (d) a stray FV_GO_CASES=e1: [$(cut -c1-60 <<< "$l4")] (exit $r4)"
else
  echo "c20b_go_required_lang WRONG ${bad% }"; exit 1
fi
