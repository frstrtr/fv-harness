# Evidence: the control runs on the release code

This directory is the evidence of v0.4.8, whose tag is on 1a0ba3b; "this release" below is v0.4.8. What ran on later commits,
for v0.4.9, which is in work, stands under "The commits" and in `last-runs.txt`, and says so.

The v0.4.8 evidence is one full control suite run on a380556, made in three parts at the same time, and the rehearsals
of the same commit, which ran beside them. One suite came before it, on fb36114, with 3 WRONG ("The first suite of
v0.4.8", below); none of its lines counts here. Each file is kept as it was printed, except for the substitutions named
below. Every run was on one gate host (Ubuntu), each part on a clean deployment of its own (`git archive` and its
`DEPLOYED_MANIFEST.sha256`, no `.git`) with the host's `config/hosts.env` copied in after the manifest, so each part's
harness record reads `"dirty": false` with `"extra": ["config/hosts.env"]` before and after. Each part had 2 cores of
its own, named below. No rehearsal hook was set, and no lock was signed by a rehearsal key: every run used the nine
locks as signed for v0.4.3, which this release does not change; a control that changes a binding locks a copy of the
spec with a key of its own.

| file | what | commit | run |
|---|---|---|---|
| `summary.txt` | the full suite, merged from three parts: | | |
| | (1) `tests/harness_fv_controls/run_controls.sh` without its calls of the fuzz, language and TON-TVM controls: 105 controls | a380556 | 2026-12-30 15:29:48 to 22:09:55, cores 0-1 |
| | (2) `run_fuzz_controls.sh`, then `run_lang_controls.sh`: 58 and 28 controls | a380556 | 2026-12-30 15:29:48 to 22:19:20, cores 4-5 |
| | (3) `run_ton_controls.sh`: the 15 TON-TVM controls | a380556 | 2026-12-30 15:29:48 to 22:13:16, cores 2-3 |
| `classes-check.txt` | `tests/harness_fv_controls/classes_check.sh` over every `fuzz.json` of the same three parts, (1) first | a380556's script | 2026-12-30, read only |
| `rehearsal.log` | `tests/state_machine_rehearsal.sh` | a380556 | 2026-12-30 15:29:48 to 15:32:23, cores 6-7 |
| `lang_rehearsal.log` | `tests/lang_rehearsal.sh` for cpp, go, rust, python, evm, tron-tvm, jvm, js and the v3 r2 and v4 r2 TON-TVM wallets | a380556 | 15:32:23 to 17:01:02, cores 6-7 |
| `last-runs.txt` | the record of `scripts/freeze_table.py`: for each control script, the commit of its last whole run and the files of the harness that its last two whole runs opened | named in the file | 25 scripts: the same runs; 34 again on 1ca95b0, 2027-01-02, 00:55:38 to 03:21:11, cores 0-1 and 12-13 |
| `red-v048.txt` | the red steps of the controls that are new or changed in v0.4.8 | named in the file | 2026-12-29 and 30 |

**Result: 206 controls, 205 OK and 1 WRONG on a380556; the one that was WRONG, c185_oracle_mutants, is OK on d195601**
("The commits", below). 105 lines from (1), 86 from (2) and 15 from (3), each id once. The ids are v0.4.7's 201 and five
new ones: c187_passed_over, c188_exact_values, c189_exact_values_vm, c190_stopped_look and c191_unseen_look; none of
v0.4.7's is gone. c114 found nothing new in the harness root or the caller's directory. The controls ran with
`FV_REQUIRE_LANGS="rust python evm tron-tvm ton-tvm go jvm js"`, `XDG_RUNTIME_DIR` and `DBUS_SESSION_BUS_ADDRESS` set,
so no language control could SKIP. The state-machine rehearsal passed every step (20 OK). In `lang_rehearsal.log` every
language reached CLOSED, with the closure naming its language and implementation, and every language but the TON-TVM
wallets (which have no drift task) took its drift implementation to CPP_BUGFIX (18 OK).

**The parts.** The three parts of this evidence are not the parts `gate`, `campaigns` and `spec` of `run_controls.sh --part`, which
came later. The suite's script ran in (1) with four changes, made by the runner outside the deployment: the blocks
that call the fuzz, the language and the TON-TVM controls left out (each with its comment and its `collect` line), and
`ROOT` set to the deployment. No other control reads those blocks' output. (2) and (3) are those calls on their own;
their lines are in `summary.txt` in the form that `run_controls.sh`'s `collect` gives them (the id, the verdict and the
detail, in columns), at the places where those blocks stand in the script. The Go, Java/Kotlin and JavaScript controls
are in (1), but for c189 and c191, which are in (2). Each part and both rehearsals ran under `scripts/freeze_table.py
watch`, which listens to which files are opened and gives the controls that copy the harness their copy (`lib_copy.sh`);
`last-runs.txt` is made from its notes, and none of them reports a gap. Before the parts started, a short job on the
same commit checked each of the nine locks with `scripts/spec_lock.sh check`: each a good signature by the pinned
fixture-only key, and every trusted file matching its signed lock.

**The verdict lines.** In (1), 80 of the 105 lines come from the `.out` files of the blocks and the controls that
`run_controls.sh` starts as runners of their own (37 files); the other 25 are the controls that `run_controls.sh` runs
itself and reports directly, the same as in v0.4.7. In (2) and (3) the lines are the scripts' own output. `summary.txt`
keeps c185's WRONG line of a380556. Its line on d195601:

    c185_oracle_mutants OK (a) six changes of the model SEEN, two not in the oracle, [...] (n) a killed campaign is an ERROR; [...]

`classes-check.txt` (269 OK, 476 NO): 745 records. Each of v0.4.7's 652 is here again, with the same answer and the same
verdict. The 93 new records are those of c188 (19), c189 (12), c190 (16), c191 (41), of c185's new case (3) and of
c107's two (2). The new NO lines: campaigns that end with an ERROR on purpose; 46 that leave the classification out; and
two of c189 (Java), in which the separate build that only makes the labels does not find the class of the state, because
it is one of the implementation's. The campaign passes and its record says that the labels are not complete. v0.4.7 does
the same with that binding. What v0.4.3's description below says of the other NO lines holds here.

**The commits.** The suite and the rehearsals ran on a380556. The next commit, d195601, changes one line of
`tests/harness_fv_controls/c185_oracle_mutants.sh` and no other file: no file of the product differs between the two.
The control looks for a line of `run_fuzz.sh` by its source text, and a380556 had changed a variable in that line and
not the control. The case that failed is only this search, (n); `scripts/oracle_mutants.py` goes by the end of the
message, which had not changed. On d195601 the scripts that `scripts/freeze_table.py table` named ran again whole, each
in a clean deployment, on cores 12-13: c185, c166, c182, c153, c147, the state machine rehearsal and c129 on one
deployment, 22:22:06 to 00:58:55, and c132 with the run of c1 that it reads on another, 01:01:36 to 01:03:53: each
control OK, 11 in all, and the 20 steps of the rehearsal. The first start of c132 had no such run to read and ended
after 2 s without a line. Up to 1a0ba3b, the commit of the tag v0.4.8, the later commits differ from d195601 in this directory and in the texts
`CHANGELOG.md`, `README.md` and `docs/LANGUAGES.md`. The evidence directory is read by `pretag_check.sh` (c153) and
`scripts/freeze_table.py`: c153, c161 and c166 were run on 97f8f2b, the first commit with this evidence, and on the two
commits with later texts, and the freeze table asked for no script to run again on them.

**After the release, for v0.4.9,** came `run_controls.sh --part` (below), with control c192 in c161's file, the workflow of the hosted CI
(`.github/workflows/controls.yml`), and the texts `docs/USAGE.md`, `README.md` and `CHANGELOG.md`. No file of the product differs, but the suite's own script does, and 14
control scripts had read it or one of the others. They ran again whole on 1ca95b0, on 2027-01-02, in two lanes at the same time,
each on a clean deployment: c129 and the state machine rehearsal on cores 12-13, 00:55:39 to 03:17:14, and the other twelve, with
the 25 controls that `run_controls.sh` runs itself among them, as `run_controls.sh --part gate` on cores 0-1, 00:55:39 to
02:57:31. That part holds 58 controls, more than were asked for. c145, c147, c149 and c155 (5 controls) ended there with ERROR and
tested nothing: the lanes had been started with INT and QUIT ignored, which these scripts look at and refuse. Started with the
default signals they ran again on a third deployment, 03:17:49 to 03:21:11. In the end every one of the 58 is OK, and so are
c129's five and the 20 steps of the rehearsal. The suite has 207 controls since; `summary.txt` has the 206 of a380556, and c192's
line is not in it:

    c192_suite_parts OK (a) 207 controls, each in one of gate, campaigns, spec; (b) a planted control in no part, [...] the join fails; [...]

`last-runs.txt` has these runs for 34 scripts; its other 25 are the suite's. Up to the commit
that opens v0.4.9 in `CHANGELOG.md`, the later commits differ from 1ca95b0 in this directory, `CHANGELOG.md` and `docs/USAGE.md` only.

**The hosted CI of 1a0ba3b, two attempts.** The first attempt of the public run 53153109543 (2027-01-01, 14:39 to 20:29 UTC) did not finish: the job's
own limit of 350 minutes cut it in the control suite. 186 of the 206 controls had reported, 99 OK and 87 SKIP (no toolchain
for that language there), none WRONG or ERROR; c169 was cut while it ran, and 19 were not reached. v0.4.8's new
controls make the suite longer, and this runner was one of the slower ones. The hosted CI therefore runs the suite in three parts (`docs/USAGE.md` A2,
control c192). The second attempt, on a faster runner, 2027-01-01
20:32:19 to 2027-01-02 01:20:46 UTC, ended green: 206 controls, 119 OK, 87 SKIP, none WRONG or ERROR. Neither is evidence
for the release.

**clang 18,** which Ubuntu 24.04 has, was tried apart from the suite; everything else here was built with the gate
host's clang 21. On 2027-01-01, 13:33 to 14:34 UTC, a hosted ubuntu-24.04 runner (internal CI run 53145683292, Ubuntu
clang version 18.1.3) ran f0c2872 and the job's own workflow file, with these results: the C++ example's campaign,
2,000,002 inputs: PASS, nothing rests on `same` alone; c191 for C++: OK; c190 without its Rust cases (j), (k) and (l):
OK; c188 for C++, with the cases of Python's own functions: OK.

What the fuzzer sees there of the same inputs, with the driver's look and without it, was equal each time, first for the
inputs that the search with the look kept, then for those of the search without it: (a) 56, 38/280 and 56, 35/276; (g)
56, 35/276 and 56, 36/277; (l) 78, 35/348 and 78, 38/349. The reds were seen. c191 for Go, Rust, JavaScript, Python and
Java, and c188's campaigns in Python and its Rust and EVM cases, did not run there: their toolchains were not installed.
No other control of this release ran with clang 18 before 1a0ba3b.

**What was not run.** The new cases of the suite plant a loose comparison in C++, Python, Rust, Java and JavaScript.
Apart from the suite the same was done in Kotlin and Go (`red-v048.txt`). C shares the driver of C++, EVM that of Rust,
TRON-TVM and TON-TVM that of Python; there only right and wrong implementations under a strict `same` ran. An older
vendored driver was tried in C++ and Rust in the suite, and apart from it in Go and EVM, not in C. A process that dies
in the look was tried in C++ and Rust with local workers, not with remote ones. That the limits count from the start of
each input has no case in Python, Rust and the JVM.

**How the runs were made.** Each part was started on the gate host by a runner script outside this repository that
deploys the commit and starts the part from `env -i` with an allow-list. All parts started with only SIGQUIT ignored in
the runner's own shell (`SigIgn 0000000000000004`), as bash does, which passes the default on to the commands it starts.

**What is changed in the files.** In `summary.txt` the gate host's FV_ROOT is written as `FV_ROOT`, the number of
sockets that c171 counts on the host under `/run` and `/var` as `<n>`, the id of the host's docker group (c171, c172) as
`<gid>`, and the user id in the runtime directory of c141 as `<uid>`. In `classes-check.txt` and `red-v048.txt` too
FV_ROOT is written so. `red-v048.txt` is a table made from the logs of the red steps, with notes. Nothing is changed in
the two rehearsal logs and in `last-runs.txt`.

## Controls added and changed in v0.4.8

