#!/usr/bin/env bash
# c190_stopped_look.sh OUTDIR — control c190: a process that dies while the driver looks behind an equal of `same`.
# The driver asks the binding's print_state (Rust: show_state) for the text of two states that `same` calls equal. If the process
# ends there, that is an ERROR which says which state was printed; anywhere else it is the finding it always was. The driver keeps
# a byte in a file for this (FV_LOOK_MARK, one file for each log); fuzz/run_fuzz.sh reads it (executor_verdict).
# Campaigns on examples/risk-limit, with a state that has a string and so is compared by its text:
#   (a) C++, ERROR, the oracle's state named: print_state reads freed memory (AddressSanitizer), (b) calls abort(), late, in the
#       campaign and not in the replay; the implementation's state named: (c) it loads a bool that is none (UndefinedBehaviorSanitizer),
#       (d) it follows a pointer that impl_step left in freed memory, (e) it never ends (the time limit);
#   (f) C++, FAIL: impl_step reads freed memory at a later step, after texts were asked for; (g) of two workers one dies in the
#       look and the other finds a mismatch; (h) the look's memory runs out: as before, a FAIL;
#   (i) C++, PASS: one input of 60,000 numbers and an address, printed at each step, below 5 s; the note names the large state;
#   (j) Rust: show_state calls abort(): ERROR; (k) impl_step panics after a text: FAIL.
# Reds: (a) with a copy of the harness whose driver keeps no byte: FAIL; (f) with one whose driver does not take the byte back: ERROR.
# Without a Rust toolchain (j) and (k) are left out and named. Prints one line "c190_stopped_look OK|WRONG|ERROR ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:?usage: c190_stopped_look.sh OUTDIR}"
err() { echo "c190_stopped_look ERROR $*"; exit 1; }
. "$ROOT/scripts/lib.sh"; . "$ROOT/tests/harness_fv_controls/lib_unpinned.sh"
mkdir -p "$OUT" && W=$(mktemp -d "$OUT/c190.XXXX") && W=$(cd "$W" && pwd) || err "cannot make a directory under $OUT"
why="" rust=1
[ -x "${FV_RUST_HOME:-$FV_ROOT/rust}/cargo/bin/cargo-fuzz" ] || { rust=0; [[ " ${FV_REQUIRE_LANGS:-} " != *" rust "* ]] || why+="required language rust (FV_REQUIRE_LANGS), but no toolchain; "; }
unpinned_specs "$W/unpinned" risk-limit="$ROOT/examples/risk-limit/lean" || err "the unpinned spec could not be made"
python3 -I - "$ROOT/examples" "$W" <<'P' || err "the bindings could not be written"
import shutil, sys
E, W = sys.argv[1:]
def sub(s, *pairs):
    for a, b in pairs:
        assert s.count(a) == 1, a
        s = s.replace(a, b)
    return s
b = open(f"{E}/risk-limit/cpp/fuzz/binding.hpp").read()
b = sub(b, ("#include \"risk.hpp\"\n", """#include <cstdlib>
#include <string>

#include "risk.hpp"
"""), ("using State = risk::State;\n", """// `by` says who made the state; print_state does not show it. The string keeps the driver from comparing the bytes.
struct State { uint64_t limit, pos, open, last; std::string text; int by = 0; int* left = nullptr; };
inline volatile int shown = 0, steps = 0;
inline int* freed() { int* p = new int(7); delete p; return p; }
inline bool worker(const char* w) { const char* e = std::getenv("FV_FUZZ_WORKER"); return e && std::string(e) == w; }
"""), ("return State{limit, pos, open, 0};", "return State{limit, pos, open, 0, \"\"};"),
    ("               fv_risk_last(s.limit, s.pos, s.open, o.op, o.q)};", "               fv_risk_last(s.limit, s.pos, s.open, o.op, o.q), \"\"};"),
    ("inline State impl_step(const State& s, const Op& o) { return risk::step(s, o.op, o.q); }", """inline State impl_step(const State& s, const Op& o) {
  const risk::State r = risk::step({s.limit, s.pos, s.open, s.last}, o.op, o.q);
  State t{r.limit, r.pos, r.open, r.last, "", 1};
  steps = steps + 1;
#if CASE == 'd'
  t.left = freed();
#elif CASE == 'f'
  if (steps > 1000) t.last += *static_cast<volatile int*>(freed());
#elif CASE == 'g'
  if (worker("1") && steps > 1000) t.pos ^= 1;
#endif
  return t;
}"""), ("""const State& s) {
  std::fprintf(f, "  %s limit""", """const State& s) {
  shown = shown + 1;
#if CASE == 'a'
  if (s.by == 0) std::fprintf(f, "%d", *static_cast<volatile int*>(freed()));
#elif CASE == 'b'
  if (s.by == 0 && shown > 1000) std::abort();
#elif CASE == 'c'
  if (s.by == 1) { volatile unsigned char c = 17; std::fprintf(f, "%d", *reinterpret_cast<volatile bool*>(&c)); }
#elif CASE == 'd'
  if (s.left) std::fprintf(f, "%d", *static_cast<volatile int*>(s.left));
#elif CASE == 'e'
  if (s.by == 1) for (volatile int i = 0;; i = 1 - i) {}
#elif CASE == 'g'
  if (worker("0") && s.by == 0) std::abort();
#elif CASE == 'h'
  static std::string* all = new std::string[100000];
  if (shown > 1000) for (int i = 0; i < 100000; ++i) all[i].assign(1u << 20, 'x');
#endif
  std::fprintf(f, "  %s limit"""), ("(void)oracle_step(State{m, m / 2, m / 4, 0}, Op{0, m / 8});", "(void)oracle_step(State{m, m / 2, m / 4, 0, \"\"}, Op{0, m / 8});"))
