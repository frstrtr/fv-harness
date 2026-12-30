// fv_diff.rs — harness-owned differential driver for Rust implementations (cargo-fuzz / libfuzzer-sys).
//
// The Rust counterpart of fuzz/diff_oracle_template.cpp. The project supplies only a `Binding`
// (how to build an admissible state and an operation, how to call the oracle and the
// implementation, how to compare and print); this file owns everything a project must not be
// able to weaken:
//   - decoding: an admissible initial state, 1..64 operations or one operation repeated;
//   - the step loop: after EVERY step the oracle's and the implementation's states must be equal;
//   - the mismatch report: both states printed, the input written to
//     $FV_FUZZ_ARTIFACT_DIR/mismatch-<fnv1a>, exit status 86;
//   - oracle initialisation with LeakSanitizer disabled for that block only;
//   - the classification replay (labels only), compiled ONLY into the separate classify binary
//     (`--cfg fv_classify`, built by fuzz/run_fuzz.sh). It walks each input through the ORACLE
//     only, records the binding's labels (`classes`) to $FV_CLASSIFY or prints them with
//     FV_CLASSIFY_RENDER=1, and never compares. It prints "diff-oracle: CLASSIFY BUILD", which
//     run_fuzz.sh refuses in any verdict log, so it can never stand in for the verdict binary.
// A fuzz target includes it as
//   #[macro_use] #[allow(dead_code)] mod fv_diff { include!(env!("FV_DIFF_RS")); }
// (build.rs sets FV_DIFF_RS: the harness copy under fuzz/run_fuzz.sh, else a vendored copy that
// fuzz/check_vendored.sh pins) and ends with `fv_diff_main!(MyBinding);`, which defines the only
// fuzz entry point. fuzz/run_fuzz.sh refuses a target that defines its own `fuzz_target!`.

use std::io::Write;

/// Boundary values the generator favours (as fvfuzz::pick_u64 in the C++ template).
pub const EDGES: [u64; 17] = [
    0, 1, 2, 3, 9999, 10000, 10001, 0xFF, 0x100, 0xFFFF, 0x10000, 0xFFFF_FFFF, 0x1_0000_0000,
    0x7FFF_FFFF_FFFF_FFFF, 0x8000_0000_0000_0000, 0xFFFF_FFFF_FFFF_FFFE, 0xFFFF_FFFF_FFFF_FFFF,
];

/// The fuzzer's bytes, read front to back; past the end every read is 0.
pub struct Input<'a> {
    d: &'a [u8],
    i: usize,
}

impl<'a> Input<'a> {
    pub fn new(d: &'a [u8]) -> Self {
        Input { d, i: 0 }
    }
    pub fn byte(&mut self) -> u8 {
        let b = self.d.get(self.i).copied().unwrap_or(0);
        self.i += 1;
        b
    }
    pub fn bool(&mut self) -> bool {
        self.byte() & 1 == 1
    }
    pub fn raw_u64(&mut self) -> u64 {
        let mut v = [0u8; 8];
        for x in v.iter_mut() {
            *x = self.byte();
        }
        u64::from_le_bytes(v)
    }
    /// A value in [lo, hi] (lo <= hi).
    pub fn range(&mut self, lo: u64, hi: u64) -> u64 {
        let r = self.raw_u64();
        let span = hi - lo;
        if span == u64::MAX { r } else { lo + r % (span + 1) }
    }
    /// Favours boundaries: an edge value, a neighbour of one (wrapping), a small value, or any value.
    pub fn pick_u64(&mut self) -> u64 {
        match self.byte() % 4 {
            0 => EDGES[self.byte() as usize % EDGES.len()],
            1 => {
                let e = EDGES[self.byte() as usize % EDGES.len()];
                e.wrapping_add((self.byte() % 7) as u64).wrapping_sub(3)
            }
            2 => self.range(0, 1 << 20),
            _ => self.raw_u64(),
        }
    }
}

/// What a binding's `describe` declares about one step (labels only). The class names are the
/// C++ Sink's (fuzz/fv_classify.hpp) and the Python Sink's (fuzz/python/fv_sink.py), so the report
/// treats every language alike. Only the classify build calls `describe`.
#[derive(Default)]
pub struct Sink {
    pub hits: Vec<String>,
    pub infos: Vec<String>,
    pub universe: std::collections::BTreeSet<String>,
}

fn pow2_u128(x: u128) -> bool {
    x != 0 && x & (x - 1) == 0
}