New:
- c187: the gate says which places of a model its mutants never change.
- c188 (C++, Python, Rust) and c189 (Java, JavaScript): where the binding's `same` says "equal", the driver looks
  itself. A type of the implementation with a loose `==` over a drift of one unit is an ERROR; in a copy whose driver
  does not look, as up to v0.4.7, it is a PASS. On v0.4.7 itself the same was tried apart from the suite: C++, Python
  and Rust on 2026-12-29, 100,000 inputs each: PASS in each; Java and JavaScript on 2026-12-30, 20,000 inputs each: PASS
  in both. The honest states and texts in these two controls must pass, some with a note. c188 (e) (C++) and (f) (Rust):
  an older vendored driver, which does not look, is named.
- c190 (C++, Rust): a process that a sanitizer, `abort()` or the time limit ends while the driver asks the binding for
  the text of a state is an ERROR that says which state was printed. Memory or time that is used up in that replay is an
  ERROR too, since the same inputs passed without the texts. A death anywhere else is the finding that it was.
- c191 (C++, Go, Rust, JavaScript, Python, Java): the driver's own look at the values does not guide the fuzzer. See
  "The search".

Changed: c181 (g), (p), (aq) and (as) to (av), a run that was not OK stays in the record; c174, the new lines of
`closure.md`; c185, the number of places that the generator passes over, (c) and (t), since the driver now looks behind
a `same` that leaves a field out, and (n), the words that `run_fuzz.sh` has now; c180 (u), whose binding did that; c129,
which compares its two copies of the harness by size and time and opens only what differs; c177, whose line names the
Rust cases only where they ran; c107b, whose probes now ask for the binding and for the driver's look too, with (t) an
implementation in a file of that name and (u) one with the file's whole path; c172, which knows a `grep` that only reads the
fuzz binary, with a red (e13). `red-v048.txt` gives the reds, and names the cases that have none.

## The first suite of v0.4.8

A first full suite ran on fb36114 of this history, 2026-12-29 22:59:16 to 2026-12-30 05:55:54: **202 OK, 3 WRONG**, no
SKIP, 205 ids. It does not count. Its files are not kept here. The three:

- **c107 (JavaScript), a fault of the release.** The driver's new look at the values was compiled with the fuzzer's
  counters. The fuzzer searched in the look and no longer in the implementation: a planted fault that v0.4.7 finds was
  not found in 9,476,621 inputs. The look stands in a file of its own now, which the fuzzer leaves out. The same fault
  of design was in C++ and Rust, where no control saw it: with a planted 32-bit value and a state whose bytes differ,
  v0.4.7 found it with 10 of 10 seeds in 300 s and fb36114 with 3 of 10 (C++). There the texts are compared in a replay
  since then, and not in the search. c191 is the control for it.
- **c172, a fault of the control:** it reads `run_fuzz.sh` and did not know a `grep` that only reads.
- **c182, a fault of the control c188,** which had a pipe into `grep -q`.

The harness record of the part with the fuzz controls was not clean at its end: c188 had left an empty crash file of its
own in the deployment. c188 now gives its toys a directory for these files.

## The search

c191 compares each driver with a copy of it that does not look. JavaScript, Java and the shipped Python state: the same
seed gives the same corpus, file by file, and the same cov and ft. The measure was changed three times on 2026-12-30,
each time after a result: twice for C++, Go and Rust, once for a Python state made of objects.

1. *Wanted before:* that same search, input for input. *Came out:* C++ with other inputs than without the look, at equal cov and ft.
   *Why it could not decide:* one binary does not repeat its own search. Four runs of the driver with the look from seed
   1 kept 133, 132, 131 and 132 inputs, without the look 133, 134, 134 and 129, and all eight sets were different. Since
   then the same inputs go through both binaries, and what the fuzzer sees of them must be equal; and the binary is read
   for calls to the fuzzer.
2. *Wanted before:* equal cov and ft of those inputs. *Came out:* Rust, one less in ft. *Why it could not decide:* 12 replays of one binary
   gave 279 six times and 280 six times, and under `setarch -R` 280 in 12 of 12. That is the fuzzer's feature for the
   depth of the stack, which depends on where the stack starts. It is not compared any more. What is compared: the
   places that are hit, the places that the inputs after the first add, with how often they are hit, and the names of
   the inputs that a merge keeps. Each figure is taken three times, and where the three differ the control says so and
   does not blame the driver.
3. *Wanted before, for a Python state made of objects:* the same search. *Came out:* the same cov and ft with another corpus, in two seeds of
   two. *Why it could not decide:* v0.4.7's own driver does not repeat that search. Seed 1 gave one corpus in 10 of 14
   runs and another in 4; the runs differed in an unused environment variable, a path, or a flag given with its default
   value. What decides between the two is not known. Since then the replay of point 1 always decides there, whether the
   two searches are equal or not, and it must also see the red.

On 2026-12-30 c191 also found a fault of the driver, in a case that was new that morning: a C++ state that is a
`std::vector`. The fuzzer saw one place more than without the look, 79 against 78. That state has a destructor, so a
look that may throw gives the step loop one more counted place. The look is `noexcept` since then, and the driver
without that word is a red of the control. The control now also reads the look's machine code for the fuzzer's own
counters; before, it read it for calls only.

**c191's figures,** from the run in the long path on the commit's tree (2026-12-30, 13:59 to 14:43; those of the suite
are in `summary.txt` and differ where a search does not repeat itself). "Without" is the driver that does not look; the
inputs are those that the search with the look kept. "new" is the places that the inputs after the first add, and with
how often they are hit.

| case | cov, with and without | new, with and without | a red of the case |
|---|---|---|---|
| (a) C++, bytes that differ | 56, 56 | 35/276, 35/276 | texts in the search: 105, 41/550; a visible look: 59, 37/296 |
| (g) C++, equal bytes | 56, 56 | 38/280, 38/280 | a visible look: 61, 39/310 |
| (l) C++, a `std::vector` | 78, 78 | 35/351, 35/351 | a visible look: 80, 35/363; one that may throw: 79, 35/357 |
| (f) Go | 56, 56 | 35/277, 35/277 | a visible look: 61, 36/307 |
| (b) Rust, bytes that differ | 83, 85 | 46/252, 45/251 | texts in the search: 170, 64/482; a branch in the loop: 84, 47/259 |
| (h) Rust, equal bytes | 83, 85 | 45/240, 45/240 | a branch in the loop: 84, 45/246 |
| (m) Rust, a `Vec` | 96, 92 | 46/295, 45/270 | a branch in the loop: 97, 47/302 |
| (j) Python, objects | 16, 16 | 7/101, 7/101 | the list asked for in the search: 16, 7/94 |

The names of the inputs that a merge keeps were the same with and without the look in all of them. (c) and (i)
JavaScript, (d) the shipped Python state, (e) and (k) Java compare the search itself: the same corpus, cov and ft; the
reds of (c), (i) and (k) give another; (d) and (e) have none.

**Rust.** No function can be hidden from the fuzzer there. The look of the search is one line without a branch, and a
test before and after the step loop. The places (counters) of the function with the step loop, hit by the same inputs,
the same account for a state with equal bytes and for one whose bytes differ:

| place | with the look | without it |
|---|---|---|
| in the step loop | the same on both sides | the same |
| the test before the loop | 1, not hit | - |
| the test after the loop | 2, 1 hit | - |
| `lib.rs:0`, outside the loop | - | 4, 2 hit |
| `lib.rs:295`, outside the loop | - | 2, 1 hit |
| the whole function | 43, 25 hit | 46, 27 hit |

The two sides differ in places that every input hits once, which tell the fuzzer nothing. `lib.rs:0` is code to which
the compiler gives no line; that it lies outside the loop comes from the chain of inlined functions.

**Rust, a state that is a `Vec`** (case (m), since 2026-12-30). Here the fuzzer sees more than without the look:

| | cov | new places / with how often | names that a merge keeps |
|---|---|---|---|
| without the look | 92 | 45/270 | - |
| the driver of this release | 96 | 46/295 | the same |
| tried and dropped: one step loop for search and replay, with a call through a pointer | 92 | 46/283 | the same |

One of the 46 is the test after the loop, for the input that is kept. The cause of the rest was read in the machine
code: the driver has two step loops, one for the search and one for the replay, so the functions of the binding have two
callers, and the compiler no longer puts them into the first loop. For the small structs of the other cases it does. No
input is kept for it. The rule for the attempt with one loop was fixed before its figures: equal in all states, or no
change of the driver. The pairs with a `Vec` in the table below decided.

**A planted fault, against v0.4.7.** Pairs of one seed, v0.4.7 and this release side by side on neighbouring cores. The
rule was fixed before the figures: found at least as often, one seed fewer allowed, and the median of the inputs, over
the seeds that both found, at most 1.5 times as large. The number of inputs is the run time times the speed that the
fuzzer's last message gives, because the driver ends the process at the find. "By chance": how often two equal versions
would give a ratio this large or larger (10,000 shuffles of the two sets).

| | state | budget | found, v0.4.7 | found, a380556 | median, v0.4.7 | median, a380556 | ratio | by chance |
|---|---|---|---|---|---|---|---|---|
| C++, a 32-bit value | equal bytes | 12,000,000 | 40 of 40 | 40 of 40 | 1,006,435 | 1,208,566 | 1.20 | 32 % |
| | bytes that differ | 12,000,000 | 40 of 40 | 40 of 40 | 1,274,950 | 1,573,905 | 1.23 | 26 % |
| Rust, a byte and half a byte | equal bytes | 8,000,000 | 80 of 80 | 80 of 80 | 107,790 | 131,071 | 1.22 | 3 % |
| | bytes that differ | 8,000,000 | 40 of 40 | 40 of 40 | 133,106 | 138,649 | 1.04 | 46 % |
| | a `Vec` | 8,000,000 | 40 of 40 | 40 of 40 | 155,342 | 119,959 | 0.77 | 87 % |

When, on 2026-12-30, and on which state of the drivers: C++ 07:33 to 08:08, Rust with bytes 09:08 to 09:46, the `Vec`
11:25 to 11:45. All ran before the commit, on uncommitted trees; what changed in the two drivers afterwards, and that
their step loops did not, stands below.

