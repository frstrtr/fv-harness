# Changelog

Newest first. Release tags (signed) and their dates:

| Release | Tag date | Notes |
|---|---|---|
| v0.3.3 | 2026-11-27 | |
| v0.3.2 | not tagged | on `main` and run by the public CI, but not tagged; v0.3.3's notes include "Upgrading from v0.3.2" |
| v0.3.1 | 2026-11-26 | |
| v0.3.0 | 2026-11-23 | |
| v0.2.1 | 2026-11-23 | |
| v0.2.0 | 2026-11-23 | |
| v0.1.0 | 2026-11-23 | first public release |

The sections below are the release notes as they appeared in the README up to v0.3.3. v0.1.0 and v0.2.0 have no
release notes.

## Changes in v0.3.3

- **The gate audits the locked files, never what the working tree holds later.**
  - Before v0.3.3, `verify_proof.sh` checked the trusted files against the signed lock and only then, after the lint,
    copied them from the project into its run directory without hashing the copies; it also checked the lock file
    in place, so a lock swapped during the check, or a run directory prepared beforehand, could feed it other content.
  - Now the run directory must be new (an existing `--out` is BLOCKED). The lock, its signature and its allowed
    signers are copied into it (never through a symbolic link; each copy is tested again after the copy, so a link
    put in place meanwhile is BLOCKED), and the signature, the content check, the staging and the verdict's digest
    all read those copies, which are re-hashed once, before the held-out step. An unreadable lock file is ERROR, with
    a verdict.
  - `spec/solution` is copied once into the run directory, and hashed. The lint reads that copy, and the full and
    native trees are built from it, checked again before each use. Before, the lint read the project and the
    solution was copied from the project twice afterwards, so a prover racing the gate could pass the lint with
    one file and have another built.
  - After the check and the lint, the locked files are copied into a content-addressed store
    (`$FV_ROOT/lock-store/<manifest sha256>`, or `FV_LOCK_STORE`), their files made read-only, and verified against the
    manifest; a copy that differs is BLOCKED; an entry that no longer matches is moved aside and rebuilt.
  - Every staged tree (trusted, full, native) comes from that store; before the audit and again right before each
    step that reads a tree (comparator, exports), every locked and staged file is re-hashed and any file the staging
    did not put there (or a `.lake` before the tree's first build) is BLOCKED. A writer with the gate's own user id
    can still race the steps themselves; that residual is documented.
  - New stages: `held_out` and `staged`. Test hooks (`FV_TEST_HOOK_GATE_EDIT`, `_GATE_EDIT_STAGED`, `_LOCK_SWAP`,
    `_LOCK_LINK`, `_LOCK_COPY_EDIT`, `_LINT_SWAP`, `_INNER`) simulate the writer for controls c115, c117 and c118;
    any hook set is recorded in `verdict.json` (`test_hooks`), and CLOSE refuses the run.
  - `formal_task.py audit` names the stage that blocked (the lock check, the held-out copy, a staged tree) instead
    of "trusted files changed".
- **A retention stop is never lost, and never passes.** v0.3.2's public CI showed that on Ubuntu 24.04 (clang 18),
  libFuzzer can die inside its own crash handler (AddressSanitizer `CHECK failed: asan_report.cpp:198`, exit 139)
  before writing the input it stopped on, so the stop was not replayed and the run passed (c89, c112 there).
  - The C++ classify build now writes each input to `FV_CLASSIFY_RETAIN_CURRENT` before running it; a stop libFuzzer
    could not record is taken from there and replayed by the verdict binary. If the verdict binary also dies without
    a reproducer, every input of that replay is kept as a candidate and the detail says so; any file the replay
    writes other than a slow unit (libFuzzer's `retain-*`, the oracle's `mismatch-<hash>`) is the reproducer.
  - Fail closed: any non-zero exit of the generation (a signal, a sanitizer report, a leak, "fuzz target exited")
    other than the classify build's own refusal is a stop, and a stop with nothing captured is ERROR, never PASS
    (c116: a trap, an AddressSanitizer, a LeakSanitizer and an UndefinedBehaviorSanitizer report, and the target
    calling `exit()`, through a hook that makes the artifact directory unwritable and turns the recording off).
  - CI uploads the fuzz records and the retention logs.
- **Known limitation: CLOSE does not yet tie the closure to the audited solution.** `formal_task.py close` hashes the
  project as it is at CLOSE time (`closed_tree`), and nothing compares that with the solution the gate audited
  (`solution.manifest` in the gate's run). A solution edited after the audit (as in c117 (b), where the gate builds
  the clean copy it linted) is then named in the closure though it was never audited. The next release compares the
  two and refuses CLOSE on a mismatch.
- **On a clang 18 host, the main campaign** can lose a finding's input the same way: libFuzzer dies inside its
  crash handler before writing the reproducer. The run is still FAIL (the death is a finding) or ERROR, never PASS,
  but the mutated input that triggered it is not kept; re-run on a host with a newer clang to get the reproducer.
- **Upgrading from v0.3.2:** `verify_proof.sh --out` must name a directory that does not exist yet (an existing one
  is BLOCKED; `formal_task.py` already picks a fresh one). The first gate run of a lock creates its store entry.
  `fuzz/diff_oracle_template.cpp`
  changed: a project that vendors it re-vendors from v0.3.3 (`fuzz/VENDORED.sha256` has the v0.3.3 lines); an older
  copy still works, and on clang 18 a retention stop is then ERROR instead of replayed.

## Changes in v0.3.2

- **Offline by construction.** Every build (CMake and lake, cargo, clang, javac, solc) and every process
  on the gate host that runs the implementation under test (corpus replay, the single campaign and
  `--jobs` workers, merge, retention, classification) runs in a network namespace with only `lo`
  (`capped_off` in `scripts/lib.sh`); the TRON-TVM driver already ran in its own. Not covered: bundle
  workers (`--remote local:K` and `ssh:NAME:K`), which run `fv_worker.sh` with the host's network (their
  guards may probe a chain node). The Rust build also sets `CARGO_NET_OFFLINE`, so run `cargo fetch` once
  in the example's fuzz directory before the first campaign (`docs/LANGUAGES.md`).
