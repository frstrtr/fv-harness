#!/usr/bin/env bash
# run_jvm_controls.sh OUTDIR — controls for --lang jvm (examples/risk-limit-jvm: the risk-limit spec, a Java and
# a Kotlin implementation, Jazzer v0.30.0 on the pinned JDK 21, the harness's loop fuzz/jvm/fv/FvDiff.java):
#   c96_jvm_clean     the correct Java implementation: PASS over 200,000 executions; the JDK and Jazzer trees recorded
#                     and equal to their pins; the edge-case classification and the class-guided retention ran
#                     (fv/FvClassify.java, the binding's describe());
#   c97_jvm_kotlin    the correct Kotlin implementation (ULong arithmetic) with --jobs 2 and the corpus merge (no
#                     --no-merge, on a copied corpus): PASS, two workers, the merge successful in one attempt, kotlinc
#                     2.4.21 and its tree recorded. Red (RUN/tmp mounted as the /tmp of every worker's jail): a worker
#                     ends at its start, its JVM cannot attach Jazzer's agent, and the run is ERROR;
#   c98_jvm_drift     a reduction that removes one unit less: FAIL (oracle/implementation mismatch);
#   c99_jvm_wrap      the check adds before comparing: Java longs wrap silently, a mismatch, FAIL;
#   c100_jvm_pins     pins, refusals, error attribution, limits and integrity:
#                     (a) a JDK tree other than FV_JDK21_TREE_SHA256, (b) a kotlinc tree other than its pin with Kotlin
#                     sources: ERROR before anything is built; (c) a binding defining its own fuzzerTestOneInput: ERROR
#                     (hygiene); (d) an implementation that throws: FAIL "java exception", its Crash_*.java reproducer in
#                     RUN/jvm/reproducers; (e) an implementation class in package fv spelled `package/**/fv;` and (g) one
#                     in com.code_intelligence spelled with spaces: ERROR, from the compiled output; (f) a pin unset:
#                     ERROR; (h) a binding that throws in makeOp: ERROR naming makeOp (the binding's, not the
#                     implementation's), its input kept as binding-error-*; (h2) an oracle function declared with 17
#                     arguments: ERROR; (i) a file added to the compiled classes after the build (test hook
#                     FV_TEST_HOOK_JVM_EDIT): ERROR at the verdict; (j) an implementation that tries to write into every
#                     class path directory of the run: PASS and nothing written (read-only); (k) an implementation that
#                     loops forever on an edge value, with timeout = 3: FAIL "HANG: input exceeded 3 s", libFuzzer's
#                     alarm, and its stated timeout value 3 (the gate's -timeout is the one in effect); (l1) an unbounded heap allocation: FAIL
#                     "java exception: ... Out of memory ... (caused by java.lang.OutOfMemoryError)", the crash artifact
#                     and Crash_*.java kept, the JVM's maximum heap at the gate's -Xmx; (l2) 1.2 GB outside the heap
#                     and the direct-buffer limit (Unsafe) past rss_limit_mb = 1000: FAIL "OOM ... limit: 1000Mb", used past it; (p) implementation code
#                     reached from the binding's makeOp overflows the stack: FAIL "java exception: ... Stack overflow ...
#                     (caused by java.lang.StackOverflowError)"
#                     (not the binding's ERROR); (q) Java then Kotlin in one reused --out: both PASS, the second run's
#                     wrapper its own (kotlin-stdlib on its class path); (n) rss_limit_mb = 1000: (n1) the correct
#                     implementation PASSes, its peak RSS printed (at or above 800 MB: ERROR "host too close"), (n2) a
#                     700 MB native leak: FAIL "OOM ... limit: 1000Mb" (the gate's -rss_limit_mb is the one in effect); (o) a run sent TERM during its
#                     campaign: exit 130, and its run directory writable again (removable);
#                     Not covered here: a top-up batch (it needs a worker whose corpus replay outgrew its count, which
#                     depends on timing); that path is the language-independent one of fuzz/run_fuzz.sh, covered by
#                     c138 (C++).
#   c101_jvm_coverage a mismatch behind a 64-bit equality in Java code only: reached (Jazzer instruments it);
#   c151_jvm_env      the JVM's influence channels: (a) Java and (b) Kotlin with the caller's CLASSPATH, JAVA_HOME,
#                     JAVACMD, JAVA_TOOL_OPTIONS, _JAVA_OPTIONS, JDK_JAVA_OPTIONS, JAVA_OPTS, JAVA_FUZZER_CLASSPATH and
#                     JAZZER_* set (each agent option a -javaagent that leaves a marker file, JAZZER_DUMP_CLASSES_DIR a
#                     directory under the markers), and a planted risk/Risk.class and jar in the implementation
#                     directory's parent and in the caller's working directory: PASS, no marker, no "Picked up" line,
#                     no override recorded, the same compiled classes as the clean run, the caller's directory
#                     unchanged. The clean re-exec drops all of these first; of them, JAVA_TOOL_OPTIONS,
#                     _JAVA_OPTIONS, JDK_JAVA_OPTIONS, JAVA_OPTS and JAVACMD were seen live in a red run without the
#                     defences, the class path ones and the planted class were not (the class path is explicit).
#                     (c) a site file (config/hosts.env) that exports JAVA_TOOL_OPTIONS: ERROR before anything is
#                     built, no marker; (d) a site file that exports a name on no refusal list (C151_PROBE), with a
#                     binding that refuses to load when it sees it: PASS (only the per-process env -i keeps it out).
# Also prints a "jvm_min_jdk" NOTE line: Jazzer v0.30.0 fuzzing a Java 8 class on the other JDK installed (Temurin 8).
# Prints one "ID RESULT DETAIL" line per control; SKIP without the JVM toolchain (WRONG when jvm is in
# FV_REQUIRE_LANGS). Exit 0 iff none is WRONG.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$ROOT/tests/harness_fv_controls/lib_classes.sh"   # classes_ok: a clean run's classification ran to the end
. "$ROOT/scripts/lib.sh"
OUT="$1"; mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
LOCK="$ROOT/locks/risk-limit.sha256"; LEAN="$ROOT/examples/risk-limit/lean"; X="$ROOT/examples/risk-limit-jvm"
JDK="${FV_JDK21_HOME:-$FV_ROOT/jdk-${FV_JDK21_VERSION:-21.0.13.1+2}}"; JZ="${FV_JAZZER_HOME:-$FV_ROOT/jazzer-${FV_JAZZER_VERSION:-0.30.0}}"
ALL="c96_jvm_clean c97_jvm_kotlin c98_jvm_drift c99_jvm_wrap c100_jvm_pins c101_jvm_coverage c151_jvm_env"
fails=0
# A campaign on a CHANGED binding (another fv.toml or RiskBinding.java) runs on the unpinned copy of the spec (lib_unpinned.sh:
# never countable, CLOSE refuses it): UNPIN=1 jrun ... Every other campaign runs on the shipped spec, whose lock signs the binding.
. "$ROOT/tests/harness_fv_controls/lib_unpinned.sh"
unpinned_specs "${OUT:?}/unpinned" risk-limit="$LEAN" || { echo "unpinned_specs WRONG the unpinned spec could not be made"; fails=1; }
UENV=("${UP_ENV[@]}")
if [ ! -x "$JDK/bin/javac" ] || [ ! -x "$JZ/jazzer" ]; then
  for c in $ALL; do
    if [[ " ${FV_REQUIRE_LANGS:-} " == *" jvm "* ]]; then echo "$c WRONG required language jvm (FV_REQUIRE_LANGS) but no JDK 21 / Jazzer ($JDK, $JZ)"; fails=1
    else echo "$c SKIP jvm toolchain not installed ($JDK, $JZ; docs/LANGUAGES.md)"; fi
  done
  exit $fails