Both C++ ratios are above 1, though the replay shows nothing that the fuzzer sees. Chance explains them well; a small
slowdown is not excluded. C++ ran before `keep`, the function that writes an input, was hidden from the fuzzer. The step
loop and the comparison have the same machine code since then, instruction by instruction, apart from addresses (read in
both binaries; against v0.4.7's the same script says that they differ).

Rust with equal bytes needed the second round that the rule has for a ratio between 1.5 and 2: seeds 1 to 40 gave 99,924
against 167,356 inputs, 1.67 times, seeds 41 to 80 111,094 against 128,205, 1.15 times; all 80 decided, at 1.22. A real
cost of about a fifth more inputs is not excluded. The column "by chance" knows only the chance between seeds, not that
between two builds: v0.4.7 itself needs 1.33 times as many inputs for the state whose bytes differ as for the other, two
programs that differ in one field. The same driver without the look, with the same 80 seeds: 80 of 80, median 125,741,
1.17 times v0.4.7's. The look adds 4 % to that; the rest it does not explain. This was a diagnosis beside the rule, and
changed nothing.

After these runs the declaration of `memcmp` in `fv_diff.rs` changed (rustc warned about it), and `check_equal` in C++
became `noexcept`. The step loop has the same machine code before and after both, apart from addresses and the names of
constants: Rust 586 instructions (663 with a `Vec`), C++ 628. The pairs with a `Vec` ran after the change.

**Warnings of the compilers** on the harness's files, v0.4.7 and this release: C++ and Go with -Wall -Wextra in four
standards, both builds, 16 and 16; Java with -Xlint:all 0 and 0; Rust in three editions the same; Python none.

**After the second look by an independent reader** the control reads more: calls that the step loop of (m) has more or
fewer, each kind by its number; `keep`, which writes an input, and `same_block`, which compares a `std::vector`, as
functions that must have no counter. Each was shown with a red: three added comparisons, a visible `keep` (35 places), a
visible `same_block` (7 counters).

**Memory in the JVM's look:** a list of 5,000,000 elements and a heap of 64 MB, so that the driver's copy is what fails.
Before the repair the search ended as ERROR (88), now with the OutOfMemoryError, a finding as on v0.4.7; the replay ends
as ERROR in both. Three runs each.

Earlier attempts, which do not count:
- C++, budget 4,000,000: v0.4.7 found the value with 7 of 10 seeds in each case, this release with 10 (equal bytes) and
  9 (differing). Too small a budget for v0.4.7, so all 40 seeds ran again with 12,000,000.
- Rust, a value of four bytes, budget 4,000,000: nobody found it, 0 of 6 against 0 of 6 with equal bytes, 0 of 4 against
  0 of 4 with differing bytes. Stopped; a value of a byte and half a byte since then.
- Rust, an earlier form of the look, which had branches in the step loop: 10 of 10 against 10 of 10, median 1.81 times
  as large with equal bytes and 1.13 times with differing bytes. By the rule that was a failure, and the form was
  changed.

JavaScript: with c107's fault and 30 seeds, the logs of v0.4.7 and of this release agree in all 6,521 messages about an
input, and so do the corpus and the input that found the fault. It runs 13 % fewer inputs a second, which is 15 % more
time. v0.4.7 ran on 2026-12-30 from 00:31 to 01:13, this release's form from 03:07 to 03:47, before the commit.

**What the look costs.** v0.4.7 | this release, the same seed and number of inputs, side by side, the cores swapped from
seed to seed. Seconds:

| | inputs | v0.4.7 and this release | longer | same corpus |
|---|---|---|---|---|
| Python, numbers | 500,000 | 59.7 and 70.6, 40.8 and 48.8, 52.2 and 62.5, 71.2 and 85.0 | 18 to 20 % | 4 of 4 |
| Python, objects | 100,000 | 18.4 and 66.1, 16.6 and 59.1 | 3.6 times | 0 of 2, see point 3 |
| the same, 2026-12-31 | 300,000 | 57.9 and 177.1, 49.0 and 152.9 | 3.1 times | 0 of 2 |
| JavaScript, numbers, 2026-12-31 | 500,000 | 31.7 and 38.7, 33.4 and 38.7 | 16 to 22 % | 2 of 2 |
| JavaScript, objects | 100,000 | 7.8 and 30.4, 8.0 and 30.1 | 3.8 to 3.9 times | 2 of 2 |
| Java, objects | 1,000,000 | 18.2 and 19.2, 22.3 and 21.3 | none seen | 2 of 2 |
| TRON-TVM | 4,000 | 28.8 and 30.6, 30.3 and 30.7, 30.0 and 30.9, 21.0 and 21.7 | 1 to 6 % | 4 of 4 |
| TON-TVM | 1,500 | 36.4 and 36.3, 34.8 and 35.5, 56.2 and 57.0, 63.6 and 65.2 | 0 to 3 % | 4 of 4 |

The two rows of 2026-12-31 (01:43 to 01:52) ran one after the other on the same two cores, v0.4.7 first with one seed and
this release first with the other. The state of objects is an example whose step costs almost nothing. These runs are of
the drivers as they stand in this release, on a tree before the last changes of texts and controls.

Whole campaigns, one pair each, side by side on 2026-12-30, 09:55 to 10:21, each side with a seed of its own. So the two
sides ran other inputs, and the seconds hold less than those above. Seconds of the search:

| | inputs | v0.4.7 | this release | |
|---|---|---|---|---|
| Python, numbers | 500,000 | 56.3 | 68.0 | 21 % longer |
| Python, objects | 300,000 | 43.6 | 215.4 | 4.9 times |
| JavaScript, numbers | 500,000 | 35.5 | 43.4 | 23 % longer |
| JavaScript, objects | 300,000 | 24.0 | 91.4 | 3.8 times |
| Java, objects | 1,000,000 | 21.5 | 18.9 | 12 % shorter |
| EVM | 60,000 | 122.6 | 120.2 | 2 % shorter |
| TRON-TVM | 5,000 | 57.9 | 82.0 | 42 % longer |
| TON-TVM | 2,000 | 68.3 | 117.3 | 72 % longer |

For TRON-TVM and TON-TVM the seed explains it: a step there costs more or less by what the input does, and with one seed
on both sides the difference is at most 6 %, in all eight pairs above and in the four longer ones below. For Python's 4.9
times no cause is known; with one seed four pairs gave 3.1 to 3.6 times.

**The campaigns of the two suites,** v0.4.7's and this one's, cov, ft and inputs a second: 

| control | language | cov/ft, v0.4.7 | cov/ft, a380556 | inputs a second, v0.4.7 | a380556 | inputs |
|---|---|---|---|---|---|---|
| c1 | cpp | 39/234 | 39/234 | 8,402 | 7,815 | 1,000,000 |
| c15 | rust | 85/294 | 83/292 | 15,481 | 22,251 | 1,000,000 |
| c21 | python | 9/63 | 9/63 | 9,850 | 7,856 | 1,000,000 |
| c25 | evm | 1046/7042 | 1052/7097 | 514 | 515 | 1,000,000 |
| c34 | tron-tvm | 37/229 | 37/226 | 39 | 34 | 12,000 |
| c91 | go | 56/301 | 56/301 | 28,120 | 30,372 | 1,000,000 |
| c96, Java | jvm | 22/130 | 22/130 | 29,186 | 28,348 | 200,000 |
| c97, Kotlin | jvm | 28/172 | 28/172 | 19,533 | 13,663 | 200,010 |
| c102 | js | 57/344 | 57/344 | 14,865 | 12,175 | 200,000 |
| c76 | ton-tvm | 165/864 | 165/872 | 12 | 10 | 20,001 |
| c83 | ton-tvm | 172/917 | 172/895 | 13 | 10 | 20,001 |
| c84 | ton-tvm | 171/855 | 171/869 | 14 | 12 | 20,000 |
| c85 | ton-tvm | 99/581 | 99/583 | 8 | 7 | 20,000 |
| c86 | ton-tvm | 230/1184 | 230/1166 | 5 | 4 | 20,001 |
| c87 | ton-tvm | 185/1079 | 185/1084 | 6 | 5 | 20,000 |

Each figure is one run with a seed of its own, and what ran on the other cores was not the same in the two suites.

- **Rust and EVM: other places, not another search.** Both suites' binaries were given the same inputs, those that both
  campaigns kept. In Rust all of the difference lies in the function with the step loop: 27 of 46 places hit with
  v0.4.7, 25 of 43 now. In EVM the compiler now leaves the binding's `impl_step` and `same` as functions of their own
  (29 and 4 places hit) and the step loop has 21 of 37 where it had 48 of 217: six more in all.
- **TRON-TVM and TON-TVM: the suites' figures are lower by 13 to 19 %, and that is probably the load beside them.** On
  2026-12-30, 22:22 to 23:49, v0.4.7 and d195601 ran one after the other with the same seed, two seeds each:

  | | seed | cov/ft, v0.4.7 | cov/ft, d195601 | inputs a second, v0.4.7 | d195601 | |
  |---|---|---|---|---|---|---|
  | TRON-TVM, 12,000 inputs | 1001 | 37/222 | 37/222 | 50.2 | 51.3 | +2.3 % |
  | | 1002 | 37/224 | 37/227 | 40.6 | 40.2 | -1.0 % |
  | TON-TVM, wallet v3 r2, 6,000 inputs | 1001 | 165/811 | 165/803 | 11.3 | 11.2 | -0.8 % |
  | | 1002 | 165/830 | 165/830 | 10.2 | 10.0 | -2.5 % |

  TRON-TVM with 1001 and TON-TVM with 1002 kept the very same inputs in both versions. The other two did not; libFuzzer
  does not promise that the same seed gives the same search.
- **Kotlin: 30 % lower in this suite, and not when it runs alone.** The suites' campaigns took 10 and 15 seconds,
  too short to tell: longer ones reach five times the speed. On 2026-12-31, 01:12 to 01:43, v0.4.7 and d195601 ran one
  after the other as above, with nothing of the harness beside them. The rule was fixed before the runs: a median within
  5 % leaves the changelog's sentence that the search takes the time it took.

  | | seed | cov/ft, v0.4.7 | cov/ft, d195601 | inputs a second, v0.4.7 | d195601 | |
  |---|---|---|---|---|---|---|
  | Kotlin, two workers, 12,000,000 inputs | 1001 | 28/172 | 28/172 | 101,495 | 97,344 | -4.1 % |
  | | 1002 | 28/172 | 28/172 | 101,147 | 121,975 | +20.6 % |
  | Java, 6,000,000 inputs | 1001 | 22/130 | 22/130 | 92,503 | 88,922 | -3.9 % |
  | | 1002 | 22/130 | 22/130 | 105,334 | 101,259 | -3.9 % |
  | C++, 1,000,000 inputs | 1001 | 39/241 | 39/234 | 8,817 | 8,642 | -2.0 % |
  | | 1002 | 39/234 | 39/234 | 8,885 | 8,766 | -1.3 % |

  Kotlin's two pairs are far apart, the second in favour of this release; why is not known, and two pairs do not give a
  figure for it. They show no slowdown of the suite's size. Java was 4 % slower in both pairs and kept the same inputs
  in both versions; C++ was slower by 1 and 2 %. In the pairs with a planted fault above, the speed was 0.96 (equal
  bytes) and 1.06 (bytes that differ) times v0.4.7's in C++, 0.99 and 1.10 in Rust, and 0.91 with a `Vec`, in the median
  of the pairs of which both sides ran 5 seconds or longer (33, 34, 45, 27 and 31 pairs).

**Before this suite,** on 2026-12-30, most of the controls that read a changed file and the short ones ran once, on two
trees before the commit. The long ones named in the table were left for the suite. That was a mistake for c185, which
quotes a line of `run_fuzz.sh`: the suite found it. A is the older one. B differs from A in `run_fuzz.sh`, the JVM
driver, c188 to c191 and the texts; the commit differs from B in two patterns of c191 and in nothing else. No WRONG and
no SKIP in this group, and each part's harness record was clean at its end:

| part | tree | run | result |
|---|---|---|---|
| `run_controls.sh` without its fuzz, language, TON-TVM, JavaScript and classification controls, c129, c167 to c169, c179, c185 and c186 | A | 12:05 to 13:59 | 68 OK |
| the state machine rehearsal, c129 | A | 12:05 to 14:36 | 20 and 5 OK |
| `run_fuzz_controls.sh` without c175, c177, c180, c184 and c191 | B | 12:21 to 15:28 | 53 OK |
| the JavaScript controls, the language controls for Rust, Python and TRON-TVM | B | 12:21 to 14:00 | 40 OK |
| `run_ton_controls.sh` up to c77 | B | 12:53 to 13:35 | 2 OK |
| c191 whole, in a long path, with two loops on its cores that rest half of the time | the commit's | 13:59 to 14:43 | OK |

c191 on B had said WRONG at 12:53: its check of one red wanted two names in the other order. The red was seen. Before,
c188 had said WRONG at 12:00 on an earlier tree: its case of a remote worker planted a difference in one state of 8,192,
and neither worker met one. Measured: 2 of 20 seeds meet it. It is one state of 128 now, which 20 of 20 meet, and the
case says so if a worker keeps nothing.

## The v0.4.7 run

v0.4.7's `summary.txt`, `classes-check.txt`, `rehearsal.log`, `lang_rehearsal.log` and `last-runs.txt` are those of commit
988eebe of this history. `red-v047.txt` is kept here as v0.4.7 left it. v0.4.7's description follows.

The v0.4.7 evidence is one full control suite run on f1a0da6, made in three parts at the same time, and the rehearsals
of the same commit, which ran beside them. One suite came before it, on 950b9bc, with one WRONG whose cause was in the
control ("An earlier suite", below); none of its lines counts here. Each file is kept as it was printed, except for the
substitutions named below. Every run was on one gate host (Ubuntu), each part on a clean deployment of its own (`git
archive` and its `DEPLOYED_MANIFEST.sha256`, no `.git`) with the host's `config/hosts.env` copied in after the manifest,
so each part's harness record reads `"dirty": false` with `"extra": ["config/hosts.env"]` before and after. Each part
had 2 cores of its own, named below. No rehearsal hook was set, and no lock was signed by a rehearsal key: every run
used the nine locks as signed for v0.4.3, which this release does not change.

| file | what | commit | run |
|---|---|---|---|
| `summary.txt` | the full suite, merged from three parts: | | |
| | (1) `tests/harness_fv_controls/run_controls.sh` without its calls of the fuzz, language and TON-TVM controls: 104 controls | f1a0da6 | 2026-12-27 14:01:10 to 20:31:48, cores 0-1 |
| | (2) `run_fuzz_controls.sh`, then `run_lang_controls.sh`: 54 and 28 controls | f1a0da6 | 2026-12-27 14:01:10 to 18:02:17, cores 4-5 |
| | (3) `run_ton_controls.sh`: the 15 TON-TVM controls | f1a0da6 | 2026-12-27 14:01:10 to 20:02:40, cores 2-3 |
| `classes-check.txt` | `tests/harness_fv_controls/classes_check.sh` over every `fuzz.json` of the same three parts, (1) first | f1a0da6's script | 2026-12-27, read only |
| `rehearsal.log` | `tests/state_machine_rehearsal.sh` | f1a0da6 | 2026-12-27 14:01:10 to 14:03:34, cores 6-7 |
| `lang_rehearsal.log` | `tests/lang_rehearsal.sh` for cpp, go, rust, python, evm, tron-tvm, jvm, js and the v3 r2 and v4 r2 TON-TVM wallets | f1a0da6 | 14:03:34 to 15:28:47, cores 6-7 |
| `last-runs.txt` | the record of `scripts/freeze_table.py`: for each control script, the commit of its last whole run and the files of the harness that its last two whole runs opened | f1a0da6 | the same runs; c179 and c181 again on 929e4bf |
| `red-v047.txt` | the WRONG line of the earlier suite; the red steps of the controls that are new or changed in v0.4.7 | named in the file | 2026-12-26 and 27 |

**Result: 201 controls, each OK, none skipped**: 104 lines from (1), 82 from (2) and 15 from (3), each id once. The ids
are v0.4.6's 199 and two new ones, c185_oracle_mutants and c186_oracle_library; none of v0.4.6's is gone. c114 found
nothing new in the harness root or the caller's directory. The controls ran with `FV_REQUIRE_LANGS="rust python evm
tron-tvm ton-tvm go jvm js"`, `XDG_RUNTIME_DIR` and `DBUS_SESSION_BUS_ADDRESS` set, so no language control could SKIP.
The state-machine rehearsal passed every step (20 OK). In `lang_rehearsal.log` every language reached CLOSED, with the
closure naming its language and implementation, and every language but the TON-TVM wallets (which have no drift task)
took its drift implementation to CPP_BUGFIX (18 OK).

**An earlier suite**, on 950b9bc, 2026-12-27 03:15:47 to 09:30:57, run to its end: c104_js_number was WRONG, the other
199 controls and both rehearsals were OK. The control plants an implementation that keeps a position in a JavaScript
Number, and wanted a mismatch. Near 2^64 such a Number rounds to 2^64 itself, which is no value of the type, and the
campaign then reports `domain:` instead. Both are true findings about the same fault, and which of the two came first
was left to chance; in every earlier suite it was the mismatch. 5f14b37 gives the control an input for each of the two
and wants both. Because of this each control that wants a certain finding was asked whether another true one can come
first, and whether chance decides. One more changed for it: c39, which asked only which worker had failed, asks for the
mismatch as well. Two new cases of c185 were mended for like reasons before they went into a suite.

After that suite came the changes for which a second one was planned from the start, and what the reviews of them asked
for: the harness links the oracle's library itself, with control c186 (93a3bcc and 50105f6 to f1a0da6);
`oracle_mutants.py` tries each input that it found again without the change (b84f78b); `freeze_table.py` keeps the last
two whole runs (ce69afb, 50105f6 to f1a0da6). No line is taken over from the first suite.

**The parts.** The suite's script ran in (1) with four changes, made by the runner outside the deployment: the blocks
that call the fuzz, the language and the TON-TVM controls left out (each with its comment and its `collect` line), and
`ROOT` set to the deployment. No other control reads those blocks' output. (2) and (3) are those calls on their own;
their lines are in `summary.txt` in the form that `run_controls.sh`'s `collect` gives them (the id, the verdict and the
detail, in columns), at the places where those blocks stand in the script. The Go, Java/Kotlin and JavaScript controls
are in (1). Each part and both rehearsals ran under `scripts/freeze_table.py watch`, which listens to which files are
opened and gives the controls that copy the harness their copy (`lib_copy.sh`); `last-runs.txt` is made from its notes,
and none of them reports a gap. Before the parts started, a short job on the same commit checked each of the nine locks
with `scripts/spec_lock.sh check`: each a good signature by the pinned fixture-only key, and every trusted file matching
its signed lock.

