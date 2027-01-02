# Using the harness

Two parts:
- **Adopt it in your project**: install from a clean machine, prove the install, start your own
  project from the example, sign it with your own key, gate and fuzz your C++, and wire up CI.
- **The walk-through**: every state of the pipeline on the shipped fixture.

Tested in two places:
- **Ubuntu 26.04:** the reference gate host.
- **Ubuntu 24.04:** a clean GitHub-hosted runner, by this repository's CI workflow
  (`.github/workflows/controls.yml`). It runs A1 and A2 with these commands, including the
  bwrap AppArmor step, which that runner needs. The suite (language controls SKIP there) is too long for
  one hosted job, so three jobs, each with its own A1, run one part of it each (A2 below). On a slow runner they
  should take about 2 to 3 hours each (reckoned from a run in one job).

## Adopt it in your project

### A1. Prerequisites (one gate machine, x86-64 Linux)

Machine sizes, minimum and recommended, and the optional GPU prover models: `docs/HARDWARE.md`.

| Component | Version | Why |
|---|---|---|
| Ubuntu | 24.04 or 26.04 | reference OS |
| git, curl, jq, bc, python3, zstd | distribution | scripts; zstd unpacks the Lean tarball |
| bubblewrap | distribution (0.9+) | build and audit sandbox |
| clang with libFuzzer, ASan, UBSan; cmake ≥ 3.20 | distribution (clang 18 on 24.04, 21 on 26.04) | differential fuzzer; the gate's stage `spec_code` (`clang++`, `nm`) |
| elan 4.4.0 → Lean 4.36.0 | pinned | toolchain, kernel, comparator, the bundled checkers |
| con-leche at 5ea446d5c79d23ef1f954215d094db2162f1ab6f | built from source | `--compare` stage |
| passwordless `sudo` for the gate account | — | a fresh network namespace for the audit |
| the gate account is not in the `docker` group | — | that group controls the host, and a jail keeps the caller's groups; `id -nG` lists them; otherwise controls c171 and c172 are WRONG |
| a GPU and llama.cpp | optional | the Tier-2 prover; proofs can also come from people or any other tool |

```sh
sudo apt-get update
sudo apt-get install -y git curl jq bc python3 bubblewrap cmake clang zstd
CLANG_MAJOR=$(clang --version | sed -n 's/.*clang version \([0-9]*\).*/\1/p' | head -1)
sudo apt-get install -y "libclang-rt-$CLANG_MAJOR-dev"      # libFuzzer and sanitizer runtimes

# libFuzzer + sanitizers work:
printf 'extern "C" int LLVMFuzzerTestOneInput(const unsigned char*, unsigned long) { return 0; }\n' > /tmp/fz.cc
clang++ -fsanitize=fuzzer,address,undefined /tmp/fz.cc -o /tmp/fz && /tmp/fz -runs=10 2>&1 | tail -1

# Unprivileged bubblewrap works:
bwrap --unshare-all --ro-bind / / --dev /dev --proc /proc true && echo bwrap-ok
```

**If `bwrap` fails**, for example with `setting up uid map: Permission denied` or
`loopback: Failed RTM_NEWADDR: Operation not permitted`, Ubuntu is restricting
unprivileged user namespaces (`kernel.apparmor_restrict_unprivileged_userns = 1`). Ubuntu 26.04
ships an AppArmor profile for bwrap (`bwrap-userns-restrict`); 24.04 does not. Add a profile for
`/usr/bin/bwrap` only, rather than turning the restriction off globally:

```sh
sudo tee /etc/apparmor.d/bwrap > /dev/null <<'EOF'
abi <abi/4.0>,
include <tunables/global>
profile bwrap /usr/bin/bwrap flags=(unconfined) {
  userns,
  include if exists <local/bwrap>
}
EOF
sudo apparmor_parser -r /etc/apparmor.d/bwrap
```

**Lean 4.36.0 and the `--compare` checker**, under `$FV_ROOT`. The default is `~/fv-harness`; set
it in `config/hosts.env` to move it.

elan and Lean come from two release tarballs pinned by sha256 in `config/pins.env`, fetched by
`scripts/fetch_pinned.sh`, which writes nothing unless the download's digest equals the pin (control c144). The two
digests are ours: computed from our own downloads, equal to the digests GitHub lists for the release assets, and the
Lean tarball, extracted, gives the same toolchain tree digest as the gate host's install (`LEAN_TC_RELEASE_TREE_SHA256`,
`scripts/tree_digest.sh`). elan's own `elan-init.sh` is not used: it downloads elan from `releases/latest`, unpinned,
and `elan toolchain install` would download Lean unchecked. Clone the harness first (the first line of A2, which you
then skip in A2), and from that checkout:

```sh
export FV_ROOT=~/fv-harness; mkdir -p "$FV_ROOT/dl/elan" "$FV_ROOT/src"
. config/pins.env
scripts/fetch_pinned.sh "$ELAN_TARBALL_URL" "$ELAN_TARBALL_SHA256" "$FV_ROOT/dl/elan.tar.gz"
scripts/fetch_pinned.sh "$LEAN_TARBALL_URL" "$LEAN_TARBALL_SHA256" "$FV_ROOT/dl/lean-4.36.0-linux.tar.zst"
tar -xzf "$FV_ROOT/dl/elan.tar.gz" -C "$FV_ROOT/dl/elan"
ELAN_HOME="$FV_ROOT/elan" "$FV_ROOT/dl/elan/elan-init" -y --no-modify-path --default-toolchain none
mkdir -p "$LEAN_TC" && tar --zstd -xf "$FV_ROOT/dl/lean-4.36.0-linux.tar.zst" --strip-components=1 -C "$LEAN_TC"
[ "$(scripts/tree_digest.sh "$LEAN_TC")" = "$LEAN_TC_RELEASE_TREE_SHA256" ] && echo lean-tree-ok || echo "STOP: Lean tree differs"
echo "FV_LEAN_TC_TREE_SHA256=$LEAN_TC_RELEASE_TREE_SHA256" >> config/hosts.env   # the gate then BLOCKS another tree
export ELAN_HOME="$FV_ROOT/elan" PATH="$FV_ROOT/elan/bin:$PATH"
"$LEAN_TC/bin/lean" --version
# Lean (version 4.36.0, x86_64-unknown-linux-gnu, commit 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9, Release)

git clone https://github.com/leanprover/con-leche "$FV_ROOT/src/con-leche-master"
git -C "$FV_ROOT/src/con-leche-master" checkout 5ea446d5c79d23ef1f954215d094db2162f1ab6f
(cd "$FV_ROOT/src/con-leche-master" && lake build con-leche)     # uses its lean-toolchain: v4.36.0
```

**Stated limits of this install.** con-leche is pinned by its git commit, a SHA-1 name, not by a sha256 digest. Its
`lake-manifest.json` at that commit lists no packages, so its `lake build` fetches nothing (checked on the gate host:
the build runs with no network). Every `lean-toolchain` file in this repository and con-leche's names exactly
`leanprover/lean4:v4.36.0`, the toolchain installed above; a file that named a missing toolchain would make elan's
proxy download it unchecked, so the gate's toolchain stage (`FV_LEAN_TC_TREE_SHA256`) is what catches any other tree.

**Network namespace.** The gate runs every audit stage in a fresh network namespace:
`sudo -n unshare --net`, then `setpriv` back to the invoking user. Without passwordless sudo, the
`netns` stage is ERROR and no verdict is PASS.

Be aware that a sudoers rule allowing `unshare`/`setpriv` with arbitrary arguments is equivalent
to root. Give it to a **dedicated gate account**, not to the accounts your agents or developers
use; CI runners usually have it already. The gate's guarantees assume the code it audits cannot
write to the gate's own checkout. Keep that checkout owned by the gate account.

On a shared workstation, reserve cores in `config/hosts.env`, e.g. `FV_CPUSET=4-15` and
`FV_JOBS=8`, or start the work under `taskset`. The default for `FV_CPUSET` is the CPUs the calling
process may use (its affinity; the harness measures it as `FV_CPUSET_INHERITED` and never reads
that name from the environment). A `FV_CPUSET` that reaches outside that set, that is not a CPU
list of this host (numbers and `a-b` ranges below `nproc --all`; taskset's stride form `0-10:2`
is not accepted), or that cannot be checked because the affinity cannot be read, is refused
with `CONFIG FAIL`: the capped command is not started (return 125), and `verify_proof.sh`,
`run_fuzz.sh` and `tier2_server.sh start` exit 3 without a verdict. `TIER2_CPUSET` follows the
same rule.

Other exits worth knowing:

- A `formal_task.py` step ended by signal N (TERM, INT, HUP) exits 128+N after it has ended
  the step's processes. A step on a task that does not exist exits 1 ("no task").
- `scripts/pretag_check.sh` exits 0 ready, 1 not ready, 2 when the check itself did not
  complete or checked nothing (no evidence directory, no file in one, a directory it cannot
  list): 2 is never "ready".