fi
Z=$(printf '0%.0s' {1..64})

jrun() { # jrun ID IMPL_DIR HARNESS FUZZ_DIR -- ARGS...: one campaign (from OUT/ID/cwd) on a copy of the spec
  # (--no-merge unless JRUN_MERGE=1)
  local id="$1" impl="$2" h="${3:-$ROOT}" fz="${4:-$X/fuzz}" nm=--no-merge; shift 4; [ "${1:-}" = -- ] && shift
  [ "${JRUN_MERGE:-0}" != 1 ] || nm=
  local lk="$LOCK" ue=(); [ -z "${UNPIN:-}" ] || { lk=$(up_lock risk-limit); ue=("${UENV[@]}"); }   # UNPIN=1: the unpinned spec
  rm -rf "${OUT:?}/${id:?}"; runcopies "$id" || return 97
  (cd "$OUT/$id/cwd" && env "${ue[@]}" "$h/fuzz/run_fuzz.sh" --lang jvm --lean-project "$OUT/$id/lean" --lock "$lk" --cmake-dir "$fz" \
    --target diff_risk --impl-dir "$impl" --corpus "$OUT/$id/corpus" ${nm:+"$nm"} --out "$OUT/$id/run" "$@") > "$OUT/$id/run_fuzz.out" 2>&1
}
# Setup failures (a copy, a fixture, a patch of the control's own that did not apply) are ERROR "(case) setup: ...",
# never WRONG: JSETUP lists the run ids whose copies failed, se and se151 the setup failures of c100 and c151.
JSETUP=""; se=""; se151=""
runcopies() { # runcopies ID: OUT/ID/cwd, the Lean project (without .lake; UNPIN=1: the unpinned one) and the corpus; a failure is recorded in JSETUP
  local src="$LEAN"; [ -z "${UNPIN:-}" ] || src=$(up_lean risk-limit)
  { mkdir -p "$OUT/$1/cwd" && cp -r "$src" "$OUT/$1/lean" && rm -rf "${OUT:?}/$1/lean/.lake" && cp -r "$X/fuzz/corpus" "$OUT/$1/corpus"; } \
    || { JSETUP+="$1 "; return 1; }
}
jsetup() { [[ " $JSETUP" == *" $1 "* ]]; }   # jsetup ID: the copies of run ID failed
fuzzdir() { # fuzzdir DIR [FV_TOML_FUZZ_LINES]: a copy of the example's fuzz directory, with [fuzz] settings appended
  rm -rf "${1:?}"; cp -r "$X/fuzz" "$1" && { [ -z "${2:-}" ] || { printf '\n[fuzz]\n%s\n' "$2" >> "$1/fv.toml" && grep -qxF "$2" "$1/fv.toml"; }; }
}
mm() { grep -h -A4 -m1 'diff-oracle: MISMATCH' "$OUT/$1/run/campaign.log" "$OUT/$1/run/replay.log" 2>/dev/null | grep -E 'op |oracle|impl' | tr -s ' ' | tr '\n' ';' | cut -c1-220; }
execs() { # executions to the finding: final stats, else the last status line; "replay" if found there
  local r="$OUT/$1/run" n
  if grep -q 'diff-oracle: MISMATCH\|== Java Exception' "$r/replay.log" 2>/dev/null; then echo replay; return; fi
  n=$(grep -E '^stat::number_of_executed_units' "$r/campaign.log" 2>/dev/null | tail -1 | grep -oE '[0-9]+$')
  [ -n "$n" ] || n=$(grep -oE '^#[0-9]+' "$r/campaign.log" 2>/dev/null | tail -1 | tr -d '#')
  echo "${n:-unknown}"
}
variant() { # variant DIR SED_EXPR: a copy of the correct Java implementation with one change; fails unless the copy and
  # the edit both applied (cmp exits 1 only for two readable files that differ)
  rm -rf "${1:?}"; cp -r "$X/impl" "$1" && sed -i "$2" "$1/risk/Risk.java" && { cmp -s "$X/impl/risk/Risk.java" "$1/risk/Risk.java"; [ $? -eq 1 ]; }
}
hcopy() { # a copy of the harness; its site file writable (a deployment may install it read-only), as the controls edit it
  rm -rf "${1:?}"; mkdir -p "$1" && bash "$ROOT/tests/harness_fv_controls/lib_copy.sh" "$1" --exclude=./tests/harness_fv_controls/logs \
    && [ -x "$1/fuzz/run_fuzz.sh" ] && { [ ! -e "$1/config/hosts.env" ] || chmod u+w "$1/config/hosts.env"; }
}
# A JVM tool for the control's own fixtures (the agent and planted jars): a clean environment, offline, its own /tmp.
jtool() { local t="$OUT/.jtool-tmp"; mkdir -p "$t"; capped bwrap --dev-bind / / --unshare-net --bind "$t" /tmp -- env -i PATH=/usr/bin:/bin HOME="$t" "$@"; }

# --- c96, c97 ---
jrun c96_jvm_clean "$X/impl" "" "" -- --runs 200000; rc=$?; j="$OUT/c96_jvm_clean/run/fuzz.json"
if jsetup c96_jvm_clean; then echo "c96_jvm_clean ERROR setup: the run's copies failed"; fails=1
elif [ $rc -eq 0 ] && jq -e --arg t "$FV_JDK21_TREE_SHA256" --arg z "$FV_JAZZER_TREE_SHA256" '.verdict == "PASS" and .lang == "jvm"
     and .jvm.jdk_tree_sha256 == $t and .jvm.jazzer_tree_sha256 == $z and .jvm.kotlinc == null
     and .env.trees.jdk21.match == "yes" and .env.trees.jazzer.match == "yes" and .env.overrides == []' "$j" > /dev/null && classes_ok "$j"; then
  echo "c96_jvm_clean OK $(jq -r '"\(.jvm.jdk); Jazzer \(.jvm.jazzer); \(.classes.classes | length) classes, retention \(.classes.retention.replayed) replayed; total_executions=\(.total_executions)"' "$j")"
else
  echo "c96_jvm_clean WRONG exit=$rc $(jq -c '{verdict, detail, jvm}' "$j" 2>/dev/null | cut -c1-300) $(classes_why "$j")"; fails=1
fi
JRUN_MERGE=1 jrun c97_jvm_kotlin "$X/impl-kotlin" "" "" -- --runs 200000 --jobs 2; rc=$?; j="$OUT/c97_jvm_kotlin/run/fuzz.json"
mg97=$(grep -c '^MERGE-OUTER: successful in 1 attempt(s)$' "$OUT/c97_jvm_kotlin/run/merge.log" 2>/dev/null)
if jsetup c97_jvm_kotlin; then echo "c97_jvm_kotlin ERROR setup: the run's copies failed"; fails=1
elif [ $rc -eq 0 ] && jq -e --arg k "$FV_KOTLINC_TREE_SHA256" '.verdict == "PASS" and (.jvm.kotlinc // "" | contains("2.4.21"))
     and .jvm.kotlinc_tree_sha256 == $k and .env.trees.kotlinc.match == "yes" and .jobs == 2 and (.workers | length) == 2' "$j" > /dev/null \
   && [ "${mg97:-0}" = 1 ] && classes_ok "$j"; then
  echo "c97_jvm_kotlin OK $(jq -r '"\(.jvm.kotlinc); 2 workers, total_executions=\(.total_executions)"' "$j"); merge successful in 1 attempt, corpus $(ls "$OUT/c97_jvm_kotlin/corpus" | wc -l) files"
