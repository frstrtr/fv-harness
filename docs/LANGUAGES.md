# Languages beyond C++

The Lean oracle is exported from the signed specification as **C ABI functions** (`@[export]`). It
is built from the locked files only, as a static library (`lean_oracle_library`, plus a shared
library `oracle_shared` for FFI users). The harness builds it itself (`lake build NAME:static` for every `lean_lib` of the
lakefile), from a fresh, checked copy of the locked files (an earlier run's copy is removed first), before any step of the project runs, and records each archive's
sha256 (fuzz.json `oracle_build`). From then on the copy is read-only in every jail: the project's configure and build
cannot change the oracle's sources or its archive, and the archives are checked against their digests again after the
build and before the harness links a C or C++ target; a difference, or an archive the harness did not build, is ERROR.
The languages that load the oracle as a library (rust, evm, python, TRON-TVM, TON-TVM, JVM, JS) get one that the harness links
itself from those archives; no name in the project's `CMakeLists.txt` reaches it ("Which modules the oracle starts" below). It and
the shared objects that the project's own CMake build makes are recorded the same way right after that build, before any step that
runs implementation code (cargo and the build scripts it runs), are read-only in every later jail, and are checked before any
input runs; a versioned object's links are recorded by their targets and read again. TON-TVM's Fift, which runs the
contract's assembler source, runs before that build in a jail that can write only its own output. The fuzz binary (C, C++
and Go: the harness's link; Rust and EVM: cargo's) is read-only from then on, before the classify build, and its digest is
checked before any input runs and at the verdict (fuzz.json `binary_sha256`); the other lanes' wrappers are read-only
while the campaign runs. All of this is about files: once the fuzz binary is made, no later step of the project can change
it, or the oracle's files, unseen. Where the build itself makes the binary (Rust and EVM, and C and C++ when the harness
falls back to the build's own), that build's steps run around it and, like code linked into the process, can choose what
it calls (see "Threat model of the coupling" below). Any language with a C FFI and a coverage-guided fuzzer can
therefore be the side under test. The gate (AUDIT) is the same for every language. What changes
is only the COUPLE step: how the oracle is linked, which fuzzer drives inputs, and which sanitizers
watch the implementation.

**What hosted CI covers.** The repository's workflow (`.github/workflows/controls.yml`) installs
only the C++ toolchain. It runs the gate controls and the C++ fuzz controls (c1–c14, c20, c30).
The language controls c15–c29 (Rust, Python, EVM) report **SKIP** there, because their toolchains
are not installed. Their evidence is a run on a gate host that has all three toolchains
(`tests/harness_fv_controls/evidence/`). They are not CI-verified. The same holds for the Go controls (c91–c95,
c150, `tests/harness_fv_controls/run_go_controls.sh`), which SKIP without the Go toolchain.

`fuzz/run_fuzz.sh --lang cpp|go|rust|python|evm|tron-tvm|ton-tvm|jvm|js` selects the build. The replay, campaign, merge, reproducers,
verdict codes and the edge-case classification replay stay the same wherever the fuzzer speaks
libFuzzer's command line.

## The shipped languages at a glance

Each binds the implementation to the same Lean oracle and compares them after every step. Each has
an example whose drift variant (a one-unit error) must FAIL.

- **C++ (and C):** the fuzz target links the oracle's static library; the binding is a C++ header
  (`binding.hpp`) built into `diff_oracle_template.cpp`. Under ASan, UBSan and LeakSanitizer. Example:
  `examples/risk-limit`, and the fixture.
- **Go (v0.4.2):** the Go implementation is built by a pinned Go toolchain as a c-archive with libFuzzer
  coverage and comparison instrumentation and linked into the C++ comparison loop; the binding is a C++ header
  calling the functions the Go code exports through cgo. The build runs offline with an environment the harness
  sets whole, so the caller's Go settings and caches never reach it. Example: `examples/risk-limit-go`.
- **Rust:** `cargo-fuzz` with a harness-owned driver (`fuzz/rust/fv_diff.rs`); the oracle comes in as
  `oracle_shared`. Overflow checks stay on in the fuzz build, so a wrapping overflow is a finding.
  Example: `examples/risk-limit-rust`.
- **Python:** Atheris drives a harness-owned loop (`fuzz/python/fv_diff.py`); the binding calls the
  oracle through `ctypes`. Every value is checked to stay within its declared 64-bit width. Example:
  `examples/risk-limit-py`.
- **Solidity / EVM:** the contract, compiled by a pinned solc, runs in revm inside the fuzz process,
  next to the natively linked oracle; outcomes, return data and logs are compared. Example:
  `examples/risk-limit-evm`.
- **TRON-TVM contracts:** the Python loop drives the binding; the contract runs on java-tron's own
  TRON-TVM, built from source at a pinned release and run offline, and every implementation step must
  send a transaction to it. Example: `examples/token-faucet-tron-tvm`; details in
  `docs/TRON-TVM-REFERENCE.md`.
- **TON-TVM contracts (v0.4.0):** the Python loop drives the binding; the contract runs on TON's own emulator
  library from a pinned official release, in process and offline, with a pinned mainnet config, whole
  transactions included (compute, action and bounce phases). The code is built from a pinned source and must hash
  to the published code cell, and the binding, the code and the TON toolchain are pinned in the spec's signed
  `spec/coupling.pins`. Examples: the six standard wallets, `examples/wallet-v1r3-ton-tvm` …
  `examples/highload-v3-ton-tvm`; their drift controls patch the code and pin the patched hash (c77). Three
  places where a wrong wallet would still pass, how long a campaign has to be, and the other details are in
  `docs/TON-TVM-REFERENCE.md`.
- **Java and Kotlin (v0.4.2, `--lang jvm`):** Jazzer runs a harness-owned loop (`fuzz/jvm/fv/FvDiff.java`) on a
  pinned JDK 21; the binding (an `fv.Binding` class) calls the oracle through the harness's JNI bridge, and `.kt`
  sources are compiled by a pinned kotlinc. Every JVM process starts in a clean environment, offline, with a
  `/tmp` that is never the host's. Example: `examples/risk-limit-jvm` (Java and Kotlin implementations).

- **JavaScript (v0.4.2):** Jazzer.js drives a harness-owned loop (`fuzz/js/fv_diff.js`) on a pinned Node.js; the
  binding calls the oracle through the harness's Node-API bridge, and every uint64 is a BigInt end to end. Jazzer.js
  is installed per run from a committed lock and a pinned cache, offline. Example: `examples/risk-limit-js`.

## Support matrix

Checked at source on 2026-11-22.

| Language | Fuzzer (licence) | How the oracle binds | Sanitizers | Status | What is lost compared with C++ |
|---|---|---|---|---|---|
| C++ | libFuzzer (LLVM, Apache-2.0 with LLVM exception) | static library, `diff_oracle_template.cpp` | ASan, UBSan, LeakSanitizer | **shipped** (fixture, `examples/risk-limit`) | — |
| C | libFuzzer | the same template (C headers included from C++) | ASan, UBSan, LeakSanitizer | trivial: use the C++ template | — |
| Rust | cargo-fuzz 0.13.2 + libfuzzer-sys 0.4.13 ((MIT OR Apache-2.0) AND NCSA); a pinned **nightly** toolchain | `oracle_shared` linked by `build.rs` | ASan (via cargo-fuzz), LeakSanitizer | **shipped** (`examples/risk-limit-rust`) | UBSan has no Rust equivalent. The fuzz build runs with **overflow checks on**, so an arithmetic overflow panics and FAILs. Release builds wrap silently unless the code uses `checked_*`, `wrapping_*` or `saturating_*`, so write the intended behaviour explicitly. |
| Python | Atheris 3.1.0 (Apache-2.0); wheels for CPython 3.12–3.14 | `ctypes` on `oracle_shared` | none for pure Python (memory-safe); C extensions can be built with ASan | **shipped** (`examples/risk-limit-py`) | Python integers are unbounded, so the binding must reduce to the model's widths (e.g. mod 2^64). That is a **modelling assumption**, listed in the review note, and its drift control includes a difference only above 2^64. |
| Go | libFuzzer: the Go implementation is built by Go 1.27.4 (BSD-3-Clause) as a c-archive with libFuzzer coverage and comparison instrumentation (`-tags=libfuzzer -gcflags=all=-d=libfuzzer`) and linked into the C++ comparison loop | the C++ template; the Go code exports C functions (cgo `//export`) | ASan, UBSan and LeakSanitizer over the C++ side; none inside Go code (Go code using `unsafe` or cgo can corrupt memory unseen) | **shipped** (v0.4.2, `examples/risk-limit-go`) | Go integers **wrap silently** (no overflow checks), so an overflow is found only as a mismatch (c93). The Go runtime runs inside the fuzzer process. Not `go test -fuzz`: libFuzzer keeps the harness's one engine, corpus format and verdict rules. Dependencies must be vendored. |
| Java / Kotlin | Jazzer v0.30.0 (Apache-2.0): libFuzzer inside the JVM, bytecode coverage and comparison hooks; Eclipse Temurin JDK 21.0.13.1+2; the Kotlin compiler 2.4.21 for `.kt` sources | the harness's JNI bridge (`fuzz/jvm/fv_oracle_jni.c`) on `oracle_shared`; the loop is the harness's `fuzz/jvm/fv/FvDiff.java`, the project supplies an `fv.Binding` class | none for JVM code (memory-safe); an exception the implementation throws is a FAIL | **shipped** (v0.4.2, `--lang jvm`, `examples/risk-limit-jvm`) | uint64 travels in `long`: compare with `Long.compareUnsigned`; Java and Kotlin integers wrap silently, so an overflow is caught only as a mismatch (c99). Generic edge-case classes only (no domain classes yet). |
| JavaScript (TypeScript compiled to JS) | Jazzer.js 4.0.0 (Apache-2.0): libFuzzer inside Node.js 24 LTS, source instrumentation | the harness's Node-API bridge (`fuzz/js/fv_oracle_napi.c`) on `oracle_shared`; the loop is `fuzz/js/fv_diff.js`, the project supplies `fuzz/binding.js` | none for JS (memory-safe) | **shipped** (v0.4.2, `examples/risk-limit-js`) | Number vs BigInt: every uint64 must be a BigInt in [0, 2^64), else DOMAIN (c105); Number arithmetic rounds above 2^53 (c104). TypeScript is not compiled by the harness (see below). |
| TRON-TVM contracts | the Python loop (Atheris); the contract runs on java-tron's own TRON-TVM, built from source at a pinned release and run offline | `ctypes` on `oracle_shared`, as for Python | none for the contract (energy is its cost measure) | **shipped** (`examples/token-faucet-tron-tvm`) | a JVM reference executor: slower per call than an in-process EVM |
| TON-TVM contracts | the Python loop (Atheris); the contract runs on TON's own emulator library (release v2026.10), in process and offline | `ctypes` on `oracle_shared`, as for Python | none for the contract (gas is its cost measure, recorded and not compared) | **shipped** (v0.4.0; the six standard wallets, `examples/*-ton-tvm`) | balance, fees and gas are recorded, not compared; see the reference's limits |
| Solidity / EVM | libFuzzer through cargo-fuzz; the contract runs in revm 43.0.3 (MIT), in process; solc 0.8.39 (GPL-3.0, used as a compiler) | the oracle is linked natively into the same process | ASan over the EVM and the binding; the contract itself has none (gas and energy are its cost measure) | **shipped** (`examples/risk-limit-evm`) | A different shape (see below) |

## Rust: setup, pins and measured results

User-local, nothing outside `$FV_ROOT/rust`, no shell-profile changes:

```sh
R=$FV_ROOT/rust; mkdir -p "$R/dl"; export RUSTUP_HOME="$R/rustup" CARGO_HOME="$R/cargo"
curl -sSfL -o "$R/dl/rustup-init" https://static.rust-lang.org/rustup/archive/1.29.3/x86_64-unknown-linux-gnu/rustup-init
echo "b1c8cb14e30889e7e2999e6b69e62d9e9b9ffc0f4df8180564d306d9680e6c55  $R/dl/rustup-init" | sha256sum -c
chmod +x "$R/dl/rustup-init"
"$R/dl/rustup-init" -y --no-modify-path --profile minimal --default-toolchain nightly-2026-11-10
"$CARGO_HOME/bin/cargo" install cargo-fuzz --version 0.13.2 --locked
# Builds run offline (CARGO_NET_OFFLINE, in a network namespace): fetch each fuzz project's crates once,
# with the network, at the versions its Cargo.lock pins.
(cd examples/risk-limit-rust/fuzz && "$CARGO_HOME/bin/cargo" fetch --locked)
```

The harness runs cargo under **bwrap** (required for Rust, and so for the EVM lane's Rust build and the TON-TVM
second reading's tycho driver build): `CARGO_HOME` keeps its pinned path, so the build is unchanged, but a directory
of the run is bound at that path, so cargo's own files (the cache tracker `.global-cache` and its locks) are written
in the run; the registry, cargo's `bin`, a `git/` directory if there is one and `RUSTUP_HOME` are bound back
read-only, so nothing is written into the pinned tree. A cargo configuration in `CARGO_HOME` (`config`,
`config.toml`) is copied into the run's directory, so cargo reads the same one (the pinned procedure above creates
none). Every bind is made at the resolved path (bwrap cannot make a mount point through a symbolic link).
Without a usable bwrap the run is ERROR before any build, naming bwrap; without the binds there is no build.