impl Sink {
    pub fn add(&mut self, c: String, hit: bool) {
        if hit {
            self.hits.push(c.clone());
        }
        self.universe.insert(c);
    }
    /// A value of `bits` bits (up to 128): = 0, = 1, = max, = max-1, = 2^k or 2^k±1; signed: = -1, = 0, = 1, = min, = max.
    pub fn field(&mut self, name: &str, v: u128, bits: u32, signed: bool) {
        let mask = if bits >= 128 { u128::MAX } else { (1u128 << bits) - 1 };
        let v = v & mask;
        if signed {
            let sign = 1u128 << (bits.min(128) - 1);
            self.add(format!("{name} = -1"), v == mask);
            self.add(format!("{name} = 0"), v == 0);
            self.add(format!("{name} = 1"), v == 1);
            self.add(format!("{name} = min"), v == sign);
            self.add(format!("{name} = max"), v == sign - 1);
            return;
        }
        self.add(format!("{name} = 0"), v == 0);
        self.add(format!("{name} = 1"), v == 1);
        self.add(format!("{name} = max"), v == mask);
        self.add(format!("{name} = max-1"), v == mask - 1);
        let mid = v >= 3 && v <= mask - 2;
        self.add(format!("{name} = 2^k or 2^k±1"), mid && (pow2_u128(v) || pow2_u128(v + 1) || pow2_u128(v - 1)));
    }
    pub fn size(&mut self, name: &str, n: usize, has_equal_elements: bool) {
        self.add(format!("{name} empty"), n == 0);
        self.add(format!("{name} single element"), n == 1);
        self.add(format!("{name} has equal elements"), has_equal_elements);
    }
    pub fn division(&mut self, name: &str, num: u128, den: u128) {
        if den == 0 {
            self.add(format!("{name}: divisor 0"), true);
            return;
        }
        self.add(format!("{name}: exact"), num % den == 0);
        self.add(format!("{name}: remainder = divisor-1"), den > 1 && num % den == den - 1);
    }
    pub fn outcome(&mut self, label: &str) {
        self.infos.push(format!("outcome: {label}"));
    }
    /// The exact result of `a op b` (op '+', '-', '*') on unsigned values of `bits` bits (up to 64)
    /// against that range: what overflow checks panic on.
    pub fn arith_u(&mut self, name: &str, a: u64, op: char, b: u64, bits: u32) {
        let (a, b) = (a as i128, b as i128);
        let r = match op { '+' => a + b, '-' => a - b, _ => a * b };
        let hi = if bits >= 64 { u64::MAX as i128 } else { (1i128 << bits) - 1 };
        self.arith_classes(name, r, 0, hi, &format!("u{bits}"), op);
    }
    /// As `arith_u` for signed values of `bits` bits (up to 64).
    pub fn arith_i(&mut self, name: &str, a: i64, op: char, b: i64, bits: u32) {
        let (a, b) = (a as i128, b as i128);
        let r = match op { '+' => a + b, '-' => a - b, _ => a * b };
        let lo = -(1i128 << (bits.min(64) - 1));
        self.arith_classes(name, r, lo, -lo - 1, &format!("i{bits}"), 's');
    }
    /// Only the boundaries the operation can reach: unsigned + and * never go below 0, unsigned -
    /// never above max (op 's': signed, all of them), as fv_sink.py.
    fn arith_classes(&mut self, name: &str, r: i128, lo: i128, hi: i128, t: &str, op: char) {
        if op != '-' {
            self.add(format!("{name}: overflows {t}"), r > hi);
            self.add(format!("{name}: result = max"), r == hi);
        }
        if op == '-' || op == 's' {
            self.add(format!("{name}: underflows {t}"), r < lo);
        }
        self.add(format!("{name}: result = 0"), r == 0);
    }
    /// A 256-bit EVM word (big-endian) at its Solidity type width (8..256 bits): the `field` classes.
    pub fn word(&mut self, name: &str, w: &[u8; 32], bits: u32, signed: bool) {
        let mut v = *w;
        let keep = (bits / 8) as usize; // Solidity widths are multiples of 8
        for x in v.iter_mut().take(32 - keep.min(32)) {
            *x = 0;
        }
        let low = 32 - keep;
        let is = |v: &[u8; 32], f: &dyn Fn(usize) -> u8| (low..32).all(|i| v[i] == f(i));
        let ones = |_: usize| 0xFFu8;
        if signed {
            let top = |i: usize| if i == low { 0x7F } else { 0xFF };
            let min = |i: usize| if i == low { 0x80 } else { 0 };
            self.add(format!("{name} = -1"), is(&v, &ones));
            self.add(format!("{name} = 0"), is(&v, &|_: usize| 0));
            self.add(format!("{name} = 1"), is(&v, &|i: usize| (i == 31) as u8));
            self.add(format!("{name} = min"), is(&v, &min));
            self.add(format!("{name} = max"), is(&v, &top));
            return;
        }
        self.add(format!("{name} = 0"), is(&v, &|_: usize| 0));
        self.add(format!("{name} = 1"), is(&v, &|i: usize| (i == 31) as u8));
        self.add(format!("{name} = max"), is(&v, &ones));
        self.add(format!("{name} = max-1"), is(&v, &|i: usize| if i == 31 { 0xFE } else { 0xFF }));
        // 2^k or 2^k±1 for 3 <= v <= max-2: v, v+1 or v-1 has exactly one bit set
        let ones_in = |v: &[u8; 32]| v[low..].iter().map(|b| b.count_ones()).sum::<u32>();
        let step = |v: &[u8; 32], up: bool| {
            let mut x = *v;
            for i in (low..32).rev() {
                let (n, c) = if up { x[i].overflowing_add(1) } else { x[i].overflowing_sub(1) };
                x[i] = n;
                if !c {
                    break;
                }
            }
            x
        };
        let small = |v: &[u8; 32], n: u8| v[low..31].iter().all(|b| *b == 0) && v[31] < n;
        let mid = !small(&v, 3) && !is(&v, &ones) && !is(&v, &|i: usize| if i == 31 { 0xFE } else { 0xFF });
        let p = ones_in(&v) == 1 || ones_in(&step(&v, true)) == 1 || ones_in(&step(&v, false)) == 1;
        self.add(format!("{name} = 2^k or 2^k±1"), mid && p);
    }
    /// A 20-byte address: the zero address, a precompile (0x01..0x09).
    pub fn address(&mut self, name: &str, a: &[u8; 20]) {
        let high_zero = a[..19].iter().all(|b| *b == 0);
        self.add(format!("{name} = zero address"), high_zero && a[19] == 0);
        self.add(format!("{name}: precompile (0x01..0x09)"), high_zero && (1..=9).contains(&a[19]));
    }
    pub fn calldata(&mut self, name: &str, d: &[u8]) {
        self.add(format!("{name} empty"), d.is_empty());
        self.add(format!("{name} shorter than a selector"), !d.is_empty() && d.len() < 4);
        self.add(format!("{name}: arguments not a multiple of 32 bytes"), d.len() >= 4 && (d.len() - 4) % 32 != 0);
    }
}

