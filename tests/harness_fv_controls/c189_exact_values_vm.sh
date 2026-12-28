#!/usr/bin/env bash
# c189_exact_values_vm.sh OUTDIR — control c189: c188 for the JVM and JavaScript drivers.
# The shipped bindings compare plain values there. A binding that calls the implementation's own `equals` is open to the
# same fault: a loose one calls two different states equal. On examples/risk-limit with a drift of one unit and such a
# binding (on a copy of the spec without the binding's signature, never countable):
#   (a) `equals` takes two positions one apart as equal: ERROR, and the reason quotes `same`;
#   (b) the same binding and `equals` without the drift: PASS (JVM: with the state named in fuzz.json "same_alone", since only
#       its text was compared).
# Red: (a) with a copy of the harness whose driver does not look again: PASS.
# Prints one line "c189_exact_values_vm OK|WRONG|SKIP|ERROR ..."; a language whose toolchain is absent is left out and named.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:?usage: c189_exact_values_vm.sh OUTDIR}"
err() { echo "c189_exact_values_vm ERROR $*"; exit 1; }
. "$ROOT/scripts/lib.sh"; . "$ROOT/tests/harness_fv_controls/lib_unpinned.sh"
mkdir -p "$OUT" && W=$(mktemp -d "$OUT/c189.XXXX") && W=$(cd "$W" && pwd -P) || err "cannot make a directory under $OUT"
why="" langs="" left=""
[ -x "${FV_JDK21_HOME:-$FV_ROOT/jdk-${FV_JDK21_VERSION:-21.0.13.1+2}}/bin/javac" ] && [ -x "${FV_JAZZER_HOME:-$FV_ROOT/jazzer-${FV_JAZZER_VERSION:-0.30.0}}/jazzer" ] && langs+=" jvm" || left+=" jvm"
[ -x "${FV_NODE_HOME:-$FV_ROOT/node-${FV_NODE_VERSION:-}}/bin/node" ] && [ -d "${FV_NPM_CACHE:-$FV_ROOT/npm-cache}/_cacache" ] && langs+=" js" || left+=" js"
for l in $left; do [[ " ${FV_REQUIRE_LANGS:-} " != *" $l "* ]] || why+="required language $l (FV_REQUIRE_LANGS), but no toolchain; "; done
if [ -z "$langs$why" ]; then echo "c189_exact_values_vm SKIP no JVM and no JavaScript toolchain (docs/LANGUAGES.md)"; exit 0; fi
unpinned_specs "$W/unpinned" risk-limit="$ROOT/examples/risk-limit/lean" || err "the unpinned spec could not be made"
python3 -I - "$ROOT/examples" "$W" <<'P' || err "the bindings and implementations could not be written"
import os, shutil, sys
E, W = sys.argv[1:]
def sub(s, *pairs):
    for a, b in pairs:
        assert s.count(a) == 1, a
        s = s.replace(a, b)
    return s
def put(f, s):
    os.makedirs(os.path.dirname(f"{W}/{f}"), exist_ok=True); open(f"{W}/{f}", "w").write(s)
for l in ("jvm", "js"):
    shutil.copytree(f"{E}/risk-limit-{l}/fuzz", f"{W}/fuzz-{l}")
b = open(f"{W}/fuzz-jvm/RiskBinding.java").read()
b = sub(b, ("public long[] implStep(long[] s, long[] o) { return risk.Risk.step(s[0], s[1], s[2], s[3], o[0], o[1]); }",
            "public risk.State implStep(risk.State s, long[] o) { return new risk.State(risk.Risk.step(s.v[0], s.v[1], s.v[2], s.v[3], o[0], o[1])); }"),
    ("public boolean same(long[] a, long[] b) { return java.util.Arrays.equals(a, b); }", "public boolean same(risk.State a, risk.State b) { return a.equals(b); }"),
    ("Binding<long[], long[]>", "Binding<risk.State, long[]>"), ("public long[] initialState", "public risk.State initialState"),
    ("return new long[] {limit, pos, open, 0};", "return new risk.State(new long[] {limit, pos, open, 0});"), ("makeOp(Input in, long[] s)", "makeOp(Input in, risk.State s)"),
    ("public long[] oracleStep(Oracle lean, long[] s, long[] o) {", "public risk.State oracleStep(Oracle lean, risk.State t, long[] o) {\n    long[] s = t.v;"),
    ("return new long[] {s[0], lean", "return new risk.State(new long[] {s[0], lean"), ('o[0], o[1])};', 'o[0], o[1])});'),
    ("public String showState(long[] s) {", "public String showState(risk.State t) {\n    long[] s = t.v;"),
    ("describe(Sink k, long[] before, long[] op, long[] after) {", "describe(Sink k, risk.State x, long[] op, risk.State y) {\n    long[] before = x.v, after = y.v;"))
