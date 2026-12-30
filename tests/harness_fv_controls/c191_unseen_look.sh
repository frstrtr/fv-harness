#!/usr/bin/env bash
# c191_unseen_look.sh OUTDIR — control c191: the driver's own look at the values (c188, c189) does not guide the fuzzer.
# The look runs at every step. If the fuzzer sees its branches and comparisons, it keeps inputs for what they do and searches there,
# and no longer in the implementation: a planted fault that v0.4.7 always found was not found in 9.5 million inputs (c107).
# Each language on examples/risk-limit, with a harness (look) and with a copy of it whose driver does not look (cut).
#   (c) JavaScript, (d) Python, (e) Java: the search with the look is the search without it. The same seed and the same number of runs
#   give the same corpus, file by file, and the same cov and ft. The shipped states are plain numbers there, for which the look is short.
#   So the same with (i) JavaScript, (j) Python, (k) Java and a state of objects that has a list of orders and something the look cannot
#   read (JVM: any object): u64Values, u64_values and showState go through the list. The run must name the state as compared by `same`
#   and the text, or by `same` alone, or the look never ran. In (j) the replay decides, as in (a), and the
#   search is told as an observation: v0.4.7's Python driver itself does not repeat such a search. Seed 1 gave one corpus in 10 of 14 runs and
#   another in 4; the runs differed in an unused environment variable, a path or a flag given with its default. The replay must see its red.
#   (a) C++, bytes that differ at every step, so that the texts would be asked for; (g) C++, the shipped binding, whose states have equal
#   bytes; (l) C++, a state that is a std::vector, whose elements are compared at every step; (f) Go: here the search does not decide.
#   libFuzzer's feedback can depend on addresses (c142), and one binary does not repeat its own search: four runs of (a) from seed 1
#   kept 133, 132, 131, 132 inputs, without the look 133, 134, 134, 129, and all eight sets were different. The search is told as an observation. What decides:
#     - the replay: the inputs that each of the two searches kept go through both binaries. What the fuzzer sees must be equal: the
#       places that they hit, those that the inputs after the first add, with how often they are hit, and the names of those that a merge
#       keeps (c191_seen.py; not compared: the depth of the stack, which one binary does not repeat). Each figure is taken three times, and if
#       these differ, the line says that the measure is not steady. With equal bytes this tests the look at every step. With bytes that
#       differ it tests one look only: a search compares no more bytes after the first difference.
#     - the binary: check_equal, the functions that compare bytes and the one that keeps an input have no counter of the fuzzer in them, and call neither the fuzzer's own functions nor memcmp, strcmp or the
#       like, whose sanitized forms hand their arguments to the fuzzer. No replay shows these.
#   (b) Rust, as (a), and (h) Rust, the shipped binding, as (g): no function can be hidden from the fuzzer there, so the look of the search
#   is a straight line in the step loop, without a branch or a comparison, and one test before the loop and one after it. With these the
#   compiler lays out the code around the loop otherwise, so that some places which every input hits exactly once are added or fall away.
#   Such a place tells the fuzzer nothing. The replay decides: cov must differ by exactly PLACES below, and the names must be
#   the same. NEW is 1 in (b): the first input is kept, so that only the second goes past the test after the loop. A place in the loop
#   would add more to what the inputs add in F than in C. The step loop itself must have the same places
#   with the look and without it, hit or not (c191_places.py), and the function around it may report at most two comparisons more to the
#   fuzzer than without the look: those two tests, each once for an input.
#   (m) Rust, a state that is a Vec. The driver has two step loops, one for the search and one for the replay, so the functions of the
#   binding have two callers, and the compiler no longer puts the larger ones into the search's loop. The fuzzer sees the same program laid
#   out otherwise: more places, with the same inputs. So F is told and does not decide: it goes with the inputs of a run. What
#   decides: cov, 4 more (as PLACES in (b)), C, the names, the places in the driver's own lines of the step loop, and how many calls to the fuzzer
#   the function around it has more and fewer than without the look, each kind by its number (CALLS below). The calls of the functions that
#   the compiler took out of it are not counted there.
#   One loop for both, with a call through a pointer, was tried and is not equal either.
#   PLACES and CALLS belong to the pinned Rust toolchain. If this control says WRONG after a change of it, do not just write the new number down:
#   list the places again with c191_places.py, with the look and without it, and account for every one that differs. The lists of a run
#   are in OUTDIR/c191.*/places-*.
#   A limit of that list: lib.rs:0 is code to which the compiler gives no line. That such a place lies outside the step loop comes from the
#   chain of inlined functions, not from a line number.
#   C is (a): the same driver, compiler and lane, only the implementation is another file. EVM is (b): the same driver.
# Reds, in the same run: C++ that asks for the texts in the search too (red), C++ whose check_equal is not hidden (seen: an earlier form
# of this driver, 7 more places in 56), C++ that compares with memcmp and whose keep is not hidden (cmp), C++ whose look may throw, with the
# std::vector (throws: one place more in the step loop); Rust that asks for the texts in the search (red), Rust with
# one branch for the look in the step loop (seen); JavaScript whose look is not excluded; (i), (j), (k) with a driver that asks for the
# list or the text in the search too (asks).
# Prints one line "c191_unseen_look OK|WRONG|SKIP|ERROR ..."; a language whose toolchain is absent is left out and named.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:?usage: c191_unseen_look.sh OUTDIR}"
err() { echo "c191_unseen_look ERROR $*"; exit 1; }
. "$ROOT/scripts/lib.sh"; . "$ROOT/tests/harness_fv_controls/lib_unpinned.sh"
mkdir -p "$OUT" && W=$(mktemp -d "$OUT/c191.XXXX") && W=$(cd "$W" && pwd -P) || err "cannot make a directory under $OUT"
why="" left="" said=""
langs=""; command -v clang++ > /dev/null && langs+=" cpp" || left+=" cpp"
[ -x "${FV_RUST_HOME:-$FV_ROOT/rust}/cargo/bin/cargo-fuzz" ] && langs+=" rust" || left+=" rust"
[ -x "${FV_NODE_HOME:-$FV_ROOT/node-${FV_NODE_VERSION:-}}/bin/node" ] && [ -d "${FV_NPM_CACHE:-$FV_ROOT/npm-cache}/_cacache" ] && langs+=" js" || left+=" js"
PY="${FV_PY:-$FV_ROOT/py/venv/bin/python}"; [ -x "$PY" ] && "$PY" -I -c 'import atheris' 2> /dev/null && langs+=" python" || left+=" python"
[ -x "${FV_JDK21_HOME:-$FV_ROOT/jdk-${FV_JDK21_VERSION:-21.0.13.1+2}}/bin/javac" ] && [ -x "${FV_JAZZER_HOME:-$FV_ROOT/jazzer-${FV_JAZZER_VERSION:-0.30.0}}/jazzer" ] && langs+=" jvm" || left+=" jvm"
[ -x "${FV_GO_HOME:-$FV_ROOT/go-${FV_GO_VERSION:-}}/bin/go" ] && [[ "$langs" == *cpp* ]] && langs+=" go" || left+=" go"
for l in $left; do [[ " ${FV_REQUIRE_LANGS:-} " != *" $l "* ]] || why+="required language $l (FV_REQUIRE_LANGS), but no toolchain; "; done
if [ -z "$langs$why" ]; then echo "c191_unseen_look SKIP no fuzzing toolchain (docs/LANGUAGES.md)"; exit 0; fi
unpinned_specs "$W/unpinned" risk-limit="$ROOT/examples/risk-limit/lean" || err "the unpinned spec could not be made"
for h in cut red seen cmp asks throws; do mkdir "$W/$h" && bash "$ROOT/tests/harness_fv_controls/lib_copy.sh" "$W/$h" --exclude=./tests || err "no copy of the harness"; done
python3 -I - "$ROOT/examples" "$W" <<'P' || err "the copies or the states whose bytes differ could not be written"
import os, re, shutil, sys
E, W = sys.argv[1:]
def sub(s, *pairs):
    for a, b in pairs:
        assert s.count(a) == 1, (s.count(a), a)
        s = s.replace(a, b)
    return s
