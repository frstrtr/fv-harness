#!/usr/bin/env bash
# c188_exact_values.sh OUTDIR — control c188: where the binding's `same` says "equal", the driver compares the values itself.
# `same` compares with the `==` of the types it is given. If such a type is the implementation's and has a loose `==` (an
# amount with a tolerance), `same` calls two different states equal, and up to v0.4.7 the campaign passed.
#   (a) C++: small bindings whose `same` always says "equal", built with the driver alone. 19 states with a difference
#       (a class with private fields, in a vector, a map, a union's neighbour, a bit-field, a base class, ...): ERROR, exit
#       88. 11 equal states whose bytes differ (padding, capacity, two addresses of one text, a hash map's order, 100,000
#       elements): no word. 7 that nobody can judge: a NOTE (two pointers, a union, a class with a pointer behind an
#       interface, a difference 1000 levels deep, a compiler that lists no fields, fields that it leaves out without a word);
#   (b) Python: the same with the driver's own functions, on 38 pairs of values; Rust: three states of a small binding: a
#       difference in the text: ERROR; a text that rounds the difference away: a NOTE; the same bytes: no word;
#   (c) campaigns on examples/risk-limit with a drift of one unit and a type that takes two amounts one apart as equal, in
#       C++, Python and Rust: ERROR, and the reason quotes `same`. The same drift with plain numbers: FAIL (C++);
#   (d) C++: a state with a pointer that differs: PASS, fuzz.json "same_alone" and the lines behind the PASS and in the closure;
#   (e) C++: a project that vendors an older driver, which does not look: PASS as before, and the run says that every value
#       rests on `same` alone, with the driver's commit.
# Reds: the campaigns of (c) with a copy of the harness whose drivers do not look again (as v0.4.7): PASS, each of them.
# A language whose toolchain is absent is left out and named. Prints one line "c188_exact_values OK|WRONG|ERROR ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:?usage: c188_exact_values.sh OUTDIR}"
err() { echo "c188_exact_values ERROR $*"; exit 1; }
. "$ROOT/scripts/lib.sh"
mkdir -p "$OUT" && W=$(mktemp -d "$OUT/c188.XXXX") && W=$(cd "$W" && pwd) || err "cannot make a directory under $OUT"
why="" left=""
cat > "$W/types.hpp" <<'H'
// One state type for each CASE; the oracle's side returns one(), the implementation's two(). `same` says "equal".
#include <array>
#include <deque>
#include <map>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#if __cplusplus >= 202002L
#include <span>
#endif
namespace binding {
struct Amount { uint64_t v; Amount(uint64_t x = 0) : v(x) {} operator uint64_t() const { return v; } };  // its == may be anything
class Hidden { uint64_t v; public: explicit Hidden(uint64_t x) : v(x) {} };
struct Base { uint64_t b; };
enum class E : uint8_t { a, b };
class Buf {  // a list of its own, with a capacity: honest, two equal ones may differ in cap
  int* p; size_t n, cap;
 public:
  Buf(int x, size_t c) : p(new int[c]), n(1), cap(c) { p[0] = x; }
  Buf(const Buf& o) : p(new int[o.cap]), n(o.n), cap(o.cap) { p[0] = o.p[0]; }
  Buf& operator=(const Buf& o) { p[0] = o.p[0]; return *this; }
  ~Buf() { delete[] p; }
};
static uint64_t cell1 = 7, cell2 = 7;
static char text1[] = "same", text2[] = "same";
#define TWO(T, X, Y) using State = T; static State one() { return X; } static State two() { return Y; }
#define A(...) __VA_ARGS__
// 1-19: different values, must be an ERROR
#if CASE == 1
TWO(Amount, Amount(5), Amount(6))
#elif CASE == 2
struct S { uint64_t a; Amount pos; }; TWO(S, A(S{1, 5}), A(S{1, 6}))
#elif CASE == 3
struct S { bool ok; Hidden h; }; TWO(S, A(S{true, Hidden(5)}), A(S{true, Hidden(6)}))
#elif CASE == 4
TWO(std::vector<Amount>, A({1, 2, 3}), A({1, 2, 4}))
#elif CASE == 5
struct S { std::optional<Amount> o; }; TWO(S, A(S{Amount(1)}), A(S{Amount(2)}))
#elif CASE == 6
using M = std::map<int, Amount>; TWO(M, A({{1, 5}, {2, 6}}), A({{1, 5}, {2, 7}}))
#elif CASE == 7
using M = std::unordered_map<int, Amount>; TWO(M, A({{1, 5}, {2, 6}}), A({{2, 7}, {1, 5}}))
#elif CASE == 8
TWO(E, E::a, E::b)
#elif CASE == 9
struct S { unsigned x : 3; unsigned y : 5; }; TWO(S, A(S{1, 9}), A(S{1, 8}))
#elif CASE == 10
struct S : Base { bool z; }; TWO(S, A(S{{1}, true}), A(S{{2}, true}))
#elif CASE == 11
struct S { Amount a[2]; double d; }; TWO(S, A(S{{1, 2}, 1.5}), A(S{{1, 3}, 1.5}))
#elif CASE == 12
struct S { double d; bool b; }; TWO(S, A(S{0.0, true}), A(S{-0.0, true}))
#elif CASE == 13
using P = std::tuple<std::string, std::pair<int, Amount>>; TWO(P, A({"x", {1, 5}}), A({"x", {1, 6}}))
#elif CASE == 14
TWO(std::vector<int>, A({1, 2, 3}), A({1, 2}))
#elif CASE == 15
struct S { const char* p; Amount a; }; TWO(S, A(S{text1, 5}), A(S{text2, 6}))
#elif CASE == 16
struct S { unsigned __int128 w; std::string s; }; TWO(S, A(S{(unsigned __int128)1 << 100, ""}), A(S{(unsigned __int128)1 << 99, ""}))
#elif CASE == 17
using M = std::unordered_set<int>; TWO(M, A({1, 2}), A({1, 3}))
#elif CASE == 18
struct S { struct { int q; std::deque<Amount> d; } in; }; TWO(S, A(S{{1, {1, 2}}}), A(S{{1, {1, 3}}}))
#elif CASE == 19
struct S { Amount v; std::vector<S> kids; }; TWO(S, A(S{1, {S{2, {}}, S{3, {S{4, {}}}}}}), A(S{1, {S{2, {}}, S{3, {S{5, {}}}}}}))
// 20-39: equal values in different clothes, must pass without a NOTE
#elif CASE == 20
struct S { uint64_t a; bool b; };
#elif CASE == 21
static std::vector<int> grown() { std::vector<int> v; v.reserve(100); v.push_back(1); return v; } TWO(std::vector<int>, A({1}), grown())
#elif CASE == 22
struct S { std::string s; bool b; }; TWO(S, A(S{std::string(40, 'x'), true}), A(S{std::string(40, 'x'), true}))
#elif CASE == 23
struct S { std::string_view v; bool b; }; TWO(S, A(S{text1, true}), A(S{text2, true}))
#elif CASE == 24
static std::unordered_map<int, int> other() { std::unordered_map<int, int> m; m.reserve(500); for (int i = 9; i >= 0; --i) m[i] = i; return m; }
static std::unordered_map<int, int> first() { std::unordered_map<int, int> m; for (int i = 0; i < 10; ++i) m[i] = i; return m; } using M = std::unordered_map<int, int>; TWO(M, first(), other())
#elif CASE == 25
struct S { std::vector<bool> v; std::optional<int> o; std::array<uint8_t, 4> a; }; TWO(S, A(S{{true, false}, {}, {1, 2}}), A(S{{true, false}, {}, {1, 2}}))
#elif CASE == 26
struct S { unsigned x : 3; bool b; long double d; E e; }; TWO(S, A(S{1, true, 1.5L, E::b}), A(S{1, true, 1.5L, E::b}))
#elif CASE == 27 && __cplusplus >= 202002L
struct S { std::span<const uint64_t> v; bool b; }; TWO(S, A(S{{&cell1, 1}, true}), A(S{{&cell2, 1}, true}))
#elif CASE == 27
TWO(int, 1, 1)
#elif CASE == 28
struct S { const uint64_t* p; bool b; }; TWO(S, A(S{&cell1, true}), A(S{&cell1, true}))
#elif CASE == 29
struct S { Amount v; std::vector<S> kids; }; static S wide() { S s{1, {}}; for (int i = 0; i < 100000; ++i) s.kids.push_back(S{7, {}}); return s; } TWO(S, wide(), wide())
#elif CASE == 30
struct V { virtual ~V() = default; uint64_t a = 1; bool b = true; }; struct S : V { std::vector<int> v{1}; }; TWO(S, S(), S())
// 40-49: cannot be judged, must pass with a NOTE
#elif CASE == 40
struct S { const uint64_t* p; bool b; }; TWO(S, A(S{&cell1, true}), A(S{&cell2, true}))
#elif CASE == 41
struct S { int tag; union { uint32_t small; uint64_t big; } u; }; static S mk(uint64_t hi) { S s; s.tag = 0; s.u.big = hi << 32; s.u.small = 5; return s; } TWO(S, mk(1), mk(2))
#elif CASE == 42
struct S { int a; Buf b; }; TWO(S, A(S{1, Buf(5, 4)}), A(S{1, Buf(5, 8)}))
#elif CASE == 43
struct S { std::shared_ptr<int> p; }; TWO(S, A(S{std::make_shared<int>(1)}), A(S{std::make_shared<int>(1)}))
#elif CASE == 44
struct S { Amount v; std::vector<S> kids; }; static S deep(uint64_t last) { S s{last, {}}; for (int i = 0; i < 1000; ++i) { S t{7, {}}; t.kids.push_back(std::move(s)); s = std::move(t); } return s; } TWO(S, deep(1), deep(2))
#elif CASE == 45 || CASE == 46   // built with a driver whose compiler lists no field (45), and one that lists none and says nothing (46)
struct S { Amount pos; bool b; std::string s; }; TWO(S, A(S{5, true, ""}), A(S{6, true, ""}))
#endif
#if CASE == 20
static S pad(int fill) { S s; std::memset(static_cast<void*>(&s), fill, sizeof s); s.a = 5; s.b = true; return s; }
using State = S; static State one() { return pad(0); } static State two() { return pad(255); }
#endif
struct Op {};
inline State initial_state(FuzzedDataProvider&) { return one(); }
inline Op make_op(FuzzedDataProvider&, const State&) { return {}; }
inline State oracle_step(const State&, const Op&) { return one(); }
inline State impl_step(const State&, const Op&) { return two(); }
inline bool same(const State&, const State&) { return true; }
inline void print_state(FILE* f, const char* tag, const State&) { std::fprintf(f, "  %s\n", tag); }
inline void print_op(FILE*, const Op&) {}
inline void warm_up() {}
}  // namespace binding
extern "C" int fv_oracle_init(void) { return 0; }
H
export FV_FUZZ_ARTIFACT_DIR="$W/a"; mkdir "$W/a"
one() { # one CASE STD WANT [DRIVER]
  clang++ -std=c++$2 -O1 -g -fsanitize=fuzzer,address,undefined -fno-sanitize-recover=all "-DCASE=$1" -DDIFF_ORACLE_BINDING='"types.hpp"' -I"$W" -I"$ROOT/fuzz" \
    "${4:-$ROOT/fuzz/diff_oracle_template.cpp}" -o "$W/a/t$1" > "$W/a/b$1" 2>&1 || { echo "(a) $1: not built [$(grep -m1 error: "$W/a/b$1" | cut -c1-200)]; "; return; }
  "$W/a/t$1" -runs=3 > "$W/a/o$1" 2>&1; local rc=$? got=ok
  if [ $rc = 88 ] && [[ "$(grep -c '^diff-oracle: SETUP ERROR: `same` must be bit-exact' "$W/a/o$1")" = 1 ]]; then got=different
  elif [ $rc != 0 ]; then got="exit $rc"; elif [[ "$(grep -c '^diff-oracle: NOTE compared by `same` alone' "$W/a/o$1")" != 0 ]]; then got=note; fi
  [ "$got" = "$3" ] || echo "(a) $1: $got, want $3; "; rm -f "$W/a/t$1"; }