/// One domain class: its name, the predicate's source (shown to the reviewer and checked against the
/// target file by classify_report.py) and the predicate over the state before the step, the
/// operation and the ORACLE's state after it. Written with `fv_class!`.
pub struct Class<S, O> {
    pub name: &'static str,
    pub source: &'static str,
    pub pred: fn(&S, &O, &S) -> bool,
}

/// `fv_class!("name", |before, op, after| expression)`. In the verdict build the predicate is not
/// compiled at all (it never runs there); in the classify build its source is kept with it.
#[cfg(fv_classify)]
macro_rules! fv_class {
    ($n:literal, |$b:ident, $o:ident, $a:ident| $e:expr) => {
        crate::fv_diff::Class { name: $n, source: stringify!($e), pred: |$b, $o, $a| { let _ = (&$b, &$o, &$a); $e } }
    };
}
#[cfg(not(fv_classify))]
macro_rules! fv_class {
    ($n:literal, |$b:ident, $o:ident, $a:ident| $e:expr) => {
        crate::fv_diff::Class { name: $n, source: "", pred: |_, _, _| false }
    };
}

/// What a project provides: its state and operation types and the calls on both sides.
pub trait Binding {
    type State: Clone;
    type Op: Clone;
    /// An admissible initial state (one the statements' hypotheses allow).
    fn initial_state(inp: &mut Input) -> Self::State;
    fn make_op(inp: &mut Input, s: &Self::State) -> Self::Op;
    /// The Lean oracle (exported from the signed spec).
    fn oracle_step(s: &Self::State, op: &Self::Op) -> Self::State;
    /// The implementation under test.
    fn impl_step(s: &Self::State, op: &Self::Op) -> Self::State;
    /// Bit-exact equality of two states. Where it says "equal" the driver looks itself: at the bytes of the two values,
    /// and, where these differ (padding, memory on the heap), at the text of `show_state`. Two texts that say different
    /// things are an ERROR: the type's `PartialEq` is loose, or a field is left out.
    fn same(a: &Self::State, b: &Self::State) -> bool;
    fn show_state(s: &Self::State) -> String;
    fn show_op(op: &Self::Op) -> String;
    /// One oracle call on large values, inside the LeakSanitizer exemption.
    fn warm_up();
    /// Labels for the classification replay (labels only, never compared), computed from the
    /// step before, the operation and the ORACLE's state after it. Each label starts with
    /// "outcome: " or "domain: ". Default: none.
    fn classes(_before: &Self::State, _op: &Self::Op, _after: &Self::State) -> Vec<String> {
        Vec::new()
    }
    /// The labels a reviewer should see exercised: any of these with no hit in the retained corpus
    /// is reported NOT EXERCISED. Default: none.
    fn class_universe() -> Vec<String> {
        Vec::new()
    }
    /// Generic classes of one step (field, size, division, arith, word, address, calldata on `k`),
    /// from the step before, the operation and the ORACLE's state after it. Default: none.
    fn describe(_k: &mut Sink, _before: &Self::State, _op: &Self::Op, _after: &Self::State) {}
    /// Domain classes, each written `fv_class!("name", |before, op, after| expression)` in the
    /// target file, so classify_report.py can check each source against the one that ran. Default: none.
    fn domain_classes() -> Vec<Class<Self::State, Self::Op>> {
        Vec::new()
    }
}