def edit(f, *pairs):
    s = open(f).read(); open(f, "w").write(sub(s, *pairs))
edit(f"{W}/cut/fuzz/diff_oracle_template.cpp", ("    check_equal(data, size, i, s, op, want, got);\n", ""))
edit(f"{W}/cut/fuzz/rust/fv_diff.rs", ("    if REPLAY.load(std::sync::atomic::Ordering::Relaxed) != 0 { return replay::<B>(data); }\n    if steps::<B, false>(data) != 0 { keep(data); }\n", "    steps::<B, false>(data);\n"), (" else { differed |= differ(&want, &got); }", ""))
edit(f"{W}/cut/fuzz/js/fv_diff.js", ("    checkEqual(i, want, got, values);\n", ""))
edit(f"{W}/cut/fuzz/jvm/fv/FvDiff.java", ("      try { checkEqual(data, i, s, op, want, got); }", "      try { }"))
edit(f"{W}/cut/fuzz/python/fv_diff.py", ("        _check_equal(data, i, s, op, want, got, values)\n", ""))
edit(f"{W}/red/fuzz/diff_oracle_template.cpp", ('kReplay = setting("FV_LOOK_MARK") != nullptr;', "kReplay = true;"))
edit(f"{W}/red/fuzz/rust/fv_diff.rs", ('let replay = set("FV_LOOK_MARK");', "let replay = true;"))
edit(f"{W}/red/fuzz/run_fuzz.sh", (""" --excludes=node_modules --excludes=%q' '*' "$look\"""", """ --excludes=node_modules' '*'"""))
edit(f"{W}/seen/fuzz/diff_oracle_template.cpp", ("FV_UNSEEN __attribute__((noinline)) static void check_equal(", "__attribute__((noinline)) static void check_equal("))
edit(f"{W}/seen/fuzz/rust/fv_diff.rs", ("differed |= differ(&want, &got);", "if differ(&want, &got) == 0 { std::hint::black_box(&differed); } else { differed = 1; }"))
edit(f"{W}/throws/fuzz/diff_oracle_template.cpp", ("const binding::State& got) noexcept {", "const binding::State& got) {"))
edit(f"{W}/asks/fuzz/js/fv_look.js", ("if (d === null && REPLAY) {", "if (d === null) {"))
edit(f"{W}/asks/fuzz/python/fv_diff.py", ("if d is None and REPLAY:", "if d is None:"))
edit(f"{W}/asks/fuzz/jvm/fv/FvDiff.java", ("eq == null && (!REPLAY || spent > MAX_TEXT)", "eq == null && spent > MAX_TEXT"))
s = open(f"{W}/cmp/fuzz/diff_oracle_template.cpp").read()
s, n = re.subn(r"(FV_UNSEEN inline bool same_bytes\([^)]*\) \{\n).*?\n\}\n", r"\1  return __builtin_memcmp(a, b, n) == 0;\n}\n", s, flags=re.S)
assert n == 1, n
open(f"{W}/cmp/fuzz/diff_oracle_template.cpp", "w").write(sub(s, ("FV_UNSEEN __attribute__((noinline)) inline void keep(", "__attribute__((noinline)) inline void keep(")))
# a field that the implementation sets and that the binding neither compares nor prints: the bytes differ at every step
h = open(f"{E}/risk-limit/cpp/impl/risk.hpp").read(); r = open(f"{E}/risk-limit-rust/impl/lib.rs").read()
h = sub(h, ("  uint64_t last;  // 1 = the last event was an accepted order\n", "  uint64_t last;\n  uint64_t tag = 0;\n"), ("  switch (op % 4) {", "  s.tag = 7;\n  switch (op % 4) {"))
r = sub(r, ("    pub last: u64, // 1 = the last event was an accepted order\n", "    pub last: u64,\n    pub tag: u64,\n"), ("    match op % 4 {", "    s.tag = 7;\n    match op % 4 {"))
for d, f, s in (("cpp", "risk.hpp", h), ("rust", "lib.rs", r)):
    os.makedirs(f"{W}/impl-{d}"); open(f"{W}/impl-{d}/{f}", "w").write(s)
    shutil.copytree(f"{E}/risk-limit{'/cpp' if d == 'cpp' else '-rust'}/fuzz", f"{W}/fuzz-{d}")