python3 -I - "$ROOT/fuzz/diff_oracle_template.cpp" "$W" <<'P' || err "the two drivers without a list of fields could not be written"
import sys
s = open(sys.argv[1]).read()
for n, a, b in ((45, "__clang_major__ >= 15", "__clang_major__ >= 1500"), (46, "  __builtin_dump_struct(std::addressof(t), Reader{p, p + sizeof(T), l, bits});", "  (void)Reader{p, p + sizeof(T), l, bits};")):
    if s.count(a) != 1: sys.exit(a)
    open(f"{sys.argv[2]}/driver{n}.cpp", "w").write(s.replace(a, b))
P
n=0; for c in $(seq 1 30) $(seq 40 46); do
  want=different; [ $c -lt 20 ] || want=ok; [ $c -lt 40 ] || want=note; std=17; [ $c != 27 ] || std=20
  d=""; [ $c -lt 45 ] || d="$W/driver$c.cpp"; one $c $std $want $d > "$W/a/r$c" & n=$((n + 1)); [ $((n % 2)) = 1 ] || wait; done; wait
[ "$(ls "$W"/a/r* | wc -l)" = 37 ] && [ "$(ls "$W"/a/o* | wc -l)" = 37 ] || why+="(a) not all 37 cases ran; "
why+=$(cat "$W"/a/r*)
[[ "$(grep -hc 'NOTE compared by `same` alone: p (const' "$W/a/o40")" = 1 ]] || why+="(a) 40: the place is not named once [$(grep -m1 NOTE "$W/a/o40" | cut -c1-120)]; "
said() { grep -qF "$2" "$W/a/o$1" || why+="(a) $1: the note does not say '$2' [$(grep -m1 NOTE "$W/a/o$1" | cut -c1-200)]; "; }
said 44 'nested deeper than 200'; said 45 'whose fields this compiler cannot list: clang 15 or newer can'; said 46 'bytes that belong to no known field'
unset FV_FUZZ_ARTIFACT_DIR