**The verdict lines.** In (1), 79 of the 104 lines come from the `.out` files of the blocks and the controls that
`run_controls.sh` starts as runners of their own (36 files); the other 25 are the controls that `run_controls.sh` runs
itself and reports directly, the same as in v0.4.6. In (2) and (3) the lines are the scripts' own output.

`classes-check.txt` (249 OK, 403 NO): 652 records. Of v0.4.6's 593, 592 are here again, each with the same answer and
the same verdict; the one that is missing is c104's, which now has three campaigns in place of one. The 60 new records
are those three, 38 of c185 and 19 of c186. c185's are OK but for two, in which a campaign ends with an ERROR on
purpose; c186 leaves the classification out, since it asks only which modules are started and which library is linked.
Beside the random parts of directory names, only these reasons differ from v0.4.6's: the count of executions before a
time guard in c90 (a) and c108, and the number of classes, 34 to 36, in eight cases of c175, c177 and c180. What
v0.4.3's description below says of the other NO lines holds here.

**The commits.** Everything ran on f1a0da6. The release head differs from it in this directory and in five texts:
`README.md`, `CHANGELOG.md`, `docs/LANGUAGES.md`, `docs/TON-TVM-REFERENCE.md` and `docs/USAGE.md` (a0f623c and 929e4bf).
For this tree the freeze table named two scripts, c179 and c181, because their run before the last, v0.4.6's, had opened
every text. Both ran again on 929e4bf, each OK, and `last-runs.txt` has these runs; their lines in `summary.txt` are the
suite's. The evidence directory is read by `pretag_check.sh` (c153) and `scripts/freeze_table.py`: c153, c161 and c166
were run on the evidence commit, and the freeze table asks for no script to run again.

**How the runs were made.** Each part was started on the gate host by a runner script outside this repository that
deploys the commit and starts the part from `env -i` with an allow-list. All parts started with only SIGQUIT ignored in
the runner's own shell (`SigIgn 0000000000000004`), as bash does, which passes the default on to the commands it starts.

**What is changed in the files.** In `summary.txt` the gate host's FV_ROOT is written as `FV_ROOT`, the number of
sockets that c171 counts on the host under `/run` and `/var` as `<n>`, the id of the host's docker group (c171, c172) as
`<gid>`, and the user id in the runtime directory of c141 as `<uid>`. In `classes-check.txt` and `red-v047.txt` too
FV_ROOT is written so. `red-v047.txt` is a table made from the logs of the red steps, with notes. Nothing is changed in
the two rehearsal logs and in `last-runs.txt`.

## Controls added and changed in v0.4.7

New: c185 (`scripts/oracle_mutants.py`: which changes of the model a campaign notices) and c186 (the harness links the
oracle's library itself; a module that the binding needs and that is not started is an ERROR). Changed: c181, with cases
(t) to (ar) on copies of the harness, on the last two whole runs of a script and on the order of its notes; c170 (w3) to
(w8), the commands that change how later text is read or proved; c179 (y), the names of the other two initializers; c180
(ac) and (ah) and c177 (ze), messages; c104 and c39, above; c126, c145 and the state machine rehearsal, which wait for a
helper until it is ready and no longer one fixed second. The control scripts that copy the harness do it with
`lib_copy.sh`. `red-v047.txt` gives the reds, and names the cases that have none.

## The v0.4.6 run

v0.4.6's `summary.txt`, `classes-check.txt`, `rehearsal.log`, `lang_rehearsal.log` and `last-runs.txt` are those of commit
15d4d55 of this history. `red-v046.txt` is kept here as v0.4.6 left it. v0.4.6's description follows.

The v0.4.6 evidence is one full control suite run on d5be27a, made in three parts at the same time, and the rehearsals of
the same commit, which ran beside them. Three suites came before it, on baf03e1, 6c0e0b9 and 3d8684c. The first two had
one WRONG each; the third had none, but the commit made from it had one in the hosted CI. Each time the fault was in a
control and not in what it tests ("Three earlier suites", below); none of their lines counts here. Each file is kept as
it was printed, except for the substitutions named below. Every run was on one gate host (Ubuntu), each part on a clean
deployment of its own (`git archive` and its `DEPLOYED_MANIFEST.sha256`, no `.git`) with the host's `config/hosts.env`
copied in after the manifest, so each part's harness record reads `"dirty": false` with `"extra": ["config/hosts.env"]`
before and after. Each part had 2 cores of its own, named below. No rehearsal hook was set, and no lock was signed by a
rehearsal key: every run used the nine locks as signed for v0.4.3, which this release does not change.

| file | what | commit | run |
|---|---|---|---|
| `summary.txt` | the full suite, merged from three parts: | | |
| | (1) `tests/harness_fv_controls/run_controls.sh` without its calls of the fuzz, language and TON-TVM controls: 102 controls | d5be27a | 2026-12-26 18:38:36 to 2026-12-27 00:24:11, cores 0-1 |
| | (2) `run_fuzz_controls.sh`, then `run_lang_controls.sh`: 54 and 28 controls | d5be27a | 2026-12-26 18:38:36 to 22:35:03, cores 4-5 |
| | (3) `run_ton_controls.sh`: the 15 TON-TVM controls | d5be27a | 2026-12-26 18:38:36 to 2026-12-27 00:53:54, cores 2-3 |
| `classes-check.txt` | `tests/harness_fv_controls/classes_check.sh` over every `fuzz.json` of the same three parts, (1) first | d5be27a's script | 2026-12-27, read only |
| `rehearsal.log` | `tests/state_machine_rehearsal.sh` | d5be27a | 2026-12-26 18:38:36 to 18:40:57, cores 6-7 |
| `lang_rehearsal.log` | `tests/lang_rehearsal.sh` for cpp, go, rust, python, evm, tron-tvm, jvm, js and the v3 r2 and v4 r2 TON-TVM wallets | d5be27a | 2026-12-26 18:40:57 to 20:04:25, cores 6-7 |
| `last-runs.txt` | the record of `scripts/freeze_table.py`: for each control script, the commit of its last whole run and the files of the harness that it opened | d5be27a | the same runs |
| `red-v046.txt` | the WRONG lines of the three earlier suites; the red steps of the controls that are new or changed in v0.4.6 | named in the file | 2026-12-25 and 26 |

**Result: 199 controls, each OK, none skipped**: 102 lines from (1), 82 from (2) and 15 from (3), each id once. The ids
are v0.4.5's 195 and four new ones: c181_freeze_table, c182_pipe_readers, c183_python_compiled and c184_ready_made; none
of v0.4.5's is gone. c114 found nothing new in the harness root or the caller's directory. The controls ran with
`FV_REQUIRE_LANGS="rust python evm tron-tvm ton-tvm go jvm js"`, `XDG_RUNTIME_DIR` and `DBUS_SESSION_BUS_ADDRESS` set,
so no language control could SKIP. The state-machine rehearsal passed every step (20 OK). In `lang_rehearsal.log` every
language reached CLOSED, with the closure naming its language and implementation, and every language but the TON-TVM
wallets (which have no drift task) took its drift implementation to CPP_BUGFIX (18 OK).

**Three earlier suites.**
- **baf03e1**, 2026-12-25 14:57:23 to 21:03:09, run to its end: c180_same_name was WRONG in case (ah), the other 198
  controls and both rehearsals were OK. The case wants an ERROR for a header in a directory with a backslash in its name,
  whose message says so. The campaign was refused for that reason, and the message says so. The control looked for the word
  in the first 200 characters of the message only, and the suite's longer directory names moved it behind them. 6c0e0b9
  reads the whole message, and changes only this control.
- **6c0e0b9**, 2026-12-25 from 21:09:09, stopped by hand after about 27 minutes, with 67 OK lines: c137_worker_stop was
  WRONG in case (a). The control plays the guard that stops a run, and sent the fuzzer one SIGINT. It came while the fuzzer
  was starting, before libFuzzer had its handler, and was lost. The real guard repeats the signal at every interval.
  3d8684c lets the control do the same, for at most 10 s, and changes only this control. The old form failed 1 time of 25
  with the disk and its own cores busy and the signal sent at the worst moment, and in none of 217 other tries; the new
  form in none of the same 242.
- **3d8684c**, 2026-12-25 22:17:57 to 2026-12-26 04:23:36, run to its end: all 199 controls and both rehearsals OK. With
  its evidence and the release texts this became a794cab, which was green on the gate host and red in the hosted CI
  (112 OK, 86 SKIP, one WRONG): c182_pipe_readers in case (c). The case shows why no pipeline here may end in `grep -q`:
  under `pipefail` a match is then read as none. It wanted the exit status 141, which the writer has when SIGPIPE ends it.
  Where the caller has SIGPIPE ignored, the writer reports an error of its own and ends with 1, the number that the CI
  gave; the match is read as none there too. That the hosted runner ignores SIGPIPE is concluded from this number, its
  log does not say it. d5be27a sets SIGPIPE both ways itself, wants the match read as none in both, and changes only this
  control.

**The parts.** The suite's script ran in (1) with four changes, made by the runner outside the deployment: the blocks
that call the fuzz, the language and the TON-TVM controls left out (each with its comment and its `collect` line), and
`ROOT` set to the deployment. No other control reads those blocks' output. (2) and (3) are those calls on their own;
their lines are in `summary.txt` in the form that `run_controls.sh`'s `collect` gives them (the id, the verdict and the
detail, in columns), at the places where those blocks stand in the script. The Go, Java/Kotlin and JavaScript controls
are in (1). Each part and both rehearsals ran under `scripts/freeze_table.py watch`, which only listens to which files are
opened; `last-runs.txt` is made from its notes, and none of them reports a gap. Before the parts started, a short job on
the same commit checked each of the nine locks with `scripts/spec_lock.sh check`: each a good signature by the pinned
fixture-only key, and every trusted file matching its signed lock.