- **Retention never hides a failure.**
  - The verdict binary also replays any input on which the retention generation itself stopped (a crash,
    timeout or OOM artifact): a finding there is a FAIL (c89).
  - A retention pass that did not complete is written to `classes.error`, so the classification is never
    shown as complete: a generation that stopped (c75 (f)) and one stopped by its time guard (c90 (a)).
  - `FV_NO_CLASSIFY=1` is recorded in `fuzz.json` (c90 (b)). CLOSE reads the coverage from the record: no
    classification, a classification error, or a retention pass that was skipped, incomplete or generated
    nothing is refused; the task stays in CLOSE, and `close` or `run` with `--reduced-coverage REASON`
    closes it, the closure recording the reason right after the signer (c108).
  - The retention replay set is built from the run's own files (an `--out` may hold spaces) and must hold
    exactly the retained inputs and the generation's stops, else ERROR; a reused `--out`'s earlier stops
    are cleared first (c112).
  - The TRON-TVM driver checks run again after the retention replay and after the merge (c109, through
    the test hook `FV_TEST_HOOK_REPLAY_STATUS`). Any `FV_TEST_HOOK_*` set, exported or only in
    `config/hosts.env`, is recorded (c113), and CLOSE refuses the run (c108).
- **Fixed from v0.3.1:** a classification replay that stops left libFuzzer artifacts (`crash-*`, `slow-unit-*`)
  in the caller's directory; they now go under the run. Control c114 checks that the suite leaves nothing
  new in the harness root or the caller's directory.
- **Every clean control checks its classification:** a PASS control also requires a complete
  classification record (`tests/harness_fv_controls/lib_classes.sh`; refused on a raising `classes.py`,
  c75 (b), (f)). `tests/harness_fv_controls/classes_check.sh OUTDIR` lists every run record's
  classification. c73's C++ part runs without Python (hosted CI included).
- **Worker gate:** an `objdump` failure, a bundle with no `GLIBC_` symbol version and a worker target that is
  not a version are each ERROR before shipping (c65 (e), (f), (g)).