extern "C" {
    fn fv_oracle_init() -> i32;
    // AddressSanitizer runtime (cargo fuzz builds with -Zsanitizer=address).
    fn __lsan_disable();
    fn __lsan_enable();
}

const MISMATCH_EXIT: i32 = 86;
#[cfg(not(fv_classify))]
const SETUP_EXIT: i32 = 88; // as the C++, Python, JVM and JavaScript drivers: an ERROR, no finding

/// Starts the Lean runtime and the oracle modules. The runtime keeps process-lifetime allocations
/// from its initialisation; only this block is exempt from LeakSanitizer (no suppression patterns).
pub fn init<B: Binding>() {
    #[cfg(fv_classify)]
    eprintln!("diff-oracle: CLASSIFY BUILD (labels only, no comparison)");
    // fuzz/run_fuzz.sh looks for this text in the program, as in C++: an older copy of this file has none.
    #[cfg(not(fv_classify))]
    std::hint::black_box("diff-oracle: this driver compares the values behind an equal of the binding");
    #[cfg(not(fv_classify))]
    set_mode();
    unsafe {
        __lsan_disable();
        let rc = fv_oracle_init();
        if rc == 0 {
            B::warm_up();
        }
        __lsan_enable();
        if rc != 0 {
            eprintln!("diff-oracle: Lean oracle initialisation failed");
            std::process::abort();
        }
    }
}

fn fnv1a(data: &[u8]) -> u64 {
    let mut h: u64 = 1469598103934665603;
    for b in data {
        h = (h ^ *b as u64).wrapping_mul(1099511628211);
    }
    h
}

fn mismatch<B: Binding>(data: &[u8], step: usize, before: &B::State, op: &B::Op, want: &B::State, got: &B::State) -> ! {
    let mut e = std::io::stderr();
    let _ = writeln!(e, "diff-oracle: MISMATCH at step {step}");
    let _ = writeln!(e, "  before {}", B::show_state(before));
    let _ = writeln!(e, "  op     {}", B::show_op(op));
    let _ = writeln!(e, "  oracle {}", B::show_state(want));
    let _ = writeln!(e, "  impl   {}", B::show_state(got));
    write_input("mismatch", data);
    let _ = e.flush();
    std::process::exit(MISMATCH_EXIT);
}

fn write_input(kind: &str, data: &[u8]) {
    let mut e = std::io::stderr();
    let dir = std::env::var("FV_FUZZ_ARTIFACT_DIR").unwrap_or_default();
    let path = format!("{}/{kind}-{:016x}", if dir.is_empty() { "." } else { &dir }, fnv1a(data));
    match std::fs::write(&path, data) {
        Ok(()) => { let _ = writeln!(e, "diff-oracle: reproducer written to {path}"); }
        Err(err) => { let _ = writeln!(e, "diff-oracle: could not write reproducer to {path}: {err}"); }
    }
}

#[cfg(not(fv_classify))]
extern "C" {
    fn memcmp(a: *const std::ffi::c_void, b: *const std::ffi::c_void, n: usize) -> i32;   // with other types the compiler warns, which some projects forbid
    fn clock_gettime(clock: i32, t: *mut [i64; 2]) -> i32;
}

/// What a word of a text says, without what does not make a value another one: the sign of a zero or a NaN, zeros at the end
/// of a decimal fraction.
#[cfg(not(fv_classify))]
fn word_value(w: &str) -> String {
    let at = w.rfind(|c| c == '=' || c == ':').map_or(0, |i| i + 1);
    let (name, v) = w.split_at(at);
    let digits = |t: &str| !t.is_empty() && t.bytes().all(|b| b.is_ascii_digit());
    let (minus, mut u) = match v.strip_prefix('-') { Some(r) => ("-", r), None => ("", v) };
    if let Some((a, b)) = u.split_once('.') {
        if digits(a) && digits(b) {
            u = u.trim_end_matches('0').trim_end_matches('.');
        }
    }
    let zero = u.starts_with('0') && (u.bytes().all(|b| b == b'0') || u.bytes().all(|b| b"0.e+-".contains(&b)));
    format!("{name}{}{u}", if zero || u.eq_ignore_ascii_case("nan") { "" } else { minus })
}

/// A text without its addresses: 0x and 11 or 12 digits. A flag, an amount or a hash in hex has another length.
#[cfg(not(fv_classify))]
fn no_addresses(t: &str) -> String {
    let mut parts = t.split("0x");
    let mut r = parts.next().unwrap_or("").to_string();
    for p in parts {
        let n = p.bytes().take_while(|b| b.is_ascii_hexdigit()).count();
        r.push_str("0x");
        r.push_str(if n == 11 || n == 12 { &p[n..] } else { p });
    }
    r
}

/// The words of a text: `pos=5`, `pos: 5` and `5` are one word each; blanks, commas and brackets part them.
#[cfg(not(fv_classify))]
fn words(t: &str) -> Vec<String> {
    let mut r = vec![String::new()];
    for c in t.chars() {
        let w = r.last_mut().unwrap();
        if c.is_whitespace() && (w.ends_with(':') || w.ends_with('=')) {
            continue;
        }
        if c.is_whitespace() || ",;()[]{}".contains(c) {
            if !w.is_empty() { r.push(String::new()); }
        } else {
            w.push(c);
        }
    }
    r.retain(|w| !w.is_empty());
    r
}