**The verdict lines.** In (1), 77 of the 102 lines come from the `.out` files of the blocks and the controls that
`run_controls.sh` starts as runners of their own (34 files); the other 25 are the controls that `run_controls.sh` runs
itself and reports directly, the same as in v0.4.5. In (2) and (3) the lines are the scripts' own output.

`classes-check.txt` (211 OK, 382 NO): 593 records, of which v0.4.5's 567 each have the same answer, and all but one the
same verdict. That one is c177 (t), whose campaign missed the drift in v0.4.5's suite and finds it here. The 26 new
records are 15 of c184, two of c183, two of c180 ((ag), (ah)), three of c177 ((uc), (zf) twice) and four of c108 ((f), (g),
and (h) twice). Of the new PASS records without a classification, that of `c108_nolab` has a classify build that fails on purpose,
and those of c184 leave the classification out, since they ask only which files are named. Beside the random parts of
directory names and the length of c141's long one, only these reasons differ from v0.4.5's: the text for the classify
build that failed in c175 (ad) and (ad-go), which now gives the build's own error; the count of executions before a time
guard in c90 (a) and c108; and the number of classes, 34 or 36, in seven cases of c175, c177 and c180, and 3 instead of 18
in c177 (t), whose campaign now ends at the drift. What v0.4.3's description below says of the other NO lines holds here.

**The commits.** Everything ran on d5be27a. The release head differs from it only in this directory. Of the harness's
scripts and controls only `pretag_check.sh` (c153) and `scripts/freeze_table.py` read it: c153, c161 and c166 were run on
the evidence commit, and the freeze table asks for no script to run again.

**How the runs were made.** Each part was started on the gate host by a runner script outside this repository that
deploys the commit and starts the part from `env -i` with an allow-list. All parts started with only SIGQUIT ignored in
the runner's own shell (`SigIgn 0000000000000004`), as bash does, which passes the default on to the commands it starts.

**What is changed in the files.** In `summary.txt` the gate host's FV_ROOT is written as `FV_ROOT`, the number of
sockets that c171 counts on the host under `/run` and `/var` as `<n>`, the id of the host's docker group (c171, c172) as
`<gid>`, and the user id in the runtime directory of c141 as `<uid>`. In `classes-check.txt` and `red-v046.txt` too
FV_ROOT is written so. `red-v046.txt` is a table made from the logs of the red steps, with notes. Nothing is changed in
the two rehearsal logs and in `last-runs.txt`.

## Controls added and changed in v0.4.6

New: c181 (the table of the control scripts that must run again), c182 (no pipeline of a script ends in `grep -q`), c183
(a compiled Python file does not run in the place of its source) and c184 (compiled files that lie ready in a project are
refused or named). Changed: c180, with cases (ac) to (ah) on bindings of several files, on the loader's list and on paths
with a backslash or a space, and (x) on exported constants; c177 (uc) and (zf), the Rust toolchain against its pins; c172
(e4), which reads the commands of `fuzz/run_fuzz.sh` as bash does, and (g); c108 (f) to (h), what CLOSE asks a reason for;
c153 (i) to (m), what `pretag_check.sh` asks for; c137 (a) and c182 (c), above. Seven drifts of c85 and c87 start from an input that shows
them, and the replay must fail on it; ten other controls that search for a drift have a larger budget. `red-v046.txt` gives the
reds, and names the cases that have none.

## The v0.4.5 run

v0.4.5's `summary.txt`, `classes-check.txt`, `rehearsal.log` and `lang_rehearsal.log` are those of commit 2227de2 of this
history. `red-v045.txt` is kept here as v0.4.5 left it. v0.4.5's description follows.

The v0.4.5 evidence is one full control suite run on aa7d7bd, made in three parts at the same time, the rehearsals of
the same commit, which ran beside them, and a second run of one control script on 74a7e91, because one control was WRONG
in the suite ("The WRONG and the second run", below). Each file is kept as it was printed, except for the substitutions
named below. Every run was on one gate host (Ubuntu), each part on a clean deployment of its own (`git archive` and its
`DEPLOYED_MANIFEST.sha256`, no `.git`) with the host's `config/hosts.env` copied in after the manifest, so each part's
harness record reads `"dirty": false` with `"extra": ["config/hosts.env"]` before and after. Each part had 2 cores of
its own, named below. No rehearsal hook was set, and no lock was signed by a rehearsal key: every run used the nine
locks as signed for v0.4.3, which this release does not change (`locks/`, `fixtures/` and `examples/` are the same
files).

| file | what | commit | run |
|---|---|---|---|
| `summary.txt` | the full suite, merged from three parts and the second run: | | |
| | (1) `tests/harness_fv_controls/run_controls.sh` without its calls of the fuzz, language and TON-TVM controls: 100 controls | aa7d7bd | 2026-12-24 22:01:43 to 2026-12-25 03:50:27, cores 0-1 |
| | (2) `run_fuzz_controls.sh`, then `run_lang_controls.sh`: 52 and 28 controls | aa7d7bd | 2026-12-24 22:01:43 to 2026-12-25 01:50:42, cores 4-5 |
| | (3) `run_ton_controls.sh`: the 15 TON-TVM controls | aa7d7bd | 2026-12-24 22:01:43 to 2026-12-25 04:51:39, cores 2-3 |
| | (4) `c177_expansion.sh` again, whole, and c153, c161 and c166: their four lines stand in place of those of (2) and (1) | 74a7e91 | 2026-12-25 00:16:04 to 00:37:31, cores 8-9 |
| `classes-check.txt` | `tests/harness_fv_controls/classes_check.sh` over every `fuzz.json` of the same three parts, (1) first | aa7d7bd's script | 2026-12-25, read only |
| `rehearsal.log` | `tests/state_machine_rehearsal.sh` | aa7d7bd | 2026-12-24 22:01:43 to 22:04:11, cores 6-7 |
| `lang_rehearsal.log` | `tests/lang_rehearsal.sh` for cpp, go, rust, python, evm, tron-tvm, jvm, js and the v3 r2 and v4 r2 TON-TVM wallets | aa7d7bd | 2026-12-24 22:04:11 to 23:27:44, cores 6-7 |
| `red-v045.txt` | the WRONG lines of (2) and of an earlier suite; the red steps of the new control c180, of the new cases (r) to (ze) of c177 and of (ai) of c175 | named in the file | 2026-12-24 and 2026-12-25 |

**Result: 195 controls, each OK, none skipped, one of them (c177) only in the second run**: 97 lines from (1), 79 from
(2), 15 from (3) and 4 from (4), each id once. In the suite itself, on aa7d7bd, 194 were OK and c177 was WRONG. The ids
are v0.4.4's 194 and a new one, c180_same_name; none of v0.4.4's is gone. c114 found nothing new in the harness root or
the caller's directory. The controls ran with `FV_REQUIRE_LANGS="rust python evm tron-tvm ton-tvm go jvm js"`,
`XDG_RUNTIME_DIR` and `DBUS_SESSION_BUS_ADDRESS` set, so no language control could SKIP. The state-machine rehearsal
passed every step (20 OK). In `lang_rehearsal.log` every language reached CLOSED, with the closure naming its language
and implementation, and every language but the TON-TVM wallets (which have no drift task) took its drift implementation
to CPP_BUGFIX (18 OK).

**The WRONG and the second run.** In (2), on aa7d7bd, c177_expansion was WRONG in case (t): a Rust project whose
`rust-toolchain.toml` names a stand-in for the compiler, which would leave a planted drift out of the binary. The case
wants a FAIL on the drift, since the harness uses its pinned toolchain, and the campaign PASSed. The harness had used
the pinned toolchain: the fuzz binary of that campaign holds the drift, and two inputs that had shown it in the cases
(r) and (s) of the same run fail on that binary, and pass on the binary of the honest implementation (u). The campaign
had missed the drift, which shows only when a held position is reduced: 2000 runs from a random seed, then 200000 of the
retention pass. The case had left this to chance. In 74a7e91 the corpus of (r) to (u) starts with an input that shows
the drift, and (u), the honest project, must still PASS with it. Between aa7d7bd and 74a7e91 only this control changes.
So c177 ran again whole on 74a7e91, with the three controls that read the tracked files, the suite's runner or the
scripts' modes (c153, c161, c166): 4 controls, each OK. The other controls were not run again. The suite's own line of
c177 is in `red-v045.txt`, and so is what this chance could mean for the red steps, and how that was checked.

**An earlier suite.** A first suite ran on 4989d41 on 2026-12-24 from 13:55:49. In it c172_fuzz_jail was WRONG in case
(e4), which asks that every command of `fuzz/run_fuzz.sh` that runs the code under test runs it in the jail: it judged
one line of a command over three lines alone, whose first line holds the jail's word. The command is in the jail; the
control was at fault, and had not been run since the commit that brought that command in. 966b978 corrects it, and
087a3b8 makes it stricter for comments. The same suite showed that a Rust project with `lto = "fat"` PASSed without its
classify build (c180 (m)). That is a fault of the harness, and a review then found that a Rust project's own files could
name a program of the build. 37042c5, 087a3b8, ecfd21b and aa7d7bd correct these, so nothing of the first suite counts
here; its TON-TVM part was stopped by hand after 10 of 15 controls. Its other lines were OK.

**The parts.** The suite's script ran in (1) with four changes, made by the runner outside the deployment: the blocks
that call the fuzz, the language and the TON-TVM controls left out (each with its comment and its `collect` line), and
`ROOT` set to the deployment. No other control reads those blocks' output. (2) and (3) are those calls on their own;
their lines are in `summary.txt` in the form that `run_controls.sh`'s `collect` gives them (the id, the verdict and the
detail, in columns), at the places where those blocks stand in the script. The Go, Java/Kotlin and JavaScript controls
are in (1). Before the parts started, and again on 74a7e91 before (4), a short job on the same commit checked each of
the nine locks with `scripts/spec_lock.sh check`: each a good signature by the pinned fixture-only key, and every
trusted file matching its signed lock.

**The verdict lines.** In (1), 75 of the 100 lines come from the `.out` files of the blocks and the controls that
`run_controls.sh` starts as runners of their own (32 files); the other 25 are the controls that `run_controls.sh` runs
itself and reports directly, the same as in v0.4.4. In (2), (3) and (4) the lines are the scripts' own output. The
runner also holds a list of the ids that each block must give; c120, c123 and c124, missing from the fuzz block's list
until v0.4.4, are in it now (c161 (d)).

**Four readings checked by hand.** In c167 (line 362) and c169 (lines 368, 407 and 422) a case asks that a pattern is
absent, with `! ... | grep -q` under `pipefail`, a form that can take a match for none if the first command is stopped
by the closed pipe. Each was read again without it: from the logs that the controls keep, and for line 422 by running
the same query on the kept model. The pattern is absent in all four.

`classes-check.txt` (204 OK, 363 NO): 567 records, of which v0.4.3's and v0.4.4's 532 each have the same answer and the
same verdict. The 35 new ones are c180's 22, 11 of c177 and two of c175: (ai), an ERROR, and (ad-go). The records of
c177 are those of the suite, so its case (t) stands there with the PASS that made the control WRONG. One of the new PASS
records has no classification: c175 (ad-go), whose classify build fails on purpose. Beside the random parts of directory
names only these reasons differ from v0.4.4's: the text for a classify build that failed, in c175 (ad), which now names
its log; the count of executions before a time guard in c90 (a) and c108; and the number of classes, 34 or 36, in four
cases of c175 and c177. What v0.4.3's description below says of the other NO lines holds here.

