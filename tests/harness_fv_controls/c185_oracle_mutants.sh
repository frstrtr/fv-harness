#!/usr/bin/env bash
# c185_oracle_mutants.sh OUTDIR — control c185: scripts/oracle_mutants.py says which changes of the model a campaign notices, and
# says nothing better than it saw. On fixtures/conservation, whose mutation module lists 8 mutants, and its C++ campaign:
#   (a) the fixture as it is, from its own corpus: the six mutants that reach an export are SEEN, the two of Ledger.total, which no
#       export calls, are NOT IN THE ORACLE; exit 30; the project, the fuzz directory, the implementation and the corpus are
#       unchanged; scripts/evidence_guard.py refuses report.txt and report.json;
#   (b) a binding that calls the oracle and compares the implementation with itself: NOT SEEN, with the line "NO CHANGE OF THE
#       MODEL WAS NOTICED"; exit 31;
#   (c) a binding that takes the fee of its expected state from the implementation: the mutant of the fee is NOT SEEN, the one of the
#       balance is SEEN; exit 31;
#   (t) a binding whose `same` leaves the fee out: the driver looks behind `same`, so the mutant of the fee is STOPPED with
#       that reason, and the input found shows nothing without the change; exit 31; any other setup error stays an ERROR (asked of the function);
#   (d) an input reader that gives only the fee rate at the cap: the mutant of the cap is NOT SEEN; exit 31;
#   (e) a binding that stops the program when the fees differ, before the comparison: STOPPED with the reason, not SEEN; exit 31;
#   (f) a theorem in the model file that is false with the change: the model does not build, ERROR; exit 33;
#   (g) an implementation with a fault of its own: the unchanged campaign fails, and no change is run; exit 33;
#   (h) an export that uses a partial definition: no mutant is left out for its name, one of Ledger.total is run; two campaigns for
#       it, with different seeds;
#   (i) refused, exit 32, before any campaign: a mutation module that is not up to date, an unknown name for --only, --out inside
#       the project, no --runs, a project without a mutation section; a mutant in mutation.equivalent is listed and not run;
#   (j) a TERM during a campaign: exit 33, and none of its processes is left;
#   (k) one mutant of the eight, SEEN: exit 30, and the last line and report.json say that 1 of 8 was asked for; so does (c) with two;
#   (l) from no corpus: SEEN "after at least N inputs", N from 1; in (a), whose corpus shows it at once: "in the replay";
#   (r) a budget of one input, and the replay after the campaign finds the difference: said so, and no input is counted twice;
#   (m) the model's function stands in a namespace of its own inside the model's, which exports its name: an ERROR that names the function
#       and never NOT IN THE ORACLE, since an export uses it; exit 33. (A private one: the mutation module cannot name it, nothing builds.)
#   (n) a campaign that is killed is an ERROR and not STOPPED; so is a TVM executor over its time (asked of the function alone, with the
#       driver's own words);
#   (p) a fault of the implementation that the first campaign did not meet (this control plants it after that campaign): a line of its own
#       says that the project differs, exit 33; in (l) the input that was found shows nothing without the change;
#   (q) a change that leaves the compiled code as it is: NOT IN THE ORACLE (asked of the command with campaigns that this control makes up);
#   (s) a change that was noticed and left no input (campaigns made up, too): a line says that there was nothing to try again; exit 30;
#   (o) no place for the report, a full or a closed standard output: exit 33, never 1, the gate's FAIL.
# Red, one line of oracle_mutants.py broken at a time: any FAIL counted as SEEN (e); an ERROR passed over (f); the unchanged campaign not
# asked (g); the change not put into the model (a); every mutant run (a); a reader of the exports that does not say what it cannot
# follow (h); the module not compared with the generator (i); the child left running (j); the count of a failed batch taken from the driver (l); a name that is not there passed over (m); any end on an input
# STOPPED (n); the driver's word about `same` taken for an ERROR (t); Python's own exit (o); the found inputs not tried again (p); the same code passed over (q); nothing said about a campaign without an input (s); the line of (b) left out.
# Prints one line "c185_oracle_mutants OK|WRONG|ERROR ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:?usage: c185_oracle_mutants.sh OUTDIR}"
err() { echo "c185_oracle_mutants ERROR $*"; exit 1; }
mkdir -p "$OUT" && W=$(mktemp -d "$OUT/c185.XXXX") && W=$(cd "$W" && pwd) || err "cannot make a directory under $OUT"
SPEC=$ROOT/fixtures/conservation; CPP=$ROOT/fixtures/conservation_cpp; why=""
project() { mkdir "$W/$1" && cp -r "$SPEC" "$W/$1/lean" && cp -r "$CPP" "$W/$1/cpp" && rm -rf "${W:?}/$1/lean/.lake" || err "copy $1"; }
edit() { # edit FILE OLD NEW: the one place of OLD
  python3 -I - "$@" <<'P' || err "the text to change is not once in $1"
import sys
f, a, b = sys.argv[1:]; s = open(f).read(); assert s.count(a) == 1; open(f, "w").write(s.replace(a, b))
P
}
om() { # om NAME WANT-EXIT ARGS...: on W/NAME, 20,000 inputs, from the fixture's corpus; the output in NAME.txt
  local n=$1 want=$2 rc; shift 2
  "$ROOT/scripts/oracle_mutants.py" --lean-project "$W/$n/lean" --cmake-dir "$W/$n/cpp/fuzz" --target diff_transfer --runs 20000 --corpus "$CPP/fuzz/corpus" --out "$W/$n" "$@" > "$W/$n.txt" 2>&1; rc=$?
  [ "$rc" = "$want" ] || why+="($n) exit $rc, want $want: $(tail -2 "$W/$n.txt" | tr '\n' ' ' | cut -c1-300); "; }