/// Do two different texts say different things? Err: no, and what the difference is. Ok: the first two words that differ.
#[cfg(not(fv_classify))]
fn say_different(a: &str, b: &str) -> Result<String, &'static str> {
    let (x, y) = (words(&no_addresses(a)), words(&no_addresses(b)));
    let (mut u, mut v): (Vec<_>, Vec<_>) = (x.iter().map(|w| word_value(w)).collect(), y.iter().map(|w| word_value(w)).collect());
    if u == v {
        return Err("the two texts differ only in the sign of a zero or a NaN, in zeros at a number's end, in blanks or in an address");
    }
    let i = u.iter().zip(&v).take_while(|(p, q)| p == q).count();
    let word = |z: &Vec<String>| z.get(i).map_or("nothing".to_string(), |w| w.chars().take(40).collect());
    let first = format!("{} and {}", word(&x), word(&y));
    u.sort();
    v.sort();
    if u == v {
        return Err("the texts have the same words in another order: an unordered container, or two values exchanged");
    }
    Ok(first)
}

/// What the driver does while it looks at two states: 1 and 2, `show_state` prints the oracle's or the implementation's; 3, the
/// texts are compared; else 0. The byte lies in a file, so it outlives the process: if a sanitizer, an abort or a time limit ends
/// it there, fuzz/run_fuzz.sh (executor_verdict) says ERROR, and which state was printed. Without the file it is a FAIL.
#[cfg(not(fv_classify))]
fn look(at: u8) {
    use std::os::unix::fs::FileExt;
    static MARK: std::sync::OnceLock<Option<std::fs::File>> = std::sync::OnceLock::new();
    LOOK.store(at, std::sync::atomic::Ordering::Relaxed);
    let mark = MARK.get_or_init(|| {
        let f = std::fs::OpenOptions::new().read(true).write(true).open(std::env::var_os("FV_LOOK_MARK")?).ok()?;
        let mut b = [1u8];
        f.read_at(&mut b, 0).ok()?;
        if b[0] == 0 { Some(f) } else { None }   // set already: an earlier process of this log died there
    });
    if let Some(f) = mark { let _ = f.write_at(&[at], 0); }
}
#[cfg(not(fv_classify))]
static LOOK: std::sync::atomic::AtomicU8 = std::sync::atomic::AtomicU8::new(0);

/// The text of `show_state`, asked for by the driver itself. A panic in it is an ERROR that says which state was printed.
#[cfg(not(fv_classify))]
fn text_of<B: Binding>(s: &B::State, at: u8, data: &[u8]) -> String {
    use std::sync::atomic::Ordering::Relaxed;
    static HOOK: std::sync::Once = std::sync::Once::new();
    static INPUT: std::sync::Mutex<Vec<u8>> = std::sync::Mutex::new(Vec::new());
    HOOK.call_once(|| {   // libFuzzer's own hook, set before, ends the process with a finding
        let before = std::panic::take_hook();
        std::panic::set_hook(Box::new(move |p| {
            let at = LOOK.load(Relaxed);
            if at == 1 || at == 2 {
                let which = if at == 1 { "the oracle's state" } else { "the state that impl_step returned, after it printed the oracle's: the fault is show_state's, or impl_step left it in that state" };
                let _ = writeln!(std::io::stderr(), "\ndiff-oracle: SETUP ERROR: show_state panics while it prints {which}; the driver asks it for the text of every state that `same` calls equal: {p}");
                if let Ok(d) = INPUT.lock() { write_input("binding-error", &d); }
                std::process::exit(SETUP_EXIT);
            }
            before(p)
        }));
    });
    if at == 1 { if let Ok(mut d) = INPUT.lock() { d.clear(); d.extend_from_slice(data); } }
    look(at);
    let t = B::show_state(s);
    look(3);
    t
}

#[cfg(not(fv_classify))]
fn cpu_ns() -> i64 {   // of this thread: a busy host must not change what is looked at
    let mut t = [0i64; 2];
    unsafe { clock_gettime(3, &mut t) };   // CLOCK_THREAD_CPUTIME_ID
    t[0] * 1_000_000_000 + t[1]
}

#[cfg(not(fv_classify))]
const MAX_TEXT: usize = 4 << 20;   // in one input, with 2 s of this thread's time: a large state must not end as a HANG

