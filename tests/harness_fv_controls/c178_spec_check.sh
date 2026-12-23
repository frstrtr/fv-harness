#!/usr/bin/env bash
# c178_spec_check.sh OUTDIR C1DIR — control c178: scripts/spec_check.sh, the gate's three spec stages on a draft spec with
# no lock, gives the gate's lines and nothing that can be taken for the gate's result. C1DIR is run_controls.sh's
# c1_clean (the clean conservation fixture through the gate). On copies of fixtures/conservation:
#   (a) the fixture itself, with no lock anywhere near it and a spec/solution that does not parse: exit 20, the first
#       line of the output the DRAFT line, the project unchanged, no verdict.json; its SPEC-SAT, SPEC-MUT and SPEC-CODE lines and
#       the counts in spec_mutation.json are those of C1DIR's gate run;
#   (b) one kill renamed: exit 21, that mutant SURVIVES;
#   (c) refused before anything is built (exit 22, no .lake in the copy): an #eval in the model; sorryAx among
#       permitted_axioms, with a kill that rests on it; no spec_methods; a link; no arguments;
#   (d) a draft that does not build, and a TERM while it builds: exit 23;
#   (e) scripts/evidence_guard.py refuses (a)'s output, its run directory, and each of its logs and JSON results copied
#       elsewhere under another name; it passes the fixture's own Challenge.
# Reds, each on a copy of the harness with one line changed: (r1) the logs not marked, (r2) the guard without the new
# marks: (e) finds files that pass; (r3) exit 0 for 20: (a) finds it; (r4) the axiom list not compared: (c)'s kill by
# sorry reads KILLED; (r5) no spec lint: (c)'s #eval draft is built.
# Prints one line "c178_spec_check OK|WRONG|ERROR ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:?usage: c178_spec_check.sh OUTDIR C1DIR}"; C1="${2:?C1DIR}"
err() { echo "c178_spec_check ERROR $*"; exit 1; }
mkdir -p "$OUT" && W=$(mktemp -d "$OUT/c178.XXXX") && W=$(cd "$W" && pwd) || err "cannot make a directory under $OUT"
[ -s "$C1/run/spec_mutation.json" ] && [ -s "$C1/run/stages/spec_mutation.log" ] || err "no gate run in $C1"
CH=spec/challenge/Challenge.lean
draft() { # draft NAME: a fresh copy of the fixture's project
  mkdir "$W/$1" && cp -r "$ROOT/fixtures/conservation" "$W/$1/project" && rm -rf "${W:?}/$1/project/.lake" || err "copy $1"; }
sc() { # sc NAME HARNESS TAG: spec_check.sh on the draft, its exit in NAME/TAG.exit (two of these run at a time, below)
  local t="$W/$1/$3"; mkdir "$t" || return 99
  "$2/scripts/spec_check.sh" --project "$W/$1/project" --out "$t" > "$t.txt" 2>&1; echo $? > "$t.exit"; }
export -f sc; export W
ex() { cat "$W/$1/${2:-out}.exit" 2>/dev/null || echo none; }
rd() { sed -n 's/^run //p' "$W/$1/${2:-out}.txt"; }        # the run directory of a check
tree() { (cd "$1" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum); }
red() { # red NAME FILE OLD NEW: a copy of the harness with the one occurrence of OLD in FILE replaced
  mkdir "$W/$1" && (cd "$ROOT" && tar --exclude=./tests --exclude=./examples --exclude=./fuzz -cf - .) | (cd "$W/$1" && tar -xf -) \
    && python3 -I - "$W/$1/$2" "$3" "$4" <<'PY' || err "the red $1 did not apply"
import sys
p, a, b = sys.argv[1:]; s = open(p, encoding="utf-8").read()
if s.count(a) != 1: sys.exit(1)
open(p, "w", encoding="utf-8").write(s.replace(a, b))
PY
}
why=""