| Component | Pin |
|---|---|
| rustup-init | 1.29.3, sha256 `b1c8cb14e30889e7e2999e6b69e62d9e9b9ffc0f4df8180564d306d9680e6c55` |
| toolchain | `nightly-2026-11-10`: rustc 1.102.0-nightly (ac8310ba6 2026-11-09), cargo 1.102.0-nightly (c07ac2c4d 2026-11-06); `config/pins.env` has both, and a toolchain that says anything else is ERROR before the build |
| cargo-fuzz | 0.13.2 (`--locked`); the built binary's sha256 on the reference host: `13d67a7f1a998391820774b893d57da99add4951e3ed5b14b46528848ccb426c` |
| libfuzzer-sys | 0.4.13, pinned in `examples/risk-limit-rust/fuzz/Cargo.lock` (checksum `a9fd2f41a1cba099f79a0b6b6c35656cf7c03351a7bae8ff0f28f25270f929d2`) |

How a Rust project plugs in. The split is the same as in C++: the harness owns the comparison
loop, and the project owns only the binding.
- **`fuzz/rust/fv_diff.rs` (harness):**
  - the decode helpers (`Input`, `pick_u64`), the step loop and the bit-exact comparison after
    every step;
  - the mismatch report and exit 86;
  - the oracle start-up with LeakSanitizer disabled for that block only;
  - `fv_diff_main!`, the target's only fuzz entry point.

  `run_fuzz.sh` points `FV_DIFF_RS` at the harness copy. A copy vendored into a project's fuzz
  directory (with a "Vendored from fv-harness <id>" header) is pinned by
  `fuzz/check_vendored.sh` like the C++ files. The id is one that has a line for this file in
  `fuzz/VENDORED.sha256`: a commit, or a release up to v0.4.0 or from v0.4.6.
- **`fuzz/fuzz_targets/<target>.rs` (project):** `impl fv_diff::Binding` (`initial_state`,
  `make_op`, `oracle_step`, `impl_step`, `same`, `show_*`, `warm_up`) plus one line,
  `fv_diff_main!(MyBinding);`. `run_fuzz.sh` refuses a target that defines its own
  `fuzz_target!`.
- **`fuzz/CMakeLists.txt`** builds only `<target>_oracle` with `lean_oracle_shared()`, from the
  trusted copy of the locked spec. The campaign loads the harness's own library of the same name, and compares the two
  ("Which modules the oracle starts" below).
- **`fuzz/build.rs`** links that library (`FV_ORACLE_LIB_DIR`), includes the implementation from
  `FV_IMPL_DIR` (`--impl-dir`), and selects the driver (`FV_DIFF_RS`).
- **The build** is `cargo fuzz build -a`: ASan, plus **debug assertions and overflow checks ON**.
  cargo-fuzz makes that the default unless `-O` is given. `run_fuzz.sh` passes `-a` explicitly
  and never `-O`, because `-O` builds without overflow checks (see c17's negative). It also forces
  `RUSTFLAGS="-C overflow-checks=on -C debug-assertions=on"` and clears `CARGO_PROFILE_*`. A
  project that switches either off is refused with ERROR (control c19); the switch can be in its
  `Cargo.toml` or in any `.cargo/config*` cargo would read.

Measured on the risk-limit example:
- the correct implementation PASSes about 21,000 runs/s, with no leak report;
- a reduction one unit short FAILs as a mismatch in about 0.3 s;
- the overflowing limit sum `pos + open + q` FAILs as `panic: … attempt to add with overflow` in
  about 0.3 s.

The suite covers these as controls c15–c17. c18 covers the driver: a vendored copy is pinned,
and a target with its own loop is refused. c19 covers overflow checks that a project switches
off. On the gate host, list the languages whose controls must run in `FV_REQUIRE_LANGS`
(`config/hosts.env`). A missing toolchain is then a failure instead of a SKIP (control c20). A copy without the features (comparison disabled,
or no `-a`) turns c16 and c17 red.

**Overflow checks: a fuzz build is not a release build.** In a release build, Rust integer
arithmetic **wraps silently** unless the code uses `checked_*`, `wrapping_*` or `saturating_*`.
The fuzz build turns an overflow into a FAIL, even where production would wrap. That is usually
what you want. If wrapping is intended, write `wrapping_*` explicitly so that both builds agree.

**Classification.** A Rust binding can implement `describe(k, before, op, after)` and
`domain_classes()`. `describe` declares, on `k: fv_diff::Sink`, the values whose boundaries matter;
the class names are the C++ ones. The Sink offers `field`, `size`, `division`, `outcome`,
`arith_u`/`arith_i` (the exact sum, difference or product against the type's range: what overflow
checks panic on), and for EVM words `word`, `address` and `calldata`. `domain_classes()` returns
`fv_class!("name", |before, op, after| expression)` entries. The macro keeps the expression's source
for the reviewer, and in the verdict build it compiles to nothing. `classes()` and
`class_universe()` still add free-form outcome labels. `run_fuzz.sh` builds a second, labels-only
binary with `--cfg fv_classify`. It replays the corpus through the oracle and never compares. It
also writes the predicate sources that ran. The report checks them against the target file: a
difference is a classification error, never silently accepted. The verdict is unaffected either way.

## Go: setup, pins and what runs

User-local, read-only, off PATH, from go.dev; the archive's sha256 is checked before unpacking:

```sh
G=$FV_ROOT/go-1.27.4; D=$(mktemp -d)
curl -sSfL -o "$D/go.tgz" https://go.dev/dl/go1.27.4.linux-amd64.tar.gz
echo "7226736c2339719cda28fbf3a54d71aa63bcefe376e98cef00034268dab24840  $D/go.tgz" | sha256sum -c
mkdir "$G" && tar -xzf "$D/go.tgz" -C "$G" --strip-components=1 && chmod -R a-w "$G"
scripts/tree_digest.sh "$G"    # 889a09a4450d6579a215d323b545d09f31266b88268e20adaf32d0a56163fc82
```

| Component | Pin |
|---|---|
| Go | 1.27.4, `go1.27.4.linux-amd64.tar.gz` sha256 `7226736c2339719cda28fbf3a54d71aa63bcefe376e98cef00034268dab24840` (`FV_GO_ARCHIVE_SHA256`) |
| the unpacked tree | `FV_GO_TREE_SHA256` = `889a09a4450d6579a215d323b545d09f31266b88268e20adaf32d0a56163fc82` (`scripts/tree_digest.sh`); the same on every host that unpacked the archive; a host whose tree differs sets its own in `config/hosts.env` |

What `run_fuzz.sh --lang go` does:
- **The toolchain** is `$FV_GO_HOME` (default `$FV_ROOT/go-$FV_GO_VERSION`). Its tree digest is recorded in
  `fuzz.json` (`.env.trees.go`) and checked before and after the build. `FV_GO_TREE_SHA256` is a fixed pin
  (`config/pins.env`; neither the site file nor the caller can change it). A tree that differs, or a go command that
  does not report `go$FV_GO_VERSION`, is ERROR before any build (c94).
- **The implementation directory** (default `CMAKE_DIR/../impl`) is a Go module (`go.mod`) whose functions
  are exported to C (`//export`). It is built with
  `go build -mod=vendor -buildvcs=false -tags=libfuzzer -buildmode=c-archive -gcflags=all=-d=libfuzzer -trimpath`:
  the module's packages and their dependencies are instrumented for libFuzzer's coverage and comparison feedback, so
  the campaign also reaches branches that only the Go code tests (c95). The runtime's own packages may be exempt.
- **Refused before the build** (ERROR, c94 (e1)-(e9), (g1)-(g4)), in three layers; the ERROR detail names the layer
  that refused (`go source check:`, `go parser check:`, `go list check:`).
  1. A first pass, `fuzz/go/check_sources.py`, reads the directory and `vendor/`: C, C++, assembly and other non-Go
     sources and headers and `.syso` objects; a cgo preamble other than `//` lines of `#include <name>` of a system
     header (a relative name: no leading `/`, no `..`), so no C code, no `#cgo` flags or libraries, no quoted or
     absolute include; an `#include <name>` whose name is also a file in the including file's directory (c94 (g4):
     the include resolves to that file, since the package directory is searched before the system directories, and
     its C code would be compiled into the archive uninstrumented; with this check removed, such a case builds and
     PASSes); a block comment (`/* */`) anywhere in the comment group cgo reads; a build
     constraint naming `libfuzzer`; and any import of `"C"` but the exact line `import "C"`. It reads the imports as
     Go tokens (comments and literals skipped as the Go scanner skips them), so `import` and `"C"` on separate lines,
     or a grouped import whose earlier line holds `)` in a comment, is refused (c94 (g3)). Every c94 (e) and (g) case is
     refused here, and the control requires this layer's label.
  2. The Go toolchain's own parser (`fuzz/go/cgo_preamble.go`, built by the pinned go as a module of its own) then
     reads every preamble as cgo would (the import's whole doc comment group): its files must be the ones the first
     pass read, and its lines blank or such includes. It checks the spelling of each include, not where it resolves.
     Like the first pass, it groups comments by physical lines: the pinned Go parser groups comments by unadjusted
     positions (`go/parser`'s `lineFor`), so a `//line` directive cannot join comment lines that a blank line
     separates.
  3. The go command's own view (`go list -deps`, in the build's environment, before the build) must agree: no package
     may have C, C++, assembly, `.syso` or other non-Go files or `#cgo` flags, and its cgo files must be exactly the
     ones the first pass read.

  Layers 2 and 3 are shown by reds (outside the suite), each with the layers before it switched off: with the first pass off, c94 (g3) is
  refused by the parser layer; with the first pass and the parser layer off, by the go list layer. Each refused item
  is code the build would not instrument (no coverage, no comparison hooks, no sanitizer) or would build differently
  from production. This refuses some commonly vendored modules: `golang.org/x/sys` and `golang.org/x/crypto` ship
  assembly (`.s`) files, and a `testdata/` directory with such files is refused too. Such a dependency cannot be
  fuzzed through this pack. Other over-refusals, all ERROR: a `.go` file the Go parser cannot read anywhere in the
  directory (a `testdata/` fixture included), or one whose imports the first pass cannot read as Go tokens; two
  `import "C"` in one file; an import path written with escapes.
  A limit: a header that the first pass allows (`#include <name>` of a system header) may itself include further
  headers; a file in the package directory named like one of those would be read instead.
  Headers with C or C++ suffixes are refused anywhere in the directory, so this needs a system header that includes
  a name without such a suffix, and a hostile implementation.
- **The build's environment is set whole** (`env -i`), in a network namespace: `GOPROXY=off`,
  `GOTOOLCHAIN=local` (a `go.mod` asking for a newer Go fails; nothing is fetched), `GOENV=off` (no go/env
  file), `GOWORK=off` (no `go.work` from a parent directory), `GOFLAGS` empty, and `HOME`, `GOPATH`,
  `GOMODCACHE` and `GOCACHE` in the run's own directory, empty at the start. The caller's `GOFLAGS`,
  `GOPROXY`, `GOPATH`, `GOMODCACHE`, `GOCACHE`, `GOENV`, `GOWORK`, a go/env file under the caller's `HOME`,
  a planted `go.work` and the site file's other exports (`XDG_CONFIG_HOME`, `CPATH`, ...) never reach it (c150). The
  settings the go command sees (`go env`, in the build's directory and environment) are checked before the build
  (`GOEXPERIMENT` empty and the cgo flags at their defaults included; anything else is ERROR) and recorded in
  `fuzz.json` (`.go.go_env`).
- **The site file.** A `GO*` or `CGO_*` name the site file (`config/hosts.env`) exports is ERROR (c150 (f)): it would
  reach the Go runtime of every fuzz process (`GODEBUG` changes library and runtime semantics, `GOTRACEBACK=none`
  hides the panic report, `GOGC`, `GOMEMLIMIT`, `GOMAXPROCS` shift timing). The fuzz processes run with
  `GOTRACEBACK=single`, recorded (`.go.runtime_env`).
- **Dependencies** must be vendored in the implementation directory (`go mod vendor`; `vendor/` is then hashed
  with the other sources): the build reads them only from `vendor/` (`-mod=vendor`), nothing is downloaded, and
  every package compiled (`go list -deps`) must lie inside the implementation directory. A requirement replaced by a
  directory elsewhere (`replace example.com/x => ../x`) is ERROR (c94 (d)): vendor it. `go.mod` and `go.sum` must not
  change during the build. The package directories are recorded (`.go.package_dirs`).
- **What to do when Go's own step fails.** `go list failed`: run `go mod vendor` in the implementation directory, also for a
  `replace` by a directory. Go code that calls a C library of its own (its header, `#cgo` flags) is refused before the link, and there
  is no setting for it: this build does not instrument C code that Go calls. Export the part of the Go code that does not need the
  library (a PASS then speaks of that part alone), or test the C library in the C lane. A C library that only the binding calls goes into the `CMakeLists.txt`.
- **Linking.** The archive is passed to the project's CMake as `GO_IMPL_ARCHIVE` (a name `--cmake-arg`
  cannot set) and linked into the usual C++ comparison loop and its classify build. Every C name the archive
  defines binds ahead of the same name elsewhere, and libFuzzer and the sanitizer runtimes call some names whenever
  one is defined (libFuzzer calls a defined `__msan_unpoison` on every input before the target sees it). Two checks
  on the archive's defined names (`nm`), each ERROR:
  1. no libFuzzer or sanitizer name: `LLVMFuzzer*`, `__libfuzzer_*`, `__sanitizer_*`, `__sancov_*`, `__asan_*`,
     `__lsan_*`, `__msan_*`, `__tsan_*`, `__ubsan_*`, `__dfsan_*` (c94 (f) `LLVMFuzzerCustomMutator`, (f2)
     `__lsan_is_turned_off`, (f3) `__sanitizer_report_error_summary`, (f4) `__msan_unpoison`). Go's
     instrumentation only references the names it uses, so a clean archive defines none;
  2. an allowlist: every defined name is the cgo runtime's own (`_cgo_*`, `x_cgo_*`, `_cgoexp_<hash>_<export>`,
     `crosscall1`, `crosscall2`, `fatalf`, `threadentry`, `x_crosscall2_ptr`; the set the pinned Go 1.27.4 emits) or a
     function the binding declares in an `extern "C"` block of `binding.hpp` (c94 (f5)). An `//export` the binding
     does not declare, in the module or a vendored package, is refused; another Go version that adds a runtime name
     fails closed here until the list is updated.

  An `nm` failure is ERROR. The binding
  (`fuzz/binding.hpp`) and the domain classes (`fuzz/classes.hpp`) are C++, as for `--lang cpp`.
