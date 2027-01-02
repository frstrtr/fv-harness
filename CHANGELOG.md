# Changelog

Newest first. Release tags (signed) and their dates:

| Release | Tag date | Notes |
|---|---|---|
| v0.4.9 | in work | |
| v0.4.8 | 2027-01-02 | |
| v0.4.7 | 2026-12-28 | |
| v0.4.6 | 2026-12-27 | |
| v0.4.5 | not tagged | on `main` (2227de2), but not tagged; v0.4.6 replaces it |
| v0.4.4 | 2026-12-24 | |
| v0.4.3 | 2026-12-23 | |
| v0.4.2 | 2026-12-20 | |
| v0.4.1 | not tagged | on `main` (c0780fb), but not tagged; v0.4.2 replaces it |
| v0.4.0 | 2026-12-06 | |
| v0.3.5 | 2026-12-03 | |
| v0.3.4 | 2026-12-02 | |
| v0.3.3 | 2026-11-27 | |
| v0.3.2 | not tagged | on `main` and run by the public CI, but not tagged; v0.3.3's notes include "Upgrading from v0.3.2" |
| v0.3.1 | 2026-11-26 | |
| v0.3.0 | 2026-11-23 | |
| v0.2.1 | 2026-11-23 | |
| v0.2.0 | 2026-11-23 | |
| v0.1.0 | 2026-11-23 | first public release |

The sections below are the release notes as they appeared in the README up to v0.3.3, and the notes of later
releases. v0.1.0 and v0.2.0 have no release notes.

## v0.4.9 (in work)

### Controls

- The suite can run in three parts, and the hosted CI runs each in a job of its own. Together with the install it takes about 6.5
  hours on a slow runner, and a hosted job may run 6. (Reckoned from the first hosted run of v0.4.8, which was cut after 350 minutes;
  the second, on a faster runner, took 4 h 49.) `run_controls.sh --part NAME` runs one part, `--parts` lists every control
  with its part, and `--join` reads the three summaries: it fails if a control did not report or is WRONG or ERROR, or if a part
  stopped early. A control that stands in no part or in two ends the run before anything starts, in the whole suite too. Without
  `--part` the suite is what it was. A `--part` run does not count as the suite, and its summary says so; the hosted CI is not
  evidence for a release (control c192, `docs/USAGE.md` A2).

## Changes in v0.4.8

### Fixed

- **A wrong PASS, in every release up to v0.4.7.** The binding's `same` alone decided whether two states are equal. If it compares with
  an `==`, `__eq__`, `PartialEq` or `equals` that the implementation defines, and that comparison is loose, a campaign could PASS
  although the results differed: an amount type that takes two values one apart as equal hid a drift of one unit. C++ since v0.1.0,
  Python and Rust since v0.2.0, Java/Kotlin and JavaScript since v0.4.2. In C, Go, EVM, TRON-TVM and TON-TVM the implementation
  cannot bring such a type; a `same` that is loose itself passed there too. Who has to run a campaign again: "Upgrading from v0.4.7"
  below.

  The driver now looks itself where `same` says "equal": in C++, C, Go, Rust, EVM and the JVM at the bytes or plain values and then at
  the text of `print_state` / `show_state` / `showState`, in Python (also TRON-TVM and TON-TVM) and JavaScript at the values. A
  difference is ERROR, with the two words or the place. The ERROR does not say which side is wrong: once the binding has a state of
  plain values, the campaign says FAIL if the implementation really differs. What the driver cannot decide is named behind the PASS,
  in `fuzz.json` and in `closure.md`, and so is everything under an older vendored driver (`docs/LANGUAGES.md`, "What `same` may
  not decide alone", which also says what is passed over without a word; controls c188 to c191).

  A campaign has two parts: the search, in which the fuzzer makes new inputs, and replays of the inputs that it kept. The search looks
  only with what the fuzzer cannot see; the replay looks with everything. (In Rust and EVM the fuzzer sees two tests of the driver for
  each input.) The texts, and in Python and JavaScript the lists of `u64_values` / `u64Values`, are compared
  in a replay of the inputs before and after the campaign, not in the search, which would follow what happens in `print_state`
  (control c191). For a state with padding, memory on the heap or a class of its own (JVM) that means: for the inputs that the
  campaign kept, not for all it ran. `fuzz.json` and `closure.md` say so, with the number of inputs, and so does a line behind the
  PASS. That the lists of Python and JavaScript are compared in the replay only, a PASS does not say. After 4 MiB of text or 2 s in
  one input (Python and JavaScript: 200,000 values) the driver stops looking and says so.

  A difference that neither `same` nor the printed text shows is still not found: `fuzz.json` and `closure.md` say that the text was
  compared. Print every field of the state.

### Upgrading from v0.4.7

**Run an earlier campaign again, whichever release it ran on,** if one of these is true. Such a PASS may hide a difference. If you are
not sure, run it again.

- The binding compares states, or one field of them, with an `==`, `__eq__`, `PartialEq` or `equals` that the implementation defines.
  What counts is the type of the values that the implementation returns: the C++, Python and Rust bindings of the examples compare
  with `==` too.
- The binding's own `same` allows a difference, or leaves a field out. This can be so in every language.

What to do:

- **Replace a vendored driver first:** `diff_oracle_template.cpp` in C++, C and Go, and in Rust and EVM an `fv_diff.rs` that a
  `build.rs` or target takes by its path. Write `Vendored from fv-harness v0.4.8` in its header. An older copy stays valid but does
  not look: the run PASSes as before and says behind the PASS that every value rests on `same` alone. If `spec/coupling.pins` covers
  the fuzz directory, print its section again (`scripts/coupling_pins.sh`), lock and sign the spec again, then run AUDIT again.
- `fv_diff.py` has changed too. `fuzz/run_fuzz.sh` always runs its own, and gives a Rust or EVM build its own `fv_diff.rs`
  (`FV_DIFF_RS`), which the examples' `build.rs` takes. Another vendored copy of these two matters only where you build without
  `run_fuzz.sh`.
- Tasks whose AUDIT or COUPLE ran on an earlier version cannot be closed: run them again. A task that was closed on an earlier PASS
  stays closed: if its campaign ends otherwise now, make a new task for it.

No locked file of the examples and no shipped binding changes. A campaign that passed before can now end as ERROR with "`same` must be
bit-exact":

- `same` leaves a field out, or compares with a tolerance, and the text or the value shows the difference;
- the state holds storage that is not in use (elements behind a count, a cache), and `print_state` prints it, or (Python,
  JavaScript) it is a field of the state;
- the state holds a handle or a serial number that differs between the two sides (a pointer into WebAssembly memory is a plain
  number);
- the text changes in a way that the driver does not see when it asks twice, for example a time in whole seconds;
- Python and JavaScript: `None` (`null`) against 0, or a dict or `Map` with a zero entry on one side only, where `same` calls them
  equal.

The remedy is a state of the binding's own with plain values. If `spec/coupling.pins` covers the fuzz directory, print its section and
sign again after this change too. In campaigns that pass, the replays now call `print_state` and
`show_state` at every step whose states are not equal byte for byte (C++, C, Go, Rust, EVM), `showState` where the state is no array
and no plain value of the JDK (JVM), and `u64_values` / `u64Values` for the oracle's state too (Python, JavaScript). A
`print_state`, `show_state` or `showState` that throws ends the run as ERROR; in C++, C, Go, Rust and EVM so does one in which a
sanitizer, `abort()` or the time limit ends the process. The reason says whether the oracle's state was being printed or the one
that `impl_step` returned; in the second case the fault may be the implementation's, which left the state so. Those replays run
inputs that the same binary has passed without the texts: they look for no leaks and give an input twice its time and 10 s more, and
memory or time that is used up there all the same is an ERROR. A mismatch stays a FAIL.

**What it costs,** measured against v0.4.7 on the examples, with the same seed and number of inputs:

- **Python and JavaScript, a state made of objects: 3.1 to 3.6 times as long in Python, 3.8 to 3.9 times in JavaScript.** One pair of
  Python campaigns whose seeds differed gave 4.9 times. In that example a step costs almost nothing, so most projects should see
  less; a larger state costs more. A state of plain numbers takes about a fifth longer in both (18 to 20 % in Python, 15 to 22 % in
  JavaScript), TRON-TVM up to 6 %, TON-TVM up to 3 %.
- **A campaign with `--time` therefore makes fewer inputs there, down to a fifth.** Use `--runs`, or give it more time.
- C++, C, Go, Rust, EVM and the JVM: the search takes the time it took (measured: Java 4 % longer, C++ 1 to 2 %).
- The replays of all languages take seconds on the examples. Each runs its inputs once more and asks for the texts, so with a large corpus
  they take at least as long as the regression replay; with TRON-TVM, whose steps are slow, that can be long.

The search itself finds what it found, as far as we measured. Python, JavaScript and Java kept the same inputs as v0.4.7, or the fuzzer
saw the same of them. So did TRON-TVM and TON-TVM in short runs. In two of four longer ones they kept other inputs at the same
coverage, which libFuzzer does not rule out for one version either. In JavaScript, with a planted fault and 30 seeds, every message of
the fuzzer about an input was the same. In C++ a planted fault took 1.2 times the inputs in the median of 40 seeds, which chance alone
gives in about 3 of 10 cases; a small slowdown is not excluded. In Rust, whose driver EVM shares, it took 1.2 times the inputs in the
median of 80 seeds with a state of equal bytes. Chance alone gives that in 3 of 100 cases, so expect up to a fifth more inputs. Most of
it is not the look: the same driver without it needs 1.17 times as many as v0.4.7. With a state whose bytes differ it took 1.04 times,
and with a `Vec` 0.77 times, in 40 seeds each.

### Changed

- `scripts/oracle_mutants.py`: a change of the model that only `same` missed is now STOPPED, with that reason, and no longer NOT SEEN.
- The gate says which places of a model its mutants never change. `*`, `/`, `%`, `^`, the bit operators, most numbers, match arms and an
  `if` on a flag have no pattern, nor have `!`, a unary `-`, `^^`, `bif`, `∣` and calls such as `x.div y`, and until now nothing in the
  result said so: a line `SPEC-MUT-PASSED-OVER` in `stages/spec_mutation.log`, `passed_over` in `spec_mutation.json` and the verdict,
  and a line for each such function in `closure.md`. `scripts/spec_check.sh` prints the line for a draft, and
  `scripts/oracle_mutants.py` counts the places. No verdict changes, and no locked file: the mutants are the same, byte for byte
  (control c187).
- A model in which the generator can change nothing was refused before, with the reason "no mutation site" or "no mutant index". A line
  `SPEC-MUT-HINT` now says what the check changes, and what it found instead (control c187).

### Controls

- `scripts/freeze_table.py`: a control script whose last run was not OK stays in the record as such (a line `N`), beside the whole run
  before it. Before, `record` left the script out, and `merge` into an older record brought its older whole run back: the table then
  said that nothing had to run again. A whole run on a later commit before the one that failed is kept too. A record of v0.4.8 with
  such a line is refused by the older versions; theirs are read as before (control c181).
- c129 compares its two copies of the harness by size and time, and opens only what differs. It opened every file, so any change
  asked for its whole run again.

## Changes in v0.4.7

### Fixed

- `INIT_MODULES` in the fuzz directory's `CMakeLists.txt` could name a module of the spec that is not the oracle's, and nothing said
  so. If the oracle's own module, or one that it imports, has a constant that Lean computes when the module starts (a table or a sum,
  for example), that constant was 0: a right implementation could FAIL and a wrong one PASS. All shipped examples name the right
  module. Now the languages that load the oracle get a library that the harness links itself, with no module name from the project,
  and in C, C++ and Go a module that the binding needs and that is not started is ERROR with its name (`docs/LANGUAGES.md`, "Which
  modules the oracle starts"; control c186).
- Go: if a C library of the project defined a function of the Go code too, and the linker read the library first, the campaign would
  have tested the library and not the Go code. This is ERROR now (control c186 (i)).
- `@[export]` of a name that begins with `runtime_initialize_` or `meta_initialize_` is refused, as one with `initialize_` was: Lean
  writes such names itself for a file that begins with `module` (control c179 (y)).

### New

- `scripts/oracle_mutants.py` shows which changed rules of the model a campaign notices, for the owner before a binding is
  signed. It builds the oracle from the model with one listed mutant in place and runs a draft campaign for each. It gives a
  report and no verdict (`docs/USAGE.md`, "Can the campaign see a wrong rule?"; control c185).
- `docs/TON-TVM-REFERENCE.md` says how long a wallet campaign has to be, and names three places where a wrong wallet would still
  pass.

### Changed

- An export that takes a `ByteArray` and gives one needs no `BYTES` in the project's `CMakeLists.txt`: the harness finds it by its
  type. An entry that is right may stay. C code that the project adds to the oracle's library is refused: it belongs to the
  binding or the implementation.
- The comment at the head of `fv_oracle_bytes.py` still asks for `BYTES`; it is no longer needed. The file stays as it is in this release,
  so that vendored copies stay valid.
- The spec lint and the solution lint refuse `unif_hint`, `binder_predicate`, `include_str` and the `simproc` commands. With
  `by_elab`, which both refused before, they get one reason: each changes how later text is read or proved, or reads a file, and
  the statement does not show it. The list is not complete (control c170).
- A long directory no longer cuts off the end of a message, where it says what to do: a path in the verdict line is shortened to
  its last three parts. The lists of findings stand whole in `fuzz.log` (control c180 (ah)).
- C and C++, the check of C names: `Ledger<int>::NAME` is not a use of the export `NAME`. Two refusals that an honest project can
  meet now say what to change: a macro of the binding writes one function once for each export; or the binding does not call an
  export, but uses its name for something else (control c180 (ac)).

### Controls

- The freeze table (which control scripts must run again after a change; `scripts/freeze_table.py`) no longer names a script only
  because it copies the harness (`tests/harness_fv_controls/lib_copy.sh`, control c181).
- The freeze table asks for what the last two whole runs of a control script opened, not the last one alone: if a script interrupts a
  run, which files it opens can depend on timing. `merge` keeps the run before as well. `table REV TO...` also takes the notes of runs
  that are in no record yet, and names the scripts that were changed and have not run since. `record` and `table` refuse notes of one
  script that are given in the wrong order (control c181).
- The state machine rehearsal refuses to start while another one runs on the same tasks and port, and names it.
- c104 (JavaScript Numbers) wanted a mismatch, but 2^64 - 1 rounds to 2^64, which is reported as `domain:`; which of the two a
  campaign met first was left to chance, and the control could be WRONG although the harness was right. Each now has a given
  input. c39 asked only which worker had failed, and now asks for the mismatch too.
- Three controls gave a helper one fixed second to be ready. They now wait until it is (c126, c145, the state machine
  rehearsal).

### Upgrading from v0.4.6

- No vendored file has changed; a header that names v0.4.6 stays valid. The nine example specs and their signatures are the same.
- Tasks whose AUDIT or COUPLE ran on an earlier version cannot be closed: run them again.
- Run an earlier campaign again, whichever release it ran on, if one of these is true:
  - `INIT_MODULES` leaves out a module with an `@[export]` definition that the binding calls, and names no module that imports it; and
    that module, or one that it imports, has a constant that Lean computes when the module starts (a table or a sum, for example);
  - a Go target links a C library that defines a function of the Go code too.
- If such a campaign fails now, a task that was closed on its earlier PASS stays closed: make a new task for it.
- Refused now in the languages that load the oracle as a library (Python, Rust, EVM, TRON-TVM, TON-TVM, Java/Kotlin, JavaScript), and
  what to do:
  - two modules of the project that export one C name, also in two `lean_lib` of which the target uses one: give each export a C
    name of its own. In C, C++ and Go only the `lean_lib` that the target links are asked;
  - two `lean_lib` whose modules with exports, or what these import, define one Lean name: put each into a namespace of its own. The
    theorem names that `Challenge` and `Solution` share do not matter;
  - C code that the project adds to the oracle's library: move it into the binding or the implementation;
  - a name under `BYTES` that is no export from a `ByteArray` to a `ByteArray`: take it out.
- Refused now in Go, and what to do:
  - a target that the harness cannot link itself: make the link one plain command that does not name `$ORIGIN`;
  - a C library that defines a function of the Go code: take that definition out of the link.
- Refused now in C, C++ and Go: a module whose exports the binding calls and that `fv_oracle_init` does not start. Name it under
  `INIT_MODULES`, or a module that imports it (the only way if its name has a hyphen, a letter outside ASCII or a part that begins
  with a digit).
- Refused now in every spec, a locked one too, and in every solution: `unif_hint`, `binder_predicate`, `include_str` and the `simproc`
  commands. In a spec also an `@[export]` whose name begins with `runtime_initialize_` or `meta_initialize_`.
- If you change a spec for one of these, lock and sign it again. If you change a fuzz directory that `spec/coupling.pins` covers,
  print its section again (`scripts/coupling_pins.sh`), then lock and sign the spec again. AUDIT has to run again after both.

## Changes in v0.4.6

### Fixed

- C and C++: a header of the implementation could redirect the binding's calls of the oracle in one of the binding's files, or
  in one of two sources that compile a function of its header, and pass, if another file still called the oracle (a stated
  limit of v0.4.5). Each file of the binding is now checked on its own. A function in a header, static or not, must use the
  same exports in every source that includes it (control c180 (ac)). In this check `x.NAME` and `ledger::NAME` are not uses of
  the export `NAME`. A binding of one file, as in the shipped examples, is not concerned.
- C, C++, Go, Rust and EVM: the comparison of C names skipped a library that the loader lists by a relative path (a stated limit
  of v0.4.5) or whose path has a line break. Both are an ERROR now (control c180 (ae)).
- C, C++, Go, Rust and EVM: clang and lld write a backslash in a path as `/`, so their lists name the wrong file. In C and C++ the
  check for fuzz-only code then took the file for one that was not compiled: it listed a finding and let the campaign run. A
  project file with a backslash in its path is an ERROR now if clang or lld read it (controls c180 (af), (ah)). A file that neither
  reads, such as a systemd unit, is allowed ((ag)).
- Python, TRON-TVM, TON-TVM, Java/Kotlin, JavaScript, Rust and EVM: an exported definition without parameters becomes a variable in
  the oracle's library, and another library of the process could replace it. The harness refuses such an export now (control
  c180 (x)). No shipped spec has one.