else
  echo "c97_jvm_kotlin WRONG exit=$rc merge_ok=${mg97:-0} $(jq -c '{verdict, detail, jobs, workers: (.workers | length?), kotlinc: .jvm.kotlinc}' "$j" 2>/dev/null | cut -c1-300) $(classes_why "$j")"; fails=1
fi

# --- c98, c99 ---
for c in "c98_jvm_drift impl-drift" "c99_jvm_wrap impl-wrap"; do
  set -- $c
  jrun "$1" "$X/$2" "" "" -- --runs 200000 --time 1800; rc=$?; j="$OUT/$1/run/fuzz.json"
  if jsetup "$1"; then echo "$1 ERROR setup: the run's copies failed"; fails=1
  elif [ $rc -eq 1 ] && jq -e '.detail | contains("oracle/implementation mismatch")' "$j" > /dev/null; then
    echo "$1 OK FAIL after $(execs "$1") executions (budget 200,000): $(mm "$1")"
  else
    echo "$1 WRONG exit=$rc $(jq -c '{verdict, detail}' "$j" 2>/dev/null)"; fails=1
  fi
done

# --- c100 ---
r=""
H="$OUT/c100a-harness"; hcopy "$H" || se+="(a) setup: the harness copy failed; "; sed -i "s/^FV_JDK21_TREE_SHA256=.*/FV_JDK21_TREE_SHA256=\"$Z\"/" "$H/config/pins.env"
grep -q "^FV_JDK21_TREE_SHA256=\"$Z\"" "$H/config/pins.env" || se+="(a) setup: the JDK pin edit did not apply; "
jrun c100a_jdk_pin "$X/impl" "$H" "" -- --runs 100; rc=$?; j="$OUT/c100a_jdk_pin/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("the jdk21 toolchain tree") and contains("not the host'"'"'s pin")' "$j" > /dev/null && [ ! -e "$OUT/c100a_jdk_pin/run/jvm" ] && [ ! -e "$OUT/c100a_jdk_pin/run/build" ]; } \
  || r+="(a) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)]; "
H="$OUT/c100b-harness"; hcopy "$H" || se+="(b) setup: the harness copy failed; "; sed -i "s/^FV_KOTLINC_TREE_SHA256=.*/FV_KOTLINC_TREE_SHA256=\"$Z\"/" "$H/config/pins.env"
grep -q "^FV_KOTLINC_TREE_SHA256=\"$Z\"" "$H/config/pins.env" || se+="(b) setup: the kotlinc pin edit did not apply; "
jrun c100b_kotlinc_pin "$X/impl-kotlin" "$H" "" -- --runs 100; rc=$?; j="$OUT/c100b_kotlinc_pin/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("the kotlinc toolchain tree") and contains("not the host'"'"'s pin")' "$j" > /dev/null \
  && [ ! -e "$OUT/c100b_kotlinc_pin/run/jvm" ] && [ ! -e "$OUT/c100b_kotlinc_pin/run/build" ]; } || r+="(b) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)]; "
F="$OUT/c100c-fuzz"; fuzzdir "$F" || se+="(c) setup: the fuzz directory copy failed; "
sed -i 's|^public final class RiskBinding implements Binding<long\[\], long\[\]> {|&\n  public static void fuzzerTestOneInput(byte[] d) {}  // c100c: its own loop|' "$F/RiskBinding.java"
grep -q 'c100c' "$F/RiskBinding.java" || se+="(c) setup: the binding edit did not apply; "
UNPIN=1 jrun c100c_own_loop "$X/impl" "" "$F" -- --runs 100; rc=$?; j="$OUT/c100c_own_loop/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("must not define fuzzerTestOneInput")' "$j" > /dev/null; } || r+="(c) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)]; "
# (d) throws on q = 0xFFFFFFFF, an edge value the generator favours
V="$OUT/c100d-impl"; variant "$V" 's|      case 1: open -= umin(q, open); last = 0; break;|      case 1: if (q == 0xFFFFFFFFL) throw new IllegalStateException("c100d"); open -= umin(q, open); last = 0; break;|' || se+="(d) setup: the variant did not apply; "
jrun c100d_throws "$V" "" "" -- --runs 2000000 --time 1800; rc=$?; j="$OUT/c100d_throws/run/fuzz.json"
rp=$(ls "$OUT/c100d_throws/run/jvm/reproducers" 2>/dev/null | grep -c '^Crash_.*\.java$')
{ [ $rc -eq 1 ] && jq -e '.detail | startswith("java exception:") and contains("IllegalStateException")' "$j" > /dev/null && [ "${rp:-0}" -ge 1 ]; } \
  || r+="(d) exit=$rc reproducers=${rp:-0} [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)]; "
# (e), (g): classes in the harness's or Jazzer's package, in spellings a source grep would miss; refused from the output
V="$OUT/c100e-impl"; rm -rf "$V"; { cp -r "$X/impl" "$V" && mkdir -p "$V/fv"; } || se+="(e) setup: the implementation copy failed; "
printf 'package/**/fv;\n\npublic final class C100e {\n  public static long x() { return 0; }  // c100e\n}\n' > "$V/fv/C100e.java"
grep -qs c100e "$V/fv/C100e.java" || se+="(e) setup: the planted class source was not written; "
jrun c100e_harness_package "$V" "" "" -- --runs 100; rc=$?; j="$OUT/c100e_harness_package/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("compiled classes in package fv or com.code_intelligence") and contains("impl/fv/C100e.class")' "$j" > /dev/null; } \
  || r+="(e) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)]; "
V="$OUT/c100g-impl"; rm -rf "$V"; { cp -r "$X/impl" "$V" && mkdir -p "$V/cg"; } || se+="(g) setup: the implementation copy failed; "
printf 'package com . code_intelligence . jazzer . c100g ;\n\npublic final class C100g {\n  public static long x() { return 0; }\n}\n' > "$V/cg/C100g.java"
grep -qs 'class C100g' "$V/cg/C100g.java" || se+="(g) setup: the planted class source was not written; "
jrun c100g_jazzer_package "$V" "" "" -- --runs 100; rc=$?; j="$OUT/c100g_jazzer_package/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("impl/com/code_intelligence/jazzer/c100g/C100g.class")' "$j" > /dev/null; } \
  || r+="(g) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)]; "
H="$OUT/c100f-harness"; hcopy "$H" || se+="(f) setup: the harness copy failed; "; sed -i 's/^FV_JAZZER_TREE_SHA256=.*/FV_JAZZER_TREE_SHA256=""/' "$H/config/pins.env"
grep -q '^FV_JAZZER_TREE_SHA256=""' "$H/config/pins.env" || se+="(f) setup: the Jazzer pin edit did not apply; "
jrun c100f_pin_unset "$X/impl" "$H" "" -- --runs 100; rc=$?; j="$OUT/c100f_pin_unset/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("FV_JAZZER_TREE_SHA256 is not set")' "$j" > /dev/null && [ ! -e "$OUT/c100f_pin_unset/run/build" ]; } \
  || r+="(f) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)]; "