**The commits.** The suite and the rehearsals ran on aa7d7bd, (4) on 74a7e91. The release head differs from aa7d7bd only
in `tests/harness_fv_controls/c177_expansion.sh`, `README.md`, `CHANGELOG.md`, `docs/LANGUAGES.md` and this directory,
and from 74a7e91 only in the last four. Of the harness's scripts and controls only `pretag_check.sh` (c153) reads those
documents: it looks for a marker in the tracked files, and it was run on the release head.

**How the runs were made.** Each part was started on the gate host by a runner script outside this repository that
deploys the commit and starts the part from `env -i` with an allow-list. All parts started with only SIGQUIT ignored in
the runner's own shell (`SigIgn 0000000000000004`), as bash does, which passes the default on to the commands it starts.
Other work of this repository ran on other cores of the host at the same time, among it single controls on the same
commit and the red steps of `red-v045.txt`.

**What is changed in the files.** In `summary.txt` the gate host's FV_ROOT is written as `FV_ROOT`, the number of
sockets that c171 counts on the host under `/run` and `/var` as `<n>`, the id of the host's docker group (c171, c172) as
`<gid>`, and the user id in the runtime directory of c141 as `<uid>`. In `classes-check.txt` and `red-v045.txt` too
FV_ROOT is written so. `red-v045.txt` is a table made from the logs of the red steps, with notes. Nothing is changed in
the two rehearsal logs.

## Controls added and changed in v0.4.5

New: c180 (one C function cannot serve the oracle's calls and the implementation's). Changed: c177's new cases (r) to
(ze), a Rust project whose own files name a program of the build; c175's new cases (ai), an input of the link with a
space in its name, and (ad-go), the locked fuzz binary in the Go lane; c172 (e4), above; c179 (n), the gate without
`USER` and `HOME`; c161 (d), a line of an id that the runner's list lacks; c130's (zh), which counts every kind of
finding, not only the one it expects, and its (red l2), which asks that the red copy still refuses a name with a blank.
`red-v045.txt` gives the reds of c180, c177 (r) to (ze) and c175 (ai), and names the cases that have none.

## The v0.4.4 run

v0.4.4's `summary.txt`, `classes-check.txt`, `rehearsal.log` and `lang_rehearsal.log` are those of the tag v0.4.4 of
this history. `red-v044.txt` is kept here as v0.4.4 left it. v0.4.4's description follows.

The v0.4.4 evidence is one full control suite run on 4fdb9ff, made in three parts at the same time, the rehearsals of
the same commit, which ran beside them, and a second run of one control script on 071174b, because one of its controls
was WRONG in the suite ("The WRONG and the second run", below). Each file is kept as it was printed, except for the
substitutions named below. Every run was on one gate host (Ubuntu), each part on a clean deployment of its own (`git
archive` and its `DEPLOYED_MANIFEST.sha256`, no `.git`) with the host's `config/hosts.env` copied in after the manifest,
so each part's harness record reads `"dirty": false` with `"extra": ["config/hosts.env"]` before and after. Each part
had 2 cores of its own, named below. No rehearsal hook was set, and no lock was signed by a rehearsal key: every run
used the nine locks as signed for v0.4.3, which this release does not change (`locks/`, `fixtures/` and `examples/` are
the same files).

| file | what | commit | run |
|---|---|---|---|
| `summary.txt` | the full suite, merged from three parts and the second run: | | |
| | (1) `tests/harness_fv_controls/run_controls.sh` without its calls of the fuzz, language and TON-TVM controls: 100 controls | 4fdb9ff | 2026-12-23 22:44:54 to 2026-12-24 04:26:23, cores 0-1 |
| | (2) `run_fuzz_controls.sh`, then `run_lang_controls.sh`: 51 and 28 controls | 4fdb9ff | 2026-12-23 22:44:56 to 2026-12-24 01:45:59, cores 4-5 |
| | (3) `run_ton_controls.sh`: the 15 TON-TVM controls | 4fdb9ff | 2026-12-23 22:44:55 to 2026-12-24 05:44:14, cores 8-9 |
| | (4) `c129_spec_methods.sh` again, whole (c129, c130, c131, c133, c134), and c153, c161 and c166: their eight lines stand in place of those of (1) | 071174b | 2026-12-24 03:29:51 to 05:41:27, cores 4-5 |
| `classes-check.txt` | `tests/harness_fv_controls/classes_check.sh` over every `fuzz.json` of the same three parts, (1) first | 4fdb9ff's script | 2026-12-24, read only |
| `rehearsal.log` | `tests/state_machine_rehearsal.sh` | 4fdb9ff | 2026-12-23 22:44:57 to 22:47:29, cores 6-7 |
| `lang_rehearsal.log` | `tests/lang_rehearsal.sh` for cpp, go, rust, python, evm, tron-tvm, jvm, js and the v3 r2 and v4 r2 TON-TVM wallets | 4fdb9ff | 2026-12-23 22:47:29 to 2026-12-24 00:11:59, cores 6-7 |
| `red-v044.txt` | the WRONG line of (1); the red steps of the two new controls, c178 and c179, as (1) ran them | 4fdb9ff | in (1) |

**Result: 194 controls, each OK, none skipped, one of them (c130) only in the second run**: 92 lines from (1), 79 from
(2), 15 from (3) and 8 from (4), each id once. In the suite itself, on 4fdb9ff, 193 were OK and c130 was WRONG. The ids
are v0.4.3's 192 and two new ones, c178_spec_check and c179_csimp_oracle; none of v0.4.3's is gone. c114 found nothing
new in the harness root or the caller's directory. The controls ran with `FV_REQUIRE_LANGS="rust python evm tron-tvm
ton-tvm go jvm js"`, `XDG_RUNTIME_DIR` and `DBUS_SESSION_BUS_ADDRESS` set, so no language control could SKIP. The
state-machine rehearsal passed every step (20 OK). In `lang_rehearsal.log` every language reached CLOSED, with the
closure naming its language and implementation, and every language but the TON-TVM wallets (which have no drift task)
took its drift implementation to CPP_BUGFIX (18 OK).

**The WRONG and the second run.** In (1), on 4fdb9ff, c130_spec_mutation was WRONG in two cases:
- (red l2): the red copy of the gate's name checks let the bad names through, as it should. The control compared the
  result with an old string: `spec_code` had brought a fourth check, and the string was for three;
- (zd): a spec that derives every handler it can, `TypeName` among them, was expected to pass. `spec_code` refuses it,
  because Lean implements `TypeName` with an unsafe definition that rests on `lcProof`. The rule stays. `README.md` and
  `CHANGELOG.md` did not say so and do now. No other handler that works without an import is refused.

c129_spec_methods.sh had not been run whole after the last changes to `spec_code`, before the suite. 071174b corrects
the control: (red l2) reads the fourth check, (zd) no longer derives `TypeName`, and a new case (zh) derives it alone
and expects `spec_code` to be the only stage that does not pass. Between 4fdb9ff and 071174b nothing changes in
`scripts/`, `prover/`, `fuzz/`, `config/`, `locks/`, `fixtures/`, `examples/` or `.github/`, and `run_controls.sh` alone
calls c129_spec_methods.sh. So that script ran again whole on 071174b, with the three controls that read the tracked
files, the suite's runner or the scripts' modes (c153, c161, c166): 8 controls, each OK. The other controls were not run
again. The suite's own line of c130 is in `red-v044.txt`.

**The parts.** The suite's script ran in (1) with four changes, made by the runner outside the deployment: the blocks
that call the fuzz, the language and the TON-TVM controls left out (each with its comment and its `collect` line), and
`ROOT` set to the deployment. No other control reads those blocks' output. (2) and (3) are those calls on their own;
their lines are in `summary.txt` in the form that `run_controls.sh`'s `collect` gives them (the id, the verdict and the
detail, in columns), at the places where those blocks stand in the script. The Go, Java/Kotlin and JavaScript controls
are in (1). Before the parts started, and again on 071174b before (4), a short job on the same commit checked each of
the nine locks with `scripts/spec_lock.sh check`: each a good signature by the pinned fixture-only key, and every
trusted file matching its signed lock.

**The verdict lines.** In (1), 75 of the 100 lines come from the `.out` files of the blocks and the controls that
`run_controls.sh` starts as runners of their own (32 files); the other 25 are the controls that `run_controls.sh` runs
itself and reports directly, the same as in v0.4.3. In (2), (3) and (4) the lines are the scripts' own output. The
runner also holds a list of the ids that each block must give. In its list for the fuzz block c120, c123 and c124 are
missing, as they were in v0.4.3: had one of them printed no line, the suite would not have said so. All three have their
line, OK.

`classes-check.txt` (191 OK, 341 NO): the same 532 records as in v0.4.3's file, each with the same answer and the same
verdict. Beside the random parts of directory names only four reasons differ: the count of executions before a time
guard in c90 (a) and c108, and the number of classes, 34 or 36, in one case each of c175 and c177. So what v0.4.3's
description below says of the NO lines holds here: every PASS record has a complete classification except those of the
controls named there. The controls of (4) make no `fuzz.json`.

**The commits.** The suite and the rehearsals ran on 4fdb9ff, (4) on 071174b. The release head differs from 4fdb9ff only
in `tests/harness_fv_controls/c129_spec_methods.sh`, `README.md`, `CHANGELOG.md`, `docs/USAGE.md` and this directory,
and from 071174b only in the last four. Of the harness's scripts and controls only `pretag_check.sh` (c153) reads those
documents: it looks for a marker in the tracked files, and it was run on the release head.

**How the runs were made.** Each part was started on the gate host by a runner script outside this repository that
deploys the commit and starts the part from `env -i` with an allow-list. The parts of the suite and the rehearsals
started with only SIGQUIT ignored in the runner's own shell (`SigIgn 0000000000000004`), as bash does, which passes the
default on to the commands it starts. (4) was started with `nohup`, so SIGHUP was ignored there too (`SigIgn
0000000000000005`); none of its four scripts sends or relies on SIGHUP. The disk had less room at (4) than at the suite,
so its runner asked for 27 GB free before the start instead of 40.

**What is changed in the files.** In `summary.txt` the gate host's FV_ROOT is written as `FV_ROOT`, the number of
sockets that c171 counts on the host under `/run` and `/var` as `<n>`, the id of the host's docker group (c171, c172) as
`<gid>`, and the user id in the runtime directory of c141 as `<uid>`. `red-v044.txt` is a table made from the files that
c178 and c179 keep, with notes. Nothing is changed in the other files.

## Controls added and changed in v0.4.4