- Python, TRON-TVM and TON-TVM: a campaign could run a compiled file in `__pycache__` instead of the source beside it, in the
  implementation (Python) or in the fuzz directory (`binding.py`, all three). Python does so if the compiled file says that it
  needs no check, or if it names the source's size and time. The PASS was then about the compiled file. The campaign no longer
  reads any `__pycache__` (control c183, on the implementation). Every earlier release with such a lane has the fault. Python runs
  with such a file in the implementation gave a PASS in v0.2.0, v0.2.1, v0.3.5, v0.4.0, v0.4.4 and v0.4.5; v0.3.0 saw no mismatch either,
  but ended in ERROR for another reason. Python runs with one in the fuzz directory gave a PASS in v0.4.4 and v0.4.5. With an earlier
  release, delete every `__pycache__` in the implementation and in the fuzz directory before a campaign. Since v0.4.3 a signed
  binding refuses an extra file in the fuzz directory.
- Python: an extension module (`risk.cpython-314-x86_64-linux-gnu.so`) beside `risk.py` runs in its place, so a drift in the
  source could pass (confirmed by a run in v0.4.4 and v0.4.5; earlier releases were not run). So does a compiled `__init__` (`.so` or
  `.pyc`) in a directory `risk/` beside it. Both are an ERROR now. A project that ships the compiled module (Cython, mypyc) names it
  in `[python] shipped_modules` of the binding's `fv.toml`, which its owner signs with the spec; the PASS and the closure then say
  so. Some of the implementation must still run as Python source: a campaign over compiled modules alone ends in ERROR, because
  libFuzzer sees no coverage. Every other compiled module that could run is named too (control c184 (a) to (e), (l) to (n)).
- C, C++ and Go: a target could link a library or object that lay ready in the project although the source beside it said
  something else, and the PASS did not mention it (confirmed by a run in C++ in v0.4.4 and v0.4.5; earlier releases were not run). A
  line behind the PASS now names each linked file that no command of this build made; fuzz.json (`ready_made`) and the closure have
  its sha256. CLOSE asks for `--reduced-coverage REASON` if the file lies in the implementation's, the binding's or the build
  directory (controls c184 (f) to (k), in C++, and c108 (h)). It is not refused, because a project may link a library that was
  built earlier.
- A PASS looked the same when the campaign had no labels, or when its retention pass was missing, incomplete or empty. A line
  behind the PASS now says so, gives the cause, and says that CLOSE will ask for `--reduced-coverage REASON` (control c108 (g)).
- CLOSE also asks for that reason when the harness could not link the fuzz target itself (`link.relinked` false). The checks of
  the link must then rely on files that the project's build wrote (control c108 (f)). The closure receipt and `closure.md` have the
  record of the C name check.
- Rust and EVM: the toolchain's rustc and cargo are compared with their pins (`config/pins.env`) before the build (control c177
  (zf)). Until now the version was only recorded.
- Messages: the C name check now says how to fix each kind of finding. If the check itself breaks, the message no longer calls
  that a finding (Rust's C name check, `cargo_config.py`).
- A spec project whose directories are read-only, and a corpus input whose name has a space with `--remote`, ended BLOCKED
  (control c172 (g)).

### For maintainers

- A copy of a harness file in a fuzz directory may cite a release again: `fuzz/VENDORED.sha256` has a line of v0.4.6 for every
  such file (`fuzz/check_vendored.sh --release`), and `scripts/pretag_check.sh` asks for them.
- `scripts/freeze_table.py` records which files each control script opened in its last whole run, and names the scripts that
  must run again on a changed tree; `scripts/pretag_check.sh` asks it (controls c153, c181).
- Controls that search for a planted drift no longer depend on luck. Seven TON-TVM drifts start from an input that shows them.
  The other searches with a known mean may run at least 20 times as long as the mean of past finds. Control c182 refuses a pipeline
  that ends in `grep -q`; c172 (e) reads the commands of `run_fuzz.sh` as bash does.

### Upgrading from v0.4.5

- v0.4.5 was not tagged. From v0.4.4, read "Upgrading from v0.4.4" below as well: v0.4.6 contains all of v0.4.5.
- No vendored file has changed since v0.4.5; a header that names the commit 07c12be stays valid. Since v0.4.4 two have changed:
  `LeanOracle.cmake` ("Upgrading from v0.4.4" says who needs the new one) and `fv_input.py` (a campaign always runs the
  harness's own). The nine example specs and their signatures are the same as in v0.4.4 and v0.4.5.
- Run an earlier campaign again if one of these faults could have been in it: a `.pyc` or `.so` file in the implementation or the
  fuzz directory of a Python, TRON-TVM or TON-TVM target (`source_digests` in fuzz.json lists them, from v0.3.4 on); a C or C++
  binding of several files; a C, C++ or Go target that links a library which was not built from the source under review.
- Refused now, and what to do:
  - a redirect in one of several files of a binding: take the macro, asm label or pragma out;
  - an inline function of a binding that uses an export and that nothing calls: remove it;
  - a variable, field or function of a binding of several files that has an export's name: rename it;
  - a header with functions of its own that uses an export only as a default argument, a constant, a template argument or a
    member's initial value: write the call in the source;
  - a library that the loader lists by a relative path: link it by its full path, or give it a SONAME and the link an rpath to its
    directory;
  - a backslash in the path of a file that is compiled or linked: rename the file or directory;
  - an exported constant: if the binding does not use it, drop its `@[export]`; else give it a `Unit` parameter, for which the binding
    passes 1, Lean's `()` (not 0, which can crash the oracle). Then lock and sign the spec again;
  - another Rust toolchain than the pinned one: install that one (`docs/LANGUAGES.md`, "Rust");
  - a compiled Python module that has its source's place: delete it, or name it as shipped (above).
- CLOSE asks for a reason if a C, C++ or Go target links a library or object of the project that no compile command of this build
  made; one made by a custom command counts too. It also asks if the harness could not link the target itself.
- Tasks whose AUDIT or COUPLE ran on an earlier version cannot be closed: run them again.

## Changes in v0.4.5

Not tagged; v0.4.6 contains these changes.

### Fixed

- One C function could stand for both the oracle and the implementation (v0.4.4 and earlier); the campaign then compared it
  with itself and PASSed. The first form was announced as open in v0.4.4. Three forms, each an ERROR now before any input
  runs (control c180; `docs/LANGUAGES.md`, "No C name on both sides"):
  - both define one C name, and the build uses one function for both calls;
  - a header of the implementation redirects the binding's call of the oracle (a renaming macro, an asm label,
    `#pragma redefine_extname`), as C libraries do to version their functions;
  - the implementation calls a function that its own link lacks, and the oracle supplies it.

  A wrong PASS was shown in C++ and in Rust. In Go the one form tried does not link; in the other languages none was
  shown, and the check is a precaution.

  What is checked (`fuzz/check_names.py`):
  - C, C++ and Go: every file of the link, the libraries the loader maps, the linker's own trace of the oracle's names,
    each source as the compiler reads it before optimisation, and the options of the link line. If the harness cannot link
    the target itself, there is no trace: every object, archive and library of the build, the implementation and the fuzz
    directory is compared, and those that the link line names;
  - Rust and EVM: the same program is the linker of the fuzz target, link-time optimisation is off for this build, and the
    implementation may not declare an export of the spec as an external function;
  - Python, TRON-TVM, TON-TVM, Java/Kotlin and JavaScript open the oracle while they run. Every function that the binding
    names must lie in the oracle's own file, with no other definition in the process's global scope; and the oracle's calls
    of its own functions are bound inside its library when it is linked (`-Bsymbolic-functions`), which is checked.

  A campaign that passed before may have had one of these faults: run it again. The README's limits say what is not seen.
- C and C++: the check of code that only the fuzz build compiles could miss a file (v0.4.3 and v0.4.4). It passed over
  an input of the link that no kept compile command made (an object, or an archive and its members) under the build, the
  implementation or the fuzz directory, if its path, a directory included, holds a space (or a tab, `$$`, or a backslash
  before a space): GNU ld lists such a path as it is, the harness read it as other names, and names that do not exist
  were skipped. With lld there was no miss. Then the files that this input was made from were not judged. A file with a
  test for a sanitizer, for one, was only listed in fuzz.json as not compiled, and the campaign could PASS (control c175
  (ai)). Run a campaign with such an input again. The linker's list is read by its own rules now, and an input that is
  no longer there counts as unknown.
- Rust and EVM: a file of the project could name the compiler that runs behind the harness's checks (v0.4.3 and v0.4.4):
  `build.rustc` or `build.rustc-workspace-wrapper` in `.cargo/config.toml`, also through an `include`, or a
  `rust-toolchain.toml` with a path (shown with Rust projects; the EVM lane builds by the same code). Such a program
  could show the check of fuzz-only code one text and compile another, and the campaign PASSed. It takes a project whose
  own settings name a compiler, a compiler wrapper or a toolchain made for this; no ordinary project is known to PASS
  wrongly by it. A profile's `rustflags` (a nightly feature) could name a code generator, an LLVM plugin or a sysroot of
  the project: rustc loaded such a file, but no campaign was run with one. A linker, a `PATH` or an `LD_PRELOAD` in that
  configuration reached the build as well, and an alias could run another command as `cargo fuzz`. The pinned toolchain
  is used now whatever these files say, what cannot be overridden is refused, and rustc's arguments may name no code
  generator, plugin, sysroot or linker but `cc` (control c177 (r) to (ze); `docs/LANGUAGES.md`, "The programs of a Rust
  or EVM build"). This closes these keys and words only. A build made to deceive the checks has other ways, in every
  language: README, "Limits". None of the shipped examples has such a file.
- Go: the harness links the fuzz binary itself, as for C and C++, and it is read-only before the classify build. Until now
  the go command's build made it and it was locked only after the classify build (open since v0.4.3).
- `scripts/verify_proof.sh` ended at once, with no `verdict.json`, where `USER` or `HOME` is not set, as under `env -i`. It
  takes them from the system then (control c179 (n)).
- `fuzz.json`: where the classify build failed or was not made, `classes.error` names its log. Until now it guessed at a
  cause, an older `LeanOracle.cmake`, in every language. As before, such a campaign can PASS without labels and without
  the retention pass; look at `classes.error` before you rely on a PASS.
- `run_controls.sh`: a control that printed no line was not missed if the suite's list of ids lacked it; the fuzz block's
  list lacked three (c120, c123, c124; all three had their line in the runs of v0.4.4). They are listed, and a line of an
  id that its list lacks is WRONG (control c161 (d)).

### Upgrading from v0.4.4

- In C, C++ and Go, a binding is refused if its own code uses an export of the spec that the compiled target does not use under
  that name (a redirected call, or code that nothing calls), or if a macro may put such a name together. A name that is only
  declared is no finding; the exports that a binding does not use are listed in fuzz.json (`c_names.not_used`). A binding
  that calls no export at all is refused.
- In C, C++ and Go, the binding's calls of the oracle must stand in sources of the fuzz directory that are compiled directly
  into the fuzz target. A source generated into the build directory, or compiled into a static library, is reported as not
  the binding's: move it, or list it in the target's `SOURCES`.
- A fuzz directory with its own copy of `LeanOracle.cmake` needs this version's, if it uses `lean_oracle_shared` (every
  language but C, C++ and Go). Above the file as it stands in this version, put one line:
  `# Vendored from fv-harness v0.4.6` (or the commit, 07c12be). With an id that has no line for this file in
  `fuzz/VENDORED.sha256`, v0.4.5 included, the campaign is a FAIL that names the file. The copy is one of the files that
  `spec/coupling.pins` signs: update the pins, lock the spec again and have its owner sign it.
- C, C++ and Go: a fuzz directory whose own copy of `LeanOracle.cmake` makes no `<target>_classify` (those from before
  v0.2.0) gets no labels and no retention pass, now as before: `classes.error` names a log that says
  `No rule to make target '<target>_classify'`. Take three files, since the first builds from the two beside it:
  `LeanOracle.cmake` with the line above, and `diff_oracle_template.cpp` and `fv_classify.hpp`, each below the line
  `// Vendored from fv-harness v0.4.0`; these two have not changed since. If only `LeanOracle.cmake` is updated, there is
  still no retention pass. All three are signed as above.
- A C, C++, Go, Rust or EVM campaign can be refused now for a shared C name, or for a link line with `--wrap`, `--defsym`,
  `-z muldefs`, `--allow-multiple-definition`, a linker script, `-flto` or an options file. Rename the spec's export (and
  sign the spec again), or remove the option.
- Refused as well: in C, C++ and Go, an object, library or header of the implementation that calls an export of the
  spec, and in Rust and EVM an implementation that declares one in an `extern` block (rename the export, and link the
  library that the implementation needs if its link lacks one; the ERROR also offers the library alone, which does not
  help, since both sides then define the name); `--just-symbols`, `--ld-path`, or `-fuse-ld=` with a path, on the link
  line; in the other languages, a library that defines an export's name for the whole process (rename the export).
- C, C++, Rust and EVM: the linker's list of its inputs is read in the forms of GNU ld and lld, the two that are known
  here. A list in any other form is ERROR; link with one of the two.
- Rust and EVM: a project's own linker, compiler wrapper (such as a compiler cache) and `rust-toolchain` file have no
  effect in the campaign; the build is the pinned toolchain's, linked with `cc`. A `.cargo/config*` in the fuzz
  directory or above it with `include`, an alias named `fuzz`, or `PATH`, `LD_*`, `LIBRARY_PATH`, `GCC_EXEC_PREFIX`,
  `COMPILER_PATH` or `FV_*` in `[env]` is an ERROR that names the file and the key, and so is a profile's `rustflags`,
  also in `Cargo.toml` or in the workspace root that `package.workspace` names, and so are the switches that allow it
  (`profile-rustflags` in `cargo-features` or in `[unstable]`): take it out. These files are read with a TOML 1.0
  reader; cargo also takes some TOML 1.1 forms, and a file in one is an ERROR that says how to write it: an inline table
  on one line and without a comma after its last value, or a `[section]` of its own. A project whose `rust-toolchain`
  file names a channel that the pinned tree lacks was an ERROR and builds now.
- The signature on an unchanged spec stays valid. Tasks whose AUDIT or COUPLE ran on an earlier version cannot be
  closed: run them again.
- Rust: `lto` in the project's `Cargo.toml` is overridden for the fuzz build and the classify build. A project that sets
  `lto = "fat"` was an ERROR up to v0.4.4, since its fuzz build did not link; its campaign runs now, with labels and the
  retention pass (control c180 (m)).

## Changes in v0.4.4

### Added

- `scripts/spec_check.sh` runs the gate's spec stages (`spec_sat`, `spec_mutation`, `spec_code`) on a draft spec that
  has no lock yet, so that its author sees before the signature whether every mutant is ruled out and every companion
  holds. It takes no lock and gives no verdict: its first line says so, it exits 20 to 23 (never one of the gate's 0 to
  3), it writes no `verdict.json`, and `scripts/evidence_guard.py` refuses its output, logs and results (control c178).
  It runs in the gate's environment (`env -i`, the C locale; of the caller's settings only FV_ROOT, FV_CPUSET, FV_NICE,
  FV_JOBS and FV_DISK_FLOOR_GB, as in the gate) and under the gate's own conditions before the stages (the toolchain's
  pinned digest, the axiom list, the lint, the Lake rule, the export of the challenge), and it prints the digest that
  `spec_lock.sh lock` gives for the same files, to compare before signing.

### Changed

- The code of `spec_sat` and `spec_mutation`, the gate's rule on the Lake configuration and the export of a module are in
  a file of their own, `scripts/spec_stages.sh`, moved line for line. Their checks and their output are the same.
- A verdict has one more stage, `spec_code` (below), and needs it to PASS.

### Upgrading from v0.4.3

A spec that passed before can be refused now, also one whose lock has no `spec_methods`: `spec_code` runs on every spec.
A signature on an unchanged spec stays valid. Run the gate again on each signed spec. What it may refuse, and what to do:

- a theorem, definition or instance that holds a `sorry` or rests on an axiom other than the three permitted ones, be it
  the spec's own or one that Lean adds, as for `native_decide` (`SORRY`, `AXIOM`), unless it is a listed theorem or a
  definition left open for the solution (`definition_names`) that is not exported: prove it (a helper lemma proved by
  `native_decide` needs another proof, such as `decide`), remove it, or list it in `theorem_names` if the solution is to
  prove it;
- a type that derives `TypeName` (`AXIOM ... rests on [lcProof]`): Lean implements it with an unsafe definition that rests
  on `lcProof`. Remove it. No other handler that works without an import is refused (`BEq`, `ReflBEq`, `LawfulBEq`,
  `DecidableEq`, `Hashable`, `Inhabited`, `Nonempty`, `Ord` and `Repr`, tried on 17 forms of types);
- the word `csimp` (`SPEC-LINT`): remove the attribute;
- an exported C name that is reserved (`SPEC-LINT`) or that a system library defines (`EXPORT-TAKEN`): rename it in the
  spec and in the binding;
- a name with the part `_unsafe_rec`, `_impl` or `_override` (`SPEC-LINT`; `f._impl` is refused, `f_impl` is allowed):
  rename it;
- a module whose path is not made of plain ASCII names (`SPEC-CODE-CONFIG`): rename the file;
- a library of the lakefile, other than the solution's, that does not build (`SPEC-CODE-BUILD`): the gate builds all of
  them now.

Each of these changes a locked file: lock the spec again, have its owner sign it, and run AUDIT and COUPLE again. A task
whose AUDIT or COUPLE ran on v0.4.3 cannot be closed on this version: run it again. The gate itself now needs `clang++`
and `nm` on its host; until now only the fuzzer did.

### Fixed

