#!/usr/bin/env bash
# c189_exact_values_vm.sh OUTDIR — control c189: c188 for the JVM and JavaScript drivers.
# The shipped bindings compare plain values there. A binding that calls the implementation's own `equals` is open to the
# same fault: a loose one calls two different states equal. On examples/risk-limit with a drift of one unit and such a
# binding (on a copy of the spec without the binding's signature, never countable):
#   (a) `equals` takes two positions one apart as equal: ERROR, and the reason quotes `same`; (a2) JVM: the same with a text that has the
#       position behind an @, as an identity hash stands; JavaScript: with u64Values that leaves the position out;
#   (b) the same binding and `equals` without the drift: PASS, with what was not compared exactly in fuzz.json "same_alone" (JVM: the
#       state, by its text; JavaScript: the function `equals` in the state);
#   (c) the drivers' own functions: JavaScript on 54 pairs of values (Map, Set, typed arrays, classes with and without private fields,
#       proxies, getters, objects that name each other); JVM on 20 pairs of plain values and 16 of texts (identity hashes among them).
# Reds: (a) with a copy of the harness whose driver does not look again: PASS.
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
  want='["`same` alone: (the state) (only one side has equals)"]'; [ $l != jvm ] || want='["`same` and the text of showState: risk.State"]'
  s=$(jq -c .same_alone "$W/run-$l-right/run/fuzz.json"); [ "$s" = "$want" ] || why+="$l-right: same_alone $s; "
  campaign $l-red "$W/red" $l $l-drift 0 'no mismatch'
  mv "$W/fuzz-$l" "$W/fuzz-$l-1" && cp -r "$W/fuzz-$l-1" "$W/fuzz-$l" || err "the binding for (a2)"
  if [ $l = jvm ]; then f=RiskBinding.java a='" pos="' b='" order=1@"'; else f=binding.js a='["pos", s.pos], ' b=''; fi
  python3 -I - "$W/fuzz-$l/$f" "$a" "$b" <<'P' || err "the binding for (a2), $l"
import sys
p, a, b = sys.argv[1:]; s = open(p).read()
if s.count(a) != 1: sys.exit(f"{a}: {s.count(a)}")
open(p, "w").write(s.replace(a, b))
P
  campaign $l-loose2 "$ROOT" $l $l-drift 3 '`same` must be bit-exact'
done
# (c)
if [[ "$langs" == *js* ]]; then
  cat > "$W/values.js" <<'P'
"use strict";
const util = require("util"), fs = require("fs"), src = fs.readFileSync(process.argv[2], "utf8");
const a = src.indexOf("// `same` said \"equal\": are the values?"), b = src.indexOf("module.exports.fuzz = function");
const B = { u64Values: (s) => (s && s.list) || [], showState: () => { throw new Error("no text"); } };
class Exit extends Error {}
let out = "";
const checkEqual = new Function("util", "fs", "Buffer", "B", "setupError", src.slice(a, b).replace("const SAID = new Set()", "SAID = new Set()").replace(/^/, "let SAID;") + "\nreturn (...x) => { SAID = new Set(); return checkEqual(...x); };")(
  util, { writeSync: (_, s) => { out += s; } }, Buffer, B, (s) => { out += "SETUP " + s; throw new Exit(); });