- An equivalent mutant (`comparator.json` `mutation.equivalent`) may name a `"proof"`: a theorem
  in the mutation namespace stating `∀ args, mutant args = original args`. With
  `"equivalent_proofs": "required"` in the mutation section every equivalence needs one. The
  proof, like a kill, must be a theorem with permitted axioms only.

### A2. Clone and prove the install

```sh
git clone https://github.com/frstrtr/fv-harness.git ~/fv-harness/harness && cd ~/fv-harness/harness   # $FV_ROOT/harness, not FV_ROOT itself
tests/harness_fv_controls/run_controls.sh
```

The checkout must not be `FV_ROOT` itself, which holds the toolchains, runs, tasks and lock store. The reference
layout is `$FV_ROOT/harness`, the path the agent-side commands in `agent-config/` use.

Expected: each control `OK` or `SKIP` (a language control whose toolchain is absent), then `0 control(s)
misbehaved`, exit 0. The suite starts only with `FV_DISK_START_GB` free (30 GiB by default) on the filesystem of
FV_ROOT, else it prints `disk_guard REFUSED` and exits 3; gate runs need `FV_DISK_FLOOR_GB` (10 GiB). Both are config: on a
smaller host set them in `config/hosts.env` (the hosted CI workflow writes 6 and 2 there; a runner had 8 GiB free). The v0.4.0 suite had 138 top-level controls (v0.3.5 had 106); with every language toolchain, TON-TVM included, one
run on the reference gate host took about 10 h on four cores, most of it the TON-TVM block (about 7 h).
The v0.4.1 suite has 139 top-level controls (c147 added); its evidence run took 11 h 19 min on two cores. The hosted CI (install, the suite with the language controls skipped, and the example) took 87 minutes in one
GitHub-hosted `ubuntu-24.04` job for v0.3.5. For v0.4.8 one job would need about 6.5 hours on a slow runner, more than the
6 hours a hosted job may run (reckoned from a run that was cut after 350 minutes; on a faster runner it took 4 h 49), so since
v0.4.9 it runs the suite in parts.

**The suite in parts.** `run_controls.sh --part NAME [OUTDIR]` runs one of the parts `gate`, `campaigns` and `spec`;
`--parts` prints every control with its part and runs nothing; `--join SUMMARY...` reads the `summary.txt` of the three parts,
says how many controls reported, and fails when one is missing, WRONG or ERROR, or when a part stopped before its end. A
control that stands in no part, or in two, ends every one of these commands, and the whole suite too, before anything runs
(control c192). A part's summary begins with `SUITE PART NAME NOT COUNTABLE as a whole suite`. A `--part` run does not count as
the suite, and the hosted CI is not evidence for a release; how a release's evidence was made is in `tests/harness_fv_controls/evidence/README.md`.

The first controls:
- **c1** (clean proof: every stage PASS, 10^6 fuzz runs);
- **c2–c4** (`sorry`, a custom axiom, `trustCompiler`, `native_decide`, a weakened statement, a
  shadowed definition: FAIL, each at the stages listed in its line);
- **c5a–c5d** (a sandbox write, a tampered challenge, an unsigned re-lock, a key swap: BLOCKED, or
  a loud fingerprint mismatch);
- **c6** (one-unit C++ drift: fuzz FAIL in well under 10 s);
- **c7** (a production leak reported);
- **c8** (a tampered vendored fuzz template: FAIL before the build).

The reference output is in `tests/harness_fv_controls/evidence/summary.txt`. Then run the second
example end to end:

```sh
examples/risk-limit/run.sh     # gate PASS; correct C++ 10^6 runs PASS; buggy C++ FAIL in < 1 s
```

### A3. Start your project from `examples/risk-limit`

Keep the Lean project and the C++ side in **separate** directories. The lock covers every file of
the Lean project except `.lake/` and `spec/solution/`.

```sh
P=formal/my-check                                 # anywhere, e.g. inside your own repository
mkdir -p "$P" && cp -r examples/risk-limit/lean examples/risk-limit/cpp "$P"/
rm -rf "$P/cpp/impl-buggy" "$P/cpp/impl"          # your production code is used in place
```

Then rename and fill in:

| File | Change |
|---|---|
| `lean/lakefile.toml` | `name` (the Lake package, e.g. `my_check`); the library `RiskSpec` → `MyCheckSpec`, with the directory and the imports renamed to match |
| `lean/spec/challenge/<Spec>/Model.lean` | **your reference model**: plain functions over `Nat`/`Int`/structures, no proofs. Mirror the C++ function by function |
| `lean/spec/challenge/Challenge.lean` | **your statements**, each proved by `sorry`: conservation, bounds, widths, invariants under any event sequence |
| `lean/comparator.json` | `theorem_names` = every statement, fully qualified; `permitted_axioms` stays exactly the three |
| `lean/spec/challenge/<Spec>/Oracle.lean` | `@[export your_c_name]` wrappers taking and returning `UInt64` (or a byte codec for structured data), reducing outputs mod 2^64 the way the C++ does |
| `lean/spec/solution/Solution.lean` | the proofs (or a `sorry` skeleton for the provers to fill) |
| `cpp/fuzz/binding.hpp` | `State`, `Op`, `initial_state` (generate **admissible** states only: the ones your hypotheses assume), `make_op`, `oracle_step` (call your exported functions), `impl_step` (call **your production function**), `same`, `print_*`, `warm_up`. `same` must be bit-exact, on plain values; `print_state` must print every field (`docs/LANGUAGES.md`, "What `same` may not decide alone"). Optionally `describe()` (the fields, sizes, divisions and outcome label the edge-case classifier should watch) |
| `cpp/fuzz/classes.hpp` | optional: your domain edge cases, one `FV_CLASS("name", predicate)` each over `before`, `op` and the oracle's `after` (e.g. "order exactly fills the headroom"). Use `fvfuzz::u128` for sums that could pass 2^64 |
| `cpp/fuzz/CMakeLists.txt` | `lean_oracle_library(... PACKAGE <lake package> LEAN_LIB <Spec> INIT_MODULES <Spec>.Oracle)`; `add_diff_fuzzer(<target> ...)` as below |

Point the fuzzer at your production code:

```cmake
add_diff_fuzzer(diff_my_check
  BINDING "${CMAKE_CURRENT_SOURCE_DIR}/binding.hpp"
  ORACLE my_check_oracle
  INCLUDE_DIRS "${IMPL_DIR}"                          # your headers
  SOURCES "${IMPL_DIR}/../src/risk_check.cpp"         # your translation units, if any
  LINK_LIBRARIES my_trading_core)                     # or your libraries
```

Check the draft before anyone signs it:

```sh
scripts/preflight_lake_build.sh "$P/lean"                                # trusted part builds
scripts/synth_sandbox.sh --project "$P/lean" -- lake build Solution    # skeleton type-checks
```

### A4. Your own signing key, lock and pin

The specification owner, a person and not an agent, does this on their own machine, with a key
that never reaches the gate host or any agent host. **Never reuse the FIXTURE-ONLY key.** Its
fingerprint `SHA256:EmXiwEp2…` must never be pinned for a real project.

```sh
ssh-keygen -t ed25519 -C spec-owner -f ~/.ssh/spec_owner_ed25519          # owner's machine; use a passphrase
ssh-keygen -lf ~/.ssh/spec_owner_ed25519.pub                                 # the fingerprint you will state
```

On the gate checkout, write the manifest, have the owner sign it, and record the owner's key and
fingerprint:

```sh
N=my-check
scripts/spec_lock.sh lock "$P/lean" locks/$N.sha256
# owner, on their machine, on a copy of locks/$N.sha256:
#   ssh-keygen -Y sign -f ~/.ssh/spec_owner_ed25519 -n fv-spec-lock $N.sha256   -> $N.sha256.sig
cp <the owner's $N.sha256.sig> locks/
echo "owner@$N namespaces=\"fv-spec-lock\" <contents of spec_owner_ed25519.pub>" > locks/$N.allowed_signers
echo "$N SHA256:<fingerprint as the owner stated it> owner key" >> config/signer_pins.txt
scripts/spec_lock.sh check "$P/lean" locks/$N.sha256                     # match=yes, exit 0
git add locks/$N.* config/signer_pins.txt && git commit -m "lock and pin for $N"   # in your own clone or fork
```

Commit the pin before the first task: CLOSE refuses a harness with uncommitted changes (section 8).

Any later change to a locked file is BLOCKED until the owner signs a new manifest. Read
"Signed SPEC_LOCK and the residual risk" in the README.

### A5. Gate your proofs and fuzz your C++

After a campaign, read `<run>/classify/review_deck.md`. Its **NOT EXERCISED** list shows the edge cases
your generator never produced. A PASS says nothing about those, so widen `initial_state`/`make_op`
or add seeds until the list is empty or each remaining entry is explained.

