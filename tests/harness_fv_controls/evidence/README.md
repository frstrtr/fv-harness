# Evidence: one full control run on the release code

`summary.txt` holds the one-line verdict of each acceptance control, `rehearsal.log` the task
state-machine rehearsal, and `lang_rehearsal.log` the state machine run end to end for every
implementation language. They come from `tests/harness_fv_controls/run_controls.sh`,
`tests/state_machine_rehearsal.sh` and `tests/lang_rehearsal.sh`, run once on one gate host (Ubuntu,
4 cores reserved, 3 h 2 min, of which the control suite took 2 h 35 min), with `FV_REQUIRE_LANGS="rust python evm tron-tvm"`, so every language control ran and
none could SKIP.

The run was on 68d0ac2, deployed with its `DEPLOYED_MANIFEST.sha256`, so the harness record reads clean
(`"dirty": false`) before and after the run. The release head differs from 68d0ac2 only in this directory and in
`CHANGELOG.md`, which the suite does not read: at 68d0ac2, `git grep -l -E 'evidence' -- tests scripts fuzz prover config examples
':!tests/harness_fv_controls/evidence'` names only `scripts/disk_guard.sh`, whose match is a comment. Both rehearsal
logs start with their run identifier and the harness commit.

Disk: free space on the harness's filesystem was sampled every 10 s during the run; the peak was 9164 MiB above the
start (1089 samples; `df` on zfs with lz4, so compressed bytes; the v0.3.4 run's peak, 8491 MiB, was about 20 GB in
apparent size). On the hosted CI runner
(ext4), where most language toolchains are absent, the suite took about 13 GiB (27 GiB free before it, 14 GiB after,
measured on 2d05bf0).

Every commit this directory cites for a run is in the release history; the draft commits in the table and the
paragraph below are named only to map them. Some reds of v0.3.4 ran on commits of an earlier draft of this branch
whose code (every file but `*.md` and this directory) is identical to that of the commit named here; they are named by
the commit in this history:

| draft commit (not in this history) | named here as |
|---|---|
| 5ffb6f4 | fe22d21 |
| 681a5d5 | 7a4d228 |
| 4a32f23 | 725f518 |
| 5a6bda7 | 7502280 |
| cfcec03 | d38df97 |
| d6b60f4 | ab0437f |
| c4bbbfe | 1ae4431 |
| 66cbfd8 | 95652a4 |
| 1542852 | 8f2a968 |

Five commit messages of this history still name draft commits (the history is not rewritten): 2b2d96c names 66cbfd8,
d67d5b5 names c4bbbfe, ab0437f names cfcec03, 57072ae names 4a32f23, and 7502280 names 5ffb6f4 and 681a5d5. Read
each through the table above.