/// How the driver looks behind an equal of `same`. In a replay of the inputs (FV_LOOK_MARK, set by fuzz/run_fuzz.sh) it asks for the
/// texts where the bytes differ. In the search it never does: libFuzzer would keep inputs for what they do in `show_state`, and find
/// less in the implementation (control c191). There it compares the bytes until they differ for the first time, and keeps that input
/// for the replay (FV_LOOK_KEEP, a directory). In the replay of the kept inputs that directory is another one, and each input whose
/// bytes differ again goes there: run_fuzz.sh names the others.
#[cfg(not(fv_classify))]
static COMPARED: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);   // the bytes of a state that the search compares: all or none
#[cfg(not(fv_classify))]
static REPLAY: std::sync::atomic::AtomicI32 = std::sync::atomic::AtomicI32::new(0);

#[cfg(not(fv_classify))]
pub fn set_mode() {
    use std::sync::atomic::Ordering::Relaxed;
    let set = |name| std::env::var_os(name).is_some_and(|v| !v.is_empty());
    let replay = set("FV_LOOK_MARK");
    REPLAY.store(replay as i32, Relaxed);
    COMPARED.store(if !replay && set("FV_LOOK_KEEP") { usize::MAX } else { 0 }, Relaxed);
}

/// Not 0 where the bytes differ, and then no byte is compared any more: memcmp has nothing more to report to the fuzzer.
/// The fuzzer sees every branch and every comparison of this crate, so this is one straight line without either (control c191).
#[cfg(not(fv_classify))]
#[inline(always)]
fn differ<S>(want: &S, got: &S) -> i32 {
    use std::sync::atomic::Ordering::Relaxed;
    let compared = COMPARED.load(Relaxed);
    let d = unsafe { memcmp(want as *const S as *const std::ffi::c_void, got as *const S as *const std::ffi::c_void, std::mem::size_of::<S>() & compared) };
    // All ones where d is not 0. black_box, twice: the compiler would make a comparison of either half.
    let all = std::hint::black_box(std::hint::black_box(d | d.wrapping_neg()) >> 31);
    COMPARED.store(compared & !(all as usize), Relaxed);
    d
}

/// Whole or not at all: written beside, then renamed.
#[cfg(not(fv_classify))]
#[cold]
#[inline(never)]
fn keep(data: &[u8]) {
    let path = std::path::Path::new(&std::env::var_os("FV_LOOK_KEEP").unwrap_or_default()).join(fnv1a(data).to_string());
    let part = path.with_extension(format!("{}.tmp", std::env::var("FV_FUZZ_WORKER").unwrap_or_default()));
    if std::fs::write(&part, data).and_then(|_| std::fs::rename(&part, &path)).is_err() {
        let _ = writeln!(std::io::stderr(), "\ndiff-oracle: NOTE compared by `same` alone: an input whose two states have other bytes (it could not be kept in {})", path.display());
    }
}

/// The replay: `same` said "equal", are the values?
#[cfg(not(fv_classify))]
fn check_equal<B: Binding>(data: &[u8], step: usize, before: &B::State, op: &B::Op, want: &B::State, got: &B::State) {
    use std::sync::atomic::{AtomicI64, AtomicUsize, Ordering::Relaxed};
    static BYTES: AtomicUsize = AtomicUsize::new(0);
    static TIME: AtomicI64 = AtomicI64::new(0);
    static INPUTS: AtomicUsize = AtomicUsize::new(0);   // of this replay so far, the nanoseconds of all its looks, and the last input kept
    static SPENT: AtomicI64 = AtomicI64::new(0);
    static KEPT: AtomicUsize = AtomicUsize::new(0);
    if step == 0 { BYTES.store(0, Relaxed); TIME.store(0, Relaxed); INPUTS.fetch_add(1, Relaxed); }
    let n = std::mem::size_of::<B::State>();
    if unsafe { memcmp(want as *const B::State as *const std::ffi::c_void, got as *const B::State as *const std::ffi::c_void, n) } == 0 {
        return;
    }
    let inputs = INPUTS.load(Relaxed);
    if KEPT.swap(inputs, Relaxed) != inputs && std::env::var_os("FV_LOOK_KEEP").is_some_and(|v| !v.is_empty()) { keep(data); }
    static SECONDS: std::sync::OnceLock<f64> = std::sync::OnceLock::new();   // for all looks of a replay
    let limit = *SECONDS.get_or_init(|| std::env::var("FV_LOOK_SECONDS").ok().and_then(|v| v.parse().ok()).unwrap_or(600.0));
    if SPENT.load(Relaxed) as f64 > limit * 1e9 {
        static SAID: std::sync::Once = std::sync::Once::new();
        SAID.call_once(|| { let _ = writeln!(std::io::stderr(), "\ndiff-oracle: LOOK ENDS after {} inputs", inputs - 1); });
        return;
    }
    if BYTES.load(Relaxed) > MAX_TEXT { return; }
    let start = cpu_ns();
    compare_texts::<B>(data, step, before, op, want, got, &BYTES, TIME.load(Relaxed) > 2_000_000_000);
    let spent = cpu_ns() - start;
    TIME.fetch_add(spent, Relaxed);
    SPENT.fetch_add(spent, Relaxed);
    look(0);
}