- **Faster suite:** the C++ fixture's retention budget is 2000 executions (`fixtures/conservation_cpp/fuzz/fv.toml`);
  the controls whose subject is retention set 200000. The control suite's C++ part takes about 27 minutes
  on a 4-core host instead of 2.5 hours.
- **Upgrading from v0.3.1:** vendored files are unchanged. A campaign without a complete classification and
  retention pass (`FV_NO_CLASSIFY=1`, `retain_runs = 0` or a budget at or below the corpus, the retention
  time guard, a classification error) stops in CLOSE (exit 11) and closes only with
  `formal_task.py close|run TASK --reduced-coverage REASON`. Rust and EVM: builds are offline, so the
  crates must already be in cargo's cache: `cargo fetch --locked` in the fuzz directory (with the network)
  before the first run.

## Changes in v0.3.1

- **Edge-case classification in every language.**
  - C++, Rust, EVM, Python and TRON-TVM bindings now share one set of class names. Rust and EVM
    targets declare classes with `describe()` and `fv_class!`. Python and TRON-TVM bindings do so in
    `classes.py`.
  - The replay that classifies the corpus calls the oracle only. In Python it never imports the
    implementation. For TRON-TVM, a transaction sent during that replay is an error.
  - For Rust, EVM, Python and TRON-TVM, the predicate sources that ran are checked against the file
    the reviewer reads, and a difference is reported as "class sources differ from what ran" (for
    C++, `classes.hpp` is recorded by sha256 but not yet checked against the build). A replay that stops part-way is an error,
    never a partial result shown as complete.
- **Class-guided retention.** After the campaign, the oracle-only classify build generates inputs
  with a fixed seed and an execution budget, keeping the first input for each class.
  - The verdict binary then replays every retained input. A finding there is a FAIL with its
    reproducer kept.
  - NOT EXERCISED now means "not generated in that budget". The budget, the seed and every retained
    input's hash are recorded in `fuzz.json` and the closure.
- **Worker gate.**
  - Worker bundles build against a hash-pinned glibc 2.39 sysroot (`fuzz/sysroot/`).
  - The gate checks each bundle against the worker's declared glibc and libstdc++ targets before
    connecting. An ssh worker with no declared target is ERROR.
  - A chain node that stops answering pauses the campaign and is retried. Only after 10 minutes of
    silence is the worker blocked.
  - Where the lease names the node's restart unit, a pause during the node's scheduled restart
    resumes after 2 minutes instead of 10.
- **The control suite** adds c65–c75 and c88 (the sysroot lock tool reads only what gpgv verified). The evidence of one full run is in
  `tests/harness_fv_controls/evidence/`.
- **Upgrading from v0.3.0.**
  - Vendored copies may cite `v0.3.1`. The lines for earlier releases stay valid.
  - Without `classes.py`, or without `describe()`, a project is still classified, with fewer classes.
  - Set `[fuzz] retain_runs = 0` in `fv.toml` to skip the retention pass.
  - ssh workers need `FV_WORKER_GLIBC_MAX_<NAME>` and `FV_WORKER_GLIBCXX_MAX_<NAME>` in
    `config/hosts.env`.

## Changes in v0.3.0

- **Contracts on the TRON Virtual Machine (TVM): `--lang tron-tvm`.** The contract under test runs on
  java-tron's own TRON-TVM, built from source at a pinned release and run offline, with the mainnet
  chain parameters applied through java-tron's own proposal code and read back. The inputs come from
  the same Python loop as `--lang python`, through a reviewed binding.
  - Every implementation step must send a transaction to the reference.
  - The executed build is pinned: the java-tron commit, the classpath manifest, the JDK tree and the
    node config, with the reference host's values in `config/pins.env`. Another host's build must
    reproduce them or carry its own reviewed values.
  - Only an oracle/contract difference is a finding. Executor failures, timeouts and binding exceptions
    are ERROR, and their input is never kept.
  - Internal transactions are compared as an ordered list.
  - Details: `docs/TRON-TVM-REFERENCE.md`. Example: `examples/token-faucet-tron-tvm`.