`classes-check.txt` is `tests/harness_fv_controls/classes_check.sh` over every `fuzz.json` of the same run: every PASS
record has a complete classification except the controls whose subject is a classification or retention error or a
skipped classification (c72 (e), c75 (b), (e), (f), c90 (a), (b), and c120 (a), c123 (b)-(d) and c124's first run, whose subject is the
source record or the environment; c124's caller sets `FV_NO_CLASSIFY=1`, recorded), and the fuzz records c115 (f),
c119, c121, c122 and c125 write by hand (no classes) to test CLOSE.

`clang18-and-red.txt` (from v0.3.4, run on 89838a2; not run again for v0.3.5): c89, c112 and c116 on a clang 18 host, as on the hosted runner where v0.3.2's CI failed
(ubuntu:24.04, pinned by digest, workflow A1's packages, no network after the install). Before the recorded current
input the stop was ERROR (fail-closed); with it, c89 and c112 FAIL as on the gate host, and c116 is ERROR for a trap,
an AddressSanitizer, a LeakSanitizer and an UndefinedBehaviorSanitizer stop and the target calling `exit()`. Also c116's
reds on the gate host: the fail-closed rule removed (a trap: PASS), and the earlier narrow stop rule (the other four:
PASS, in `red-v033.txt`).

Result: 106 controls, 0 misbehaved, 0 skipped; c114 found nothing new in the harness root or the caller's directory.
The rehearsal passed every step. Every language (cpp, rust, python, evm, tron-tvm) reached CLOSED, with the closure
naming its language and implementation, and its drift implementation reached CPP_BUGFIX.

## Controls added and changed in v0.3.5

c137 and c138 were first run against the code without their fix, where they misbehaved (`red-v035.txt`). c40, c66
and c67 only gained a bound: c40's red was made by removing its SIGINT, and c66 and c67 have no red of their own.
- c138_topup, the top-up of a local `--runs` campaign: (a) four workers that each add an input to the shared corpus
  before libFuzzer lists it, (b) one worker whose every campaign process adds one. On v0.3.4 both end ERROR, not
  countable (39984 of 40000; 19999 of 20000). With the top-up, each first batch falls short of its share and the
  campaign reaches PASS through further batches. The first version of (b) (a leak-check re-run) never made the case
  happen and was replaced. The one-worker case also found a defect in the first top-up: batch 0's stats were read
  from the last batch's log. (c) `--runs` with `--time`: v0.3.5's first top-up ran on with no time limit after a
  batch 0 that stopped on time. Now it ends ERROR, not countable, with no top-up.
- c137_worker_stop: (a) on the v0.3.4 worker, a batch starts after `guard.stop` and nobody signals it. With the fix,
  the worker ends BLOCKED "stop requested" with no new batch. The guard's loop is set to 20 s
  (`FV_GUARD_CPU_WINDOW=20`) so the control can act while the guard sleeps. (b) and (c) use a bundle whose worker
  processes sleep 8 s before libFuzzer's SIGINT handler exists, where one SIGINT is lost. (b) is the worker's own
  stop (test hook `FV_TEST_HOOK_WORKER_STOP_AT_START`, recorded in the worker's `worker-env.json` and in the record's
  `test_hooks`), so c137 uses a test hook. (c) is the controls' `stop_worker`. Both now end within seconds because
  SIGINT is sent again every second. (b)'s red ran at 9ea4693, with the hook present and the worker sending one
  SIGINT. (c)'s red is `CTL_RED_SINGLE_SIGINT=1`, which tests the controls' own sender; (c) passes on the old worker.
- c40, c66 and c67 wait at most 60 s for the worker after `guard.stop`, sending SIGINT again every second. On v0.3.4,
  c40 waited on a batch nobody signalled until the red's 300 s cap; with the bound, the same case is WRONG after 60 s.

Note on three commit messages of this release. All three call CI run 46805747279, whose job was cancelled at the 2 h
limit inside c40, "public CI"; it was an internal CI run. c2c088a also calls the race c137 tests "the race behind
the c40 stall", and ff177fa says c40 waited on a batch the SIGINT never reached. Neither cause is established: c40
stops only after a RESUME and a running batch, both candidate mechanisms are bounded by 600 s, and the stall lasted
more than an hour. The commits are not rewritten; the CHANGELOG says only that c40 is now bounded and that CI uploads
its logs.

## Controls added in v0.3.4

Each was first run against the code without its feature, where it misbehaved (`red-v034.txt`):
- c118 (g) a symbolic link and (h) an empty directory planted before the audit are BLOCKED;
- c118 (i) a consistent double edit (a locked file in every staged tree and its hash in the gate's lock copy) is
  BLOCKED by the lock-copy re-check; (j) the lock copy edited after the last step is BLOCKED at the verdict;
- c118 (k) a forged manifest behind the run's `lock.manifest` link, with the trees edited to match it, is BLOCKED;
- c119: CLOSE refuses a task lock digest and a fuzz-record lock other than the audited one, a solution edited after
  the audit, a gate run without a solution manifest, and an implementation edited after COUPLE; a challenge edited
  after COUPLE is BLOCKED, also on a record of reduced coverage (before the coverage decision); a writer between the
  checks and the tree record is refused; unchanged, it closes with the checked solution, sources and git tree;
- c120, the source record (`scripts/source_digests.py`): sources under `build/` and `target/`, a `.pyc` and a file named
  `build` are recorded and the corpus is left out by exact path; a symbolic link and a missing implementation directory
  are ERROR before any build; a writer after the build is ERROR at the re-check before the verdict, also with
  `SRC_CHECKED=1` inherited from the caller;
- c121, CLOSE over the sources: a project whose `.git` is a file closes; with the project, `impl/` and `fuzz/` in one
  repository it closes with no source directory outside the tree; a writer to `impl/` between the source check and
  the tree record, a writer to a project outside git, a hook path outside the project, an empty implementation record,
  a link planted in `impl/`, and a hooked CLOSE whose edit no check covers are each refused;
- c122, nothing that can run is left out of the tree: an ignored extension module and an ignored `.pyc` in `impl/`, an
  ignored project file, a corpus header edited after COUPLE or ignored by git, and a linked `.source-commit` are each
  refused; a content-named corpus input added after the commit closes;
- c123, the caller's environment: a leaking implementation run with `ASAN_OPTIONS=detect_leaks=0:halt_on_error=0`, a
  `clang++` shim on PATH and an exported function still FAILs as a leak, the shim never runs, the environment is
  recorded; a linked `--impl-dir` and no `--impl-dir` build the physical directory the record names; 3000 binding files
  are recorded; c36 (k): the caller's `JAVA_TOOL_OPTIONS` never reaches the JVM;
- c89, c112 and c116 again on a clang 18 host, as `fuzz/run_fuzz.sh` changed (`clang18-and-red.txt`, sections 2, 5, 6
  7 and 8; section 8 ran on 89838a2, whose `run_fuzz.sh` is this release's);
- c108's synthetic audit carries the lock digest and the solution manifest; c108's and the language rehearsal's
  projects are git repositories, since CLOSE refuses a tree it cannot record;
- c124, the environment guard: an exported function named `env`, a `BASH_ENV` file and `env` / `bash` shims on PATH
  never run, and the caller's `CC` and `ASAN_OPTIONS` reach no build; (b) `TMOUT` and (c) `FUNCNEST` set by the caller
  still lead to the clean re-exec; (d) the internal first argument given by a caller is ERROR; (e) an `FV_*` value
  holding a newline is ERROR before any build; (f) the caller's ssh agent socket reaches no implementation and (g) still
  reaches the ssh worker commands; (h) `FV_*` names outside `[A-Z0-9_]` are ERROR before any build, (i) also on
  formal_task's COUPLE path;
- c125, git's view of the history: a replace ref, `GIT_DIR` naming another repository, and the gate's `--git-base` on a
  repository with a replace ref; the `--git-base` diff gate fails closed for (d) a base naming no commit, (e) a base git
  would read as an option and (f) a project that is no repository, and (g) passes a clean repository;
- c126, the disk guard, with probe values taken from the configured floors: a full run does not start below the start
  floor; below the floor during a run the process tree is stopped and the run marked not countable; the gate does not
  start below the floor; the suite does not start below the start floor; (e) in the gate, below the floor after a
  FAILing step, ERROR wins and names the step; (f) a floor of 0 or 010 is refused;
- c135: a caller's `BASH_ENV` file and an exported function reach no bash script of a direct gate run;
- c119 (k) a corrupted signature under an exported `ssh-keygen` function is BLOCKED at CLOSE, and (l) a verdict made
  with a caller's pins file is refused; c120 (f) a writer between the lock check and the oracle copy is BLOCKED before
  any build; c121 (i) a project with no repository and no `.source-commit`, and (j) a repository git cannot read, are
  refused at CLOSE.

## Controls added in v0.3.3

Each was first run against the code without its feature, where it misbehaved (`red-v033.txt`):
- c115, the gate audits the locked files:
  - (a) an edit right after the check is BLOCKED (empty store) or (b) never audited (the store's content is);
  - (c) an edit of the staged tree is BLOCKED before any build;
  - (d) the gate copies a forged lock and the genuine one is put in its place: the copy is checked, BLOCKED;
  - (e) a planted run directory with a `lock.manifest` link is BLOCKED and the link's target untouched;
  - (f) CLOSE of a gate PASS that ran with a hook is refused, the fuzz record being complete;
  - (g) the gate's copy of the lock edited after the check is BLOCKED;
  - (h) the signature replaced by a link between the gate's test and its copy is BLOCKED;
- c117: the lint and the builds read one copy of the solution: a solution swapped after the lint is BLOCKED (in the
  gate's copy) or never built (in the project only);
- c118: each re-check in `gate_inner.sh` refuses a writer in the run directory: before the audit (a locked file
  edited, a file planted, an early `.lake`), before comparator_native, before the export and before comparator_export;
- c116: a retention stop with nothing captured is ERROR, never PASS, for a trap, an AddressSanitizer, a LeakSanitizer
  and an UndefinedBehaviorSanitizer report and the target calling `exit()`;
- c74 also requires the oracle's reproducer named, with no input kept as a mere candidate (red: the replay looked
  only for libFuzzer's `retain-*` files);
- c89 and c112 now also hold on a clang 18 host (`clang18-and-red.txt`).

## Controls added in v0.3.2

Each was first run against the code without its feature, where it misbehaved:
- c65 (e), (f), (g): an `objdump` failure, a bundle without a `GLIBC_` symbol version, and a worker target
  that is not a version are each ERROR before shipping;
- c89: an input on which the retention generation stops is replayed by the verdict binary; a finding there
  is FAIL with its reproducer kept;
- c90: (a) a generation stopped by its time guard is in `classes.error`; (b) `FV_NO_CLASSIFY=1` is recorded;
- c108: CLOSE reads the coverage from the record (no classification, the retention time guard, a budget at or
  below the corpus, a test hook); a refused task stays in CLOSE and `close` / `run` with
  `--reduced-coverage REASON` close it, the closure recording the reason;
- c109: the TRON-TVM driver checks run again after the retention replay and after the merge;
- c112: the retention replay set with an `--out` holding a space, and with a reused `--out` (without the
  fix the first was a PASS that never replayed the generation's stop);
- c113: a test hook set in `config/hosts.env` without export is recorded;
- c114: nothing is left in the harness root or the caller's directory (its red is this release's earlier
  evidence runs, which left the classification replay's `crash-*` / `slow-unit-*` and the TRON-TVM
  controls' `vm_trace/` and `logs/` there);
- every clean PASS control requires a complete classification (`lib_classes.sh`); the red is c75 (b), (f).

## Controls added in v0.3.1

Each of c65–c74 was first run against the code without its feature, where it misbehaved. So were
c75's checks that a stopped or raising classification is reported and that no transaction is sent
during it; c75's isolation checks concern a path that did not exist before, so they have no such run.
- **Worker gate:**
  - c65: a worker bundle is checked against the worker's glibc / GLIBCXX target before shipping;
  - c66: a chain node that does not answer pauses the campaign, and only 10 minutes of silence block it;
  - c67: the restart window shortens the resume after the node's scheduled restart.
- **Edge-case classification and retention:**
  - c68–c71: a gap is reported in each language (Rust, Python, EVM, TRON-TVM);
  - c72: predicate sources that differ from what ran are reported, and a FAIL run's reproducers are
    classified against the same sources with no error;
  - c73: retention keeps a class the coverage corpus lacked (C++ and Python);
  - c74: a finding that only the retention pass reaches FAILs, with the same reproducer and the same
    retained set in three runs;
  - c75: the Python and TRON-TVM replay cannot weaken or reach the verdict, and a replay that stops is
    an error.

## Controls added in v0.3.0

Each drives the gate or the fuzzer with a deliberately broken input (a variant implementation, a
tampered file or bundle, a fake reading) and requires the verdict that input calls for:
- **TRON-TVM:**
  - c33–c37: known answers, a clean contract, drift, refusals, vendored copies;
  - c41: contract coverage;
  - c49: internal transactions;
  - c51: guidance from the binding;
  - c56: the profile read-back;
  - c57: the build pins;
  - c64: the run record and CLOSE.
- **Multi-worker campaigns:**
  - c38, c39: one failing worker among several;
  - c40: the shared-host guards;
  - c42: CMake arguments;
  - c43: the batch merge rules;
  - c44: bundle strictness;
  - c45: a pause longer than the per-input timeout;
  - c46, c58: the ssh transport, and two runs with the same name;
  - c47, c60: run names, and `--runs` / `--time`;
  - c61: the copy-back;
  - c62: slow units with several workers;
  - c63: one gate per run directory.
- **The ByteArray oracle ABI:** c50, and c55 for its errors through `run_fuzz.sh`.
- **Gate:** c48, the fuzz.json record; c53, c54 and c59, the corpus merge (as in v0.2.1).

## v0.2.1: what changed on that line since v0.2.0, and the controls for it

- **The Python corpus merge** did not run (libFuzzer re-executes `argv[0]`, which the Python driver is
  not): fixed, and a merge that did not run is ERROR (c52). Red without the fix: the same Python merge
  run PASSes with 48 new units while the corpus stays at 0 (35 inner starts refused).
- **A failure during the corpus merge** ended as PASS: the merge re-runs every input in a fresh
  process, and when one failed there libFuzzer retried without it and reported success. Now a finding
  during the merge is FAIL with its reproducer kept, an inner merge process that died without a finding
  is ERROR, and a merge must complete in one attempt. Controls and their reds:
  - c53 (an implementation wrong only inside the inner merge process): FAIL here; PASS on the head
    before the fix (750d6dd), with 9 mismatch artifacts ignored.
  - c54 (the inner merge process exits on some inputs): ERROR here; PASS on 750d6dd.
  - c59 (the inner merge process dies at start, before any input): ERROR "did not complete in one
    attempt" here. Red: this head with the one-attempt rule removed PASSes (108 attempts, none
    successful, corpus unchanged); 750d6dd as it was ends ERROR under its older check ("corpus merge
    did not run", 114 attempts).
- **Search controls run on execution budgets.** On an earlier run of this line (d9cc341), c27
  misbehaved once: its unchecked-wrap part ran 9,423 executions in its 10 s at 856 executions/s under
  host load and did not reach the overflow; six reruns alone found it after 5,450 to 8,166 executions.
  A control that can miss under load is a control defect, so every control that must find something by
  search now runs on an execution budget of at least 5 times the worst executions-to-find observed in
  all past runs, with a time limit only as a hang guard:

  | control | before | worst observed find | after |
  |---|---|---|---|
  | c16 | 10 s | 6,211 | 32,000 executions |
  | c17 | 10 s | 7,345 | 37,000 |
  | c22 | 10 s | 5,013 | 26,000 |
  | c23 | 10 s | 3,114 | 16,000 |
  | c26 | 60 s | 7,350 | 37,000 |
  | c27 | 10 s | 8,663 | 48,000 |
  | c27b | 10 s | 9,109 (one miss at 9,423) | 48,000 |

  c6, c7, c10 to c13 and c48's drift run find at the replay of the fixture corpus in every past run,
  so no search budget is involved.

Host paths are replaced by `<harness>`, `<fv_root>` and `<home>`. Hosted CI runs the gate and C++
controls; the language controls (c15–c29) are verified by runs like this one, on a host with the
toolchains.
