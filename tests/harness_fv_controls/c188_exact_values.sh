#!/usr/bin/env bash
# c188_exact_values.sh OUTDIR — control c188: where the binding's `same` says "equal", the driver compares the values itself.
# `same` compares with the `==` of the types it is given. If such a type is the implementation's and has a loose `==` (an
# amount with a tolerance), `same` calls two different states equal, and up to v0.4.7 the campaign passed.
#   (a) C++: small bindings whose `same` always says "equal", built with the driver alone. 8 states that differ (a type with a loose
#       ==, one in a vector or a map; a plain vector, array or string, exact even if the text shows only its beginning): ERROR, exit
#       88. 4 equal ones: no word. 10 honest ones whose bytes differ or cannot be compared (padding, a packed struct, pointers to
#       a type that is only declared, a container without iterator_traits, a union with stale bytes, bit-fields, elements not in use): built,
#       and a note that the text was compared. 2 whose text hides the difference: a NOTE that they rest on `same` alone. One state that
#       is only a text, and 41 pairs of texts: different words, a flag or a hash in hex, a swap inside a map: ERROR; the sign of a
#       zero, a NaN, an address, another order (both texts printed): a NOTE; print_state throws: its own ERROR, and the
#       input is kept; a sanitizer stops it: the driver's byte says so (the verdict: c190); it leaks: nothing; it writes elsewhere: a
#       NOTE, and after 100 looks it is left alone; it counts its calls or prints an address: a NOTE; it is slow: 2 s in an input. The limits count from the
#       start of each input, also if its first step has the same bytes on both sides (red: the count set back later);
#   (b) Python: 100 pairs of values with the driver's own functions, in 20 s each (built-in types, subclasses with a loose == and with
#       attributes, types written in C, two classes, objects that name each other, a state of 140,000 values, a
#       value in a table beside the state: u64_values is asked for it in the replay only), and 7 inputs of 64 steps,
#       in 5 of which the count runs out at a later step: a note, before the look stops; Rust: the pairs of texts of
#       (a), a panic in show_state at either state, a counter, a large and a slow one,
#       one whose limit runs out at a later step, the same bytes;
#   (c) campaigns on examples/risk-limit with a drift of one unit and a type that takes two amounts one apart as equal, in
#       C++, Python and Rust: ERROR, and the reason quotes `same`. The same drift with plain numbers: FAIL (C++);
#   (d) C++: a state with a pointer that differs: PASS, fuzz.json "same_alone" and the line behind the PASS (in the closure: c174 (i));
#   (e) C++: a project that vendors an older driver, which does not look: PASS as before, and the run says that every value
#       rests on `same` alone, with the driver's commit;
#   (f) Rust: an older fv_diff.rs that the project's build.rs takes by its path, vendored under its pin, over the drift of (c): PASS, and
#       the run says that every value rests on `same` alone, with the driver's commit; under another name: ERROR, for its fuzz-only
#       code. The shipped Rust and EVM examples: PASS without that sentence. Red: a runner that does not ask the Rust binary says nothing.
# Reds: the campaigns of (c) with a copy of the harness whose drivers do not look again (as v0.4.7): PASS, each of them.
# A language whose toolchain is absent is left out and named. Prints one line "c188_exact_values OK|WRONG|ERROR ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:?usage: c188_exact_values.sh OUTDIR}"
err() { echo "c188_exact_values ERROR $*"; exit 1; }
. "$ROOT/scripts/lib.sh"
mkdir -p "$OUT" && W=$(mktemp -d "$OUT/c188.XXXX") && W=$(cd "$W" && pwd) || err "cannot make a directory under $OUT"
why="" left="" rs="" fs=""
cat > "$W/types.hpp" <<'H'
// One state type for each CASE; the oracle's side returns one(), the implementation's two(). `same` says "equal".
#include <array>
#include <cinttypes>
#include <ctime>
#include <map>
#include <memory>
#include <unordered_map>
namespace binding {
struct Amount { uint64_t v; Amount(uint64_t x = 0) : v(x) {} operator uint64_t() const { return v; } };  // its == may be anything
struct Impl;                                                   // declared only
struct __attribute__((packed)) Wire { uint8_t t; uint64_t px; };
template <class T> class Ring {                                // a container that range-for accepts, without iterator_traits
  T buf[8]{}; size_t n = 0;
 public:
  using value_type = T;
  struct const_iterator { const T* p; const T& operator*() const { return *p; } const_iterator& operator++() { ++p; return *this; }
                          bool operator!=(const const_iterator& o) const { return p != o.p; } };
  const_iterator begin() const { return {buf}; }
  const_iterator end() const { return {buf + n}; }
};
static uint64_t cell1 = 7, cell2 = 7;
[[maybe_unused]] static bool first = false;   // the first step of an input
template <class S> S stale(int fill) { S s; std::memset(static_cast<void*>(&s), fill, sizeof s); asm volatile("" : : "r"(&s) : "memory"); return s; }   // what lies in unused bytes
#define TWO(T, X, Y) using State = T; static State one() { return X; } static State two() { return Y; }
#define A(...) __VA_ARGS__
#define SHOW(...) inline void print_state(FILE* f, const char* tag, const State& s) { (void)s; std::fprintf(f, "  %s ", tag); std::fprintf(f, __VA_ARGS__); std::fprintf(f, "\n"); }
#if CASE == 0      // the text is all there is to it: ONE and TWO in the environment
struct S { std::string t; }; TWO(S, A(S{std::getenv("ONE")}), A(S{std::getenv("TWO")}))
inline void print_state(FILE* f, const char* tag, const State& s) {
  const char* how = std::getenv("HOW"); const std::string h = how ? how : "";
  if (h == "elsewhere") { std::fprintf(stderr, "ELSEWHERE\n"); return; }
#ifdef __cpp_exceptions
  if (h == "throw") throw 1;
#endif
  if (h == "null") std::fprintf(f, "%d", *reinterpret_cast<volatile int*>(s.t.size() - s.t.size()));
  if (h == "bool") { volatile unsigned char c = 17; std::fprintf(f, "%d", *reinterpret_cast<volatile bool*>(&c)); }
  static int calls = 0; ++calls;
  if (h == "count") std::fprintf(f, "#%d ", calls);              // no function of the state
  if (h == "where") std::fprintf(f, "<S 0x%llX> ", 0x7000000000000000ull + reinterpret_cast<uintptr_t>(&s));
  if (h == "late" && calls <= 6) return;                         // an empty book prints nothing
  if (h == "slow") { const std::clock_t t = std::clock(); while (std::clock() - t < CLOCKS_PER_SEC / 10) {} }
  if (h == "leak") { int* volatile p = new int[4]; p = nullptr; }
  std::fprintf(f, "  %s %s\n", tag, s.t.c_str());
}
// 1-9: different, must be an ERROR
#elif CASE == 1
TWO(Amount, Amount(5), Amount(6)) SHOW("%" PRIu64, s.v)
#elif CASE == 2
struct S { bool ok; std::vector<Amount> v; }; TWO(S, A(S{true, {1, 2}}), A(S{true, {1, 3}})) SHOW("%" PRIu64 ",%" PRIu64, s.v[0].v, s.v[1].v)
#elif CASE == 3    // the text shows the first byte only
using S = std::vector<uint8_t>; TWO(S, S(1000, 7), [] { S s(1000, 7); s[999] = 8; return s; }()) SHOW("%d", s[0])
#elif CASE == 4
using S = std::vector<uint32_t>; TWO(S, S(3, 7), S(4, 7)) SHOW("%u", s[0])
#elif CASE == 5
using S = std::array<uint64_t, 3>; TWO(S, A(S{1, 2, 3}), A(S{1, 2, 4})) SHOW("%" PRIu64, s[0])
#elif CASE == 6
TWO(std::string, "abc", "abd") SHOW("%zu", s.size())
#elif CASE == 7    // a map whose text shows the difference
using M = std::map<int, Amount>; TWO(M, A({{1, 5}, {2, 6}}), A({{1, 5}, {2, 7}})) inline void print_state(FILE* f, const char*, const State& s) { for (const auto& e : s) std::fprintf(f, "%d: %" PRIu64 ", ", e.first, e.second.v); }
#elif CASE == 8    // an element whose == is not to be called
enum class E : uint8_t { a, b }; bool operator==(E, E) = delete; bool operator<(E, E) = delete;
using S = std::vector<E>; TWO(S, A(S{E::a, E::a}), A(S{E::a, E::b})) SHOW("%d", int(s[0]))
// 20-29: equal values, no word
#elif CASE == 20   // a capacity
using S = std::vector<uint8_t>; TWO(S, S(9, 7), [] { S s(500, 7); s.resize(9); return s; }()) SHOW("%d", s[0])
#elif CASE == 21
TWO(std::string, "a text that is too long to lie in place", std::string("a text that is too long to lie in place")) SHOW("x")
#elif CASE == 22   // a pointer to a type that is only declared, and the same bytes
struct S { uint64_t q; Impl* h; }; TWO(S, A(S{1, nullptr}), A(S{1, nullptr})) SHOW("%" PRIu64, s.q)
#elif CASE == 23
struct S { Amount a; int e[4]; bool b; }; static S mk() { S s = stale<S>(3); s.a = 5; for (int& x : s.e) x = 1; s.b = true; return s; } TWO(S, mk(), mk()) SHOW("x")
// 30-49: the bytes differ or cannot be compared, the texts are the same: a NOTE for the record
#elif CASE == 30   // padding
struct S { uint64_t a; bool b; }; static S mk(int f) { S s = stale<S>(f); s.a = 5; s.b = true; asm volatile("" : : "r"(&s) : "memory"); return s; } TWO(S, mk(0), mk(255)) SHOW("%" PRIu64 " %d", s.a, s.b)
#elif CASE == 31   // a packed struct beside a string
struct S { Wire w; std::string name; }; TWO(S, A(S{{1, 5}, "x"}), A(S{{1, 5}, "x"})) SHOW("%" PRIu64, uint64_t(s.w.px))
#elif CASE == 32
struct S { uint64_t q; std::shared_ptr<Impl> h; }; TWO(S, A(S{1, nullptr}), A(S{1, nullptr})) SHOW("%" PRIu64, s.q)
#elif CASE == 33
struct S { uint64_t q; FILE* log; std::string t; }; TWO(S, A(S{1, nullptr, ""}), A(S{1, nullptr, ""})) SHOW("%" PRIu64, s.q)
#elif CASE == 34
struct S { uint64_t q; Ring<uint64_t> r; std::string t; }; TWO(S, A(S{1, {}, ""}), A(S{1, {}, ""})) SHOW("%" PRIu64, s.q)
#elif CASE == 35 || CASE == 36   // a tagged union whose other arm is longer, with stale bytes in it (36: a bool there)
#if CASE == 35
struct S { uint64_t seq; int tag; union { struct { uint64_t amount; } deposit; struct { uint64_t amount, fee; } withdraw; } u; };
#else
struct S { uint64_t seq; int tag; union { struct { uint64_t amount; } deposit; struct { uint64_t amount; bool fast; } withdraw; } u; };
#endif
static S dep(int f) { S s = stale<S>(f); s.seq = 1; s.tag = 0; s.u.deposit.amount = 5; return s; } TWO(S, dep(0), dep(17)) SHOW("%" PRIu64, s.u.deposit.amount)
#elif CASE == 37   // bit-fields that nobody can take the address of
struct S { unsigned __int128 w : 100; char16_t c : 9; bool b : 1; std::string t; }; TWO(S, A(S{1, 1, true, ""}), A(S{1, 1, true, ""})) SHOW("%d", int(s.b))
#elif CASE == 38   // elements that are not in use, and a text that shows those in use
struct S { uint64_t items[4]; size_t n; bool b; }; static S mk(uint64_t old) { S s = stale<S>(0); s.items[0] = 5; s.items[1] = old; s.n = 1; return s; } TWO(S, mk(0), mk(2)) SHOW("%" PRIu64, s.items[0])
#elif CASE == 39   // no copy, no move, virtual
struct S { std::unique_ptr<int> p; uint64_t q; virtual ~S() = default; explicit S(uint64_t x) : p(new int(1)), q(x) {} S(const S& o) : p(new int(*o.p)), q(o.q) {} S& operator=(const S& o) { q = o.q; return *this; } }; TWO(S, S(1), S(1)) SHOW("%" PRIu64, s.q)
// 50-: a difference that the text does not show: a NOTE behind the PASS
#elif CASE == 50
struct S { uint64_t a, hidden; }; TWO(S, A(S{1, 2}), A(S{1, 3})) SHOW("%" PRIu64, s.a)
#elif CASE == 51
struct S { const uint64_t* p; }; TWO(S, A(S{&cell1}), A(S{&cell2})) SHOW("%" PRIu64, *s.p)
#elif CASE == 60   // 30,000 letters of text, and the first step of each input has the same bytes on both sides
struct S { uint64_t a[4]; bool b; }; static S mk(int f) { S s = stale<S>(f); for (uint64_t& x : s.a) x = 5; s.b = true; asm volatile("" : : "r"(&s) : "memory"); return s; }   // more than two registers: the padding comes along
using State = S; static State one() { return mk(0); } static State two() { const int f = first ? 0 : 255; first = false; return mk(f); }
inline void print_state(FILE* f, const char*, const State&) { static const std::string t(30000, 'x'); std::fputs(t.c_str(), f); }
#endif
struct Op {};
inline State initial_state(FuzzedDataProvider&) { first = true; return one(); }
inline Op make_op(FuzzedDataProvider&, const State&) { return {}; }
inline State oracle_step(const State&, const Op&) { return one(); }
inline State impl_step(const State&, const Op&) { return two(); }
inline bool same(const State&, const State&) { return true; }
inline void print_op(FILE*, const Op&) {}
inline void warm_up() {}
}  // namespace binding
extern "C" int fv_oracle_init(void) { return 0; }
H
export FV_FUZZ_ARTIFACT_DIR="$W/a" FV_LOOK_MARK="$W/mark"; mkdir "$W/a"; printf '\0' > "$W/mark"   # as in the replay: the driver asks for the texts
seen() { # seen FILE STATUS: what the driver said: different | broken (print_state's own fault) | alone | text | ok
  if grep -q '^diff-oracle: SETUP ERROR: `same` must be bit-exact' "$1"; then [ "$2" = 88 ] && echo different || echo "exit $2"
  elif grep -q '^diff-oracle: SETUP ERROR: print_state' "$1"; then echo broken
  elif [ "$2" != 0 ]; then echo "mark $(od -An -tu1 -N1 "$1.look" 2> /dev/null | tr -d ' ')"   # what the driver did when the process died
  elif grep -q '^diff-oracle: NOTE compared by `same` alone' "$1"; then echo alone
  elif grep -q '^diff-oracle: NOTE compared by `same` and the text of [a-z]*_\?[sS]tate' "$1"; then echo text; else echo ok; fi; }