New: c178 (`scripts/spec_check.sh` gives the gate's results on a draft, refuses what the gate refuses, and nothing it
writes passes as evidence) and c179 (the stage `spec_code`, and the spec lint's rules on `csimp`, exported C names and
the compiler's names). Changed: c129_spec_methods.sh, whose red copies patch `scripts/spec_stages.sh`, where the spec
stages stand now, and which reads the gate's fourth name check, spec_code's, too; c130's case (zd), and its new case
(zh). `red-v044.txt` gives the reds of c178 and c179.

## The v0.4.3 run

v0.4.3's `summary.txt`, `classes-check.txt`, `rehearsal.log` and `lang_rehearsal.log` are those of the tag v0.4.3 of
this history. The other files named below are kept here as v0.4.3 left them; v0.4.4 did not run them again. v0.4.3's
description follows.

The v0.4.3 evidence is one full control suite run on d06f3dd, the commit that signs the nine example locks, made in two
parts at the same time, and the rehearsals of the same commit. Each file is kept as it was printed, except for the
substitutions named below. Every run was on one gate host (Ubuntu), on a clean deployment (`git archive` and its
`DEPLOYED_MANIFEST.sha256`, no `.git`) with the host's `config/hosts.env` copied in after the manifest, so each run's
harness record reads `"dirty": false` with `"extra": ["config/hosts.env"]` before and after. Runs were on 2 reserved
cores, 14-15 or 8-9, as named below. No rehearsal hook was set, and no lock was signed by a rehearsal key: every run
used the nine locks as signed for this release.

| file | what | commit | run |
|---|---|---|---|
| `summary.txt` | the full suite, merged from two runs: | | |
| | (1) `tests/harness_fv_controls/run_controls.sh` without its call of the TON-TVM controls: 177 controls | d06f3dd | 2026-12-22 14:03:52 to 21:54:37, cores 14-15 |
| | (2) `tests/harness_fv_controls/run_ton_controls.sh`: the 15 TON-TVM controls | d06f3dd | 2026-12-22 15:08:05 to 22:05:29, cores 8-9 |
| `classes-check.txt` | `tests/harness_fv_controls/classes_check.sh` over every `fuzz.json` of the same two runs, (1) first | d06f3dd's script | 2026-12-22, read only |
| `rehearsal.log` | `tests/state_machine_rehearsal.sh` | d06f3dd | 2026-12-22 13:41:05 to 13:43:06, cores 8-9 |
| `lang_rehearsal.log` | `tests/lang_rehearsal.sh` for cpp, go, rust, python, evm, tron-tvm, jvm, js and the v3 r2 and v4 r2 TON-TVM wallets | d06f3dd | 2026-12-22 13:43:06 to 15:02:35, cores 8-9 |
| `red-v043.txt` | the controls added or changed in this release, run against the code before their fix or with the check patched out | named in the file | 2026-12-20 to 2026-12-22 |

**Result: 192 controls, each OK, none skipped**: 177 from (1) and 15 from (2), each id once. They are v0.4.2's 187
and five new ones: c173_harness_record, c174_signed_binding, c175_fuzz_only_code, c176_deployed_code and
c177_expansion; none of v0.4.2's is gone. c114 found nothing new in the harness root or the caller's directory. The
controls ran with `FV_REQUIRE_LANGS="rust python evm tron-tvm ton-tvm go jvm js"`, `XDG_RUNTIME_DIR` and
`DBUS_SESSION_BUS_ADDRESS` set, so no language control could SKIP. The state-machine rehearsal passed every step (20
OK). In `lang_rehearsal.log` every language reached CLOSED, with the closure naming its language and implementation,
and every language but the TON-TVM wallets (which have no drift task) took its drift implementation to CPP_BUGFIX (18
OK).

**The two parts.** The suite's script ran in (1) with two changes, made by the runner outside the deployment: the block
that calls the TON-TVM controls left out (10 lines, with its comment and its `collect` line), and `ROOT` set to the
deployment. No other control reads that block's output. (2) is that call on its own; its 15 lines are in
`summary.txt` in the form that `run_controls.sh`'s `collect` gives them (the id, the verdict and the detail, in
columns), at the place where that block stands in the script. The state-machine and language rehearsals are from a
short job on the same commit started before the suite, on cores 8-9; on cores 14-15 that job first checked each of the
nine locks with `scripts/spec_lock.sh check` (each a good signature by the pinned fixture-only key, and every trusted file
matching its signed lock) and then ran the controls that read the signed locks (c1, c5d, c114, c119, c121, c122, c125,
c132, c143, c146, c173, c174, c176, and c1_fuzz, c90, c108 and c140 of the fuzz block): all OK. The same controls are
in `summary.txt`. The first attempt of that job on cores 14-15 stopped at its own lock step, with no control run:
the job script expected two spaces in the `SIGNER` line, where `spec_lock.sh` prints one. All nine checks had
passed; the script was corrected and the job run again.

**The verdict lines.** In (1), 152 of the 177 lines come from the `.out` files of the blocks and the controls that
`run_controls.sh` starts as runners of their own (32 files); the other 25 are the controls that `run_controls.sh`
runs itself and reports directly: c1, c2, c3a, c3b, c3c, c4a, c4b, c5a, c5b, c5c, c5d, c20, c31, c114, c115, c117,
c118, c119, c121, c122, c125, c126, c127, c135 and c136. In (2), the 15 lines are `run_ton_controls.sh`'s own output.

`classes-check.txt` (191 OK, 341 NO): every PASS record has a complete classification except the controls whose
subject is a classification or retention error or a skipped classification (c72 (e), c75 (b), (e), (f), c90 (a),
(b), c108, which reads reduced coverage from such a record, c120 (a), c123 (b)-(d) and c124's first run, as in
v0.4.2; c111, whose `classes.py` raises on purpose), c94 (a2) and c150 (a)-(e), whose subject is the Go toolchain pin
or the caller's Go settings, run with `FV_NO_CLASSIFY=1`, case (ad) of c175, whose classify build fails on
purpose, and the fuzz records that c115 (f), c119, c121, c122, c125, c132, c146, c165, c173 and c176 write by
hand (no classes) to test CLOSE and the rehearsal. The other NO lines are ERROR, FAIL, BLOCKED or DRAFT records of the
controls' own refusals and reds.

**The commits.** The suite and the rehearsals ran on d06f3dd. The release head differs from it only in this directory,
in one sentence of `README.md` and in the time limit of the hosted CI job (`.github/workflows/controls.yml`).

**How the runs were made.** Each run was started by a queue on the gate host, a runner script outside this repository
that deploys the commit and starts the suite from `env -i` with an allow-list. The queue starts each job with SIGHUP,
SIGINT and SIGQUIT at their default action (`env --default-signal`); the job's own shell ignores SIGQUIT, as bash does,
so its start lines read `SigIgn:0000000000000004`, and passes the default on to the commands it starts. The controls
that send or rely on these signals (c40, c66, c67, c137, c145, c147, c149, c155) check their own start and print ERROR
if one of them is ignored; each is OK. An unrelated build ran on other physical cores of the host during part of the
run.

**What is changed in the files.** In `summary.txt` and `red-v043.txt` the gate host's FV_ROOT is written as `FV_ROOT`
and the home directory as `<home>`. In `summary.txt` the number of sockets that c171 counts on the host under `/run`
and `/var` is written as `<n>`, the id of the host's docker group (c171, c172) as `<gid>`, and the user id in the
runtime directory of c141 as `<uid>`. Nothing else is changed in the other files; `red-v043.txt` is a selection of
printed lines, trimmed, with notes.

## Controls added and changed in v0.4.3

New: c173 (CLOSE closes only on one clean harness, the same at AUDIT, COUPLE and CLOSE), c174 (the spec owner's
signature over the binding), c175 (code that exists only in the fuzz build, and the oracle's files and the fuzz binary
locked once made), c176 (the receipt says whether a deployed code hash was given) and c177 (names that macros make,
expanded as the fuzz build does and as a release build does). Changed: c172 (the jail's scan judges a line without the
binary lock's own hash); c146 (the TON-TVM pins as a section of the signed coupling pins, and the receipt's line);
c119, c121, c122, c125 and c132, whose hand-written campaign records carry the signed pins' digest, with c122 (i) and
c174 (r) for an ignored corpus file under signed and unsigned pins; c143 (its task closes with a reason where its binding
is not signed); c154 (the run's `kept` directory, empty); c50, c129, c145 and c147 (their Python runs leave no
compiled file in the harness, which c173 now refuses); and the language blocks, whose cases that change a binding on
purpose now run on a copy of the spec without the pin file. `red-v043.txt` gives, for each, the red that shows it fails on the code before its fix, or says that there
is none.

## Commit names in the v0.4.3 files

The v0.4.3 runs were made, and the files above and `red-v043.txt` written, on the commits as they were before the author
address of the release's commits was changed. Each released commit has the same tree as the one it replaces, so the runs
were on the same files. The files keep the recorded ids. This list gives the released commit for each:

| recorded as | released commit |
|---|---|
| 5930aec | f944aa2 |
| e243f4f | 1d4c820 |
| d472d8b | 11f0a02 |
| 59e9998 | 1553a3d |
| f4a675f | 57bf449 |
| 448e558 | ca70e1f |
| 4b45e69 | 92ab266 |
| 1c2a6bb | e8a6b43 |
| 979faa9 | 7c8d80e |
| 546d48f | f8cdf8a |
| 5fa60a7 | e532dfa |
| d06f3dd | 1beb1ca |

## The v0.4.2 run

v0.4.2's `summary.txt`, `classes-check.txt`, `rehearsal.log` and `lang_rehearsal.log` are those of commit 4d72568
(v0.4.2) of this history. `stopcheck.txt`, `two-workers.txt`, `retained-set.txt` and the other files named below are
kept here as v0.4.2 left them; v0.4.3 did not run them again. v0.4.2's description follows.

The v0.4.2 evidence is several runs, each kept as it was printed: one full control suite run on 4a861d3, made in two
parts at the same time, a re-run of one control group on 847c38b, and the rehearsals, the specification check and the
two-worker campaigns named below. Every run was on one gate host (Ubuntu), on a clean deployment (`git archive` and its
`DEPLOYED_MANIFEST.sha256`, no `.git`) with the host's `config/hosts.env` copied in after the manifest, so each run's
harness record reads `"dirty": false` with `"extra": ["config/hosts.env"]`. The two-worker campaigns ran on such a
deployment with three test scripts added (`two-workers.txt`). Runs were on 2 reserved cores, 14-15 or 8-9, as named
below. In the files, the gate host's FV_ROOT is written as `FV_ROOT` and the home directory as `<home>`;
nothing else is changed.

| file | what | commit | run |
|---|---|---|---|
| `summary.txt` | the full suite, merged from three runs: | | |
| | (1) `tests/harness_fv_controls/run_controls.sh` without its call of the TON-TVM controls: 172 controls | 4a861d3 | 2026-12-18 23:40:09 to 2026-12-19 06:44:00, cores 14-15 |
| | (2) `tests/harness_fv_controls/run_ton_controls.sh`: the 15 TON-TVM controls | 4a861d3 | 2026-12-18 23:39:39 to 2026-12-19 06:18:09, cores 8-9 |
| | (3) `tests/harness_fv_controls/run_lang_controls.sh` with `FV_LANG_CONTROLS=tron-tvm`: the 12 TRON-TVM controls, whose lines replace those of (1) | 847c38b | 2026-12-19, 07:17:55 to 07:50:56, cores 8-9 |
| `classes-check.txt` | `tests/harness_fv_controls/classes_check.sh` over every `fuzz.json` of the same three runs, merged the same way | 847c38b's script | 2026-12-19, read only |
| `rehearsal.log` | `tests/state_machine_rehearsal.sh` | 847c38b | 2026-12-19, 08:48:32 to 08:50:42, cores 8-9 |
| `lang_rehearsal.log` | `tests/lang_rehearsal.sh`: first for cpp, go, rust, python, evm, tron-tvm, jvm, js and the v3 r2 and v4 r2 TON-TVM wallets, then again for jvm | e6bc8d7, then 4a861d3 | 2026-12-18, 18:25:00 to 19:44:56; 2026-12-19, 07:14:12 to 07:17:55; cores 8-9 |
| `stopcheck.txt` | each of the 9 locked specs through the gate: SPEC-MUT and SPEC-SAT lines equal to v0.4.1's, the spec lint clean, no CONFIG, NOTHEOREM or SPEC-REPLAY ERROR | 847c38b | 2026-12-19, 08:48:22 to 08:59:46, cores 14-15 |
| `two-workers.txt` | one short campaign with two workers for each language that has no such control | 4a861d3 (see the file) | 2026-12-19, 06:18:10 to 07:14:12, cores 8-9 |
| `retained-set.txt` | four runs of the class-guided retention with one binary, corpus, seed and budget | 3fb12c5 (see the file) | 2026-12-18 |

**Result: 187 controls, each OK, none skipped**; c114 found nothing new in the harness root or the caller's directory.
The controls ran with `FV_REQUIRE_LANGS="rust python evm tron-tvm ton-tvm go jvm js"`, `XDG_RUNTIME_DIR` and
`DBUS_SESSION_BUS_ADDRESS` set (the TRON-TVM group: `FV_REQUIRE_LANGS="tron-tvm"`), so no language control could SKIP.
The state-machine rehearsal passed every step (20 OK). In `lang_rehearsal.log` every language reached CLOSED, with the
closure naming its language and implementation, and every language but the TON-TVM wallets (which have no drift task)
took its drift implementation to CPP_BUGFIX (18 OK, then 2 OK). `stopcheck.txt`: each of the 9 locked specs as in
v0.4.1, the gate PASS, the generator's output for each identical to v0.4.1's. Each of the 9 two-worker campaigns PASSed.

**The two parts.** The suite's script ran in (1) with two changes, made by the runner outside the deployment: the block
that calls the TON-TVM controls left out (10 lines, with its comment and its `collect` line), and `ROOT` set to the
deployment. No other control reads that block's output. (2) is that call on its own. The merged file holds each id that
`run_controls.sh` of the release expects, once.