class Loose { constructor(v) { this.pos = v; } equals() { return true; } }
class Hidden { #v; constructor(v) { this.#v = v; } }
class Money extends Map { constructor(m, c) { super(m); this.cur = c; } }
class Buy extends Loose {} class Sell extends Loose {}
const ring = (...v) => { const n = v.map((x) => ({ x })); n.forEach((e, i) => { e.next = n[(i + 1) % n.length]; e.prev = n[(i || n.length) - 1]; }); return n; };
const tree = (up, d) => { const t = { up, kids: [] }; if (d) for (let i = 0; i < 3; i++) t.kids.push(tree(t, d - 1)); return t; };
const f = () => 1, many = () => Array.from({ length: 210000 }, (_, i) => [i]);
const cases = [
  ["bad", { pos: 1n, book: new Map([[1, 2n]]) }, { pos: 1n, book: new Map([[1, 3n]]) }], ["bad", { side: "BUY" }, { side: "SELL" }], ["bad", new Loose(1n), new Loose(2n)], ["bad", [1, 2], [1, 2, 3]],
  ["bad", { a: [{ v: 1 }] }, { a: [{ v: 2 }] }], ["bad", new Set([1, 2]), new Set([1, 3])], ["bad", { a: null }, { a: 0 }], ["bad", 5n, 6], ["bad", new Map([[1, 1]]), new Map([[2, 1]])], ["bad", new Map([[1, 1]]), new Map()],
  ["bad", new Uint8Array([1, 2]), new Uint8Array([1, 3])], ["bad", Buffer.from("ab"), Buffer.from("ac")], ["bad", new BigUint64Array([1n]), new BigUint64Array([2n])], ["bad", new Date(1), new Date(2)], ["bad", new Money([[1, 2]], "a"), new Money([[1, 2]], "b")],
  ["bad", ring(1, 2, 3), ring(1, 2, 4)], ["bad", Object.assign([1], { total: 5 }), Object.assign([1], { total: 6 })], ["bad", { [Symbol.for("q")]: 1 }, { [Symbol.for("q")]: 2 }], ["bad", { a: undefined }, { a: 0 }],
  ["bad", Object.assign(() => 1, { list: [["pos", 1n]] }), Object.assign(() => 1, { list: [["pos", 2n]] })], ["bad", Object.assign(() => 1, { list: [["pos", 1n]] }), Object.assign(() => 1, { list: [] , a: 1 })],
  ["ok", { a: 1n, b: [1, "x", null] }, { b: [1, "x", null], a: 1n }], ["ok", new Loose(1n), new Loose(1n)], ["ok", new Map([[1, 2n], ["a", 3]]), new Map([["a", 3], [1, 2n]])], ["ok", ring(1, 2, 3), ring(1, 2, 3)], ["ok", tree(null, 6), tree(null, 6)],
  ["ok", NaN, NaN], ["ok", new Uint8Array([1, 2]), new Uint8Array([1, 2])], ["ok", Buffer.from("ab"), Buffer.from("ab")], ["ok", new Date(5), new Date(5)], ["ok", { f }, { f }], ["ok", Object.assign(Object.create(null), { a: 1 }), Object.assign(Object.create(null), { a: 1 })],
  ["ok", new Money([[1, 2]], "a"), new Money([[1, 2]], "a")], ["ok", new Uint8Array(1000000), new Uint8Array(1000000)],
  ["note", 0, -0], ["note", { a: 5n }, { a: 5 }], ["note", "5", 5], ["note", { a: undefined }, { a: null }], ["note", { a: undefined }, {}], ["note", new Hidden(1), new Hidden(2)], ["note", { h: new Hidden(1) }, { h: new Hidden(1) }], ["note", new Buy(5), new Sell(5)],
  ["note", { f() { return 1; } }, { f() { return 2; } }], ["note", new Proxy({ a: 1 }, {}), new Proxy({ a: 2 }, {})], ["note", { get a() { return 1; } }, { get a() { return 2; } }], ["note", Promise.resolve(1), Promise.resolve(2)], ["note", /a/, /b/],
  ["note", new Map([[{}, 1]]), new Map([[{}, 2]])], ["note", Symbol("a"), Symbol("b")], ["note", new Float64Array([0]), new Float64Array([-0])], ["bad", new Float64Array([1]), new Float64Array([2])], ["note", many(), many()], ["note", [1], new Set([1])], ["note", new Error("a"), new Error("a")],
];
let bad = 0;
cases.forEach(([want, x, y], i) => {
  out = ""; let got = "ok";
  try { checkEqual(0, x, y); if (out.includes("NOTE")) got = "note"; } catch (e) { if (!(e instanceof Exit)) out += e.stack; got = e instanceof Exit ? "bad" : "crash"; }
  if (got !== want) { bad++; console.log(i, want, got, out.slice(0, 300)); }
});
console.log(`cases ${cases.length} wrong ${bad}`);
P
  o=$("${FV_NODE_HOME:-$FV_ROOT/node-${FV_NODE_VERSION:-}}/bin/node" "$W/values.js" "$ROOT/fuzz/js/fv_diff.js" 2>&1); [ "$(tail -1 <<< "$o")" = "cases 54 wrong 0" ] || why+="(c) js [$(tail -4 <<< "$o" | cut -c1-300 | tr '\n' ' ')]; "
fi
if [[ "$langs" == *jvm* ]]; then
  J="${FV_JDK21_HOME:-$FV_ROOT/jdk-${FV_JDK21_VERSION:-21.0.13.1+2}}/bin"; mkdir -p "$W/v/src/fv" "$W/v/out"
  cat > "$W/v/src/fv/Values.java" <<'P'
package fv;
import java.math.*;
import java.util.*;
public class Values {
  static int bad = 0, n = 0;
  static void plain(Boolean want, Object a, Object b) { n++; Boolean g = FvDiff.plainEqual(a, b); if (!Objects.equals(want, g)) { bad++; System.out.println("plain " + n + " want " + want + " got " + g); } }
  static void text(String want, String a, String b) { n++; String[] d = FvDiff.sayDifferent(a, b);
    String g = d[0] != null ? "bad" : d[1].contains("order") ? "order" : "note"; if (!want.equals(g)) { bad++; System.out.println("text [" + a + "] [" + b + "] want " + want + " got " + String.join(" ", String.valueOf(d[0]))); } }
  public static void main(String[] x) throws Exception {
    java.lang.reflect.Field f = FvDiff.class.getDeclaredField("B"); f.setAccessible(true);
    f.set(null, java.lang.reflect.Proxy.newProxyInstance(Values.class.getClassLoader(), new Class<?>[] {Binding.class}, (p, m, a) -> null));
    plain(true, new long[] {1, 2}, new long[] {1, 2}); plain(false, new long[] {1, 2}, new long[] {1, 3}); plain(false, new long[] {1}, new long[] {1, 0}); plain(false, new int[] {1}, new int[] {2}); plain(false, new byte[] {1}, new byte[] {2});
    plain(false, new boolean[] {true}, new boolean[] {false}); plain(true, 5L, 5L); plain(false, 5L, 6L); plain(null, 5L, 5); plain(false, "a", "b"); plain(false, new BigInteger("5"), new BigInteger("6"));
    plain(true, new BigDecimal("1.0"), new BigDecimal("1.00")); plain(false, new BigDecimal("1.0"), new BigDecimal("1.1")); plain(null, 0.0, -0.0); plain(null, null, 5L); plain(true, null, null);
    plain(false, new Object[] {1L, "a"}, new Object[] {1L, "b"}); plain(false, new ArrayList<>(List.of(1L, 2L)), new ArrayList<>(List.of(1L, 3L))); plain(false, new Object[] {new Object(), 1L}, new Object[] {new Object(), 2L}); plain(null, new Object[] {new Object(), 1L}, new Object[] {new Object(), 1L});
    text("bad", "BUY 5@100", "BUY 5@101"); text("bad", "pos=5@1b", "pos=5@1c"); text("bad", "BUY@100", "BUY@101"); text("bad", "a=1 b=2", "a=2 b=1"); text("bad", "{a=1, b=2}", "{a=2, b=1}"); text("bad", "x=1.10", "x=1.01"); text("bad", "x=-1", "x=1"); text("bad", "x=100", "x=1");
    text("note", "s=java.lang.Object@1b2c3d", "s=java.lang.Object@4e5f"); text("note", new Values().toString(), new Values().toString()); text("note", new long[1].toString(), new long[1].toString()); text("note", new String[1].toString(), new String[1].toString());
    text("note", "x=0.0", "x=-0.0"); text("note", "x=1.50", "x=1.5"); text("order", "{a=1, b=2}", "{b=2, a=1}"); text("bad", "java.lang.Object@1b n=5", "java.lang.Object@1c n=6");
    System.out.println("cases " + n + " wrong " + bad);
  }
}
P
  jz="${FV_JAZZER_HOME:-$FV_ROOT/jazzer-${FV_JAZZER_VERSION:-0.30.0}}"
  "$J/javac" -nowarn -cp "$(ls "$jz"/*.jar | paste -sd:)" -d "$W/v/out" "$ROOT"/fuzz/jvm/fv/*.java "$W/v/src/fv/Values.java" > "$W/v/build" 2>&1 && o=$("$J/java" -cp "$W/v/out" fv.Values 2>&1) || o="not built or not run: $(grep -m2 error "$W/v/build" | tr '\n' ' ')${o:-}"
  [ "$(tail -1 <<< "$o")" = "cases 36 wrong 0" ] || why+="(c) jvm [$(tail -5 <<< "$o" | cut -c1-300 | tr '\n' ' ')]; "
fi
chmod -R u+w "$W" 2> /dev/null; find "$W/red" -mindepth 1 -delete
[ -z "$why" ] || { echo "c189_exact_values_vm WRONG $why"; exit 1; }
echo "c189_exact_values_vm OK$langs: a binding that calls a loose equals of the implementation, over a drift: ERROR, with the position behind an @ (JVM) or not in u64Values (JavaScript) too, and PASS where the driver does not look again; without the drift: PASS that says what rests on its text or on \`same\`; the drivers' own functions on 54 pairs of values (JavaScript) and 36 of values and texts (JVM)${left:+; toolchain absent, not run:$left}"