b = open(f"{W}/fuzz-rust/fuzz_targets/diff_risk.rs").read()
b = sub(b, ("last: fv_risk_last(s.limit, s.pos, s.open, o, q),", "last: fv_risk_last(s.limit, s.pos, s.open, o, q),\n                tag: 0,"),
        ("        a == b\n", "        a.limit == b.limit && a.pos == b.pos && a.open == b.open && a.last == b.last\n"))
b, n = re.subn(r"State \{([^{}]*last: 0) \}", r"State {\1, tag: 0 }", b)
assert n == 2, n
open(f"{W}/fuzz-rust/fuzz_targets/diff_risk.rs", "w").write(b)
# (l): the state is a std::vector
shutil.copytree(f"{E}/risk-limit/cpp/fuzz", f"{W}/fuzz-block")
b = sub(open(f"{W}/fuzz-block/binding.hpp").read(), ("#include <cstdio>\n", "#include <cstdio>\n#include <vector>\n"), ("using State = risk::State;", "using State = std::vector<uint64_t>;"),
        ("{ return risk::step(s, o.op, o.q); }", "{ const risk::State r = risk::step({s.limit, s.pos, s.open, s.last}, o.op, o.q); return State{r_limit, r_pos, r_open, r_last}; }"))
b = re.sub(r"\b(s|x|y|before|after)\.(limit|pos|open|last)\b", lambda m: f"{m[1]}[{['limit', 'pos', 'open', 'last'].index(m[2])}]", b)
open(f"{W}/fuzz-block/binding.hpp", "w").write(re.sub(r"\br_(limit|pos|open|last)\b", r"r.\1", b))
# (m): the state is a Vec, which has a destructor and lies on the heap: the bytes of the two states always differ
shutil.copytree(f"{E}/risk-limit-rust/fuzz", f"{W}/fuzz-vecrs")
b = sub(open(f"{W}/fuzz-vecrs/fuzz_targets/diff_risk.rs").read(), ("State { limit, pos, open, last: 0 }", "vec![limit, pos, open, 0]"),
    ("            State {\n                limit: s.limit,\n                pos: fv", "            vec![\n                s.limit,\n                fv"), ("                open: fv", "                fv"), ("                last: fv", "                fv"),
    ("o, q),\n            }\n", "o, q),\n            ]\n"), ("risk::step(*s, op.0, op.1)", "let r = risk::step(State { limit: s.limit, pos: s.pos, open: s.open, last: s.last }, op.0, op.1);\n        vec![r.limit, r.pos, r.open, r.last]"),
    ("&State { limit: m, pos: m / 2, open: m / 4, last: 0 }", "&vec![m, m / 2, m / 4, 0]"), ("type State = State;", "type State = Vec<u64>;"), ("Class<State,", "Class<Vec<u64>,"))