has() { local n=$1 t; shift; for t; do grep -qE "$t" "$W/$n.txt" || why+="($n) no line [$t]; "; done; }
tree() { (cd "$1" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum; find "$1" | wc -l); }
SELF='  return State{fv_oracle_transfer_a(s.a, s.b, s.fee, op.amt, op.bps),
               fv_oracle_transfer_b(s.a, s.b, s.fee, op.amt, op.bps),
               fv_oracle_transfer_fee(s.a, s.b, s.fee, op.amt, op.bps)};'

# (a) in place: the fixture itself, no copy
mkdir "$W/a"; b0="$(tree "$SPEC") $(tree "$CPP")"
"$ROOT/scripts/oracle_mutants.py" --lean-project "$SPEC" --cmake-dir "$CPP/fuzz" --target diff_transfer --runs 20000 --corpus "$CPP/fuzz/corpus" --out "$W/a" > "$W/a.txt" 2>&1; rc=$?
[ $rc = 30 ] || why+="(a) exit $rc, want 30: $(tail -2 "$W/a.txt" | tr '\n' ' ' | cut -c1-300); "
has a '^DEVELOPMENT RUN — NOT COUNTABLE' '^SEEN +feeOf_mut1 ' '^SEEN +transfer_mut1 ' '^SEEN +transfer_mut2 ' '^SEEN +transfer_mut3 ' '^SEEN +transfer_mut4 ' '^SEEN +transfer_mut5 ' \
  '^NOT IN THE ORACLE +Ledger.total_mut1 ' '^NOT IN THE ORACLE +Ledger.total_mut2 ' '^SEEN 6 of the 6 changes' '^passed over +1 x \*, 1 x /, 2 x number: ' '^ORACLE-MUTANTS ALL SEEN: .*; the generator passes over 4 places of the model$'
[ "$b0" = "$(tree "$SPEC") $(tree "$CPP")" ] || why+="(a) the fixture has changed; "
for f in report.txt report.json; do python3 -I "$ROOT/scripts/evidence_guard.py" "$W"/a/oracle-mutants.*/$f > "$W/guard.txt" 2>&1; rc=$?
  { [ $rc = 1 ] && grep -q "^REFUSED .*/$f: " "$W/guard.txt"; } || why+="(a) evidence_guard.py on $f: exit $rc; "; done
[ "$(jq -r '[.changes[].campaigns[].code] + [.unchanged[0].code] | (map(select(. != null)) | unique | length)' "$W"/a/oracle-mutants.*/report.json)" = 7 ] || why+="(a) the seven oracles do not have seven different codes; "