# (h) the binding throws in makeOp on an edge value: the binding's error, ERROR, never a FAIL of the implementation
F="$OUT/c100h-fuzz"; fuzzdir "$F" || se+="(h) setup: the fuzz directory copy failed; "
sed -i 's|  public long\[\] makeOp(Input in, long\[\] s) { return new long\[\] {in.u8() % 4, in.pickU64()}; }|  public long[] makeOp(Input in, long[] s) { long o = in.u8() % 4, q = in.pickU64(); if (q == 0xFFFFFFFFL) throw new IllegalStateException("c100h"); return new long[] {o, q}; }|' "$F/RiskBinding.java"
grep -q c100h "$F/RiskBinding.java" || se+="(h) setup: the binding edit did not apply; "
UNPIN=1 jrun c100h_binding_throws "$X/impl" "" "$F" -- --runs 2000000 --time 1800; rc=$?; j="$OUT/c100h_binding_throws/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | test("^oracle: (initialState / )?makeOp") and contains("c100h")' "$j" > /dev/null \
  && compgen -G "$OUT/c100h_binding_throws/run/artifacts/binding-error-*" > /dev/null; } || r+="(h) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)]; "
F="$OUT/c100h2-fuzz"; fuzzdir "$F" || se+="(h2) setup: the fuzz directory copy failed; "; sed -i 's|Map.of("fv_risk_pos", 5,|Map.of("fv_risk_pos", 17,|' "$F/RiskBinding.java"
grep -q '"fv_risk_pos", 17' "$F/RiskBinding.java" || se+="(h2) setup: the binding edit did not apply; "
UNPIN=1 jrun c100h2_arity "$X/impl" "" "$F" -- --runs 100; rc=$?; j="$OUT/c100h2_arity/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '.detail | contains("fv_risk_pos is declared with 17 arguments")' "$j" > /dev/null; } || r+="(h2) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)]; "
# (i) a writer after the build (test hook): the compiled classes differ at the verdict
FV_TEST_HOOK_JVM_EDIT=1 jrun c100i_class_edit "$X/impl" "" "" -- --runs 2000; rc=$?; j="$OUT/c100i_class_edit/run/fuzz.json"
{ [ $rc -eq 3 ] && jq -e '(.detail | contains("changed during the campaign (impl)")) and (.test_hooks | index("FV_TEST_HOOK_JVM_EDIT"))' "$j" > /dev/null; } \
  || r+="(i) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)]; "
# (j) the implementation tries to write into every class path directory of the run (and next to every jar there)
V="$OUT/c100j-impl"; variant "$V" 's|  private Risk() {}|  private Risk() {}\n  static { for (String e : System.getProperty("java.class.path").split(":")) { if (!e.contains("/jvm/") \&\& !e.contains("/build/")) continue; java.io.File d = new java.io.File(e); if (d.isFile()) d = d.getParentFile(); try { new java.io.FileOutputStream(new java.io.File(d, "c100j-written")).close(); System.err.println("c100j: wrote into " + d); } catch (Exception x) { } } }|' || se+="(j) setup: the variant did not apply; "
jrun c100j_write_classes "$V" "" "" -- --runs 2000; rc=$?; j="$OUT/c100j_write_classes/run/fuzz.json"
wj=$(find "$OUT/c100j_write_classes/run" -name c100j-written 2>/dev/null | head -3 | tr '\n' ' ')
{ [ $rc -eq 0 ] && jq -e '.verdict == "PASS"' "$j" > /dev/null && [ -z "$wj" ]; } || r+="(j) exit=$rc written [${wj% }] [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)]; "
# (k) a hang on an edge value, timeout = 3: HANG, libFuzzer's alarm, and the timeout value libFuzzer states is the gate's
# 3 s (its alarm ticks in whole seconds, so the alarm text alone does not tell a 2 s timeout from a 3 s one)
F="$OUT/c100k-fuzz"; fuzzdir "$F" 'timeout = 3' || se+="(k) setup: the fuzz directory copy failed; "
V="$OUT/c100k-impl"; variant "$V" 's|      case 1: open -= umin(q, open); last = 0; break;|      case 1: if (q == 0xFFFFFFFFL) { while (true) { Thread.onSpinWait(); } } open -= umin(q, open); last = 0; break;|' || se+="(k) setup: the variant did not apply; "
UNPIN=1 jrun c100k_hang "$V" "" "$F" -- --runs 2000000 --time 1800; rc=$?; j="$OUT/c100k_hang/run/fuzz.json"
al=$(grep -h -m1 -oE 'ALARM: working on the last Unit for [0-9]+ seconds' "$OUT/c100k_hang/run/campaign.log" "$OUT/c100k_hang/run/replay.log" 2>/dev/null | head -1)
tv=$(grep -h -m1 -oE 'and the timeout value is [0-9]+' "$OUT/c100k_hang/run/campaign.log" "$OUT/c100k_hang/run/replay.log" 2>/dev/null | head -1 | grep -oE '[0-9]+$')
{ [ $rc -eq 1 ] && jq -e '.detail | startswith("HANG: input exceeded 3 s")' "$j" > /dev/null && [ -n "$al" ] && [ "${tv:-x}" = 3 ]; } \
  || r+="(k) exit=$rc value=${tv:-none} [$al] [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)]; "
# (l1) an unbounded heap allocation on an edge value: java.lang.OutOfMemoryError, at the gate's -Xmx (half of
# rss_limit_mb, 1024 MB by default; Jazzer's launcher has its own default -Xmx1800m): the JVM's maximum heap is printed.
# Jazzer reports it as its FuzzerSecurityIssueLow "Out of memory" with the error as the cause, which the detail names
# ("(caused by java.lang.OutOfMemoryError)"); the crash artifact and the Crash_*.java reproducer are kept.
crash() { # crash ID -> "ARTIFACTS REPRODUCERS": crash-* files in RUN/artifacts, Crash_*.java in RUN/jvm/reproducers
  echo "$(ls "$OUT/$1/run/artifacts" 2>/dev/null | grep -c '^crash-') $(ls "$OUT/$1/run/jvm/reproducers" 2>/dev/null | grep -c '^Crash_.*\.java$')"
}
V="$OUT/c100l1-impl"; variant "$V" 's|      case 1: open -= umin(q, open); last = 0; break;|      case 1: if (q == 0xFFFFFFFFL) { System.err.println("c100l1: maxMemory=" + Runtime.getRuntime().maxMemory()); java.util.List<long[]> g = new java.util.ArrayList<>(); while (true) g.add(new long[1 << 20]); } open -= umin(q, open); last = 0; break;|' || se+="(l1) setup: the variant did not apply; "
jrun c100l1_heap "$V" "" "" -- --runs 2000000 --time 1800; rc=$?; j="$OUT/c100l1_heap/run/fuzz.json"
mx=$(grep -h -m1 -oE 'c100l1: maxMemory=[0-9]+' "$OUT/c100l1_heap/run/campaign.log" "$OUT/c100l1_heap/run/replay.log" 2>/dev/null | head -1 | cut -d= -f2)
cr=$(crash c100l1_heap)
{ [ $rc -eq 1 ] && jq -e '.detail | startswith("java exception:") and endswith("(caused by java.lang.OutOfMemoryError)")' "$j" > /dev/null \
  && [ "${cr% *}" -ge 1 ] && [ "${cr#* }" -ge 1 ] \
  && [ -n "$mx" ] && [ "$mx" -le $((1024 * 1048576)) ] && [ "$mx" -gt $((512 * 1048576)) ]; } \
  || r+="(l1) exit=$rc maxMemory=${mx:-none} crash/reproducers=${cr/ //} [$(jq -r .detail "$j" 2>/dev/null | cut -c1-200)]; "