b = b.replace("&State", "&Vec<u64>").replace("-> State {", "-> Vec<u64> {")
b = re.sub(r"\b(s|before|after)\.(limit|pos|open|last)\b", lambda m: f"{m[1]}[{['limit', 'pos', 'open', 'last'].index(m[2])}]", b)
open(f"{W}/fuzz-vecrs/fuzz_targets/diff_risk.rs", "w").write(b)
# (i), (j), (k): the numbers and an object with a list of orders; what the look would call goes through the list
for l in ("js", "py", "jvm"):
    shutil.copytree(f"{E}/risk-limit-{l}/fuzz", f"{W}/fuzz-n{l}"); shutil.copytree(f"{E}/risk-limit-{l}/impl", f"{W}/impl-n{l}")
edit(f"{W}/fuzz-njs/binding.js", ("module.exports = {\n", """class Book {
  #kept = 1;   // no one outside can read it
  constructor(open) { this.orders = [{ q: open / 2n }, { q: open - open / 2n }]; }
  total() { let t = 0n; for (const o of this.orders) if (o.q > 0n) t += o.q; return t; }
}
const book = (s) => ({ ...s, book: new Book(s.open) });
module.exports = {
"""), ("return { limit, pos, open, last: 0n };", "return book({ limit, pos, open, last: 0n });"),
    ('return { limit: s.limit, pos: lean', 'return book({ limit: s.limit, pos: lean'), ('lean.call("fv_risk_last", ...a) };', 'lean.call("fv_risk_last", ...a) });'),
    ("return impl.step(s, o.op, o.q);", "return book(impl.step(s, o.op, o.q));"), ('["last", s.last]]', '["last", s.last], ["total", s.book.total()]]'),
    ("a.last === b.last;", "a.last === b.last && a.book.orders.every((o, i) => o.q === b.book.orders[i].q);"))