- **The record.** `fuzz.json` `go` holds the toolchain version, its tree digest, the `go.mod`/`go.sum`
  digest, the build command, the go settings, the package directories and the runtime setting; `.env.tools.go` the
  version. A PASS record without them (or with an empty digest) is not written, and CLOSE refuses one (c91b). The
  closure carries the same record. The archive's own sha256 is not recorded: it changes with the module directory's
  path, so trust rests on the tree and `go.mod`/`go.sum` digests and the source digests; `fuzz.log` shows it, marked
  informational.

**A modelling assumption: the fuzz build is not the production build.** The fuzz build sets the `libfuzzer` tag,
uses cgo (`CGO_ENABLED=1`) and targets linux/amd64. Files under `//go:build !cgo` (common in `CGO_ENABLED=0`
production builds), other platforms' files and files under other tags are not fuzzed; a file constrained to
`libfuzzer` is refused. State the production build's tags in the review note when they differ.

**How a Go failure ends the run.** A panic the Go code does not recover aborts the fuzz process: FAIL
"go panic: ...", the input kept as `crash-*` (c92 (b); a nil dereference is one, c92b (d)). A runtime fatal error
(concurrent map writes, stack overflow) is "go fatal error: ..." (c92b (b), (c)); an endless loop is HANG (c92b (a)).
Go heap growth is bounded by the RSS limit only (`malloc_limit_mb` does not see Go's allocator). A panic in a package
`init()` fails the first replay, before any input, with no reproducer. Code that ends the process itself (`os.Exit`,
`log.Fatal`) skips libFuzzer's report and reproducer: in the campaign that is ERROR, and a replay that exits 0 before
running every input is ERROR (c92c), never PASS. That replay rule (libFuzzer's INITED line, with at least as many
runs as inputs found) applies to the regression and retention replays of every language. The classification replay
(labels only) is not counted: it can only under-report classes.

**Go integers wrap silently.** Go has no overflow checks: `pos + open + q` that passes 2^64 wraps, and the
wrap variant accepts an order of 2^64 − 1 units. Only the comparison with the model shows it (c93).

On the gate host, two cores: about 30,000 executions per second (examples/risk-limit-go). Controls c91–c95, c91b,
c92b, c92c and c150 (`tests/harness_fv_controls/run_go_controls.sh`); c20b checks that runner's SKIP and required
cases. A copy without the build's own environment turns c150 red; a copy that does not build the Go code with
`-gcflags=all=-d=libfuzzer` turns
c95 red.

## Python: setup, pins and measured results

Atheris runs libFuzzer underneath, so the replay, campaign, merge, reproducers and verdicts are the
same as for C++. User-local, in a uv virtual environment:

```sh
P=$FV_ROOT/py; mkdir -p "$P/dl"; cd "$P/dl"
W=atheris-3.1.0-cp314-cp314-manylinux2014_x86_64.manylinux_2_17_x86_64.whl
curl -sSfL -o "$W" "$(curl -s https://pypi.org/pypi/atheris/3.1.0/json | python3 -I -c \
  "import json,sys; print([u['url'] for u in json.load(sys.stdin)['urls'] if u['filename'] == '$W'][0])")"
echo "315a0b5c819852b1ffe1ca72efc389c7724881f2c33e4aacb8c6bcec49bd5011  $W" | sha256sum -c
uv venv --python /usr/bin/python3 "$P/venv"
uv pip install --python "$P/venv/bin/python" --no-index "./$W"
```

This is the cp314 wheel. For Python 3.12 or 3.13, pick the matching wheel from the same PyPI JSON
and check its sha256.

The split is the same as for C++ and Rust:
- **`fuzz/python/fv_diff.py` (harness)** loads the oracle `.so` through ctypes and does the
  decoding and the step loop. It compares after every step, checks the **integer domain**, and
  writes the mismatch report with exit 86.
- **`fuzz/binding.py` (project)** declares the oracle functions and the implementation module, and
  implements `initial_state`, `make_op`, `oracle_step`, `impl_step`, `u64_values`, `same` and
  `show_*`. It must not define `TestOneInput` or call `atheris.Setup/Fuzz`; `run_fuzz.sh` refuses
  a binding that does.
- A vendored copy of the driver is pinned like the other harness files (with `fv_oracle_bytes.py`,
  which it imports for the ByteArray oracle ABI).

**Wide values: the ByteArray oracle ABI.** For states that do not fit 64-bit fields (160-bit
addresses, 256-bit words, mappings), the spec exports `@[export fv_x] def f (input : ByteArray) :
ByteArray`. The harness makes the C wrapper `fv_bytes_fv_x` for every export of that type, by its type in the compiled spec: an
abbreviation or a definition of `ByteArray` counts, and so does a subtype of it. If the argument is a subtype, such as
`{b : ByteArray // b.size = 32}`, the binding must give only inputs that meet its condition: nothing checks it, and compiled code may
rely on it. Since v0.4.7 the fuzz CMakeLists need not list
it (`lean_oracle_shared(<target>_oracle ORACLE … BYTES fv_x)`); a name there that is no such export is ERROR (control c186).
The binding declares `ORACLE_BYTES = {"fv_x": <exact output length in bytes>}` and calls
`lib.bytes_oracle.call("fv_x", data)`. Ownership is Lean's own convention for exports (Lean 4.36 allows
no borrow annotation on `@[export]`): the generated wrapper hands its freshly built input to the
function, which consumes it, and releases the result after copying it out. A result of any other
length than declared is ERROR (`diff-oracle: ORACLE ERROR`, exit 87, nothing kept), never truncated.
Control c50 checks the wrapper: no memory growth over 2 × 100,000 calls of 8 KiB, exactly one
reference consumed, the length check, and an unchanged library when no BYTES are listed.

**Memory checking and Lean's heap.** The sanitizers (ASan, UBSan, LSan) cover the implementation under
test and the harness's own buffers. Lean's runtime allocates its objects with its bundled mimalloc,
which the sanitizers do not see: a memory error on the Lean side is caught only by checks of the c50
kind (memory growth, reference counts) and by the gate's kernel and comparator checks of the spec,
not by a sanitizer report.

**Integer domain: a modelling assumption, made explicit.** Python integers are unbounded, while
the oracle's C boundary is unsigned 64-bit. The driver therefore does **not** reduce the
implementation's results mod 2^64. Every value the binding lists in `u64_values` must lie in
[0, 2^64), or the input FAILs as `domain: …`. A result that differs from the oracle only above
2^64, which a reduction would hide, is caught. Control c23 is such a result: a fill that adds
2^64. State the assumption in the project's review note.

**The source runs, not a compiled file beside it.** The campaign never reads `__pycache__` (control c183). An extension module, such as
`risk.cpython-314-x86_64-linux-gnu.so`, beside `risk.py` would run in its place, and so would a compiled `__init__` (`.so` or `.pyc`) in a
directory `risk/` there: ERROR. If that is what the project ships (Cython
and mypyc leave both files), its owner says so in the binding's `fv.toml`, with the path in the implementation directory:

```toml
[python]
shipped_modules = ["risk.cpython-314-x86_64-linux-gnu.so"]
```

It counts only if `fv.toml` is signed with the spec (`spec/coupling.pins`). The line behind the PASS, `ready_made` in fuzz.json (with the
sha256) and closure.md then name the file and the source that it stands for. The campaign compares the compiled file and gets no
coverage from it. A campaign in which only compiled modules run ends in ERROR, because libFuzzer sees no coverage: some part of the
implementation has to run as Python source. Whether the compiled file was made from the source that it stands for, the harness does
not know. A compiled module, an extension module or a `.pyc` file outside `__pycache__`, that stands for no source is named in the
same places (control c184).

Measured on the risk-limit example:
- the correct implementation PASSes at about 13,000 runs/s;
- a reduction one unit short FAILs as a mismatch in about 0.2 s;
- the 2^64 units bug FAILs as `domain: … pos = 18446744073709551616 is outside [0, 2^64)` in
  about 0.1 s.

Controls c21–c24 cover these and the driver. A copy with the domain check replaced by a
reduction mod 2^64 lets c23 PASS, which is exactly the masking the check exists to prevent.

**Classification.** Put `classes.py` next to `binding.py`. It holds `describe(k, before, op, after)`,
using the Sink of `fuzz/python/fv_sink.py`. That Sink has the C++ classes plus `arith` (the exact
result against [0, 2^64) or another width), `float_exact` (above 2^53, where `int(a / b)` and
`float(x)` round) and signed `division` (where floor and truncation differ). `classes.py` also
holds `CLASSES = [fv_class("name", lambda before, op, after: expression), ...]`, and `UNIVERSE`
for the outcome labels a reviewer should see. The labels-only replay `fuzz/python/fv_classify.py`
runs from its own wrapper. It never imports the implementation module, and the verdict driver
never loads `classes.py`. The replay hashes the bytes of `classes.py` it runs and records each
lambda's source. The report re-reads the file and must find the same sha256, names and sources.
Each `fv_class` must therefore be a literal call with a string name and a lambda. For
`--lang tron-tvm` the replay deploys the contract as the verdict run does, then uses the oracle
only. Any transaction it sends is a classification error. Its executor status and coverage files
are its own, so it never counts as the run's TRON-TVM observation.

## Java and Kotlin: setup, pins and what runs (v0.4.2)

Three archives, each checked by its sha256 before unpacking (`scripts/fetch_pinned.sh`; the URLs are
`FV_*_ARCHIVE_URL` in `config/pins.env`), installed user-local under `$FV_ROOT`, read-only, off PATH:

| Component | Archive | Archive sha256 | Directory |
|---|---|---|---|
| Jazzer v0.30.0 | `jazzer-linux-x86-64.tar.gz` (github.com/CodeIntelligenceTesting/jazzer, release v0.30.0) | `6eeaf0026d75599b07527d93b576593ce847cfca8b337a579971a5a9cdf792d0` | `$FV_ROOT/jazzer-0.30.0` (`jazzer`, `jazzer_standalone.jar`) |
| Eclipse Temurin JDK 21.0.13.1+2 | `OpenJDK21U-jdk_x64_linux_hotspot_21.0.13.1_2.tar.gz` (adoptium.net) | `bb8a93f9ae6e7a693b2b721e85dbeff26ae1a77447985a8d7afcdd9c7cf6222e` | `$FV_ROOT/jdk-21.0.13.1+2` |
| Kotlin compiler 2.4.21 | `kotlin-compiler-2.4.21.zip` (github.com/JetBrains/kotlin, release v2.4.21) | `7cc140e76daf416a0424a5557f99afd7ca89ebd463ea1101261e3e01c33e75cd` | `$FV_ROOT/kotlinc-2.4.21` (the zip's `kotlinc/`) |

```sh
. config/pins.env; D=$(mktemp -d "$FV_ROOT/dl.XXXXXX")
scripts/fetch_pinned.sh "$FV_JAZZER_ARCHIVE_URL" "$FV_JAZZER_ARCHIVE_SHA256" "$D/jazzer.tgz"
scripts/fetch_pinned.sh "$FV_JDK21_ARCHIVE_URL" "$FV_JDK21_ARCHIVE_SHA256" "$D/jdk.tgz"
scripts/fetch_pinned.sh "$FV_KOTLINC_ARCHIVE_URL" "$FV_KOTLINC_ARCHIVE_SHA256" "$D/kotlinc.zip"
Z=$FV_ROOT/jazzer-$FV_JAZZER_VERSION; J=$FV_ROOT/jdk-$FV_JDK21_VERSION; K=$FV_ROOT/kotlinc-$FV_KOTLINC_VERSION
mkdir "$Z" "$J" && tar -xzf "$D/jazzer.tgz" -C "$Z" && tar -xzf "$D/jdk.tgz" -C "$J" --strip-components=1
python3 -I -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$D/kotlinc.zip" "$D/k" \
  && mv "$D/k/kotlinc" "$K" && chmod +x "$K"/bin/*
chmod -R a-w "$Z" "$J" "$K"
for t in "$Z $FV_JAZZER_TREE_SHA256" "$J $FV_JDK21_TREE_SHA256" "$K $FV_KOTLINC_TREE_SHA256"; do
  set -- $t; [ "$(scripts/tree_digest.sh "$1")" = "$2" ] && echo "tree ok: $1" || echo "STOP: $1 differs"; done
```

`config/pins.env` pins each tree by its digest (`scripts/tree_digest.sh`): `FV_JDK21_TREE_SHA256`,
`FV_JAZZER_TREE_SHA256`, `FV_KOTLINC_TREE_SHA256`. The digest is the archive's contents, so it is the same on any
host that unpacks the same archive (on the reference host, a fresh unpack of each archive gave the installed tree's
digest). A run with another tree, or without the pins, is ERROR before anything is compiled (c100).
`FV_JDK21_HOME`, `FV_JAZZER_HOME` and `FV_KOTLINC_HOME` (config/hosts.env) relocate the directories; the digest is
taken of the physical directory.

What `run_fuzz.sh --lang jvm` does:
- builds the oracle as a shared library (`<target>_oracle`, as for Python) and the JNI bridge
  (`fuzz/jvm/fv_oracle_jni.c`) with clang against the pinned JDK's headers;
- compiles the implementation directory (`--impl-dir`, default `CMAKE_DIR/../impl`): `.kt` sources with kotlinc
  (with the `.java` ones beside them for reference), then `.java` sources with javac (`-proc:none`: no annotation
  processing); then the harness's classes (`fuzz/jvm/fv/*.java`) alone, and the project's binding (`CMAKE_DIR/*.java`,
  the class named by `[jvm] binding` in `fv.toml`) against them, each into its own directory;
- refuses (ERROR) any compiled class of the implementation or the binding in the package `fv` (the harness's) or
  `com.code_intelligence` (Jazzer's), checked on the compiled output whatever the source spelled (c100 (e), (g));
- makes the compiled classes, the JNI bridge, the oracle library and the pinned trees read-only (`chmod -R a-w`, and
  read-only mounts in every fuzz process), and digests them all; `verdict()` digests them again, and any change is
  ERROR (c100 (i), (j)). The run's own compiled files are made writable again after the verdict;
- runs Jazzer with libFuzzer's flags on the harness's loop `fv.FvDiff` (the harness's own classes are not
  instrumented; the binding and the implementation are), and the labels-only replay `fv.FvClassify` from its own
  wrapper, whose class path holds the binding and the harness but not the implementation's classes.

**The JVM's influence channels (c151).** The JVM, its launchers and Jazzer read settings from the environment:
`JAVA_TOOL_OPTIONS` and `_JAVA_OPTIONS` (every JVM, e.g. a `-javaagent`), `JDK_JAVA_OPTIONS` (the `java` launcher,
which kotlinc and Jazzer's agent attacher use), `JAVA_OPTS` (the kotlinc script and the Jazzer launcher),
`JAVA_HOME` and `JAVACMD` (which JVM runs), `CLASSPATH`, `JAVA_FUZZER_CLASSPATH` and `JAZZER_*` (Jazzer's options),
`JDK_JAVAC_OPTIONS` (javac), and the loader's `LD_*`.
With the defences below patched out, c151's markers showed `JAVA_TOOL_OPTIONS`, `_JAVA_OPTIONS`, `JDK_JAVA_OPTIONS`,
`JAVA_OPTS` and `JAVACMD` reaching a JVM process, and a site file's exported `JAVA_TOOL_OPTIONS` too; `CLASSPATH`,
`JAVA_FUZZER_CLASSPATH`, the `JAZZER_*` names tried and the planted class were not observed to take effect (the
class path is always explicit), nor was `JAVA_HOME` (every JVM tool is started by its absolute path, and kotlinc and
Jazzer get the pinned `JAVA_HOME` explicitly); they are kept out all the same. Three layers keep them out:
`run_fuzz.sh`'s clean re-exec drops the caller's; a name of the list above, or any `JAZZER_*`, `JDK_*` or `LD_*` name,
that a site file sets is ERROR; and every JVM process (javac, kotlinc, `java -version`, Jazzer and the agent
attacher it starts) runs under `env -i` with only `PATH=/usr/bin:/bin`, `HOME` (`RUN/jvm/home`, also as `user.home`),
`LC_ALL`, `TMPDIR` and the harness's own settings (and the pinned `JAVA_HOME` for kotlinc and Jazzer), so a name a
site file exports that is on no list (c151 (d)) never reaches a JVM either. Each gets an explicit class path and
starts from `RUN/jvm/cwd`, so a class or jar in the caller's
directory or next to the implementation is never on it. It runs offline. Its `/tmp` is never the host's: `RUN/tmp`
for javac and kotlinc. Each jail of the fuzz processes (a worker, a replay, the merge) has an empty `/tmp` and an
empty working directory of its own: the JVM puts its perf data and attach socket in `/tmp`, whatever `java.io.tmpdir`
says, and the attach has a trigger file in the working directory. All are named by the JVM's process number, which is
the same in every jail, and Jazzer attaches its agent through them, so two workers (`--jobs 2`) must share neither.
The heap is half of `rss_limit_mb` (`-Xmx`; Jazzer's launcher carries a default `-Xmx1800m`, and the
gate's is the one in effect: c100 (l1) reads the JVM's maximum heap), so an unbounded allocation in the heap ends as
a `java.lang.OutOfMemoryError`, and a footprint past `rss_limit_mb` below the heap limit ends as libFuzzer's RSS limit,
a FAIL either way, with a crash artifact and a `Crash_*.java` reproducer for the first. Jazzer 0.30.0 reports an
`OutOfMemoryError` or a `StackOverflowError` as its own `FuzzerSecurityIssueLow` ("Out of memory", "Stack overflow")
with the error as the cause; the verdict names that cause: `java exception: …FuzzerSecurityIssueLow: Out of memory
(…) (caused by java.lang.OutOfMemoryError)` (c100 (l1), (p)). The cause is read from that finding's stack trace, which
ends at the first line that is neither indented nor `Caused by:`. So an exception whose message spans several lines
ends it early, and then no cause is named; and a message line that itself starts with `Caused by:` (for example
`Caused by: java.lang.OutOfMemoryError`) is named as the cause, although no such error was thrown. The detail is text
only: it never decides between PASS and FAIL. libFuzzer's RSS limit reads `OOM: out-of-memory (used: NMb; limit:
LMb)`; it samples the RSS about once a second, so `used` can be well past `limit` (c100 (l2)). The
gate's `-timeout` and `-rss_limit_mb` are the ones in effect: Jazzer 0.30.0 appends no libFuzzer flag after them
(c100 (k): libFuzzer's alarm at the configured 3 s; (l2) and (n2): the RSS limit at the configured 1000 MB). A HANG
detail states the configured timeout, not the one libFuzzer applied. libFuzzer's alarm text ticks in whole seconds (a
2 s timeout also reads "working on the last Unit for 3 seconds"), so (k) reads the timeout value libFuzzer states
("and the timeout value is 3"). The JVM's
own footprint counts against `rss_limit_mb`. Measured on the v0.4.2 JVM pack (Temurin 21.0.13.1+2, Jazzer 0.30.0, the
example's correct Java implementation, every fuzz process of a run): a peak RSS of 493 MB at `-Xmx250m`
(`rss_limit_mb = 500`), 582 MB at `-Xmx500m` (`rss_limit_mb = 1000`, c100 (n1)) and 759 MB at `-Xmx1024m` (the
default 2048). A limit much below about 1000 MB therefore leaves a correct JVM implementation little or no room on the
host it was measured on; c100 (n1) prints the peak of each run at 1000 MB and is ERROR ("host too
close") at 80 % of it. `malloc_limit_mb` is recorded but has no effect
in a JVM: libFuzzer's malloc limit needs a sanitizer runtime's malloc hooks. The fuzz JVM runs with Java assertions
on (`-ea`), as the Rust build keeps debug assertions on. Jazzer's Java reproducers (`Crash_*.java`) go to
`RUN/jvm/reproducers` (c100 (d)).

**The binding** (`fuzz/jvm/fv/Binding.java`) implements `oracleFunctions` (name to number of uint64 arguments),
`initialState`, `makeOp`, `oracleStep`, `implStep`, `same`, `showState`, `showOp`, and optionally
`describe(Sink k, before, op, after)` for the edge-case classes (`fuzz/jvm/fv/Sink.java`: `field`, `size`,
`division`, `arith` and `outcome`, the same class names as the C++ and Python sinks). As hygiene, a binding or
implementation source that defines `fuzzerTestOneInput`, `fuzzerInitialize` or `fuzzerTearDown` is refused (ERROR,
c100 (c); a text check: Jazzer only ever runs `fv.FvDiff` and `fv.FvClassify`, so such a method would never run). A
mismatch writes `mismatch-<sha1>` and halts with 86, as the Python loop does (libFuzzer's exit callback turns the
process status into 77; the verdict reads the mismatch line). An exception the implementation throws (`implStep`) is
Jazzer's finding, a FAIL `java exception: …` (c100 (d)). An exception or error from the binding anywhere else
(`initialState`, `makeOp`, `oracleStep`, `same`, the `show*` methods) or from loading the binding and the oracle (a
missing library, an oracle function declared with more than 16 arguments) is the binding's or the harness's: ERROR
(`diff-oracle: ORACLE ERROR` with the cause chain, the input kept as `binding-error-<sha1>`), never a FAIL of the
implementation (c100 (h), (h2)). Two edges: an `OutOfMemoryError` or a `StackOverflowError` raised
while the binding runs between steps is rethrown and stays a FAIL, since it can be the implementation's (a leak, or
implementation code the binding reached); Jazzer reports it as above, `… Stack overflow (…) (caused by
java.lang.StackOverflowError)`, with a crash artifact and a `Crash_*.java` reproducer (c100 (p)); and the binding's own
code inside `implStep` counts as the
implementation's (a FAIL). So only `implStep` should call implementation code, and it should only convert and call.

**Threat model.** As in every language here, the binding is trusted (see the threat model of the coupling below),
and the implementation is assumed non-adversarial: it runs inside the driver's JVM, in the same unnamed module, and
could reach the driver by reflection whatever the fields' access. The refusals and the read-only mounts guard against
accidents and stray configuration, not against a hostile implementation.

**Installed read-only.** The JDK, Jazzer and kotlinc trees must be installed read-only by the user who runs the gate
(as above): each run sets them `chmod -R a-w` and refuses one that stays writable, such as a tree another user owns
with ordinary modes (`FV_*_HOME`). They stay read-only after the run; only the run's own compiled classes, bridge
and oracle are made writable again (after the verdict, or when the run is interrupted), so run directories can be
removed. The Lean runtime the oracle loads (`libleanshared.so` of the pinned Lean toolchain) and the two wrapper
scripts are digested and mounted read-only too. Every read-only input is mounted at its resolved path (an input that
cannot be resolved is ERROR) and digested there, at the start and again at the verdict, where each must still resolve
to that same path (ERROR otherwise): a symbolic link on the way, such as a relocated `FV_ROOT`'s, is not itself
read-only. Each run writes its wrappers afresh (a reused `--out` keeps nothing of
the previous run's, c100 (q)). Classes compiled into a package of the Jazzer jar (`com.code_intelligence`, `jaz`) or
into any package Jazzer never instruments are refused, like `fv`. That list (`java`, `javax`, `jdk`, `sun`, `com.sun`,
`kotlin`, `org.jetbrains`, `net.bytebuddy`, `org.jacoco`, `org.junit`, `org.mockito`, `com.azul.tooling`,
`com.google.testing.coverage`) was copied by hand from the pinned jar (its built-in exclusions and its own top-level
packages) and is tied to the Jazzer tree pin: a run with another Jazzer tree is ERROR until the list has been read
again from the new jar and its pin in `fuzz/run_fuzz.sh` moved with it (a maintenance step of every Jazzer update).

**Integers.** uint64 values travel in Java `long`s (the same 64 bits): compare them with `Long.compareUnsigned`,
divide with `Long.divideUnsigned`, print with `Long.toUnsignedString`. Java and Kotlin integer arithmetic wraps
silently (`Math.addExact` and friends are the explicit alternative), so the comparison, not the build, catches an
overflow (c99). Kotlin's `ULong` is the same 64 bits.

`fuzz.json` records `jvm`: the JDK's version and tree, Jazzer's version and tree, kotlinc's version and tree (or
null), the binding class, the digests of the compiled implementation classes, the compiled driver and binding
classes and the JNI bridge (each as observed), the JVM flags and Jazzer's flags; `env.trees` holds the tree checks (two
for a Java-only run, three with Kotlin). A PASS record must hold all of these digests, and CLOSE refuses a JVM record
without them. CLOSE carries the record into the closure (`closure.json` `fuzz.jvm`, and its pins line in `closure.md`).

Measured on the gate host (examples/risk-limit-jvm, two cores): about 100,000 executions per second once the JVM
has started (about 4 s); 200,000 executions take about 6.5 s (Java and Kotlin alike); the drift and wrap variants
FAIL after about 4,000 executions; the 64-bit equality of c101 was reached after 556,095 executions (budget
50,000,000).

Controls c96–c101 and c151 (`tests/harness_fv_controls/run_jvm_controls.sh`); the runner also prints a note on how
Jazzer behaves on the other JDK installed (Temurin 8, `jvm_min_jdk`). Not done yet: domain classes for the
classification (a JVM binding has generic classes only), `--remote` workers (`--lang cpp` only, as for every other
language).

## JavaScript: setup, pins and what runs

**CommonJS only.** The JS pack in this release supports CommonJS implementations only. ES modules (`.mjs` files, a
`package.json` with `"type": "module"`, `import`/`export` syntax reached through `require()`, and any dynamic `import()`
from the implementation, of a file or of a `data:` URL) are refused with "ES modules are not supported by the JS pack
in this release; use CommonJS", naming the file or URL.

Jazzer.js is libFuzzer inside Node.js, so the replay, campaign, merge, reproducers and verdicts are the
same as for C++. Two things are installed, both user-local and off PATH (made read-only by the steps below):

- **Node.js v24.22.3 LTS**, nodejs.org's `node-v24.22.3-linux-x64.tar.xz`, fetched by `scripts/fetch_pinned.sh`
  (the sha256 nodejs.org lists in the release's `SHASUMS256.txt`, pinned as `FV_NODE_ARCHIVE_SHA256`). The GPG
  signature of `SHASUMS256.txt` was not verified when the pin was taken: the pinned sha256 is the anchor.

  ```sh
  . config/pins.env; D=$(mktemp -d)
  scripts/fetch_pinned.sh "$FV_NODE_ARCHIVE_URL" "$FV_NODE_ARCHIVE_SHA256" "$D/node.tar.xz"
  mkdir "$FV_ROOT/node-$FV_NODE_VERSION" && tar -xJf "$D/node.tar.xz" -C "$FV_ROOT/node-$FV_NODE_VERSION" --strip-components=1
  chmod -R a-w "$FV_ROOT/node-$FV_NODE_VERSION"
  scripts/tree_digest.sh "$FV_ROOT/node-$FV_NODE_VERSION"    # must print FV_NODE_TREE_SHA256
  ```

  `FV_NODE_TREE_SHA256` is the tree digest of the archive unpacked, the same on every host; the gate host's install
  was checked against a fresh download of the pinned archive. A run with another tree is ERROR before any build.
- **The npm cache** holding Jazzer.js 4.0.0 and its dependencies (105 packages), filled once with the network:

  ```sh
  N=$FV_ROOT/node-$FV_NODE_VERSION; W=$(mktemp -d); cp fuzz/js/npm/package.json fuzz/js/npm/package-lock.json "$W/"
  (cd "$W" && env -i HOME="$W" PATH="$N/bin:/usr/bin:/bin" "$N/bin/npm" ci --ignore-scripts --cache "$FV_ROOT/npm-cache")
  chmod -R a-w "$FV_ROOT/npm-cache"    # each run copies it (and makes its copy writable for npm)
  ```

  `fuzz/js/npm/package-lock.json` is the harness's: lockfile v3 with an integrity (sha512) for every package. No
  package has an install script, and the fuzzer's native addon is prebuilt in `@jazzer.js/fuzzer` (no node-gyp).

Every `--lang js` run then installs Jazzer.js afresh, offline: `npm ci --offline --ignore-scripts` of that lock from a
per-run copy of `$FV_NPM_CACHE` (default `$FV_ROOT/npm-cache`) into `RUN/js/jz`, in a network namespace. npm checks
every tarball against the lock's integrity (control c106 (e) exercises that check of npm's own); the resulting
`node_modules` must have the tree digest `FV_JAZZERJS_NODE_MODULES_SHA256` (c106 (b)) and is then made read-only for
the campaign (`js.jazzer_tree_read_only_at_verdict` records that it still was at the verdict; c102; informational:
neither the PASS check nor CLOSE requires it). The run's Node-API bridge, oracle library and wrappers are made
read-only too (`chmod a-w`), and every fuzz process (replay, campaign, retention, merge, classification) sees them,
the Lean runtime the oracle loads (`libleanshared.so` of the pinned Lean toolchain) and the harness's JS drivers
(`fuzz/js/fv_diff.js`, `fv_input.js`, `fv_look.js`, `fv_classify.js`, `fv_sink.js`, `fv_esm_guard.js`) through read-only mounts, in a PID namespace of
its own. So an implementation that tries to write them through their paths fails (c106i). Observed on the gate
host: writes through `/proc/<ancestor>/root` were refused (EACCES), also with the PID namespace removed; the cause (the
namespace itself or the host's policy for unprivileged user namespaces) is not established, so on another host the PID namespace, which hides every process outside the sandbox, may be the
only layer. It has no red of its own. Other routes stay open to code that does it on purpose (renaming the
writable directory around a file between two processes, for example); the re-digests at the start and at the verdict
catch a change that lasts until the verdict, not one made and undone between two processes. Each of these files is made writable again when the run ends,
also when it is interrupted (TERM, INT, HUP; c102e), by its stored path and only while it is no symbolic link and lies
inside the run directory (c102f), so the run directory can be removed; a SIGKILL skips that: `chmod -R u+w` such a
run directory before removing it (`tests/lang_rehearsal.sh` does).
**What is checked again before the verdict:** the tree digests of the run's `node_modules` and of the Node.js tree,
against their pins (c106 (f), (g)); the sha256 of the bridge, the oracle, the Lean runtime, the wrappers and the
harness's JS drivers, against their digests taken before the replay (c102c names the ones that changed, c102g the Lean
runtime; a file that cannot be read when those digests are taken is ERROR at once, c102h); and the implementation and
binding files (`source_digests`). A change is ERROR. The archive itself is checked only when it is fetched (`fetch_pinned.sh`).
`fuzz.json` records the Node and npm versions, the observed digests next to their pins, the lock's sha256, the
bridge's, the oracle's, the Lean runtime's and the driver's sha256 (`js`, which the closure keeps as `fuzz.js`), and
the trees in `.env.trees`. A PASS record must carry the bridge, oracle and Lean runtime digests; CLOSE refuses a
`--lang js` record that lacks any of the tree, lock, bridge, oracle, Lean runtime and driver digests, or whose tree
digests are not their pins (c102d).

**The Node influence channel.** Node and npm read more than their command line: `NODE_OPTIONS` (code to preload,
flags), `NODE_PATH` and the global folders `$HOME/.node_modules` and `$HOME/.node_libraries` (module search),
`NODE_EXTRA_CA_CERTS`, npm's `npm_config_*` and `.npmrc` files, Jazzer.js's `JAZZER_*`, and every `node_modules`
directory and `package.json` above a module (module search, package scope, `"imports"`). The clean re-exec of
`run_fuzz.sh` already drops every non-`FV_*` variable; in addition every Node process (npm, the fuzzers, the
classification) runs under `env -i` with `HOME=RUN/js/home` (empty), `PATH`, `TMPDIR` and its own `FV_*` settings
only, and a `node_modules` or `package.json` in any directory above the implementation, the binding, the harness's
driver or the run's Jazzer.js tree is ERROR before any build. Control c152 plants `NODE_OPTIONS`, `NODE_PATH`,
`NODE_EXTRA_CA_CERTS`, `npm_config_*`, a `JAZZER_*` name, a `HOME` holding `.node_modules`, `.node_libraries` and an
`.npmrc`, a `node_modules` and a `package.json` above the implementation and the binding, and a `node_modules` above
the driver and above the Jazzer.js tree. A project's own `package.json` inside the implementation directory is
allowed and recorded with the sources (`source_digests`). Vendored `node_modules` there are limited: `source_digests`
refuses symbolic links (npm's `.bin` entries are links, so an `npm install` output is refused as it stands), and
Jazzer.js does not instrument anything under `node_modules`, so vendored code gets no coverage guidance.
Dependencies outside the implementation directory are not supported.

The split is the same as for Python:
- **`fuzz/js/fv_diff.js` (harness)** loads the oracle through `fuzz/js/fv_oracle_napi.node` (built with clang against
  the pinned Node's headers), decodes (`fuzz/js/fv_input.js`), compares after every step, checks that every value in
  `u64Values` is a **BigInt in [0, 2^64)** (a Number, or a value outside, FAILs as `domain: …`, c105), and writes
  the mismatch report with exit 86. A binding, implementation or oracle that does not load, and an oracle call the
  bridge refuses (an argument that is not a BigInt in [0, 2^64)), is ERROR (`diff-oracle: SETUP ERROR` / `ORACLE
  ERROR`, exit 88; c105 (b)), never a finding. Those lines count only with the driver's exit 88: the implementation
  runs in the same process and could print them itself (c105 (c)). The driver leaves with `_exit` through the bridge
  (as Python's `os._exit`): a normal exit inside the fuzz loop would become libFuzzer's "fuzz target exited" with its
  own status. An exit 88 keeps no input: no reproducer is written for it (the JVM driver keeps `binding-error-<sha1>`),
  so an oracle call the bridge refused is found again by replaying the run's corpus and logs.
- **`fuzz/binding.js` (project)** exports `ORACLE_FUNCS`, `IMPL_MODULE` (a file in the implementation directory),
  `initialState`, `makeOp`, `oracleStep` (`lean.call(name, ...BigInt)`), `implStep`, `u64Values`, `same`,
  `showState` and `showOp`. Jazzer.js only ever calls `fv_diff.js`'s export; as a guard against confusion,
  `run_fuzz.sh` refuses a binding or implementation file whose text visibly exports a `fuzz` function
  (`module.exports.fuzz = …`, `exports = {… fuzz …}`; c106 (c)). It is a text check, not a proof: other spellings
  pass it, and change nothing about what Jazzer.js calls.
- An exception the implementation throws FAILs as `js exception: …` (Jazzer.js's "Uncaught Exception", c106 (d));
  `fuzz/worker/merge.py` counts that line as a failure too (c105 (d)). So does an exception the binding's own code
  throws while an input runs (`initialState`, `makeOp`, `oracleStep` outside `lean.call`, `implStep`, `u64Values`,
  `same`, `showState`, `showOp`): nothing tells it from the implementation's, so it is blamed on the implementation, a
  FAIL (the JVM pack makes the binding's own errors ERROR). Keep the binding to converting and calling. A Jazzer.js bug
  detector's report FAILs as `js finding: …`. The wrapper passes libFuzzer's `-timeout` to Jazzer.js as its own
  `--timeout` too: Jazzer.js otherwise appends `-timeout=5` after the harness's flags (c106h: a 4.5 s input with
  `timeout = 2` is a HANG; libFuzzer's alarm ticks every 2 s there, so every stall of 4.5 s is caught).

**Numbers.** A JavaScript Number is a double: exact only up to 2^53. `examples/risk-limit-js/impl-number` is the
correct check written with Numbers; it FAILs, as a mismatch, or as `domain:` where 2^64 - 1 rounds to 2^64 (c104).
Bitwise operators on Numbers work on 32 bits. Write 64-bit quantities as BigInt.

**Classification.** Put `classes.js` next to `binding.js`: `describe(k, before, op, after)` with the Sink of
`fuzz/js/fv_sink.js` (the C++ classes plus `arith` and `float_exact`, above 2^53, where a Number rounds),
`CLASSES = [fv_class("name", (before, op, after) => expression), ...]` (`const { fv_class } = require("fv_sink")`)
and `UNIVERSE`. Each `fv_class` must be a literal call with a double-quoted name and an arrow function whose body is
one expression. The labels-only replay `fuzz/js/fv_classify.js` runs from its own wrapper, never requires the
implementation, hashes the bytes of `classes.js` it compiles and records each expression; the report re-reads the
file and must find the same sha256, names and expressions. The class-guided retention pass runs as for Python.

**CommonJS only, and only code Jazzer.js instruments.** The implementation is loaded with `require()` and instrumented
by Jazzer.js's CommonJS hook. Code the fuzzer does not instrument gets no coverage guidance, and a campaign over it
would PASS without saying so (every input still runs through the comparison: this is a coverage gap, not a verdict
gap). So these are refused (ERROR, c107b):
- an implementation or binding directory whose physical path contains `node_modules` anywhere, also as part of a
  name, and any entry inside them whose name contains it, other than a directory named exactly `node_modules`
  (Jazzer.js 4.0.0 excludes every file whose path contains that text: a substring test in its instrumentor), or the whole path of
  the harness's own `fuzz/js/fv_look.js`, which is left out in the same way;
- native addons (`.node`) and TypeScript files (`.ts`, `.mts`, `.cts`);
- ES modules (see "CommonJS only" above): `.mjs` files and a `package.json` whose `"type"` is `"module"` (or that does
  not read as a JSON object), before any build; at run time, Node runs with `--no-require-module`, so an ES module
  reached through `require()` (a `.js` file with `import`/`export` syntax, one that exports a `"module.exports"` name,
  an ES helper a CommonJS file requires, also one first required while an input runs) does not load and is refused
  with the same text, an ERROR, never a finding; and with the harness's preload `fuzz/js/fv_esm_guard.js`
  (`--require`, through `module.registerHooks`), which refuses any dynamic `import()` that does not come from the run's
  Jazzer.js tree, any URL that is not a `file:` or `node:` URL (a `data:` URL), and any module whose format is an ES
  module or WebAssembly outside that tree;
- `.cjs` files, refused as not verified;
- at load, too: `fv_diff.js` checks, positively, the functions exported by every module loaded from the implementation
  directory by then (outside vendored `node_modules`): the export itself, the own properties of the export and of its
  prototype chain (a class instance's methods), an exported class's prototype methods, and a bound function's target.
  Each one is located through Node's inspector. A function defined in the implementation directory must carry
  Jazzer.js's coverage counter in its compiled text, every one of them, not only one per module (an arrow function with
  an expression body carries none and is exempt, whatever its parameter list holds). A class is checked through its
  methods, not its own text, so an empty `class E extends Error {}` passes. A function compiled at run time (`eval`,
  `new Function`, the `vm` module) is refused, and so is an exported Proxy (export the plain function). A function
  defined elsewhere is not checked: a vendored package's wrapper (such as a memoizer), and a Node.js builtin, native
  or written in JavaScript (an `EventEmitter` or stream subclass's inherited methods, a re-exported `util` function, a
  `util.promisify` result). At least one exported function of the implementation must be checked this way. An error
  thrown while an input runs that is a SyntaxError naming `import` or `export` is taken as an ES module reached
  through `require()` and is ERROR, also when the implementation's own code throws it (`JSON.parse`, `new RegExp`):
  conservative, since an ERROR never passes.
These are searched in the implementation and binding directories outside vendored `node_modules` directories.
**Coverage limits (accepted, not detected):** code in vendored `node_modules` (not instrumented); code compiled at run
time by `eval`, `new Function` or the `vm` module and not exported (called from an exported function instead), or
given an absolute file name outside the implementation directory or a `node:` file name (it reads as code defined
elsewhere, or as a builtin); a class whose only code is its constructor, in an implementation file Jazzer.js did not
instrument (a class is exempt by its own text, and its constructor is not walked as a method); the target of
a vendored wrapper (a memoized function); WebAssembly instantiated from bytes; a native library loaded with
`process.dlopen`, or through `Module._extensions[".node"]`, from a file not named `.node`; code run in
`worker_threads` or in child processes; an implementation that installs its own require hook (`Module._extensions`,
`Module.prototype._compile`) or its own module hooks (`module.registerHooks` with `shortCircuit`, `module.register`),
which run before the harness's preload; and CommonJS modules first required after `fv_diff.js` has loaded the
implementation (they are instrumented through the hook, but not checked).

**TypeScript.** The harness does not compile TypeScript: no TypeScript compiler is installed or pinned, and `.ts`
files in the implementation directory are refused (Node 24 could load them by stripping types, outside what is
verified here); `.d.ts` declaration files, which Node never runs, are allowed. A TypeScript implementation is coupled through its compiled JavaScript (`tsc` output with
`"module": "commonjs"`, in the implementation directory, where `source_digests` records it); keep the `.ts` sources
outside it: they are then outside what the campaign records. Running
TypeScript directly would need a pinned compiler in the per-run npm install (another lock entry and its integrity),
the compile step inside the network namespace, and the `.ts` sources and the compiler's output both recorded.

**Threat model.** As in every language here, the binding is trusted (see the threat model of the coupling below), and
the implementation is assumed non-adversarial: it runs inside the driver's Node process, next to `fv_diff.js`. From
there it can reach the binding and the driver through `require.cache` (for example to replace `same`), and the bridge
through `FV_ORACLE_NAPI`, including the bridge's `exit`: a deliberate exit 88 with forged ERROR lines stays possible.
It can also register module hooks of its own that answer before the harness's preload (`module.registerHooks` with
`shortCircuit`), and so load an ES module on purpose. The exit-88 rule, the own-target text check, the refusals, the
preload, the positive check, the read-only files and mounts and the re-digests guard against accidents and stray
configuration, not against a hostile implementation.

Controls c102–c107 (c102b: a write into the Jazzer.js tree before the verdict, hook `FV_TEST_HOOK_JS_TREE_EDIT`;
c102c: the bridge, oracle and wrappers, hook `FV_TEST_HOOK_JS_RUN_EDIT`; c102d: CLOSE's js record check; c102e: an
interrupted run; c102f: the restore never through a link; c102g: the Lean runtime changed; c102h: a file unreadable at
the start digests, hook `FV_TEST_HOOK_JS_DIGEST_UNREADABLE`; c106h: the timeout; c106i: the read-only mounts and the
PID namespace; c107b: the uninstrumented code refused) and c152 (`tests/harness_fv_controls/run_js_controls.sh`); `tests/lang_rehearsal.sh js`
takes the example through `formal_task.py` (CLOSED, and CPP_BUGFIX for the drift).

## Threat model of the coupling: the binding is trusted

In every language the **binding is trusted and must be human-reviewed**. The binding implements
`oracle_step` and `impl_step`, so it can always defeat the comparison: by calling the wrong
function, by comparing the wrong fields, or, in Python or JavaScript, by monkeypatching the driver at run time.

The implementation under test is assumed non-adversarial as well: in C++, Rust, Python, Java/Kotlin and JavaScript it
runs inside the fuzzer's process, next to the harness's loop; a Solidity contract runs in the in-process EVM there too
(a TRON-TVM or TON-TVM contract runs on the reference executor instead, as a separate process or a library). What the
harness does defend is the oracle's files and the fuzz binary, once each is made, against the project's later build steps (above). Code linked
into the fuzz process can still choose which code the oracle's names reach: its own definitions of those names, a
`--wrap` or `--defsym` from a library's usage requirements, a linker or response file of its own, or a change to memory
at run time. No check of the link closes that; only an oracle in a separate process would.

The harness-owned driver (`diff_oracle_template.cpp`, `fuzz/rust/fv_diff.rs`,
`fuzz/python/fv_diff.py`, `fuzz/jvm/fv/FvDiff.java`, `fuzz/js/fv_diff.js`), the vendored-file pins and the run-time guards protect the **loop and
the verdict mechanics** against:
- accidental weakening;
- the environment (`FV_CLASSIFY*`, `CARGO_PROFILE_*`);
- project configuration (`fv.toml` limits, Cargo profiles);
- a project shipping its own loop.

They do **not** protect against a hostile binding. Therefore every project's REVIEW-NOTE must show
its binding: the binding header or module, its `initial_state` (which inputs count as
admissible), and the exact fields compared.

**Go runs in the same process.** The Go implementation is linked into the fuzz process (the C++ binding, the
comparison loop and the oracle share its address space). Go code can therefore call the oracle's exported C
functions through cgo, write through `unsafe` pointers into the loop's memory, leave goroutines running between steps
(a panic in one is blamed on whatever input is current), and end the process with `os.Exit`. The checks above
(refused sources, the archive's symbols, the replay counts) guard against accidents; they do not make the comparison
safe against a hostile implementation, which is reviewed like the binding.

## What `same` may not decide alone

The binding's `same` says whether the oracle's state and the implementation's are equal, and it must be bit-exact. It compares with
the `==` of the types it is given. If such a type is the implementation's (`using State = risk::State`, an `int` subclass, a Rust
struct with its own `PartialEq`) and its `==` is loose, for example an amount with a tolerance, `same` calls two different states
equal. The implementation is not signed, so nobody would see it. Up to v0.4.7 such a campaign passed. Since v0.4.8 the driver
looks itself where `same` says "equal" (controls c188 to c191):

| Language | In the search, at every step | In the replay, besides |
|---|---|---|
| C++, C, Go | The bytes of the two states, if they can be copied as bytes, until they differ for the first time. A `State` that is a `std::vector`, `std::array` or `std::basic_string` of integers: its elements. Another state with memory on the heap: nothing | The text of `print_state`, if the bytes differ or cannot be compared |
| Rust, EVM | The bytes of the two values, until they differ for the first time | The text of `show_state`, if the bytes differ |
| JVM | Arrays of `long`, `int`, `byte` and `boolean` and plain values of the JDK, by value. Another state: nothing | The text of `showState` for another state |
| Python (also TRON-TVM and TON-TVM) | The values themselves: numbers, texts, lists, sets, dicts, `Decimal` and dates, a subclass of these by its value and its attributes, objects field by field | The two lists of `u64_values` |
| JavaScript | The values themselves: primitives, objects, arrays, `Map`, `Set`, typed arrays, dates | The two lists of `u64Values` |

In Python and JavaScript a state made of objects costs time at every step: a campaign took 3 to 5 times as long in our example, whose
step costs almost nothing; a larger state costs more. The way out is a state of plain numbers (18 to 20 % longer in Python, 15 to
22 % in JavaScript).

**The search looks only with what the fuzzer cannot see; the replay looks with everything.** libFuzzer keeps inputs for what they do
in your binding and in the implementation, so a call of `print_state` in the search would guide it, and it would find less (control
c191). `fuzz/run_fuzz.sh` therefore replays the inputs once more: the corpus before the campaign, and after it the new inputs, those
that the class-guided retention kept, and in C++, C, Go, Rust and EVM the first input of each process (at most 64) whose two states
had other bytes. What only the replay compares is compared for these inputs, not for every input of the campaign. `fuzz.json` and
`closure.md` say so where a state was compared by its text, with the number of inputs, each content counted once; a line behind the
PASS says it in short. Also behind the PASS: in C++, C, Go, Rust, EVM and the JVM the inputs that were not reached in the 10 minutes
that all looks of one replay may take (the other languages have no such limit), and what was lost between the search and the replay
(an input whose bytes did not differ again, one that could not be written, those above 64).

In Rust and EVM the fuzzer sees two tests of the driver for each input, one before the steps and one after them, and the search laid
out otherwise than on v0.4.7: the driver has a second step loop for the replay, so the compiler may leave functions of the binding
and of the implementation outside the first one. With a state that is a `Vec` that added 4 counted places to 92; the inputs that the
fuzzer keeps were the same, and with 40 seeds it found a planted fault as often as v0.4.7, in 0.77 times the inputs in the median,
which may be chance (control c191).

A difference is an ERROR, no finding of the implementation: "`same` must be bit-exact, and calls two states equal that have pos=5
and pos=6". Either a type has a loose equality, or `same` leaves a field out, or the state holds storage that is not in use
(elements behind a count, a cache) and prints it. The remedy is a state of the binding's own that holds plain values, with a
conversion in `impl_step`, and without what does not count. The ERROR does not say which side is wrong: once the binding has such a
state, the campaign says FAIL if the implementation really differs. The input is kept as `artifacts/binding-error-<hash>` in the
output directory (JavaScript keeps none).

**A difference that neither `same` nor `print_state` / `show_state` / `showState` shows is not found; the run only says that the text
was compared.** So print every field of the state. In Python and JavaScript the text is not compared: there, a value that an object
keeps outside its fields (in a table beside the class) is not found unless `u64_values` / `u64Values` lists it, and if the object has
another field the run does not say so. The lists are compared in the replay only, which a PASS does not say.

What the driver cannot decide rests on `same` alone. The run says so behind the PASS, with the place, and so do `fuzz.json`
(`same_alone`) and `closure.md`:

- two texts that differ only in the order of their words (an unordered container, or two values exchanged; both texts are in the log),
  in blanks, in the sign of a zero or a NaN, in zeros at a number's end, or in an address (an identity hash in the JVM);
- a text that is no function of the state (a counter, a time): asked twice about the oracle's state, it says two things;
- a `print_state` that writes nothing, or to something else than the file it is given, and bytes that are no padding and that the text
  does not show;
- in Python and JavaScript: two objects of different classes, functions, `0.0` against `-0.0`, `5` against `5.0`, a class written in
  C, private fields (`#x`, or the `WeakMap` that a compiler makes of one), an object of a class without any field, a getter, a Proxy,
  and what lies too deep to follow;
- a large state: after 4 MiB of text, 2 s of the look's own time or 200,000 values in one input the later steps are not looked at.

That a state was compared by its text is no weakness of the binding: every state with memory on the heap is compared so.

One object, or one pointer, on both sides counts as equal: if both steps write into it, each sees the last writer.

The driver asks for these texts in campaigns that pass, too, first for the oracle's state, then for the one that the implementation
returned. If `print_state`, `show_state` or `showState` throws there, that is an ERROR, not a finding, and it says which of the two
states was printed. So it is in C++, C, Go, Rust and EVM if a sanitizer, `abort()` or the time limit ends the process there (control
c190). **If it was the implementation's state, the fault may be the implementation's:** `impl_step` may have left a pointer into freed
memory or a value out of range, and the text is only the first to touch it. Read the report before you change the binding. The
replays that ask for texts run inputs which the same binary has passed without them. So they look for no leaks, and they give an input
twice its time and 10 s more. Memory or time that is used up there all the same is an ERROR; a mismatch stays a FAIL. A fuzz binary that
you start by hand does not ask for texts or lists, unless `FV_LOOK_MARK` names a file.

A project may vendor an older driver, which does not look: `diff_oracle_template.cpp` in C++, C and Go, `fv_diff.rs` in Rust and EVM.
Such a campaign runs as before, and the run says in the same three places that every value rests on `same` alone, with the commit of
that driver. In Rust and EVM `run_fuzz.sh` gives the build the harness's driver (`FV_DIFF_RS`), and the examples' `build.rs` takes it;
an older copy runs only if a `build.rs` or target includes it by its path. Python, the JVM and JavaScript always run the harness's own
driver.

## The binding under the spec owner's signature

Since the binding can defeat the comparison, the spec owner can sign it with the spec: the locked project carries
`spec/coupling.pins`, with a section for each binding of that spec (one spec may serve several languages). A section names
every file of the fuzz directory by sha256 (the binding, the classes, `fv.toml`, `CMakeLists.txt`, Cargo files, named seeds)
and every `--cmake-arg`. An implementation directory may contain the fuzz directory (`--impl-dir PROJECT`, `PROJECT/fuzz`):
the fuzz directory is signed all the same. If it lies inside the fuzz directory, its files are not part of the section.
Corpus files named by the hash of their content are left out, since the campaign writes them.

1. Read the binding. The signature says that these files are the ones you read. `scripts/oracle_mutants.py` shows which
   changed rules of the model a campaign with this binding notices (`docs/USAGE.md`, "Can the campaign see a wrong rule?").
2. Print the section on the gate host and put it in the file (one section after another):
   `scripts/coupling_pins.sh --lang cpp --target diff_x --fuzz-dir DIR`, with each `--cmake-arg` the campaign gets.
3. Lock and sign the spec as usual (`scripts/spec_lock.sh`), then run AUDIT again: the lock has changed.

| The locked `spec/coupling.pins` | COUPLE | CLOSE |
|---|---|---|
| has a section for this binding, and all of it matches | runs | closes; `closure.json` `binding_signature.state` is `signed` |
| has a section that differs: a file or a `--cmake-arg` changed, added or missing | BLOCKED before the project's build (TON-TVM compiles the contract first: its code hash is one of the pinned facts) | BLOCKED, whatever reason is given |
| has no section for this binding, or the spec has no such file | runs | exit 11, the task stays in CLOSE; `--unsigned-binding REASON` closes it. No reason is needed if the spec lock itself lists every file of the fuzz directory |
| is a TON-TVM file from before v0.4.3, without sections | its pins are checked as before | the same exit 11; the message names the files it does not cover |

The reason is a person's decision. `closure.json` records it (`unsigned_binding`), and `closure.md` says above its title that
the binding is not signed, or only partly. It is separate from `--reduced-coverage`: a task with both gaps needs both
reasons. A signed TON-TVM spec with no pins for its binding is BLOCKED, as before (controls c174, c146, c78).

**What it does not cover.** A bad binding that the owner signs. The implementation: it is recorded, not signed. A file
included from outside the fuzz directory. A CMake definition from the site's own `FV_CMAKE_ARGS` may be left out of the
section; the binding then counts as partly signed.

## Code that exists only in the fuzz build is refused

A fuzz build sets names that a release build does not. Code under such a name would be fuzzed and never shipped, or
shipped and never fuzzed. `fuzz/check_fuzz_only.py` refuses it before any input runs (verdict ERROR, with file, line, name
and reason; control c175): the fuzz directory and a Rust implementation before the build, a C or C++ implementation after
the build. Go has had its own check for the `libfuzzer` build tag (control c94). This check and the expansion below catch such code
written in good faith or as a shortcut, not code written to evade them.

**In C and C++, only what the build read is judged.** An implementation directory may hold a whole source tree, of which the
fuzz build compiles a part; a sanitizer test in another component's tests is no reason to refuse the run. "Read" means: the source of
every kept compile command, whatever its suffix, and judged by the C rules (a `.s` file compiled as C or C++ through `-x`
or `--language` is expanded like any other; a real assembly file, assembled without preprocessing, is listed and its words
are judged, while its line markers, which the assembler reads as comments, are not, unless a C or C++ unit's preprocessing
also read it; every file that such preprocessing read is judged by the C rules, line markers included, whatever its suffix); every file that the harness's own preprocessing
of those commands read (the expansion below, with `-MD`, in both expansions); and every file that CMake read while it
configured (its own list, `CMakeFiles/Makefile.cmake`). It is wider than the build where `__has_include` only tests a file.
A finding in any other file of the implementation directory is not refused; fuzz.json lists it under
`fuzz_only.not_compiled`, and the receipt (closure.json and a line of closure.md) carries it.

The lists that the configure step writes (the compile commands, CMake's list and the fuzz target's link line,
`CMakeFiles/<target>.dir/link.txt`) are copied, outside the build jail, right after the configure step into the run's
`kept/` directory, which every later jail binds read-only: the build cannot change them. **The harness links the fuzz target
itself**: after the build, in a jail of its own (no process of the build is left, and the run directory is read-only but for
its `link/` directory), it runs the kept link line with its own output and its own linker dependency file. That binary is the
one the campaign, the replays and the retention run (fuzz.json `link`: `relinked`, `binary_sha256`); the labels-only classify
binary stays as built. More than one link line, or more than one `link.d`, of the fuzz target is ERROR. After the build the
lists it used are compared with the kept ones: a build that configured again with different results (CMake re-runs the
configure step when a configure dependency is newer than the build) is ERROR.

Every file counts as read, and `fuzz_only.every_file_read` says why, if the harness cannot link the target (the link line is
not one plain command, or the configured build has none, or it names `$ORIGIN`, which resolves from where the output lies,
or it fails where the harness links it: a linker without `--dependency-file`, an option that writes beside the build, which
is read-only then; the build's own binary then runs, and fuzz.json says so; for Go this is ERROR), or if
its link took, from the run directory (all of it writable during the build), the corpus or the implementation, fuzz and
build directories, an object, an archive member or any other file that no kept compile command made (for example an object
that a custom command compiles, wherever it writes it), except the oracle's archive under the oracle project's `.lake`; or
if CMake's list is missing. Files outside those directories (the toolchain, the sysroot, the Lean runtime, the directories a
CMake definition names) are not the project's own. The fuzz directory is always read whole.

**Libraries and objects that were not built here (C, C++, Go).** A target may link a library that lay ready in the project. The campaign
then compares what is in the library, and a source beside it can say something else. The harness reads its own link's list
of inputs: each one that no kept compile command made is named in a line behind the PASS, in `ready_made` of fuzz.json (where it lies,
its kind and sha256) and in closure.md. Left out are the oracle, the harness's Go archive, and the libraries of the system (`/lib*`,
`/usr/lib*`), of the sysroot, of clang and of Lean. If one lies in the implementation's, the binding's or the build directory (a step
of the build may have copied or made it), CLOSE asks for `--reduced-coverage REASON`. A library elsewhere is only named (controls c184, c108 (h)).

| Read in | Refused outside comments |
|---|---|
| C and C++ implementations (the files the build read, below); the C++ binding of the C++ and Go lanes; CMake files | `__has_feature` of a sanitizer (also spelled `__address_sanitizer__`), `__SANITIZE_*`, `FUZZING_BUILD_MODE_*`, and the harness's own `FV_CLASSIFY_BUILD`, `FV_CLASSES_HEADER`, `DIFF_ORACLE_BINDING` |
| Rust implementations; the Rust binding of the Rust and EVM lanes; `build.rs`; Cargo files and `.cargo/config` | `fuzzing`, `sanitize`, `debug_assertions`, `overflow_checks`, `ub_checks` and `fv_classify` in `cfg`, `cfg!`, `cfg_attr`, `--cfg` and `rustc-cfg=`; `CARGO_CFG_` of one of them; `RUSTFLAGS` |

A Go implementation is not read by this check. `fuzz/go/check_sources.py` reads its whole directory before the build and
refuses C, C++ and assembly sources, C code in a cgo preamble, and a build constraint that names `libfuzzer` (control c94).

**Honest code that this refuses.** Two common patterns are refused, by design:
- a C or C++ allocator or arena that wraps AddressSanitizer's poisoning in `#if __has_feature(address_sanitizer)` or
  `#ifdef __SANITIZE_ADDRESS__`;
- a crate that supports fuzzing with `#[cfg_attr(fuzzing, derive(Arbitrary))]`.

There is no exception for them. Move such code out of the implementation directory (in C and C++, into a file that the fuzz
build does not compile), or remove it for the campaign.

Which files are read: every C, C++, Rust, TOML and CMake file of the implementation and fuzz directories (in C and C++, of
the implementation, only those the build read, above). Any other file (a CI workflow, a Makefile, a document) only when a
file read names it: then by the rules of words in the table, except `RUSTFLAGS`, `--cfg`, `rustc-cfg=` and `CARGO_CFG_`, which
only Rust sources, TOML files and cargo's configuration hand to the build. A file under a `.git` directory is read only when
a file read names it, like any other file that is not a source.

- An explicit `cfg(debug_assertions)` is refused because the fuzz build has it on and a release build does not: the
  release would run the other branch. `debug_assert!` is allowed.
- One exception: a build script may declare `rustc-check-cfg=cfg(fv_classify)`.
- C and C++ are searched twice, the second time with their comments. A comment may name `address_sanitizer`, but a comment
  that quotes the whole directive, such as `// #if __has_feature(address_sanitizer)`, is refused: reword it.
- Also refused, because the compiler and the check could read the file differently: a `<...>` header name that holds a comment
  mark, a quote or a backslash, and the trigraph `??/`.
- Also refused in C and C++: a GNU line marker (`# 1 "file"`), which could hide code from the second check. `#line` is allowed.
- Also refused: code that names a corpus input. The check does not read corpus files that are named by the SHA-1 of their
  content.
- A file that a C or Rust file names is read by that language's rules too, whatever its suffix.

**No C name on both sides** (`fuzz/check_names.py`, control c180; every lane that has native code). The oracle and the
implementation are called as C functions of one program. If both define one name, the build can succeed and use one function for both calls, and
the campaign would compare it with itself. The same happens when the implementation's own header redirects the binding's call,
or when the oracle supplies a function that the implementation calls and its link lacks. In the cpp and go lanes, after the harness's link and before any input runs, each
of these is ERROR:
- a name that the oracle's archives define (as `nm` lists them, weak ones included) and another file of the link too: the
  linker's own list of its inputs, and every library the loader maps with the binary. Lean's own files are left out: the
  gate's stage `spec_code` compares the exports with them;
- an exported name that the linker meets anywhere but in the oracle's archives (`--trace-symbol`);
- an exported name that a C or C++ source of the link defines, itself or in a header, read from the compiler's output before
  any optimisation: an inline function that is put into its callers leaves no name in the object. A function local to its
  file (`static`) counts only where the binding is compiled;
- a use of an exported name anywhere but in the oracle and the binding: in an object or library of the link (the linker's
  trace), or in a header of the implementation that the binding includes (the compiler's output says which file each function
  stands in);
- an exported name that the binding's files use but the fuzz target does not, under that name: a macro, an asm label or a
  pragma may have redirected the call. The same if a macro of the binding may put the name together (`##`): write the name out
  if it is refused. A name that is only declared is no finding. A binding that calls no export at all is refused. This is
  asked for each file of the binding by itself, and a function of its headers, static or not, must use the same exports in every
  source that compiles it, so a redirect that takes the calls of one file and leaves another's is refused too. For this question a
  name behind `.`, `->` or `SCOPE::` is another one; a variable or a field of its own that a file declares under an export's name is not told from a use;
- on the link line, what renames or defines a symbol or lets two definitions pass: `--wrap`, `--defsym`, `-z muldefs`,
  `--allow-multiple-definition`, a linker script, `--just-symbols`; also options read from a file, `-flto` and a linker given
  by its path.

What cannot be read is ERROR too. fuzz.json `c_names` records how much was compared. If the harness could not link the
target, every object, archive and library under the build, implementation and fuzz directories is compared instead, and those
that the link line names; there is no linker's trace then, and files for another machine are skipped and listed (`skipped`).
`not_used` lists the exports that the binding does not use. Not seen: a library that the implementation opens while it runs
(`dlopen`), a library that only a remote worker's host has, a redirect that takes some of the uses of an export in one file
of the binding and not all: a C++ overload, a macro that is defined between two uses, or, beside a table of functions inside a
function, a header's use (the table has no file of its own in the compiler's output); an export that one file declares in a namespace
and calls by that name, if it is redirected there and used in another file; and a call of an export
in a header that the implementation generates into the build directory, which counts as the binding's. A C++ function that is
not declared `extern "C"` has no C name and is never refused. The remedy for a shared name is a prefix for the spec's
exports that the implementation does not use; the ERROR says what to do about each finding.

Paths are read from the lists of the compiler, the linker and the loader. A line of the loader's list that names no library
by its full path is ERROR (a library without a SONAME, linked by a relative path). clang and lld write a backslash in a path
as `/`, so a file of the project with one in its path is ERROR if such a list names it; so is a file of lld's list that is not there.

In the rust and evm lanes the same program is the linker of the fuzz target (rustc's `-C linker`; it runs the linker that
cargo would have run) and compares while rustc's object files are still there: the names, the linker's trace, the link line
and the loader's list. A `#[no_mangle]` function of the implementation with a name of the oracle is refused so, and an
implementation that declares one in an `extern` block, whose calls the oracle would serve. The harness
turns link-time optimisation off for this build (`CARGO_PROFILE_RELEASE_LTO=off`, over what `Cargo.toml` says), because it
could put one side's function into the other's caller and drop its name; if it is on all the same, the build is refused. The
classify build has the same switch, since it may not link with it.

Python, TRON-TVM, TON-TVM, Java/Kotlin and JavaScript open the oracle's shared library while they run, closed to the rest of
the process, and look its functions up in it. There, at load, every function that the binding names must lie in the
oracle's own file, and the process must not have another definition of the name in its global scope; else ERROR. The oracle's
calls of its own functions, also of those that the binding does not name, are bound inside its library when it is linked
(`-Bsymbolic-functions`); the harness reads the library after the link and stops if one is left
for the loader to look up. An exported definition without parameters is a variable in C, which that option does not bind: it is
refused there. If the binding does not use it, drop its `@[export]`; else give it a `Unit` parameter, for which the binding
passes 1, Lean's `()` (not 0, which can crash the oracle).

**Which modules the oracle starts** (control c186). A Lean module computes some of its constants when it starts. If nothing starts
it, they are 0, and nothing says so. The project's `CMakeLists.txt` names the modules to start (`INIT_MODULES`). Up to and including v0.4.6 a name of
another module of the spec, such as the model's, went through: with a constant of that kind in the oracle's module, or in one that it imports, a right
implementation could FAIL and a wrong one PASS.
- **The languages that load the oracle as a library** no longer use that name. The harness links the library itself
  (`fuzz/oracle_shared.py`), asks its own archives for every export, and starts the modules in which the exports stand. The library
  is started once before the campaign, and a module that does not start is ERROR with its name. The library that the project's
  `CMakeLists.txt` describes is still built and compared: a function in it that is no export of the spec is ERROR, since C code of
  the project belongs to the binding or the implementation. The library holds every `lean_lib` of the project, whichever one
  `LEAN_LIB` names. So two modules that export one C name are ERROR, with both names: the linker would take one of them. Two
  `lean_lib` whose modules with exports, or what these import, define one Lean name are ERROR too (not the theorem names that
  `Challenge` and `Solution` share: the solution is no part of the oracle). Two contracts, or two versions of one, in one project
  need names of their own.
- **C, C++ and Go** link the oracle into the fuzz target as the project configures it. There the check of C names asks whether
  `fv_oracle_init` starts the module of each export that the binding calls. If one is left out, the message names the
  module to put under `INIT_MODULES` (if its name has a hyphen, a letter outside ASCII or a part that begins with a digit, put a
  module there that imports it). A module whose exports the binding does not call is not asked for, nor is a `lean_lib` that the
  target does not link.
- **Go** has a check of the same kind for the implementation: the linker must take every C name that Go's archive defines from the
  archive that the harness built. A C library of the project that defines the function first is ERROR. So is a target that the
  harness cannot link itself, since that question then has no answer: the link has to be one plain command that does not name
  `$ORIGIN`. Vendored modules, a `replace` by a directory (vendored), build tags, `net` and `os/user`, a C library of the system,
  and a static, shared or ready-made C library that the binding calls all link.

**The compiler is asked too** (`fuzz/check_expansion.py`, control c177). A check of words cannot see a name that a macro makes. So
each source is expanded twice: as the fuzz build does, and with the same command minus the sanitizers and the coverage; in
Rust minus the fuzzing cfgs, in C and C++ minus the harness's own `-D` names. Any difference in the project's own code is
ERROR, after the build and before the campaign.

The template's unit needs `DIFF_ORACLE_BINDING` to include the binding. On its release side the name points at a two-line
header of the harness's own, which undefines the name and then includes the binding by the very same spelling (the
template's directory is searched for a quoted name, as it is from the template). The binding and the files it includes keep
the same `__FILE__` in both expansions and see the name undefined, as a release build would: any line that expands the name,
makes it by token pasting, or tests whether it is defined, differs. A template that uses the name after the include fails to
expand on the release side, which is ERROR.

| Lane | What is expanded | What is compared |
|---|---|---|
| C++ and Go | every C and C++ source whose object the build made, with the compile command that CMake configured | the lines of files in the implementation, fuzz and build directories, except the vendored harness files |
| Rust and EVM | every crate whose main source lies in the implementation or fuzz directory, with the arguments cargo gives | the whole crate |

**The programs of a Rust or EVM build** are the pinned toolchain's, whatever the project's files name (control c177 (r)
to (ze); but see the limit on build scripts below). Both checks above run inside a program that cargo starts, and
cargo's configuration can name others. For the fuzz build and the classify build the harness sets what cargo puts before
those files: the toolchain by its path (a `rust-toolchain` file is not followed), `rustc`, no other compiler wrapper,
`cc` as the linker, and its own `RUSTFLAGS`. A `.cargo/config*` that cargo would read, in the fuzz directory or above
it, is ERROR before the build if it holds a key that no variable overrides: `include`, `alias.fuzz`, or in `[env]` one
of `PATH`, `LD_*`, `LIBRARY_PATH`, `GCC_EXEC_PREFIX`, `COMPILER_PATH` and `FV_*`, and a profile's `rustflags`, in a
configuration file or in `Cargo.toml` there or above it or in the workspace root that its `package.workspace` names, and
the switches that allow them (`cargo-features = ["profile-rustflags"]`, `[unstable] profile-rustflags`). The compiler
wrapper also refuses rustc's arguments that name a code generator (`-Z codegen-backend`), an LLVM plugin (`-Z
llvm-plugins`), a sysroot, or a linker other than `cc`, in each spelling rustc takes: `_` for `-` in an option's name,
and in an argument file (`@FILE`, `@shell:FILE`); an argument file that cannot be read is an ERROR. Configuration files
and manifests are read with a TOML 1.0 reader: a file in a TOML 1.1 form that cargo takes is an ERROR that says how to
write it. So a project's own linker, compiler wrapper (a cache), channel and `rustflags` have no effect in the campaign;
every other key and variable stays.

**What the two checks do not see:**
- `cfg(debug_assertions)` whose name a macro makes. Both expansions have the fuzz build's debug assertions and overflow checks,
  because otherwise every `debug_assert!` would be a difference;
- the labels-only classify build: the harness's own macros differ there by design, and it is not expanded. A condition that
  a macro makes from `FV_CLASSIFY_BUILD` is seen by neither check. It reaches only the classify build: it changes the labels,
  not the verdict. Written out, the check of words refuses it;
- in C and C++, an object that a later build step overwrites after its kept compile command made it: it counts as made by its
  path, while its content may come from a source that is not read. The objects and the oracle's archive are taken as the
  build left them. (Planned: the harness compiles every kept command itself and links only its own objects.);
- in the template's unit, `__INCLUDE_LEVEL__` is one deeper on the release side: code that tests the include depth is
  refused (a false refusal, never a hidden one);
- in Rust and EVM, the expansion's results are written by cargo's compiler wrapper inside the build, where the
  implementation's build scripts run too. A build script made to forge them, or to replace a program of the build, could;
  like the rest of this section, the check
  guards against fuzz-only code written in good faith or as a shortcut, not against a hostile build (see "Go runs in the same
  process" for the same limit);
- a directive that runs over several lines, if the first pass takes it for a comment;
- a name of the project's own that its CMakeLists.txt or build.rs defines: review those files with the binding (both can
  be under the signature, see above);
- a test at run time: a sanitizer's symbol, the program's name, an environment variable, timing. Python, Java, Kotlin
  and JavaScript have only this kind, so there is no such check for them;
- files outside the implementation and fuzz directories: **dependency crates and headers vendored elsewhere are not read.**
  Nor are the C and C++ files of the implementation directory that the build did not read (above);
- in Rust, which files the build read: the check of words judges the whole implementation directory. Point
  `--impl-dir` at the crate, not at a tree that holds other components.

## TRON virtual machine (TRON-TVM): a reference executor

TRON-TVM contracts use opcodes that revm does not have: CALLTOKEN, TOKENBALANCE, CALLTOKENVALUE,
CALLTOKENID, and TRON's energy rules. `fuzz/run_fuzz.sh --lang tron-tvm` runs them on **java-tron's own
TRON-TVM**, built from source at a pinned release and run offline, with a pinned chain-parameter
profile. Inputs come from the same Python loop as `--lang python`. Every implementation step must send at least one transaction, and only an oracle/contract difference is a finding (executor failures, timeouts and binding exceptions are ERROR): see "Rules for a binding" in `docs/TRON-TVM-REFERENCE.md`. See `docs/TRON-TVM-REFERENCE.md` for
the pins, the reproducible build, and what is and is not covered (no `OUT_OF_TIME`; contract
coverage is measured but does not guide the fuzzer). Each outcome carries the VM's **internal
transactions** as an ordered list (`Outcome.internal`: note, sender, recipient, TRX value, TRC-10
tokens, rejected), compared as a whole: a missing, extra or reordered transfer is a mismatch (control
c49). The example is `examples/token-faucet-tron-tvm`, a capped TRC-10 faucet. A fast in-process TRON-TVM is planned, differential-tested against this
reference.

## TON virtual machine (TON-TVM): a reference executor

`fuzz/run_fuzz.sh --lang ton-tvm` runs a TON contract on **TON's own emulator library** (`libemulator`) from a
pinned official release (v2026.10), in process through `ctypes` and offline, with a pinned mainnet config profile
(`fuzz/ton-tvm/profiles/`), a fixed time, logical time and seed. It runs whole transactions: the compute, action
and bounce phases. Inputs come from the same Python loop as `--lang python`. The code comes from `[ton-tvm] source`
in `fuzz/fv.toml`: a Fift file, a script of the pinned release, or FunC source read at a pinned commit from a
read-only source cache; any code whose hash is not `expect_code_hash` (the published hash, for a standard wallet)
is BLOCKED before the build. A signed TON-TVM spec carries `spec/coupling.pins` (`scripts/coupling_pins.sh` prints
it): the files of the fuzz directory (see "The binding under the spec owner's signature"), the code hash and its source, the compiler, the emulator, the install
tree, the config profile and the venv lock, each checked at COUPLE. An independent TON-TVM (tycho-vm) gives a second
reading in the controls only (c80, c82). See `docs/TON-TVM-REFERENCE.md` for the pins, the source forms, what the
wallet slices cover and their limits; controls c76–c87, c110 and c111.

## Recommended order

1. **C++ / C**: shipped.
2. **Rust**: it links the static oracle directly, speaks libFuzzer's command line, and is in
   demand in trading and crypto.
3. **Python**: Atheris is libFuzzer underneath, so `run_fuzz.sh` reuses everything. Quant and
   risk prototypes often live in Python.
4. **Solidity/EVM**: high value, but a different execution model (next section).
5. **TRON-TVM contracts**: TRC-10 opcodes and TRON's energy rules, which an EVM does not have;
   shipped, with a reference executor.
6. **TON-TVM contracts**: the standard wallets on TON's own emulator; shipped in v0.4.0.
7. **Go**: shipped in v0.4.2, on libFuzzer through a c-archive (no runner of its own).
8. **Java/Kotlin** and **JavaScript** (CommonJS; TypeScript through its compiled JavaScript): shipped in v0.4.2, each
   with a runner for its managed runtime.

## The shape of a binding in any language

Each language needs the same five pieces as `binding.hpp`:
- decode the fuzzer's bytes into an initial state and an operation sequence (generate only
  admissible states);
- call the oracle's exported functions for each step;
- call the implementation under test for the same step;
- compare **bit for bit** after every step;
- on a difference, write the input to `$FV_FUZZ_ARTIFACT_DIR/mismatch-<hash>`, print both states,
  and exit with status **86**.

A per-language drift control (a 1-unit error in that language's implementation) must FAIL within its
execution budget before the binding is trusted.

## Solidity / EVM: a different shape

- **What runs.** The implementation under test is a compiled contract. Each fuzz input becomes a
  sequence of transactions: ABI-encoded calldata, plus `msg.sender`, `msg.value` and block fields
  as declared inputs. They are executed in an **in-process EVM**, for speed and determinism. The
  oracle runs natively beside it.
- **What is compared.** After every transaction:
  - the return data;
  - success vs revert (with the panic code);
  - the events the specification covers;
  - the storage slots that hold the modelled state.

  Gas is excluded, unless a statement is about it.
- **Semantics to state.**
  - `uint256` against the model's integer widths;
  - Solidity ≥ 0.8 reverts on overflow, except in `unchecked` blocks; 0.5.x does not, unless
    SafeMath is used;
  - reentrancy and external calls are out of scope for a single-contract model unless they are
    modelled.
- **Cost.** Gas (or energy) is the natural measure. An infinite loop shows as out-of-gas. A
  "bad loop" is one over storage that users can grow: past the block gas limit, it is a
  denial-of-service and stuck-funds risk. The plan includes a gas-vs-input-size report and
  statements such as "gas ≤ G for any state with ≤ N entries".
- **Classifier.** The EVM outcomes (success, revert, the panic code) feed the outcome classes
  automatically.

## EVM: setup, pins and what runs

User-local, offline at run time.
- **solc 0.8.39**: the official static Linux build, at `$FV_ROOT/evm/solc-0.8.39`, sha256
  `b8b0642d46838575d3177628b685564b52f51f2aee546cb4dce781951d23c666`. The sha256 is pinned in
  `config/pins.env` as `FV_SOLC_SHA256`, and any other binary is ERROR.
- **revm 43.0.3**: crate checksum `62b2fbb3…c524c`. It is built with `default-features = false,
  features = ["std"]`, so there are no C crypto libraries. Its tree is pinned in the example's
  `Cargo.lock`: 130 packages for linux x86_64, all under permissive licences (MIT, Apache-2.0,
  BSD, CC0, Zlib).
- **cargo**: it runs offline (fetch the crates first: `cargo fetch --locked` in the example's `fuzz/`
  directory). A `Cargo.lock` that changes during the build is ERROR.

```sh
mkdir -p "$FV_ROOT/evm/dl" && cd "$FV_ROOT/evm/dl"
curl -sSfL -o solc-static-linux https://github.com/ethereum/solidity/releases/download/v0.8.39/solc-static-linux
echo "b8b0642d46838575d3177628b685564b52f51f2aee546cb4dce781951d23c666  solc-static-linux" | sha256sum -c
install -m 555 solc-static-linux "$FV_ROOT/evm/solc-0.8.39"
# revm and its dependencies: fetched once into the cargo registry (Rust toolchain above)
(cd examples/risk-limit-evm/fuzz && cargo +nightly-2026-11-10 fetch --locked)
```

**The split.**
- **The harness owns three things:**
  - the loop, `fuzz/rust/fv_diff.rs`, the same as for Rust;
  - the EVM, `fuzz/evm/fv_evm.rs`. It deploys the creation code once, aborts unless the deployed
    code equals the compiler's runtime bytecode byte for byte, makes committed calls with a fixed
    gas limit, and reports each call as success, revert (with its data) or halt, together with the
    return data and logs. Gas is kept outside the compared outcome.
  - the compile step, `fuzz/evm/compile.py`. It runs solc's standard JSON, with no import callback
    and nothing fetched.
- **The project owns:**
  - the contract;
  - `fv.toml [evm]`: contract, evmVersion, optimizer and, optionally, `expect_runtime_sha256`;
  - the binding. The binding maps the model's state to storage and an operation to a call. It says
    which outcome the model implies, for example "rejected" = revert `LimitExceeded()`. It declares
    the outcome classes it expects (`class_universe`).

**Recorded and enforced.** `fuzz.json` → `evm` records:
- the solc version and sha256;
- the settings;
- each source's sha256;
- the sha256 of the creation and runtime bytecode.

So a closure names exact bytecode. For a deployed contract, set `expect_runtime_sha256` to the
deployed code's sha256. Different compiler output is then BLOCKED before any fuzzer build.

Without it, the receipt says so above its title: "NO DEPLOYED BYTECODE HASH GIVEN: this result is about the code compiled
here, not about a contract on a chain" (`deployed_code` in `closure.json`; control c176). With it, the receipt says that the
hash came from `fv.toml`: the harness is offline and never reads it from the chain. TRON-TVM
(`expect_runtime_sha256`) and TON-TVM (`expect_code_hash`) get the same line.

**Outcome classes.** The labels-only classify binary (a separate `--cfg fv_classify` build of the
same target) replays the corpus through the oracle. It records the outcome the model implies for
each step, for example `outcome: submit(uint64) -> revert LimitExceeded()`. Any declared outcome
with no hit is listed as NOT EXERCISED. `describe` and `fv_class!` work as for Rust, with
`word(name, w, bits)` at the Solidity type's width.

**What this covers, and what it does not.**
- One contract and the callers the binding chooses. A model with external calls needs stubs with
  declared behaviour. Reentrancy is out of scope unless modelled.
- Contracts with immutables are refused, because their runtime code is known only after
  deployment.
- Opcodes outside the Ethereum instruction set (chain-specific extensions) are not in revm. A target
  that uses them needs an executor for that chain.