project b; edit "$W/b/cpp/fuzz/binding.hpp" "$SELF" '  (void)fv_oracle_transfer_a(s.a, s.b, s.fee, op.amt, op.bps); (void)fv_oracle_transfer_b(s.a, s.b, s.fee, op.amt, op.bps);
  (void)fv_oracle_transfer_fee(s.a, s.b, s.fee, op.amt, op.bps); return ledger::transfer(s, op.amt, op.bps);'
om b 31 --only transfer_mut2; has b '^NOT SEEN +transfer_mut2 ' 'not shown by this campaign' '^NO CHANGE OF THE MODEL WAS NOTICED'
project c; edit "$W/c/cpp/fuzz/binding.hpp" 'fv_oracle_transfer_fee(s.a, s.b, s.fee, op.amt, op.bps)};' 'ledger::transfer(s, op.amt, op.bps).fee};'
om c 31 --only transfer_mut2,transfer_mut5; has c '^SEEN +transfer_mut2 ' '^NOT SEEN +transfer_mut5 ' '^ORACLE-MUTANTS COMPLETE OF THOSE ASKED FOR \(2 of 8 mutants\): '
! grep -q '^NO CHANGE' "$W/c.txt" || why+="(c) the line of (b), although a change was seen; "
project t; edit "$W/t/cpp/fuzz/binding.hpp" ' && x.fee == y.fee;' ';'
om t 31 --only transfer_mut5; has t '^unchanged +no mismatch' '^STOPPED +transfer_mut5 ' 'setup: `same` must be bit-exact, and calls two states equal that have fee=' '^Without a change, none of the 1 inputs found '
project d; edit "$W/d/cpp/fuzz/binding.hpp" 'return Op{fvfuzz::pick_u64(in), fvfuzz::pick_u64(in)};' 'return Op{fvfuzz::pick_u64(in), 10000};'
om d 31 --only feeOf_mut1; has d '^NOT SEEN +feeOf_mut1 '
project e; edit "$W/e/cpp/fuzz/binding.hpp" '  return x.a == y.a &&' '  if (x.fee != y.fee) __builtin_trap();   // on an input: the warm-up call compares nothing
  return x.a == y.a &&'
om e 31 --only transfer_mut5; has e '^STOPPED +transfer_mut5 '
project f; edit "$W/f/lean/spec/challenge/FVSpec/Ledger.lean" 'end FV' 'theorem cap_example : feeOf 10 10000 = 10 ∧ feeOf 10 20000 = 10 := by decide

end FV'
om f 33 --only feeOf_mut1; has f '^ERROR +feeOf_mut1 ' '^unchanged +no mismatch'
project g; edit "$W/g/cpp/impl/ledger.hpp" 'l.fee + f}' 'l.fee + f + 1}'
om g 33; has g 'without a change the campaign does not PASS'; ! grep -qE '^(SEEN|NOT SEEN)' "$W/g.txt" || why+="(g) a change was run; "
project h; edit "$W/h/lean/spec/challenge/FVSpec/Oracle.lean" '  (transfer ⟨a.toNat, b.toNat, fee.toNat⟩ amt.toNat bps.toNat).a.toUInt64' '  (transfer ⟨a.toNat, b.toNat, fee.toNat⟩ amt.toNat bps.toNat).a.toUInt64 + down 3'
edit "$W/h/lean/spec/challenge/FVSpec/Oracle.lean" '@[export fv_oracle_transfer_a]' 'partial def down (n : Nat) : UInt64 := if n = 0 then 0 else down (n - 1)

@[export fv_oracle_transfer_a]'
om h 31 --only Ledger.total_mut1 --tries 2; has h '^the exports use a definition that has no text to follow' '^NOT SEEN +Ledger.total_mut1 '
[ "$(jq '[.unchanged[].seed, .changes[0].campaigns[].seed] | unique | length' "$W"/h/oracle-mutants.*/report.json)" = 4 ] || why+="(h) the four campaigns do not have four seeds; "