# ---- the drafts ----------------------------------------------------------------------------------------------------
draft a; mkdir -p "$W/a/project/spec/solution"; echo 'this is not Lean' > "$W/a/project/spec/solution/Bad.lean"; before=$(tree "$W/a/project")
draft b; k=$(grep -oE '\bkill_[A-Za-z0-9_]+' "$W/b/project/$CH" | head -1); [ -n "$k" ] || err "the fixture has no kill"
sed -i "s/\\b$k\\b/renamed_$k/" "$W/b/project/$CH"
M=$(jq -r .mutation.model_file "$ROOT/fixtures/conservation/comparator.json")
draft c-eval; echo '#eval 1' >> "$W/c-eval/project/$M"
draft c-sorry; cj() { jq "$2" "$W/$1/project/comparator.json" > "$W/$1/c.json" && mv "$W/$1/c.json" "$W/$1/project/comparator.json" || err "comparator.json of $1"; }
cj c-sorry '.permitted_axioms += ["sorryAx"]'
python3 -I - "$W/c-sorry/project/$CH" "$k" <<'PY' || err "the sorry kill"
import re, sys
p, k = sys.argv[1:]; s = open(p, encoding="utf-8").read()
m = re.search(r"theorem " + re.escape(k) + r"\b.*?:=(.*?)(?=\n\s*\n|\ntheorem )", s, re.S)
s = s[:m.start(1)] + " sorry" + s[m.end(1):]; open(p, "w", encoding="utf-8").write(s)
PY
draft c-methods; cj c-methods 'del(.spec_methods)'
draft c-link; ln -s /etc/hostname "$W/c-link/project/spec/challenge/Extra.lean"
draft d; echo 'theorem broken : 1 = 2 := rfl' >> "$W/d/project/$CH"
red r1 scripts/spec_check.sh '&& mv -f -- "$t" "$f"' '&& rm -f -- "$t"'
red r2 scripts/evidence_guard.py '"DRAFT SPEC CHECK — NOT COUNTABLE", ' ''
red r3 scripts/spec_check.sh 'finish 20 PASSED' 'finish 0 PASSED'
red r4 scripts/spec_check.sh '= "$want" ] || finish 22' '= "$want" ] || true || finish 22'
red r5 scripts/spec_stages.sh '  python3 -I -B "$HERE/spec_lint.py" "$RUN/trusted"' '  :'

# ---- the runs, two at a time ---------------------------------------------------------------------------------------
{ for n in a b c-eval c-sorry c-methods c-link d; do echo "$n $ROOT out"; done
  echo "a $W/r1 r1"; echo "a $W/r3 r3"; echo "c-sorry $W/r4 r4"; echo "c-eval $W/r5 r5"; } | xargs -P 2 -L 1 bash -c 'sc "$@"' _

# (a)
check_a() { # check_a EXIT TAG: what is wrong with a run on (a), nothing if all is as it must be
  local x="$1" r; r=$(rd a "$2")
  [ "$x" = 20 ] || echo -n "exit $x, expected 20 [$(tail -1 "$W/a/$2.txt" | cut -c1-200)]; "
  [ -n "$r" ] && [ -d "$r" ] || { echo -n "no run directory; "; return; }
  head -1 "$W/a/$2.txt" | grep -q '^DRAFT SPEC CHECK — NOT COUNTABLE' || echo -n "the first line is not the DRAFT line; "
  [ ! -e "$r/verdict.json" ] || echo -n "a verdict.json; "
  for s in spec_sat spec_mutation spec_code; do
    cmp -s <(grep '^SPEC-[SMC]' "$C1/run/stages/$s.log") <(grep '^SPEC-[SMC]' "$r/stages/$s.log") || echo -n "$s: other lines than the gate's; "
  done
  [ "$(jq -cS . "$C1/run/spec_mutation.json")" = "$(jq -cS 'del(.development)' "$r/spec_mutation.json")" ] || echo -n "other mutation counts than the gate's; "
}
w=$(check_a "$(ex a)" out); [ -z "$w" ] || why+="(a) $w"
[ "$(tree "$W/a/project")" = "$before" ] || why+="(a) the project was changed; "
nl=$(grep -c '^SPEC-MUT .* KILLED' "$(rd a)/stages/spec_mutation.log" 2>/dev/null)
[ "${nl:-0}" -gt 0 ] || why+="(a) no KILLED line; "
# (b)
[ "$(ex b)" = 21 ] && grep -qE "^SPEC-MUT [^ ]*${k#kill_} SURVIVES" "$W/b/out.txt" || why+="(b) a kill renamed: exit $(ex b) [$(grep SURVIVES "$W/b/out.txt" | head -2 | tr '\n' ' ' | cut -c1-160)]; "
# (c)
refused() { # refused NAME PATTERN: exit 22, the reason, nothing built
  local r; r=$(rd "$1")
  [ "$(ex "$1")" = 22 ] && grep -qE "$2" "$W/$1/out.txt" && [ -n "$r" ] && [ ! -e "$r/trusted/.lake" ] || why+="(c) $1: exit $(ex "$1") [$(tail -1 "$W/$1/out.txt" | cut -c1-160)]; "; }