s = open(f"{W}/impl-npy/risk.py").read()
open(f"{W}/impl-npy/risk.py", "w").write(s + """

class Book:
    def __init__(self, q):
        self.orders = [q // 2, q - q // 2]
        self.kept = memoryview(b"a")

    def total(self):
        t = 0
        for o in self.orders:
            if o > 0:
                t += o
        return t
""")
edit(f"{W}/fuzz-npy/binding.py", ("def initial_state(inp):\n", "def book(s):\n    import risk\n    return (*s[:4], risk.Book(s[2]))\n\n\ndef initial_state(inp):\n"),
    ("    return (limit, pos, open_, 0)\n", "    return book((limit, pos, open_, 0))\n"), ("    limit, pos, open_, _ = s\n", "    limit, pos, open_, _ = s[:4]\n"),
    ("    return (limit, lib.fv_risk_pos(", "    return book((limit, lib.fv_risk_pos("), ("            lib.fv_risk_last(limit, pos, open_, o, q))", "            lib.fv_risk_last(limit, pos, open_, o, q)))"),
    ("    return tuple(impl.step(s, op[0], op[1]))", "    return book(impl.step(s[:4], op[0], op[1]))"), ("    return list(zip((\"limit\", \"pos\", \"open\", \"last\"), s))", "    return list(zip((\"limit\", \"pos\", \"open\", \"last\", \"total\"), (*s[:4], s[4].total())))"),
    ("    return tuple(a) == tuple(b)", "    return a[:4] == b[:4] and a[4].orders == b[4].orders"))
os.makedirs(f"{W}/impl-njvm/risk", exist_ok=True)
open(f"{W}/impl-njvm/risk/State.java", "w").write("""package risk;
public final class State {
  public final long[] v;
  public final java.util.List<Long> orders;
  public State(long[] v) { this.v = v; orders = java.util.List.of(v[2] >>> 1, v[2] - (v[2] >>> 1)); }
  @Override public String toString() {
    StringBuilder b = new StringBuilder("limit=" + v[0] + " pos=" + v[1] + " open=" + v[2] + " last=" + v[3]);
    for (long q : orders) if (q != 0) b.append(" order=").append(q);
    return b.toString();
  }
}
""")
p = f"{W}/fuzz-njvm/RiskBinding.java"; b = open(p).read()
b = sub(b, ("public long[] implStep(long[] s, long[] o) { return risk.Risk.step(s[0], s[1], s[2], s[3], o[0], o[1]); }",
            "public risk.State implStep(risk.State s, long[] o) { return new risk.State(risk.Risk.step(s.v[0], s.v[1], s.v[2], s.v[3], o[0], o[1])); }"),
    ("public boolean same(long[] a, long[] b) { return java.util.Arrays.equals(a, b); }", "public boolean same(risk.State a, risk.State b) { return java.util.Arrays.equals(a.v, b.v) && a.orders.equals(b.orders); }"),
    ("Binding<long[], long[]>", "Binding<risk.State, long[]>"), ("public long[] initialState", "public risk.State initialState"),
    ("return new long[] {limit, pos, open, 0};", "return new risk.State(new long[] {limit, pos, open, 0});"), ("makeOp(Input in, long[] s)", "makeOp(Input in, risk.State s)"),
    ("public long[] oracleStep(Oracle lean, long[] s, long[] o) {", "public risk.State oracleStep(Oracle lean, risk.State t, long[] o) {\n    long[] s = t.v;"),
    ("return new long[] {s[0], lean", "return new risk.State(new long[] {s[0], lean"), ("o[0], o[1])};", "o[0], o[1])});"),
    ("describe(Sink k, long[] before, long[] op, long[] after) {", "describe(Sink k, risk.State x, long[] op, risk.State y) {\n    long[] before = x.v, after = y.v;"))