#[cfg(not(fv_classify))]
fn compare_texts<B: Binding>(data: &[u8], step: usize, before: &B::State, op: &B::Op, want: &B::State, got: &B::State,
                             bytes: &std::sync::atomic::AtomicUsize, late: bool) {
    use std::sync::atomic::Ordering::Relaxed;
    let mut e = std::io::stderr();
    let ty = std::any::type_name::<B::State>();
    let (w, g) = if late { bytes.store(MAX_TEXT, Relaxed); (String::new(), String::new()) } else { (text_of::<B>(want, 1, data), text_of::<B>(got, 2, data)) };
    let n = w.len() + g.len() + 1;
    if bytes.fetch_add(n, Relaxed) + n > MAX_TEXT {
        static SAID: std::sync::Once = std::sync::Once::new();
        SAID.call_once(|| { let _ = writeln!(e, "\ndiff-oracle: NOTE compared by `same` alone: {ty} (a large state: after 4 MiB of text or 2 s in one input the later steps are not looked at)"); });
        return;
    }
    if w == g {
        static SAID: std::sync::Once = std::sync::Once::new();
        SAID.call_once(|| { let _ = writeln!(e, "\ndiff-oracle: NOTE compared by `same` and the text of show_state: {ty}"); });
        return;
    }
    let mut said = say_different(&w, &g);
    if said.is_ok() && text_of::<B>(want, 1, data) != w { said = Err("show_state says different things about one state"); }   // a counter, a time
    match said {
        Err(why) => {
            static SAID: std::sync::Mutex<Vec<&'static str>> = std::sync::Mutex::new(Vec::new());
            let mut said = SAID.lock().unwrap();
            if !said.contains(&why) {
                said.push(why);
                let cut = |t: &str| t.chars().take(2000).collect::<String>();
                let _ = writeln!(e, "\ndiff-oracle: NOTE compared by `same` alone: {ty} ({why})\n  oracle: {}\n  impl:   {}", cut(&w), cut(&g));
            }
        }
        Ok(first) => {
            let _ = writeln!(e, "\ndiff-oracle: SETUP ERROR: `same` must be bit-exact, and calls two states equal that have {first}. \
                                 Give the binding a state of plain values: a type has a loose ==, `same` leaves a field out, or storage that is not in use is printed (step {step})");
            let _ = writeln!(e, "  before {}", B::show_state(before));
            let _ = writeln!(e, "  op     {}", B::show_op(op));
            let _ = writeln!(e, "  oracle {w}");
            let _ = writeln!(e, "  impl   {g}");
            write_input("binding-error", data);
            let _ = e.flush();
            std::process::exit(SETUP_EXIT);
        }
    }
}

/// One fuzz input: decode, then compare the oracle and the implementation after every step.
#[cfg(not(fv_classify))]
pub fn run<B: Binding>(data: &[u8]) {
    if REPLAY.load(std::sync::atomic::Ordering::Relaxed) != 0 { return replay::<B>(data); }
    if steps::<B, false>(data) != 0 { keep(data); }
}

/// An input goes through the one loop or through the other, never through both: an implementation may keep something between two calls.
#[cfg(not(fv_classify))]
#[cold]
#[inline(never)]
fn replay<B: Binding>(data: &[u8]) { steps::<B, true>(data); }

/// The step loop, once for the search and once for the replay that looks at every step (LOOK).
#[cfg(not(fv_classify))]
#[inline(always)]
fn steps<B: Binding, const LOOK: bool>(data: &[u8]) -> i32 {
    let mut differed = 0;
    let mut inp = Input::new(data);
    let mut s = B::initial_state(&mut inp);
    let steps = 1 + (inp.byte() % 64) as usize;
    let saturate = inp.bool();
    let repeated = B::make_op(&mut inp, &s);
    for i in 0..steps {
        let op = if saturate { repeated.clone() } else { B::make_op(&mut inp, &s) };
        let want = B::oracle_step(&s, &op);
        let got = B::impl_step(&s, &op);
        if !B::same(&want, &got) {
            mismatch::<B>(data, i, &s, &op, &want, &got);
        }
        if LOOK { check_equal::<B>(data, i, &s, &op, &want, &got); } else { differed |= differ(&want, &got); }
        s = want;
    }
    differed
}

#[cfg(fv_classify)]
fn json_str(s: &str) -> String {
    let mut o = String::from("\"");
    for c in s.chars() {
        match c {
            '"' => o.push_str("\\\""),
            '\\' => o.push_str("\\\\"),
            c if (c as u32) < 0x20 => o.push_str(&format!("\\u{:04x}", c as u32)),
            c => o.push(c),
        }
    }
    o.push('"');
    o
}