built() { # built CASE STD [FLAGS [DRIVER]]
  clang++ -std=c++$2 -O1 -g -fsanitize=fuzzer,address,undefined -fno-sanitize-recover=all ${3:-} "-DCASE=$1" -DDIFF_ORACLE_BINDING='"types.hpp"' -I"$W" -I"$ROOT/fuzz" \
    "${4:-$ROOT/fuzz/diff_oracle_template.cpp}" -o "$W/a/t$1" > "$W/a/b$1" 2>&1 || { echo "(a) $1: not built [$(grep -m1 error: "$W/a/b$1" | cut -c1-200)]; "; return 1; }; }
one() { # one CASE STD WANT
  built $1 $2 || return; local got; "$W/a/t$1" -artifact_prefix="$W/a/" -runs=3 > "$W/a/o$1" 2>&1; got=$(seen "$W/a/o$1" $?); [ "$got" = "$3" ] || echo "(a) $1: $got, want $3; "; rm -f "$W/a/t$1"; }
n=0; states=$(seq 1 8; seq 20 23; seq 30 39; echo 50 51)
for c in $states; do want=different; [ $c -lt 20 ] || want=ok; [ $c -lt 30 ] || want=text; [ $c -lt 50 ] || want=alone; std=17; [ $((c % 3)) != 0 ] || std=20
  one $c $std $want > "$W/a/r$c" & n=$((n + 1)); [ $((n % 2)) = 1 ] || wait; done; wait