refused c-eval '^SPEC-LINT .*#eval'; refused c-sorry 'permitted_axioms .*sorryAx'; refused c-methods 'no "spec_methods"'; refused c-link 'not a regular file'
"$ROOT/scripts/spec_check.sh" > "$W/usage.txt" 2>&1; xu=$?; [ "$xu" = 22 ] || why+="(c) no arguments: exit $xu; "
# (d)
[ "$(ex d)" = 23 ] && grep -q 'does not build' "$W/d/out.txt" || why+="(d) a draft that does not build: exit $(ex d) [$(tail -1 "$W/d/out.txt" | cut -c1-160)]; "
mkdir "$W/a/term"; "$ROOT/scripts/spec_check.sh" --project "$W/a/project" --out "$W/a/term" > "$W/a/term.txt" 2>&1 & tp=$!
for _ in $(seq 100); do compgen -G "$W/a/term/draft-spec-check.*/stages/build.log" > /dev/null && break; sleep 0.1; done
kill -TERM $tp; wait $tp; xt=$?
[ "$xt" = 23 ] && grep -q '^DRAFT-SPEC-CHECK ERROR: stopped by a signal' "$W/a/term.txt" || why+="(d) TERM: exit $xt [$(tail -1 "$W/a/term.txt" | cut -c1-160)]; "
# (e)
passed() { # passed HARNESS RUN OUTPUT DIR: the files of a check that this harness's evidence_guard passes, each copied alone into DIR
  local f n=0; mkdir "$4"
  for f in "$3" "$2"/stages/*.log "$2/spec_check.json" "$2/spec_mutation.json"; do
    n=$((n + 1)); cp -- "$f" "$4/file-$n"
    python3 -I -B "$1/scripts/evidence_guard.py" "$4/file-$n" > /dev/null 2>&1; [ $? = 1 ] || echo -n "$(basename "$f") "
  done; }
R=$(rd a); p=$(passed "$ROOT" "$R" "$W/a/out.txt" "$W/e"); [ -z "$p" ] || why+="(e) evidence_guard passes: $p; "
g=$(python3 -I -B "$ROOT/scripts/evidence_guard.py" "$R" 2>&1); [ $? = 1 ] && grep -q "trusted/$CH: inside a draft spec check" <<< "$g" || why+="(e) evidence_guard does not refuse every file of the run directory; "
python3 -I -B "$ROOT/scripts/evidence_guard.py" "$ROOT/fixtures/conservation/$CH" > /dev/null 2>&1 || why+="(e) evidence_guard refuses the fixture's Challenge; "

# ---- the reds ------------------------------------------------------------------------------------------------------
p=$(passed "$W/r1" "$(rd a r1)" "$W/a/r1.txt" "$W/e-r1"); grep -q 'spec_mutation.log' <<< "$p" || why+="(red r1) unmarked logs are refused all the same; "
p=$(passed "$W/r2" "$R" "$W/a/out.txt" "$W/e-r2"); grep -q 'out.txt' <<< "$p" && grep -q 'spec_sat.log' <<< "$p" || why+="(red r2) a guard without the mark refuses them all the same; "
[ "$(ex a r3)" = 0 ] && [ -n "$(check_a "$(ex a r3)" r3)" ] || why+="(red r3) exit 0 for a passed draft (got $(ex a r3)) is not found; "
[ "$(ex c-sorry r4)" != 22 ] && grep -qE "^SPEC-MUT [^ ]*${k#kill_} KILLED" "$W/c-sorry/r4.txt" || why+="(red r4) without the axiom comparison: exit $(ex c-sorry r4), the sorry kill not taken [$(grep "${k#kill_}" "$W/c-sorry/r4.txt" | head -1 | cut -c1-160)]; "
[ "$(ex c-eval r5)" != 22 ] && [ -e "$(rd c-eval r5)/trusted/.lake" ] || why+="(red r5) without the lint the #eval draft exits $(ex c-eval r5) and is not built; "

if [ -z "$why" ]; then
  echo "c178_spec_check OK (a) the conservation spec with no lock: exit 20, the gate's lines ($nl killed) and counts, the DRAFT line first, no verdict.json; (b) a kill renamed: 21, SURVIVES; (c) #eval, sorryAx permitted, no spec_methods, a link, no arguments: 22, nothing built; (d) no build, TERM: 23; (e) evidence_guard refuses the output, the run directory and each log and JSON file copied alone; reds (r1)-(r5) as described"
else
  echo "c178_spec_check WRONG $why"; exit 1
fi