put("fuzz-jvm/RiskBinding.java", b)
r = open(f"{E}/risk-limit-jvm/impl/risk/Risk.java").read()
state = """package risk;
public final class State {
  public final long[] v;
  public State(long[] v) { this.v = v; }
  @Override public boolean equals(Object o) {
    long[] w = ((State) o).v;
    return v[0] == w[0] && Math.abs(v[1] - w[1]) <= 1 && v[2] == w[2] && v[3] == w[3];
  }
  @Override public int hashCode() { return 0; }
}
"""
for d in ("drift", "right"):
    put(f"jvm-{d}/risk/State.java", state)
    put(f"jvm-{d}/risk/Risk.java", r if d == "right" else sub(r, ("default: pos -= umin(q, pos);", "default: { long d = umin(q, pos); pos -= d == 0 ? 0 : d - 1; }")))
j = open(f"{W}/fuzz-js/binding.js").read()
put("fuzz-js/binding.js", sub(j, ("same(a, b) { return a.limit === b.limit && a.pos === b.pos && a.open === b.open && a.last === b.last; }", "same(a, b) { return b.equals(a); }")))
r = open(f"{E}/risk-limit-js/impl/risk.js").read()
r = sub(r, ("  return { limit, pos, open, last };", """  return { limit, pos, open, last, equals(o) {
    return limit === o.limit && pos - o.pos <= 1n && o.pos - pos <= 1n && open === o.open && last === o.last; } };"""))
put("js-right/risk.js", r)
put("js-drift/risk.js", sub(r, ("default: pos -= min(q, pos);", "default: { const d = min(q, pos); pos -= d === 0n ? 0n : d - 1n; }")))
P
mkdir "$W/red" && bash "$ROOT/tests/harness_fv_controls/lib_copy.sh" "$W/red" --exclude=./tests && python3 -I - "$W/red/fuzz" <<'P' || err "the red copy could not be made"
import sys
for f, a in (("jvm/fv/FvDiff.java", "      try { checkEqual(data, i, s, op, want, got); }"), ("js/fv_diff.js", "    checkEqual(i, want, got);\n")):
    p = f"{sys.argv[1]}/{f}"; s = open(p).read()
    if s.count(a) != 1: sys.exit(f"{f}: {s.count(a)}")
    open(p, "w").write(s.replace(a, a.replace("checkEqual(data, i, s, op, want, got);", "").replace("    checkEqual(i, want, got);\n", "")))
P
campaign() { # campaign NAME HARNESS LANG IMPL EXIT DETAIL: the detail must contain DETAIL
  local rc d; mkdir "$W/run-$1" && cp -r "$(up_lean risk-limit)" "$W/run-$1/lean" && cp -r "$W/fuzz-$3/corpus" "$W/run-$1/corpus" || err "the copies for $1 failed"
  env "${UP_ENV[@]}" "$2/fuzz/run_fuzz.sh" --lang "$3" --lean-project "$W/run-$1/lean" --lock "$(up_lock risk-limit)" --cmake-dir "$W/fuzz-$3" --target diff_risk \
    --impl-dir "$W/$4" --corpus "$W/run-$1/corpus" --no-merge --runs 20000 --out "$W/run-$1/run" > "$W/run-$1/out" 2>&1; rc=$?
  d=$(jq -r .detail "$W/run-$1/run/fuzz.json" 2> /dev/null)
  [ $rc = "$5" ] && [[ "$d" == *"$6"* ]] || why+="$1: exit $rc [$(cut -c1-250 <<< "$d")], want $5 [$6]; "; }
for l in $langs; do
  campaign $l-loose "$ROOT" $l $l-drift 3 '`same` must be bit-exact'
  campaign $l-right "$ROOT" $l $l-right 0 'no mismatch'
  want='[]'; [ $l != jvm ] || want='["`same` and the text of showState: risk.State"]'
  s=$(jq -c .same_alone "$W/run-$l-right/run/fuzz.json"); [ "$s" = "$want" ] || why+="$l-right: same_alone $s; "
  campaign $l-red "$W/red" $l $l-drift 0 'no mismatch'
done
chmod -R u+w "$W" 2> /dev/null; find "$W/red" -mindepth 1 -delete
[ -z "$why" ] || { echo "c189_exact_values_vm WRONG $why"; exit 1; }
echo "c189_exact_values_vm OK$langs: a binding that calls a loose equals of the implementation, over a drift: ERROR, and PASS where the driver does not look again; without the drift: PASS${left:+; toolchain absent, not run:$left}"