b, n = re.subn(r"public String showState\(long\[\] s\) \{.*?\n  \}\n", "public String showState(risk.State s) { return s.toString(); }\n", b, flags=re.S); assert n == 1
open(p, "w").write(b)
P
search() { # search NAME LANG HARNESS: 60,000 runs from seed 1 and an empty corpus; sets S to the corpus and the last cov and ft
  local n=$1 l=$2 h=$3 d="$W/$1" im="$W/impl-$2" fz="$W/fuzz-${1%%-*}" b rc; S=""; mkdir -p "$d/corpus" "$d/new" "$d/art" "$d/kept"
  case $n in vecrs-*) im="$ROOT/examples/risk-limit-rust/impl" ;; evenrs-*) im="$ROOT/examples/risk-limit-rust/impl"; fz="$ROOT/examples/risk-limit-rust/fuzz" ;; esac
  case $l in js|python|jvm|go) im="$ROOT/examples/risk-limit-${l/python/py}/impl"; fz="$ROOT/examples/risk-limit-${l/python/py}/fuzz" ;; esac
  [ "${n%%-*}" != plain ] || { im="$ROOT/examples/risk-limit/cpp/impl"; fz="$ROOT/examples/risk-limit/cpp/fuzz"; }   # the shipped binding: equal bytes
  [ "${n%%-*}" != block ] || im="$ROOT/examples/risk-limit/cpp/impl"
  case $n in njs-*|npy-*|njvm-*) im="$W/impl-${n%%-*}"; fz="$W/fuzz-${n%%-*}" ;; esac
  env "${UP_ENV[@]}" FV_NO_CLASSIFY=1 "$h/fuzz/run_fuzz.sh" --draft --lang $l --lean-project "$(up_lean risk-limit)" --lock "$(up_lock risk-limit)" --cmake-dir "$fz" --target diff_risk \
    --impl-dir "$im" --corpus "$d/corpus" --no-merge --runs 100 --out "$d/run" > "$d/out" 2>&1; rc=$?
  [ $rc = 0 ] || { why+="$n: the campaign: exit $rc [$(jq -r .detail "$d/run/fuzz.json" 2> /dev/null | cut -c1-200)]; "; return; }
  case $l in cpp|go) b="$d/run/link/diff_risk"; [ -f "$b" ] || b="$d/run/build/diff_risk" ;; rust) b="$d/run/cargo-target/x86_64-unknown-linux-gnu/release/diff_risk" ;; *) b="$d/run/fuzz-diff_risk" ;; esac
  FV_FUZZ_ARTIFACT_DIR="$d/art" FV_LOOK_KEEP="$d/kept" ASAN_OPTIONS=detect_leaks=0 "$b" "$d/new" -seed=1 -runs=60000 -max_len=4096 -artifact_prefix="$d/art/" > "$d/log" 2>&1; rc=$?
  B[$n]=$b
  S="$(ls "$d/new" | LC_ALL=C sort | sha256sum | cut -c1-16) $(grep -aoE 'cov: [0-9]+ ft: [0-9]+' "$d/log" | tail -1)"
  [ $rc = 0 ] && [ "$(ls "$d/new" | wc -l)" -ge 5 ] && grep -qa 'Done 60000 runs' "$d/log" || why+="$n: the search: exit $rc, $(ls "$d/new" | wc -l) inputs kept, $(tail -1 "$d/log" | cut -c1-160); "
}
declare -A B; PLACES=0 NEW=0
CALLS="5 < <__sanitizer_cov_trace_cmp8> 10 < <__sanitizer_cov_trace_const_cmp1> 1 < <__sanitizer_cov_trace_const_cmp8> 1 < <__sanitizer_cov_trace_switch> 1 > <__sanitizer_cov_trace_const_cmp4> "   # (m)
seen() { # seen NAME DIR: what the fuzzer sees of DIR's inputs in NAME's binary (c191_seen.py). All binaries read DIR itself: among
  # inputs of one size a merge goes by the order in which the directory lists them, and a copy lists them otherwise
  local b=${B[$1]:-} d; d=$(mktemp -d "$W/seen.XXXX"); mkdir "$d/art" "$d/kept"; [ -n "$b" ] || { echo "no binary of $1"; return; }
  FV_FUZZ_ARTIFACT_DIR="$d/art" FV_LOOK_KEEP="$d/kept" ASAN_OPTIONS=detect_leaks=0 python3 -I "$ROOT/tests/harness_fv_controls/c191_seen.py" "$b" "$2" "$d/t" 2>&1 | tail -1
}
rcalls() { # rcalls NAME: the calls to the fuzzer and to memcmp and the like in the Rust function with the step loop, one line each
  [ -n "${B[$1]:-}" ] || { echo "no binary of $1"; return; }
  objdump -d --no-show-raw-insn -C "${B[$1]}" | awk '/^[0-9a-f]+ </ { f = $0 ~ /<.*(__libfuzzer_sys_run|rust_fuzzer_test_input|fv_diff::run)/; n += f; next }
    f && match($0, /<[^>]*(__sanitizer_cov|memcmp|bcmp|memmem|strcmp|strncmp|strcasecmp|strncasecmp|strstr|strcasestr)[^>]*>/) { print substr($0, RSTART, RLENGTH) }
    END { if (!n) print "no step loop in the binary" }' | LC_ALL=C sort
}
calls() { # calls NAME: what check_equal, keep and the functions that compare bytes have and must not: calls, and the fuzzer's counters (incb or addb)
  [ -n "${B[$1]:-}" ] || { echo "no binary of $1"; return; }
  objdump -d --no-show-raw-insn -C "${B[$1]}" | awk '/^[0-9a-f]+ </ { f = $0 ~ /<(check_equal\(|.*fvexact::(same_(bytes|block)|keep|setting)[(<])/; n += $0 ~ /<check_equal\(/; next }
    f && match($0, /<[^>]*(__sanitizer_cov|memcmp|bcmp|memmem|strcmp|strncmp|strcasecmp|strncasecmp|strstr|strcasestr)[^>]*>/) { c[substr($0, RSTART, RLENGTH)]++ }
    f && /[ \t](incb|addb +\$0x1,) *-?(0x)?[0-9a-f]+\(%rip\)/ { c["<a counter of the fuzzer>"]++ }
    END { if (!n) print "no check_equal in the binary"; for (k in c) print k, c[k] }' | LC_ALL=C sort | tr '\n' ' '
}
fixed() { # fixed CASE NAME LANG RED...: the replay and the binary decide
  local k=$1 n=$2 l=$3 h d a b c; shift 3; search "$n-look" $l "$ROOT"; a=$S; search "$n-cut" $l "$W/cut"; said+="; ($k) $n (the search: ${a#* }, without the look ${S#* })"
  for h; do search "$n-$h" $l "$W/$h"; done
  for d in look cut; do a=$(seen "$n-look" "$W/$n-$d/new"); b=$(seen "$n-cut" "$W/$n-$d/new"); said+=" the replay of $d: $a"
    if [[ "$b" =~ ^cov:\ ([0-9]+)\ new:\ ([0-9]+)/([0-9]+)(\ kept:.*)$ ]]; then said+=" (without the look ${b% kept*})"
      b="cov: $((BASH_REMATCH[1] + PLACES)) new: $((BASH_REMATCH[2] + NEW))/$((BASH_REMATCH[3] + NEW))${BASH_REMATCH[4]}"; fi
    case "$a$b" in *"NOT STEADY"*) why+="($k) $n, the inputs of $d: the measure is not steady, which says nothing about the driver: with the look [$a], without it [$b]; "; continue ;; esac
    c=$b; [ $k != m ] || c=$(laid "$b")
    [[ "$a" == cov:* ]] && [ "$([ $k = m ] && laid "$a" || echo "$a")" = "$c" ] || why+="($k) $n, the inputs of $d: with the look [$a], without it [$b]; "
    for h; do [ $h != cmp ] || continue; b=$(seen "$n-$h" "$W/$n-$d/new"); said+=" ($h $b)"; [[ "$b" == cov:* ]] && [ "$a" != "$b" ] || why+="($k) red $h, the inputs of $d: the replay does not see it [$b]; "; done
  done
  if [ $l = rust ]; then
    a=$(rcalls "$n-look"); b=$(rcalls "$n-cut"); c=$(diff <(echo "$b") <(echo "$a") | grep '^[<>]' | LC_ALL=C sort | uniq -c | awk '{ printf "%s %s %s ", $1, $2, $3 }'); said+=" (the step loop calls, against the driver without the look: ${c:-the same})"
    [ -n "$b" ] && [[ "$a$b" != *no\ * ]] && if [ $k = m ]; then [ "$c" = "$CALLS" ]; else [[ "$c" =~ ^([0-9]+ \< \<[^>]*\> )*([12] \> \<__sanitizer_cov_trace_const_cmp4\> )?(1 \> \<[^>]*memcmp\> )?$ ]]; fi || why+="($k) $n: the step loop's calls with the look and without it [$c]; "
    for h in look cut "$@"; do [ $h != red ] || continue; d="$W/$h/fuzz/rust/fv_diff.rs"; [ $h != look ] || d="$ROOT/fuzz/rust/fv_diff.rs"
      python3 -I "$ROOT/tests/harness_fv_controls/c191_places.py" "${B[$n-$h]:-none}" "$W/$n-look/new" "$d" > "$W/places-$n-$h" 2>&1 || why+="($k) $n-$h: the places were not listed [$(tail -1 "$W/places-$n-$h" | cut -c1-160)]; "; done
    a=$(inloop $k "$W/places-$n-look"); b=$(inloop $k "$W/places-$n-cut"); c=$(inloop $k "$W/places-$n-seen")
    [ -n "$a" ] && [ "$a" = "$b" ] || why+="($k) $n: the places in the step loop, with the look [$a], without it [$b]; "
    [ -n "$c" ] && [ "$c" != "$b" ] || why+="($k) red seen: no other place in the step loop [$c]; "
    said+=" (the step loop has the same places$([ $k != m ] || echo " in the driver's own lines"), seen has another; $(head -1 "$W/places-$n-look"), without the look $(head -1 "$W/places-$n-cut"))"
    [ $k = h ] || kept $k $n; return
  fi
  c=$(calls "$n-look"); [ -z "$c" ] || why+="($k) $n: the look calls $c; "
  for h; do case $h in seen|cmp) c=$(calls "$n-$h"); case $h:$c in seen:*counter*|cmp:*memcmp*counter*) said+=" ($h calls $c)" ;; *) why+="($k) red $h: not seen in the binary [$c]; " ;; esac ;; esac; done
  [ $k != a ] || kept $k $n
}
kept() { [ "$(ls "$W/$2-look/kept" | wc -l)" = 1 ] || why+="($1) $2: the search kept no input for the replay; "
  jq -e '.same_alone | length > 0' "$W/$2-look/run/fuzz.json" > /dev/null || why+="($1) $2: the text was not asked for; "; }