for c in "abcdefgh":
    shutil.copytree(f"{E}/risk-limit/cpp/fuzz", f"{W}/fuzz-{c}")
    open(f"{W}/fuzz-{c}/binding.hpp", "w").write(b.replace("#pragma once\n", f"#pragma once\n#define CASE '{c}'\n", 1))
for c in "jk":
    shutil.copytree(f"{E}/risk-limit-rust/fuzz", f"{W}/fuzz-{c}")
    f = f"{W}/fuzz-{c}/fuzz_targets/diff_risk.rs"; s = open(f).read()
    # the implementation's state is another one in a field that `same` and show_state leave out: `last` above 1
    s = sub(s, ("        risk::step(*s, op.0, op.1)\n", "        let mut t = risk::step(*s, op.0, op.1);\n        t.last += 2;\n" + ("""        static N: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        if N.fetch_add(1, std::sync::atomic::Ordering::Relaxed) > 1000 { panic!("the implementation gives up"); }
""" if c == "k" else "") + "        t\n"),
        ("        a == b\n", "        a.limit == b.limit && a.pos == b.pos && a.open == b.open && a.last % 2 == b.last % 2\n"),
        ('        format!("limit={} pos={} open={} last={}", s.limit, s.pos, s.open, s.last)\n',
         ("        if s.last < 2 { std::process::abort(); }\n" if c == "j" else "") + '        format!("limit={} pos={} open={} last={}", s.limit, s.pos, s.open, s.last % 2)\n'))
    open(f, "w").write(s)
open(f"{W}/long.hpp", "w").write("""#include <cinttypes>
#include <memory>
namespace binding {
struct State { std::vector<uint32_t> v; std::shared_ptr<int> owner; };
inline State mk() { return {std::vector<uint32_t>(60000, 1), std::make_shared<int>(1)}; }
struct Op {};
inline State initial_state(FuzzedDataProvider&) { return mk(); }
inline Op make_op(FuzzedDataProvider&, const State&) { return {}; }
inline State oracle_step(const State&, const Op&) { return mk(); }
inline State impl_step(const State&, const Op&) { return mk(); }
inline bool same(const State& a, const State& b) { return a.v == b.v; }
inline void print_state(FILE* f, const char*, const State& s) { std::fprintf(f, "owner=%p", static_cast<void*>(s.owner.get())); for (auto e : s.v) std::fprintf(f, " %u", e); }
inline void print_op(FILE*, const Op&) {}
inline void warm_up() {}
}
extern "C" int fv_oracle_init(void) { return 0; }
""")
P
for r in nomark noreset; do
  mkdir "$W/$r" && bash "$ROOT/tests/harness_fv_controls/lib_copy.sh" "$W/$r" --exclude=./tests || err "the red copy $r could not be made"
  python3 -I - "$W/$r/fuzz/diff_oracle_template.cpp" $r <<'P' || err "the red copy $r could not be edited"