cat > "$W/values.py" <<'P'
import sys,types,os,re,enum,collections,dataclasses,array
src=open(sys.argv[1]).read()
class Exit(Exception): pass
a=src.index("# --- the values behind"); b=src.index('PHASE = ["start"]')
ns={}; exec("import enum,hashlib,marshal,os,re,struct,sys\nSETUP_EXIT=88\n"+src[a:b],ns)
class B:
    show_state=staticmethod(repr); show_op=staticmethod(repr); u=None
    @staticmethod
    def u64_values(s): return B.u(s) if B.u else []
ns["B"]=B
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
class R:
    def __init__(s,v): s.v=v; s.me=s
cases=[("bad",(1,L(5)),(1,6)),("bad",(1,5),(1,L(6))),("bad",[LS("a")],["b"]),("bad",D(1),D(2)),("bad",S(1),S(2)),("bad",S(1,1),S(1,2)),("bad",{"a":L(1)},{"a":2}),("bad",LD(a=1),LD(a=2)),
("bad",N(1,L(1)),N(1,L(2))),("bad",LT((1,2)),LT((1,3))),("bad",{1,2},{1,3}),("bad",(1,2),(1,2,3)),("bad",0.0,-0.0),("bad",I.X,I.Y),("bad",{L(5):1},{6:1}),("bad",(1,(b"ab",)),(1,(b"ac",))),("bad",P.X,P.Y),("bad",{"a":{"b":[1,L(2)]}},{"a":{"b":[1,3]}}),("bad",True,0),
("ok",(1,True),(1,1)),("ok",(1,L(5)),(1,5)),("ok",[1,2],(1,2)),("ok",{"a":1,"b":2},{"b":2,"a":1}),("ok",{3,1,2},{1,2,3}),("ok",D(1),D(1)),("ok",S(1),S(1)),("ok",I.X,1),("ok",N(1,2),(1,2)),("ok",None,None),("ok",bytearray(b"x"),b"x"),("ok",float("nan"),float("nan")),("ok",{(1,"a"):1},{(1,"a"):1}),("ok",2**70,2**70),("ok",("same"*3,),("".join(["same"]*3),)),
("note",D(1),(1,"a")),("note",(1,object()),(1,object())),("note",R(1),R(1)),("note",{D(1).pos:lambda:1},{1:lambda:2})]
bad=0
for i,(w,x,y) in enumerate(cases):
    r,wr=os.pipe(); pid=os.fork()
    if pid==0:
        os.dup2(wr,2); os.environ["FV_FUZZ_ARTIFACT_DIR"]=sys.argv[2]
        try: ns["_check_equal"](b"",0,None,None,x,y)
        except BaseException as e: os.write(2,repr(e).encode()); os._exit(9)
        os._exit(0)
    os.close(wr); out=os.fdopen(r).read(); st=os.waitstatus_to_exitcode(os.waitpid(pid,0)[1])
    g="bad" if st==88 else "crash" if st else "note" if "NOTE" in out else "ok"
    if g!=w: bad+=1; print(i,w,g,x if not isinstance(x,LT) else "LT",out[:300])