project i; om i 32 --only transfer_mut9; has i 'no mutant transfer_mut9'
sed -i 's/ l\.a - x,/ l.a - x ,/' "$W/i/lean/spec/challenge/FVSpec/Ledger.lean"; om i 32; has i 'is not what scripts/spec_mutate.py prints'
project i2; jq 'del(.mutation)' "$SPEC/comparator.json" > "$W/i2/lean/comparator.json"; om i2 32; has i2 'no mutation section'
jq '.mutation.equivalent = [{mutant: "transfer_mut1", reason: "a reason for this control"}]' "$SPEC/comparator.json" > "$W/i2/lean/comparator.json"
om i2 31 --only transfer_mut1; has i2 '^EQUIVALENT +transfer_mut1 '
om i2 32 --out "$W/i2/lean"; has i2 'is inside'
"$ROOT/scripts/oracle_mutants.py" --lean-project "$SPEC" --cmake-dir "$CPP/fuzz" --target diff_transfer --out "$W" > "$W/i3.txt" 2>&1; rc=$?
[ $rc = 32 ] || why+="(i3) without --runs: exit $rc, want 32; "
[ -z "$(find "$W/i" "$W" -maxdepth 1 -name 'oracle-mutants.*')" ] || why+="(i) a refused call left a run directory; "

mkdir "$W/j"; env --default-signal=TERM "$ROOT/scripts/oracle_mutants.py" --lean-project "$SPEC" --cmake-dir "$CPP/fuzz" --target diff_transfer --runs 2000000000 --out "$W/j" > "$W/j.txt" 2>&1 & p=$!
for _ in $(seq 1800); do grep -qs '^#' "$W"/j/oracle-mutants.*/unchanged-1/run/campaign.log && break; kill -0 $p 2>/dev/null || break; sleep 0.1; done   # until the campaign runs
here() { local d c; for d in /proc/[0-9]*; do c=$(tr '\0' ' ' 2> /dev/null < "$d/cmdline") || continue; [[ "$c" != *"$W/j/"* ]] || echo "${d#/proc/}"; done; }
[ -n "$(here)" ] || why+="(j) no process of the campaign was found while it ran; "
kill -TERM $p 2>/dev/null; wait $p; rc=$?
[ $rc = 33 ] || why+="(j) exit $rc after a TERM, want 33; "; has j 'stopped by SIGTERM'
for _ in $(seq 100); do left=$(here); [ -z "$left" ] && break; sleep 0.1; done; [ -z "$left" ] || why+="(j) processes left: $(tr '\n' ' ' <<< "$left"); "

project k; om k 30 --only transfer_mut2; has k '^SEEN +transfer_mut2 ' '^ORACLE-MUTANTS ALL SEEN OF THOSE ASKED FOR \(1 of 8 mutants\): '
[ "$(jq -c .asked "$W"/k/oracle-mutants.*/report.json) $(jq -c .asked.all "$W"/a/oracle-mutants.*/report.json)" = '{"mutants":1,"of":8,"all":false} true' ] || why+="(k) report.json does not say what was asked for; "

bare() { # bare NAME WANT-EXIT ARGS...: as om, from no corpus
  local n=$1 want=$2 rc; shift 2
  "$ROOT/scripts/oracle_mutants.py" --lean-project "$W/$n/lean" --cmake-dir "$W/$n/cpp/fuzz" --target diff_transfer --runs 20000 --out "$W/$n" "$@" > "$W/$n.txt" 2>&1; rc=$?
  [ "$rc" = "$want" ] || why+="($n) exit $rc, want $want: $(tail -2 "$W/$n.txt" | tr '\n' ' ' | cut -c1-300); "; }
project l; bare l 30 --only transfer_mut1; has l '^SEEN +transfer_mut1 ' '^ +after at least [1-9][0-9]* inputs$' '^Without a change, none of the 1 inputs found shows a difference'
# With the balance a = 0 transfer_mut1 differs where the amount is not 0: 7 bytes at least, and from an empty corpus libFuzzer starts with 4 at
# most. It is also the class "amount exceeds the balance", and an input of each class is kept for the replay.
project r; edit "$W/r/cpp/fuzz/binding.hpp" 'State{fvfuzz::pick_u64(in), ' 'State{0 * fvfuzz::pick_u64(in), '; sed -i 's/^retain_runs = .*/retain_runs = 20000/' "$W/r/cpp/fuzz/fv.toml"
bare r 30 --runs 1 --only transfer_mut1; has r '^SEEN +transfer_mut1 ' '^ +after the [12] inputs of the campaign, in the replay of those made for the classes$'
has a '^ +at once, in the replay before the campaign$'