import sys
p, r = sys.argv[1:]; s = open(p).read()
a, b = {"nomark": ("  *mark = at;\n", "  (void)mark; (void)at;\n"), "noreset": (" fvexact::look(0); }", " }")}[r]
if s.count(a) != 1: sys.exit(f"{a}: {s.count(a)}")
open(p, "w").write(s.replace(a, b))
P
done
campaign() { # campaign NAME HARNESS CASE EXIT DETAIL [ARG...]: the detail must match the pattern DETAIL
  local n=$1 h=$2 c=$3 e=$4 want=$5 rc d impl=$ROOT/examples/risk-limit/cpp/impl la=(); shift 5
  case $c in j|k) impl=$ROOT/examples/risk-limit-rust/impl; la=(--lang rust) ;; esac
  mkdir "$W/run-$n" && cp -r "$(up_lean risk-limit)" "$W/run-$n/lean" && cp -r "$W/fuzz-$c/corpus" "$W/run-$n/corpus" || err "the copies for $n failed"
  env "${UP_ENV[@]}" "$h/fuzz/run_fuzz.sh" "${la[@]}" --lean-project "$W/run-$n/lean" --lock "$(up_lock risk-limit)" --cmake-dir "$W/fuzz-$c" --target diff_risk \
    --impl-dir "$impl" --corpus "$W/run-$n/corpus" --no-merge --runs 20000 "$@" --out "$W/run-$n/run" > "$W/run-$n/out" 2>&1; rc=$?
  d=$(jq -r .detail "$W/run-$n/run/fuzz.json" 2> /dev/null)
  [ $rc = "$e" ] && [[ "$d" =~ $want ]] || why+="($n) exit $rc [$(cut -c1-330 <<< "$d")], want $e [$want]; "; }
O="^setup: the driver was stopped while the binding's print_state \(show_state\) printed the oracle's state\. "
I="^setup: the driver was stopped while the binding's print_state \(show_state\) printed the state that impl_step returned, after it printed the oracle's: .* or impl_step left it in that state .*"
campaign a "$ROOT" a 3 "${O}sanitizer: AddressSanitizer: heap-use-after-free; read the report in .*/replay\.log"
campaign b "$ROOT" b 3 "${O}.*; read the report in .*/campaign\.log"
campaign c "$ROOT" c 3 "${I}(sanitizer|runtime error|.*bool).*"
campaign d "$ROOT" d 3 "${I}sanitizer: AddressSanitizer: heap-use-after-free"
campaign e "$ROOT" e 3 "${I}HANG: input exceeded"
campaign f "$ROOT" f 1 '^sanitizer: AddressSanitizer: heap-use-after-free'
campaign g "$ROOT" g 1 'mismatch.*worker 1 of 2' --jobs 2
[ "$(od -An -tu1 -N1 "$W/run-g/run/workers/w0.log.look" | tr -d ' ')" = 1 ] || why+="(g) worker 0 did not die in the look; "
campaign h "$ROOT" h 1 'out-of-memory|^OOM|memory'
campaign red-a "$W/nomark" a 1 'sanitizer: AddressSanitizer: heap-use-after-free'
campaign red-f "$W/noreset" f 3 '^setup: the driver was stopped'
if clang++ -std=c++17 -O1 -g -fsanitize=fuzzer,address,undefined -fno-sanitize-recover=all -DDIFF_ORACLE_BINDING='"long.hpp"' -I"$W" -I"$ROOT/fuzz" "$ROOT/fuzz/diff_oracle_template.cpp" -o "$W/long" > "$W/long.build" 2>&1; then
  head -c 16 /dev/zero | tr '\0' '\377' > "$W/long.in"; "$W/long" "$W/long.in" > "$W/long.out" 2>&1; rc=$?
  ms=$(sed -nE 's/^Executed .* in ([0-9]+) ms$/\1/p' "$W/long.out")
  [ $rc = 0 ] && [ "${ms:-99999}" -lt 5000 ] && grep -q 'NOTE compared by `same` alone: .*(a large state: after 4 MiB of text or 2 s' "$W/long.out" || why+="(i) exit $rc, ${ms:-no} ms [$(grep NOTE "$W/long.out" | cut -c1-200 | tr '\n' ' ')]; "
else why+="(i) not built [$(grep -m1 error: "$W/long.build" | cut -c1-200)]; "; fi
left="; WITHOUT (j) and (k): no Rust toolchain" with=""
if [ $rust = 1 ]; then left="" with="; Rust: (j) show_state calls abort(): ERROR, (k) impl_step panics after a text: FAIL"
  campaign j "$ROOT" j 3 "$O"
  campaign k "$ROOT" k 1 '^panic: .*the implementation gives up'
fi
chmod -R u+w "$W" 2> /dev/null; find "$W/nomark" "$W/noreset" -mindepth 1 -delete; rm -f "$W/long"
[ -z "$why" ] || { echo "c190_stopped_look WRONG $why"; exit 1; }
echo "c190_stopped_look OK C++: the process dies while the driver asks print_state for a text: ERROR that names the oracle's state, (a) under AddressSanitizer, (b) with abort() in the campaign, or the implementation's, (c) under UndefinedBehaviorSanitizer, (d) at a pointer that impl_step left in freed memory, (e) at the time limit; FAIL: (f) impl_step reads freed memory after a text was asked for, (g) two workers, one dies in the look and one finds a mismatch, (h) memory runs out in the look; (i) 60,000 numbers and an address at each step: $ms ms for an input, and a note$with; reds: a driver that keeps no byte (FAIL for (a)) and one that does not take it back (ERROR for (f))$left"