laid() { sed -E 's|^(cov: [0-9]+ new: [0-9]+)/[0-9]+|\1|' <<< "$1"; }   # (m): without F, which is told
inloop() { # inloop CASE FILE: the places of the step loop; in (m) those in lines of the driver
  local l; l=$(grep '^IN THE LOOP: ' "$2"); [ $1 != m ] || l=$(sed 's/^IN THE LOOP: //; s/; /\n/g' <<< "$l" | grep -vE '^[0-9]+ ([a-z_]+\.rs:[0-9]+|\}|)$'); echo "$l"; }
pair() { # pair CASE LANG [NAME RED]: with the look and without it, the same search; with the red, another. In (j) the replay decides both
  local n=${3:-$2} r=${4:-} a b d x y; search "$n-look" $2 "$ROOT"; a=$S; search "$n-cut" $2 "$W/cut"; b=$S; said+="; ($1) $n ${a#* }"
  [ -z "$r" ] || search "$n-$r" $2 "$W/$r"
  if [ $1 = j ]; then said+=" ($([ "$a" = "$b" ] && echo the same || echo another) search without the look)"
    for d in look cut; do x=$(seen "$n-look" "$W/$n-$d/new"); y=$(seen "$n-cut" "$W/$n-$d/new"); said+=" the replay of $d: $x"
      case "$x$y" in *"NOT STEADY"*) why+="($1) $n, the inputs of $d: the measure is not steady, which says nothing about the driver: with the look [$x], without it [$y]; "; continue ;; esac
      [[ "$x" == cov:* ]] && [ "$x" = "$y" ] || why+="($1) $n, the inputs of $d: with the look [$x], without it [$y]; "
      y=$(seen "$n-$r" "$W/$n-$d/new"); said+=" ($r $y)"; [[ "$y" == cov:* ]] && [ "$x" != "$y" ] || why+="($1) red $r, the inputs of $d: the replay does not see it [$y]; "; done
  else [ "$a" = "$b" ] || why+="($1) $n: with the look [$a], without it [$b]; "
    [ -z "$r" ] || { said+=" ($r ${S#* })"; [ "$S" != "$a" ] || why+="($1) red $r: the same search [$S]; "; }; fi
  [ "$r" != asks ] || jq -e '.same_alone | length > 0' "$W/$n-look/run/fuzz.json" > /dev/null || why+="($1) $n: the look did not run; "; }
for l in $langs; do case $l in cpp) fixed a cpp cpp red seen cmp; fixed g plain cpp seen; fixed l block cpp seen throws ;; rust) PLACES=-2 NEW=1; fixed b rust rust red seen; PLACES=4; fixed m vecrs rust seen; PLACES=-2 NEW=0; fixed h evenrs rust seen; PLACES=0 ;; js) pair c js js red; pair i js njs asks ;; python) pair d python; pair j python npy asks ;; jvm) pair e jvm; pair k jvm njvm asks ;; go) fixed f go go seen ;; esac; done
chmod -R u+w "$W" 2> /dev/null; find "$W/cut" "$W/red" "$W/seen" "$W/cmp" "$W/asks" "$W/throws" -mindepth 1 -delete
[ -z "$why" ] || { echo "c191_unseen_look WRONG $why"; exit 1; }
echo "c191_unseen_look OK$langs: the fuzzer sees nothing of the driver's look at the values$said${left:+; no toolchain for$left}"