- An unproved `@[csimp]` theorem in a spec could make the fuzz oracle run another function than the one the proofs speak
  about (v0.4.3 and earlier). `@[csimp] theorem h : @f = @g := by sorry` makes Lean compile `g` where the model calls
  `f`; no stage read that `sorry`, so the proofs were about `f` and the fuzzer compared the implementation with `g`. So
  an implementation that agrees with `g` and not with the proved `f` could PASS, and its task could be closed. Only the
  spec's author can write it, and it stands in the locked files the signer reads; none of the shipped specs has a
  `csimp`. Two checks now (control c179, which also covers the next three items):
  - the new stage `spec_code` (`prover/FvCodeCheck.lean`) reads every module that Lake compiles from the locked tree,
    the oracle's included: whatever could be a csimp theorem (`@f = @g` between two constants, tagged or not, since a
    `local` tag leaves no trace; a listed theorem of that form only if it is tagged) must rest on the permitted axioms
    only. A finding is a FAIL. To check your own specs signed under an earlier version, run the gate again. A compiled
    module whose path has a part that is not a plain ASCII name (letters, digits, `_` and `'`, not a digit first) is
    refused now.
  - the spec lint refuses the word `csimp` for now. A fast version with a full proof may be allowed later.
- A definition or an instance of the spec could rest on an axiom of its own or on a `sorry` and be compiled into the
  oracle with no finding (v0.4.3 and earlier). `spec_code` now holds every constant of the locked modules but the listed
  theorems to the permitted axioms, and lists the `opaque` and `partial` ones for the signer (information only; in
  `stages/spec_code.log`, and in the output of `spec_check.sh`). A constant may rest on a listed theorem. A name of
  `definition_names` may be open itself, but not if it is exported, and nothing that rests on it may be.
- An exported C name could be one that another part of the fuzzer defines (`@[export memcpy]`), and one of the two would
  run in place of the other (v0.4.3 and earlier). The spec lint refuses the reserved names (the Lean, C and C++ runtimes'
  prefixes, libFuzzer's and the harness's own), and `spec_code`, which reads the names from the compiled modules, also
  each one that Lean's shared libraries or the host's libc, libm, libstdc++ or libgcc define (found through `clang++`, on
  any architecture; one not found is an ERROR). Open, for the next version: the names are not compared with the C names of
  the implementation. If both define one, the build can succeed and use one function for both calls (seen with inline and
  weak functions, static libraries and shared libraries), and the campaign would compare a function with itself and PASS.
  Give the spec's exports a prefix of their own, such as `fv_` (the harness keeps `fv_bytes_` for itself). The signer
  should look for an exported name that is not the oracle's own (`spec_code` lists the exports in the same places); a C++
  function that is not declared `extern "C"` has no such name.
- The compiler looks up a constant named `f._unsafe_rec` for its own copy of `f`. No spec that defines one built here (16
  forms tried: Lean stops with an error in each), but only the model file was checked for it (`spec_mutate.py`). The
  spec lint now refuses `_unsafe_rec`, `_impl` and `_override` as one part of a dotted name (`f._impl`).

## Changes in v0.4.3

Three items that the v0.4.2 notes announced for v0.4.3 are not in this release: the dependency audit, the check on
Lean's own parser, and tying each unmutated `&&` or `||` site of the spec mutation to its own occurrence. The limitation
behind the last one is therefore still open: a hostile spec can hide such a site from the list (README, "spec_mutation";
control c169 (p8)).

### Added

- Code that exists only in the fuzz build is refused before any input runs, in C, C++ and Rust (`fuzz/check_fuzz_only.py`, control
  c175): before the build, except a C or C++ implementation, which is judged after it by the files the build read (as the
  harness's own preprocessing of each compile command reads them, and CMake's list). An implementation directory may hold a
  whole source tree; a finding in a file the build did not read is listed in fuzz.json (`fuzz_only.not_compiled`) and in
  the receipt, not refused. Every kept compile command's source, and every file that a C or C++ unit's preprocessing read,
  is read and judged by the C rules, whatever its suffix (an assembly source that only the assembler reads: by its words,
  not its line markers). The
  lists the configure step writes are kept where the build cannot write, and the harness links the fuzz target itself, with
  its own dependency file; the campaign runs that binary, or, when the harness cannot link the target (the line is not one
  command, names `$ORIGIN`, or fails where the harness links it), the build's own binary, with every file counted as read
  (fuzz.json `link.relinked` false). If that link took, from the run directory or the project's
  directories, an object or other input that no kept compile command made (the oracle's archive aside), every file counts
  as read too. More than one link line or `link.d` of the target is ERROR, and so is a build that configured again (the
  lists it compiled with differ from the kept ones). Not seen:
  an object that a later build step overwrites (see docs/LANGUAGES.md). Other text files (CI files, Makefiles, documents,
  files under `.git`) are read only when a source names them (under `.git`: by a path through it). Refused: code under a
  sanitizer test, under `cfg(fuzzing)`, or in the labels-only classify build. Such an implementation could pass the campaign
  and behave differently when shipped. **An explicit `cfg(debug_assertions)` is refused too**: the fuzz build has it on, a
  release build does not. `debug_assert!` stays allowed. So is a comment that names such a word, but not one that quotes a
  whole `#if` line. docs/LANGUAGES.md lists the names and what a check of words cannot see.
  This check and the expansion below catch such code written in good faith or as a shortcut, not code written to evade
  them.
- **Honest code that is now refused:** AddressSanitizer annotations in an allocator or arena under
  `#if __has_feature(address_sanitizer)` or `__SANITIZE_ADDRESS__`, and `#[cfg_attr(fuzzing, derive(Arbitrary))]`. There is no
  exception: move such code out of the implementation directory, or remove it for the campaign.
- The compiler checks the same thing for names that a macro makes (`fuzz/check_expansion.py`, control c177): it expands the
  project's C, C++ and Rust code as the fuzz build does, and without the sanitizers, the coverage, Rust's fuzzing cfgs and
  the harness's own `-D` names (the template's unit includes the binding through a header of the harness's own, with the
  name undefined). A
  difference is refused before the campaign. A CMake project must not switch off `CMAKE_EXPORT_COMPILE_COMMANDS`.
- The receipt of an EVM, TRON-TVM or TON-TVM contract says above its title whether the hash of a deployed contract's code
  was given (`deployed_code` in `closure.json`; controls c176 and c146). Without one it says that the result is about the
  code compiled here, not about a contract on a chain. CLOSE does not refuse such a task.

- The spec owner's signature can cover the binding of every language, not only a TON-TVM one. `spec/coupling.pins` in the
  locked project has a section for each binding: every file of the fuzz directory and every `--cmake-arg`
  (`scripts/coupling_pins.sh` prints it; control c174). A binding that differs from its section is BLOCKED before the project's
  build (TON-TVM compiles the contract first: its code hash is a pinned fact) and at CLOSE. Until now a binding that returned the oracle's own answer could close under a signed spec.
- `formal_task.py close|run TASK --unsigned-binding REASON`. **A task whose binding is not signed, or only partly, no longer
  closes without it** (exit 11, the task stays in CLOSE). It is separate from `--reduced-coverage`. A TON-TVM pin file from
  before this version keeps its checks and counts as partly signed: it does not name `CMakeLists.txt` or the named seeds.

### Fixed