again() { python3 -I -B "$ROOT/scripts/spec_mutate.py" "$W/$1/lean" > "$W/$1.mutants" 2> "$W/$1.err" && cp "$W/$1.mutants" "$W/$1/lean/spec/challenge/Mutants.lean" || why+="($1) setup: no mutation module: $(head -c 200 "$W/$1.err"); "; }
L=spec/challenge/FVSpec/Ledger.lean
project m; edit "$W/m/lean/$L" '/-- Fee on `x`' 'namespace Fees
/-- Fee on `x`'; edit "$W/m/lean/$L" ' x * min bps 10000 / 10000' ' x * min bps 10000 / 10000
end Fees
export Fees (feeOf)'; again m
om m 33 --only feeOf_mut1; has m '^unchanged +no mismatch' '^ERROR +feeOf_mut1 ' 'no definition FV.feeOf, '

project n; edit "$W/n/cpp/fuzz/binding.hpp" '  return x.a == y.a &&' '  if (x.fee != y.fee) std::raise(SIGKILL);
  return x.a == y.a &&'; sed -i '0,/^#include/s//#include <csignal>\n#include/' "$W/n/cpp/fuzz/binding.hpp"
bare n 33 --only transfer_mut5; has n '^ERROR +transfer_mut5 ' '^ +fuzzer exited 137$'
T="an input exceeded the per-input timeout (\${T_NOW:-\$T_OUT} s): the executor's time, not a finding"
[ "$(grep -cF "$T" "$ROOT/fuzz/run_fuzz.sh")" = 2 ] || why+="(n) run_fuzz.sh has other words for a TVM executor over its time; "
x=$(python3 -I -B - "$ROOT/scripts" "$T" 2>&1 <<'P'
import sys
sys.path.insert(0, sys.argv[1])
import oracle_mutants as o
print(o.result(3, "TON-TVM reference executor: " + sys.argv[2], True), o.result(3, "fuzzer exited 137", True), o.result(3, "fuzzer exited 132", True),
      o.result(3, "setup: `same` must be bit-exact, and", False), o.result(3, "setup: the driver was stopped", False), sep=",")
P
); [ "$x" = "ERROR,ERROR,STOPPED,STOPPED,ERROR" ] || why+="(n), (t) the function says [$x]; "

project p; mkdir "$W/q"; cat > "$W/pq.py" <<'P'
"""pq.py SCRIPTS IMPL|- ARGS...: the command; after the unchanged campaign the fault is planted in IMPL, or with - all campaigns are made up"""
import pathlib, sys
sys.path.insert(0, sys.argv[1])
import oracle_mutants as o
impl = sys.argv[2]
real = o.Runs.campaign
def planted(self, name, text, **k):
    r = real(self, name, text, **k)
    if name == "unchanged-1":
        p = pathlib.Path(impl); s = p.read_text(); assert s.count("l.fee + f}") == 1
        p.write_text(s.replace("l.fee + f}", "l.fee + f + (l.a != amt)}"))   # not on the empty input, and on each that the change differs on
    return r
def made_up(self, name, text, **k):
    (self.top / name / "run").mkdir(parents=True)
    seen = impl == "-seen" and not name.startswith("unchanged")
    return o.SEEN if seen else o.NOT_SEEN, {"exit": int(seen), "detail": "oracle/implementation mismatch" if seen else "no mismatch", "seed": 1, "inputs": 1, "seconds": 0,
                                            "code": name if seen else "same", "records": name}
o.Runs.campaign = made_up if impl in ("-", "-seen") else planted
if impl in ("-", "-seen"):
    o.Runs.reached = lambda self, run: ({"FV.feeOf"}, None)