print("cases",len(cases),"wrong",bad)
P
mkdir "$W/b"; o=$(python3 -I -B "$W/values.py" "$ROOT/fuzz/python/fv_diff.py" "$W/b" 2>&1); [ "$(tail -1 <<< "$o")" = "cases 38 wrong 0" ] || why+="(b) [$(tail -4 <<< "$o" | cut -c1-300 | tr '\n' ' ')]; "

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
for f, a in (("diff_oracle_template.cpp", "    check_equal(data, size, i, s, op, want, got);\n"), ("python/fv_diff.py", "        _check_equal(data, i, s, op, want, got)\n"),
             ("rust/fv_diff.rs", "        check_equal::<B>(data, i, &s, &op, &want, &got);\n")):
    p = f"{sys.argv[1]}/{f}"; s = open(p).read()
    if s.count(a) != 1: sys.exit(f"{f}: {s.count(a)}")
    open(p, "w").write(s.replace(a, ""))
P
mkdir "$W/new" && bash "$ROOT/tests/harness_fv_controls/lib_copy.sh" "$W/new" --exclude=./tests || err "the copy for (e) could not be made"
campaign() { # campaign NAME HARNESS LANG IMPL EXIT DETAIL: the detail must contain DETAIL
  local ex="$2/examples/risk-limit" la=() rc d; case $3 in cpp) ex+=/cpp ;; python) ex+=-py; la=(--lang python) ;; rust) ex+=-rust; la=(--lang rust) ;; esac
  cp -r "$ex/fuzz/corpus" "$W/corpus-$1"
  "$2/fuzz/run_fuzz.sh" "${la[@]}" --lean-project "$2/examples/risk-limit/lean" --lock "$2/locks/risk-limit.sha256" --cmake-dir "$ex/fuzz" --target diff_risk \
    --impl-dir "$W/$4" --corpus "$W/corpus-$1" --no-merge --runs 20000 --out "$W/run-$1" > "$W/$1.out" 2>&1; rc=$?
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
#[derive(Clone)] struct S(u64, Vec<u8>);
struct T;
impl fv_diff::Binding for T {
    type State = S; type Op = u64;
    fn initial_state(_: &mut fv_diff::Input) -> S { S(0, vec![]) }
    fn make_op(_: &mut fv_diff::Input, _: &S) -> u64 { 0 }
    fn oracle_step(_: &S, _: &u64) -> S { S(10, vec![]) }
    fn impl_step(_: &S, _: &u64) -> S { match std::env::args().nth(1).unwrap().as_str() { "text" => S(20, vec![]), "round" => S(11, vec![]), _ => S(10, vec![]) } }
    fn same(_: &S, _: &S) -> bool { true }
    fn show_state(s: &S) -> String { format!("{}", s.0 / 10) }
    fn show_op(_: &u64) -> String { String::new() }
    fn warm_up() {}
}
fn main() { fv_diff::run::<T>(&[1, 2, 3]); }
R
  RH="${FV_RUST_HOME:-$FV_ROOT/rust}"; mkdir "$W/r"
  if ! env FV_DIFF_RS="$ROOT/fuzz/rust/fv_diff.rs" CARGO_HOME="$RH/cargo" RUSTUP_HOME="$RH/rustup" "$RH/cargo/bin/rustc" --edition 2021 -o "$W/r/toy" "$W/toy.rs" > "$W/r/build" 2>&1; then
    why+="(b) Rust: not built [$(grep -m2 '^error' "$W/r/build" | tr '\n' ' ' | cut -c1-300)]; "
  else for c in text:88:SETUP round:0:NOTE none:0:; do IFS=: read -r a rc x <<< "$c"
      FV_FUZZ_ARTIFACT_DIR="$W/r" "$W/r/toy" $a > "$W/r/$a" 2>&1; got=$?; w=$(grep -oE 'SETUP|NOTE' "$W/r/$a" | tr -d '\n'); [ "$got:$w" = "$rc:$x" ] || why+="(b) Rust $a: exit $got $w, want $rc $x; "; done; fi