- **The project's build steps can no longer change the oracle's files once they are made.** Up to v0.4.2 the Lean oracle's archive was built
  by a step of the project's CMake build, with the oracle copy and the oracle's shared object writable to every later step
  of the build: a configure or build step, a Rust build script run by cargo, or TON-TVM's Fift assembly of the contract
  could have changed the oracle the campaign compares against. Under v0.4.2's threat model (the implementation is not
  adversarial, the binding is trusted) an honest project does not reach this. Now the harness builds the archive itself
  from a fresh copy of the locked files before any step of the project, and records its sha256; it records every shared
  object the oracle's build makes (and its links) before any step that runs implementation code (cargo); both are
  read-only in every later jail, and both digests are checked after the build, before any input runs (fuzz.json
  `oracle_build`). Fift runs in a jail that can write only its own output. The fuzz binary (C and C++: the one the harness
  linked; Rust and EVM: cargo's) is read-only from then on, before the classify build, and its digest is checked before
  any input runs and again at the verdict (fuzz.json `binary_sha256`). What this covers is the files: once the fuzz binary
  is made, no later step of the project can change it, or the oracle's files, unseen. Where the build itself makes the
  binary (Rust, EVM and Go, and C and C++ when the harness falls back to the build's own), that build's steps run around
  it; Go's binary is locked only after the classify build. The steps of the CMake build that makes the oracle's shared
  object (every lane but C, C++ and Go) run around that object in the same way. These steps, like code of the implementation that is linked into the fuzz process or runs inside it, are not defended against (see "Threat model of
  the coupling" in docs/LANGUAGES.md; control c175 (ab), (ac), (ad)).
- The pre-sign rehearsal now links the Jazzer, Jazzer.js and npm cache trees as well, so the Java/Kotlin and JavaScript
  controls can run in it; before, they stopped at once for a missing toolchain.
- `formal_task.py close` recorded a harness with changed files ("DIRTY", or "cleanliness UNKNOWN") in the closure and
  closed the task all the same, and it looked only once, at CLOSE. A gate script edited in place could audit a task, be put
  back, and leave no trace. Now AUDIT and COUPLE record the harness before and after they run, and CLOSE refuses the task
  unless every record is clean and all of them, and the harness at CLOSE, are one commit with one digest over the files
  (control c173). "Unknown" is refused as well. The record is stricter too:
  - a file added in `config/`, `fuzz/`, `prover/` or `scripts/` counts as a change (`config/hosts.env` excepted; it is
    recorded by digest and must stay the same during the task). So do a compiled file in `__pycache__`, which Python
    would run in place of the source, and a link in place of a file or of one of these directories;
  - a checkout is compared with HEAD file by file, so an edit hidden by an index flag is seen;
  - a copy inside a repository that does not track it is unknown, where it used to read as clean.

  Limit: the harness, the prover and the task directory belong to one OS user. Whoever can edit a gate script can also
  edit `formal_task.py` or the records (README, "Threat model").

### Changed

- The nine example specs sign their bindings: each carries `spec/coupling.pins`, with a section for every binding of it
  (conservation: C++; risk-limit: C++, Go, Rust, Python, EVM, Java/Kotlin and JavaScript; token-faucet: TRON-TVM; the six
  TON-TVM wallets: every file of the fuzz directory, their earlier pins kept with the same values). Their locks
  changed with this and are signed again, with the same fixture-only key as in v0.4.2. A control that runs a changed
  binding on purpose runs it on a copy of the spec without the pin file, signed by a key the control makes and shreds,
  and marked by a test hook, so that CLOSE refuses the run (`tests/harness_fv_controls/lib_unpinned.sh`).
- A signer pin added to `config/signer_pins.txt` must be committed (or deployed) before the first task.
- Tasks whose AUDIT or COUPLE ran on an earlier version cannot be closed: run them again.
- `FV_DEV_HARNESS=REASON` takes a task through its steps on a changed harness. Such a task ends in the new state
  NOT_COUNTABLE, never CLOSED, and `evidence_guard.py` refuses its bundle.
- The pre-sign rehearsal records its copy of the harness again after it has put its own key in, so it runs on a clean one.
- `formal_task.py` writes no compiled files into the harness.

## Changes in v0.4.2

The dependency audit announced in the v0.4.1 notes is not in this release. It moves to v0.4.3, so that it can cover the Go, Java/Kotlin and JavaScript packs from the start.

### Core harness

(The language packs have their own entries below.)

- **The policy lints read Lean text more closely, and a solution the lint refuses is not built. The lints help the
  signer; they are not the security boundary (README, "Security model").** The solution lint (`solution_lint.sh`,
  since the first release) removed `/- … -/` and `-- …` by their markers alone, and the spec lint knew strings but
  not `«…»` names: `--` or `/-` inside a name or a string was read as a comment, and the lint did not see the code
  after it. `def «a/-»` … `def «-/»`, or `"/-"` … `"-/"`, hid an `#eval`, a `run_cmd`, a computed field or a `sorry`;
  `def «y--» … #eval …` hid the rest of its line. Both lints now share `scripts/lean_lex.py`. It has no token table
  and reads a subset of Lean 4.36's lexical forms. Every form that the reviews found Lean to read differently is a
  finding:
  - A comment, string, raw string, character literal or `«…»` name part may start only after a line start,
    whitespace, a comment, `(`, `[`, `{` or `,`. No token of Lean can end there. After a name, a number, a symbol,
    `»`, `]`, `)` or `}`, Lean may read a token such as `\/`, `//`, `<-`, `×'`, `⊕'`, `Σ'`, `]'` or the scoped `#'`,
    and then it reads no comment or string. So `]'` is refused (`xs[i]'h`: write `xs.get ⟨i, h⟩`, or a `have` and
    `xs[i]`). `x.«a»` is one name and is read as one.
  - A hash token (`#check`, `#print`, `#guard_expr`) must be followed by whitespace, a line end or `[`.
  - After a declaration keyword (`def`, `theorem`, `abbrev`, `opaque`, `axiom`, `inductive`, `coinductive`,
    `structure`, `class`), the next token must start a name, and the name (with its universe list `.{…}`, which may
    hold only names and `,`) must end at whitespace, the end of the text or one of `( ) : { } |`. When Lean cannot
    read a name there (a `"`, a `[`, or a keyword such as `fun`, `Type` or `_`), its error recovery skips the raw
    text up to whitespace or one of those characters, so a `"` or `/-` in that text opened nothing.
  - Imports are an allow list: Init, Std and the project's own modules (the roots of each `[[lean_lib]]` of
    `lakefile.toml`, or its name when it has no roots; never Init, Std, Lean or Lake, and the spec lint refuses a
    library named or rooted there). The list is checked over the whole header with `«»` removed. Before this,
    `import «Lean»` and an import split by a line end passed.
  - Also refused: `/-/`, an escape Lean does not read, `''`, a `{` in any string (interpolation), a control
    character, a Unicode separator or format character, and every form that does not end on its line.

  Both lints also refuse `run_tac` and `by_elab`, the `doc.verso*` options and `docs_to_verso` (with these, Lean
  elaborates the code blocks of doc comments), and the attributes that register code Lean runs while it elaborates
  or loads (`init`, `builtin_init`, `command_elab`, `term_elab`, `tactic`, `delab`, `builtin_*`). The solution lint
  also refuses `notation`, `infix`, `infixl`, `infixr`, `prefix`, `postfix` and `declare_syntax_cat`, as the spec
  lint does. None of this proves that no such form is left. Lean's parser recovers from errors in ways a lexer does
  not reproduce. A check on Lean's own parser is the first item of v0.4.3.

  When the solution lint FAILs, the gate stops after the held-out copy and before any build: the verdict is FAIL and
  the solution's audit stages are SKIP. The spec lint then reads the held-out copy of the locked files, and a spec it
  refuses still ends ERROR. Control c170.

- **The gate's jail shows no host socket.** `sbx` (scripts/lib.sh) masked `/home`, `/root`, `/tmp` and `/run/user`
  only, so code of a spec or a solution could see the host's other Unix sockets under `/run` and `/var`, and a
  read-only bind does not stop a connection to one. It now masks `/run` and `/var`. Earlier releases are affected.
  Control c171.
- **The gate account must not be in the `docker` group** (`docs/USAGE.md` A1). That group controls the host, and bwrap
  keeps the caller's groups in the jail. No jail shows the Docker socket; controls c171 (d) and c172 (f) report an
  account in the group as WRONG. The hosted CI workflow takes the runner's user out of it and runs the suite through
  `.github/without-docker-group.sh`.

- **The fuzz lanes run in a jail.** `capped_off` (scripts/lib.sh) and every bwrap call of `fuzz/run_fuzz.sh` (cargo, the
  TON-TVM func and fift builds, the TRON-TVM and TON-TVM driver wrappers, the JVM and JS runs) used
  `bwrap --dev-bind / / --unshare-net`: offline, but the whole file system writable and the host's Unix sockets
  reachable, and the local workers of `--remote local:K` (cpp) ran with no jail at all. They now share one jail
  (`offjail_args`), the local workers included: no namespace shared, the file system read-only, `/home`, `/root`,
  `/run`, `/var` and `/tmp` masked, a fresh `/dev` and `/proc`; bound back read-only the harness, the Lean toolchain,
  the project, the CMake directory, the implementation and the pinned trees a lane may use (not the rest of FV_ROOT:
  other tasks and runs, keys, private trees), and writable only the run's directory and the corpus. libFuzzer (also
  `-fork`), ASan, LSan and UBSan work unchanged in it (LSan's ptrace of its own threads included). An `--remote
  ssh:NAME:K` worker runs on its leased host under its own systemd scope, not in this jail. A local worker of
  `--remote local:K` may write only its own bundle directory. Its `out/` comes back the way an ssh worker's does,
  through `unpack_out.py` (regular files only, no links, size caps), into a new directory of the gate. The gate
  refuses an `out/` that holds a symbolic link before it reads anything from it, for both transports. Every path the
  jail binds exists when the list is made: a pinned tree this host does not have is not listed, and its lane names
  it. A bind that fails later is an error (`capped_off` runs nothing). A Python venv is bound with its base
  installation, and the TON-TVM Python and source cache are bound at their own defaults. Control c172 checks the lines
  of run_fuzz.sh that run the code under test by their patterns (a static check, which a line in another form can
  pass). It also runs probe implementations through run_fuzz.sh: (g) with local jobs and with `--remote local:2`, a
  fee that is wrong when the probe runs outside the jail; (i) a bundle worker that writes the run's directory and
  plants a link in its out/, which must end ERROR with nothing written on the host.

  What a run is given is bound too, read-only: the implementation directory (`--impl-dir`, or the default beside the
  CMake directory, `../impl` or `../contract`), every element of a CMake definition's `;` list that is an absolute path
  to an existing file or directory (a path inside a longer value, such as `-I/opt/x`, is not bound), and the Solidity
  compiler's file when its configured path is a link. A missing implementation directory is an ERROR that names it. A
  path given by `--impl-dir` or a CMake definition that is, or contains, `/home`, `/root`, `/run`, `/var`, `/tmp`, the
  caller's home or FV_ROOT is refused (CONFIG FAIL), and so is one with a `:` in it. Control c172 (j) runs projects
  outside the harness tree without `--impl-dir`.

  The host guards (`FV_GUARDS=1`) read the chain node over the network, the NTP state and the host's processes, and the
  jail shows none of them to a local worker. `--remote local:K` with `FV_GUARDS=1` is therefore BLOCKED before any
  build, and the message names that cause, unless `FV_GUARD_TRON_CMD`, `FV_GUARD_NTP_CMD` and `FV_GUARD_INFER_CMD` are
  all set. Those set in a site file without `export` now reach the local worker. Guarded workers belong on `--remote
  ssh:NAME:K`. Control c45.

  Keep FV_ROOT under one of the masked trees, usually a home under /home. Neither this jail nor the gate's masks
  FV_ROOT by its own path: placed elsewhere, such as `/srv/fv`, its other contents can be read in both jails.

- **The class-guided retained set can vary between runs.** The notes said that the same binary, corpus, seed and budget
  give the same set. They need not: four such runs of one Go target kept 22, 23, 25 and 25 inputs. `fuzz.json` lists
  each run's set by hash, as before, and every input of the set is replayed by the verdict binary. A finding on a
  retained input is still FAIL, so a defect that only retention reaches can be found by one run and missed by another.

- **An OK of control c143 could claim more than it had checked.** Its trace parser (`writes_outside.py`) could lose a
  process in a jail with its own PID namespace, or one whose lines come before its parent's call returns. It then read
  that process's writes as unjailed, or against the wrong directory, so a write outside could pass. An OK of c143 in an
  earlier release was therefore weaker than its text. The trace now has the process numbers outside the jail
  (`--decode-pids=pidns`), and a child is linked where its parent's call starts. A process the parser cannot link is
  UNKNOWN, and the control is then WRONG. Control c143, synthetic traces g to k.

- **The Lake configuration is the gate's own check, not only the spec lint's.** `lake comparator` resolves the
  workspace (`lake env`) in Lake's sandbox with the network, and that step loads the project's configuration: a
  `lakefile.lean` is Lean code Lake elaborates there, and a `require` or a manifest package is fetched. Right after
  the spec lint and before the first lake invocation, the gate now refuses (ERROR, exit 3, stage `config`) a trusted
  tree with a `lakefile.lean` anywhere, a `lakefile.toml` that is missing or has a `require`, or a
  `lake-manifest.json` whose packages list is not empty, also when the spec lint is gone. Control c129 (l2).

- **Spec checkers against a hostile spec.** `prover/FvSpecCheck.lean` and `prover/FvMutCheck.lean` are elaborated
  against the toolchain alone and import the Challenge at run time; their inputs are JSON values, never Lean source,
  and every name they are given must be a plain dotted identifier (no `«»`, space, quote or line end; the patterns end
  at the end of the string, so a value with a final newline is refused too). `mutation.model_file` must be
  `spec/challenge/<Module>.lean` in the locked tree with no symbolic link on the way. The gate requires one status line
  per listed theorem and per mutant (`SPEC-SAT-COUNT`, `SPEC-MUT-COUNT`: ERROR). A Challenge that does not import
  `mutation.module` is one `SPEC-MUT-CONFIG` line. Controls c130 (k)-(o), (l2), (l3), (m2).
- **A mutant must be its original with one change of its kind, instances included.** The mutant check compares the
  elaborated terms. `Decidable` arguments are never a difference (a subsingleton). Every other instance argument must
  be the original's, and at the changed operator, or the changed literal's `OfNat`, the instance must be the one the
  toolchain alone synthesizes for that type: the checker imports the toolchain's modules a second time as a reference
  environment and asks there. So a mutant elaborated with another instance than the toolchain's reads `BADCOPY
  MUTANT`, whether the instance is named, an inline term, or put together from toolchain functions (`leOfOrd
  (Ord.opposite instOrdNat)`). This rule is about instances only: a macro or an elaborator of the spec is refused
  before it (the syntax guard, below). Controls c130 (n), (p), (q), (t)-(w).
  - Stated limits, all failing closed (`BADCOPY`): an operator swap whose honest new instance is the spec's own (a
    spec-defined type with a spec-defined `LE`); a swap that an extra import of the spec would honestly change; an
    instance that is equal in meaning but not definitionally equal to the synthesized one (`leOfOrd Nat instOrdNat` for
    `instLENat`). The only remedy is to write the operation so that the toolchain's instance applies. Declaring the
    mutant equivalent does not help: `BADCOPY` is decided before the equivalence list is read.
  - The reference import needs Lean's initializer execution (Lean loads instance tables no other way). It is the
    last import of the process and a later one is refused; before it the search path is set to the toolchain's library
    directory alone; after it every module of the reference environment must have been read from there
    (`SPEC-MUT-CONFIG` otherwise, never a verdict), and a module that carries a toolchain module's name but was read
    from elsewhere is `SPEC-MUT-CONFIG` as well. Control c130 (x).
  - Matchers: after a run-time import Lean does not know the spec's matchers; they are registered from the spec's own
    modules' entries, only for constants named `<decl>.match_<n>` declared in the registering module. Control c130 (r)
    is a drift guard only: Lean 4.36 itself ignores a matcher entry whose constant is not named `match_<n>`, so the
    case has no red; a spec's own definition named `<x>.match_<n>` can only produce a `BADCOPY` (fail closed).
  - Structure eta: `{ s with f := s.f }` elaborates to `s`, so the comparison expands a term to its structure's
    constructor over its projections, for a structure that is not recursive and has one constructor, and compares the
    fields. For a recursive structure Lean elaborates the same no-op update to `c` as well, and the comparison does
    not follow it: such a mutant reads `BADCOPY` (fail closed). The only remedy is to write the update so that it is
    not a field copied to itself (a declared equivalence does not rescue a `BADCOPY`). Control c130 (s).
- **A hostile spec could get a false KILLED or a false `spec_sat` OK.** Affected: v0.4.1 by the three findings
  below and by the two unchecked-proof findings (N2a, N2b) further down; v0.4.0 by the third below and by N2a and
  N2b (by reasoning; not run on v0.4.0). Each needs a spec author who writes the spec to deceive its own checks. Each was
  reproduced on v0.4.1 through the gate before it was fixed.
  - Graded MEDIUM: a macro of the spec moved a mutant's change to another site. The mutant text is fixed by the lock,
    but a macro in the model's module or in a module of `mutation.imports` applied when that text was elaborated: the
    text of mutant 1 (`a - b + 2`, which the statement does not rule out) became mutant 2's change (`a + b - 2`,
    which it does), and both read `KILLED`. Now: (1) the syntax guard. No own module that the mutation module
    imports, directly or through others, may declare syntax (a notation, `syntax`, `macro`, `elab`, `macro_rules`,
    `elab_rules`, a parser or elaborator constant), read from the environment, not the text: `SPEC-MUT-CONFIG custom
    syntax in the model or the mutation imports`. Syntax in a module only the Challenge imports is not concerned.
    (2) The kind and the site of a mutant come from the generator's output through the gate, not from the elaborated
    doc comment. A model function is read together with its auxiliary definitions, the ones that hold its body in the
    kernel (the structural-recursion body `f._f`, the well-founded wrapper `f._unary`, where- and let-rec helpers),
    each paired with the mutant's own, and the one change must lie in exactly one of them; an auxiliary definition
    without a counterpart is `ERROR AUX` (control c167). For an operator kind the model function with its auxiliary
    definitions must hold exactly as many occurrences of the operator as the text has sites, and the mutants of the
    kind take the occurrences one to one: each change at an occurrence, no two mutants at the same one (the second is
    BADCOPY and names the first); a count that differs (`a+b` written without the spaces the generator looks for) is
    `ERROR SITES`, stage ERROR. The rule binds the set of sites, not which mutant number has which: Lean puts the
    fields of a structure instance in the declaration's order, so the text's second site can be the term's first
    (examples/risk-limit has that shape; control c130 (z5)). For the six literal kinds (`:= 1`, `:= 0`, `= true`,
    `= false`, `, true,`, `, false,`) the sites cannot be counted (the elaborated function holds every literal 1, not
    only the text's `:= 1`): the change must be at a literal of the kind's value and no two literal mutants of a kind
    at the same literal, and its binding to the text's site rests on the syntax guard.
    (3) The mutant must have its original's type. Controls c130 (z0), (z1), (z3), (z4), (z5), c167, c168.
  - Graded MEDIUM: data named like an auxiliary proof was not compared. Every constant with a name component
    starting `_proof` or `_auxLemma` was replaced by one placeholder, so `k._proofA` (x + 1) and `k._proofB` (0),
    two functions, compared equal, and a second change went unseen (also in v0.4.1's copy check). Now only a theorem
    or a constant whose type is a proposition is replaced. Control c130 (z2).
  - Graded HIGH: `spec_sat` accepted a companion that is not a theorem (v0.4.0 and v0.4.1). `unsafe def x_sat : ∃ n,
    n < 0 := x_sat` has the companion's type and no axioms, and read `OK`: a statement whose hypotheses never hold
    passed the stage built to stop it, and then any implementation proves it. Now `SPEC-SAT <name> NOTHEOREM
    <name>_sat`, FAIL. Control c129 (k). The TRIVIAL label did not catch it and is not meant to: it lists what
    `decide` or `rfl` closes, a hint for the reader, never the check for vacuous hypotheses (it missed `(hf : False)`
    beside a satisfiable hypothesis).
  - Graded HIGH (N2a) and MEDIUM (N2b): a theorem the kernel never checked (v0.4.0 and v0.4.1). The spec's own code
    runs while the spec is built. A `run_cmd` in the Challenge can add a declaration with `debug.skipKernelTC` set:
    it is stored as a theorem, has the right type and no axioms, and its value is anything (`True.intro`). As a
    `_sat` companion it read `OK` for hypotheses that never hold (N2a); as a kill it read `KILLED` for a mutant
    that survives (N2b). No later stage checked these proofs: the exports hold the listed theorems only. Now, two
    layers. (1) The spec lint (`scripts/spec_lint.py`), on the trusted tree before the gate's first `lake`
    invocation (spec or solution: Lake runs what a spec holds, a `lakefile.lean` or an `#eval`, at the first build),
    and again first in both spec stages, over every `.lean` file of the trusted tree (outside `.lake`), comments removed: it refuses `import Lean*` and `import Lake*`, `#eval`, `#exit`, `run_cmd`,
    `run_elab`, `run_meta`, `initialize`, `builtin_initialize`, `set_option debug.*`, `skipKernelTC`,
    `implemented_by`, `extern`, `unsafe`, `computed_field` (its function is the author's logic under a type, with no `def` the
    mutation generator reads), and every syntax declaration (`syntax`, `macro`, `macro_rules`, `elab`,
    `elab_rules`, `notation`, `infix`, `infixl`, `infixr`, `prefix`, `postfix`, `declare_syntax_cat`). A finding is
    `SPEC-LINT <file>:<line>: <what>`: nothing is built, both spec stages are ERROR with these lines as their log,
    every other audit stage reads `not run: spec lint refused` (SKIP), and the gate is ERROR, exit 3. Comments are found by
    `scripts/lean_lex.py`, which reads a subset of Lean 4.36's lexical forms; every form the reviews found Lean
    to read otherwise is a finding. The lakefile is the
    spec author's too and steers the build: a `lakefile.lean` is refused (Lake runs it), a `lakefile.toml` may hold
    only `name`, `version`, `defaultTargets` and `[[lean_lib]]` tables with `name`, `srcDir`, `roots`, `globs` (no
    `require`, no compiler options, arguments or plugins), and `lake-manifest.json` must list no package. An honest spec
    that needs an option outside this list is refused too: ask; the allow-list changes only by release. Behind
    the lint, read from the built modules and not from the text: a module of the spec that imports a module of
    the compiler (`Lean`, `Lake`) is `SPEC-SAT-CONFIG` and `SPEC-MUT-CONFIG`, FAIL. (2) The kernel
    replay: every accepted companion (`OK`), kill (`KILLED`) and equivalence proof (`EQUIV PROVED`) is exported from
    the solution-free tree with all it rests on and checked by con-leche and con-ron, the kernels the solution goes
    through. The list must be the accepted lines' names, one each, and each must be a theorem of the export; a
    kernel that does not accept, a missing name or another count is `SPEC-REPLAY ERROR`, the stage's ERROR
    (`stages/<stage>.replay.log` has the kernels' output and the seconds). Controls c129 (l), (m), (n), c130 (z6),
    (z7), (z9).
  - The replay's added names. The export also names seven Nat operations of the toolchain, a fixed list of the
    harness and never the spec's: `Nat.pred Nat.add Nat.sub Nat.mul Nat.ble Nat.div Nat.mod` (`REPLAY_ADDED` in
    `scripts/gate_inner.sh`). They only add the toolchain's own definitions to the exported stream; the count
    binding and the theorem check stay on the accepted names. Before the export, `prover/FvInitNames.lean` checks
    each against the Challenge as exported: a constant declared in a module whose root is `Init`, read from the
    toolchain's library directory (with links resolved, inside the toolchain). Anything else is `SPEC-REPLAY ERROR`
    naming the name, and nothing is exported. Why: con-leche installs a certified Nat operation (`Nat.land`,
    `Nat.lor`, `Nat.xor`, the shifts, `Nat.gcd`, `Nat.div`, `Nat.mod`) only when the operations its install guard
    reads are already in the stream; otherwise both kernels decline with "unsupported Nat.div/mod environment". An
    export from the accepted names alone can lack them. Example: a match with overlapping arms and a catch-all
    (`| [] | [x] | _`) is compiled through a sparse casesOn helper that reaches `Nat.land`, whose certificate is
    spelled over `Nat.mul`, which nothing of the spec reaches. So an honest kill was refused. Measured (value only,
    2026-12-10): the kills alone, or with `Nat.div` and `Nat.mod`, are refused by both kernels; a match whose arms do
    not overlap (`| [] | [x] | _ :: _ :: _`, or a nested match) needs no helper and is accepted.
    - Where the set comes from: the added set is con-leche's `natOpDeps` union
      (`ConLeche/Kernel/CoreDefs.lean:529`, read with `divModEnvGuard`, `Checker.lean:300` and 416-424, and
      `natOpGuard`, `CoreDefs.lean:626`), read at con-leche checkout 5ea446d (2026-11-21). The toolchain's binaries
      are dated 11-16, so that checkout is not proven to be their source.
    - con-ron's own set could not be read: only its binary is on the host, though its symbols show the same guard.
    - Measured accepted by both kernels with the set: kills reaching `Nat.land`, `Nat.lor` and `Nat.shiftRight`.
      Without it, `Nat.land` and `Nat.lor` are refused and `Nat.shiftRight` alone is accepted.
    Controls c133 (f), (n), (o) (honest replays), (red p) (without the added names: ERROR), (q) (a look-alike
    `Nat.mul` declared by a spec module, or by a module named under `Init` outside the toolchain: NOTINIT; through
    the gate, a spec constant among the added names: ERROR), (red q).
  - v0.4.2 development only (never released): the syntax guard did not see a macro that an `initialize` block of a
    module in `mutation.imports` registers while the mutants are compiled (N1), and an `#eval` in the Challenge
    could put another module's built file in the place of the macro module's, so that the guard read no syntax
    (N2c). Now the guard also refuses an own module with an initializer entry (`SPEC-MUT-CONFIG`), the module that
    registers a macro needs the compiler's modules and is refused for that import, and the lint refuses both
    texts. The guard still recognises a macro or elaborator constant by its type's head constant only; a type that
    merely unfolds to one cannot be written without importing the compiler, which is refused. The rewritten build
    file is closed by the lint alone: the replay would catch it only if the forged environment no longer checked,
    and in the control it does check. Controls c130 (z6), (za), (z8).
  - A spec with a dependency package is refused (`SPEC-LINT`: the manifest lists a package): a package's code is
    built with the spec and is not read by the lint.
  - Honest specs that read ERROR or CONFIG (all fail closed, none a verdict). `ERROR SITES`: an operator of the
    text in a place the comparison does not walk (the type of a `have`, `let` or `show`, a type ascription, a
    named implicit argument), or an occurrence the text does not show (a default argument value filled in at each
    call, the motive of a dependent match, `a+b` without spaces). `SPEC-MUT-CONFIG`: any syntax declaration or
    initializer in an own module the model or the mutation imports reach, a dependency package's included.
    `SPEC-LINT`: any of the words above outside comments, also as an identifier (`extern`, `unsafe`), a comment
    after a string on one line, a `.lean` file anywhere in the trusted tree, a `lakefile.lean`, any lakefile key
    or table outside the short list, any dependency. Not mutated at all, and not reported: logic inside an instance body or inside a
    helper that is no model function. A `_sat` companion, a kill and an equivalence proof must be declared with
    `theorem`: a `def` of the same type reads NOTHEOREM.
  - Nothing shipped is affected: every `_sat` companion and every kill in the repository's specs is a theorem that
    both kernels accept, none holds a construct the lint refuses, none declares syntax in the model or the mutation
    imports, and none has data under such names; their `SPEC-MUT` and `SPEC-SAT` lines are the same as under v0.4.1.
  - Smaller, same checker: the instance check's heartbeat limit counts from the check, not from the start of the
    process; the spec's matcher entries are used for inlining only, not in the environment the kill and the
    equivalence are compared in; the probe's own module comes first on its search path.
  - Stated gaps: three of these changes have no control, because no input is known that the code before them got
    wrong: the heartbeat limit's starting point, the matcher entries kept out of the comparison environment, and the
    comparison of the mutant's type with its original's. And the instance and eta rules of c130 (p), (t), (u), (v)
    and of (s) for a second field or another term's projection can only be reached by a spec with a macro, which the
    lint and then the syntax guard refuse first: those cases are controlled on gate copies without the lint (one
    changed line) and without the guard (one more), both diffs printed by the control, while (n), (q2), (s2) and
    (w2) reach the same rules through the gate itself. The same holds for the other layers behind the lint
    (NOTHEOREM for an `unsafe def`, the guard's CONFIG, the replay's ERROR): the gate itself reads `SPEC-LINT` for
    each of those inputs (c129 (l)), and the layer behind is read on the copy without the lint.
- **The control suite keeps a control's `ERROR` line as `ERROR`.** `run_controls.sh` took only OK, WRONG and SKIP
  for a verdict word, so such a control was reported WRONG twice more. Control c161.
- **A control's own failure is `ERROR <case> setup`, never `WRONG`.** c129, c130, c133, c134 (a red patch that did
  not apply, with the control's line numbers), c161, and c147 (g). c147 (g) no longer crashes when the function
  under test has already ended a child (its clean-up took the gone process for an error). A child that is not
  running before a call is a setup failure. Each WRONG of (g) names what it saw: the child gone or alive, after
  which signal, and the calls made.
- **Signal controls refuse a start with HUP, INT or QUIT ignored.** c40, c66, c67, c137, c145, c147, c149 and c155
  print the mask their commands inherit and give `ERROR`, not a verdict, when one of the three is ignored (a job
  started by a script without job control): a signal the control sends would be dropped, which read as `WRONG`.
- **The spec's own modules are all that are not the toolchain's.** A module is the toolchain's when its `.olean` was
  found in the toolchain's library directory and, with links resolved, lies inside the toolchain's directory (path
  components are compared, never a string prefix). Every other imported module is the spec's own: wherever the locked
  lakefile puts the build (`buildDir`), a link to a toolchain file from another directory, and a dependency package's
  modules. The challenge, model and mutation modules must be own (`SPEC-MUT-CONFIG`). `FV_OWN_LIB` is gone. Cost: the
  helper search follows a dependency's declarations too, up to 200000 constants; past that every mutant reads
  `BADCOPY BUDGET` (fail closed). Controls c130 (y).
- **The helper check follows types and constructors.** A declaration outside the model that a listed statement uses
  must not depend on a mutated function by its value, its type, its constructors or a structure it projects from
  (before: values only, so an inductive predicate or a structure with a proof field carried the original model into
  the statement unseen). Controls c133 (i)-(k).
- **Proved equivalences.** An entry of `mutation.equivalent` may name a `"proof"`: a theorem `<ns>.<name>` stating
  exactly `∀ args, mutant args = original args` with permitted axioms only (`EQUIV PROVED`, else `EQUIVBAD`).
  `"equivalent_proofs": "required"` in the mutation section makes a proof mandatory (`EQUIVUNPROVED`). A proof, and a
  kill, must be a theorem: a definition of the right type (`unsafe def p : T := p`) is `EQUIVBAD` / `NOTHEOREM`.
  Controls c130 (h)-(j), (h2)-(h4), (b2).
- **The generator's pattern mask.** `scripts/spec_mutate.py` puts no mutation site in a match-arm pattern. The mask
  covers an arm from its bar to its own arrow only: the bar must be code (not a comment), `|>` and `||` are not arms,
  and the mask ends at the end of the line unless the arm's `=>` comes before the next arm or a blank line (the first
  form of the mask, never released, ran to the next `=>` anywhere and dropped real sites). The ten `Mutants.lean` files
  in the repository are unchanged. Known limit: an arm that is neither at a line start nor after `with` or `fun`
  (`… | n + 1 => …` on one line) is not masked; a mutant there fails to elaborate and the stage is ERROR (fail closed).
  Control c130 (g).
- **CPU caps stay inside the caller's affinity.** `FV_CPUSET` (and `TIER2_CPUSET`) default to the CPUs the process
  inherited (`FV_CPUSET_INHERITED`, measured from `/proc/self/status`, never read from the environment); before, the
  default was `0..nproc-1`, which inside a 2-CPU scope is CPUs 0-1, outside it. A set that reaches outside the
  inherited one, is not a CPU list of this host (numbers and `a-b` ranges below `nproc --all`, checked before anything
  is expanded; taskset's stride form `0-10:2` is not accepted), or cannot be checked because the affinity cannot be
  read, is refused: `CONFIG FAIL`, return 125 from `capped` and `sbx`, exit 3 from `verify_proof.sh`, `run_fuzz.sh`
  (fuzz.json: ERROR with `.env.cpuset`) and `tier2_server.sh start`. Control c154.
- **Steps and signals.** The step group no longer relies on a systemd scope stop and no longer asks for SIGTERM when
  its parent dies (v0.4.1's notes describe both): the caller-side process is a subreaper as well and ends what a killed
  step leaves, and the parent-death signal is a real-time signal of its own, so it works when TERM is ignored. TERM,
  INT and HUP that were ignored when `formal_task.py` started stay ignored. Processes are signalled through a pidfd
  after a check of the recorded parent; only "no such process" counts as gone (elsewhere the pid path is used);
  "nothing left" is decided by `waitpid` (ECHILD), not by one empty walk of `/proc`; the caller-side process checks
  again after any exit of 128 or more. A step ended by signal N exits 128+N. A step on a terminal stays in the
  caller's job. A step on a task that does not exist is refused ("no task") before anything is made. Controls c145
  (h)-(k), c147 (c)-(g), c149, c155.
- **pretag_check exits 2 when it checked nothing.** No evidence directory, evidence directories without a file, a
  guard that did not run or a directory it could not list: exit 2, never OK. `scripts/evidence_guard.py` prints how
  many files it checked and names what it passed over (links, non-files). Control c153.
- **No `producer | grep -q` under `pipefail`.** With `set -o pipefail`, `producer | grep -q X` is 141, "not found",
  when X is found while the producer still writes (grep leaves at the first match, the producer ends by SIGPIPE), so
  a check that X is absent could pass with X present. Every such pipeline in the harness and its controls now greps a
  file or a variable. In harness code this was the shipped bundle's member check in `fuzz/run_fuzz.sh`: a bundle with
  a `..` member early in a long member list passed it and was stopped only by tar at extraction (ERROR "cannot read
  bundle"); it is now BLOCKED before extraction. Control c39 (e).
- **Smaller:** `writes_outside.py` resolves the executed program (execve and execveat, relative names against the
  tracked working directory) and only the pinned bwrap makes a jail (c143); the pre-sign rehearsal checks the real
  toolchain trees; RUN lines print the full harness record; corpus files are binary.
- CLOSE stops at each language's fuzz-record refusal (control c165)
- Every script the control runners start by its path in the harness (`"$ROOT/…"`) is executable, and 100755 in git in
  a checkout; hosted CI checks the same with `tests/harness_fv_controls/runner_modes.py` (control c166).
- `tests/harness_fv_controls/evidence/red-v042.txt` holds red runs of controls added in this release or changed for a
  fix in the gate: the control on the code before the fix, or with the fix taken out. Not every new or changed control
  has an entry there (most controls of the Go, Java/Kotlin and JavaScript packs have none), and no red can be built for
  c171 (d) and c172 (f).

### Go language pack

- **`--lang go`.** A Go implementation (a module exporting C functions through cgo) is built by the pinned Go
  1.27.4 toolchain as a c-archive with libFuzzer coverage and comparison instrumentation
  (`-tags=libfuzzer -buildmode=c-archive -gcflags=all=-d=libfuzzer -trimpath`) and linked into the C++ comparison
  loop and its classify build (`GO_IMPL_ARCHIVE`, which `--cmake-arg` cannot set). The toolchain is pinned by its tree
  digest (`FV_GO_TREE_SHA256`, `scripts/tree_digest.sh`; ERROR when it differs) and recorded in `.env.trees.go`;
  `fuzz.json` `go` records the version, the `go.mod`/`go.sum` digest (not the archive's sha256), the build command and the
  go command's settings. `formal_task.py init --lang go`; `tests/lang_rehearsal.sh go` (CLOSED with the clean
  implementation, CPP_BUGFIX with the drift one). Example: `examples/risk-limit-go` (the risk-limit spec, unchanged
  lock). Docs: `docs/LANGUAGES.md` (Go), `THIRD-PARTY.md`.
- **The Go build's environment is the harness's.** The go command runs offline in a network namespace with an
  environment set whole (`env -i`): `GOPROXY=off`, `GOTOOLCHAIN=local`, `GOENV=off`, `GOWORK=off`, `GOFLAGS` empty,
  `HOME`, `GOPATH`, `GOMODCACHE` and `GOCACHE` in the run's directory. The settings it sees are checked before the
  build (ERROR otherwise). Changed from the earlier unreleased pack: its module cache was a shared one
  (`FV_GO_MODCACHE`, default `$FV_ROOT/go-modcache`); it is now the run's own and empty, so dependencies must be
  vendored in the implementation directory, where they are hashed with the sources.
- **Controls c91–c95 and c150** (`tests/harness_fv_controls/run_go_controls.sh`, part of `run_controls.sh`; SKIP
  without the toolchain unless `go` is in `FV_REQUIRE_LANGS`): c91 clean PASS with the record, c92 drift, c93 the
  silent wrap, c94 the pins (tree, a module that is not vendored, a newer Go in `go.mod`), c95 a branch only the Go
  code tests, reached through the instrumentation; c150 the caller's `GOFLAGS`, `GOPROXY`, `GOMODCACHE`, `GOPATH`,
  `GOCACHE`, `GOENV`, a go/env file under the caller's `HOME`, a `go.work` in a parent directory and one named by
  `GOWORK` never reach the build.
- **What the Go build would not instrument is refused before it, in three layers** (`docs/LANGUAGES.md`): a first
  pass over the files (`fuzz/go/check_sources.py`; it reads imports as Go tokens), the Go parser's reading of every
  cgo preamble, and the go command's own view (`go list -deps`). Refused: C, C++, assembly and other non-Go files,
  `.syso` objects, a cgo preamble with more than `#include <name>` of a system header, an include that resolves to a
  file in the package directory, any import of `"C"` but the exact line `import "C"`, a file constrained to `libfuzzer`, a
  package from outside the implementation directory, an archive defining a libFuzzer or sanitizer name (`__msan_*`
  included: libFuzzer calls a defined `__msan_unpoison` on every input), and an archive defining any C name that is
  neither the binding's (`extern "C"` in `binding.hpp`) nor the cgo runtime's. The ERROR detail names the layer
  (c94 (e1)-(e9), (g1)-(g4), (f)-(f5)). `FV_GO_CASES` (reds only) gives c94 no verdict: a selected run is never OK
  (c20b (c), (d)).

### Java and Kotlin language pack

- **`--lang jvm`: Java and Kotlin implementations under Jazzer.** `fuzz/run_fuzz.sh --lang jvm` (and
  `formal_task.py init --lang jvm`) runs Jazzer v0.30.0 on a pinned Eclipse Temurin JDK 21.0.13.1+2 with the
  harness's loop (`fuzz/jvm/fv/FvDiff.java`); the project supplies an `fv.Binding` class (`[jvm] binding` in
  `fv.toml`), the oracle is called through the harness's JNI bridge (`fuzz/jvm/fv_oracle_jni.c`), and `.kt`
  sources are compiled by a pinned Kotlin compiler 2.4.21. The JDK, Jazzer and kotlinc trees are pinned by their
  digests in `config/pins.env` (`FV_JDK21_TREE_SHA256`, `FV_JAZZER_TREE_SHA256`, `FV_KOTLINC_TREE_SHA256`, with the
  archives' URLs and sha256); another tree, or a run without the pins, is ERROR before anything is built. Every JVM
  process (javac, kotlinc, Jazzer) runs offline, under `env -i`, from the run's own directory, never with the host's
  `/tmp` (each jail of the fuzz processes has a `/tmp` and a working directory of its own, so two workers never share
  the JVM's files there);
  the oracle and the JNI bridge are built by cmake and clang in the gate's cleaned environment, offline. The compiled
  classes, the bridge, the oracle and the pinned trees are read-only during the campaign and digested again before
  the verdict (a change is ERROR); classes compiled into the harness's package, a package of the Jazzer jar, or a package
  Jazzer never instruments are refused (that list was copied by hand from the pinned jar and is tied to the Jazzer tree
  pin: another Jazzer tree is ERROR until the list is read again). An exception
  of the implementation is a FAIL; one of the binding or of loading the oracle is ERROR. The edge-case
  classification and the class-guided retention run for JVM bindings too (`fuzz/jvm/fv/FvClassify.java`, the
  binding's `describe()` with `fuzz/jvm/fv/Sink.java`; generic classes only). `fuzz.json` records `jvm`, CLOSE
  requires it complete and carries it into the closure. Example: `examples/risk-limit-jvm` (Java, Kotlin, drift and
  wrap variants, on the risk-limit spec and its signed lock). Ported from the earlier language-pack line onto this
  line's environment guard, source record, tree pins, network namespaces and classification; see docs/LANGUAGES.md.
- **Controls c96–c101 and c151** (`tests/harness_fv_controls/run_jvm_controls.sh`, part of `run_controls.sh`; SKIP
  without the toolchain, WRONG when `jvm` is in `FV_REQUIRE_LANGS`): clean Java (PASS) and Kotlin (PASS with two
  workers and the corpus merge); drift and wrap FAIL; c100: another tree or a pin unset, the project's own fuzzer
  entry point, classes in the harness's or Jazzer's package, a binding that throws, an oracle function with too many
  arguments, compiled classes changed after the build: ERROR; an exception thrown by the implementation, a hang, an
  unbounded heap allocation, memory held outside the heap past `rss_limit_mb` and a stack overflow: FAIL; the correct
  implementation under `rss_limit_mb = 1000`: PASS, its peak RSS printed (ERROR when the host leaves it too little
  room); writes into the class path: none land; a setup failure of a control: ERROR, never WRONG;
  c101: a 64-bit equality in Java code reached by Jazzer's comparison hooks; c151: with the caller's `CLASSPATH`,
  `JAVA_HOME`, `JAVACMD`, `JAVA_TOOL_OPTIONS`, `_JAVA_OPTIONS`, `JDK_JAVA_OPTIONS`, `JAVA_OPTS`,
  `JAVA_FUZZER_CLASSPATH`, `JAZZER_*` set and a class and a jar planted, no marker and no change (of these, the agent
  options and `JAVACMD` were seen live in a red run without the defences; the class path ones and the planted class
  were not, the class path being explicit), a site file that exports `JAVA_TOOL_OPTIONS` is ERROR, and a name a
  site file exports that is on no refusal list does not reach the JVM. `tests/lang_rehearsal.sh jvm`: the clean task
  CLOSED with the JVM record in the closure, the drift task CPP_BUGFIX.
- Not in this pack: domain classes for JVM bindings, `--remote` workers for `--lang jvm`.

### JavaScript language pack

- **JavaScript implementations (`--lang js`), CommonJS only:** ES modules are not supported by the JS pack in this
  release and are refused (use CommonJS). Jazzer.js 4.0.0 (libFuzzer inside Node.js) on a pinned Node.js v24.22.3
  drives a harness-owned loop (`fuzz/js/fv_diff.js`); the oracle is called through the harness's Node-API bridge
  (`fuzz/js/fv_oracle_napi.c`), and every uint64 is a BigInt end to end: a returned value that is not a BigInt in
  [0, 2^64) FAILs as `domain: …`, an exception the code throws as `js exception: …`. Node.js is pinned by the tree
  digest of nodejs.org's archive (`FV_NODE_TREE_SHA256`; the gate host's install was checked against a fresh download
  of the pinned archive). Jazzer.js is installed afresh in every run, offline: `npm ci --offline --ignore-scripts` of
  the harness's `fuzz/js/npm/package-lock.json` (sha512 integrity for each of 105 packages) from a copy of the pinned
  npm cache, in a network namespace; the resulting tree must equal `FV_JAZZERJS_NODE_MODULES_SHA256` and is made
  read-only; that tree and the Node.js tree are digested again before the verdict. Edge-case classification (`classes.js`, `fuzz/js/fv_sink.js`, `fuzz/js/fv_classify.js`) and the
  class-guided retention pass work as for Python, so a JavaScript campaign closes without `--reduced-coverage`.
  `formal_task.py init --lang js`. Example `examples/risk-limit-js` (the risk-limit spec, no new lock); controls
  c102–c107; `tests/lang_rehearsal.sh js`. The closure keeps the campaign's `js` record (`fuzz.js`, and the pins line
  of closure.md), as it keeps `evm`, `tron_tvm` and `ton_tvm`. `fuzz/worker/merge.py` counts Jazzer.js's
  "Uncaught Exception" line as a failure. CommonJS implementations only: code Jazzer.js would not instrument is
  refused (a path or a name containing `node_modules`, `.node` and TypeScript files, `.cjs` files as not verified, and
  every ES module form, a dynamic `import()` included; Node runs with `--no-require-module` and the harness's
  preload `fuzz/js/fv_esm_guard.js`; and `fv_diff.js` checks that every function the
  implementation defines and exports carries the coverage counters (builtins, vendored wrappers and expression-bodied
  arrows are not checked; classes through their methods); c107b). The driver's SETUP / ORACLE ERROR lines count only with its exit 88, and its exit statuses (86,
  88) leave through the bridge's `_exit`; an exit 88 keeps no input. The run's bridge, oracle and wrappers are
  read-only for the campaign and mounted read-only with the Lean runtime and the harness's JS drivers in every fuzz
  process, in a PID namespace of its own; all of them are digested again before the verdict, and one that cannot be
  read at the start is ERROR (c102c, c102g, c102h, c106i; test hooks `FV_TEST_HOOK_JS_TREE_EDIT`,
  `FV_TEST_HOOK_JS_RUN_EDIT` and `FV_TEST_HOOK_JS_DIGEST_UNREADABLE` for c102b, c102c, c102h); CLOSE refuses a js record without those digests or with trees other than their pins (c102d). Ported from the language-pack line of 2026-11-26 onto this release's
  rules (environment guard, source record, network namespace, tree digests, run-local TMPDIR); new against that port:
  the per-run install, the classification, the merge path, the `-timeout` passed to Jazzer.js (which otherwise
  appends `-timeout=5` after the harness's flags), and c152. TypeScript is not compiled by the harness: a TypeScript
  implementation is coupled through its compiled JavaScript (`docs/LANGUAGES.md`).
- **The Node influence channel is closed (control c152).** Every Node process of a run (npm, the fuzzers, the
  classification) runs under `env -i` with an empty home of its own, so a caller's `NODE_OPTIONS`, `NODE_PATH`,
  `NODE_EXTRA_CA_CERTS`, `npm_config_*`, `JAZZER_*`, a user `.npmrc` and the global folders (`$HOME/.node_modules`)
  never reach it (the clean re-exec already drops every non-`FV_*` variable; this is a second layer), and a
  `node_modules` or `package.json` in a directory above the implementation, the binding, the driver or the Jazzer.js
  tree is ERROR before any build.

### Changed

- The generator no longer mutates a Boolean `&&` or `||` that shares its expression with another `&&` or `||`. Swapped as text, it could regroup the chain (`a && b && c` with its first `&&` swapped reads `a || (b && c)`), so the mutant was not the function with one operator changed; this affects every earlier release that has the generator. Such sites are listed in a new header line of the generated module (`-- unmutated: …`) and in the gate's record (`spec_mutation.json` `unmutated_sites`, and the closure), and they count in the coverage; written with parentheses, each operator is a site again. A locked spec with such a chain must regenerate its mutants module and be locked and signed again. The shipped specs have none, and their mutants modules are unchanged. Control c168.
- Definitions inside a `mutual` block are not mutated: the generator copies each definition alone. This is unchanged from earlier releases.

### Fixed

- Control c40 could not observe an interrupt (INT or QUIT) sent to its decoy process, because the decoy was started with those signals ignored; a guard that interrupted the decoy would have passed. The decoy now starts with default signal handling, and a red control covers the interrupt path. This affects the controls shipped in v0.4.0 and v0.4.1; the guard itself is unchanged.
- The TRON-TVM and TON-TVM source checks no longer write into pinned trees. They ran `git status` on the pinned java-tron tree (since v0.3.0) and on the TON source cache (since v0.4.0), which rewrote the tree's git index. Both checks now run git without optional locks. Only the index's stat cache changed; the indexed content did not.
- Rust builds no longer write cargo's cache tracker (`.global-cache`) into the pinned Rust toolchain tree. cargo now runs under bwrap, with a directory of the run mounted at the pinned CARGO_HOME path and the registry, cargo's `bin` directory and RUSTUP_HOME read-only, so the paths cargo passes to rustc are unchanged. Rust builds, including the EVM lane's build and the TON-TVM controls' driver build, now need bwrap. With a pinned cargo that keeps this tracker, earlier releases wrote it into the pinned tree on every build. The built harness and oracle are byte-identical to before.
- The pre-sign rehearsal now removes its working root when it ends, unless asked to keep it. The root holds hard links into the pinned toolchain trees, so a kept root must not be written in place.
- Control c113 reported WRONG, not ERROR, when it could not add its hook line to its own copy of `config/hosts.env`
  (as with a read-only installed `hosts.env`): the copy's campaign then ran without the hook, so there was nothing to
  record. The control now makes its copy writable first, and a failed copy or edit is ERROR. This affects the control
  as shipped since v0.3.3; the recording of test hooks is unchanged.
- The mutation generator renamed `f` (or `T.f`) inside the name of another declaration called `f.<name>` (`def f := f.helper n` became `f_mut1.helper n`, which does not exist; a theorem `f.lemma` likewise) and copied a model function `f.<name>` as a caller of `f`; the spec's mutants module did not build. A name `f.<name>` that the model file declares itself (a definition, a theorem or an instance, in a namespace block too) is now no reference to `f`. This affects v0.4.0 and v0.4.1; the shipped specs have no such name. Control c167 (l), (m).
- The mutant check compared a copied caller by its own definition only, so a caller whose body lies in an auxiliary definition (a where-helper, a structural-recursion body) could keep calling the original function in its copy and still be taken as copied; a statement that the original model meets could then read KILLED. Each auxiliary definition of a copied caller is now compared with the copy's. This affects v0.4.0 and v0.4.1. Control c167 (q).
- Spec mutation: a listed statement, or a Challenge definition it reaches, that named a mutant (or any other constant of the mutation module) let that mutant read KILLED whatever the model function did, because the substitution turned the statement into one about the mutant itself. Such a statement is now refused (`BADCOPY STATEMENT`). Affects v0.4.0 and v0.4.1. Control c169 (a)–(c).
- Spec mutation: a model definition the generator did not read (one with a doc comment on its line, more than one attribute, indentation or `nonrec`) had its mutation sites neither mutated nor listed, and the gate passed; no hostile author is needed for this. The generator now reads these forms and refuses a `def` or `abbrev` it does not read, and the checker requires every definition of the model module to be one the generator reads (`SPEC-MUT-CONFIG model definition … is not read`). Affects v0.4.0 and v0.4.1. Control c169 (d)–(f).
- Spec mutation: a declaration that a copied caller used without being copied itself, and that used a mutated model function, kept the copies calling the original through it, so a mutant read KILLED; an ordinary spec can be written so. This held for an instance of a class declared in another module of the spec (`instance : HasF3 := ⟨fun n => f3 n⟩`, used by a caller through `HasF3.val`) and for a definition outside the mutation namespace with a helper (`def a2 (n) := go n where go (k) := SM.f2 k`). Whatever the copied functions use through the spec's own modules must now be copied when it uses a mutated function (`BADCOPY CALLER`). Affects v0.4.0 and v0.4.1. Control c167 (c1)–(c3).
- Spec mutation: in a definition written with equations (`def f : A → B` followed by `| ... => ...` arms), the generator took the header to run to the first `:=`, which can lie inside an arm (`{ s with t := ... }`), so the sites before it were neither mutated nor listed, and the gate passed. The header now ends at the first equation arm or at the first `:=` outside brackets. Affects v0.4.0 and v0.4.1. Control c169 (hd).
- Spec mutation: text the generator misread could hide the rest of its line: a character literal holding a quote after `!` (`!'"'`), a doc comment opened as `/--/`, and a string holding a brace (an interpolated `s! "…"`, `dbg_trace "{…}"`). A function whose sites lay there was reported under `SPEC-MUT-ZERO`, as if it had none, and the gate passed. Such text is now refused, and every function's sites of each operator kind are counted in Lean and compared with the text's (`SPEC-MUT-CONFIG SITES`). Affects v0.4.0 and v0.4.1. Control c169 (y), (z), (z1), (z2).
- Spec mutation: two model functions with one short name in different namespaces (`SM.bump`, `A.bump`) were read from one block, and the second was never mutated or listed. Such a model is now refused. Affects v0.4.0 and v0.4.1. Control c169 (du).
- Spec mutation: an `example`, `opaque`, `class`, `axiom` or `universe` declaration after a model function was copied into every mutant, so the mutants did not build. These now end the function's block. Affects v0.4.0 and v0.4.1. Control c169 (tp).

### Known limitation

- Spec mutation: an unmutated `&&` or `||` site (one whose swap would regroup its expression, listed as unmutated) is counted, not located. A spec can make Lean's count of and/or occurrences in a function match the text's while a different and/or occurrence, for example one that unification fills in from a theorem's statement, is neither mutated nor listed. This needs a hostile spec. v0.4.3 ties each unmutated site to its own occurrence. Control c169 (p8) shows the case.

## Changes in v0.4.1

- **A linked task directory is refused, and state.json is replaced atomically.** Every `formal_task.py` command
  refuses a task directory, or `FV_ROOT/tasks`, that is a symbolic link (before, only a step refused a linked task
  directory, and `set` and `status` worked through it). A step opens the task directory without following links, opens
  its step lock relative to it, and checks, once the lock is held, that the path still names that directory.
  `state.json` is written beside itself and renamed over the old file, so a reader sees the old or the new state,
  never a partial file (v0.4.0 stated that a `run` reloading the state while `set` wrote it could stop with a JSON
  error); the directory is synced after the rename. Control c145 gains (d) `set` through a link, (e) a step lock that
  is a hard link or a FIFO, (f) a linked `FV_ROOT/tasks` and (g) the rename, traced (SKIP of (g) where strace is not
  installed, as on the hosted CI runner if it lacks it); its (c) now holds the step lock (checked: a step on the task
  itself is refused with exit 4 meanwhile) and runs a step that is legal in the task's state through the link. Stated
  limit: the path is compared with the opened directory once, when the lock is taken; later operations use the path,
  and `FV_ROOT/tasks` is checked before the open, so a swap by the same user after that is not caught.
- **A step's processes end when the formal_task.py the user started gets TERM, INT or HUP, or dies.** A step of
  `formal_task.py` now runs in a child process. The process the user started forks after taking the step lock; the
  child leads a new process group, becomes a subreaper (orphaned descendants stay its descendants), asks for SIGTERM
  when its parent dies, checks that its parent is still the one that forked it, and runs the step. When
  `formal_task.py` (the parent) gets TERM, INT or HUP, or dies, KILL included, the child ends every descendant, found
  by walking `/proc`: TERM, then KILL after 10 s (a `systemd --user` fv-run-* scope a descendant runs in would be
  stopped first; no step creates one: only `run_fuzz.sh --remote ssh:…` does, on the worker, and no step passes
  `--remote`), so a process that left the group (sudo's command in a new session, a sandbox with its own session) is
  ended too. The parent closes its copy of the step lock, stays in the caller's group, forwards TERM, INT and HUP, and
  exits with the child's code. Before, killing `formal_task.py` alone (`kill PID`) left its gate or campaign running
  without the step lock (a v0.4.0 stated limit); after such a signal the child holds the lock while it ends the step's
  processes. Not covered: a KILL or another fatal signal (QUIT, SEGV, the OOM killer) sent to the step's own child
  process, or an unhandled exception in it, ends nothing: its descendants go on without the lock, as in v0.4.0 (`pkill
  -9 -f formal_task.py` hits both processes). On a normal end, a descendant the step left behind is not hunted, as
  before. Control c147: formal_task.py killed alone with TERM and with KILL at the audit's network-namespace stage,
  with KILL at the start, and with KILL while a descendant has left the step's session and process group (test hook
  `FV_TEST_HOOK_STEP_ESCAPE`, controls only: recorded in the task's `test_hooks`, and CLOSE refuses such a task);
  within 30 s no descendant is left (sudo's, its command's and the escaped one included) and the lock is free (the
  control polls both every 0.5 s until they hold, for at most 30 s; it does not check which came first); then the task
  is still in AUDIT, and the next step leaves no `TASK/tmp`. Stated limits: this needs Linux with
  `/proc/<pid>/task/<tid>/children` and the subreaper and parent-death settings; without them a step refuses to run
  ("cannot track the step's descendants"), a refusal no control exercises. The walk gives up after 20 s: a descendant
  it cannot end (another user's that does not end on its own, since sudo relays TERM but not KILL; a process of the
  same user in uninterruptible sleep) is named on stderr and left, and the lock is then free. A KILL or crash of the
  step's own child process: see above. The pids signalled come from a fresh walk, so a pid reused between the walk and
  the signal could be hit (a short window). Orphaned descendants stay zombies of the step's process until it ends.
- **Controls.** c128 exits 1 when it prints WRONG (it exited 0; the suite counted the line). c130 (f)'s red now counts
  the generator's sites (seven, " + 1#8" among them) instead of words. c143 checks that the scratch directories its
  own traced commands made under `FV_ROOT/tmp` are gone, instead of requiring `FV_ROOT/tmp` empty (another command on
  the host could use it meanwhile), and first checks `writes_outside.py` on two synthetic traces: bwrap started by
  `execveat` (by path, and by a descriptor with an empty path) must read as a jail; the parser now reads `execveat` as
  it reads `execve`, by a path that ends in `/bwrap`, and also by a descriptor of bwrap with an empty path (before, a
  jail entered by `execveat` was missed, and its writes counted as outside: fail closed, but wrong); a bare `bwrap`
  relative to a directory descriptor is still not recognised, which also fails closed. c78 gains (n) and (o): with the
  venv lock itself missing, an empty pin is refused as having no value and a set pin as not measurable. The FunC pin
  control, the second `c86`, is now c148. c141's header names the base its red ran on.
- **What ran for this release.** The evidence run ran on the gate host, on a deployment without `.git` of c1dd7b3 (the
  release commit differs from it only in documentation and the evidence directory), on two cores, in 11 h 19 min
  (2026-12-07/08), with all language toolchains required (`FV_REQUIRE_LANGS`: Rust, Python, EVM, TRON-TVM, TON-TVM):
  139 top-level controls OK, none WRONG or skipped; then the state-machine rehearsal (20 OK) and the language
  rehearsal with all eleven targets CLOSED. The reds of c145, c147 and the changed controls are in
  `tests/harness_fv_controls/evidence/red-v041.txt`.
- **Upgrading from v0.4.0:**
  - A task directory or `FV_ROOT/tasks` that is a symbolic link is refused by every command: make it a real directory.
  - A step needs Linux with `/proc/<pid>/task/<tid>/children` (and the subreaper and parent-death settings); without
    them it refuses to run.
  - `state.json` is replaced by a rename, so a tool that kept it open sees the old file.
  - The FunC pin control is c148 (it was the second c86).
  - A step handles TERM, INT and HUP even when they were ignored at its start: `nohup formal_task.py run …` now ends
    on a hangup (the terminal or the ssh connection closing; exit 129, it fails safe), and a step started in the
    background of a non-interactive script ends on a Ctrl-C to the script.
  - The step runs outside the terminal's foreground process group: Ctrl-Z stops only the parent, while the step runs
    on.
  - Other signals sent to the caller's process group (TSTP, STOP, CONT, USR1, USR2) reach only the parent, not the
    step's processes; one whose default action ends the parent (USR1, USR2) ends the step as any death of the parent
    does.
  - The step lock's holder text names the parent's pid.
- **Next.** The Go, Java/Kotlin and JavaScript/TypeScript language packs move to v0.4.2, with the spec-method
  hardening and the dependency audit. The correction of the tycho driver's `Cargo.toml` comment, promised for v0.4.1
  in v0.4.0's notes, moves to v0.4.2, with its pin.

## Changes in v0.4.0

- **elan and Lean installed from pinned release tarballs.** A1 and CI pinned `elan-init.sh` by sha256, but that script
  downloads the elan binary from `releases/latest`, unpinned, and `elan toolchain install` downloaded Lean unchecked.
  Both now come from fixed release tarballs pinned by sha256 in `config/pins.env` (elan v4.4.0,
  `lean-4.36.0-linux.tar.zst`), fetched by the new `scripts/fetch_pinned.sh`, which writes nothing unless the digest
  equals the pin (control c144). The extracted Lean tree is checked against `LEAN_TC_RELEASE_TREE_SHA256`, the
  digest of the gate host's install, and the CI site config pins it as `FV_LEAN_TC_TREE_SHA256`, so the gate's
  toolchain stage compares there too. A CI step shows a wrong digest refused on every run. `zstd` joins the A1
  packages. Stated limit: con-leche stays pinned by its git commit (SHA-1); its lake manifest lists no packages.
- **A release key for tags.** The release tags v0.1.0 to v0.3.5 (v0.3.2 was not tagged) were signed with a
  commit-signing key of the release host (`SHA256:jWjVUY…`). v0.4.0 is the first tag signed with the release key,
  `SHA256:5G399uDfSK3W9eGKawFXsdrm9M/sFj8qcBmzO0dZ1bs`, which the operator holds; `docs/release-signers` lists it and
  the README shows how to verify a tag. The release key never signs a spec lock.
- **A new FIXTURE-ONLY test key.** The FIXTURE-ONLY test key is replaced; the old key SHA256:R6l4… is retired. All
  nine locks (the conservation fixture, risk-limit, token-faucet and the six TON-TVM wallets) are pinned
  to the new key, `SHA256:EmXiwEp2jW2f5AbYPRi2tar6vFIszgKTTtdnD2dQ+zs`, and signed with it. Each lock has its own
  `locks/<name>.history`.
- **TON-TVM contracts (`--lang ton-tvm`).** The six standard TON wallets ship as examples with signed specs:
  wallet v1r3, v2r2, v3r2, v4r2, W5 (v5r1) and highload v3 (`examples/*-ton-tvm`). The reference executor is TON's
  own emulator library from a pinned official release, run in process and offline, with a pinned mainnet config
  profile, a fixed time and seed; it runs whole transactions (compute, action and bounce phases). An independent
  TON-TVM, pinned by source digest, gives a second reading in the controls (c80, c82): it confirms or contradicts what
  the reference did, is never the reference, and no countable verdict or CLOSE uses it. The code is built from a
  pinned source (the release's Fift script, or a commit of a read-only source cache with each FunC file hashed as
  read; FunC 0.2.0 for v4r2) and must hash to the published code cell. `docs/LANGUAGES.md` and
  `docs/TON-TVM-REFERENCE.md` describe the setup, the pins and what runs; controls c76–c87, c110 and c111.
- **Signed coupling pins.** A TON-TVM spec carries `spec/coupling.pins`, locked and signed with it: the binding,
  classes and `fv.toml` of the fuzz directory, the code cell hash and its source, the compiler, the emulator, the
  install tree, the config profile and the venv lock. COUPLE refuses (BLOCKED) a campaign that differs in any of
  them, before the oracle is built, and CLOSE refuses a record without them (`scripts/coupling_pins.sh` prints the
  file from what the campaign checks). A pin with no value, or an item that cannot be measured, is refused as well.
  Controls c78 (f)–(m) for COUPLE, c146 for CLOSE (crafted campaign records under the signed wallet v3 r2 lock).
- **Spec methods: the statements are checked, not only proved.** Each signed spec declares
  `spec_methods ["sat", "mutation"]` in `comparator.json`, and the gate runs two stages on the trusted tree:
  - **(a) `spec_sat`, vacuity and satisfiability** (`prover/FvSpecCheck.lean`): for every statement whose type
    begins with hypotheses (its leading binders), a proved companion `<name>_sat` shows that the hypotheses hold
    together on an instance, using only permitted axioms. A statement that `decide` or `rfl` closes on its own is
    listed (`spec_sat_trivial`); that probe is bounded and an exception in it never ends the run (control c129 (g)).
  - **(b) `spec_mutation`, mutation disproofs** (`scripts/spec_mutate.py`, `prover/FvMutCheck.lean`): every model
    function with a mutation site is mutated, one site at a time, deterministically. A mutant replaces its function in
    the WHOLE model: every function that reaches it through calls is copied to call the mutant, and only free
    references are renamed (a parameter or local of the same name is left alone). Each mutant must be ruled out by a
    kernel-checked counterexample to one listed statement about that globally mutated model, or be declared equivalent
    with a reason (signed with the lock). The checker also verifies the generated text on the elaborated terms: each
    copy is its original with the substitution applied, no model function outside the copies reaches a mutated name,
    and the mutant does not reach what it replaces (BADCOPY otherwise). A function with mutation sites that is not
    declared, or a declared one without any, FAILs; the functions with no site are recorded (`zero_mutant_functions`).
    The locked `Mutants.lean` must be the generator's output byte for byte. The patterns that end in a literal
    (" + 1", " - 1", ":= 1", ":= 0") match only where the literal ends: " + 10", " - 1_000" or " + 1#8" is not
    mutated (control c130 (f)).
  - **(c) falsify before prove**: open stubs are evaluated on samples before any Tier 2 dispatch; a refuted stub goes
    back to DECOMPOSE with the kernel-checked counterexample (control c128).

  A lock without the declaration (before v0.4.0) gets SKIP for both stages, recorded with the reason, and CLOSE then
  refuses it without `--reduced-coverage`. Controls c129–c131, c133 (global substitution, binders, the copy check)
  and c134 (coverage), each red first.
- **The example and wallet specs were strengthened.** Applied to the nine shipped specs (conservation, risk-limit,
  token-faucet and the six wallets), the methods showed that the earlier statements did not rule out several bug
  classes: a valid external rejected, a refusal reported as success, an extension removing the wrong address, a
  mis-counted action-phase balance, a cleanup at the wrong time, among others. Statements were added until every
  mutant was ruled out (230 of 230, none declared equivalent), each proved in the reference solution. Eight of the
  nine specs gained statements; the conservation fixture gained only its mutants and their kills. No implementation
  was found wrong, and no model changed. All nine example locks are signed with the FIXTURE-ONLY key.
- **Toolchain trees by digest.** The gate records the digest of the Lean toolchain tree it ran
  (`scripts/tree_digest.sh`) and BLOCKS when the host pins another (`FV_LEAN_TC_TREE_SHA256`); the campaign records
  the Lean and Python venv trees it built with (`env.trees`), and CLOSE refuses a record whose tree differs from the
  host's pin (control c127). The pin itself comes from config: a caller's `FV_LEAN_TC_TREE_SHA256` that a clean
  evaluation of `config/` would not give (set, changed or emptied) is recorded in `verdict.json` `settings_overrides`
  and CLOSE refuses it, so a caller cannot relocate FV_ROOT to another toolchain and pin that tree's own digest; the
  campaign's tree pins (`FV_LEAN_TC_TREE_SHA256`, `FV_PY_TREE_SHA256`, `FV_TON_VENV_TREE_SHA256`) were already compared
  with config there (`env.overrides`). The gate compares them the same way as the disk floors and `FV_PERMITTED_AXIOMS`
  (controls c127 (e), c119 (m)).
- **Pre-sign rehearsal.** Before the owner signs, `tests/presign_rehearsal.sh` runs the full acceptance suite on the
  final specs in its own FV_ROOT copy, with the locks signed by a one-time key: made in a mode-700 directory there,
  shredded right after signing (an EXIT trap, also on failure or a signal), trusted only through the copy's own pins
  and `allowed_signers`. The gate and every campaign record the run's identifier (`rehearsal`), and CLOSE ends such a
  task in REHEARSED, never CLOSED: its bundle starts with the `rehearsal` key and "REHEARSAL — NOT COUNTABLE", nothing
  is legal from it, and a rehearsal record is refused by any CLOSE outside that rehearsal (and the reverse). The
  rehearsal key must be unknown to the real harness. `scripts/evidence_guard.py` refuses rehearsal material in
  evidence, a PR body or a release copy, including a rehearsal's locks copied elsewhere (an allowed signer
  rehearsal-ID@fv-harness, its signer pins, the signatures beside them). The real pins and locks are unchanged by a
  rehearsal (control c132). `scripts/pretag_check.sh` refuses a tag while a TO-CONFIRM-BEFORE-TAG marker is left or the
  guard refuses an evidence directory, and exits 2 when its marker search itself fails (outside a checkout).
- **Control keys.** A control that needs a signed lock of its own (c78 (k), c129) makes an ephemeral key in its
  own temporary directory, signs, and shreds it (an EXIT trap on failure); it is trusted only through that control's
  temporary pins file, and the run carries the recorded hook `FV_TEST_HOOK_EPHEMERAL_KEY`, so CLOSE refuses it. No
  key is left afterwards, and the real pins are unchanged.
- **The gate's temporary files stay in the run.** The audit runs with `TMPDIR` set to a fresh mode-700 `RUN/tmp`, and
  the environment it runs with is recorded (`stages/inner.env`). v0.3.4 and earlier: lake comparator left transient
  0600 temp files in the host /tmp (control c136).
- **The campaign's temporary files stay in the run.** `fuzz/run_fuzz.sh` makes a fresh mode-700 `RUN/tmp` and exports
  it as `TMPDIR` to every child (the builds, Lake, the fuzz processes, libFuzzer's merge), and records it in
  `fuzz.json` `.env.tmpdir`. v0.3.5 and earlier: COUPLE's children used the host /tmp; libFuzzer's merge control
  file, which lists the corpus paths, was written there (control c139).
- **The rehearsal's own variables.** `FV_REHEARSAL_*` are not configuration overrides in a run that carries
  `FV_TEST_HOOK_REHEARSAL_KEY` (recorded as a rehearsal, never countable); in any other run they still are, and CLOSE
  refuses them. `tests/presign_rehearsal.sh` stops when a linked toolchain entry is a symlink whose target is not
  linked too (the default list now has `tvm`, the target of `tron-tvm`), or one that points out of `FV_ROOT`. Before:
  every CLOSE in a full rehearsal was refused, and the TRON-TVM link dangled (control c140). The rehearsal's TRON-TVM
  copy gets its own classpath file naming the same entries under the rehearsal root (the installed one names the real
  tree, which the executor check refuses as outside its home).
- **The ssh control socket.** The ControlMaster socket of a remote worker is in a mode-700 directory of its own under
  the caller's `XDG_RUNTIME_DIR`, or `/tmp` without one (it holds only the socket), removed at exit and recorded in
  `fuzz.json` `.remote.control_dir`; a path still too long for a Unix socket is an ERROR that says so. v0.3.5 and
  earlier: the socket was `RUN/ssh-ctl`, and a long `--out` failed with "cannot open the ssh connection" (control c141).
- **The falsifier builds.** `prover/falsify.sh` compiles its Lean module from the output directory; before, the jail
  started in `/tmp/home` and Lean refused the input, so every open stub was reported "error" (control c128).
- **Test keys.** Control c88 shreds and removes its test GnuPG home (the throwaway private key) at exit, whatever the
  outcome, and checks that nothing is left; control c5d shreds its attacker key once used (v0.1.0 to v0.3.5 left it
  in the run directory).
- **Vendored files.** `fuzz/VENDORED.sha256` pins the v0.4.0 bodies of the harness files a project may vendor,
  under the tag `v0.4.0` (the new `fuzz/ton-tvm/fv_ton_tvm.py` among them, and `fuzz/python/fv_diff.py` and
  `fv_classify.py`, which changed), and the v0.3.5 bodies under `v0.3.5`, which that release left out (controls c24,
  c81).
- **The campaign seed is recorded.** A single-process campaign runs with the seed `run_fuzz.sh` draws (`-seed`), not
  libFuzzer's clock seed, and `fuzz.json` `.seed` and the batch line record it (workers and top-ups already had
  theirs); control c142. The seed is recorded and passed; a replay from it is not guaranteed bit-exact: libFuzzer's
  feedback can depend on addresses (one seed of the C++ fixture, replayed by hand, gave two different sets of new
  units with address randomization on, and one under `setarch -R`). The EVM risk-limit example is additionally not
  replayable: it has randomness of its own, and run twice with one seed it found its drift at different points.
- **Drift tasks in the language rehearsal have an execution budget.** `tests/lang_rehearsal.sh` gives each drift
  task's COUPLE 100,000 executions instead of 10 s. A 10 s campaign missed the EVM drift once in a pre-sign rehearsal
  (878 executions/s) and once in 20 seeded runs; the finds so far came at 4,646 to 9,204 executions. The clean tasks
  keep 10 s.
- **`formal_task.py` commands have their own scratch directory, and a task's steps are serialised.** A task name is
  letters, digits, `.`, `_` and `-`, starting with a letter or digit; every command refuses any other name. A step of
  an existing task (spec-lock, decompose, discharge, audit, couple, close, run) first takes the task's step lock
  (`TASK/step.lock`, a regular file with one link, locked exclusively for the step's lifetime) and then uses a fresh
  mode-700 `TASK/tmp`, removed after the step; a second step on the same task is refused (exit 4) and changes nothing,
  and a task directory that is a symbolic link is refused. init, tree, harness and a step on a task that does not
  exist use `FV_ROOT/tmp/<command>.XXXXXX`; status and set read and write `state.json` only and use no scratch. None
  of them touches `TASK/tmp` (control c145: `status`, `set` and a second audit during a running audit; a refused name;
  a step on a symbolic-link task directory). The scratch holds `formal_task.py`'s own temporary files (CLOSE's and
  tree's git index, the lock copies for the signature check) and is passed as `TMPDIR` to the trusted side and to the
  fuzzing child (`spec_lock.sh`'s temporary files follow). The caller's `TMPDIR` is ignored; `harness` without an
  `FV_ROOT` directory has no scratch, and a temporary file there fails rather than fall back to `/tmp`. Before,
  `spec_lock.sh` wrote its temporary files to the host's `/tmp` (SPEC_LOCK, DECOMPOSE, CLOSE), and CLOSE's and tree's
  temporary directories followed the caller's `TMPDIR`. Control c143 runs init, spec-lock, decompose, discharge,
  couple, close and tree under strace with a decoy `TMPDIR` (the audit runs untraced): nothing is written outside
  `FV_ROOT` and the control's directory, the decoy is never used, and no scratch directory is left. Its trace includes
  `openat2`, `execveat`, `mknod`, `mknodat` and the path of a Unix socket's `bind`, and it removes its two tasks at
  the end. Every git call of `formal_task.py` runs with `GIT_OPTIONAL_LOCKS=0`: in a harness that is a git checkout,
  `git status` (the harness record of CLOSE) refreshed the index and wrote `.git/index.lock` in the checkout, which
  c143 caught on the CI runner (a deployment has no `.git`).
- **What ran for this release.** The evidence run ran on the gate host, on a deployment without `.git` of c663b94 (the
  release commit differs from it only in documentation and the evidence directory), in 11 h 17 min (2026-12-06). It
  ran every control with all language toolchains required (`FV_REQUIRE_LANGS`: Rust, Python, EVM, TRON-TVM, TON-TVM),
  so a missing toolchain there fails and is not skipped: 138 top-level controls OK, none WRONG or skipped; then the
  state-machine rehearsal (20 OK) and the language rehearsal with all eleven targets CLOSED: C++, Rust, Python, EVM,
  TRON-TVM and the six TON-TVM wallets. The hosted CI run, on a git checkout, skips the controls that need the Rust,
  Python, EVM, TRON-TVM or TON-TVM toolchains (all TON-TVM controls among them: c76–c87, c110, c111) and c65 (a build
  sysroot); it runs the ssh controls (c46, c58, c141) and c88 (gpg). The evidence run ran all of them. Only CI covers
  the git-checkout path of control c143 (`GIT_OPTIONAL_LOCKS`), because the evidence deployment has no `.git`.
- **The emulator's settings are checked.** `fuzz/ton-tvm/fv_ton_tvm.py` stops with an executor ERROR when the
  emulator refuses the fixed time, the random seed or the logical time; before, a refusal left the emulator's own
  default in place.
- **Upgrading from v0.3.5:**
  - A signed spec should declare `spec_methods` and a `mutation` section, commit the generated
    `spec/challenge/Mutants.lean` (with its module among the lake library's roots), and prove a `_sat` companion and
    the kills in the Challenge; see `examples/` for the pattern. Kills are named `kill_<f>_mut<K>`.
  - `Mutants.lean` from a v0.4.0 development build before the global substitution must be regenerated, and its kills
    re-checked: a kill whose statement links the mutated function to one of its callers may no longer hold.
  - Task names are checked: a task whose name is outside the set above (for example one starting with `_`, or
    with a space) is refused by every command; finish it with the release that started it, or start it again
    under a new name.
  - A TON-TVM spec needs `spec/coupling.pins`. A project that vendors a harness file cites the tag v0.4.0 in its
    header ("Vendored from fv-harness v0.4.0"); `fuzz/VENDORED.sha256` holds the v0.4.0 line for each such file.
- **Stated limits.** Mutation covers the generator's patterns (comparisons, Boolean operators, ±1, min/max, stored
  constants and flags), one site at a time; a statement set that kills them all can still miss a change of another
  kind. The second TON-TVM reading runs in controls only; a countable campaign rests on the reference alone.
  - **The spec methods help an honest author; they do not protect against a hostile one.** They find gaps in a
    statement set written in good faith. A spec author can still make `spec_sat` and `spec_mutation` pass on a weak
    spec: the checks run where the spec's own build output and macros apply, names are pasted into Lean strings
    without escaping, `mutation.model_file` is not confined to the locked tree, and the checker does not verify the
    mutant's own body or which module defines it. A statement that reaches a mutated function through a definition
    outside the model (a helper in the Challenge, an instance) is checked against a model that mixes the mutant and
    the original. Hardening is planned for v0.4.1. None of this gives a prover or an implementation a way to PASS: both
    stages read only the solution-free trusted tree.
  - `spec_sat` looks only at a statement's leading hypotheses: one inside a conjunction or behind a definition needs
    no companion. Only top-level `def`/`abbrev` of the one model file are model functions; instances and a second
    model file are neither mutated nor listed. The copy check compares the mapped functions, not their auxiliary
    definitions (`where`, `let rec`). The closure records the gate's stage results, not the mutation score.
  - **Wallets v1 r3, v2 r2, v3 r2 and v4 r2: gas is not modelled.** On an external, the emulator debits a +64 send
    its value less the compute phase's gas fees; the model debits the full value. So the generators keep each send's
    fit the same at both ends of the range that gas can move it: 2,000,000 nanotons per +64 send (`GAS64`), more than
    three times the largest gas fee measured (594,334, wallet v4 r2). No send whose fit would depend on gas alone is
    generated, and that case is not compared. Control c110 (f) fails when a measured fee reaches half the band.
  - Wallet v1 r3 sends at most one message per external, so its class "fit boundary after at least one earlier +64
    send" stays empty.
  - **The TON-TVM install is host-bound.** The venv lock (`requirements.lock`, under `$FV_ROOT/ton`) is not shipped,
    and the FunC 0.2.0 build is pinned by its binary's sha256. The signed coupling pins of the six example specs bind
    the reference host's venv lock, and wallet v4 r2's also its FunC build, so on another host COUPLE refuses those
    examples until their owner re-signs them with that host's pins.
  - `formal_task.py set` loads and saves the whole `state.json` without the step lock, so a `set` during a step
    races with it in both directions: the value set can be lost when the step saves later, or the step's own save
    (its new state and history entry) can be overwritten by the `set`, so the task goes back to the earlier state and
    the step runs again. The save is not atomic: a `run` that reloads the state while `set` writes it can stop with a
    JSON error. Both fail safe (a repeated step or a stop). Use `set` only while no step runs.
  - The step lock is held by `formal_task.py` itself, not by the gate or campaign it starts. If `formal_task.py` alone
    is killed (`kill PID` during an audit or a campaign; Ctrl-C, `timeout` and a service stop end the whole process
    group), its child goes on with the lock free: the next step clears `TASK/tmp` under it, and two gates or campaigns
    of one task can overlap. The orphan's result is never recorded.
  - Some TON-TVM contract defects (a malformed out-list, an account left inactive, a libFuzzer timeout) end in an
    executor ERROR, not a FAIL with a reproducer. They fail closed.
  - The pre-sign rehearsal's toolchain copies are hard links of the real trees; they are not made read-only.
  - `fuzz/ton-tvm/tycho-driver/Cargo.toml` has a comment that cites a rule name not defined in this repository. The
    file is pinned (`FV_TON_TVM_TYCHO_SRC_SHA256`), so the comment is corrected together with that pin in v0.4.1.

## Changes in v0.3.5

- **A local `--jobs`/`--runs` campaign tops up.** `--runs R` counts post-replay executions. A local worker whose
  corpus replay was longer than counted now runs further batches until its share is done, as the remote runner
  already did. The replay runs long when the corpus grows between the count and a worker's listing: the workers
  share `new_corpus`, so a worker that lists it later replays the units the others added (any other replay overrun,
  such as libFuzzer's leak check running an input again, is handled the same way). Each top-up recounts
  the corpus and adds the replay overrun of the worker's last batch, uses seed `seed0 + W + 1000003 * B`, and adds
  one `batches.tsv` line; a worker runs at most 10 top-up batches. With `--time` as well, each top-up gets the
  campaign's remaining time as its `-max_total_time`, and none starts once that time is spent, as on the remote
  runner. A batch 0 that stopped on time therefore still ends ERROR, not countable, as in v0.3.4. The rule
  "post-replay total >= R" is unchanged. `fuzz.json` records `topup_batches` (the number of top-up batches) and
  `topup_cap_reached`. With one worker and top-ups, it also lists that worker's batches under `workers`. A local
  run whose top-up misses R names the cap or the spent `--time` in its detail. `stats` stays the raw libFuzzer stat
  lines of `campaign.log`, which then hold every batch's; the per-batch figures are in `merge.json` and `batches.tsv`.
  v0.3.4 and earlier: such a campaign could end ERROR (not countable) when a worker's corpus replay was longer than
  counted. Public CI on v0.3.4 had c38_jobs at 39999 of 40000 (control c138).
- **A stop ends the worker without a new batch, and the batch it finds is signalled until it ends.** `fv_worker.sh`
  checks `guard.stop` right before a batch, as it checks `guard.block`, and again once the batch is listed in
  `out/pids`. If `guard.stop` exists at that point, the worker sends SIGINT to the batch again every second until the
  batch ends, then ends `BLOCKED: stop requested`. The repeat is needed because a fuzzer started in the background
  ignores SIGINT until libFuzzer installs its handler. A `guard.stop` that appears while a batch runs also ends the
  worker BLOCKED after that batch. While batches run, only the controls create `guard.stop`: from outside the
  worker, or through the worker itself under the controls-only test hook `FV_TEST_HOOK_WORKER_STOP_AT_START` (c137
  (b), recorded in `test_hooks`). So no gate run behaved differently. The case this closes: the guard sees
  `guard.stop` only once per loop and removes `out/paused` as it ends, and a worker waiting on a pause could then
  start a batch that nobody signalled (control c137, also with a SIGINT sent while the fuzzer starts).
- **The guard controls are bounded.** c40, c66 and c67 wait at most 60 s for the worker after `guard.stop`, sending
  SIGINT again every second. After that they kill its process tree and report WRONG "worker did not end within 60 s
  of guard.stop", never waiting without a bound. An internal CI run on v0.3.4 (46805747279) was cancelled at the 2 h
  job limit inside c40; the cause of that stall is not established. CI now uploads the logs of c38 and c138
  (`batches.tsv`, `merge.json`, worker logs) and of c40, c66, c67 and c137 (each control's output; the worker's
  `batches.tsv`, `pauses.jsonl`, `guard.log`, `pids`, start check and batch logs), so a stall leaves evidence.

## Changes in v0.3.4

- **CLOSE closes what the gate audited and the campaign fuzzed.** Before any decision on coverage,
  `formal_task.py close` reads the lock and the project's files once and refuses a task:
  - whose project no longer matches its signed lock (the signature checked on the bytes read, the trusted files
    against them: a challenge edited after COUPLE is BLOCKED, as at DECOMPOSE);
  - whose lock digest differs among the task, the lock file now, the gate's verdict and the fuzz record (another
    signed lock put in place between AUDIT and COUPLE);
  - whose solution files differ, byte for byte, from the gate's `solution.manifest` (a solution edited after the
    audit, as in c117 (b)), or whose gate run has no such manifest.

  - whose implementation or binding differs from what the campaign built and fuzzed (`fuzz.json` now records their
    file hashes, taken before the build and checked again before the verdict), or whose fuzz record of them is
    incomplete (no implementation or binding files, or refused entries).

  The closure records the hashes it checked. The tree it records is then checked against them: the git tree object
  blob by blob, or, for a project outside git, the manifest `closed_tree` hashed. This covers the project and every
  source directory inside that tree (the shipped layout keeps the project, `impl/` and `fuzz/` in one repository),
  so a writer between the checks and the record is refused (controls c119, c121). A source directory outside the
  recorded tree is listed in `closed_tree.sources_outside_tree`; `source_digests` is its record. This closes
  v0.3.3's known limitation. A tree CLOSE cannot record is refused with its cause, never closed: a project in no
  git repository and with no `.source-commit`, or a repository git cannot read (for example "dubious ownership":
  CLOSE's git reads no global configuration, so `safe.directory` does not apply) (c121 (i), (j)). Before this, such a
  project closed with `closed_tree.source` "unknown" and nothing to check the tree against.
- **The source record has no name-based holes.** The implementation and binding directories are recorded by
  `scripts/source_digests.py`, shared by `run_fuzz.sh` and CLOSE. Every regular file is recorded whatever its name (a
  source under a `build/`, `target/` or `__pycache__/` subdirectory, a `.pyc`, a file named `build`). Only the
  content-named files of the campaign's persisted corpus are left out (see below). A symbolic link or any other non-regular entry in either
  directory is ERROR at COUPLE and refused at CLOSE, and a missing implementation directory is ERROR at COUPLE.
  Builds write to the run directory only, and Python runs with `-B`, so nothing is generated next to the sources
  (control c120).
- **Nothing that can run is left out of the recorded tree.** CLOSE refuses a checked file (project, implementation
  or binding) that the recorded tree does not hold, also when git ignores it: an ignored extension module loads
  before the tracked Python source, and an ignored `.pyc` can run too (c122). Corpus files not named by the SHA-1
  of their content (as libFuzzer and the harness name what they add) are recorded like sources: a seed or a header a
  binding could include is checked before the build, at the verdict and at CLOSE, and must be in the tree;
  content-named inputs are bound by their names. This holds for a corpus inside the implementation or binding
  directory (the default place); a `--corpus` elsewhere is not recorded. A symbolic `.source-commit` is refused. Python's reproducers are now
  named `mismatch-<sha1>` and `binding-error-<sha1>` (were FNV-1a), and a reproducer that joins the persisted corpus
  is named `<prefix>-<sha1>` there (the C++ and Rust oracles' `mismatch-<fnv1a>` included).
- **The caller's environment reaches neither the build nor the verdict.** `fuzz/run_fuzz.sh` always runs itself again
  with only FV_*, HOME, USER, LOGNAME and TERM, the system `PATH`
  (`/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin`) and `LC_ALL=C.UTF-8`: ASAN_OPTIONS, LD_PRELOAD, CC,
  CFLAGS, CPATH, CMAKE_*, RUSTFLAGS, JAVA_TOOL_OPTIONS, an exported shell function or a writable PATH entry no longer
  reach the build or the run (c123, c124, c36 (k)). The re-exec is unconditional, TMOUT and FUNCNEST (which `bash -p`
  still imports) are unset first, and the clean child checks its own environment with `/usr/bin/env` and
  `/usr/bin/python3` (anything outside the allowlist is ERROR; c124 (b)-(d)). An FV_* value holding a newline is ERROR
  before anything is compared (c124 (e)), and so is an FV_* name outside `[A-Z0-9_]` (`FV_lower`, `FV_A-B`), which the
  record cannot hold, also on formal_task's COUPLE path (c124 (h), (i)). POSIXLY_CORRECT is unset with TMOUT and
  FUNCNEST, and posix mode left. An ssh agent's socket reaches only the ssh commands of the worker path, under
  a private name across the re-exec, never a build or the implementation (c124 (f), (g)). The pinned toolchains (Lean,
  Rust, the Python venv, solc, the TRON-TVM build) are reached through config/; the compiler (clang) and cmake come
  from that system PATH, their versions recorded. `fuzz.json .env` records the PATH, every FV_* value, the resolved
  toolchain paths and the tool versions. Every build uses the one physical implementation directory the record names
  (C++ always gets `-DIMPL_DIR`).
- **The oracle copy is checked against the lock it was checked with.** The lock, its signature and its allowed
  signers are copied once into the run; the check reads the copies, the oracle copy is checked against the copied lock
  with `sha256sum --check` (BLOCKED before any build on a difference), and `fuzz.json` records the copy's sha256
  (c120 (f)).
- **The gate and the lock check run under a clean environment from `formal_task.py`.** `verify_proof.sh`,
  `spec_lock.sh` and every bash script the gate runs (`solution_lint.sh`, `gate_inner.sh`, `disk_guard.sh`) are
  `#!/bin/bash -p` (no BASH_ENV, ENV, SHELLOPTS or exported functions; TMOUT, FUNCNEST and POSIXLY_CORRECT unset, posix
  mode off; c135). On a direct run the gate still takes its tools (sha256sum, ssh-keygen, git, python3, jq, sudo) from
  the caller's PATH; formal_task runs it with the system PATH. AUDIT, the
  lock checks and CLOSE's signature re-check launch them under `env -i` with HOME, USER, LOGNAME, TERM and the FV_*
  settings, minus FV_SIGNER_PINS and FV_LOCK_STORE, and the system PATH. A gate run made directly with either of those,
  or with disk floors config/ would not give, records it (`verdict.json` `settings_overrides`), and CLOSE refuses it
  (c119 (k), (l)). CLOSE runs git as `/usr/bin/git`.
- **A project whose `.git` is a file** (a git worktree or submodule) closes: CLOSE leaves out `.git` and `.lake` at
  the project root, file or directory, exactly as `spec_lock.sh` does (c121 (a)).
- **The lock copies are re-checked before every step that reads a tree.** `gate_inner.sh` re-hashes them before every step that reads a tree, and
  `verify_proof.sh` once more before the verdict (stage `lock_copy`, BLOCKED on a difference, and on a missing or
  emptied record). Every reader uses the gate's copy itself, never the run's `lock.manifest` link, and the hash of
  the copies' record is kept in the gate's process (passed to `gate_inner.sh` in its environment), not only in the
  run directory. The copies are named one by one when hashed, so a lock whose name starts with a dot no longer
  stops the gate without a verdict.
- **Unlisted entries of any type** in a staged tree are BLOCKED: a symbolic link, a directory or a fifo, not only a
  file (c118 (g), (h)).
- `formal_task.py audit`: a gate exit 1 without a verdict is ERROR, never a FAIL to repair. A block's cause names a
  lock link, the `--git-base` diff gate or the lock copy.
- The `FV_TEST_HOOK_INNER` hook gains `link`, `dir`, `relock`, `relink`, the tree `lock` and the step `end`
  (controls c118 (g)-(k)).
- **Disk guard.** A full control run (`run_controls.sh`) starts only with `FV_DISK_START_GB` free on the filesystem of
  FV_ROOT, and is stopped, marked not countable in `OUT/NOT-COUNTABLE`, if free space falls below `FV_DISK_FLOOR_GB`
  while it runs. Both are config (`config/pins.env`: 30 and 10 GiB; a site sets its own in `config/hosts.env`, as the
  hosted CI runner does with 6 and 2); a caller value config/ would not give is recorded (`settings_overrides`) and
  CLOSE refuses it. The gate refuses to start below the floor and checks again before and after every step, the con-*
  checkers included (stage `disk`). A floor of 0 or one with a leading zero is refused (it would switch the check off or
  be read as octal; c126 (f)), and the watcher's interval is 1 to 600 s. The control suite clears a marker left in a
  reused OUT, checks the floor once more at its end and exits 3 (not countable) if a marker is present. A disk ERROR wins over any FAIL, so a run whose writes may fail is never a verdict
  (`scripts/disk_guard.sh`; control c126 (e) for the in-gate path; c126 takes its probe values from the configured
  floors). Not seen: a disk that fills and frees itself again between two checks. Before the install, the hosted CI job
  removes the preinstalled toolchain directories it never uses that are present on the image (dotnet, android, ghc,
  CodeQL; ghc was absent on 2026-12-01), logs `df` before and after the suite, and uploads the not-countable marker.
  Measured on 2026-12-01: the runner's image had 13 GiB free, the three present directories held about 19.7 GiB, and
  after the install 8.3 GiB was left without that removal, where the suite stopped at the 2 GiB floor. On the reference
  gate host a full run's peak was 8.5 GiB on disk (zfs, lz4), about 20 GB apparent. c88 stops
  the gpg-agent it starts.
- **Threat model.** v0.3.4 binds the record against changes, after COUPLE, to the project, the implementation, the
  binding and the corpus; against the caller's environment (only an allowlist reaches the run; the caller's FV_*
  settings are kept and every value is recorded; each is compared with a clean evaluation of config/, except FV_ROOT, FV_CPUSET, FV_JOBS, FV_NICE, FV_REQUIRE_LANGS, FV_NO_CLASSIFY (judged on
  its own), the guard settings and the test hooks, and CLOSE refuses a record with any override; the
  resolved toolchain paths are recorded, not compared); and against git object replacement and the caller's GIT_*
  variables and global and system git configuration. It does
  NOT defend against a process running as the same OS user that rewrites the harness itself, the toolchains (until
  v0.3.5 pins them) or the gate's run directory while the gate runs: the checks narrow that window but cannot close it.
  The complete fix is a separate gate user (planned).
- **Corpus (stated limit).** A content-named corpus file read as code (`#include "corpus/<sha1>"`, `runpy.run_path`)
  builds or runs code the closed commit does not hold, and still closes. v0.3.5 refuses any build-time or run-time read
  of a corpus file as code (the dependency-file audit), instead of relying on the name.
- **Stated limits (v0.3.5):** files read outside the recorded directories (an absolute include path, Rust
  `include!` of an outside file, a Python import from outside), the Cargo registry and Cargo/rustup configuration
  outside the recorded directories, and the toolchain trees (Lean, the Python venv) are not yet bound to the record:
  FV_ROOT and HOME, which are not compared, select the Lean toolchain, the venv and the Rust home, so a caller who sets
  FV_ROOT relocates them without an override (`fuzz.json` records their paths). The gate records neither FV_ROOT nor
  the paths of the checkers it selects (Lean, con-leche, con-ron): `verdict.json` holds their hashes (`provenance`),
  which nothing compares with a pin. A repository's own git configuration (`core.fsmonitor`, filter drivers) and the
  user's git attribute and ignore files still apply to CLOSE's git and to the gate's `--git-base` diff gate.
  The compiler, cmake and system libraries come from the system PATH and /usr; their versions are recorded, their
  ownership is not checked. Content-named
  corpus files are bound by SHA-1, up to collisions.
- **Test hooks, for controls only.** Each is recorded, and a run with one never counts. `FV_TEST_HOOK_SRC_EDIT`,
  `FV_TEST_HOOK_CLOSE_EDIT` and `FV_TEST_HOOK_CLOSE_EDIT_IMPL` must name a regular file inside their directory, and
  `FV_TEST_HOOK_ORACLE_EDIT` a regular file (whether it lies inside the project is not checked), else ERROR; the
  free-space hooks must be whole numbers, which `disk_guard.sh` checks (`FV_TEST_HOOK_FREE_KB_FILE` gives one value per
  check). `FV_TEST_HOOK_TOOL_DIR` and the gate's hooks are not checked.
  - `run_fuzz.sh`: `FV_TEST_HOOK_SRC_EDIT=REL` appends an empty line to the implementation file REL after the build,
    so the re-check before the verdict must see it (ERROR, `test_hooks` in `fuzz.json`; c120 (d), (e)).
    `FV_TEST_HOOK_ORACLE_EDIT=REL` appends a line to the project's locked file REL right after the lock check (c120 (f)).
    `FV_TEST_HOOK_TOOL_DIR=DIR` puts a directory of tool shims first on the clean PATH (c48, c65 (f), (g)).
  - `formal_task.py close`: `FV_TEST_HOOK_CLOSE_EDIT=REL` (a project file) and `FV_TEST_HOOK_CLOSE_EDIT_IMPL=REL` (an
    implementation file) append an empty line between the checks and the tree record. CLOSE then refuses, either at
    the tree check or, if no check covers the file, because the hook ran (ERROR, the hook in the task history;
    c119 (g), c121 (b)-(d), (h)). A CLOSE that stops earlier, at the reduced-coverage refusal (exit 11), records that
    refusal, not the hook.
- **Upgrading from v0.3.3:** CLOSE needs the audit's `solution.manifest` (written since v0.3.3) and the fuzz record's
  `source_digests` (written since v0.3.4): a task audited or coupled by an older harness is re-audited or re-coupled
  before CLOSE.
  - **Closure format change.** In `closure.json`, `source_digests.impl.files` is keyed by paths relative to
    `impl.dir` (v0.3.3: absolute paths), and `source_digests.binding_dir` is `{dir, files}`, the files keyed relative
    to `dir` (v0.3.3: a flat map keyed by absolute paths). `source_digests.excluded` lists the exact paths left out
    (the corpus);
    `closed_tree.sources_outside_tree` lists the source directories the recorded tree does not contain.
    `closed_tree.excluded` no longer names the fuzz directory's `build/` (builds write to the run directory).
  - A source directory holding a symbolic link is ERROR at COUPLE: replace the link with the file.
  - Before CLOSE, a file git ignores in the project or a source directory is refused (the recorded tree would not
    hold it). An untracked file that git does not ignore goes into the recorded content tree (`content_equals_commit`
    is then false), so commit it for the closure to name a commit that holds it. Build output belongs in the run
    directory; the corpus may hold content-named inputs.
  - COUPLE runs `fuzz/run_fuzz.sh` under `/usr/bin/env -i` with only `fuzz/env-allowlist` (FV_*, HOME, USER, LOGNAME,
    TERM); run it directly or as `/bin/bash -p`, never as `bash run_fuzz.sh`. An FV_* value the caller sets that
    config/ would not give (FV_PY, FV_RUST_HOME, FV_SOLC, ...) is recorded as an override, and CLOSE refuses the record:
    put site settings in config/hosts.env. An ssh agent still reaches the ssh worker path, and only that path
    (`env.ssh_agent` records whether one was present).
  - CLOSE and the `--git-base` diff gate ignore the caller's GIT_* variables and the global and system git
    configuration, ignore replace objects, and refuse a repository with replace refs or grafts. The diff gate fails
    closed: a base that names no commit, a base git would read as an option, a project git cannot read, and any
    failed git call are BLOCKED (c125 (d)-(g)); the repository's own git configuration still applies to it.
  - A project CLOSE closes must be in a git repository git can read, or under a `.source-commit` archive.
  - The disk floors (`FV_DISK_START_GB`, `FV_DISK_FLOOR_GB`) are config: a host with less room sets them in
    config/hosts.env, not in the caller's environment.
  - `fuzz/python/fv_diff.py` changed (reproducers named by SHA-1): `fuzz/VENDORED.sha256` has v0.3.4 lines for every
    vendorable file; a vendored v0.3.3 copy still matches its own line.
  - `run_fuzz.sh` no longer sees the caller's environment: settings that used to come from it (a compiler on PATH,
    ASAN_OPTIONS, CFLAGS) must come from config/ (FV_* variables) or the project's own files. `fuzz.json` gains `env`.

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
- **Known limitation (fixed in v0.3.4): CLOSE does not yet tie the closure to the audited solution.**
  `formal_task.py close` hashes the project as it is at CLOSE time (`closed_tree`), and nothing compares that with
  the solution the gate audited (`solution.manifest` in the gate's run). A solution edited after the audit (as in
  c117 (b), where the gate builds the clean copy it linted) is then named in the closure though it was never
  audited.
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

- **Contracts on the TRON virtual machine (TRON-TVM): `--lang tron-tvm`.** The contract under test runs on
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