**The re-run.** In (1), c57_tron_tvm_build_pins was WRONG in case (e): `contract compilation failed: ... No such file
or directory: .../c57/th/tron-solc-0.5.18`. The cause was in the control. Case (e) runs with a TRON-TVM home made of
links, and on the gate host those links led through a second link, which the fuzz jail does not hold, so the run ended
(ERROR) before the check that the case is about. 847c38b makes the links name the resolved files. It changes that line
of `run_lang_controls.sh` and nothing else, so the other results of (1) and those of (2) stand for it. The whole
TRON-TVM group was run again on it: (3). The other 11 controls of the group were OK in both runs.

**The commits.** From e6bc8d7 to 4a861d3 the gate changed only in the Java/Kotlin lane of `fuzz/run_fuzz.sh` (each jail
has its own `/tmp` and working directory), which is why the jvm rehearsal was run again; the rest of that range is
controls and their parser, `CHANGELOG.md` and `docs/LANGUAGES.md`. The release head differs from 847c38b only in this
directory, in `CHANGELOG.md`, `README.md` and `docs/USAGE.md`, and in the hosted CI's files under `.github/`.

**The default implementation directory.** 1b43591, the commit that put the fuzz lanes into one jail, did not bind the
directory of the implementation when a run does not name it with `--impl-dir`; 3fb12c5 has the same code, and 6d453f5
fixed it. On 3fb12c5 the language rehearsal (go, rust, python, evm, tron-tvm, jvm and js, the correct implementation)
and an unfinished run of the suite used that default. Those campaigns ended in ERROR, never in a PASS, and none of
those runs counts here. Every result named above is from a commit with the fix.

`classes-check.txt` (169 OK, 263 NO): every PASS record has a complete classification except the controls whose
subject is a classification or retention error or a skipped classification (c72 (e), c75 (b), (e), (f), c90 (a),
(b), c120 (a), c123 (b)-(d) and c124's first run, as in v0.4.1), c94 (a2) and c150 (a)-(e), whose subject is the Go
toolchain pin or the caller's Go settings, run with `FV_NO_CLASSIFY=1`, and the fuzz records that c115 (f), c119,
c121, c122, c125, c132, c146 and c165 write by hand (no classes) to test CLOSE and the rehearsal. The other NO lines
are ERROR, FAIL, BLOCKED or DRAFT records of the controls' own refusals and reds, the JavaScript controls' among them.

**How the runs were made.** Each run was started by a queue on the gate host, a runner script outside this repository
that deploys the commit and starts each control from `env -i` with an allow-list. The queue's processes had SIGQUIT
ignored (its start lines read `SigIgn:0000000000000004`); the runner sets SIGHUP, SIGINT and SIGQUIT to their defaults
for each control (`env --default-signal`), so no control inherited it.

## The runs before the lints' and the jail's changes

The suite was also run in full on 3f98401, with re-runs of c129, c130, c131, c133, c134 and c15 on 98f0e4c, before the
changes to the lints, the jails and the Lake configuration rule. Its `summary.txt`, `classes-check.txt`, `rehearsal.log`,
`lang_rehearsal.log`, `stopcheck.txt` and their description are those of commit cf225fa of this history.
`run-fixes-2.log`, the runner's log of those re-runs, is kept here: it holds the green of c129, c130, c131, c133 and
c134 on 98f0e4c, and the red of c130 (zb) and (zc) on 33aec1c, which `red-v042.txt` names. The runner cut each result line at 2500 characters.

## The release candidate's runs

The v0.4.2 release candidate (a98fbc8, and 6352f9a before the release history was finalised, see below) was run in
full before the spec-mutation fixes. Its `summary.txt`, `classes-check.txt`, `rehearsal.log`, `lang_rehearsal.log` and
`stopcheck.txt` are those of commit 0449ba0 of this history; the files of its re-runs are kept here:
`summary-js.txt` and `classes-check-js.txt` (the JavaScript block, c166 and c114), `run-fixes.log` (c166 and c113,
with their reds), `run-ssh.log` (c39, c43 to c47, c58, c60, c61 and c141, with `XDG_RUNTIME_DIR` and
`DBUS_SESSION_BUS_ADDRESS` set) and `run-c132-busy.log` (c132 while the suite ran on the other cores), all on
a98fbc8. The notes of `red-v042.txt` on c166, c113 and the ssh controls name these files and that `summary.txt`. Every
control they cover is OK in this release's `summary.txt`.

## Commit names in red-v042.txt

The evidence in `red-v042.txt` was recorded on the commits as they were before the release history was finalised;
run directory names (such as `runs/red-c165-cb13a7b.jAYj`), captured output and comments in older commits keep those
ids. This list gives the released commit for each:

| recorded as | released commit |
|---|---|
| 9fec50a | fec66fb |
| cb13a7b | cfec3a1 |
| 91c805f | 6e902d1 |
| 88880db | a1b703d |
| 1405805 | 63b8d46 |
| 5eb010b | c898420 |
| e01720f | 532e7eb |
| bdf508a | 284bac0 |
| d308388 | 3c38f34 |
| 6352f9a | 5cf8017 |
| d038929 | b64446a |
| cd61807 | 7738b8f |
| 7b7251d | 0d78ab1 |
| b23d821 | 786d4cd |
| 03c73ed | 971616d |
| 578f6e8 | 53678e3 |
| 5fbf4d7 | 22bc561 |
| b3e61a4 | f1a6ed0 |
| c80587a | 8d923b9 |

## The v0.4.1 run

The files named here are those of v0.4.1 (commit c0780fb).

`summary.txt` holds the one-line verdict of each acceptance control, `rehearsal.log` the task
state-machine rehearsal, and `lang_rehearsal.log` the state machine run end to end for every
implementation language and each of the six signed TON-TVM wallet specs. They come from
`tests/harness_fv_controls/run_controls.sh`, `tests/state_machine_rehearsal.sh` and `tests/lang_rehearsal.sh`, run
once on one gate host (Ubuntu, 2 cores reserved: 14-15), with `FV_REQUIRE_LANGS="rust python evm tron-tvm ton-tvm"`,
so every language control ran and none could SKIP. The run took 11 h 19 min (2026-12-07 19:42:22 to 2026-12-08
07:01:51 +04): the control suite 9 h 47 min, of which the TON-TVM block about 6 h 20 min (from the end of the
classification block's output to the end of `ton.out`; the suite logs no time per block), then the rehearsals.

The run was on c1dd7b3, a clean deployment (`git archive` and its `DEPLOYED_MANIFEST.sha256`, no `.git`); the host's
`config/hosts.env` was copied in after the manifest, so the harness record, printed in the run's queue log before and
after the run, reads `"dirty": false` with `"extra": ["config/hosts.env"]` both times (the rehearsal logs' RUN lines
keep only the commit and `dirty`). Before the run, c145 and c147 ran on the same deployment (both OK). The release
head differs from c1dd7b3 only in this directory and in documentation the suite does not read (`CHANGELOG.md`,
`README.md`, `docs/USAGE.md`). Both rehearsal logs start with their run identifier and the harness commit. In
`summary.txt` the gate host's FV_ROOT is written as `FV_ROOT` (6 places); nothing else is changed.

Disk: free space on the harness's filesystem was sampled every 10 s during the run; the peak was 10583 MiB above the
start (4071 samples; `df` on zfs with lz4, so compressed bytes).

`classes-check.txt` is `tests/harness_fv_controls/classes_check.sh` over every `fuzz.json` of the same run (126 OK,
160 NO): every PASS record has a complete classification except the controls whose subject is a classification or
retention error or a skipped classification (c72 (e), c75 (b), (e), (f), c90 (a), (b), and c120 (a), c123 (b)-(d)
and c124's first run, whose subject is the source record or the environment; c124's caller sets
`FV_NO_CLASSIFY=1`, recorded; c111, whose `classes.py` raises on purpose: the verdict stays PASS and the
classification is refused), and the fuzz records that c115 (f), c119, c121, c122, c125, c132 and c146 write by hand
(no classes) to test CLOSE and the rehearsal. The other NO lines are ERROR, FAIL, BLOCKED or DRAFT records of the
controls' own refusals and reds. Against v0.4.0's run (158 NO) the two more are c78 (n) and (o), two DRAFT BLOCKED
records refused at the coupling pins before any build.

Result: 139 controls, 0 misbehaved, 0 skipped (v0.4.0's 138, c147 added; the FunC pin control, the second c86, is now
c148); c114 found nothing new in the harness root or the caller's directory. The state-machine rehearsal passed every
step (20 OK). Every language (cpp, rust, python, evm, tron-tvm) reached CLOSED, with the closure naming its language
and implementation, and its drift implementation reached CPP_BUGFIX; the six TON-TVM wallet specs (v1 r3, v2 r2, v3
r2, v4 r2, v5 r1, highload v3), under their signed locks, each reached CLOSED.

## Controls added and changed in v0.4.1

The reds are in `red-v041.txt`: c145 (d)-(g), (c) and (e), c147 (against the code before the step's process group,
and against this release with only the step's process group ended, where the descendant that left the session
survives), c128's exit code, c143's parser and own-scratch checks, and c78 (n) and (o). c130 (f)'s red runs inside the
control. v0.4.0's run, its reds and its notes follow.

## The v0.4.0 run

v0.4.0's evidence: one run on c663b94, 2026-12-06 06:51:06 to 18:08:41 +04 (11 h 17 min; the control suite 9 h 49
min), 138 controls OK, the six TON-TVM wallet specs CLOSED. Its reds are in `red-v040.txt`.

## Controls added and changed in v0.4.0

The reds are in `red-v040.txt`: c127, c128, c136, c139 to c145, each run against the code without its feature
(mostly the parent of the commit that brought it), with the WRONG line it gave, and the greens of the same control
files. Controls whose red runs inside the control itself, in every suite run, name it in their `summary.txt` line:
c78 (e) and (l), c127 (d), c129, c130 (b), (d) and (f), c133 (a), (d)-(g), c134 and c146. The TON-TVM controls
(c76 to c87, c110, c111) are themselves drift and refusal checks: each wrong wallet must FAIL and each refused input
must be BLOCKED or ERROR. CI has no TON-TVM install and skips them, so this run is their evidence. c135 (the gate's
child environment) came with v0.3.4, c137 and c138 with v0.3.5 (`red-v035.txt`).

The history of the v0.4.0 line was rewritten before this run (commit messages, and three comment lines of
`tests/presign_rehearsal.sh` in the commits that had them; every tree otherwise the same). Some reds ran on
deployments made from the same trees before the rewrite; `red-v040.txt` names them by the rewritten commits and
says where a tree differs.

Eight commit messages of this release name a commit of the line as it was before the rewrite; the messages are not
changed. Read each through this list (the name before the rewrite, then the commit in this history):

| message of | names | read as |
|---|---|---|
| 0ab95c4 | 6886366 | d426340 |
| af84361 | c6b2484 | 5a1c5e7 |
| 2536a18 | 50063cd | 3b258be |
| b9fa502, 5a5c96d | 3f458f3 | 47f670c |
| 25b1ff6, 777c928 | 20c2691 | 49c7e87 |
| 7604bb6 | 760cc40, 2fbfa12 | 9a87265, 0af67fe |

## Commit names in red-v034.txt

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

`clang18-and-red.txt` (from v0.3.4, run on 89838a2; not run again for v0.3.5 or v0.4.0): c89, c112 and c116 on a clang 18 host, as on the hosted runner where v0.3.2's CI failed
(ubuntu:24.04, pinned by digest, workflow A1's packages, no network after the install). Before the recorded current
input the stop was ERROR (fail-closed); with it, c89 and c112 FAIL as on the gate host, and c116 is ERROR for a trap,
an AddressSanitizer, a LeakSanitizer and an UndefinedBehaviorSanitizer stop and the target calling `exit()`. Also c116's
reds on the gate host: the fail-closed rule removed (a trap: PASS), and the earlier narrow stop rule (the other four:
PASS, in `red-v033.txt`).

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

Note on three commit messages of v0.3.5. All three call CI run 46805747279, whose job was cancelled at the 2 h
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
  - c74: a finding that only the retention pass reaches FAILs in each of three runs, with a reproducer that FAILs
    again when it is replayed (the retained set itself can differ between runs: `retained-set.txt`);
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

In `red-v034.txt` and in this README's sections up to v0.3.4, host paths are replaced by `<harness>`,
`<fv_root>` and `<home>`; in the v0.4.0 run's `summary.txt` the FV_ROOT path is written `FV_ROOT`. Hosted CI
runs the gate and C++ controls; the language controls (c15–c29) are verified by runs like this one, on a host with
the toolchains.
