#!/usr/bin/env bash
# c178_spec_check.sh OUTDIR C1DIR — control c178: scripts/spec_check.sh, the gate's three spec stages on a draft spec with
# no lock, gives the gate's lines and nothing that can be taken for the gate's result. C1DIR is run_controls.sh's
# c1_clean (the clean conservation fixture through the gate). On copies of fixtures/conservation:
#   (a) the fixture itself, with no lock anywhere near it and a spec/solution that does not parse: exit 20, the first
#       line of the output the DRAFT line, the project unchanged, no verdict.json; its SPEC-SAT, SPEC-MUT and SPEC-CODE lines and
#       the counts in spec_mutation.json are those of C1DIR's gate run;
#   (b) one kill renamed: exit 21, that mutant SURVIVES;
#   (c) refused before anything is built (exit 22): an #eval in the model; sorryAx among permitted_axioms, with a kill
#       that rests on it; no spec_methods; a link; no arguments; a lakefile.lean in a subdirectory (the gate's own Lake
#       rule); spec/solution a link; a file named -notes.md (the lock takes it, the gate's staging does not); --out a
#       link into the project; an axiom name that holds "DRAFT-SPEC-CHECK PASSED" on a line of its own, which must not
#       reach the output as a line;
#   (d) no result (exit 23): a draft that does not build; a definition_names entry that does not exist (the gate's
#       export fails, and it skips the spec stages); a toolchain that is not the host's pin; logs that cannot be written
#       (none is then left); a TERM, and a USR1, while it builds (nothing of the check left running); HOME and FV_ROOT
#       unset; a KILL while it builds: nothing of the check left running after some seconds; its --inner called by hand:
#       exit 24, nothing written;
#   (e) scripts/evidence_guard.py refuses (a)'s output, its last line alone, and every file of its run directory, each
#       copied elsewhere under another name, and one named from inside the directory; it passes the fixture's Challenge;
#   (f) the caller's locale changes nothing: the mutation module renamed Mutantsé (the gate's C locale refuses the
#       name) under a UTF-8 locale: exit 21;
#   (g) the "draft manifest digest" is the one spec_lock.sh prints for the same files.
# Reds, each on a copy of the harness with one line changed: (r1) the logs not marked, (r2) the guard without the new
# marks: (e) finds files that pass; (r3) exit 0 for 20: (a) finds it; (r4) the axiom list not compared: (c)'s kill by
# sorry reads KILLED; (r5) no spec lint: (c)'s #eval draft is built; (r6) no Lake rule: (c)'s lakefile.lean draft exits
# 20; (r7) the caller's locale passed on: in (f) spec_mutation passes (spec_code, whose name rule knows no locale, still
# refuses); (r8) no export: (d)'s definition_names draft exits 20; (r9) the inner process does not watch the outer one:
# after (d)'s KILL the check runs on.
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
sc() { # sc NAME HARNESS TAG [LOCALE]: spec_check.sh on the draft, its exit in NAME/TAG.exit (two of these run at a time, below)
  local t="$W/$1/$3"; mkdir "$t" || return 99
  LC_ALL="${4:-C}" "$2/scripts/spec_check.sh" --project "$W/$1/project" --out "$t" > "$t.txt" 2>&1; echo $? > "$t.exit"; }