sys.argv = ["oracle_mutants.py", *sys.argv[3:]]
sys.exit(o.main())
P
python3 -I -B "$W/pq.py" "$ROOT/scripts" "$W/p/cpp/impl/ledger.hpp" --lean-project "$W/p/lean" --cmake-dir "$W/p/cpp/fuzz" --target diff_transfer --runs 20000 --out "$W/p" --only transfer_mut1 > "$W/p.txt" 2>&1; rc=$?
[ $rc = 33 ] || why+="(p) exit $rc, want 33: $(tail -2 "$W/p.txt" | tr '\n' ' ' | cut -c1-300); "
has p '^SEEN +transfer_mut1 ' '^A FINDING ABOUT THE PROJECT: .*oracle/implementation mismatch'; [ -n "$(ls -A "$W"/p/oracle-mutants.*/found-inputs 2>/dev/null)" ] || why+="(p) the input is not kept; "
python3 -I -B "$W/pq.py" "$ROOT/scripts" - --lean-project "$SPEC" --cmake-dir "$CPP/fuzz" --target diff_transfer --runs 1 --out "$W/q" --only feeOf_mut1 > "$W/q.txt" 2>&1; rc=$?
[ $rc = 31 ] || why+="(q) exit $rc, want 31: $(tail -2 "$W/q.txt" | tr '\n' ' ' | cut -c1-300); "
has q '^NOT IN THE ORACLE +feeOf_mut1 ' "compiled code is the same"
mkdir "$W/s"; python3 -I -B "$W/pq.py" "$ROOT/scripts" -seen --lean-project "$SPEC" --cmake-dir "$CPP/fuzz" --target diff_transfer --runs 1 --out "$W/s" --only feeOf_mut1 > "$W/s.txt" 2>&1; rc=$?
[ $rc = 30 ] || why+="(s) exit $rc, want 30: $(tail -2 "$W/s.txt" | tr '\n' ' ' | cut -c1-300); "
has s '^SEEN +feeOf_mut1 ' '^1 campaign\(s\) that ended on a change left no input to try again'; ! grep -q 'left no input' "$W/a.txt" "$W/l.txt" || why+="(s) said although an input was left; "

O=("$ROOT/scripts/oracle_mutants.py" --lean-project "$SPEC" --cmake-dir "$CPP/fuzz" --target diff_transfer --runs 1 --out "$W/o"); mkdir "$W/o"
python3 -I -B "${O[@]}" --only none > /dev/full 2> "$W/o1.txt"; rc=$?; [ $rc = 33 ] && has o1 'no complete report: OSError' || why+="(o) a full standard output: exit $rc, want 33; "
python3 -I -B "${O[@]}" --only none >&- 2> "$W/o2.txt"; rc=$?; [ $rc = 33 ] || why+="(o) no standard output: exit $rc, want 33; "   # without env, which may put /dev/null there
(ulimit -f 0; "${O[@]}" 2>&1; echo "exit $?") | cat > "$W/o3.txt"; has o3 '^exit 33$' 'no complete report: OSError'

if [ -z "$why" ]; then
  echo "c185_oracle_mutants OK (a) six changes of the model SEEN, two not in the oracle, the inputs unchanged, the report refused as evidence; NOT SEEN: (b) a binding that compares the implementation with itself, with its own line, (c) a field that is taken from the implementation, (d) a rule that the input reader never meets; (e) STOPPED for another reason, not SEEN; (f) a changed model that does not build: ERROR; (g) the unchanged campaign fails: nothing else is run; (h) an export that cannot be followed: no mutant left out, another seed for each campaign; (i) five refusals, an equivalent mutant not run; (j) a TERM leaves no process; (k) with --only the last line says how many of the mutants were asked for; (l) without a corpus the inputs are counted; (r) a find of the replay after the campaign is named as one; (m) a function in a namespace of its own is an ERROR; (n) a killed campaign is an ERROR; (o) no place for the report: 33; (p) a fault of the project met on the way: said, and kept; (q) the same compiled code: not in the oracle; (t) a field that \`same\` leaves out: STOPPED, with the driver's reason"
else echo "c185_oracle_mutants WRONG $why"; exit 1; fi