fi
campaign plain "$ROOT" cpp cpp-plain 1 mismatch
for l in $langs; do i=$l; [ $l != python ] || i=py
  campaign $i-loose "$ROOT" $l $i-loose 3 '`same` must be bit-exact'
  campaign red-$i "$W/red" $l $i-loose 0 'no mismatch'; done
campaign pointer "$ROOT" cpp cpp-pointer 0 'no mismatch'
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
s=$(jq -c .same_alone "$W/run-pointer/fuzz.json"); [[ "$s" == '["`same` alone: by (const char'*'"]' ]] || why+="(d) same_alone: $s; "
[[ "$(grep -rc "THIS PASS RESTS ON THE BINDING'S \`same\` ALONE for by" "$W/pointer.out")" != 0 ]] || why+="(d) no line behind the PASS; "
m=$(cd "$ROOT/scripts" && python3 -B -c 'import formal_task as f, sys; print(f.same_alone_md([sys.argv[1]]), f.same_alone_md([]), f.same_alone_md(None))' '`same` alone: by (x)' 2>&1)
[ "$m" = "['- comparison: the harness could not check these values itself; they rest on the binding\\'s \`same\` alone: by (x)'] [] []" ] \
  || [ "$m" = "[\"- comparison: the harness could not check these values itself; they rest on the binding's \`same\` alone: by (x)\"] [] []" ] || why+="(d) closure: $m; "
find "$W/red" "$W/new" -mindepth 1 -delete
[ -z "$why" ] || { echo "c188_exact_values WRONG $why"; exit 1; }
echo "c188_exact_values OK (a) C++: 19 states that differ behind an equal: ERROR; 11 equal ones in other bytes: nothing said; 7 that cannot be judged: a NOTE; (b) Python: 38 pairs; Rust: three states of a small binding; (c) a loose == over a drift: ERROR in $langs, and PASS where the driver does not look again; (d) a pointer: PASS that names it; (e) an older vendored driver: PASS that says so${left:+; toolchain absent, not run:$left}"