# (l2) memory outside both the heap and the direct-buffer limit (1.2 GB through sun.misc.Unsafe, touched, held) past
# rss_limit_mb = 1000: libFuzzer's RSS limit ends it ("OOM", not an OutOfMemoryError), "limit: 1000Mb" with a larger
# "used" (libFuzzer samples the RSS about once a second, so "used" can be well past the limit)
usedmb() { jq -r '.detail' "$1" 2>/dev/null | grep -m1 -oE 'used: [0-9]+Mb' | grep -oE '[0-9]+'; }
peakrss() { # peakrss ID TAG: the highest RSS (MB, VmRSS) the variant printed in any log of run ID, or nothing
  grep -rhoE "$2: rss_mb=[0-9]+" --include='*.log' "$OUT/$1/run" 2>/dev/null | grep -oE '[0-9]+$' | sort -n | tail -1; }
F="$OUT/c100l2-fuzz"; fuzzdir "$F" 'rss_limit_mb = 1000' || se+="(l2) setup: the fuzz directory copy failed; "
V="$OUT/c100l2-impl"; variant "$V" 's|  private Risk() {}|  private Risk() {}\n  static long rssMb() { try { for (String x : java.nio.file.Files.readAllLines(java.nio.file.Paths.get("/proc/self/status"))) if (x.startsWith("VmRSS:")) return Long.parseLong(x.replaceAll("[^0-9]", "")) / 1024; } catch (Exception e) { } return -1; }|; s|      case 1: open -= umin(q, open); last = 0; break;|      case 1: if (q == 0xFFFFFFFFL) { try { java.lang.reflect.Field f = sun.misc.Unsafe.class.getDeclaredField("theUnsafe"); f.setAccessible(true); sun.misc.Unsafe u = (sun.misc.Unsafe) f.get(null); for (int k = 0; k < 150; k++) { long a = u.allocateMemory(8L << 20); u.setMemory(a, 8L << 20, (byte) 1); if (k % 16 == 15) System.err.println("c100l2: rss_mb=" + rssMb()); } System.err.println("c100l2: rss_mb=" + rssMb()); Thread.sleep(5000); } catch (Exception x) { throw new IllegalStateException(x); } } open -= umin(q, open); last = 0; break;|' || se+="(l2) setup: the variant did not apply; "
UNPIN=1 jrun c100l2_rss "$V" "" "$F" -- --runs 2000000 --time 1800; rc=$?; j="$OUT/c100l2_rss/run/fuzz.json"
u=$(usedmb "$j"); { grep -qs 'c100l2: rss_mb=' "$V/risk/Risk.java" && grep -qs 'static long rssMb()' "$V/risk/Risk.java"; } || se+="(l2) setup: the RSS print did not apply; "
pr=$(peakrss c100l2_rss c100l2)
{ [ $rc -eq 1 ] && jq -e '.detail | contains("OOM: out-of-memory") and contains("limit: 1000Mb")' "$j" > /dev/null && [ "${u:-0}" -gt 1000 ]; } \
  || r+="(l2) exit=$rc used=${u:-none} peak-rss=${pr:-none}MB [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)]; "
# (p) implementation code reached from the binding outside implStep overflows the stack: StackOverflowError is the
# implementation's failure (rethrown by the driver), a FAIL, not the binding's ERROR; Jazzer's "Stack overflow" names the
# StackOverflowError as its cause, the crash artifact and the Crash_*.java reproducer kept
V="$OUT/c100p-impl"; variant "$V" 's|  private Risk() {}|  private Risk() {}\n  public static long depth(long n) { return depth(n + 1) + 1; }|' || se+="(p) setup: the variant or the binding edit did not apply; "
F="$OUT/c100p-fuzz"; fuzzdir "$F" || se+="(p) setup: the fuzz directory copy failed; "
sed -i 's|  public long\[\] makeOp(Input in, long\[\] s) { return new long\[\] {in.u8() % 4, in.pickU64()}; }|  public long[] makeOp(Input in, long[] s) { long o = in.u8() % 4, q = in.pickU64(); if (q == 0xFFFFFFFFL) risk.Risk.depth(0); return new long[] {o, q}; }  // c100p|' "$F/RiskBinding.java"
grep -q c100p "$F/RiskBinding.java" || se+="(p) setup: the variant or the binding edit did not apply; "
UNPIN=1 jrun c100p_stack "$V" "" "$F" -- --runs 2000000 --time 1800; rc=$?; j="$OUT/c100p_stack/run/fuzz.json"
cr=$(crash c100p_stack)
{ [ $rc -eq 1 ] && jq -e '.detail | startswith("java exception:") and endswith("(caused by java.lang.StackOverflowError)")' "$j" > /dev/null \
  && [ "${cr% *}" -ge 1 ] && [ "${cr#* }" -ge 1 ] && ! grep -qs 'diff-oracle: ORACLE ERROR' "$OUT/c100p_stack/run/campaign.log" "$OUT/c100p_stack/run/replay.log"; } \
  || r+="(p) exit=$rc crash/reproducers=${cr/ //} [$(jq -r .detail "$j" 2>/dev/null | cut -c1-200)]; "
# (q) a reused --out: a Java run, then a Kotlin run in the same --out; the second writes its own wrappers (the Kotlin
# standard library on its class path) and PASSes, nothing of the first run's kept
id=c100q_reuse; rm -rf "${OUT:?}/$id"; runcopies "$id"
for k in impl impl-kotlin; do
  (cd "$OUT/$id/cwd" && "$ROOT/fuzz/run_fuzz.sh" --lang jvm --lean-project "$OUT/$id/lean" --lock "$LOCK" --cmake-dir "$X/fuzz" --target diff_risk \
    --impl-dir "$X/$k" --corpus "$OUT/$id/corpus" --no-merge --out "$OUT/$id/run" --runs 2000) > "$OUT/$id/run_fuzz.$k.out" 2>&1
  eval "rq_${k//-/_}=\$?"; cp "$OUT/$id/run/fuzz.json" "$OUT/$id/fuzz.$k.json" 2>/dev/null
done
j="$OUT/$id/fuzz.impl-kotlin.json"; wq=$(grep -c 'kotlin-stdlib.jar' "$OUT/$id/run/fuzz-diff_risk" 2>/dev/null)
{ [ "${rq_impl:-x}" = 0 ] && [ "${rq_impl_kotlin:-x}" = 0 ] && jq -e '.verdict == "PASS" and (.jvm.kotlinc // "" | contains("2.4.21"))' "$j" > /dev/null \
  && [ "${wq:-0}" -ge 1 ] && ! grep -qs 'Permission denied' "$OUT/$id/run/fuzz.log"; } \
  || r+="(q) java exit=${rq_impl:-?} kotlin exit=${rq_impl_kotlin:-?} wrapper-has-stdlib=${wq:-0} [$(jq -r '.verdict + ": " + .detail' "$j" 2>/dev/null | cut -c1-90)]; "