/// Classification replay of one input (classify binary only): the oracle alone, labels only.
#[cfg(fv_classify)]
pub fn run<B: Binding>(data: &[u8]) {
    use std::collections::BTreeMap;
    let render = std::env::var_os("FV_CLASSIFY_RENDER").is_some();
    let log = std::env::var("FV_CLASSIFY").ok().filter(|p| !p.is_empty());
    if let Some(p) = log.as_ref() {
        static HEADER: std::sync::Once = std::sync::Once::new();
        HEADER.call_once(|| {
            // The predicates as compiled (stringify!), for classify_report.py to check against the target file.
            let mut cs: Vec<(&str, &str)> = B::domain_classes().iter().map(|c| (c.name, c.source)).collect();
            cs.sort();
            let list: Vec<String> = cs.iter().map(|(n, src)| format!("{{\"name\":{},\"source\":{}}}", json_str(n), json_str(src))).collect();
            let line = format!("{{\"classes_header\":{{\"file\":null,\"file_sha256\":null,\"classes\":[{}]}}}}\n", list.join(","));
            if let Ok(mut f) = std::fs::OpenOptions::new().create(true).append(true).open(p) {
                let _ = f.write_all(line.as_bytes());
            }
        });
    }
    let mut inp = Input::new(data);
    let mut s = B::initial_state(&mut inp);
    let steps = 1 + (inp.byte() % 64) as usize;
    let saturate = inp.bool();
    let repeated = B::make_op(&mut inp, &s);
    let mut hits: BTreeMap<String, (usize, usize)> = BTreeMap::new();
    let mut regular = 0usize;
    if render {
        println!("=== input {:016x} ({} bytes, {} steps{})", fnv1a(data), data.len(), steps,
                 if saturate { ", one operation repeated" } else { "" });
    }
    let domain = B::domain_classes();
    let mut universe: std::collections::BTreeSet<String> = B::class_universe().into_iter().collect();
    universe.extend(domain.iter().map(|c| format!("domain: {}", c.name)));
    for i in 0..steps {
        let op = if saturate { repeated.clone() } else { B::make_op(&mut inp, &s) };
        let want = B::oracle_step(&s, &op);
        let mut k = Sink::default();
        B::describe(&mut k, &s, &op, &want);
        universe.extend(k.universe.iter().map(|c| format!("generic: {c}")));
        let mut cls: Vec<String> = k.hits.iter().map(|c| format!("generic: {c}")).collect();
        cls.extend(domain.iter().filter(|c| (c.pred)(&s, &op, &want)).map(|c| format!("domain: {}", c.name)));
        cls.extend(B::classes(&s, &op, &want));
        cls.extend(k.infos.iter().cloned());
        if !cls.iter().any(|c| c.starts_with("domain: ") || c.starts_with("generic: ")) {
            regular += 1; // as in the C++ template: outcome labels alone leave a step regular
        }
        for c in &cls {
            hits.entry(c.clone()).or_insert((i, 0)).1 += 1;
        }
        if render {
            println!("--- step {i}");
            println!("  before {}", B::show_state(&s));
            println!("  op     {}", B::show_op(&op));
            println!("  oracle {}", B::show_state(&want));
            println!("  classes:{}", cls.iter().map(|c| format!(" [{c}]")).collect::<String>());
        }
        s = want;
    }
    if let Some(dir) = std::env::var("FV_CLASSIFY_RETAIN").ok().filter(|d| !d.is_empty()) {
        // Class-guided retention (run as a fuzzer with a fixed -seed): the first input per class.
        static RETAINED: std::sync::Mutex<Option<std::collections::BTreeSet<String>>> = std::sync::Mutex::new(None);
        static MARK: std::sync::Once = std::sync::Once::new();
        MARK.call_once(|| eprintln!("diff-oracle: CLASSIFY RETAIN {dir}"));
        let mut g = RETAINED.lock().unwrap();
        let set = g.get_or_insert_with(Default::default);
        let new: Vec<&String> = hits.keys().filter(|c| !set.contains(*c)).collect();
        if !new.is_empty() {
            for c in new {
                set.insert(c.clone());
            }
            let path = format!("{dir}/{:016x}", fnv1a(data));
            if !std::path::Path::new(&path).exists() {
                let _ = std::fs::write(&path, data);
            }
        }
    }
    if let Some(p) = log {
        let h: Vec<String> = hits.iter().map(|(c, (f, n))| format!("{}:[{f},{n}]", json_str(c))).collect();
        let u: Vec<String> = universe.iter().map(|c| json_str(c)).collect();
        let line = format!("{{\"h\":\"{:016x}\",\"n\":{},\"steps\":{steps},\"regular\":{regular},\"impl_ns\":0,\"hits\":{{{}}},\"universe\":[{}]}}\n",
                           fnv1a(data), data.len(), h.join(","), u.join(","));
        if let Ok(mut f) = std::fs::OpenOptions::new().create(true).append(true).open(p) {
            let _ = f.write_all(line.as_bytes());
        }
    }
    if render {
        let _ = std::io::stdout().flush();
    }
}

/// The only fuzz entry point of a Rust target: `fv_diff_main!(MyBinding);`
#[macro_export]
macro_rules! fv_diff_main {
    ($b:ty) => {
        libfuzzer_sys::fuzz_target!(
            init: { fv_diff::init::<$b>(); },
            |data: &[u8]| { fv_diff::run::<$b>(data); }
        );
    };
}
