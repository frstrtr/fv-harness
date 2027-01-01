# Formal-verification harness

You write a reference model of a production routine in Lean 4, with the theorems it must satisfy, and a human owner
signs it. Proofs come from people or from automated provers. This repository is the trusted side of that pipeline:
the verification gate, the challenge/solution trust boundary and the acceptance controls. By policy, synthesis
(proof-writing) agents never edit it; in the reference deployment that is a rule, not a barrier (see "Signed
SPEC_LOCK and the residual risk").

The pipeline:
- A human owner **signs** a Lean specification of a production routine: a reference model plus
  theorem statements.
- Provers (people, or AI provers) write the proofs in a separate, agent-writable tree.
- An isolated **gate** audits the proofs. Lean's own checker (`leanchecker`, and `leanchecker-paranoid`) and four
  other kernel implementations bundled with the Lean release (lean4lean, nanoda, con-leche, con-ron) must accept
  them. These check that the proofs are valid, not that they prove the signed statements: that is the job of two
  statement comparators, comparator (run on the native build and again on the gate's own exports) and con-leche
  master's `--compare`.
- A **differential fuzzer** runs the shipped implementation (C/C++, Go, Rust, Python, Java/Kotlin, JavaScript, Solidity,
  or a TRON-TVM or TON-TVM contract) and the proved model side by side, compares them after every step, and reports
  the first input where they differ. This is testing, not proof.

## Planted-code checks (v0.4.3)

A fuzz campaign speaks only for the code it ran. From v0.4.3 the harness refuses, before any input runs, a campaign
whose build has fuzz-only code that the checks below find, whose oracle files or fuzz binary changed after they were
locked, or whose binding differs from the one the spec owner signed. A task whose binding is not signed closes only with
a recorded reason:

- **Fuzz-only code.** Code that exists only in the fuzz build: under a sanitizer test, under `cfg(fuzzing)` or an
  explicit `cfg(debug_assertions)`, or in the labels-only classify build, in C, C++ and Rust (control c175). In C and C++
  a check of words judges every file the build read; in Rust it judges the whole implementation directory. A Go
  implementation has a source check of its own (control c94). The
  compiler then expands the project's C, C++ and Rust code twice, as the fuzz build does and without the sanitizers, the
  coverage and Rust's fuzzing cfgs, and refuses a difference (control c177). Honest code that is now refused:
  AddressSanitizer annotations under `#if __has_feature(address_sanitizer)` and `#[cfg_attr(fuzzing, derive(Arbitrary))]`;
  move such code out of the implementation directory.
- **A swapped oracle or fuzz binary.** The harness builds the Lean oracle itself, from a fresh copy of the locked files,
  before any step of the project, and links the C, C++ and Go fuzz target itself. Once made, the oracle's
  files and the fuzz binary are read-only to every later step and locked
  by digest: checked after the build, before any input runs, and the binary
  again at the verdict (fuzz.json `oracle_build`, `binary_sha256`). When the harness cannot link the target (the link
  line is not one command, names `$ORIGIN`, or fails where the harness links it), the campaign of a C or C++ target runs the
  build's own binary, and every file counts as read (fuzz.json `link.relinked` false); for Go it is ERROR.
- **One C function on both sides (new since v0.4.4).** One function can serve the oracle's calls and the
  implementation's, and the campaign would compare it with itself: both define one C name; a header of the implementation redirects the binding's
  call; or the oracle supplies a function that the implementation's own link lacks. The harness looks for each of these
  and refuses before any input runs (control c180; `docs/LANGUAGES.md`, "No C name on both sides", which also says what
  is not seen).
- **An unsigned binding.** The spec owner's signature can cover the binding of every language: `spec/coupling.pins` in the
  locked project pins every file of the fuzz directory and every `--cmake-arg` (control c174). A binding that differs
  from its section is BLOCKED before the project's build, and at CLOSE. A task whose binding is not signed, or
  only partly, no longer closes without `--unsigned-binding REASON`.

The receipt of an EVM, TRON-TVM or TON-TVM contract says above its title whether the hash of a deployed contract's code
was given. Without one, the result is about the code compiled here, not about a contract on a chain (controls c176,
c146).

Limits (`CHANGELOG.md` and `docs/LANGUAGES.md` give the details):
- **These checks are no defence against a project whose build is made to deceive them.** The checks for fuzz-only code
  and for a C name on both sides find what a project does by accident or writes in its sources. The project's build code
  runs in the same jail as the steps that write the checks' records, and its build settings can choose programs that the
  checks do not run: a compiler plugin, a linker of its own, a build script. Such a build can show the checks one thing
  and compile another. Before you rely on a campaign of a project that you do not trust, read its build files: its CMake
  files and compile options, its `build.rs` and Cargo configuration, its Go and Node.js build settings.
- Code of the implementation that is linked into the fuzz process or runs inside it is not defended against. Where the
  build itself makes the fuzz binary (Rust and EVM, and C and C++ when the harness falls back to the build's own),
  that build's steps run around it and are not defended against either.
- An object that a later build step overwrites after its kept compile command is not seen.
- In Rust, which files the build read: the check of words judges the whole implementation directory. Point `--impl-dir`
  at the crate.
- The fuzz-only checks (the check of words and the two expansions) catch such code written in good faith or as a
  shortcut, not code written to evade them. `docs/LANGUAGES.md` lists what they cannot see. The oracle and fuzz-binary
  locks hold against the project's build steps, within the first two limits above.

## What it checks, and what it does not

- **The proofs.** For a signed specification, the gate accepts a solution only if every checker above accepts its
  proofs, the statement comparators find its theorem statements identical to the signed ones, and only three
  standard axioms are used. A solution that weakens or replaces a statement is refused. The stages, in order, are
  in "Gate stages" below.
- **The statements.** A proof is only as good as what it proves, so the gate also checks the signed statements
  (v0.4.0): their leading hypotheses must be satisfiable together (a proved `_sat` companion each), and every mutant
  of the model, each mutation replacing a model function everywhere the model uses it, must be ruled out by a
  kernel-checked counterexample to one statement (or declared equivalent, with a reason signed with the lock). A
  statement set that lets a mutant through FAILs the gate ("Gate stages"). A mutant changes a comparison, `&&` or `||`,
  `+` or `-`, `min` or `max`, a boolean or a stored 0 or 1; `*`, `/`, `%` and every other number are passed over, and the
  gate counts them. No mutant makes a division that rounds the other way or comes too early: for a fee, a share or a
  limit, state the exact amount and its rounding in a theorem. These methods help an honest spec author;
  their limits (hypotheses inside a conjunction or a definition, helpers outside the model file, a hostile author) are
  listed in the CHANGELOG.
- **The code.** The fuzzer shows agreement on every input it ran, guided by coverage and by boundary values.
  "The implementation equals the model" is therefore evidence, not a theorem.
- **The build (v0.4.3).** The campaign is refused if the checks find fuzz-only code in the build, if the oracle's files or
  the fuzz binary changed after they were locked, or if the binding differs from its signed section. A task whose binding
  is not signed closes only with a recorded reason. See "Planted-code checks" above.
- **The harness itself.** An acceptance control suite checks the gate and the fuzzer against
  deliberately broken inputs: each control must reach the verdict the broken input calls for. One full
  run of the suite on a gate host is published with each release (`tests/harness_fv_controls/evidence/`),
  together with runs in which newer controls fail as they should: on the code before their fix, or with the check
  removed. The release's red file names the controls and cases that have no such run.
- **Drafts.** `fuzz/run_fuzz.sh --draft` exercises an unsigned specification. Its results are stamped
  as drafts and never count toward a closure.
- **Not checked.** Whether the signed specification says what you meant: that is the owner's review. Code outside
  the routines a specification covers. Side effects of the implementation: the fuzzer compares results, so code that
  computes the right value and also does something else can pass; a check for such code is planned. Code of the
  implementation that is linked into the fuzz process or runs inside it; an object that a later build step overwrites
  after its kept compile command; in Rust and Go, which files the build read (the whole implementation directory is
  judged). And the trust model has limits, stated in "Signed SPEC_LOCK and the residual risk" below: the gate and the
  provers share one OS user in the reference deployment.
- **On first use.** While mapping an upstream project's functions to the statements of a
  specification, we found a signed overflow in Dash Core's superblock payment total, by reading the
  code during that mapping, not with the fuzzer. The Dash Core developers confirmed it and fixed it in
  [dashpay/dash#8229](https://github.com/dashpay/dash/pull/8229), merged into their develop branch on
  2026-12-05. c2pool's restatement of the same check had the same overflow; its fix is
  [frstrtr/c2pool#2312](https://github.com/frstrtr/c2pool/pull/2312). The full case study is in
  [docs/CASE-STUDY-SUPERBLOCK-SUM.md](docs/CASE-STUDY-SUPERBLOCK-SUM.md). The other case studies are
  anonymised and come from the harness's first runs: on its own fixture, on the tools it builds on, and on
  its first production specification ([docs/CASE-STUDIES.md](docs/CASE-STUDIES.md)).
- **In use.** The Dash coinbase value of [c2pool](https://github.com/frstrtr/c2pool) (block subsidy, platform share,
  treasury budget, masternode payment and payee outputs) is specified in Lean 4 with its proofs, and the production
  C++ is fuzzed differentially against an oracle built from the specification, through this harness's oracle bridge
  (`fuzz/LeanOracle.cmake`, vendored from v0.3.4). Both are merged into c2pool's master (`proto/lean/dash-coinbase`,
  `proto/lean/dash-coinbase-fuzz`, 2026-12-06), where a workflow runs the fuzzer on pull requests and pushes to master
  that touch the covered sources.

## Languages

| Implementation language | How it runs | Example | Status |
|---|---|---|---|
| C++ (and C) | libFuzzer with AddressSanitizer and UndefinedBehaviorSanitizer | `examples/risk-limit` | shipped |
| Rust | cargo-fuzz, a pinned nightly toolchain | `examples/risk-limit-rust` | shipped |
| Go | libFuzzer: a pinned Go 1.27.4 builds the implementation as an instrumented c-archive in the C++ loop | `examples/risk-limit-go` | shipped (v0.4.2) |
| Python | Atheris | `examples/risk-limit-py` | shipped |
| Solidity | an in-process EVM (revm), a pinned solc | `examples/risk-limit-evm` | shipped |
| TRON-TVM contracts | java-tron's own TRON-TVM, built from source at a pinned release, run offline | `examples/token-faucet-tron-tvm` | shipped |
| TON-TVM contracts: the standard TON wallets v1r3, v2r2, v3r2, v4r2, W5 (v5r1) and highload v3 | TON's own emulator library from a pinned official release, run offline | `examples/wallet-v1r3-ton-tvm` … `examples/highload-v3-ton-tvm` | shipped (v0.4.0) |
| Java and Kotlin | Jazzer v0.30.0 on a pinned JDK 21, kotlinc 2.4.21 for `.kt` | `examples/risk-limit-jvm` | shipped (v0.4.2) |
| JavaScript (TypeScript through its compiled JavaScript) | Jazzer.js on a pinned Node.js 24, installed per run offline from a committed lock; uint64 as BigInt | `examples/risk-limit-js` | shipped (v0.4.2) |

JavaScript is CommonJS only. Toolchains, pins and how each language binds to the oracle: `docs/LANGUAGES.md`.

## Quick start

On one x86-64 Linux gate machine: clone the harness first (the first line below), then install the prerequisites
in `docs/USAGE.md` from that checkout (section A1: clang with libFuzzer, bubblewrap, elan 4.4.0 and Lean 4.36.0 from
their pinned release tarballs, con-leche, and passwordless `sudo`, used only for `unshare --net`; without it the
`netns` stage is ERROR). The account that runs the gate must not be in the `docker` group, which controls the host:
`id -nG` lists its groups, and controls c171 and c172 are WRONG otherwise.

**The checkout must not be `FV_ROOT` itself.** `FV_ROOT` (default `~/fv-harness`) holds the toolchains, runs,
tasks and lock store. The reference layout puts the checkout in `$FV_ROOT/harness`, the path the agent-side
commands in `agent-config/` use.

```sh
git clone https://github.com/frstrtr/fv-harness.git ~/fv-harness/harness && cd ~/fv-harness/harness
cp config/hosts.example.env config/hosts.env    # optional: site values (FV_ROOT, cores to use)
tests/harness_fv_controls/run_controls.sh       # the acceptance suite: each control OK or SKIP, "0 control(s) misbehaved"
examples/risk-limit/run.sh                      # gate PASS; correct C++ PASS; overflow-buggy C++ FAIL
tests/lang_rehearsal.sh cpp                     # a task SPEC_LOCK -> CLOSE; its buggy twin -> CPP_BUGFIX
```

A language control SKIPs when its toolchain is absent (listed, not a failure). Compare your run with
`tests/harness_fv_controls/evidence/summary.txt`. Then adopt it for your own code: `docs/USAGE.md`, "Adopt it in
your project".

## Latest release: v0.4.8

- **Fixed: a wrong PASS that every earlier release can give.** If your binding's `same` compares with an `==`, `__eq__`,
  `PartialEq` or `equals` that the implementation defines, and that comparison is loose (an amount with a tolerance, for
  example), a campaign could PASS although the results differed. So could one whose `same` itself allows a difference, in
  every language. C++ since v0.1.0, Python and Rust since v0.2.0,
  Java/Kotlin and JavaScript since v0.4.2. Now the driver looks itself where `same` says "equal",
  for some states only at the inputs that the campaign kept (controls c188 to c191).
- **Run such a campaign again, whichever release it ran on.** First replace a vendored `diff_oracle_template.cpp` (C++, C,
  Go), or an `fv_diff.rs` that your `build.rs` takes by its path (Rust, EVM): an older copy does not look, and the run says
  so.
- New: the gate names the places of a model that its mutants never change (`*`, `/`, most numbers; control c187).
- What can end as ERROR now, which campaigns take longer (Python and JavaScript most), and what to do: `CHANGELOG.md`,
  "Upgrading from v0.4.7".
- No example spec or signature has changed. Three vendorable files have: `diff_oracle_template.cpp`, `fv_diff.rs`,
  `fv_diff.py`. Tasks whose AUDIT or COUPLE ran on an earlier version cannot be closed: run them again.

### v0.4.7

- Fixed: `INIT_MODULES` in the fuzz directory's `CMakeLists.txt` could name the wrong module of the spec, unseen. A constant that
  Lean computes when a module starts (a table or a sum, for example) could then be 0 in the oracle, and a wrong implementation
  could PASS. All examples name the right module. Python, Rust, EVM, TRON-TVM, TON-TVM, Java/Kotlin and JavaScript now load a
  library that the harness links itself; in C, C++ and Go a module that is left out is an ERROR with its name (control c186).
- Fixed, Go: a C library of the project that defines a function of the Go code could have been tested in its place. It is an
  ERROR now (c186).
- New: `scripts/oracle_mutants.py` shows which changed rules of the model a campaign notices (`docs/USAGE.md`, "Can the
  campaign see a wrong rule?"; control c185).
- `docs/TON-TVM-REFERENCE.md` says how long a wallet campaign has to be, and which faults it cannot see.
- What is refused now, what to do about it, and which earlier campaigns to run again: `CHANGELOG.md`, "Upgrading from
  v0.4.6".
- No example spec, signature or vendored file has changed. Tasks whose AUDIT or COUPLE ran on an earlier version cannot be
  closed: run them again.

### v0.4.6

- Fixed, C and C++: a header of the implementation could redirect the binding's calls of the oracle in one of several files
  of the binding, unseen (a limit that v0.4.5 stated; control c180). A binding of one file, as in the examples, is not
  concerned.
- Fixed, Python: a compiled file in `__pycache__` could run instead of the source. It is ignored now (control c183), in the
  TRON-TVM and TON-TVM lanes too. An extension module or a compiled package beside the source could do the same: an ERROR now,
  unless the owner signs that it is what the project ships (c184).
- C, C++, Go: a line behind the PASS names each library and object that was linked ready-made. CLOSE asks for a reason if it
  lies in the project's or the build directory (controls c184, c108).
- A PASS of less than a full campaign (no labels, no complete retention pass) says so in a line behind it, and why.
  CLOSE asks for a reason also when the harness could not link the fuzz target itself.
- Rust and EVM: a toolchain other than the pinned one is an ERROR before the build.
- Refused now: a library that the loader lists by a relative path, a backslash in the path of a file that is compiled or
  linked, and, in every language but C, C++ and Go, an exported constant. What to do about each refusal, and which earlier
  campaigns to run again: `CHANGELOG.md`, "Upgrading from v0.4.5".
- v0.4.5 was not tagged, so v0.4.6 follows v0.4.4 and contains the changes of v0.4.5, listed next. From v0.4.4, read
  "Upgrading from v0.4.4" in `CHANGELOG.md` as well.
- No example spec or signature has changed. No vendored file has changed since v0.4.5; since v0.4.4, `LeanOracle.cmake` and
  `fv_input.py` have. Tasks whose AUDIT or COUPLE ran on an earlier version cannot be closed: run them again.

### v0.4.5 (not tagged)

- Fixed: up to v0.4.4, one C function could stand for both the oracle and the implementation, and the campaign, which
  then compared the function with itself, passed. Three forms are an ERROR now before any input runs (control c180;
  `docs/LANGUAGES.md`, "No C name on both sides", which also says what is not seen).
- Fixed, C and C++: in v0.4.3 and v0.4.4 the check of code that only the fuzz build compiles passed over an input of the
  link that no kept compile command made, with GNU ld, if its path holds a space (control c175).
- Fixed, Rust and EVM: in v0.4.3 and v0.4.4 a project's `.cargo/config*` or `rust-toolchain` file could name the
  compiler that runs behind the harness's checks. The pinned toolchain is used now whatever they say, and a setting that
  cannot be overridden is refused, a profile's `rustflags` included (control c177; `docs/LANGUAGES.md`, "The programs of
  a Rust or EVM build"). In every language, the checks for planted code are no defence against a build made to deceive
  them ("Limits" under "Planted-code checks").
- Go: the harness links the fuzz binary itself, as for C and C++.
- Run a campaign again if one of the three faults could have been in it. A campaign that passed before can be refused
  now, for a shared C name, for an option of its link line, for a binding that does not call the oracle directly, or for
  a Rust setting that names a program of the build (`CHANGELOG.md`, "Upgrading from v0.4.4").
- The nine example specs and their signatures are unchanged. Tasks whose AUDIT or COUPLE ran on an earlier version cannot
  be closed: run them again.

### v0.4.4

- Before you sign: `scripts/spec_check.sh` runs the gate's spec stages on a draft spec that has no lock yet. Its author
  sees which mutants survive, and which statements lack a proof that their hypotheses can hold together, before the owner
  signs. It gives no verdict, and its output is refused as evidence (control c178).
- Refused now, by a new stage `spec_code` on every spec and by the spec lint: a `sorry` or any axiom but the three
  permitted ones behind anything but a listed theorem or a definition left open for the solution, the attribute `csimp`,
  and an exported C name that is reserved or that a system library defines (control c179). A spec that derives `TypeName`
  is refused too: Lean implements it with an unsafe definition that rests on `lcProof` (control c130). Run the gate again
  on specs signed under an earlier version (`CHANGELOG.md`, "Upgrading from v0.4.3").
- Fixed: up to v0.4.3, an unproved `@[csimp]` theorem in a spec could make the fuzz oracle run another function than the
  one the proofs speak about. Only the spec's author can write one, in the locked files that the signer reads; none of the
  shipped specs has one (`CHANGELOG.md`, v0.4.4 "Fixed").
- The nine example specs and their signatures are unchanged. Tasks whose AUDIT or COUPLE ran on an earlier version cannot
  be closed: run them again.

### v0.4.3

- Planted-code checks: fuzz-only code, an oracle or fuzz binary changed after it was locked, and a binding that differs
  from its signed section are refused before any input runs; a task whose binding is not signed closes only with
  `--unsigned-binding REASON` (controls c174, c175, c177; "Planted-code checks" above). The receipt of a contract says whether the hash of
  its deployed code was given (control c176).
- Fixed: up to v0.4.2, the project's build steps could change the oracle's files that the campaign compares against.
  Under v0.4.2's threat model (the implementation is not adversarial, the binding is trusted) an honest project does not
  reach this (`CHANGELOG.md`, v0.4.3 "Fixed").
- CLOSE refuses a task unless the harness was clean, and the same commit and files, before and after AUDIT and COUPLE
  and at CLOSE (control c173).
- The nine example specs sign their bindings (`spec/coupling.pins`), and their locks are signed again. Tasks whose
  AUDIT or COUPLE ran on an earlier version cannot be closed: run them again (`CHANGELOG.md`, "Changed").

### v0.4.2

- New language packs: Go, Java/Kotlin and JavaScript (CommonJS) (`examples/risk-limit-go`, `examples/risk-limit-jvm`,
  `examples/risk-limit-js`).
- The jails show less of the host: the gate's jail masks `/run` and `/var` (in earlier releases code of a spec or a
  solution could see the host's Unix sockets there), and the fuzz lanes run in a jail with a read-only file system and
  no network (controls c171, c172).
- The gate refuses a Lake configuration that runs code or fetches packages (control c129), and builds no solution that
  the policy lint refuses (control c170).
- New requirement: the gate account is not in the `docker` group (controls c171, c172; `docs/USAGE.md` A1).
- The statement checks are stricter. In v0.4.0 and v0.4.1 a mutant could read KILLED, or its site be passed over, when
  it should not; some of these cases need no hostile spec. A locked spec with a chain of `&&` or `||` must regenerate
  its mutants module and be locked and signed again (`CHANGELOG.md`, "Changed" and "Fixed").

### v0.4.1 (not tagged)

- `formal_task.py` refuses a task directory or `FV_ROOT/tasks` that is a symbolic link, takes the step lock relative
  to the opened directory (checking the path once, when the lock is taken), and replaces `state.json` atomically
  (control c145).
- When the `formal_task.py` process the user started gets TERM, INT or HUP, or dies, KILL included, its step's
  processes are ended, also those that left the step's process group, before the lock is free; one that cannot be
  ended within 20 s is named and left, and the lock is then free (control c147). Not covered: a KILL or a crash of the
  step's own process, a second `formal_task.py` (the gate's or campaign's parent; `pkill -9 -f formal_task.py` hits it
  too), which leaves the step's processes running without the lock, as in v0.4.0 (`CHANGELOG.md`).
- Upgrading from v0.4.0: `CHANGELOG.md`.

### v0.4.0 (tagged 2026-12-06)

- TON-TVM contracts: the six standard TON wallets, each with a signed spec and signed coupling pins (the binding, the
  code and the TON toolchain under the owner's signature).
- The gate checks the statements themselves: satisfiable hypotheses (`spec_sat`) and every model mutant ruled out or
  declared equivalent (`spec_mutation`, each mutant in place everywhere in the model). Eight of the nine shipped specs
  gained statements (the earlier ones did not rule out several bug classes); the conservation fixture gained its
  mutants and kills. No implementation was found wrong; no model changed. The methods help an honest spec author find
  gaps; they do not protect against a hostile one (`CHANGELOG.md`, "Stated limits"). Model logic the generator does
  not read is refused, not passed over: a computed field (`@[computed_field]`) is refused by the spec lint.
- Toolchain trees (Lean, the Python venvs) are recorded by digest and pinned per host.
- The owner signs only what has already run green: a pre-sign rehearsal with a one-time key, never countable.
- Upgrading from v0.3.5: `CHANGELOG.md`.

### v0.3.5

- Local `--jobs`/`--runs` campaigns top up to their share when the corpus replay ran longer than counted, and a
  worker ends within a bound after the guard stops it (`CHANGELOG.md`).

### v0.3.4

- CLOSE closes what the gate audited and the campaign fuzzed: before any coverage decision it re-checks the signed
  lock, the lock digests, the audited solution and the fuzzed implementation and binding, then checks the recorded
  tree against them blob by blob. This fixes v0.3.3's known limitation.
- Nothing that can run is left out of the record or the tree, and the caller's environment reaches neither the
  campaign's builds nor its verdict: an allowlist after an unconditional clean re-exec, every FV_* value recorded and
  compared with config/ (FV_ROOT excepted; the toolchain paths are recorded, not compared), any override refused at
  CLOSE. The gate and the lock check run under a clean environment when formal_task.py launches them.
- CLOSE and the gate's `--git-base` diff ignore git replace objects, the caller's GIT_* variables and the global and
  system git configuration; a tree CLOSE cannot record is refused, and the diff gate fails closed (a base that names no
  commit, or any git failure, is BLOCKED).
- A disk guard stops a full run, marked not countable, before its writes can fail.
- What it defends against and what it does not: "Threat model" below. Upgrading from v0.3.3: `CHANGELOG.md`.

All release notes, newest first: `CHANGELOG.md`.

## Start here

- **Adopting it for your own code?** Read `docs/USAGE.md`, "Adopt it in your project". It covers prerequisites
  and install, proving the install with the control suite, starting from `examples/risk-limit`, signing with your
  own key, gating and fuzzing your code, and CI. It is written for C++; `docs/LANGUAGES.md` covers how the other
  languages differ.
- `docs/USAGE.md`, "The walk-through": every pipeline state on the shipped fixture.
- `docs/APPLICATIONS.md`: where it fits (blockchain and pools, trading, matching, settlement,
  codecs) and where it does not.
- `docs/CASE-STUDIES.md`: what it found on first use.
- `examples/risk-limit/`: a pre-trade risk check, with a correct and an overflow-buggy C++ variant.
- `docs/HARDWARE.md`: machine profiles (minimum and recommended) and the prover models by GPU class. No GPU is needed for the gate.
- `docs/LANGUAGES.md`: languages beyond C++. Rust, Python, Solidity/EVM and TRON-TVM contracts are
  shipped (`examples/risk-limit-rust`, `examples/risk-limit-py`, `examples/risk-limit-evm`,
  `examples/token-faucet-tron-tvm`), and so are TON-TVM contracts (the six standard wallets, `examples/*-ton-tvm`)
  and, new in v0.4.2, Go, Java/Kotlin and JavaScript (`examples/risk-limit-go`, `examples/risk-limit-jvm`,
  `examples/risk-limit-js`; CommonJS, TypeScript through its compiled JavaScript). It also covers how each binds to
  the oracle.

Licence: Apache-2.0 (`LICENSE`, `NOTICE`). Third-party tools and models are referenced, not
vendored (`THIRD-PARTY.md`). Commit ids cited in reports refer to the development history from
before this repository's single root commit.

## Layout

| Path | What |
|---|---|
| `config/hosts.example.env` | Site values (gate host alias, remote GPU host, ports); copy to `config/hosts.env` |
| `config/pins.env` | Toolchain and checker pins, CPU caps, axiom policy |
| `scripts/verify_proof.sh` | The gate (Module 4). Exit 0 PASS, 1 FAIL, 2 BLOCKED, 3 ERROR |
| `scripts/gate_inner.sh` | Audit stages; runs inside a fresh network namespace |
| `scripts/spec_stages.sh` | The three spec stages of the audit (spec_sat, spec_mutation, spec_code), the Lake configuration rule and the module export; sourced by `gate_inner.sh` and `spec_check.sh` |
| `fuzz/oracle_shared.py` | The oracle's shared library, linked by the harness from its own archives, for the languages that load one |
| `scripts/oracle_mutants.py` | Which changed rules of the model a campaign notices, for the owner before a binding is signed; a report, never a verdict (exit 30 to 33) |
| `scripts/spec_check.sh` | The same stages on a draft spec with no lock, for its author; never a verdict (exit 20 to 23, no `verdict.json`), and refused as evidence |
| `scripts/spec_lock.sh` | SPEC_LOCK: SHA-256 manifest of every trusted file |
| `scripts/solution_lint.sh` | Policy lint over `spec/solution/` (defence in depth) |
| `scripts/synth_sandbox.sh` | bwrap jail for synthesis-side tools: only `spec/solution/` and `.lake/` writable |
| `locks/` | Lock manifests. They live here, outside every agent-writable tree |
| `fixtures/conservation/` | Minimal arithmetic conservation fixture: ledger transfer with a rounded-down fee |
| `fixtures/conservation_cpp/` | Its production C++ (`impl/`) and differential fuzzer (`fuzz/`: binding, CMake, corpus) |
| `examples/risk-limit-go/` | The same signed spec coupled to a Go implementation (a c-archive under libFuzzer), with drift and uint64-wrap controls |
| `examples/risk-limit-jvm/` | The same signed spec coupled to Java and Kotlin implementations (Jazzer), with drift and wrap controls |
| `examples/risk-limit-js/` | The same signed spec coupled to a JavaScript implementation (Jazzer.js, uint64 as BigInt), with drift and Number-precision controls |
| `examples/risk-limit-evm/` | The same signed spec coupled to a Solidity contract (pinned solc, in-process EVM), with drift, checked-overflow and unchecked-wrap controls |
| `examples/risk-limit-py/` | The same signed spec coupled to a Python implementation (Atheris), with drift and 2^64-domain controls |
| `examples/risk-limit-rust/` | The same signed spec coupled to a Rust implementation (cargo-fuzz), with drift and overflow controls |
| `examples/risk-limit/` | A second, end-to-end example: a pre-trade risk check (signed lock `locks/risk-limit.*`), correct and buggy C++, `run.sh` |
| `fuzz/diff_oracle_template.cpp` | Reusable differential fuzzer (Module 5) |
| `fuzz/LeanOracle.cmake` | `lean_oracle_library()` and `add_diff_fuzzer()` CMake functions |
| `fuzz/run_fuzz.sh` | COUPLE stage: lock check, oracle build, corpus replay, campaign, corpus merge |
| `fuzz/go/`, `fuzz/jvm/`, `fuzz/js/`, `fuzz/rust/`, `fuzz/python/`, `fuzz/evm/` | The harness-owned part of each language's fuzz lane; `fuzz/check_fuzz_only.py` and `fuzz/check_expansion.py` refuse code that only the fuzz build would contain, `fuzz/check_names.py` a C function that serves both sides |
| `fuzz/worker/` | Multi-worker campaigns: the worker runner, shared-host guards, batch merge rules, the copy-back check |
| `fuzz/tron-tvm/` | The TRON-TVM reference executor: java-tron driver, Python client, contract coverage, chain-parameter profiles |
| `examples/token-faucet-tron-tvm/` | A capped TRC-10 faucet contract on the TRON-TVM reference, with drift control |
| `fuzz/ton-tvm/` | The TON-TVM reference executor: the libemulator client (`fv_ton_tvm.py`), the second-reading driver (`tycho-driver/`), the pinned mainnet config profile |
| `examples/*-ton-tvm/` | The six standard TON wallets (v1r3, v2r2, v3r2, v4r2, W5 v5r1, highload v3), each with a signed spec and signed coupling pins |
| `docs/TON-TVM-REFERENCE.md` | TON-TVM scope notes: what runs, the pins, what the wallet slices cover and what they do not |
| `scripts/spec_mutate.py`, `prover/FvSpecCheck.lean`, `prover/FvMutCheck.lean`, `prover/FvCodeCheck.lean` | The spec methods: the mutant generator, and the `spec_sat`, `spec_mutation` and `spec_code` checkers |
| `prover/FvInitNames.lean` | The kernel replay's added names (a fixed list of seven Nat operations, so that con-leche and con-ron can install a certified Nat operation): each must be the toolchain's own `Init` constant, else `SPEC-REPLAY ERROR` |
| `scripts/spec_lint.py` | The spec lint, on the trusted tree before anything is built (a finding: no build, gate ERROR, exit 3) and again first in each spec stage: no code that runs at build time, no syntax of its own, nothing unsafe, no `csimp`, no reserved name for an export or for the compiler in any `.lean` file of the trusted tree; a plain `lakefile.toml` (no `lakefile.lean`, no `require`, no compiler options) and no dependency package (`SPEC-LINT`, the three spec stages ERROR, every other stage `not run: spec lint refused`). A spec that needs an option outside the list: ask; the allow-list changes only by release |
| `prover/FvFalsify.lean`, `prover/falsify.sh` | Falsify before prove: open stubs evaluated on samples before any Tier 2 dispatch |
| `scripts/coupling_pins.sh`, `scripts/coupling.py` | Print a binding's section for the spec's signed `spec/coupling.pins`, and check it at COUPLE and CLOSE |
| `scripts/fetch_pinned.sh`, `scripts/tree_digest.sh` | A download written only when its sha256 equals the pin; one digest over a toolchain tree |
| `tests/presign_rehearsal.sh`, `scripts/evidence_guard.py` | The pre-sign rehearsal with a one-time key, and the guard that keeps its material, and that of a development run, out of evidence |
| `scripts/pretag_check.sh` | Run before a tag: no TO-CONFIRM-BEFORE-TAG marker left, every evidence directory passes the guard |
| `docs/release-signers` | The release key that signs the tags |
| `scripts/deploy_manifest.sh` | Records a deployment's commit and file manifest: CLOSE refuses a deployment without it, or whose files differ from it |
| `tests/harness_fv_controls/` | Acceptance controls (spec §4) and a neutral summary of a clean run (`evidence/`). Hosted CI runs the gate and C++ controls, in three jobs (`docs/USAGE.md` A2); the language controls (Rust, Python, EVM, TRON-TVM, TON-TVM, Go, Java/Kotlin and JavaScript) SKIP there and are verified on a gate host, not in CI (`docs/LANGUAGES.md`) |
| `scripts/lean_lsp_mcp.sh`, `scripts/preflight_lake_build.sh` | Module 1: sandboxed lean-lsp MCP server; pre-flight build |
| `prover/` | Module 3: Tier-2 endpoint (`tier2_server.sh`) and `dispatch_local_prover` (`dispatch.sh`) |
| `config/tier2.env` | Tier-2 endpoint and server settings (the endpoint is config only) |
| `agent-config/` | MCP registration, synthesis policy, settings template with the pre-flight hook |
| `docs/DESIGN-NOTES.md` | Early-wall escalation rule, CI fingerprint literal, fixture corpus, Mathlib deferral |
| `docs/USAGE.md`, `docs/APPLICATIONS.md`, `docs/CASE-STUDIES.md` | Walk-through, domains, first-use findings (one named case: `docs/CASE-STUDY-SUPERBLOCK-SUM.md`) |
| `docs/LANGUAGES.md`, `docs/TRON-TVM-REFERENCE.md` | Languages beyond C++; the TRON-TVM reference executor |
| `docs/DRY-RUN-REPORT-FV-01.md` | The first end-to-end run on the fixture |
| `prover/remote/`, `prover/relay/` | Remote GPU instances of the Tier-2 `main` stage; loopback relay |
| `tests/*/evidence/` | Neutral summaries of the dry run, the control suite and the rehearsal |

## Project contract

A verified project is a Lake project with:
- `spec/challenge/`: reference model and the listed theorem statements, whose proofs are `sorry`. Nothing else in it may hold
  a `sorry`, but a definition left open for the solution (`definition_names`) that is not exported (stage `spec_code`).
  Trusted and locked.
- `spec/solution/`: `Solution.lean` plus `Solution/**.lean`. This is the only agent-writable part.
- `lakefile.toml`, `lean-toolchain`, `lake-manifest.json` and `comparator.json`. All trusted and locked.

`comparator.json` names the challenge and solution modules, the `theorem_names` (and optional
`definition_names`), and `permitted_axioms`. The axioms must be exactly
`propext, Quot.sound, Classical.choice`; the gate refuses any other list.

## Gate stages

| Stage | Check | Catches |
|---|---|---|
| `rehearsal` | Only in a pre-sign rehearsal (`FV_TEST_HOOK_REHEARSAL_KEY`, set by `tests/presign_rehearsal.sh`): the rehearsal ID is recorded in `verdict.json`; an ID that is not 8-64 `[A-Za-z0-9._-]` is BLOCKED; shown only when it fails | A rehearsal record passed off as a real one (CLOSE ends REHEARSED) |
| `disk` | Free space on the filesystem of FV_ROOT is at or above the floor (`FV_DISK_FLOOR_GB`, config, 10 GiB by default), at the start and again before and after every step, the con-* checkers included; shown only when it fails. A disk ERROR wins over any FAIL (a failed write can look like a failed check). Not seen: a disk that fills and frees itself again between two checks | A run whose writes may fail (ERROR, never a verdict) |
| `toolchain` | The digest of the Lean toolchain tree (`scripts/tree_digest.sh`) equals the host's pin (`FV_LEAN_TC_TREE_SHA256`), when set; shown only when it fails | Another Lean toolchain than the pinned one (BLOCKED) |
| `lock` | `LOCK.sig` verifies, its signer matches the pinned fingerprint, and the trusted files equal the manifest (optional `--git-base` diff gate). Failure means BLOCKED and nothing is audited | Edits to the challenge or build config; a lock rewritten without the operator's key |
| `lint` | On the gate's copy of `spec/solution`: no sorry/admit/axiom/native_decide/extern/implemented_by/metaprogramming; files ≤ 1000 lines; only `Solution*.lean` | Policy violations, early |
| `held_out` | The locked files, copied once into a read-only content-addressed store and verified against the manifest; every tree is staged from there | A writer changing the trusted files after the check |
| `staged` | Every staged tree (its locked and staged solution files) re-hashed right before the builds and before every step that reads it, and the gate's solution copy before each staging; no unlisted file, no `.lake` before the first build | A writer in the run directory between the gate's steps |
| `netns` | The audit runs in a fresh network namespace (`sudo unshare --net`, then setpriv back to the user) | Network access during verification |
| `config` | `comparator.json`'s `permitted_axioms` equal the harness policy (`propext, Quot.sound, Classical.choice`); otherwise ERROR and the audit stages SKIP | A widened axiom whitelist |
| `comparator_native` | `lake comparator --paranoid`: Lake builds and exports in bwrap, compares statements structurally, checks the axiom whitelist, then runs leanchecker, leanchecker-paranoid, lean4lean, nanoda, con-leche and con-ron | Weakened or shadowed statements, axioms, kernel bugs |
| `export` | The gate's own bwrap builds. The challenge comes from a solution-free tree. Writes inert NDJSON exports | Solutions that do not build |
| `spec_sat` | Method (a), on the trusted tree (`prover/FvSpecCheck.lean`): each statement with leading hypotheses has a proved `<name>_sat` companion showing they hold together (hypotheses inside a conjunction or behind a definition are not seen), with permitted axioms only; statements that `decide`/`rfl` close alone are listed. That list (TRIVIAL) is a hint, not the check for vacuous hypotheses: a statement with `(hf : False)` beside a satisfiable hypothesis is not listed. The companion must be declared with `theorem` (`NOTHEOREM` otherwise), and every accepted companion is checked again by con-leche and con-ron from an export of the trusted tree (`SPEC-REPLAY ERROR` and stage ERROR otherwise). The spec lint runs first (`SPEC-LINT`, ERROR). SKIP for a lock without `spec_methods` (CLOSE then needs `--reduced-coverage`) | Vacuous statements (hypotheses that never hold) |
| `spec_mutation` | Method (b) (`scripts/spec_mutate.py`, `prover/FvMutCheck.lean`): the locked `Mutants.lean` is the generator's output; every mutant, in place everywhere in the model file (a helper outside it keeps the original), is ruled out by a kernel-checked counterexample to one statement (a theorem), or declared equivalent with a reason and, optionally or where the lock says `"equivalent_proofs": "required"`, a proved `∀ args, mutant args = original args`; every function with a mutation site is mutated, except an `&&` or `||` whose swap would regroup its expression (`a && b && c`), which is listed as unmutated (the `Mutants.lean` header's `-- unmutated:`, `spec_mutation.json` `unmutated_sites` and the closure) and is a site again when written with parentheses; the places that no pattern changes (`*`, `/`, `%`, `^`, the bit operators, most numbers, match arms, an `if` on a flag) are counted for each function (`SPEC-MUT-PASSED-OVER`, `spec_mutation.json` `passed_over` and the closure), by a reading of the text and with no effect on the verdict; a function is read with its auxiliary definitions (the structural-recursion body, the well-founded wrapper, where- and let-rec helpers); every definition of the model module must be one the generator reads (a where- or let-rec helper is told by Lean's declaration ranges), and a model in a form it does not read (a `def` after a comment closed on its line) is refused; a quoted «name», a raw string literal or an interpolated string in the model's code is refused too, and so is a where- or let-rec helper of a theorem or an instance (it is no model function's); every read definition's operator sites (per kind, the unmutated ones included) are counted in Lean too and must be as many as the text's, while the literal sites (`:= 1`, `= true`) rest on the text reading (so a count that differs is refused: Lean counts more for an operator written without spaces such as `n+1`, a structure field default or a default argument the elaborator puts into a function, or a dependent match motive; fewer for an operator in `termination_by` or `decreasing_by`, a `have` or binder type, an implication's antecedent or a bounded `∀`, or an optional argument's default); a character literal holding a quote, a string with a brace and a `/--/` or `/-!/` comment are refused; so are a prefix `and`/`or`, an unspaced `&&` or `||`, one in a structure declaration or a definition's header (the and/or sites a count could otherwise not tie to the text), and two model definitions with one short name; a definition's header ends at its first `:=` outside brackets or its first equation arm; a known limitation: an unmutated `&&` or `||` site is counted, not located, so a hostile spec can make Lean's count of and/or occurrences match the text's while a different and/or (for example one that unification fills in from a theorem's statement) is neither mutated nor listed; whatever the mapped functions use through the spec's own modules (an instance, a root-level definition) must not use a mapped function unless it is copied; a `local instance` (Lean keeps no module entry for it) reads as a definition the generator does not read and is refused; logic in instance bodies and in structure field defaults (`Cfg.limit._default`) is not mutated; the copies and the mutant's one change, its instances included, are checked on the elaborated terms; the spec lint runs first, and every accepted kill and equivalence proof is checked again by con-leche and con-ron (`SPEC-REPLAY`) | Statements too weak to tell the model from a changed one |
| `spec_code` | What the compiled model, the fuzz oracle, may rest on (`prover/FvCodeCheck.lean`), in every module Lake compiles from the locked tree, the oracle's included: whatever could be a `csimp` theorem (`@f = @g` between two constants, tagged or not; a listed theorem of that form only if it is tagged) rests on the permitted axioms only, and so does every constant, of whatever kind (it may also rest on a listed theorem), but the listed theorems themselves and a name of `definition_names` that is not exported; no exported C name is one that Lean's shared libraries or the host's libc, libm, libstdc++ or libgcc define, or one reserved for the runtimes (`lean_`, `l_`, `lp_`, `initialize_`, `_`), libFuzzer or the harness. It does not compare them with the implementation's own C names (stated limits). It lists the `opaque` and `partial` definitions (`OPAQUE`): the oracle runs them, and no theorem can say what they return. It reads terms as compiled; it does not replay these proofs through the kernels, and it does not look for `implemented_by` or `extern` (the spec lint refuses those words) | An oracle that runs another function than the one the proofs speak about |
| `comparator_export` | `lake comparator --*-from-export` on those exports (without `--paranoid`: structure, axioms and leanchecker) | Weakened or shadowed statements, axioms, from independent exports |
| `con_leche`, `con_ron` | Bundled checkers on the solution export. PASS requires exit 0 and `accepted N declarations` | sorry, custom axioms, native_decide, kernel bugs |
| `con_leche_compare` | con-leche master `--compare challenge solution` | Statement mismatch, shadowed definitions |
| `lock_copy` | The gate's copies of the lock, re-hashed once more before the verdict (earlier re-checks block at the step they guard); shown only when it fails | A lock copy changed during the run (BLOCKED) |

Facts the policy rests on, verified on Lean v4.36.0:
- Lean 4.36 removed `Lean.trustCompiler`, `reduceBool`, `ofReduceBool` and `ofReduceNat`.
- `native_decide` now emits an auxiliary axiom per use. comparator calls it illegal, and con-* decline it.
- con-leche and con-ron install a declaration named `Lean.trustCompiler : True` as sound by design, so only the comparator whitelist rejects it.
- con-leche and con-ron check consistency, not statement equality. A weakened statement passes them; comparator and `--compare` catch it.

## Signed SPEC_LOCK and the residual risk

A lock is three files in `locks/`, plus a pin:
- `<name>.sha256`: the manifest;
- `<name>.sha256.sig`: an `ssh-keygen -Y` signature, namespace `fv-spec-lock`;
- `<name>.allowed_signers`: the signer's public key, restricted to that namespace;
- the signer's fingerprint, pinned in `config/signer_pins.txt`.

`scripts/spec_lock.sh check` enforces three things in order. Any failure is BLOCKED (exit 2) before anything is audited:
1. **Signature**: it verifies against the allowed signers. A missing, foreign or bad signature fails.
2. **Pin**: the signer's fingerprint equals the pin, or `--expect-fingerprint`. A missing pin also fails.
3. **Content**: the trusted files equal the manifest.

The signer line `SPEC-LOCK SIGNER principal=… fingerprint=… pinned=… match=…` is the first line of
the gate's output. It is also the first key of `verdict.json`, and the first line of `closure.md`
and `closure.json`.

**For a real project, the operator signs on their own terminal**, with a key that never leaves it:

```sh
scripts/spec_lock.sh lock <project> locks/<name>.sha256          # anyone: writes the manifest
ssh-keygen -Y sign -f ~/.ssh/<operator key> -n fv-spec-lock locks/<name>.sha256   # operator only
ssh-keygen -lf ~/.ssh/<operator key>.pub                         # operator states this fingerprint
```

The operator's public key goes into `locks/<name>.allowed_signers` as
`<principal> namespaces="fv-spec-lock" ssh-ed25519 AAAA…`. The fingerprint, as the operator
states it in their own words, goes into `config/signer_pins.txt` and into the orchestrator's record.

All nine shipped locks (the conservation fixture and eight examples) use one labelled **FIXTURE-ONLY** test key held by the operator
(`SHA256:EmXiwEp2jW2f5AbYPRi2tar6vFIszgKTTtdnD2dQ+zs`). It must never be pinned for a real project. The earlier fixture key
(`SHA256:R6l4…`) is retired.

**Residual risk, stated plainly.** If synthesis agents share an OS user (here with passwordless sudo on the gate host) and a
repository identity with the gate operator, as in the reference deployment, then an agent can replace a challenge
together with its lock, signature, allowed-signers file **and** the pin. The gate then passes:
nothing in-band can stop that.

What remains is detective:
- The signer fingerprint printed first in every report would differ from the operator's.
- The pin change is a visible diff in `config/signer_pins.txt`.
- The control suite compares against a recorded constant (control `c5d_key_swap`).

**The run directory has the same limit.** The gate and the prover run as one OS user on the reference host, so a
process of that user can edit the run directory between a check and the read it guards. The gate narrows that
window: the lock files are copied once and tested again after the copy, the locked files come from a read-only store,
the solution is copied once, the staged trees are re-hashed right before each build and audit step that reads them,
and the solution copy before each staging. Since v0.3.4 the lock copies are re-hashed before the held-out step,
before every step that reads a tree and before the verdict (the staging reads them right after the held-out check), and CLOSE
refuses a closure whose lock digest or solution files differ from the ones the gate audited. Within a step (between
the last check and the read itself), and for a writer who also edits the gate's own records, nothing in-band can
close it; only a separate user for the gate would.

**The final assurance is the operator's ten-second check:** the fingerprint on the first line of
each CLOSE report must equal the one they stated. A report whose fingerprint differs is void.

Optionally, the operator can register the key as a GitHub SSH signing key in the web UI. Commits
that touch `spec/challenge/` or `locks/` then show "Verified". The agents' token has no
key-admin scope, so it cannot add signing keys.

## Verify a release tag

Release tags from v0.4.0 on are signed by the operator with a release key that never signs a spec lock. Its public
key is in `docs/release-signers` (fingerprint `SHA256:5G399uDfSK3W9eGKawFXsdrm9M/sFj8qcBmzO0dZ1bs`). From the
repository's top directory:

```sh
git -c gpg.ssh.allowedSignersFile=docs/release-signers tag -v v0.4.8
# Good "git" signature for release@fv-harness with ED25519 key SHA256:5G399uDf…
```

From v0.4.0 on, any other signer, or none, means the tag is not a release of this repository. The tags v0.1.0 to
v0.3.5 were signed with the release host's commit key (see the CHANGELOG).

## Threat model

- **Bound to the record.** Changes after COUPLE to the project, the implementation, the binding and the corpus. The
  caller's environment: only an allowlist reaches the run; the caller's FV_* settings are kept and every value is
  recorded; each is compared with a clean evaluation of `config/` except FV_ROOT, FV_CPUSET, FV_JOBS, FV_NICE, FV_REQUIRE_LANGS, FV_NO_CLASSIFY (judged on
  its own), the guard settings and the test hooks, and CLOSE refuses a record with any override. The gate compares
  the config values it trusts the same way (`FV_LEAN_TC_TREE_SHA256`, the disk floors, `FV_PERMITTED_AXIOMS`; besides
  `FV_SIGNER_PINS` and `FV_LOCK_STORE`, which are overrides whenever set) and records any difference in `verdict.json`
  `settings_overrides`, which CLOSE refuses. The resolved toolchain paths are recorded,
  not compared: a caller who sets FV_ROOT relocates the toolchains without an override (stated limit below), but cannot
  pin the relocated tree's digest in place of the host's. Git
  object replacement, the caller's GIT_* variables and the global and system git configuration.
- **Not defended against.** A process running as the same OS user that rewrites the harness itself, the toolchains,
  or the gate's run directory while the gate runs: the checks narrow that window but cannot close it. The complete
  fix is a separate gate user (planned).
  CLOSE refuses a task unless the harness was clean, and the same commit and files, before and after AUDIT, before and
  after COUPLE, and while it closes (control c173). That catches a script edited and forgotten, or edited and put back
  between two steps. It does not stop someone who means to get past it: the harness, the prover and the task directory
  belong to one OS user, so whoever can edit a gate script can also edit `formal_task.py`, the deployment's manifest or
  the task's `state.json`, or undo an edit within one step.
- **Bound by signature (v0.4.0; the binding of every language since v0.4.3).** The files of the fuzz directory, and for a
  TON-TVM spec the code cell and the TON toolchain too, are pinned in `spec/coupling.pins`, locked and signed with the spec.
  A task whose binding the owner has not signed closes only with a recorded reason (`docs/LANGUAGES.md`). The Lean and Python toolchain trees are
  recorded by digest and refused when they differ from the host's pin.
- **Stated limits (open):**
  - one C function on both sides (control c180) is not seen in these cases: a library that the implementation opens
    while the campaign runs (`dlopen`); a header of the implementation that redirects some of the uses of an export in
    one file of the binding and not all, by a C++ overload, by a macro that is defined between two uses, or beside a table
    of functions inside a function; a redirect of an export that the file calls by a namespace's name; a call of an
    export in a header that the implementation generates into the build directory, which counts as the binding's; a library
    that only a remote worker's host has. Give the exports a prefix that the implementation does not use, such as `fv_` (the harness
    keeps `fv_bytes_` for itself). Refused though harmless, and rare: a source of the binding that is generated into the
    build directory, or compiled into a static library, and calls an export; a variable or a field with an export's name in one of
    several files; list files that only lld knows, a
    toolchain's own linker scripts outside the system's directories, a link line that rustc puts into a file for its
    length;
  - files read outside the recorded directories (an absolute include path, Rust `include!` of an outside file, a
    Python import from outside); for Go, a package from outside the implementation directory, a cgo preamble with
    code or flags, non-Go sources and a libfuzzer-only file are refused (`docs/LANGUAGES.md`, Go);
  - Go: files the fuzz build leaves out by build tag (`!cgo`, other platforms) are not fuzzed, and the Go runtime's
    own packages may not be instrumented (`docs/LANGUAGES.md`, Go);
  - Rust and EVM: a library that lay ready and that a build script links is not named behind the PASS, as it is in C, C++ and Go;
  - the Cargo registry and Cargo/rustup configuration outside the recorded directories;
  - the gate records neither FV_ROOT nor the paths of the checkers it selects: the Lean toolchain tree (the kernel and
    the bundled checkers) is compared with the host's pin only when FV_LEAN_TC_TREE_SHA256 is set, and con-leche master
    (outside that tree) is recorded only by its hash in `verdict.json` (`provenance`), which nothing compares with a pin;
  - a repository's own git configuration (`core.fsmonitor`, filter drivers) and the user's git attribute and ignore
    files, which still apply to CLOSE's git and to the gate's `--git-base` diff gate;
  - a direct gate run takes its tools (sha256sum, ssh-keygen, git, python3, jq, sudo) from the caller's PATH; every bash
    script of the gate is `bash -p` (no BASH_ENV or exported functions; TMOUT, FUNCNEST and POSIXLY_CORRECT unset), and
    formal_task runs the gate with the system PATH;
  - a content-named corpus file read as code builds or runs code the closed commit does not hold, and still closes.
    Since v0.4.3 the fuzz-only check refuses, before any input runs, a C, C++, Rust, TOML or CMake file that spells such
    a name (`#include "corpus/<sha1>"`; control c175 (o)). It reads the implementation in C, C++ and Rust, and the fuzz
    directory in the C, C++, Rust, Go and EVM lanes. Still open: the Python, TRON-TVM, TON-TVM, Java, Kotlin and
    JavaScript lanes, CMake files included (`runpy.run_path`), and a name that a macro or a build script makes.
    Content-named corpus files are bound by SHA-1, up to collisions.

  The compiler, cmake and system libraries come from the system PATH and /usr; their versions are recorded, their
  ownership is not checked.

## Security model

The security boundary of the gate is these four parts:

- **The jail.** Every build and run of a spec's or a solution's code is offline, in a sandbox with its own network
  namespace. The trusted files are read-only there. Lake's own workspace step (`lake env`, run by `lake comparator`)
  runs in Lake's sandbox with the network, over the locked `lakefile.toml`. That step also sees /run and /var. The
  gate requires, as its own check before any build, that the locked tree hold no `lakefile.lean`, that the lakefile
  have no `require`, and that the manifest list no packages. So no Lean code of the spec or the solution runs in that
  step, and nothing is fetched.
- **C before S.** The gate takes the trusted files from the held-out copy of the signed lock and checks them. Only
  then does it stage the solution beside them.
- **The comparator.** The solution's theorems must be the Challenge's statements, and they may use no axiom outside
  the permitted list.
- **The kernels.** Lean's kernel and the independent checkers con-leche and con-ron check every proof again.

The two policy lints (`scripts/solution_lint.sh`, `scripts/spec_lint.py`) help the signer and the solution's author.
They are not part of that boundary. They refuse the forms of build-time code they know: `#eval`, `run_cmd`, `run_tac`,
macros and notation, initializers, imports outside Init, Std and the project, and the doc-comment code blocks of
`doc.verso`. They refuse `unif_hint`, `binder_predicate`, `include_str`, `by_elab` and the `simproc` commands too: each
changes how later text is read or proved, or reads a file, and the statement does not show it. The list is not
complete. They also refuse text whose reading they cannot be sure of, such as a comment marker or a quote right
after a symbol. Lean's parser recovers from errors in ways that only Lean's own reading reproduces, so a text with no
finding may still hide code. The gate does not build a solution that the solution lint refuses.

Known limit: build-time code in a SPEC that the spec lint misses runs in the jail when the gate builds the spec.
Examples are an `#eval`, a macro, or a tactic run at elaboration. Such code cannot write outside its own run directory,
and cannot reach the network. It cannot reach the lock store either while the lock store sits under /home, its default
place. It can read the files outside /home, /root, /tmp, /run and /var that the gate's user can read, through its own
uid or its supplementary groups. So keep FV_ROOT under one of those five, usually a home under /home: neither the
gate's jail nor the fuzz lanes' jail masks FV_ROOT by its own path, and elsewhere its other contents (other projects'
tasks, runs and solutions) can be read in both jails. The gate's builds have no time or memory cap yet, so such code
can still use up the host's CPU or memory. It can change what the build produces for the spec itself: its statements
and the checks run on them. Build-time code in a solution that the lint misses also runs in the jail. The comparator
and the kernels judge what it produced. The signer must read the whole spec text before signing; the lints help with
that reading but do not replace it. A gatekeeper on Lean's own parser is planned: it would allow only listed syntax kinds,
and a parse error would be a refusal.

## Oracle bridge and differential fuzzer (Module 5)

Pure state-transition functions are exported from **`spec/challenge/`** with `@[export]`. They
take and return 64-bit values and reduce outputs mod 2^64, matching C++ unsigned arithmetic.
`fuzz/run_fuzz.sh` checks the spec project against its lock, copies only the locked files, and
builds the Lean library's static facet from that copy itself, before any step of the project. So the oracle never sees
`spec/solution/`.

`lean_oracle_library()` links that library with `libleanshared` and generates `fv_oracle_init()`.
`add_diff_fuzzer()` compiles `diff_oracle_template.cpp` against a binding header under
`-fsanitize=fuzzer,address,undefined`.

What the template does:
- Inputs are structure-aware: an initial state, then 1–64 operations or one operation repeated (saturation).
- Values favour boundaries: 0, 1, 9999/10000/10001, 2^32, 2^63, 2^64−1 and their neighbours.
- The binding's `same` compares the states after every step; where it says "equal", the driver looks itself: at the
  values in the campaign, and at the printed text or the listed values of the inputs that the campaign kept, not of all it ran
  (`docs/LANGUAGES.md`).
- A mismatch prints both states, writes `mismatch-<hash>` and exits 86.

What `run_fuzz.sh` does:
- Checks vendored harness files. A project's fuzz directory lies outside the spec lock, so a copy of
  `LeanOracle.cmake` or `diff_oracle_template.cpp` there must match the harness's copy at the commit
  its "Vendored from fv-harness <commit>" header names (`fuzz/check_vendored.sh`,
  `fuzz/VENDORED.sha256`); otherwise COUPLE FAILs before anything is built. Both hashes go into
  `fuzz.json` and the closure bundle. Control `c8_vendored_tamper` covers it. The project's own
  `binding.hpp` and `CMakeLists.txt` are agent-side unless the spec owner signs them (`spec/coupling.pins`): review them
  like any other test code.
- Applies per-project limits from `fv.toml` (`timeout`, `rss_limit_mb`, `malloc_limit_mb`, `report_slow_units`). Leaks, hangs and unbounded growth FAIL with their own detail (`LEAK`, `HANG`, `OOM`); see `docs/DESIGN-NOTES.md` §6.
- Replays the persisted corpus first (regression).
- After the campaign, classifies the corpus for the reviewer (labels only, never part of the
  verdict). This is a separate replay through the oracle alone; the C++ is not called. It
  reports which edge cases were exercised:
  - boundary values of the fields the binding declares;
  - empty, single and tied collections;
  - exact vs remainder-boundary divisions;
  - outcome labels;
  - the project's own domain classes from `classes.hpp` (C++), `fv_class!` (Rust, EVM) or
    `classes.py` (Python, TRON-TVM). For Rust, EVM, Python and TRON-TVM each predicate is checked
    against the source that ran; for C++ the header is recorded by sha256 but not yet checked
    against the build (planned).

  Before that, a class-guided retention pass generates inputs from the oracle alone, with a fixed
  seed and an execution budget. It keeps one input per class, and the verdict binary replays each
  of them; a finding there is a FAIL. Classes with 0 hits are listed as **NOT EXERCISED**: not
  generated in that budget. A review deck of the smallest example per class goes to
  `classify/review_deck.md`. Controls `c9_edge_not_exercised` and `c68`–`c71` prove a gap is
  reported, per language. See `docs/DESIGN-NOTES.md` §5.
- Runs `-runs=N` (default 10^6) or `-max_total_time=S` (CI: 60).
- On PASS, merges new coverage into `fuzz/corpus/`.
- On FAIL, adds the reproducer to the corpus, so replay keeps failing until the C++ is fixed.
- Exit codes follow the gate: 0 PASS, 1 FAIL, 2 BLOCKED, 3 ERROR. Summary in `fuzz.json`.

Notes from bring-up on Lean 4.36:
- Each module initializer starts the runtime itself (`lean_initialize_runtime_module` is no
  longer in `lean.h`).
- LeakSanitizer reports 128 B in 12 objects at exit. These are GMP-backed big-natural constants
  that `Init.Prelude`'s initializer builds once and keeps for the life of the process.
- The template runs the runtime start, the module initializers and one warm-up oracle call (big
  values) inside `__lsan::ScopedDisabler` in `LLVMFuzzerInitialize`. Only allocations made in
  that block are exempt. There is no suppression file and no pattern that could match
  production frames.
- Measured: 0 leak reports over 10^6 runs.
- Control `c7_lsan_leak` proves production leaks are still caught. Its production header leaks
  32 B per call; LSan must report it with its `ledger.hpp` frame, or the suite fails.
- After the Lean runtime installs its signal handlers, libFuzzer's abort path crashed inside
  ASan. Hence the template exits 86 and writes the reproducer itself.

## Usage (on the gate host)

```sh
scripts/spec_check.sh --project PROJECT --out DIR         # spec author, on a draft: do the kills and companions hold?
scripts/spec_lock.sh lock PROJECT locks/NAME.sha256     # spec author, at SPEC_LOCK
scripts/verify_proof.sh --project PROJECT --lock locks/NAME.sha256 [--out RUNDIR]
tests/harness_fv_controls/run_controls.sh [OUTDIR]       # acceptance controls (--part NAME: one part, not countable as the suite)
scripts/synth_sandbox.sh --project PROJECT [--net] -- lake build Solution
fuzz/run_fuzz.sh --lean-project fixtures/conservation --lock locks/conservation.sha256 \
  --cmake-dir fixtures/conservation_cpp/fuzz --target diff_transfer [--time 60 | --runs 1000000]
```

## Live LSP and Tier-2 prover (Modules 1 and 3)

The registration, policies, hook and tool are in `agent-config/README.md`.
- `scripts/lean_lsp_mcp.sh` serves `lean-lsp-mcp==0.33.0` inside the synthesis sandbox, with the remote search tools removed.
- `scripts/preflight_lake_build.sh` warms `lake serve`.
- `prover/dispatch.sh` is `dispatch_local_prover(file, lemma_name, budget)`:
  - K samples from the chat-completions-compatible endpoint (`/v1/chat/completions`) in `config/tier2.env`;
  - each candidate is spliced under the lemma's original statement, policy-linted, compiled, and its axioms checked;
  - up to `TIER2_ROUNDS` repair rounds with compiler messages; first success wins;
  - exit 1 is a wall event (escalate to Tier 1).
- Escalation budget is per task (`formal_task.py init|set --budget K --max-attempts N
  --same-failure-wall on|off`), default 1 attempt × K = 4 from `config/tier2.env`. A stub walls at
  once when every sample of an attempt failed the same way. Counters: `tier2_stats` in the task and
  the closure bundle. See `docs/DESIGN-NOTES.md` §1.
- `prover/tier2_server.sh start|stop|status fast|local` runs one llama-server profile on the gate
  host (one at a time on a 6 GB card): 127.0.0.1 only, CPU-pinned, all layers on the GPU.

### Production Tier 2: the cascade

`TIER2_CASCADE="fast main"` in `config/tier2.env`. A stage whose endpoints do not answer is
skipped without spending budget; the first stage that closes the lemma ends the cascade.

| Stage | Model | Where (reference deployment) | Endpoint (from the gate host) | Prompt | K / rounds |
|---|---|---|---|---|---|
| `fast` | DeepSeek-Prover-V2-7B Q4_K_M | gate host, RTX 3060 6 GB, `tier2_server.sh start fast` | `http://127.0.0.1:8082/v1`, 1 slot, ctx 6144, q4_0 KV | code only (`plain`) | 4 / 1 |
| `main` | Goedel-Prover-V2-8B Q6_K | remote GPU host, RTX 3060 12 GB per instance, `fv-tier2@<instance>` | `http://127.0.0.1:18100/v1` through the relay, 4 slots, ctx 4 × 8192, q8_0 KV | proof plan then code (`cot`) | task K / 3 |
| `local` (fallback) | Goedel-Prover-V2-8B IQ4_XS | gate host, `tier2_server.sh start local` | `http://127.0.0.1:8081/v1`, 1 slot | `cot` | task K / 3 |

Measured in the reference deployment:
- `fast`: 68 tok/s decode, about 1 s per sample, 4.9 of 6.1 GB VRAM.
- `main` per instance: 46 tok/s on one slot, 99 tok/s aggregate over 4 concurrent requests, 8.7 of 12.3 GB VRAM.

A stage's `BASE_URL` may list several endpoints serving the same model (space-separated). The
stage's samples are then spread over the endpoints that answer, `SLOTS` per endpoint. Each sample
logs its endpoint, and the report counts samples, rounds, closures and tokens per endpoint.

**Deployment of the `main` stage.** Site values live in `config/hosts.env` (copy
`config/hosts.example.env`).
- **Remote GPU host** (`prover/remote/`):
  - `fetch.sh` downloads and verifies the pinned files: the official llama.cpp b12387
    `ubuntu-cuda-12.8-x64` release, its cudart bundle and the model.
  - `install.sh` unpacks them into `~/fv-tier2`; no packages, no compiler.
  - `install.sh --unit` renders the system unit template `fv-tier2@.service.in`, one instance per GPU:
    - the GPU is pinned by UUID (`instances/<instance>.env`, see `instance.example.env`);
    - it is bound to `127.0.0.1`;
    - limits: `Nice=10`, `CPUQuota=400%`, `MemoryMax=16G`;
    - the model sha256 is checked on every start.

  Rollback: `sudo systemctl disable --now fv-tier2@<instance>`.
- **Relay** (`prover/relay/`), for sites where the gate host cannot reach the GPU host but a third
  host reaches both. The user unit `fv-tier2-relay.service` runs `relay.sh`, which holds two ssh
  forwards per port, both bound to 127.0.0.1:
  - `-L` from the relay host to the GPU host;
  - `-R` from the gate host to the relay host.

  Its ssh options are `ExitOnForwardFailure=yes`, `ServerAliveInterval=30`,
  `ServerAliveCountMax=3` and `BatchMode=yes`, with `Restart=always` and `RestartSec=10`.
  Afterwards, check with `ss -tlnp` on all three hosts that nothing listens on a LAN interface.
  **Rollback: `systemctl --user disable --now fv-tier2-relay`.**

### Tier-2 model provenance

All GGUF files are **community** quantizations (mradermacher), not first-party. Each server checks
its file's sha256 on every start.

| File | Source revision | Bytes | sha256 |
|---|---|---|---|
| `Goedel-Prover-V2-8B.Q6_K.gguf` (main) | huggingface.co/mradermacher/Goedel-Prover-V2-8B-GGUF @ 43fab68ec71738a75b0a84738e18b222d2d4e249 | 6,725,899,520 | `43a23c094fd495304726f1471a9e10ca48997573278e306a555be1d3371aff3a` |
| `Goedel-Prover-V2-8B.IQ4_XS.gguf` (local) | same revision | 4,593,296,640 | `e948e3a8a8077a3a4bb50d0291d394b291f6eaf8fb8b73d909e9f0b1b5352602` |
| `DeepSeek-Prover-V2-7B.Q4_K_M.gguf` (fast) | huggingface.co/mradermacher/DeepSeek-Prover-V2-7B-GGUF @ 23686f34b32c167b32dfe84e612c5b15fb5554eb | 4,223,362,016 | `1bcf1bd12cc8638c957a41818548019a686e37dadd3aa44cdf3a78e443182a44` |

**Goedel-Prover-V2-8B.**
- Weights: huggingface.co/Goedel-LM/Goedel-Prover-V2-8B, revision dfd02e6271a58375dfbf3ece0175277cf6b6a89a.
- Licence: Apache-2.0. Base model: Qwen3-8B.
- It was trained on Lean 4.9-era Mathlib, so expect name drift against Lean 4.36.

**DeepSeek-Prover-V2-7B.**
- Weights: huggingface.co/deepseek-ai/DeepSeek-Prover-V2-7B, revision a8d9e14432b2e8dd9df2a4d4e70f1ba9bc8d9b7b.
- Architecture: Llama, 30 layers, 32 KV heads (no grouped-query attention), built on
  DeepSeek-Prover-V1.5-Base.
- **Licence, as the source states it.** The two statements in the repository differ:
  - the `LICENSE` file at that revision is the MIT licence;
  - the model card says "The use of DeepSeek-Prover-V2 models is subject to the Model License",
    linking a `LICENSE-MODEL` that is not in the repository.

  The badge on the card points to the DeepSeek Model Agreement, the DeepSeek Model License with
  use-based restrictions. The harness treats the model as under that more restrictive licence.
- **Your call.** The reference deployment uses the 7B only, as the cascade's first pass, after its
  operator reviewed the licence: it restricts only listed prohibited uses, and proof search is not
  among them. Review it for your own use; the cascade runs without the `fast` stage if you drop it.

## Host prerequisites (gate host, as installed 2026-11-21; versions re-checked 2026-11-29)

| Component | Version / pin | How |
|---|---|---|
| OS | Ubuntu 26.04.1 LTS, kernel 7.0.0-44 | — |
| Lean | v4.36.0 release, commit 611c117b (`lean-4.36.0-linux.tar.zst`, pinned by sha256); elan 4.4.0 from its pinned release tarball | `scripts/fetch_pinned.sh`, then elan under `$FV_ROOT/elan`; pins in `config/pins.env` |
| con-leche master | 5ea446d5c79d23ef1f954215d094db2162f1ab6f, binary sha256 f38aae26…db4f | `lake build con-leche` in `$FV_ROOT/src/con-leche-master` |
| bubblewrap | 0.11.1 (distro); unprivileged through Ubuntu's `bwrap` AppArmor profile | preinstalled |
| clang / libFuzzer | Ubuntu clang 21.1.8; cmake 4.2.3 | preinstalled |
| CUDA | nvidia-cuda-toolkit 12.4.131~12.4.1-8 (nvcc V12.4.131), nvidia-cuda-dev 12.4.127~12.4.1-8, libcudart12 12.4.127~12.4.1-8, libcublas12 12.4.5.8~12.4.1-8; driver 580.178.04 untouched | apt, `--no-install-recommends`: 47 new packages, 0 upgraded, 0 removed |
| nvcc host compiler | g++-13 13.4.0-10ubuntu1 (the system default stays gcc 15) | apt (dependency of the toolkit) |
| ripgrep | 15.1.0-1ubuntu1 | apt |
| uv | 0.13.9 (tarball sha256 a7fbaff2b9a271d85c1bdb540941090fd1ce011797b4abeb48e4dcd39c2471d5) | standalone in `$FV_ROOT/bin` |
| lean-lsp-mcp | 0.33.0 (leanclient 0.13.2, mcp 2.2.0, Python 3.14.4) | `uv tool install` under `$FV_ROOT/uv` |
| llama.cpp | b12387 = a956a852c9c8bc1fb07206364838ddef299178c0, CUDA sm_86 | `$FV_ROOT/src/llama.cpp`, built with the web UI off |
| Other | jq, python3, bc; passwordless `sudo` (only for `unshare --net`); the gate account not in the `docker` group | preinstalled |
| Language toolchains (installed later) | Go 1.27.4; Rust nightly-2026-11-10 with cargo-fuzz 0.13.2; Atheris 3.1.0 on Python 3.14.4; Temurin JDK 21.0.13.1+2 with Jazzer 0.30.0 and kotlinc 2.4.21; Node.js 24.22.3 with Jazzer.js 4.0.0; solc 0.8.39; java-tron GreatVoyage-v4.8.2.4 with Temurin jdk8u514-b01 and the TRON solc fork 0.5.18; TON release v2026.10 (libemulator, fift, func), FunC 0.2.0 and tycho-vm 0.3.7 | user-local under `$FV_ROOT`; pins in `config/pins.env`, steps in `docs/LANGUAGES.md` and `docs/TRON-TVM-REFERENCE.md`; the TON-TVM install is host-bound (pins and scope in `docs/TON-TVM-REFERENCE.md`) |