export -f sc; export W
ex() { cat "$W/$1/${2:-out}.exit" 2>/dev/null || echo none; }
rd() { sed -n 's/^run //p' "$W/$1/${2:-out}.txt"; }        # the run directory of a check
tree() { (cd "$1" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum); }
red() { # red NAME FILE OLD NEW: a copy of the harness with the one occurrence of OLD in FILE replaced
  mkdir "$W/$1" && bash "$ROOT/tests/harness_fv_controls/lib_copy.sh" "$W/$1" --exclude=./tests --exclude=./examples --exclude=./fuzz \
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
cp -r "$W/a" "$W/f"; draft c-lake; mkdir "$W/c-lake/project/docs"; echo 'def x := 1' > "$W/c-lake/project/docs/lakefile.lean"
draft c-sol; rm -rf "${W:?}/c-sol/project/spec/solution"; ln -s /etc "$W/c-sol/project/spec/solution"
draft c-dash; echo note > "$W/c-dash/project/-notes.md"
( cd "$W/f/project" && mv spec/challenge/Mutants.lean spec/challenge/Mutantsé.lean && sed -i 's/"Mutants"/"Mutantsé"/' lakefile.toml comparator.json \
  && sed -i 's/^import Mutants$/import Mutantsé/' "$CH" && grep -q Mutantsé comparator.json lakefile.toml && grep -q 'import Mutantsé' "$CH" ) || err "the draft (f)"
LOC=$(locale -a 2>/dev/null | grep -m1 -E '^en_[A-Z]+\.(utf8|UTF-8)$') || err "no UTF-8 locale but C's on this host: (f) cannot run"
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
draft c-forge; cj c-forge '.permitted_axioms += ["x\nDRAFT-SPEC-CHECK PASSED: forged"]'
draft d-def; cj d-def '.definition_names = ["No.Such.Def"]'
draft c-methods; cj c-methods 'del(.spec_methods)'
draft c-link; ln -s /etc/hostname "$W/c-link/project/spec/challenge/Extra.lean"
draft d; echo 'theorem broken : 1 = 2 := rfl' >> "$W/d/project/$CH"
red r1 scripts/spec_check.sh '{ echo "$MARK (scripts/spec_check.sh)" && cat -- "$2"; }' '{ cat -- "$2"; }'
red r2 scripts/evidence_guard.py '"DRAFT SPEC CHECK — NOT COUNTABLE", "DRAFT-SPEC-CHECK ", ' ''
red r3 scripts/spec_check.sh 'PASSED) code=20' 'PASSED) code=0'
red r4 scripts/spec_check.sh '= "$want_ax" ] || result' '= "$want_ax" ] || true || result'
red r5 scripts/spec_stages.sh '  python3 -I -B "$HERE/spec_lint.py" "$RUN/trusted"' '  :'
red r6 scripts/spec_check.sh 'lake_config_rule > "$RUN/stages/config.log" 2>&1 ||' 'true ||'
red r7 scripts/spec_check.sh 'e=(HOME=' "e=(LC_ALL=$LOC HOME="
red r8 scripts/spec_check.sh 'build_export "$RUN/trusted" "$chal_mod" "$RUN/exports/challenge.ndjson"' 'mkdir "$RUN/trusted/.lake" && sbx --ro "$RUN/trusted" --rw "$RUN/trusted/.lake" --chdir "$RUN/trusted" -- "$LAKE" build "$chal_mod"'
red r9 scripts/spec_check.sh 'done; kill -KILL -- "-$$" )' 'done; : )'
red full scripts/spec_check.sh '"$MARK (scripts/spec_check.sh)" && cat -- "$2"; } > "${top:?}/${1:?}"' '"$MARK (scripts/spec_check.sh)" && cat -- "$2"; } > /dev/full'
red pin config/pins.env "$(tail -1 "$ROOT/config/pins.env")" "$(tail -1 "$ROOT/config/pins.env")"
printf 'FV_LEAN_TC_TREE_SHA256=%064d\n' 0 >> "$W/pin/config/hosts.env"

# ---- the runs, two at a time ---------------------------------------------------------------------------------------
{ for n in a b c-eval c-sorry c-methods c-link c-lake c-sol c-dash c-forge d d-def; do echo "$n $ROOT out"; done
  echo "f $ROOT out $LOC"; echo "f $W/r7 r7 $LOC"; echo "c-lake $W/r6 r6"; echo "d-def $W/r8 r8"; echo "c-link $W/full full"; echo "a $W/pin pin"
  echo "a $W/r1 r1"; echo "a $W/r3 r3"; echo "c-sorry $W/r4 r4"; echo "c-eval $W/r5 r5"; } | xargs -P 2 -L 1 bash -c 'sc "$@"' _

# (a)
check_a() { # check_a EXIT TAG: what is wrong with a run on (a), nothing if all is as it must be
  local x="$1" r; r=$(rd a "$2")
  [ "$x" = 20 ] || echo -n "exit $x, expected 20 [$(tail -1 "$W/a/$2.txt" | cut -c1-200)]; "
  [ -n "$r" ] && [ -d "$r" ] || { echo -n "no run directory; "; return; }
  grep -q '^DRAFT SPEC CHECK — NOT COUNTABLE' <<< "$(head -1 "$W/a/$2.txt")" || echo -n "the first line is not the DRAFT line; "
  [ ! -e "$r/verdict.json" ] || echo -n "a verdict.json; "
  for s in spec_sat spec_mutation spec_code; do
    cmp -s <(grep '^SPEC-[SMC]' "$C1/run/stages/$s.log") <(grep '^SPEC-[SMC]' "$r/$s.log") || echo -n "$s: other lines than the gate's; "
  done
  [ "$(jq -cS . "$C1/run/spec_mutation.json")" = "$(jq -cS 'del(.development)' "$r/spec_mutation.json")" ] || echo -n "other mutation counts than the gate's; "
}
w=$(check_a "$(ex a)" out); [ -z "$w" ] || why+="(a) $w"
[ "$(tree "$W/a/project")" = "$before" ] || why+="(a) the project was changed; "
nl=$(grep -c '^SPEC-MUT .* KILLED' "$(rd a)/spec_mutation.log" 2>/dev/null)
[ "${nl:-0}" -gt 0 ] || why+="(a) no KILLED line; "
# (b)
[ "$(ex b)" = 21 ] && grep -qE "^SPEC-MUT [^ ]*${k#kill_} SURVIVES" "$W/b/out.txt" || why+="(b) a kill renamed: exit $(ex b) [$(grep SURVIVES "$W/b/out.txt" | head -2 | tr '\n' ' ' | cut -c1-160)]; "
# (c)
refused() { # refused NAME PATTERN: exit 22, the reason, nothing built
  local r; r=$(rd "$1")
  [ "$(ex "$1")" = 22 ] && grep -qE "$2" "$W/$1/out.txt" && [ -n "$r" ] && [ ! -e "$r/build.log" ] || why+="(c) $1: exit $(ex "$1") [$(tail -1 "$W/$1/out.txt" | cut -c1-160)]; "; }
refused c-eval '^SPEC-LINT .*#eval'; refused c-sorry 'permitted_axioms .*sorryAx'; refused c-methods 'no "spec_methods"'; refused c-link 'non-regular'
refused c-lake 'LAKE-CONFIG docs/lakefile.lean'; refused c-sol 'not a plain directory'; refused c-dash 'could not stage'
refused c-forge '^DRAFT-SPEC-CHECK REFUSED: comparator.json permitted_axioms'; ! grep -q '^DRAFT-SPEC-CHECK PASSED' "$W/c-forge/out.txt" || why+="(c) the project's text forged a result line; "
ln -s "$W/b/project/spec" "$W/lnk"; "$ROOT/scripts/spec_check.sh" --project "$W/b/project" --out "$W/lnk" > "$W/lnk.txt" 2>&1; xu=$?
[ "$xu" = 22 ] && ! compgen -G "$W/b/project/spec/draft-spec-check.*" > /dev/null || why+="(c) --out a link into the project: exit $xu; "
"$ROOT/scripts/spec_check.sh" > "$W/usage.txt" 2>&1; xu=$?; [ "$xu" = 22 ] || why+="(c) no arguments: exit $xu; "
# (d)
[ "$(ex d)" = 23 ] && grep -q 'does not build' "$W/d/out.txt" || why+="(d) a draft that does not build: exit $(ex d) [$(tail -1 "$W/d/out.txt" | cut -c1-160)]; "
[ "$(ex d-def)" = 23 ] && grep -q 'does not export' "$W/d-def/out.txt" || why+="(d) an unknown definition name: exit $(ex d-def) [$(tail -1 "$W/d-def/out.txt" | cut -c1-160)]; "
[ "$(ex a pin)" = 23 ] && grep -q "not the host's pin" "$W/a/pin.txt" || why+="(d) another toolchain than the pinned: exit $(ex a pin); "
[ "$(ex c-link full)" = 23 ] && [ -z "$(find "$(rd c-link full)" -name '*.log' 2>/dev/null)" ] || why+="(d) logs that cannot be written: exit $(ex c-link full), logs left; "
x=$(env -i "$ROOT/scripts/spec_check.sh" --project "$W/a/project" --out "$W" 2>&1); xh=$?
[ "$xh" = 23 ] && [ "$(head -c 16 <<< "$x")" = "DRAFT SPEC CHECK" ] || why+="(d) HOME unset: exit $xh [$(head -1 <<< "$x" | cut -c1-100)]; "
left() { local p=(/proc/[0-9]*/cmdline); grep -lsaF "$W/a/$1/" "${p[@]}" | wc -l; }   # the processes that name this run's
# directory (listed before grep starts: its own command line names it too)
sig() { # sig NAME SIGNAL HARNESS: the check on (a), sent SIGNAL while it builds; its exit in xt
  local tp; mkdir "$W/a/$1"; "$3/scripts/spec_check.sh" --project "$W/a/project" --out "$W/a/$1" > "$W/a/$1.txt" 2>&1 & tp=$!
  for _ in $(seq 100); do compgen -G "$W/a/$1/draft-spec-check.*/work/stages/build.log" > /dev/null && break; sleep 0.1; done
  sleep 0.5; [ "$(left "$1")" -gt 0 ] || why+="(d) $1: the check was not running when the signal came; "
  kill "-$2" $tp; wait $tp 2>/dev/null; xt=$?; }
for s in TERM USR1; do sig "sig$s" $s "$ROOT"
  [ "$xt" = 23 ] && grep -q '^DRAFT-SPEC-CHECK ERROR: stopped by a signal' "$W/a/sig$s.txt" && [ "$(left "sig$s")" = 0 ] || why+="(d) $s: exit $xt, $(left "sig$s") processes left [$(tail -1 "$W/a/sig$s.txt" | cut -c1-160)]; "; done
sig sigKILL KILL "$ROOT"; for _ in $(seq 20); do [ "$(left sigKILL)" != 0 ] || break; sleep 0.5; done
[ "$(left sigKILL)" = 0 ] || why+="(d) KILL: $(left sigKILL) processes of the check still run after 10 s; "
sig redKILL KILL "$W/r9"; sleep 5; [ "$(left redKILL)" != 0 ] || why+="(red r9) with no watch on the outer process nothing runs 5 s after its KILL; "
for _ in $(seq 240); do [ "$(left redKILL)" != 0 ] || break; sleep 0.5; done
mkdir "$W/hand"; (cd "$W/hand" && "$ROOT/scripts/spec_check.sh" --inner > "$W/hand.txt" 2>&1); x1=$?; (cd "$W/hand" && "$ROOT/scripts/spec_check.sh" --inner "$W/hand" "$W/a/project" >> "$W/hand.txt" 2>&1); x2=$?
[ "$x1 $x2" = "24 24" ] && [ -z "$(ls -A "$W/hand")" ] || why+="(d) --inner by hand: exit $x1 $x2 [$(ls -A "$W/hand" | head -3 | tr '\n' ' ')]; "
# (e)
passed() { # passed HARNESS RUN OUTPUT DIR: the files of a check that this harness's evidence_guard passes, each copied alone into DIR
  local f n=0; mkdir "$4"
  for f in "$3" $(find "$2" -type f | LC_ALL=C sort); do
    n=$((n + 1)); cp -- "$f" "$4/file-$n"
    python3 -I -B "$1/scripts/evidence_guard.py" "$4/file-$n" > /dev/null 2>&1; [ $? = 1 ] || echo -n "$(basename "$f") "
  done; }
R=$(rd a); p=$(passed "$ROOT" "$R" "$W/a/out.txt" "$W/e"); [ -z "$p" ] || why+="(e) evidence_guard passes: $p; "
g=$(python3 -I -B "$ROOT/scripts/evidence_guard.py" "$R" 2>&1); [ $? = 1 ] && [ "$(grep -c 'inside a draft spec check' <<< "$g")" = "$(find "$R" -type f | wc -l)" ] || why+="(e) evidence_guard does not refuse every file of the run directory; "
g=$(cd "$R" && python3 -I -B "$ROOT/scripts/evidence_guard.py" spec_check.json 2>&1); grep -q 'inside a draft spec check' <<< "$g" || why+="(e) a file named from inside the run directory passes the directory rule; "
tail -1 "$W/a/out.txt" > "$W/last"; python3 -I -B "$ROOT/scripts/evidence_guard.py" "$W/last" > /dev/null 2>&1; [ $? = 1 ] || why+="(e) the output's last line passes; "
[ ! -e "$R/work" ] || why+="(e) unmarked work files are left; "
python3 -I -B "$ROOT/scripts/evidence_guard.py" "$ROOT/fixtures/conservation/$CH" > /dev/null 2>&1 || why+="(e) evidence_guard refuses the fixture's Challenge; "

# (f), (g)
[ "$(ex f)" = 21 ] && grep -q '^SPEC-MUT-CONFIG bad mutation.module' "$W/f/out.txt" || why+="(f) a name the C locale refuses, under $LOC: exit $(ex f) [$(tail -1 "$W/f/out.txt" | cut -c1-160)]; "
dg=$("$ROOT/scripts/spec_lock.sh" lock "$W/a/project" "$W/lock.sha256" | sed -n 's/.*manifest digest //p' | head -1)
[ -n "$dg" ] && grep -qx "draft manifest digest $dg" "$W/a/out.txt" || why+="(g) the lock of the same files has the digest $dg, the check printed [$(grep 'manifest digest' "$W/a/out.txt")]; "

# ---- the reds ------------------------------------------------------------------------------------------------------
p=$(passed "$W/r1" "$(rd a r1)" "$W/a/r1.txt" "$W/e-r1"); grep -q 'spec_mutation.log' <<< "$p" || why+="(red r1) unmarked logs are refused all the same; "
p=$(passed "$W/r2" "$R" "$W/a/out.txt" "$W/e-r2"); grep -q 'out.txt' <<< "$p" && grep -q 'spec_sat.log' <<< "$p" || why+="(red r2) a guard without the mark refuses them all the same; "
[ "$(ex a r3)" = 0 ] && [ -n "$(check_a "$(ex a r3)" r3)" ] || why+="(red r3) exit 0 for a passed draft (got $(ex a r3)) is not found; "
[ "$(ex c-sorry r4)" != 22 ] && grep -qE "^SPEC-MUT [^ ]*${k#kill_} KILLED" "$W/c-sorry/r4.txt" || why+="(red r4) without the axiom comparison: exit $(ex c-sorry r4), the sorry kill not taken [$(grep "${k#kill_}" "$W/c-sorry/r4.txt" | head -1 | cut -c1-160)]; "
[ "$(ex c-eval r5)" != 22 ] && [ -e "$(rd c-eval r5)/build.log" ] || why+="(red r5) without the lint the #eval draft exits $(ex c-eval r5) and is not built; "

[ "$(ex c-lake r6)" = 20 ] || why+="(red r6) without the Lake rule: exit $(ex c-lake r6), expected 20; "
grep -q '^DRAFT-SPEC-CHECK FAILED: spec_sat PASS, spec_mutation PASS, spec_code FAIL' "$W/f/r7.txt" || why+="(red r7) with the caller's locale: exit $(ex f r7), expected spec_mutation PASS (spec_code, whose name rule knows no locale, still refuses) [$(tail -1 "$W/f/r7.txt" | cut -c1-160)]; "
[ "$(ex d-def r8)" = 20 ] || why+="(red r8) without the export: exit $(ex d-def r8), expected 20 [$(tail -1 "$W/d-def/r8.txt" | cut -c1-160)]; "

if [ -z "$why" ]; then
  echo "c178_spec_check OK (a) the conservation spec with no lock: exit 20, the gate's lines ($nl killed) and counts, the DRAFT line first, no verdict.json; (b) a kill renamed: 21, SURVIVES; (c) ten drafts the gate or the lock refuses: 22, nothing built, no forged line; (d) no build, no export, another toolchain, logs unwritable, TERM, no HOME: 23; (e) evidence_guard refuses the output and every file of the run, copied alone; (f) the caller's locale changes nothing; (g) the lock's digest; reds (r1)-(r9) as described"
else
  echo "c178_spec_check WRONG $why"; exit 1
fi