```sh
scripts/verify_proof.sh --project "$P/lean" --lock locks/$N.sha256 --out runs/gate
#   first line: SPEC-LOCK SIGNER ... match=yes ; exit 0 PASS / 1 FAIL / 2 BLOCKED / 3 ERROR
fuzz/run_fuzz.sh --lean-project "$P/lean" --lock locks/$N.sha256 --cmake-dir "$P/cpp/fuzz" \
  --target diff_my_check --impl-dir <your include dir> --runs 1000000 --corpus "$P/cpp/fuzz/corpus"
#   exit 0 PASS / 1 FAIL (mismatch or sanitizer report; reproducer in the run's artifacts/) / 2 BLOCKED
```

The sanitizers cover your implementation and the harness's buffers, not the Lean oracle's heap
(Lean's runtime uses its own allocator, mimalloc); the oracle side is covered by the gate's kernel
and comparator checks and by control c50 (docs/LANGUAGES.md).

Seed `corpus/` with realistic inputs if you have them. Then plant one deliberate bug in a copy of
your C++ and check that the fuzzer finds it, as `cpp/impl-buggy` does in the example.
`scripts/formal_task.py` drives the same steps as a state machine, with a closure report
(walk-through below).

### A6. CI

This repository's own workflow, `.github/workflows/controls.yml`, runs A1 and A2 with these
commands on clean GitHub-hosted Ubuntu 24.04 runners: three jobs, one for each part of the suite (A2), and a last one that
needs them and checks that every control reported. Use it as a template for the install part.

For your project, run the same two checks on every change to the locked files or to the
production code. Put the owner's fingerprint in the workflow as a **literal**:

```yaml
jobs:
  formal:
    runs-on: ubuntu-24.04
    steps:
      - uses: actions/checkout@v4
      # cache $FV_ROOT (elan, Lean, con-leche) keyed on config/pins.env; install as in A1 on a miss
      - run: scripts/spec_lock.sh check formal/my-check/lean locks/my-check.sha256 --expect-fingerprint SHA256:<owner's>
      - run: scripts/verify_proof.sh --project formal/my-check/lean --lock locks/my-check.sha256 --expect-fingerprint SHA256:<owner's>
      - run: fuzz/run_fuzz.sh --lean-project formal/my-check/lean --lock locks/my-check.sha256 --cmake-dir formal/my-check/cpp/fuzz --target diff_my_check --time 60
```

Hosted runners have passwordless sudo, which the audit's network namespace needs. Their user is in the `docker`
group: this repository's workflow takes it out and runs the suite through `.github/without-docker-group.sh`, which
drops that group for one command. Run the A1 `bwrap`
check as a step: if the runner restricts user namespaces, add the AppArmor profile there as well.
Why the fingerprint literal matters, and what it does not close: `docs/DESIGN-NOTES.md` §2.

**What hosted CI covers.** The repository's workflow (`.github/workflows/controls.yml`) installs
only the C++ toolchain. It runs the gate controls and the C++ fuzz controls (c1–c14, c20, c30).
The language controls c15–c29 (Rust, Python, EVM) report **SKIP** there, because their toolchains
are not installed. Their evidence is a run on a gate host that has all three toolchains
(`tests/harness_fv_controls/evidence/`). They are not CI-verified.

---

# The walk-through

This walk-through takes the shipped fixture through every state, from mapping the code to CI. The
fixture is a ledger transfer with a rounded-down fee: `fixtures/conservation` (Lean) and
`fixtures/conservation_cpp` (the "production" C++ and its fuzz binding). Every command runs on the
gate host from the repository root, after the prerequisites in A1.

```sh
export FV_ROOT=~/fv-harness            # work, task and run directories (config/pins.env)
H=$PWD                                 # this repository
```

## 0. Map the code

Pick a function whose correctness is exact arithmetic or state-transition logic
(`docs/APPLICATIONS.md`). For the fixture:
- **Production code:** `fixtures/conservation_cpp/impl/ledger.hpp`. Its ledger has accounts `a`, `b`
  and a `fee` pool. A transfer moves `x = min(amt, a)` out of `a`, takes a fee of
  `x · min(bps, 10000) / 10000` (rounded down) into the pool, and credits the rest to `b`.
- **The one-sentence invariant:** the total `a + b + fee` is unchanged.

Write down the C++ types (here `uint64_t`, wrapping) and every input range the caller guarantees.

## 1. Write the challenge (`spec/challenge/`)

A Lake project with this layout (see README, "Project contract"):

```text
fixtures/conservation/
  lakefile.toml, lean-toolchain, lake-manifest.json   -- core Lean only
  comparator.json                                     -- theorem names + the three permitted axioms
  spec/challenge/FVSpec/Ledger.lean                   -- the model: plain functions, no proofs
  spec/challenge/FVSpec/Oracle.lean                   -- @[export] wrappers for the fuzzer
  spec/challenge/Challenge.lean                       -- the statements, each proved by `sorry`
  spec/solution/Solution.lean                         -- where proofs go (agent-writable)
```

The statements of the fixture:

```lean
theorem transfer_conserves (l : Ledger) (amt bps : Nat) :
    (transfer l amt bps).total = l.total := by sorry
theorem transfer_source_le (l : Ledger) (amt bps : Nat) :
    (transfer l amt bps).a ≤ l.a := by sorry
```

Rules:
- The challenge imports only Lean core (or a pinned Mathlib).
- The oracle's `@[export]` functions live in `spec/challenge/`, so the oracle is locked with the
  statements.
- `comparator.json` must name exactly `propext`, `Quot.sound` and `Classical.choice` as permitted
  axioms.

## 2. Validate the draft before anyone signs it

```sh
W=$FV_ROOT/work/walkthrough; rm -rf "$W"; cp -r fixtures/conservation "$W"; rm -rf "$W/.lake"
scripts/preflight_lake_build.sh "$W"           # the trusted part builds on its own
scripts/synth_sandbox.sh --project "$W" -- lake build Solution   # a sorry skeleton type-checks
```

Then fuzz the C++ against the **challenge-only** oracle before any proof exists. This finds model
and C++ disagreements early, when they are cheap to fix:

```sh
fuzz/run_fuzz.sh --lean-project "$W" --lock locks/conservation.sha256 \
  --cmake-dir fixtures/conservation_cpp/fuzz --target diff_transfer --time 60 --no-merge
```

For a project whose lock is not signed yet, validate the draft with **`--draft`**. Use an
unsigned manifest kept in a scratch directory, never in `locks/`, and never sign it with the
fixture key:

```sh
scripts/spec_lock.sh lock "$W" "$FV_ROOT/work/draft.sha256"       # unsigned manifest (scratch)
fuzz/run_fuzz.sh --draft --lean-project "$W" --lock "$FV_ROOT/work/draft.sha256" \
  --cmake-dir fixtures/conservation_cpp/fuzz --target diff_transfer --runs 1000000
# fuzz.log line 1 and fuzz.json's first key: "DRAFT (unsigned, not countable)"; verdict "DRAFT PASS"
```

`--draft` checks the content only: the trusted files must equal the manifest, else BLOCKED. The
oracle is still built only from the files the manifest lists. A draft run never counts:
- its verdict is never "PASS";
- it never merges into the persisted corpus;
- `formal_task.py` COUPLE and CLOSE refuse a draft `fuzz.json`;
- a task whose lock is unsigned stops at SPEC_LOCK.

Control c30 checks all of this. After the owner signs (step 3), run COUPLE again through the gate.

### Can the campaign see a wrong rule?

A PASS says that both sides gave the same answers. It does not say that the campaign could have seen a difference. Before
the owner signs a binding, run

```sh
scripts/oracle_mutants.py --lean-project "$W" --cmake-dir fixtures/conservation_cpp/fuzz --target diff_transfer \
  --runs 1000000 --out "$FV_ROOT/work"
```

It takes the mutants of the spec's own mutation module, builds the oracle from the model with one of them in place, and runs
a draft campaign for each. The comparison has to report a mismatch.

| Result | What it says |
|---|---|
| SEEN | the comparison reported a mismatch |
| STOPPED | noticed, but not by the comparison: a campaign ended on an input for another reason, which is printed. One is that `same` calls two states equal that differ: it leaves out a field that the change moves, for example |
| NOT SEEN | not shown by this campaign, with this budget. It does not say that the binding is wrong |
| NOT IN THE ORACLE | no export uses the changed function, or the compiled code is the same with the change |
| EQUIVALENT | the owner lists the mutant in `mutation.equivalent`: nothing was run |
| ERROR | no result, for example because the changed model does not build |

Each input that a changed campaign found is tried once more without the change. If it shows a difference then too, the project itself has a
fault that the first campaign missed: the command says so in a line of its own, keeps the input and ends with 33. A
campaign that ended without leaving an input has nothing to try again; the command says how many there were.

The exit is 30 if every change that reaches the oracle was SEEN, 31 if at least one was NOT SEEN or STOPPED or if no change
reaches the oracle, 32 if the command refused before anything ran, and 33 if there is no complete result or the project
itself has a fault. It is never one of the gate's.

For a NOT SEEN ask, in this order: does the binding compare what the rule changes? Can its input reader make a case where the
rule matters? Is the case rare (more `--runs`, more `--tries`)? Is the changed model the same on every input?

**A binding that calls the oracle and then compares the implementation with itself passes every campaign**, and the C name
check does not see it either. We tried it on this fixture: 6 of 6 changes were NOT SEEN, while the real binding sees 6 of 6.
The command then prints a line of its own: does the binding compare with the oracle at all?

It costs a build and a campaign for each mutant: minutes for a C++ target, many hours for a TVM wallet (`--only` picks some,
and the last line then says how many: `ALL SEEN OF THOSE ASKED FOR (3 of 29 mutants)`).
It gives a report and no verdict, and changes nothing in the project. The line `passed over` counts the places of the model
that no mutant changes (`*`, `/`, most numbers): `ALL SEEN` does not speak about them. The command cannot find a mistake that model and
implementation share, or a rule that the model does not have (control c185).

## 3. Lock and sign (`SPEC_LOCK`)

Before the lock, `scripts/spec_check.sh --project DIR --out RUNS` runs the gate's spec stages on the draft: it shows
which mutants survive and what the gate's spec stages would refuse. It gives no verdict.

Read its line `SPEC-MUT-PASSED-OVER` too: `feeOf:*=1,/=1,number=2` says that this function holds a `*`, a `/` and two numbers
that no mutant changes. If the function computes money or a limit, a theorem has to state its exact amount and its rounding:
nothing else in this stage would notice a wrong one (control c187).

Anyone can write the manifest. Only the specification owner signs it, on their own terminal, with
a key that never reaches an agent host:

```sh
scripts/spec_lock.sh lock fixtures/conservation locks/conservation.sha256
ssh-keygen -Y sign -f ~/.ssh/<owner key> -n fv-spec-lock locks/conservation.sha256   # owner only
ssh-keygen -lf ~/.ssh/<owner key>.pub                                               # owner states this
```

Then record the owner's key and fingerprint:
- `locks/<name>.allowed_signers`: one line, `<principal> namespaces="fv-spec-lock" ssh-ed25519 AAAA…`;
- `config/signer_pins.txt`: `<name> SHA256:<fingerprint as the owner stated it>`.

The shipped fixture is already signed with a labelled FIXTURE-ONLY key, so you can check it as is:

```sh
scripts/spec_lock.sh check fixtures/conservation locks/conservation.sha256
# SIGNER principal=fixture-only@fv-harness fingerprint=SHA256:EmXiwEp2… pinned=SHA256:EmXiwEp2… match=yes
# OK: 10 trusted files match signed lock fd41b28d…
```

If you re-lock the fixture you must re-sign it with your own key, replace its `allowed_signers`,
and pin your key's fingerprint.

## 4. Create the task and decompose (`DECOMPOSE`)

```sh
FT="python3 -I $H/scripts/formal_task.py"
$FT init walk --project "$W" --lock locks/conservation.sha256 \
  --cmake-dir fixtures/conservation_cpp/fuzz --target diff_transfer --fuzz-runs 1000000
$FT spec-lock walk                    # SPEC_LOCK -> DECOMPOSE; records the signer
```

The implementation's language defaults to C++. For the others, name it at `init`; COUPLE then runs
`fuzz/run_fuzz.sh --lang` with it (and `--impl-dir`, when given), and CLOSE refuses a fuzz record of
another language:

```sh
$FT init rl-py --project "$W" --lock locks/risk-limit.sha256 --cmake-dir examples/risk-limit-py/fuzz \
  --target diff_risk --lang python --fuzz-runs 1000000        # also: --lang rust | evm
```

`tests/lang_rehearsal.sh` runs every language through the whole state machine on the examples.

The closure names the implementation in `closure.json` → `source_digests.impl` (`lang`, the directory
the campaign used, and its files' sha256). Closures from v0.2.0 call that map `source_digests.cpp_impl`.

The Tier-1 planner, an agent with the lean-lsp MCP server (`agent-config/`), writes a skeleton into
`spec/solution/`. The skeleton is the main theorems proved from small lemmas, each still `sorry`.
The dry run's skeleton is `tests/dry_run/skeleton/Solution.lean`:

```sh
cp tests/dry_run/skeleton/Solution.lean "$W/spec/solution/"
$FT decompose walk --by "Tier-1 planner"   # -> DISCHARGE; lists the open stubs
```

## 5. Discharge (`DISCHARGE`): Tier 2, with the early wall

Start the Tier-2 endpoints from `config/tier2.env`. The `fast` stage runs on the gate host's GPU;
the `main` stage runs on a remote GPU host, through the relay if needed:

```sh
prover/tier2_server.sh start fast
$FT discharge walk
```

For each open stub, the cascade asks K samples: the `fast` model first, then the `main` model.
Each candidate is spliced under the original statement, linted, compiled, and its axioms checked.
A stub **walls** (back to DECOMPOSE for Tier 1) in two cases:
- after `max_attempts` attempts (default 1 × K = 4);
- at once, when every sample of an attempt failed the same way.

Change the budget per task:

```sh
$FT set walk --budget 8 --max-attempts 2 --same-failure-wall on
```

On a wall, the planner splits the leaf. In the dry run that split was the nonlinear product bound
`x * min bps 10000 ≤ x * 10000`. Then run `decompose` again. The counters are in
`$FV_ROOT/tasks/walk/state.json` (`tier2_stats`).

## 6. Audit (`AUDIT`)

```sh
$FT audit walk          # or: scripts/verify_proof.sh --project "$W" --lock locks/conservation.sha256
```

These stages run, in a fresh network namespace, on a copy of the project:
- `lock`, `lint`, `netns`, `config`;
- `spec_sat`, `spec_mutation`, `spec_code`: the spec's own checks (README, "Gate stages");
- `comparator_native` (six kernels);
- `export`, `comparator_export`;
- `con_leche`, `con_ron`, `con_leche_compare`.

The first line of the output and of `verdict.json` is the signer. A FAIL goes back to DECOMPOSE
with the checker diagnostics, and the synthesis side fixes only `spec/solution/`.

## 7. Couple (`COUPLE`)

```sh
$FT couple walk
```

The oracle is built from the locked files only and linked against the production C++ under
libFuzzer, ASan and UBSan. The persisted corpus is replayed, then a 10^6-run campaign runs. Any
mismatch is a FAIL and opens a C++ bugfix task; the specification is never changed to make the
code pass.

Harness files vendored into the fuzz directory must match the harness at the commit they cite
(`fuzz/check_vendored.sh`).

## 8. Close (`CLOSE`)

```sh
$FT close walk
head -1 $FV_ROOT/tasks/walk/closure.md
# SPEC-LOCK SIGNER: SHA256:EmXiwEp2… (fixture-only@fv-harness; pinned SHA256:EmXiwEp2…, match=yes). …
```

`closure.json` bundles:
- the source digests;
- the gate stages and kernel verdicts;
- the fuzz statistics;
- the Tier-2 counters;
- the full timeline.

**The harness must be clean, and the same, at every step.** AUDIT and COUPLE record the harness before and after they
run (its commit and one digest over its files), and CLOSE compares these records with the harness it runs from. It
refuses the task (ERROR) when:
- a file of the harness differs from its commit, is missing or is a link;
- a file that is not the commit's lies in `config/`, `fuzz/`, `prover/` or `scripts/`, a `__pycache__` left by an
  older version included (delete it). `config/hosts.env` alone may be added there;
- the commit, the files or `config/hosts.env` changed between two steps;
- nothing could be compared: a copy that is neither a git checkout nor a deployment with its manifest
  (`scripts/deploy_manifest.sh`);
- the task's AUDIT or COUPLE ran on a version before this check: run the task again.

AUDIT and COUPLE print a NOTE at their end when the harness is not clean, which CLOSE will refuse. They do not compare the
harness with the one AUDIT used, and the campaign has run by then: check the harness before a long campaign.

**Development.** To take a task through all its steps on a harness you are changing, set `FV_DEV_HARNESS='why'` for
AUDIT, COUPLE and CLOSE. The task records the setting and never ends CLOSED: its CLOSE makes every other check, writes a
bundle that starts with "DEVELOPMENT RUN — NOT COUNTABLE" and ends in state NOT_COUNTABLE.

**The owner's ten-second check:** the fingerprint on the first line must be the one they stated.
`$FT run walk` drives DISCHARGE → CLOSE in one go. `tests/dry_run/run_dry_run.sh` runs the whole
walk-through unattended.

## 9. CI

The CI job runs the lock check with the expected fingerprint as a **literal in the workflow**, then
a short fuzz campaign:

```yaml
- run: scripts/spec_lock.sh check <project> locks/<name>.sha256 --expect-fingerprint SHA256:<owner's>
- run: fuzz/run_fuzz.sh --lean-project <project> --lock locks/<name>.sha256 --cmake-dir <fuzz dir> --target <t> --time 60
```

`docs/DESIGN-NOTES.md` §2 explains why the literal matters and what it does not close.

## Acceptance controls

```sh
tests/harness_fv_controls/run_controls.sh      # 15 controls; exit 0 iff all behave as specified
tests/state_machine_rehearsal.sh               # every state transition, mock Tier-2 endpoint
```

Run them from a clean checkout or deployment: the controls that close a task are WRONG on a harness with uncommitted
changes (section 8).