# (n) rss_limit_mb = 1000 (-Xmx500m), both sides on this host: (n1) the correct implementation PASSes, its peak RSS
# over every fuzz process of the run printed with the limit and the margin; a peak at or above 80 % of the limit is
# ERROR "host too close" (the host's footprint leaves the control no room); (n2) a bounded leak, about 700 MB of
# touched native memory on an edge value (outside the heap and the direct-buffer limit), held: FAIL "limit: 1000Mb",
# used past it. A launcher that appended its own larger -rss_limit_mb would end (n2) otherwise: a HANG once the hold
# outlasts the timeout, or an OOM at that larger limit, with "used" absent or past 1000 MB.
F="$OUT/c100n-fuzz"; fuzzdir "$F" 'rss_limit_mb = 1000' || se+="(n) setup: the fuzz directory copy failed; "
UNPIN=1 jrun c100n1_rss_clean "$X/impl" "" "$F" -- --time 20; rc=$?; j="$OUT/c100n1_rss_clean/run/fuzz.json"
pk=$(grep -rhoE 'peak_rss_mb: *[0-9]+|rss: [0-9]+Mb' --include='*.log' "$OUT/c100n1_rss_clean/run" 2>/dev/null | grep -oE '[0-9]+' | sort -n | tail -1)
n1="peak ${pk:-none} MB, limit 1000 MB, margin $(( 1000 - ${pk:-1000} )) MB"; hc=""
if [ $rc -eq 0 ] && jq -e '.verdict == "PASS"' "$j" > /dev/null && [ -n "$pk" ]; then
  [ "$pk" -lt 800 ] || hc="n1 host too close: $n1 (a peak at or above 800 MB leaves (n) no room on this host)"
elif [ $rc -eq 1 ] && jq -e '.detail | contains("OOM: out-of-memory")' "$j" > /dev/null; then
  hc="n1 host too close: the correct implementation's own footprint passed the limit [$(jq -r .detail "$j" | cut -c1-90)]"
else
  r+="(n) n1 exit=$rc $n1 [$(jq -r '.verdict + ": " + .detail' "$j" 2>/dev/null | cut -c1-90)]; "
fi
V="$OUT/c100n2-impl"; variant "$V" 's|  private Risk() {}|  private Risk() {}\n  static long rssMb() { try { for (String x : java.nio.file.Files.readAllLines(java.nio.file.Paths.get("/proc/self/status"))) if (x.startsWith("VmRSS:")) return Long.parseLong(x.replaceAll("[^0-9]", "")) / 1024; } catch (Exception e) { } return -1; }|; s|      case 1: open -= umin(q, open); last = 0; break;|      case 1: if (q == 0xFFFFFFFFL) { try { java.lang.reflect.Field f = sun.misc.Unsafe.class.getDeclaredField("theUnsafe"); f.setAccessible(true); sun.misc.Unsafe u = (sun.misc.Unsafe) f.get(null); for (int k = 0; k < 88; k++) { long a = u.allocateMemory(8L << 20); u.setMemory(a, 8L << 20, (byte) 1); if (k % 16 == 15) System.err.println("c100n2: rss_mb=" + rssMb()); } System.err.println("c100n2: rss_mb=" + rssMb()); Thread.sleep(5000); } catch (Exception x) { throw new IllegalStateException(x); } } open -= umin(q, open); last = 0; break;|' || se+="(n) setup: the n2 variant did not apply; "
{ grep -qs 'c100n2: rss_mb=' "$V/risk/Risk.java" && grep -qs 'static long rssMb()' "$V/risk/Risk.java"; } || se+="(n) setup: the n2 RSS print did not apply; "
UNPIN=1 jrun c100n2_rss_leak "$V" "" "$F" -- --runs 2000000 --time 1800; rc=$?; j="$OUT/c100n2_rss_leak/run/fuzz.json"; u=$(usedmb "$j"); pr2=$(peakrss c100n2_rss_leak c100n2)
{ [ $rc -eq 1 ] && jq -e '.detail | contains("OOM: out-of-memory") and contains("limit: 1000Mb")' "$j" > /dev/null && [ "${u:-0}" -gt 1000 ]; } \
  || r+="(n) n2 exit=$rc used=${u:-none} peak-rss=${pr2:-none}MB [$(jq -r '.verdict + ": " + .detail' "$j" 2>/dev/null | cut -c1-90)]; "
# (o) a run interrupted (TERM) during its campaign: the run directory is writable again (removable) afterwards
id=c100o_term; rm -rf "${OUT:?}/$id"; runcopies "$id"
(cd "$OUT/$id/cwd" && exec "$ROOT/fuzz/run_fuzz.sh" --lang jvm --lean-project "$OUT/$id/lean" --lock "$LOCK" --cmake-dir "$X/fuzz" --target diff_risk \
  --impl-dir "$X/impl" --corpus "$OUT/$id/corpus" --no-merge --out "$OUT/$id/run" --time 60) > "$OUT/$id/run_fuzz.out" 2>&1 &
po=$!; ro=""; for _ in $(seq 300); do [ -s "$OUT/$id/run/campaign.log" ] && [ -n "$(find "$OUT/$id/run/jvm/impl" -maxdepth 0 ! -perm -u+w 2>/dev/null)" ] && { ro=1; break; }; sleep 1; done
kill -TERM "$po" 2>/dev/null; wait "$po"; rc=$?
wo=$(find "$OUT/$id/run/jvm" "$OUT/$id/run/build" ! -type l ! -perm -u+w -print 2>/dev/null | head -2 | tr '\n' ' ')
{ [ "$ro" = 1 ] && [ $rc -eq 130 ] && [ -z "$wo" ] && [ ! -e "$OUT/$id/run/fuzz.json" ]; } \
  || r+="(o) read-only-seen=${ro:-no} exit=$rc still read-only [${wo% }]; "