- **Multi-worker campaigns.**
  - `--jobs N` runs N local workers. `--remote local:K` or `ssh:NAME:K` adds K workers that run from a
    hash-pinned bundle, built on the gate.
  - Over ssh: one ControlMaster per campaign, each worker in its own systemd scope with CPU and memory
    caps, and optional shared-host guards that pause the campaign.
  - `fuzz/worker/merge.py` turns every batch into one verdict. Executions are counted after the corpus
    replay, and a failure line in any batch is a FAIL.
  - The gate unpacks what a worker sends back itself. It holds one lock per run directory, and a run
    never removes another run's files.
  - Worker hosts never compile anything. The bundle records the glibc and libstdc++ symbol versions it
    needs, and a worker with an older system refuses it (BLOCKED).
- **The ByteArray oracle ABI.** `lean_oracle_shared(... BYTES fn)` wraps a Lean `ByteArray → ByteArray`
  export, and `fuzz/python/fv_oracle_bytes.py` calls it from Python. A result whose length differs from
  the declared one is ERROR.
- **The closure names what it closed:** the closed tree, the content tree the run used, and the harness
  deployment (`scripts/deploy_manifest.sh`: clean, DIRTY, or extra files).
- **Gate fixes since v0.2.1:**
  - a slow but correct input is never counted as a failure, including in a multi-worker run;
  - for `--lang tron-tvm`, a run record without the reference's identity is ERROR, and CLOSE refuses it;
  - `--runs` and `--time` must be positive and below 2^31.
- **The control suite** requires a verdict line from every control. Every control that searches for a
  failure runs on an execution budget, not on time. The evidence of one full run on a gate host with
  every toolchain is in `tests/harness_fv_controls/evidence/`.
- **Upgrading from v0.2.x.**
  - Vendored copies cite `v0.3.0` (`fuzz/VENDORED.sha256`); lines for earlier releases stay valid.
  - `--lang tron-tvm` needs the reference build (`docs/TRON-TVM-REFERENCE.md`).
  - Nothing else changes for existing C++, Rust, Python or EVM projects.

## Changes in v0.2.1

- **COUPLE runs the task's language.** `formal_task.py init --lang cpp|rust|python|evm` (default
  `cpp`) is passed to `fuzz/run_fuzz.sh --lang`, with `--impl-dir` only when it was given. In v0.2.0,
  COUPLE always ran the C++ path, so a Rust, Python or EVM task could not be closed through the state
  machine.
- `fuzz.json` records `lang`; COUPLE and CLOSE refuse a fuzz record of another language.
- **Closure format change.** `closure.json` → `source_digests.cpp_impl` (v0.2.0: a map of file →
  sha256) is replaced by `source_digests.impl`: `{lang, dir, files}`, where `dir` is the
  implementation directory the campaign actually used and `files` the same file → sha256 map
  (generated `__pycache__` left out). The closure's `fuzz` section also records `lang`, `impl_dir`,
  `limits` and, for EVM, `evm`. Readers of v0.2.0 closures: `cpp_impl` there means what
  `impl.files` means here.
- `tests/lang_rehearsal.sh` runs every language through the whole state machine on the examples.
- **Known issue in v0.2.0, fixed in v0.2.1:** with `--lang python` the corpus merge did not run
  (libFuzzer re-executes `argv[0]` for the merge, and the Python driver is not executable on its own);
  verdicts were unaffected (the campaign decides in-process, before the merge), but the persisted corpus
  did not grow. The merge now re-executes the run's wrapper, and a merge that did not run is ERROR, for
  every language (control c52).
- **Known issue in v0.2.0, fixed in v0.2.1:** a failure *during* the corpus merge could end as PASS.
  The merge re-runs every input in a fresh process; when one failed there (an implementation whose
  behaviour depends on process state or order), libFuzzer retried without that input and reported
  success. Now a finding during the merge is FAIL with its reproducer kept, an inner merge process that
  died without a finding is ERROR, and a merge must complete in one attempt (controls c53, c54, c59).
  The input libFuzzer skipped was not added to the corpus either, so later replays did not see it.