[ "$(ls "$W"/a/r* | wc -l)" = 24 ] && [ "$(ls "$W"/a/o* | wc -l)" = 24 ] || why+="(a) not all 24 states ran; "
grep -q "have another element at \[1\]" "$W/a/o8" && grep -q "have 3 and 4 elements" "$W/a/o4" || why+="(a) the words for an array of integers; "
why+=$(cat "$W"/a/r*)
# one state, many pairs of texts: WANT|ONE|TWO[|HOW]
cat > "$W/pairs" <<'H'
different|pos=5 open=1|pos=6 open=1
different|pos: 5, open: 1|pos: 1, open: 5
different|{1: 5, 2: 6}|{1: 6, 2: 5}
different|flags=0x5|flags=0x6
different|h=0x00006020000000a0|h=0x00006020000000b0
different|h=0x6020000000|h=0x6020000001
different|v=-1|v=1
different|v=-0.5|v=0.5
different|v=0|v=nan
different|v=100|v=1
different|v=0.10|v=0.01
different|1 2|1 2 2
different|BUY 5@100|BUY 5@101
different|a=|a=5
different|v=1e10|v=1e1
ok-text|same|same
alone|v=-0.0|v=0.0
alone|v=-0|v=0
alone|v=-0e+00|v=0e+00
alone|v=nan|v=-nan
alone|v=1.50|v=1.5
alone|v=5.0|v=5
alone|p=0x602000000010 q=1|p=0x5020000000a0 q=1
alone|p=0x7fff0000001|p=0x7fff0000002
alone|{1: 5, 2: 6}|{2: 6, 1: 5}
alone|5 6|6 5
alone|p=x@0x602000000010|p=x@0x502000000010
alone|<S 0x602000000010>|<S 0x502000000010>
alone|0x60200000001A->0x602000000020|0x60200000002B->0x602000000030
alone|v=0x0p+0|v=-0x0p+0|printf
alone|a=1;b=(2)|a=1; b=( 2 )
alone|a=b=-0|a=b=0
different|0x60200000001A n=1|0x60200000002B n=2
alone|x|y|elsewhere
broken|x|x|throw
mark 1|x|x|null
mark 1|x|x|bool
ok-text|x|x|leak
alone|x|x|count
alone|x|x|where
different|x|y|late
H
if why+=$(built 0 17); then n=0; while IFS='|' read -r want x y how; do n=$((n + 1))
    runs=3; [ "$how" != elsewhere ] || runs=300; printf '\0' > "$W/a/p$n.look"
    ONE=$x TWO=$y HOW=$how FV_LOOK_MARK="$W/a/p$n.look" "$W/a/t0" -artifact_prefix="$W/a/" -runs=$runs > "$W/a/p$n" 2>&1; got=$(seen "$W/a/p$n" $?); [ "$got" = "${want#ok-}" ] || why+="(a) texts [$x] [$y] $how: $got, want $want; "; done < "$W/pairs"
  [ $n = 41 ] || why+="(a) $n of 41 pairs of texts ran; "
  p() { grep -l "$1" $(ls "$W"/a/p* | grep -v look) | wc -l; }
  [ "$(p '^ELSEWHERE')" = 1 ] && [ "$(cat "$W"/a/p* | grep -c '^ELSEWHERE')" = 200 ] || why+="(a) a print_state that writes elsewhere: not left alone after 100 looks; "
  [ "$(p 'an unordered container, or two values exchanged')" = 2 ] && [ "$(p '^  impl:     oracle 6 5$')" = 1 ] || why+="(a) another order: not both causes, or not both texts; "
  [ "$(p 'print_state says different things about one state')" = 2 ] || why+="(a) a counter and an address in the text are not named; "
  [ "$(p "SETUP ERROR: print_state throws while it prints the oracle's state; ")" = 1 ] || why+="(a) a print_state that throws is not named; "
  mkdir "$W/a/kept"; FV_FUZZ_ARTIFACT_DIR="$W/a/kept" ONE=x TWO=x HOW=throw "$W/a/t0" -artifact_prefix="$W/a/" -runs=3 > /dev/null 2>&1; [ "$(ls "$W/a/kept" | grep -c '^binding-error-')" = 1 ] || why+="(a) print_state throws: no input kept; "
  # the time for all looks of a replay: 3 s here, and an input takes 2 s: it ends within the second one, and only the first is counted
  head -c 16 /dev/zero | tr '\0' '\377' > "$W/a/in"; FV_LOOK_SECONDS=3 ONE=x TWO=x HOW=slow "$W/a/t0" "$W/a/in" "$W/a/in" "$W/a/in" > "$W/a/ends" 2>&1; got="$? $(grep -c '^diff-oracle: LOOK ENDS after 1 inputs$' "$W/a/ends")"; [ "$got" = "0 1" ] || why+="(a) the time for all looks: [$got $(grep 'LOOK ENDS' "$W/a/ends")]; "
  ONE=x TWO=x HOW=slow "$W/a/t0" "$W/a/in" > "$W/a/slow" 2>&1; ms=$(sed -nE 's/^Executed .* in ([0-9]+) ms$/\1/p' "$W/a/slow")   # 64 steps of 0.2 s
  [ "${ms:-99999}" -lt 6000 ] && grep -q '(a large state: after 4 MiB of text or 2 s in one input' "$W/a/slow" || why+="(a) a slow print_state: ${ms:-no} ms, $(grep -c NOTE "$W/a/slow") notes; "
fi
# The limits count from the start of each input: two of 64 steps stay below 4 MiB of text each, not together. Red: the count is set
# back behind the test for the same bytes, so that an input whose first step has them goes on with the last one's count.
python3 -I - "$ROOT/fuzz/diff_oracle_template.cpp" "$W/late.cpp" <<'P' || why+="(a) the red for the count could not be made; "
import sys
s = open(sys.argv[1]).read(); r = "  if (step == 0) { bytes = 0; seconds = 0; }\n"; b = "    static std::set<std::string> said;\n"
assert s.count(r) == 1 and s.count(b) == 1; open(sys.argv[2], "w").write(s.replace(r, "").replace(b, r + b))
P
head -c 16 /dev/zero | tr '\0' '\377' > "$W/a/in"
if why+=$(built 60 17); then "$W/a/t60" "$W/a/in" "$W/a/in" > "$W/a/o60" 2>&1; got=$(seen "$W/a/o60" $?); [ "$got" = text ] || why+="(a) two inputs of 3.8 MB of text: $got, want text; "; fi
if why+=$(built 60 17 "" "$W/late.cpp"); then "$W/a/t60" "$W/a/in" "$W/a/in" > "$W/a/o61" 2>&1; got=$(seen "$W/a/o61" $?); [ "$got" = alone ] && grep -q '(a large state: ' "$W/a/o61" || why+="(a) red, the count set back too late: $got, want alone; "; fi
rm -f "$W/a/t60"; built 0 20 "-fno-exceptions -fno-rtti" > "$W/a/r0" || why+=$(cat "$W/a/r0"); rm -f "$W/a/t0"
# In the search no text is asked for: the first input whose two states have other bytes is kept for the replay, and there it is an ERROR.
if why+=$(built 1 17) && why+=$(built 23 17); then mkdir "$W/a/k1" "$W/a/k23"
  head -c 16 /dev/zero | tr '\0' '\377' > "$W/a/in"; printf 'abcdefgh' > "$W/a/in2"
  for c in 1 23; do env -u FV_LOOK_MARK FV_LOOK_KEEP="$W/a/k$c" "$W/a/t$c" "$W/a/in" "$W/a/in2" > "$W/a/s$c" 2>&1; echo "$? $(ls "$W/a/k$c" | wc -l) $(grep -c '^diff-oracle: ' "$W/a/s$c")"; done > "$W/a/search"
  env -u FV_LOOK_MARK FV_LOOK_KEEP="$W/a/none" "$W/a/t1" "$W/a/in" > "$W/a/s0" 2>&1; echo "$? $(grep -c 'NOTE compared by `same` alone: an input whose two states have other bytes (it could not be kept in' "$W/a/s0")" >> "$W/a/search"
  [ "$(tr '\n' ' ' < "$W/a/search")" = "0 1 0 0 0 0 0 1 " ] && cmp -s "$W/a/in" "$W"/a/k1/* || why+="(a) the search: [$(tr '\n' ' ' < "$W/a/search")]; "
  "$W/a/t1" "$W"/a/k1/* > "$W/a/s2" 2>&1; got=$(seen "$W/a/s2" $?); [ "$got" = different ] || why+="(a) the kept input: $got, want different; "
  mkdir "$W/a/again"; if why+=$(built 38 17); then FV_LOOK_KEEP="$W/a/again" "$W/a/t38" "$W/a/in" "$W/a/in2" > "$W/a/s3" 2>&1; got="$? $(ls "$W/a/again" | wc -l)"; [ "$got" = "0 2" ] || why+="(a) the replay does not say which inputs differ again: [$got]; "; rm -f "$W/a/t38"; fi
  rm -f "$W/a/t1" "$W/a/t23"; fi
unset FV_FUZZ_ARTIFACT_DIR FV_LOOK_MARK

cat > "$W/values.py" <<'P'
import sys,types,os,re,enum,collections,dataclasses,array,ctypes,datetime,decimal,fractions,signal
from decimal import Decimal as Dec
src=open(sys.argv[1]).read()
class Exit(Exception): pass
a=src.index("# --- the values behind"); b=src.index('PHASE = ["start"]')
ns={}; exec("import datetime,decimal,enum,hashlib,os,re,struct,sys,types\nSETUP_EXIT=88\n"+src[a:b],ns)
class B:
    show_state=staticmethod(repr); show_op=staticmethod(repr); u=None
    @staticmethod
    def u64_values(s): return B.u(s) if B.u else []
ns["B"]=B; ns["REPLAY"]=False
class L(int):
    def __eq__(s,o): return abs(int(s)-int(o))<=1
    __hash__=int.__hash__
class LS(str):
    def __eq__(s,o): return True
    __hash__=str.__hash__
class I(enum.IntEnum): X=1; Y=2
class P(enum.Enum): X=1; Y=L(2)
@dataclasses.dataclass
class D: pos:int; name:str="a"
class S:
    __slots__=("pos","__priv")
    def __init__(s,p,q=0): s.pos=p; s.__priv=q
    def __eq__(s,o): return True
class LD(dict):
    def items(self): return []
N=collections.namedtuple("N","pos last")
class LT(tuple):
    def __iter__(self): return iter(())
def sub(t,**d): return type("X",(t,),{"__eq__":lambda s,o:True,"__hash__":None,**d})
def put(x,**kw):
    for k,v in kw.items(): setattr(x,k,v)
    return x
XDec,XDeque,XTime,XArray,XComplex,XErr,XDict,XList,XInt,XFloat=[sub(t) for t in (Dec,collections.deque,datetime.datetime,array.array,complex,ValueError,dict,list,int,float)]
class XC(ctypes.Structure): _fields_=[("v",ctypes.c_uint64)]
class Order:
    def __init__(s,q): s.qty=q
    def __eq__(s,o): return s.qty==o.qty
class Buy(Order): pass
class Sell(Order): pass
class Open: pass
class Closed: pass
class Up(S):
    __slots__=("__priv",)
    def __init__(s,p,q,r): S.__init__(s,p,q); s.__priv=r
S2=type("S",(S,),{"__slots__":("_S__priv",)})   # the same name and slot in a class and in its base: one key
class Q(enum.Enum): X=1
class Node:
    def __init__(s,v): s.v,s.prev,s.next=v,None,None
def ring(*vs):
    n=[Node(v) for v in vs]
    for i,x in enumerate(n): x.prev=n[i-1]; x.next=n[(i+1)%len(n)]
    return n
class Tree:
    def __init__(s,up,d): s.up=up; s.kids=[Tree(s,d-1) for _ in range(3)] if d else []
class K:
    def __init__(s,v): s.v=v
class Outside:                                          # its value lies in a table beside it
    table=__import__("weakref").WeakKeyDictionary()
    def __init__(s,v): s.table[s]=v
class OutInt(int):
    table={}
    def __init__(s,v): s.table[id(s)]=v
class XNan(Dec):
    def __eq__(s,o): return True
    __hash__=None
def deep(n,v):
    r=(v,)
    for _ in range(n): r=(r,)
    return r
class Liar:
    __class__=Q
    __slots__=()
T0=datetime.datetime(2026,1,1); NAN2=__import__("struct").unpack("<d",b"\1\0\0\0\0\0\xf8\x7f")[0]
class R:
    def __init__(s,v): s.v=v; s.me=s
cases=[("bad",(1,L(5)),(1,6)),("bad",(1,5),(1,L(6))),("bad",[LS("a")],["b"]),("bad",D(1),D(2)),("bad",S(1),S(2)),("bad",S(1,1),S(1,2)),("bad",{"a":L(1)},{"a":2}),("bad",LD(a=1),LD(a=2)),
("bad",N(1,L(1)),N(1,L(2))),("bad",LT((1,2)),LT((1,3))),("bad",{1,2},{1,3}),("bad",(1,2),(1,2,3)),("bad",I.X,I.Y),("bad",{L(5):1},{6:1}),("bad",(1,(b"ab",)),(1,(b"ac",))),("bad",P.X,P.Y),("bad",{"a":{"b":[1,L(2)]}},{"a":{"b":[1,3]}}),("bad",True,0),
("ok",(1,True),(1,1)),("ok",(1,L(5)),(1,5)),("ok",[1,2],(1,2)),("ok",{"a":1,"b":2},{"b":2,"a":1}),("ok",{3,1,2},{1,2,3}),("ok",D(1),D(1)),("ok",S(1),S(1)),("ok",I.X,1),("ok",N(1,2),(1,2)),("ok",None,None),("ok",bytearray(b"x"),b"x"),("ok",float("nan"),float("nan")),("ok",{(1,"a"):1},{(1,"a"):1}),("ok",2**70,2**70),("ok",("same"*3,),("".join(["same"]*3),)),
("bad",(None,),(0,)),("bad",5,5.5),("bad",(1,2.5),(1,2.25)),("bad",Dec("1.0"),Dec("1.1")),("bad",XComplex(1),XComplex(2)),("bad",XDec(5),XDec(6)),("bad",T0,T0+datetime.timedelta(0,1)),("bad",XTime(2026,1,1),XTime(2026,1,2)),("bad",datetime.timedelta(1),datetime.timedelta(2)),
("bad",put(XDict(a=1),pos=5),put(XDict(a=1),pos=6)),("bad",put(XList([1]),total=5),put(XList([1]),total=6)),("bad",put(XInt(1),cur="a"),put(XInt(1),cur="b")),("bad",Up(1,2,3),Up(1,2,4)),("bad",S2(1,2),S2(1,3)),("bad",Up(1,2,3),Up(1,3,3)),("bad",ring(1,2,3),ring(1,2,4)),("bad",{Q.X:L(1)},{Q.X:2}),
("ok",Dec("1.0"),Dec("1.00")),("ok",XDec("1.0"),Dec("1.00")),("ok",T0,datetime.datetime(2026,1,1)),("ok",ring(1,2,3),ring(1,2,3)),("ok",Tree(None,6),Tree(None,6)),("note",Open(),Open()),("ok",fractions.Fraction(1,3),fractions.Fraction(2,6)),("ok",{Q.X:1},{Q.X:1}),
("ok",types.SimpleNamespace(a=1),types.SimpleNamespace(a=1)),("ok",[(i,str(i)) for i in range(20000)],[(i,str(i)) for i in range(20000)]),("ok",{1,"a"},frozenset({"a",1})),
("note",0.0,-0.0),("note",float("nan"),NAN2),("note",(5,),(5.0,)),("note",Dec("nan"),Dec("nan")),("note",XDeque([1]),XDeque([2])),("note",XArray("Q",[1]),XArray("Q",[2])),("note",array.array("Q",[1,2]),array.array("I",[1,0,2,0])),("note",XErr(1),XErr(2)),("note",XC(1),XC(2)),("note",collections.deque([1]),collections.deque([1])),
("note",[Buy(5)],[Sell(5)]),("note",Open(),Closed()),("note",P.X,Q.X),("note",put(XInt(1),cur="a"),1),("note","5",5),("note",memoryview(b"a"),b"a"),("note",iter([1]),iter([2])),("note",Order(1).__eq__,Order(2).__eq__),("note",type,int),("note",Liar(),Liar()),("many",types.SimpleNamespace(**{f"f{i}":1.0*i for i in range(40)}),types.SimpleNamespace(**{f"f{i}":i for i in range(40)})),("note",{deep(5000,1):1},{deep(5000,1):1}),("note",{K(1)},{K(2)}),("note",set(range(300000)),set(range(300000))),("note",Outside(5),Outside(6)),("bad",deep(120,1),deep(120,2)),("note",XNan("nan"),XNan("nan")),("note",tuple([i] for i in range(210000)),tuple([i] for i in range(210000))),("note",[[i,L(i)] for i in range(70000)],[[i,L(i)] for i in range(70000)]),
("note",D(1),(1,"a")),("note",(1,object()),(1,object())),("ok",R(1),R(1)),("bad",R(1),R(2)),("note",{D(1).pos:lambda:1},{1:lambda:2})]
# a value in a table beside the state, which u64_values lists: asked for in the replay only
beside=[("ok",tuple([1,2]),tuple([1,2])),("ok",(1,{"a":[2]}),(1,{"a":[2]}))]; beside+=[("bad",x,y) for _,x,y in beside]+[("ok",(1,2),(1,2))]
cases+=beside
bad=0
for i,(w,x,y) in enumerate(cases):
    k=i-len(cases)+len(beside); ns["REPLAY"]=k>=2; B.u=None if k<0 else (lambda s:1/0) if k<2 else lambda s:[("side",5 if k==4 or s is x else 6)]
    r,wr=os.pipe(); pid=os.fork()
    if pid==0:
        signal.alarm(20); os.dup2(wr,2); os.environ["FV_FUZZ_ARTIFACT_DIR"]=sys.argv[2]
        try: ns["_check_equal"](b"",0,None,None,x,y,[] if k<2 else B.u(y))
        except BaseException as e: os.write(2,repr(e).encode()); os._exit(9)
        os._exit(0)
    os.close(wr); out=os.fdopen(r).read(); st=os.waitstatus_to_exitcode(os.waitpid(pid,0)[1])
    g="bad" if st==88 else "crash" if st else "many" if out.count("NOTE compared")==21 and "more than these 20 places" in out else "note" if "NOTE" in out else "ok"
    if g!=w: bad+=1; print(i,w,g,x if not isinstance(x,LT) else "LT",out[:300])
# The count for one input runs out at a later step, and the note is there before the look stops: WANT, elements, the step from which the
# last element differs (which `same` leaves out)
ns["REPLAY"]=False; B.u=None
def steps(want,make,at):
    r,wr=os.pipe(); pid=os.fork()
    if pid==0:
        signal.alarm(60); os.dup2(wr,2); os.environ["FV_FUZZ_ARTIFACT_DIR"]=sys.argv[2]
        for i in range(64): ns["_check_equal"](b"",i,None,None,make(0),make(int(i>=at)),[])
        os._exit(0)
    os.close(wr); out=os.fdopen(r).read(); st=os.waitstatus_to_exitcode(os.waitpid(pid,0)[1])
    g="bad" if st==88 else "crash" if st else "note" if "more than 200,000 values in one input" in out else "ok"
    if g!=want: print("steps",want,g,len(make(0)),at,out[:200])
    return g!=want
bad+=sum([steps("ok",lambda v:[1]*32000+[v],99),steps("bad",lambda v:[1]*32000+[v],63),steps("note",lambda v:[1]*100000+[v],99),steps("note",lambda v:[1]*65535+[v],50),steps("note",lambda v:[1]*3300000+[v],1),
  steps("note",lambda v:tuple([i] for i in range(5000))+([v],),50),steps("note",lambda v:{i:i*v for i in range(5000)},50)])
print("cases",len(cases)+7,"wrong",bad)
P
mkdir "$W/b"; o=$(python3 -I -B "$W/values.py" "$ROOT/fuzz/python/fv_diff.py" "$W/b" 2>&1); [ "$(tail -1 <<< "$o")" = "cases 107 wrong 0" ] || why+="(b) [$(tail -4 <<< "$o" | cut -c1-300 | tr '\n' ' ')]; "
[ "$(ls "$W/b" | grep -c '^binding-error-')" = 1 ] || why+="(b) Python: no input kept; "

# (c), (d): the implementations
python3 -I - "$ROOT/examples" "$W" <<'P' || err "the implementations could not be written"
import os, sys
E, W = sys.argv[1:]
def sub(s, *pairs):
    for a, b in pairs:
        assert s.count(a) == 1, a
        s = s.replace(a, b)
    return s
def put(d, n, s):
    os.makedirs(f"{W}/{d}"); open(f"{W}/{d}/{n}", "w").write(s)
h = open(E + "/risk-limit/cpp/impl/risk.hpp").read()
short = ("      s.pos -= std::min(q, s.pos);", "      { const uint64_t d = std::min(q, uint64_t(s.pos)); s.pos = uint64_t(s.pos) - (d > 0 ? d - 1 : 0); }")
put("cpp-plain", "risk.hpp", sub(h, short))
put("cpp-loose", "risk.hpp", sub(h, short, ("struct State {\n  uint64_t limit;\n  uint64_t pos;", """struct Amount {
  uint64_t v;
  Amount(uint64_t x = 0) : v(x) {}
  operator uint64_t() const { return v; }
};
inline bool operator==(const Amount& x, const Amount& y) { return x.v - y.v <= 1 || y.v - x.v <= 1; }
struct State {
  uint64_t limit;
  Amount pos;"""), ("      s.pos += f;", "      s.pos = s.pos.v + f;"), ("s.limit - s.pos - s.open", "s.limit - s.pos.v - s.open")))
l = open(f"{W}/cpp-loose/risk.hpp").read()
put("cpp-late", "risk.hpp", sub(l, (short[1], short[0].replace("s.pos -= std::min(q, s.pos)", "s.pos = s.pos.v - std::min(q, s.pos.v)")),
    ("  return s;\n", "  s.pos = s.pos.v + ((((s.limit * 31 + q) * 31 + s.pos.v) * 0x9E3779B97F4A7C15ull >> 51) - 7 < 64);\n  return s;\n")))
# In the search only: a state with other bytes, 70 more kept inputs and one that was not written to its end
put("cpp-lost", "risk.hpp", sub(h, ("#include <cstdint>", """#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>
inline const char kA[] = "a", kB[] = "b";
inline bool searching() {
  static const bool yes = [] {
    const char* d = std::getenv("FV_LOOK_KEEP");
    if (!d || std::getenv("FV_LOOK_MARK")) return false;
    for (int i = 0; i < 71; ++i) if (FILE* f = std::fopen((std::string(d) + "/9" + std::to_string(100 + i) + (i ? "" : ".0.tmp")).c_str(), "wb")) { std::fputc(i, f); std::fclose(f); }
    return true;
  }();
  return yes;
}"""), ("  uint64_t last;  // 1 = the last event was an accepted order\n", "  uint64_t last;\n  const char* by = kA;\n"),
    ("  switch (op % 4) {", "  s.by = searching() ? kB : kA;\n  switch (op % 4) {")))
put("cpp-pointer", "risk.hpp", sub(h, ("#include <cstdint>", "#include <cstdint>\ninline const char kA[] = \"a\", kB[] = \"b\";"),
    ("struct State {", "struct State {"), ("  uint64_t last;  // 1 = the last event was an accepted order\n", "  uint64_t last;\n  const char* by = kA;\n"),
    ("  switch (op % 4) {", "  s.by = kB;\n  switch (op % 4) {")))
p = open(E + "/risk-limit-py/impl/risk.py").read()
put("py-loose", "risk.py", sub(p, ("    return (limit, pos - min(q, pos), open_, 0)", "    return (limit, Amount(pos - max(min(q, pos) - 1, 0)), open_, 0)")) + """

class Amount(int):
    def __eq__(self, o):
        return abs(int(self) - int(o)) <= 1
    __hash__ = int.__hash__
""")
r = open(E + "/risk-limit-rust/impl/lib.rs").read()
put("rust-loose", "lib.rs", sub(r, ("s.pos -= q.min(s.pos);", "s.pos -= q.min(s.pos).saturating_sub(1);"),
    ("#[derive(Clone, Copy, Debug, PartialEq, Eq)]\npub struct State {", """impl PartialEq for State {
    fn eq(&self, o: &State) -> bool {
        self.limit == o.limit && self.pos.abs_diff(o.pos) <= 1 && self.open == o.open && self.last == o.last
    }
}
#[derive(Clone, Copy, Debug)]
pub struct State {""")))
P
mkdir "$W/red" && bash "$ROOT/tests/harness_fv_controls/lib_copy.sh" "$W/red" --exclude=./tests && python3 -I - "$W/red/fuzz" <<'P' || err "the red copy could not be made"
import sys
for f, a in (("diff_oracle_template.cpp", "    check_equal(data, size, i, s, op, want, got);\n"), ("python/fv_diff.py", "        _check_equal(data, i, s, op, want, got, values)\n"),
             ("rust/fv_diff.rs", "    if REPLAY.load(std::sync::atomic::Ordering::Relaxed) != 0 { return replay::<B>(data); }\n")):
    p = f"{sys.argv[1]}/{f}"; s = open(p).read()
    if s.count(a) != 1: sys.exit(f"{f}: {s.count(a)}")
    open(p, "w").write(s.replace(a, ""))
P
mkdir "$W/new" && bash "$ROOT/tests/harness_fv_controls/lib_copy.sh" "$W/new" --exclude=./tests || err "the copy for (e) could not be made"
campaign() { # campaign NAME HARNESS LANG IMPL EXIT DETAIL [CORPUS ARG...]: the detail must contain DETAIL
  local ex="$2/examples/risk-limit" la=() rc d; case $3 in cpp) ex+=/cpp ;; python) ex+=-py; la=(--lang python) ;; rust) ex+=-rust; la=(--lang rust) ;; esac
  local co=${7:-$ex/fuzz/corpus}; cp -r "$co" "$W/corpus-$1"
  "$2/fuzz/run_fuzz.sh" "${la[@]}" --lean-project "$2/examples/risk-limit/lean" --lock "$2/locks/risk-limit.sha256" --cmake-dir "$ex/fuzz" --target diff_risk \
    --impl-dir "$W/$4" --corpus "$W/corpus-$1" --no-merge --runs 20000 "${@:8}" --out "$W/run-$1" > "$W/$1.out" 2>&1; rc=$?
  d=$(jq -r .detail "$W/run-$1/fuzz.json" 2> /dev/null)
  [ $rc = "$5" ] && [[ "$d" == *"$6"* ]] || why+="$1: exit $rc [$(cut -c1-200 <<< "$d")], want $5 [$6]; "; }
langs=cpp
PY="${FV_PY:-$FV_ROOT/py/venv/bin/python}"
[ -x "$PY" ] && "$PY" -I -c 'import atheris' 2> /dev/null && langs+=" python" || left+=" python"
[ -x "${FV_RUST_HOME:-$FV_ROOT/rust}/cargo/bin/cargo-fuzz" ] && langs+=" rust" || left+=" rust"
for l in $left; do [[ " ${FV_REQUIRE_LANGS:-} " != *" $l "* ]] || why+="required language $l (FV_REQUIRE_LANGS), but no toolchain; "; done
if [[ " $langs " == *" rust "* ]]; then
  cat > "$W/toy.rs" <<'R'
#[macro_use] #[allow(dead_code)] mod fv_diff { include!(env!("FV_DIFF_RS")); }
#[no_mangle] extern "C" fn __lsan_disable() {}
#[no_mangle] extern "C" fn __lsan_enable() {}
#[derive(Clone)] struct S(String, Vec<u8>);
struct T;
fn arg(n: usize) -> String { std::env::args().nth(n).unwrap() }
impl fv_diff::Binding for T {
    type State = S; type Op = u64;
    fn initial_state(_: &mut fv_diff::Input) -> S { S(String::new(), vec![]) }
    fn make_op(_: &mut fv_diff::Input, _: &S) -> u64 { 0 }
    fn oracle_step(_: &S, _: &u64) -> S { S(arg(1), vec![1]) }
    fn impl_step(_: &S, _: &u64) -> S { S(arg(2), vec![1]) }
    fn same(_: &S, _: &S) -> bool { true }
    fn show_state(s: &S) -> String { 
        static N: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        match s.0.as_str() {
            "panic" => panic!("no text"),
            "count" => format!("{}", N.fetch_add(1, std::sync::atomic::Ordering::Relaxed)),
            "large" => "1 ".repeat(1 << 21),
            "part" => "1 ".repeat(50_000),   // the limit runs out at a later step
            "slow" => { let t = std::time::Instant::now(); while t.elapsed().as_millis() < 100 {} s.0.clone() }
            _ => s.0.clone() }
    }
    fn show_op(_: &u64) -> String { String::new() }
    fn warm_up() {}
}
struct P;   // plain numbers, the same bytes
impl fv_diff::Binding for P {
    type State = u64; type Op = u64;
    fn initial_state(_: &mut fv_diff::Input) -> u64 { 0 }
    fn make_op(_: &mut fv_diff::Input, _: &u64) -> u64 { 0 }
    fn oracle_step(_: &u64, _: &u64) -> u64 { 5 }
    fn impl_step(_: &u64, _: &u64) -> u64 { 5 }
    fn same(_: &u64, _: &u64) -> bool { true }
    fn show_state(_: &u64) -> String { panic!("not asked for") }
    fn show_op(_: &u64) -> String { String::new() }
    fn warm_up() {}
}
struct Again;   // an implementation that keeps something between two calls: right for the 64 steps of one input, wrong when they come a second time
impl fv_diff::Binding for Again {
    type State = u64; type Op = u64;
    fn initial_state(_: &mut fv_diff::Input) -> u64 { 0 }
    fn make_op(_: &mut fv_diff::Input, _: &u64) -> u64 { 0 }
    fn oracle_step(_: &u64, _: &u64) -> u64 { 5 }
    fn impl_step(_: &u64, _: &u64) -> u64 {
        static N: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        5 + N.fetch_add(1, std::sync::atomic::Ordering::Relaxed) / 64
    }
    fn same(a: &u64, b: &u64) -> bool { a == b }
    fn show_state(s: &u64) -> String { format!("{s}") }
    fn show_op(_: &u64) -> String { String::new() }
    fn warm_up() {}
}
fn main() {
    fv_diff::set_mode();
    if arg(1) == "again" { return fv_diff::run::<Again>(&[255; 16]); }
    if arg(1) == "bytes" { return fv_diff::run::<P>(&[1, 2, 3]); }
    std::panic::set_hook(Box::new(|_| std::process::abort()));   // as libfuzzer-sys does
    fv_diff::run::<T>(&[255; 16]);
}
R
  RH="${FV_RUST_HOME:-$FV_ROOT/rust}"; mkdir "$W/r"
  export FV_LOOK_MARK="$W/mark"
  if ! env FV_DIFF_RS="$ROOT/fuzz/rust/fv_diff.rs" CARGO_HOME="$RH/cargo" RUSTUP_HOME="$RH/rustup" "$RH/cargo/bin/rustc" --edition 2021 -o "$W/r/toy" "$W/toy.rs" > "$W/r/build" 2>&1; then
    why+="(b) Rust: not built [$(grep -m2 '^error' "$W/r/build" | tr '\n' ' ' | cut -c1-300)]; "
  else n=0; while IFS='|' read -r want x y how; do [ -z "$how" ] || continue; n=$((n + 1))   # the pairs of texts of (a)
      FV_FUZZ_ARTIFACT_DIR="$W/r" "$W/r/toy" "$x" "$y" > "$W/r/p$n" 2>&1; got=$(seen "$W/r/p$n" $?); [ "$got" = "${want#ok-}" ] || why+="(b) Rust texts [$x] [$y]: $got, want $want; "; done < "$W/pairs"
    [ $n = 32 ] || why+="(b) Rust: $n of 32 pairs of texts ran; "
    mkdir "$W/r/kept"; for a in "panic x|the oracle's state; " "x panic|the state that impl_step returned, after it printed the oracle's"; do
      FV_FUZZ_ARTIFACT_DIR="$W/r/kept" "$W/r/toy" ${a%%|*} > "$W/r/panic" 2>&1; [ $? = 88 ] && grep -q "^diff-oracle: SETUP ERROR: show_state panics while it prints ${a#*|}" "$W/r/panic" || why+="(b) Rust: a panic in show_state is not named; "; done
    [ "$(ls "$W/r/kept" | grep -c '^binding-error-')" = 1 ] || why+="(b) Rust: show_state panics: no input kept; "
    for a in "count count|says different things about one state" "large large|a large state" "part part|a large state" "slow slow|a large state"; do s0=$(date +%s%N)
      timeout 60 "$W/r/toy" ${a%%|*} > "$W/r/note" 2>&1; r=$?; ms=$(( ($(date +%s%N) - s0) / 1000000 )); [ $r = 0 ] && [ $ms -lt 8000 ] && grep -q "NOTE compared by .same. alone: .*${a#*|}" "$W/r/note" || why+="(b) Rust [${a%%|*}]: exit $r, $ms ms, no note; "; done
    mkdir "$W/r/k"; for i in 1 2; do env -u FV_LOOK_MARK FV_LOOK_KEEP="$W/r/k" "$W/r/toy" a b; echo "$? $(ls "$W/r/k" | wc -l) $(wc -c < "$(ls -d "$W"/r/k/* | head -1)")"; done > "$W/r/search" 2>&1   # the search: kept, no text
    [ "$(tr '\n' ' ' < "$W/r/search")" = "0 1 16 0 1 16 " ] || why+="(b) Rust, the search: [$(tr '\n' ' ' < "$W/r/search" | cut -c1-200)]; "
    "$W/r/toy" again > "$W/r/again" 2>&1 || why+="(b) Rust: an input goes through the steps twice in the replay [$(head -c 200 "$W/r/again")]; "
    sed 's/!= 0 { return replay::<B>(data); }/!= 0 { steps::<B, false>(data); return replay::<B>(data); }/' "$ROOT/fuzz/rust/fv_diff.rs" > "$W/r/twice.rs"
    env FV_DIFF_RS="$W/r/twice.rs" CARGO_HOME="$RH/cargo" RUSTUP_HOME="$RH/rustup" "$RH/cargo/bin/rustc" --edition 2021 -o "$W/r/twice" "$W/toy.rs" > "$W/r/build2" 2>&1 || why+="(b) Rust: the red that runs an input twice was not built; "
    FV_FUZZ_ARTIFACT_DIR="$W/r" "$W/r/twice" again > "$W/r/again2" 2>&1; r=$?; [ $r != 0 ] && grep -q '^diff-oracle: MISMATCH at step 0' "$W/r/again2" || why+="(b) Rust: the red that runs an input twice is not seen: exit $r; "
    "$W/r/toy" bytes > "$W/r/bytes" 2>&1 && [ ! -s "$W/r/bytes" ] || why+="(b) Rust: the same bytes, and a word about them; "; fi
  rs="; Rust: 32 pairs of texts, a panic at either state (the input kept), a counter, a large and a slow show_state, and one whose limit runs out at a later step, the same bytes, an implementation that counts its calls (each input runs once; red: twice, a mismatch); in the search no text, and the input kept"
fi
unset FV_LOOK_MARK
campaign plain "$ROOT" cpp cpp-plain 1 mismatch
# A drift of one in about one state of 128 (not the state of zeros), without a branch that the fuzzer could see: the replay before the campaign passes, and
# each process keeps the first input that has it. Within 6,666 runs 20 of 20 seeds had one; with one state of 8,192 only 2 of 20
campaign late "$ROOT" cpp cpp-late 3 '`same` must be bit-exact'
[ -s "$W/run-late/look-corpus.log" ] && grep -q 'SETUP ERROR: `same` must be bit-exact' "$W/run-late/look-kept.log" && [ "$(ls "$W/run-late/look-kept" | wc -l)" = 1 ] || why+="(c) late: not found in the replay after the campaign; "
for l in $langs; do i=$l; [ $l != python ] || i=py
  campaign $i-loose "$ROOT" $l $i-loose 3 '`same` must be bit-exact'
  campaign red-$i "$W/red" $l $i-loose 0 'no mismatch'; done
campaign pointer "$ROOT" cpp cpp-pointer 0 'no mismatch'
# What is lost between the search and the replay stands behind the PASS; and a replay whose time ran out says "0 of the N inputs"
campaign lost "$ROOT" cpp cpp-lost 0 'no mismatch'
s=$(jq -r '.same_alone | map(select(startswith("`same` alone: "))) | [(map(select(test("the input look-kept/[0-9]+, whose two states had other bytes in the search and not in the replay$"))) | length), (map(select(test("alone: 7 of 71 inputs .*the other 64 were replayed"))) | length), (map(select(test("alone: 1 input.s. .*not written to the end"))) | length)] | join(" ")' "$W/run-lost/fuzz.json" 2>&1)
[[ "$s" =~ ^3[0-9]\ 1\ 1$ ]] && grep -q "THIS PASS RESTS ON THE BINDING'S .same. ALONE for .*and not in the replay" "$W/lost.out" || why+="(c) lost: [$s]; "
sed -i 's/FV_LOOK_SECONDS=600/FV_LOOK_SECONDS=0/' "$W/new/fuzz/run_fuzz.sh"; mkdir -p "$W/sub/corpus/below"; for i in 1 2 3 4; do printf '%0*d' $((i * 20)) $i > "$W/sub/corpus/below/$i"; done; campaign ends "$W/new" cpp cpp-pointer 0 'no mismatch' "$W/sub/corpus"; sed -i 's/FV_LOOK_SECONDS=0/FV_LOOK_SECONDS=600/' "$W/new/fuzz/run_fuzz.sh"
grep -q '^diff-oracle: LOOK ENDS after' "$W/run-ends/look-new.log" && ! grep -q 'LOOK ENDS' "$W/run-pointer/look-new.log" || why+="(c) ends: the time did not run out; "
n=$(find "$W/corpus-ends" "$W/run-ends/new_corpus" "$W/run-ends/classify/retain-replay-set" -type f -size +0c -exec sha256sum {} + | cut -c1-64 | LC_ALL=C sort -u | wc -l)   # each content once, those below a directory too
s=$(jq -r '.same_alone[] | select(contains("the time for the looks ran out"))' "$W/run-ends/fuzz.json"); [ "$s" = "\`same\` alone: $n of the $n inputs of the replay (the time for the looks ran out)" ] || why+="(c) ends: [$s], want $n; "
# A reused --out without the retention: the inputs that an earlier run retained are not replayed
mkdir -p "$W/run-stale/classify/retain-replay-set"; echo x > "$W/run-stale/classify/retain-replay-set/old"; export FV_NO_CLASSIFY=1; campaign stale "$ROOT" cpp cpp-pointer 0 'no mismatch'; unset FV_NO_CLASSIFY
[ ! -e "$W/run-stale/look-retained.log" ] && [ -s "$W/run-pointer/look-retained.log" ] || why+="(c) stale: an earlier run's retained inputs were replayed, or this run's were not; "
# A remote worker keeps an input too, and it comes back
campaign far "$ROOT" cpp cpp-late 3 '`same` must be bit-exact' "" --jobs 1 --remote local:2
f=$(ls "$W/run-far/local-out/out/look-kept" 2> /dev/null | LC_ALL=C sort); nf=$(grep -c . <<< "$f")
if [ "$nf" = 0 ]; then why+="(c) far: the two remote workers kept no input, so the case says nothing about its way back; "
else [ -z "$(comm -23 <(echo "$f") <(ls "$W/run-far/look-kept" | LC_ALL=C sort))" ] || why+="(c) far: of the $nf inputs that the two remote workers kept, some did not come back [$f]; "
  grep -q 'SETUP ERROR: `same` must be bit-exact' "$W/run-far/look-kept.log" || why+="(c) far: $nf inputs of the two remote workers, and their replay does not say ERROR; "; fi
# (e): the older driver is the present one without the look and without its mark, under a pin of its own in the copy
. "$ROOT/tests/harness_fv_controls/lib_unpinned.sh"; unpinned_specs "$W/unpinned" risk-limit="$ROOT/examples/risk-limit/lean" || err "the unpinned spec could not be made"
V="$W/vendored"; cp -r "$ROOT/examples/risk-limit/cpp/fuzz" "$V"; sed -i '/kLooksItself/d' "$W/red/fuzz/diff_oracle_template.cpp"
for f in LeanOracle.cmake diff_oracle_template.cpp fv_classify.hpp; do c='//'; [ $f != LeanOracle.cmake ] || c='#'
  { echo "$c Vendored from fv-harness v0.0.1 ($f)"; echo "$c"; cat "$W/red/fuzz/$f"; } > "$V/$f"
  echo "v0.0.1 $f $(sha256sum < "$W/red/fuzz/$f" | cut -d' ' -f1)" >> "$W/new/fuzz/VENDORED.sha256"; done
sed -i 's|^include("${FV_HARNESS_DIR}/fuzz/LeanOracle.cmake")$|include("${CMAKE_CURRENT_SOURCE_DIR}/LeanOracle.cmake")|' "$V/CMakeLists.txt"   # as a project does that vendors it
cp -r "$V/corpus" "$W/corpus-old"
env "${UP_ENV[@]}" "$W/new/fuzz/run_fuzz.sh" --lean-project "$(up_lean risk-limit)" --lock "$(up_lock risk-limit)" --cmake-dir "$V" --target diff_risk --impl-dir "$W/cpp-loose" \
  --corpus "$W/corpus-old" --no-merge --runs 20000 --out "$W/run-old" > "$W/old.out" 2>&1; rc=$?
s=$(jq -c '[.verdict, .same_alone]' "$W/run-old/fuzz.json"); [ $rc = 0 ] && [ "$s" = '["PASS",["`same` alone: every value (the vendored driver of commit v0.0.1 does not look at the values itself)"]]' ] \
  && [[ "$(cat "$W/old.out")" == *"THIS PASS RESTS ON THE BINDING'S \`same\` ALONE for every value"* ]] || why+="(e) exit $rc $s $(jq -r .detail "$W/run-old/fuzz.json" | cut -c1-200); "
# (f): Rust and EVM. An older fv_diff.rs that build.rs takes by its path, under a pin, and in a place of its own
own() { # own NAME HARNESS LANG FUZZ_DIR IMPL_DIR WANT [EXIT]: PASS, and what the run says of "every value" is WANT; or EXIT
  local rc s; cp -r "$4/corpus" "$W/corpus-$1"
  env "${UP_ENV[@]}" FV_NO_CLASSIFY=1 "$2/fuzz/run_fuzz.sh" --lang "$3" --lean-project "$(up_lean risk-limit)" --lock "$(up_lock risk-limit)" --cmake-dir "$4" --target diff_risk \
    --impl-dir "$5" --corpus "$W/corpus-$1" --no-merge --runs 20000 --out "$W/run-$1" > "$W/$1.out" 2>&1; rc=$?
  [ -z "${7:-}" ] || { [ $rc = "$7" ] || why+="(f) $1: exit $rc, want $7; "; return; }
  s=$(jq -r '[.same_alone[] | select(contains("every value"))] | join("|")' "$W/run-$1/fuzz.json" 2>&1)
  [ $rc = 0 ] && [ "$s" = "${6:+\`same\` alone: every value ($6 does not look at the values itself)}" ] && { [ -z "$6" ] || grep -qF "ALONE for every value ($6 does not" "$W/$1.out"; } \
    || why+="(f) $1: exit $rc [$s] $(jq -r .detail "$W/run-$1/fuzz.json" 2> /dev/null | cut -c1-200), want [$6]; "; }
if [[ " $langs " == *" rust "* ]]; then R="$ROOT/examples/risk-limit-rust"; cp -r "$R/fuzz" "$W/v-path"; cp -r "$R/fuzz" "$W/v-other"; mkdir "$W/v-other/driver"
  python3 -I - "$W" <<'P' || err "the older Rust driver could not be made"
import hashlib, sys
w = sys.argv[1]; s = open(w + "/red/fuzz/rust/fv_diff.rs").read()
a = '    #[cfg(not(fv_classify))]\n    std::hint::black_box("diff-oracle: this driver compares the values behind an equal of the binding");\n'
assert s.count(a) == 1; s = s.replace(a, "")
open(w + "/v-path/fv_diff.rs", "w").write("// Vendored from fv-harness v0.0.1 (fv_diff.rs)\n//\n" + s); open(w + "/v-other/driver/old.rs", "w").write(s)
open(w + "/new/fuzz/VENDORED.sha256", "a").write(f"v0.0.1 fv_diff.rs {hashlib.sha256(s.encode()).hexdigest()}\n")
for d, p in (("v-path", "fv_diff.rs"), ("v-other", "driver/old.rs")):
    f = f"{w}/{d}/build.rs"; t = open(f).read(); b = 'env::var("FV_DIFF_RS").map(PathBuf::from).unwrap_or_else(|_| here.join("fv_diff.rs"))'
    assert t.count(b) == 1; open(f, "w").write(t.replace(b, f'here.join("{p}")'))
P
  own rust-path "$W/new" rust "$W/v-path" "$W/rust-loose" "the vendored fv_diff.rs of commit v0.0.1"
  own rust-other "$W/new" rust "$W/v-other" "$W/rust-loose" - 3   # refused before the build, and without a stray message
  [[ "$(jq -r .detail "$W/run-rust-other/fuzz.json")" == "fuzz-only code check: "*"driver/old.rs:"* ]] && ! grep -q 'command not found' "$W/rust-other.out" || why+="(f) rust-other: another refusal; "
  own rust-shipped "$ROOT" rust "$R/fuzz" "$R/impl" ""
  sed -i 's/cpp|go|rust|evm) \[ ! -f "${BIN:-}" \]/cpp|go) [ ! -f "${BIN:-}" ]/' "$W/new/fuzz/run_fuzz.sh"; ! cmp -s "$ROOT/fuzz/run_fuzz.sh" "$W/new/fuzz/run_fuzz.sh" || err "(f) the red was not made"
  own red-path "$W/new" rust "$W/v-path" "$W/rust-loose" ""
  if [ -x "${FV_SOLC:-$FV_ROOT/evm/solc-$FV_SOLC_VERSION}" ]; then own evm-shipped "$ROOT" evm "$ROOT/examples/risk-limit-evm/fuzz" "$ROOT/examples/risk-limit-evm/contract" ""; ev=" and the EVM"
  else left+=" evm"; [[ " ${FV_REQUIRE_LANGS:-} " != *" evm "* ]] || why+="required language evm (FV_REQUIRE_LANGS), but no solc; "; fi
  fs="; (f) Rust: an older driver that build.rs takes by its path: PASS over the drift that says so, and nothing without the runner's question; under another name: ERROR; the Rust${ev:-} example: no such word"; fi
s=$(jq -c .same_alone "$W/run-pointer/fuzz.json"); [[ "$s" == '["`same` alone: a part of risk::State (bytes that are no padding differ'*'"]' ]] || why+="(d) same_alone: $s; "
[[ "$(grep -rc "THIS PASS RESTS ON THE BINDING'S \`same\` ALONE for a part of risk::State" "$W/pointer.out")" != 0 ]] || why+="(d) no line behind the PASS; "
m=$(cd "$ROOT/scripts" && python3 -B -c 'import formal_task as f, sys; print(f.same_alone_md([sys.argv[1]]), f.same_alone_md([]), f.same_alone_md(None))' '`same` alone: by (x)' 2>&1)
[ "$m" = "['- comparison: the harness could not check these values itself; they rest on the binding\\'s \`same\` alone: by (x)'] [] []" ] \
  || [ "$m" = "[\"- comparison: the harness could not check these values itself; they rest on the binding's \`same\` alone: by (x)\"] [] []" ] || why+="(d) closure: $m; "
find "$W/red" "$W/new" -mindepth 1 -delete
[ -z "$why" ] || { echo "c188_exact_values WRONG $why"; exit 1; }
echo "c188_exact_values OK (a) C++: 8 states that differ behind an equal: ERROR; 4 equal ones: nothing said; 10 compared by their text: a note; 2 whose text hides the difference: they rest on \`same\` alone; 41 pairs of texts, one that writes elsewhere, throws (the input kept), dies (the driver's byte is set), counts, or is slow; the limits count from the start of each input, with its red; in the search no text, and the first input with other bytes kept; (b) Python's own functions: 100 pairs, and 7 inputs of 64 steps (a limit that runs out at a later step is said)$rs; (c) a loose == over a drift: ERROR in $langs, and PASS where the driver does not look again; two remote workers kept $nf inputs, which came back: ERROR; (d) a pointer: PASS that names it; (e) an older vendored driver: PASS that says so$fs${left:+; toolchain absent, not run:$left}"