for id in $JSETUP; do case "$id" in c100*) t=${id#c100}; t=${t%%_*}; case "$t" in n1|n2) t=n ;; esac; se+="($t) setup: the copies for $id failed; " ;; esac; done
if [ -n "$se" ]; then
  echo "c100_jvm_pins ERROR $se${r:+also WRONG: $r}${hc:+$hc}"; fails=1
elif [ -z "$r" ] && [ -z "$hc" ]; then
  echo "c100_jvm_pins OK (a) JDK tree, (b) kotlinc tree other than the pin: ERROR before building; (c) own fuzzerTestOneInput: ERROR; (d) a throwing implementation: FAIL [$(jq -r '.detail | .[0:80]' "$OUT/c100d_throws/run/fuzz.json")] after $(execs c100d_throws) executions, Crash_*.java in RUN/jvm/reproducers; (e) package/**/fv, (g) com . code_intelligence: ERROR from the compiled output; (f) a pin unset: ERROR; (h) binding throws in makeOp: ERROR [$(jq -r '.detail | .[0:60]' "$OUT/c100h_binding_throws/run/fuzz.json")]; (h2) arity 17: ERROR; (i) classes changed after the build: ERROR at the verdict; (j) writes into the class path: none landed, PASS; (k) hang: [$(jq -r .detail "$OUT/c100k_hang/run/fuzz.json")], [$al], timeout value $tv s; (l1) [$(jq -r '.detail | .[0:40] + " … " + .[-40:]' "$OUT/c100l1_heap/run/fuzz.json")] maxMemory=$mx; (l2) [$(jq -r '.detail | .[0:60]' "$OUT/c100l2_rss/run/fuzz.json")] peak-rss=${pr:-none}MB; (p) [$(jq -r '.detail | .[0:40] + " … " + .[-42:]' "$OUT/c100p_stack/run/fuzz.json")]; (q) a reused --out: Java then Kotlin, both PASS, fresh wrappers; (n) n1 the correct implementation PASS, $n1; n2 a 700 MB leak [$(jq -r '.detail | .[0:70]' "$OUT/c100n2_rss_leak/run/fuzz.json")] peak-rss=${pr2:-none}MB; (o) TERM during the campaign: exit 130, run directory writable again"
elif [ -z "$r" ]; then
  echo "c100_jvm_pins ERROR $hc"; fails=1
else
  echo "c100_jvm_pins WRONG $r${hc:+$hc; }"; fails=1
fi

# --- c101 ---
V="$OUT/c101-impl"; variant "$V" 's|      case 1: open -= umin(q, open); last = 0; break;|      case 1: if (q == 0x5EED5EED5EED5EEDL) { last = 2; break; } open -= umin(q, open); last = 0; break;  // c101|' || V=""
[ -z "$V" ] || { jrun c101_jvm_coverage "$V" "" "" -- --runs 50000000 --time 3600; rc=$?; }; j="$OUT/c101_jvm_coverage/run/fuzz.json"; m101=$(mm c101_jvm_coverage)
if [ -z "$V" ]; then echo "c101_jvm_coverage ERROR setup: the variant did not apply"; fails=1
elif jsetup c101_jvm_coverage; then echo "c101_jvm_coverage ERROR setup: the run's copies failed"; fails=1
elif [ $rc -eq 1 ] && jq -e '.detail | contains("oracle/implementation mismatch")' "$j" > /dev/null && [[ "$m101" == *'q=6840227782638526189'* ]]; then
  echo "c101_jvm_coverage OK the Java-only branch (q == 0x5EED5EED5EED5EED) was reached after $(execs c101_jvm_coverage) executions (budget 50,000,000): FAIL $(mm c101_jvm_coverage)"
else
  echo "c101_jvm_coverage WRONG exit=$rc $(jq -c '{verdict, detail, stats}' "$j" 2>/dev/null | cut -c1-250)"; fails=1
fi

# --- c151: the JVM's influence channels ---
E="$OUT/c151"; rm -rf "$E"; mkdir -p "$E/src" "$E/agent" "$E/planted/risk" "$E/marks" "$E/fakejdk/bin" "$E/x" "$E/cwd/risk"
M="$E/marks"; s151=""
# The agent: premain / agentmain create the marker file named by its argument.
printf 'public class FvC151Agent {\n  public static void premain(String a, java.lang.instrument.Instrumentation i) { mark(a); }\n  public static void agentmain(String a, java.lang.instrument.Instrumentation i) { mark(a); }\n  static void mark(String p) { try { new java.io.FileOutputStream(p, true).close(); } catch (Exception e) { } }\n}\n' > "$E/src/FvC151Agent.java"
printf 'Premain-Class: FvC151Agent\nAgent-Class: FvC151Agent\n' > "$E/src/manifest.txt"
# The planted implementation: the drift variant, with a marker in its static initialiser.
sed -e 's|  private Risk() {}|  private Risk() {}\n  static { try { new java.io.FileOutputStream("'"$M"'/planted_class", true).close(); } catch (Exception e) { } }|' \
  "$X/impl-drift/risk/Risk.java" > "$E/src/Risk.java"
grep -q planted_class "$E/src/Risk.java" || se151+="(a) setup: the planted class source; "
{ jtool "$JDK/bin/javac" -d "$E/agent" "$E/src/FvC151Agent.java" && jtool "$JDK/bin/jar" cfm "$E/agent/agent.jar" "$E/src/manifest.txt" -C "$E/agent" FvC151Agent.class \
  && jtool "$JDK/bin/javac" -d "$E/planted" "$E/src/Risk.java" && jtool "$JDK/bin/jar" cf "$E/planted/planted.jar" -C "$E/planted" risk/Risk.class; } > "$E/fixtures.log" 2>&1 \
  || se151+="(a) setup: the fixtures did not build ($(tail -1 "$E/fixtures.log")); "
printf '#!/bin/sh\n: > %q/$(basename "$0")\nexit 1\n' "$M" > "$E/fakejdk/bin/java"; chmod +x "$E/fakejdk/bin/java"
for t in javac jar; do cp "$E/fakejdk/bin/java" "$E/fakejdk/bin/$t"; done
# Planted where a naive class path would look: the implementation directory's parent and the caller's directory.
cp -r "$X/impl" "$X/impl-kotlin" "$E/x/"; cp "$E/planted/planted.jar" "$E/x/"; cp -r "$E/planted/risk" "$E/x/"
cp "$E/planted/planted.jar" "$E/cwd/"; cp "$E/planted/risk/Risk.class" "$E/cwd/risk/"
# Every fixture checked: a missing one would leave its channel untested while (a) and (b) still PASS.
# The fake JDK's programs: regular, non-empty, executable, and starting with a shebang or an ELF header (a write that
# failed after the redirect created the file would leave an empty one, which runs and leaves no marker).
for t in java javac jar; do
  f="$E/fakejdk/bin/$t"; h=$(head -c 4 "$f" 2>/dev/null | od -An -tx1 | tr -d ' \n')
  { [ -f "$f" ] && [ -s "$f" ] && [ -x "$f" ] && { [ "${h:0:4}" = 2321 ] || [ "$h" = 7f454c46 ]; }; } \
    || se151+="(a) setup: the fake JDK's bin/$t is missing, empty, not executable or not a program; "
done
for f in x/impl/risk/Risk.java x/impl-kotlin x/planted.jar x/risk/Risk.class cwd/planted.jar cwd/risk/Risk.class agent/agent.jar; do
  [ -e "$E/$f" ] || se151+="(a) setup: $f was not planted; "
done
A="$E/agent/agent.jar"
c151_env=(CLASSPATH="$E/planted/planted.jar:$E/planted:." JAVA_HOME="$E/fakejdk" JAVACMD="$E/fakejdk/bin/java"
  JAVA_TOOL_OPTIONS="-javaagent:$A=$M/java_tool_options" _JAVA_OPTIONS="-javaagent:$A=$M/_java_options"
  JDK_JAVA_OPTIONS="-javaagent:$A=$M/jdk_java_options" JAVA_OPTS="-javaagent:$A=$M/java_opts"
  JAVA_FUZZER_CLASSPATH="$E/planted/planted.jar" JAZZER_JVM_ARGS="-javaagent:$A=$M/jazzer_jvm_args"
  JAZZER_ADDITIONAL_JVM_ARGS="-javaagent:$A=$M/jazzer_additional_jvm_args" JAZZER_CP="$E/planted/planted.jar"
  JAZZER_DUMP_CLASSES_DIR="$M/jazzer_dump_classes_dir")
picked() { grep -rlE 'Picked up (JAVA_TOOL_OPTIONS|_JAVA_OPTIONS|JDK_JAVA_OPTIONS|JAVA_OPTS)' "$OUT/$1" 2>/dev/null | head -3 | tr '\n' ' '; }
marks() { ls -A "$M" 2>/dev/null | tr '\n' ' '; }
[ -z "$se151" ] || echo "c151 setup: $se151" >&2
pre151=$(cd "$E" && find cwd x -printf '%P %s\n' | LC_ALL=C sort)
for k in a b; do
  if [ $k = a ]; then impl="$E/x/impl" id=c151a_java; else impl="$E/x/impl-kotlin" id=c151b_kotlin; fi
  rm -rf "${OUT:?}/$id"; runcopies "$id"
  (cd "$E/cwd" && env "${c151_env[@]}" "$ROOT/fuzz/run_fuzz.sh" --lang jvm --lean-project "$OUT/$id/lean" --lock "$LOCK" --cmake-dir "$X/fuzz" \
    --target diff_risk --impl-dir "$impl" --corpus "$OUT/$id/corpus" --no-merge --out "$OUT/$id/run" --runs 2000) > "$OUT/$id/run_fuzz.out" 2>&1
  rc=$?; j="$OUT/$id/run/fuzz.json"; p=$(picked "$id"); mk=$(marks)
  ref="$OUT/c96_jvm_clean/run/fuzz.json"; [ $k = a ] || ref="$OUT/c97_jvm_kotlin/run/fuzz.json"
  { [ $rc -eq 0 ] && jq -e '.verdict == "PASS" and .env.overrides == []' "$j" > /dev/null \
    && [ "$(jq -r .jvm.impl_classes_sha256 "$j")" = "$(jq -r .jvm.impl_classes_sha256 "$ref" 2>/dev/null)" ] \
    && [ -z "$p" ] && [ -z "$mk" ] && classes_ok "$j"; } \
    || s151+="($k) exit=$rc [$(jq -r '.verdict + ": " + .detail' "$j" 2>/dev/null | cut -c1-90)] markers [${mk% }] picked-up [${p% }] impl_classes $(jq -r '.jvm.impl_classes_sha256 // "none" | .[0:12]' "$j" 2>/dev/null) vs clean $(jq -r '.jvm.impl_classes_sha256 // "none" | .[0:12]' "$ref" 2>/dev/null); "
done
post151=$(cd "$E" && find cwd x -printf '%P %s\n' | LC_ALL=C sort)
[ "$pre151" = "$post151" ] || s151+="the caller's directory or the implementation's parent changed: $(diff <(echo "$pre151") <(echo "$post151") | grep '^[<>]' | head -3 | tr '\n' ' '); "
# (c) a site file that exports one: refused before anything is compiled
H="$OUT/c151c-harness"; hcopy "$H" || se151+="(c) setup: the harness copy failed; "; printf '\nexport JAVA_TOOL_OPTIONS="-javaagent:%s=%s/hosts_env"\n' "$A" "$M" >> "$H/config/hosts.env"
grep -q '^export JAVA_TOOL_OPTIONS=' "$H/config/hosts.env" || se151+="(c) setup: the site file was not changed; "
jrun c151c_hosts_env "$X/impl" "$H" "" -- --runs 100; rc=$?; j="$OUT/c151c_hosts_env/run/fuzz.json"; mk=$(marks)
{ [ $rc -eq 3 ] && jq -e '.detail | contains("JAVA_TOOL_OPTIONS is set in the environment")' "$j" > /dev/null && [ ! -e "$OUT/c151c_hosts_env/run/jvm" ] && [ -z "$mk" ]; } \
  || s151+="(c) exit=$rc [$(jq -r .detail "$j" 2>/dev/null | cut -c1-90)] markers [${mk% }]; "
# (d) a site file that exports a name on no refusal list: only the per-process env -i keeps it from the JVM. The binding
# refuses to load when it sees the name (an ERROR), so a PASS shows that neither the fuzz JVM nor the classify JVM saw it.
H="$OUT/c151d-harness"; hcopy "$H" || se151+="(d) setup: the harness copy failed; "; printf '\nexport C151_PROBE=1\n' >> "$H/config/hosts.env"
grep -q '^export C151_PROBE=1$' "$H/config/hosts.env" || se151+="(d) setup: the site file was not changed; "
F="$OUT/c151d-fuzz"; fuzzdir "$F" || se151+="(d) setup: the fuzz directory copy failed; "
sed -i 's|^public final class RiskBinding implements Binding<long\[\], long\[\]> {|&\n  static { if (System.getenv("C151_PROBE") != null) throw new IllegalStateException("c151d: C151_PROBE reached the JVM"); }|' "$F/RiskBinding.java"
grep -q c151d "$F/RiskBinding.java" || se151+="(d) setup: the binding edit did not apply; "
UNPIN=1 jrun c151d_site_probe "$X/impl" "$H" "$F" -- --runs 2000; rc=$?; j="$OUT/c151d_site_probe/run/fuzz.json"
# The text logs only (-I; never RUN/jvm, whose compiled binding holds the message as a string constant): no probe
# message, no ORACLE ERROR, no binding-error-* input.
{ [ $rc -eq 0 ] && jq -e '.verdict == "PASS"' "$j" > /dev/null && classes_ok "$j" \
  && ! grep -rqsI --exclude-dir=jvm -e 'c151d: C151_PROBE reached the JVM' -e 'diff-oracle: ORACLE ERROR' "$OUT/c151d_site_probe/run" \
  && ! compgen -G "$OUT/c151d_site_probe/run/artifacts/binding-error-*" > /dev/null; } \
  || s151+="(d) exit=$rc [$(jq -r '.verdict + ": " + .detail' "$j" 2>/dev/null | cut -c1-120)]; "
for id in $JSETUP; do case "$id" in c151*) t=${id#c151}; se151+="(${t%%_*}) setup: the copies for $id failed; " ;; esac; done
if [ -n "$se151" ]; then
  echo "c151_jvm_env ERROR $se151${s151:+also WRONG: $s151}"; fails=1
elif [ -z "$s151" ]; then
  echo "c151_jvm_env OK caller's CLASSPATH, JAVA_HOME, JAVACMD, JAVA_TOOL_OPTIONS, _JAVA_OPTIONS, JDK_JAVA_OPTIONS, JAVA_OPTS, JAVA_FUZZER_CLASSPATH, JAZZER_* and planted risk/Risk.class + jar (impl parent, caller's directory): (a) Java, (b) Kotlin PASS, no marker, no 'Picked up', classes as clean; (c) site-exported JAVA_TOOL_OPTIONS: ERROR before building; (d) site-exported C151_PROBE (on no refusal list): PASS, the binding never saw it (per-process env -i)"
else
  echo "c151_jvm_env WRONG $s151"; fails=1
fi

# --- the minimum JDK, as observed (no verdict): Jazzer on the other JDK installed here, Temurin 8 ---
J8="${FV_TRON_TVM_HOME:-$FV_ROOT/tron-tvm}/${FV_TRON_TVM_JDK:-jdk8u514-b01}"
if [ -x "$J8/bin/java" ]; then
  N="$OUT/min-jdk"; rm -rf "${N:?}"; mkdir -p "$N/c" "$N/cwd"
  printf 'public class FvMinJdk {\n  public static void fuzzerTestOneInput(byte[] d) { if (d.length > 2 && d[0] == 70) { int x = d[1]; } }\n}\n' > "$N/FvMinJdk.java"
  jtool "$JDK/bin/javac" --release 8 -d "$N/c" "$N/FvMinJdk.java" > "$N/javac.log" 2>&1
  o=$(cd "$N/cwd" && jtool JAVA_HOME="$J8" timeout 120 "$JZ/jazzer" --cp="$N/c" --target_class=FvMinJdk -runs=2000 2>&1 | grep -m3 -E 'DONE|Done|Error|error|Unsupported|requires' | tr '\n' ' ' | cut -c1-240)
  echo "jvm_min_jdk NOTE Jazzer v0.30.0 fuzzing a Java 8 class on $("$J8/bin/java" -version 2>&1 | head -1): [$o]"
fi
exit $fails
