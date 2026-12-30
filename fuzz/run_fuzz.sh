#!/bin/bash -p
# First, before any read or function call: bash -p still imports TMOUT (every read without -t then times out at once)
# and FUNCNEST (a function call past that depth aborts the command), and either could cut the environment check short;
# POSIXLY_CORRECT (posix mode) is dropped too.
unset -v TMOUT FUNCNEST POSIXLY_CORRECT; set +o posix
# run_fuzz.sh — differential fuzz campaign (COUPLE stage, Module 5).
#
#   fuzz/run_fuzz.sh --lean-project DIR --lock LOCKFILE --cmake-dir DIR --target NAME [--lang cpp|rust|python|evm|go|jvm|js]
#                    [--impl-dir DIR] [--runs N | --time SECONDS] [--corpus DIR]
#                    [--no-merge] [--out RUNDIR] [--draft] [--cmake-arg -DNAME=VALUE ...]
#
# --cmake-arg -DNAME=VALUE (repeatable), and FV_CMAKE_ARGS (config/hosts.env, whitespace-separated)
#    for site defaults: extra CMake definitions for the project's fuzz directory, e.g. where a host
#    keeps the project's prebuilt dependencies. Each must be ONE -D definition with no whitespace;
#    names the harness owns (CMAKE_*, FV_*, LEAN_*, IMPL_DIR, GO_IMPL_ARCHIVE) are refused, so these can never change
#    the compiler, flags, sanitizers or the oracle. Anything else is ERROR before a build. Every arg is
#    recorded in fuzz.json "cmake_args" with its source (site or command line) and, for each absolute
#    path in its value (";"-separated), the sha256 of the file or of the directory's file manifest.
#
# --draft: validate a DRAFT specification before its owner signs it. --lock is then an UNSIGNED
#    manifest (scripts/spec_lock.sh lock output) and step 1 is a content check only
#    (spec_lock.sh check-content); the oracle is still built only from the files it lists. Nothing a
#    draft run produces is countable: "DRAFT (unsigned, not countable)" is the first line of fuzz.log
#    and the first key of fuzz.json, the verdict reads "DRAFT PASS" / "DRAFT FAIL" / ... (never
#    "PASS"), the persisted corpus is never merged into (implies --no-merge), and the gate's COUPLE
#    and CLOSE (scripts/formal_task.py, which never passes --draft) refuse a draft fuzz.json.
#
# 1. The spec project must match its lock (else BLOCKED). The oracle is built from a copy that
#    holds only the locked files, so it comes from spec/challenge and never from spec/solution.
#    Harness files vendored into the fuzz directory (LeanOracle.cmake, diff_oracle_template.cpp)
#    must equal, below their "Vendored from fv-harness <commit>" header, the harness's copy at
#    that commit (fuzz/VENDORED.sha256), else FAIL before anything is built.
# 2. Configure and build the fuzzer (clang, libFuzzer + ASan + UBSan) against that copy.
#    --lang rust: CMAKE_DIR's CMakeLists.txt builds only <target>_oracle, the oracle as a shared
#    library (lean_oracle_shared); then `cargo fuzz build -a` (ASan, debug assertions and overflow
#    checks ON) builds the cargo-fuzz target <target> in CMAKE_DIR with FV_ORACLE_LIB_DIR pointing at
#    it, FV_IMPL_DIR at --impl-dir and FV_DIFF_RS at the harness's driver (fuzz/rust/fv_diff.rs),
#    which the target must use (fv_diff_main!, no fuzz_target! of its own). RUSTFLAGS forces
#    overflow checks and debug assertions on; a project setting either off (Cargo.toml, any
#    .cargo/config cargo would read) is ERROR. Toolchain: $FV_RUST_HOME (default $FV_ROOT/rust). A second
#    build with `--cfg fv_classify` is the labels-only classify binary (the binding's classes()).
#    --lang evm: a Rust target as above whose implementation is a contract. --impl-dir (default
#    CMAKE_DIR/../contract) holds the Solidity sources; [evm] in CMAKE_DIR/fv.toml names the contract,
#    evmVersion and optimizer settings. solc must be the pinned build ($FV_SOLC, default
#    $FV_ROOT/evm/solc-$FV_SOLC_VERSION, sha256 $FV_SOLC_SHA256), else ERROR. fuzz/evm/compile.py
#    compiles it; the bytecode is embedded through FV_EVM_CREATION/FV_EVM_RUNTIME and run by the
#    harness's EVM (fuzz/evm/fv_evm.rs, FV_EVM_RS). fuzz.json "evm" records the compiler sha256 and
#    version, the settings, and the sha256 of the sources and both bytecodes. If fv.toml sets
#    expect_runtime_sha256 (a deployed contract) and the runtime bytecode differs: BLOCKED. Cargo runs
#    offline and Cargo.lock must not change during the build.
#    --lang python: the same oracle library; the harness's driver fuzz/python/fv_diff.py (Atheris,
#    $FV_PY, default $FV_ROOT/py/venv/bin/python) loads CMAKE_DIR/binding.py and the implementation
#    from --impl-dir; implementation values outside [0, 2^64) FAIL as "domain: ...".
#    --lang tron-tvm: a Python binding (as --lang python, IMPL_MODULE = None) whose implementation is a
#    contract run on java-tron's own TRON-TVM (fuzz/tron-tvm/FvTronTvmDriver.java, client fuzz/tron-tvm/fv_tron_tvm.py),
#    offline in a network namespace (bwrap --unshare-net). java-tron must be the pinned commit with an
#    unmodified tree under $FV_TRON_TVM_HOME (default $FV_ROOT/tron-tvm), the TRON solc the pinned build; [tron-tvm]
#    in fv.toml names the contract (as [evm]). The TRON-TVM's cpu-time limit is off (--debug, as java-tron's
#    own VM tests run). Executor failures are ERROR (exit 87 of the client: driver will not start,
#    refuses the profile, runs without --debug, dies, errs) and never kept as reproducers; deployed
#    code other than the compiler's is BLOCKED (exit 88). A PASS needs the TRON-TVM observed to have run
#    (docs/TRON-TVM-REFERENCE.md). JAVA_TOOL_OPTIONS / _JAVA_OPTIONS / JDK_JAVA_OPTIONS never reach it: the
#    clean re-exec drops them (not on the allowlist), and any that reappears is ERROR.
#    fuzz.json "tron_tvm" records the compiler, java-tron commit, classpath and JDK manifests, driver and
#    client sha256, both bytecodes (and the metadata-stripped runtime), and, as observed in the fuzz
#    processes, the network, the driver's config and the cpu-time limit. OUT_OF_TIME is not covered.
#    --lang go: the implementation directory (default CMAKE_DIR/../impl) is a Go module (go.mod) exporting C functions
#    (cgo //export). The pinned Go toolchain ($FV_GO_HOME, default $FV_ROOT/go-$FV_GO_VERSION; its tree must hash to
#    FV_GO_TREE_SHA256, a fixed pin, before and after the build, and go env must report go$FV_GO_VERSION, else ERROR)
#    builds it as a c-archive with libFuzzer coverage and comparison instrumentation (go build -mod=vendor
#    -buildvcs=false -tags=libfuzzer -buildmode=c-archive -gcflags=all=-d=libfuzzer -trimpath), which the project's
#    CMakeLists.txt links into the C++ comparison loop and its classify build (GO_IMPL_ARCHIVE). Refused before any
#    build (ERROR, fuzz/go/check_sources.py): C/C++/assembly sources and headers and .syso objects in the directory or
#    vendor/, a cgo preamble with more than system #include <...> lines, and a build constraint naming libfuzzer (code
#    the build would not instrument, or would build differently from production). A GO* or CGO_* name exported in the
#    gate's environment (the site file) is ERROR: it would reach the Go runtime of the fuzz processes. The build runs
#    offline in a network namespace, in an environment the script sets whole (env -i): GOPROXY=off, GOTOOLCHAIN=local,
#    GOENV=off (no user go/env file), GOWORK=off (no go.work from any parent directory), GOFLAGS empty, and HOME,
#    GOPATH, GOMODCACHE and GOCACHE in RUN/go, empty at the start; nothing of the caller's or the site's settings or
#    caches reaches it (control c150), and go env must show exactly those settings. Dependencies must be vendored in
#    the implementation directory (vendor/, recorded with its files); nothing is downloaded, and every package the go
#    command would compile (go list -deps, before the build) must lie inside the implementation directory (a replace by
#    a directory elsewhere is ERROR), hold no non-Go files or #cgo flags, and have only cgo files check_sources.py
#    checked; the Go parser's own reading of each preamble (fuzz/go/cgo_preamble.go) must agree. go.mod and go.sum must not change during the build. An archive that defines libFuzzer or sanitizer hooks
#    (LLVMFuzzer*, __libfuzzer_*, __sanitizer_*, __sancov_*, __asan_*, __lsan_*, __msan_*, __tsan_*, __ubsan_*,
#    __dfsan_*), or any C name that is neither the binding's (extern "C" in binding.hpp) nor the cgo runtime's, is ERROR, and so is an nm failure.
#    fuzz.json "go" records the toolchain version and tree digest, the go.mod/go.sum digest, the build command, the Go
#    settings as the go command saw them (go env, in the build's environment), the package directories compiled and
#    the fuzz processes' runtime setting (GOTRACEBACK=single). The archive's own sha256 depends on where the module
#    directory sits, so no record anchors on it: it is only logged, as informational, in fuzz.log.
#    Go integers wrap silently, so an overflow is found as a mismatch, not by the build. A panic the Go code does not
#    recover aborts the fuzz process: FAIL "go panic: ...", a runtime fatal error FAIL "go fatal error: ...", the
#    input kept as crash-* (controls c92, c92b). Code that ends the process itself (os.Exit, log.Fatal) skips
#    libFuzzer's report: in the campaign that is ERROR, and a replay that exits 0 before running every input is ERROR
#    (c92c).
#    --lang jvm (Java, Kotlin): the oracle library as for python; Jazzer runs the harness's loop
#    (fuzz/jvm/fv/FvDiff.java) on the pinned JDK 21, calling the oracle through the harness's JNI bridge
#    (fuzz/jvm/fv_oracle_jni.c) and the project's fv.Binding class ([jvm] binding in fv.toml, its source in
#    CMAKE_DIR). --impl-dir (default CMAKE_DIR/../impl) holds .java sources (javac) and/or .kt sources (the pinned
#    kotlinc). The JDK, Jazzer and kotlinc trees must equal FV_JDK21_TREE_SHA256 / FV_JAZZER_TREE_SHA256 /
#    FV_KOTLINC_TREE_SHA256 (config/pins.env, scripts/tree_digest.sh), else ERROR before anything is compiled.
#    Every JVM process (javac, kotlinc, Jazzer) starts under env -i with only PATH, HOME (RUN/jvm/home),
#    LC_ALL, TMPDIR (RUN/tmp) and the harness's own settings, from RUN/jvm/cwd, offline; javac and kotlinc with
#    RUN/tmp as their /tmp, each jail of the fuzz processes with an empty /tmp and an empty RUN/jvm/cwd of its own,
#    with an explicit class path:
#    CLASSPATH, JAVA_HOME, JAVA_TOOL_OPTIONS, _JAVA_OPTIONS, JAVA_OPTS, JAVACMD, JAVA_FUZZER_CLASSPATH, the KOTLIN_*
#    launcher names and every JAZZER_*, JDK_* and LD_* name never reach one (the clean re-exec drops the caller's; one
#    that a site file sets is ERROR; env -i drops any other). Compiled classes in package fv or com.code_intelligence
#    are ERROR. The compiled classes, the bridge, the oracle and the pinned trees are read-only in the fuzz processes
#    and digested again in verdict() (a change is ERROR). An exception of the binding or of loading the oracle is
#    ERROR (ORACLE ERROR); one of the implementation is a FAIL. fuzz.json "jvm" records the JDK, Jazzer and kotlinc
#    versions and observed trees, the binding, and the sha256 of the compiled implementation, driver and binding
#    classes, the JNI bridge and the JVM flags.
#    --lang js (JavaScript, docs/LANGUAGES.md): the same oracle library, called through the harness's Node-API
#    bridge (fuzz/js/fv_oracle_napi.c, built with clang against the pinned Node's headers); the harness's driver
#    fuzz/js/fv_diff.js runs under Jazzer.js (libFuzzer inside Node) and loads CMAKE_DIR/binding.js and the
#    implementation from --impl-dir; uint64 values are BigInt end to end, a returned value that is not a BigInt in
#    [0, 2^64) FAILs as "domain: ...", an exception the code throws as "js exception: ...". Node.js is pinned by its
#    tree (FV_NODE_TREE_SHA256, config/pins.env; $FV_NODE_HOME, default $FV_ROOT/node-$FV_NODE_VERSION). Jazzer.js is
#    installed per run: `npm ci --offline --ignore-scripts` of the harness's committed fuzz/js/npm/package-lock.json
#    (an integrity for every package) from a per-run copy of the pinned npm cache ($FV_NPM_CACHE, default
#    $FV_ROOT/npm-cache), in a network namespace, into RUN/js/jz; the node_modules tree must equal
#    FV_JAZZERJS_NODE_MODULES_SHA256 and is made read-only; it and the Node.js tree are digested again before the
#    verdict (a change is ERROR). The driver's SETUP / ORACLE ERROR lines count only with its exit 88 (the
#    implementation runs in the same process). Every Node process (npm, the fuzzers, the
#    classification) runs under env -i with HOME=RUN/js/home, so NODE_OPTIONS, NODE_PATH, NODE_EXTRA_CA_CERTS,
#    npm_config_*, a user .npmrc and the global folders ($HOME/.node_modules) never reach it; a node_modules or
#    package.json in any directory above the implementation, the binding, the driver or the Jazzer.js tree (which
#    Node's module search would read) is ERROR before any build (control c152). Labels: classes.js next to
#    binding.js (fuzz/js/fv_sink.js, fuzz/js/fv_classify.js). fuzz.json "js" records Node, the trees and the lock.
#    The run's Node-API bridge, oracle library and two wrappers are read-only for the campaign (chmod a-w, and read-only
#    mounts in every fuzz process, in a PID namespace of its own, with the Lean runtime the oracle loads and the harness's
#    JS drivers); all of them are digested before the campaign and again before the verdict (a change, or a file that
#    cannot be read, is ERROR). Code Jazzer.js would not instrument is refused: a physical implementation or binding path
#    containing "node_modules", any entry inside whose name contains it (other than a vendored node_modules directory),
#    .mjs/.cjs/.ts/.mts/.cts (not .d.ts) and .node files, a package.json with "type": "module"; Node runs with
#    --no-require-module and the preload fuzz/js/fv_esm_guard.js (which refuses a dynamic import() and any ES module
#    outside the Jazzer.js tree), and fv_diff.js checks that the implementation's exported functions carry Jazzer.js's
#    coverage counters.
# 3. Regression replay: every file in the persisted corpus must pass.
# 3b. One more replay, in which the driver compares what the fuzzer would follow in the search: the texts of states whose bytes differ
#    (C++, C, Go, Rust, EVM) or that are no plain values (JVM), the lists of u64_values (Python, JavaScript); again after the campaign
#    for the new inputs (look_behind).
# 4. Campaign: -runs=N (default 1000000) or -max_total_time=SECONDS (CI: 60). The seed is drawn once per
#    campaign from /dev/urandom (fuzz.json "seed"); a single process runs with -seed=SEED, never libFuzzer's
#    clock seed (control c142). A replay with the same seed, -runs and corpus is not guaranteed bit-exact: libFuzzer's
#    feedback can depend on addresses.
#    --jobs N (N >= 2): N independent workers (W = 0..N-1), each with its own -seed, log
#    (RUNDIR/workers/wW.log) and artifact prefix (artifacts/wW-), all reading and adding to the same
#    corpus directories, with FV_FUZZ_WORKER=W in their environment. --runs R means R executions in
#    TOTAL, counted AFTER each process's corpus replay (stat::number_of_executed_units minus the
#    INITED count): each worker runs ceil(R/N) plus its replay; a local worker whose replay was longer
#    than counted runs further batches until its share is done (at most 10), and a PASS needs a
#    post-replay total >= R, else ERROR (not countable). --time T: each worker runs T seconds. Every worker process is
#    one line in RUNDIR/batches.tsv; fuzz/worker/merge.py decides: a process without a numeric exit
#    status, or exit 0 without final stats, is ERROR; any failing worker makes the run FAIL, naming a
#    mismatch first (then the lowest worker), even when another worker is in ERROR; a batch that exited
#    0 or 72 with a failure line in its log is failing too, and a PASS with any saved failing input
#    (an artifact other than a slow unit) is FAIL. --runs and --time must be positive whole numbers.
#    --remote local:K (--lang cpp): K more workers from a hash-pinned BUNDLE, numbered after the local
#    ones: bin/fuzzer (this build), lib/libleanshared.so, the corpus snapshot, fuzz/worker/fv_worker.sh
#    and fv_guard.sh, REQUIRES (the highest GLIBC/GLIBCXX symbol versions the fuzzer needs) and
#    MANIFEST.sha256. The gate refuses (BLOCKED), before any worker starts, a bundle tar with members
#    outside bundle/, and a bundle that is not exactly its manifest (a file not listed, a symbolic
#    link, an out/ directory, a changed file) or not this build's; the worker runner refuses the same
#    on its side, and a host older than REQUIRES, or (ssh) a cgroup that does not enforce the
#    CPUQuota / MemoryMax asked for. After the run the worker re-checks the bundle (a change: BLOCKED);
#    it must exit 0 with a post-check, or the run is ERROR. fuzz.json "remote" records the bundle
#    sha256, the worker's host, cores, glibc, libstdc++ version and sha256, cgroup and its cpu.max /
#    memory.max, every guard PAUSE / RESUME with its reading, and the names of any FV_GUARD_* overrides.
#    --bundle FILE uses a given bundle instead of building one (it must still be this build's);
#    --bundle-out FILE keeps the built one. "local" runs the worker on this host in a separate
#    directory. "ssh:NAME:K" runs it on a worker host: ssh arguments from FV_WORKER_SSH_<NAME>
#    (config/hosts.env), ONE ssh ControlMaster connection for the whole campaign, absolute paths and
#    every remote word quoted; the bundle in FV_WORKER_ROOT_<NAME> (default ~/fv-work)/<run> (0700; the
#    run name must be [A-Za-z0-9._-], checked before anything is built; a random suffix makes it unique
#    per run, and an existing unit of that name is refused); the workers inside
#    `systemd-run --user --scope --unit=<run> -p CPUQuota=... -p MemoryMax=... -p RuntimeMaxSec=...`
#    (FV_WORKER_QUOTA_PCT, default 100 x K; FV_WORKER_MEMMAX, default 32G, at least K x rss_limit_mb +
#    FV_WORKER_MEM_MARGIN_MB [2048] or ERROR; FV_WORKER_MAX_SEC, default 3 x T + 3600 or 48 h) at nice
#    19 and idle I/O priority, with the shared-host guards on (FV_WORKER_GUARDS, default 1). The gate
#    waits at most that cap plus 10 minutes. out/ is copied back over the same connection as a tar the
#    gate unpacks itself (fuzz/worker/unpack_out.py: regular files and directories under out/ only, no
#    links, special files, '..' or repeated names), each batch record must name its own log
#    w<worker>.b<batch>.log, once, and then it is checked exactly as for "local"; whatever happens, the
#    gate's exit stops the scope and removes the remote run directory if this run created them (a
#    clash with another run's never touches that run's), and closes the connection.
#    Guards (fuzz/worker/fv_guard.sh): a PAUSE ENDS the running batch (SIGINT to this campaign's own
#    fuzzers only, checked by executable and start time; libFuzzer exits 72 with its final stats, a
#    batch "paused"); after the RESUME the next batch runs the remaining executions on the shared
#    corpus. No process is ever stopped, so neither libFuzzer's per-input timeout nor
#    -max_total_time sees paused time; exit 72 counts only for a batch the guards ended.
# 5. On PASS, merge new coverage into the persisted corpus (unless --no-merge).
# 6. Edge-case classification, labels only (fuzz/fv_classify.hpp, classify_report.py): a separate
#    replay of the corpus through the oracle alone counts each class (generic boundary classes from
#    the binding's describe(), domain classes from classes.hpp next to the binding), lists the
#    classes never hit as NOT EXERCISED and writes RUNDIR/classify/review_deck.md. On FAIL, the
#    reproducers are classified instead. It never changes the verdict; FV_NO_CLASSIFY=1 skips it.
#
# Limits per project, from [fuzz] in CMAKE_DIR/fv.toml (defaults in brackets), applied to the replay,
# the campaign, the merge and the classification replay:
#   timeout = seconds per input [10]       -> FAIL "HANG: input exceeded N s" (infinite or runaway loops)
#   rss_limit_mb [2048], malloc_limit_mb [= rss_limit_mb] -> FAIL "OOM: ..." (unbounded growth, huge mallocs)
#   report_slow_units = seconds [2]        -> slow inputs are listed in fuzz.json (slow_units), not a failure
# Input length, campaign only (libFuzzer's own defaults when absent):
#   max_len = bytes (a positive whole number)  -> -max_len; the longest input the campaign generates
#   len_control = N (0 or a positive number)   -> -len_control; 0 starts at max_len at once instead of
#                                                 growing from short inputs (structured, multi-case targets)
# They are not applied to the replay, the merge or the classification: -max_len would truncate longer
# corpus inputs there. Both are recorded in fuzz.json .limits (null when absent).
# Leaks (LeakSanitizer, per input and at exit) FAIL as "LEAK: ...". A leak is memory no longer
# reachable; memory that stays reachable while it grows is not a leak, and only the RSS limit stops it.
#
# Exit: 0 PASS, 1 FAIL (mismatch, sanitizer, leak, hang or OOM), 2 BLOCKED, 3 ERROR. Summary: RUNDIR/fuzz.json.
set -uo pipefail
# The caller's environment does not reach the builds or the run: variables such as ASAN_OPTIONS (halt_on_error=0,
# detect_leaks=0), LD_PRELOAD, CC, CFLAGS, CPATH, LIBRARY_PATH, CMAKE_*, RUSTFLAGS, an exported shell function or a
# PATH entry the agent can write (~/.local/bin, ~/.cargo/bin) would change what is built or how it is judged without
# appearing in the record. So the script runs itself again with only the names in fuzz/env-allowlist (FV_*, HOME,
# USER, LOGNAME, TERM), the system PATH and LC_ALL=C.UTF-8 (sorting that
# matters says LC_ALL=C itself). Every toolchain is reached by an absolute path from an FV_* setting (LEAN_TC,
# FV_RUST_HOME, FV_PY, the solc and TRON-TVM pins), never through PATH. fuzz.json .env records the PATH, every FV_*
# value, the resolved toolchain paths and the tool versions; an FV_* value the caller set that config/ would not give
# is an override (.env.overrides), and CLOSE refuses such a record.
FV_CLEAN_PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
# The shebang's -p (privileged mode) makes bash ignore BASH_ENV, ENV, SHELLOPTS and functions in the environment, so
# nothing the caller exports runs before the re-exec; every command below is a builtin or an absolute path. Run the
# script directly (or as /bin/bash -p), never as `bash run_fuzz.sh`. The re-exec is unconditional: the caller's
# process only builds the kept list and runs the script again under env -i (with the internal first argument
# --fv-clean-child); the clean child then checks its own environment with external programs (/usr/bin/env and
# /usr/bin/python3 -I -S), so nothing a shell variable can do to bash's own builtins decides whether it is clean.
FV_SELF_DIR=${BASH_SOURCE[0]%/*}; [ "$FV_SELF_DIR" != "${BASH_SOURCE[0]}" ] || FV_SELF_DIR=.
FV_ALLOW=(); while IFS= read -r l; do case "$l" in ''|'#'*) ;; *) FV_ALLOW+=("$l") ;; esac; done < "$FV_SELF_DIR/env-allowlist"
fv_allowed() { local a; for a in "${FV_ALLOW[@]}"; do case "$a" in *'*') [[ "$1" == "${a%'*'}"* ]] && return 0 ;; *) [ "$1" = "$a" ] && return 0 ;; esac; done; return 1; }
if [ "${1:-}" != --fv-clean-child ]; then
  fv_keep=()
  while IFS= read -r -d '' kv; do fv_allowed "${kv%%=*}" && fv_keep+=("$kv"); done < <(/usr/bin/env -0)
  # An ssh agent's socket is for the ssh worker path only: carried under a private name, unexported in the child.
  [ -z "${SSH_AUTH_SOCK:-}" ] || fv_keep+=("RUN_FUZZ_SSH_AUTH_SOCK=$SSH_AUTH_SOCK")
  # The caller's runtime directory, likewise: only where the ssh worker path puts its control socket.
  [ -z "${XDG_RUNTIME_DIR:-}" ] || fv_keep+=("RUN_FUZZ_XDG_RUNTIME_DIR=$XDG_RUNTIME_DIR")
  exec /usr/bin/env -i "${fv_keep[@]}" PATH="$FV_CLEAN_PATH" LC_ALL=C.UTF-8 /bin/bash -p "$0" --fv-clean-child "$@"
fi
shift
# The check needs /usr/bin/python3 (a listed dependency): without it, ERROR (fail closed), never a skipped check.
[ -x /usr/bin/python3 ] || { echo "run_fuzz.sh: ERROR: /usr/bin/python3 is missing; the environment check needs it" >&2; exit 3; }
# The clean child: every name allowlisted (or bash's own PWD, OLDPWD, SHLVL, _), PATH the system one, LC_ALL=C.UTF-8;
# else ERROR (--fv-clean-child is internal: a caller who passes it with another environment is refused here). An FV_*
# value holding a newline is ERROR too: the comparison with config/ and the record below go line by line, so such a
# value could hide an override and record only its first line. So is an FV_* name outside [A-Z0-9_] (FV_lower,
# FV_A-B): it would reach every child, and the record (names matching ^FV_[A-Z0-9_]*$) could not hold it.
if ! /usr/bin/env -0 | /usr/bin/python3 -I -S -c '
import sys
allow = [l.strip() for l in open(sys.argv[1]) if l.strip() and not l.startswith("#")]
import re
bad = []; nl = []; badname = []; seen = set()
for kv in sys.stdin.buffer.read().split(b"\0"):
    if not kv:
        continue
    n, _, v = kv.decode("utf-8", "surrogateescape").partition("=")
    seen.add(n)
    if n.startswith("FV_") and "\n" in v:
        nl.append(n)
    if n.startswith("FV_") and not re.fullmatch(r"FV_[A-Z0-9_]+", n):
        badname.append(n)
    if n in ("PWD", "OLDPWD", "SHLVL", "_", "RUN_FUZZ_SSH_AUTH_SOCK", "RUN_FUZZ_XDG_RUNTIME_DIR") or any(n.startswith(a[:-1]) if a.endswith("*") else n == a for a in allow):
        continue
    if (n, v) in (("PATH", sys.argv[2]), ("LC_ALL", "C.UTF-8")):
        continue
    bad.append(n)
if nl:
    sys.stderr.write("run_fuzz.sh: ERROR: an FV_* value holds a newline (%s)\n" % " ".join(sorted(nl)))
    sys.exit(1)
if badname:
    sys.stderr.write("run_fuzz.sh: ERROR: %d FV_* name(s) outside [A-Z0-9_]: the record cannot hold them; unset them\n" % len(badname))
    sys.exit(1)
if bad or "LC_ALL" not in seen or "PATH" not in seen:
    sys.stderr.write("run_fuzz.sh: ERROR: the environment is not the clean one (%s)\n"
                     % ("%d name(s) outside the allowlist" % len(bad) if bad else "no PATH or LC_ALL"))
    sys.exit(1)
' "$FV_SELF_DIR/env-allowlist" "$FV_CLEAN_PATH"; then
  exit 3
fi
# The agent socket (if any) leaves the environment at once: no build, campaign or implementation process inherits
# it; only the ssh commands of the worker path get it (fv_ssh).
fv_ssh_sock=${RUN_FUZZ_SSH_AUTH_SOCK:-}; unset RUN_FUZZ_SSH_AUTH_SOCK
fv_xdg_rt=${RUN_FUZZ_XDG_RUNTIME_DIR:-}; unset RUN_FUZZ_XDG_RUNTIME_DIR
fv_ssh() { if [ -n "$fv_ssh_sock" ]; then SSH_AUTH_SOCK="$fv_ssh_sock" /usr/bin/ssh "$@"; else /usr/bin/ssh "$@"; fi; }
# The FV_* variables the caller passed, by name and value (compared with config/ below).
FV_INHERITED=$(/usr/bin/env -0 | tr '\0' '\n' | grep -E '^FV_[A-Z0-9_]*=' || true)
# Controls only (recorded in test_hooks like every FV_TEST_HOOK_*): a directory of tool shims put first on PATH.
if [ -n "${FV_TEST_HOOK_TOOL_DIR:-}" ]; then export PATH="$FV_TEST_HOOK_TOOL_DIR:$PATH"; fi
# The verdict binary contains no classify code (see diff_oracle_template.cpp); these variables only
# matter to the separate classify build, and are cleared so nothing inherited can reach either.
unset FV_CLASSIFY FV_CLASSIFY_RENDER FV_CLASSIFY_TIME_IMPL
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../scripts/lib.sh"

proj=""; lock=""; cmake_dir=""; target=""; impl=""; runs=""; secs=""; corpus=""; merge=1; out=""; lang=cpp; draft=0; jobs=1
remote=""; bundle_in=""; bundle_out=""
cli_cmake_args=()
while [ $# -gt 0 ]; do
  case "$1" in
    --lean-project) proj="$2"; shift 2 ;;
    --lock) lock="$2"; shift 2 ;;
    --cmake-dir) cmake_dir="$2"; shift 2 ;;
    --target) target="$2"; shift 2 ;;
    --impl-dir) impl="$2"; shift 2 ;;
    --lang) lang="$2"; shift 2 ;;
    --runs) runs="$2"; shift 2 ;;
    --time) secs="$2"; shift 2 ;;
    --corpus) corpus="$2"; shift 2 ;;
    --no-merge) merge=0; shift ;;
    --draft) draft=1; shift ;;
    --jobs) jobs="$2"; shift 2 ;;
    --remote) remote="$2"; shift 2 ;;
    --bundle) bundle_in="$2"; shift 2 ;;
    --bundle-out) bundle_out="$2"; shift 2 ;;
    --cmake-arg) cli_cmake_args+=("$2"); shift 2 ;;
    --out) out="$2"; shift 2 ;;
    *) die "unknown argument $1" ;;
  esac
done
[ -d "$proj" ] && [ -f "$lock" ] && [ -d "$cmake_dir" ] && [ -n "$target" ] || die "missing required arguments (see header)"
proj="$(cd "$proj" && pwd -P)"; cmake_dir="$(cd "$cmake_dir" && pwd -P)"   # physical paths: what is built is what is recorded
lock="$(cd "$(dirname "$lock")" && pwd)/$(basename "$lock")"
# What the run used from the host, recorded (the environment itself is the allowlisted one, above).
# What config/ alone gives (the same FV_ROOT), to tell the caller's overrides from the configuration. Exempt: the test
# hooks, the guard settings and FV_NO_CLASSIFY (recorded and judged on their own), CPU, jobs, nice, FV_ROOT, and
# FV_REQUIRE_LANGS (a requirement of the control runner). FV_REHEARSAL_* is exempt only inside a pre-sign rehearsal
# (FV_TEST_HOOK_REHEARSAL_KEY set: the run is recorded as a rehearsal and never countable; formal_task.py reads them at
# CLOSE); in any other run it is a recorded override, which CLOSE refuses.
FV_CFG_VIEW=$(/usr/bin/env -i HOME="$HOME" FV_ROOT="$FV_ROOT" PATH="$FV_CLEAN_PATH" /bin/bash -p -c \
  '. "$1"; for v in $(compgen -v | grep -E "^FV_[A-Z0-9_]*$"); do printf "%s=%s\n" "$v" "${!v}"; done' _ "$FV_HARNESS_DIR/config/pins.env")
FV_OVERRIDES=$(while IFS= read -r kv; do
    [ -n "$kv" ] || continue; n=${kv%%=*}
    case "$n" in FV_TEST_HOOK_*|FV_GUARD*|FV_RETAIN_GUARD_S|FV_NO_CLASSIFY|FV_CPUSET|FV_JOBS|FV_NICE|FV_ROOT|FV_REQUIRE_LANGS) continue ;; esac
    case "$n" in FV_REHEARSAL_*) [ -n "${FV_TEST_HOOK_REHEARSAL_KEY+x}" ] && continue ;; esac
    grep -qxF -- "$kv" <<< "$FV_CFG_VIEW" || echo "$n"
  done <<< "$FV_INHERITED" | LC_ALL=C sort -u | tr '\n' ' ')
ENV_JSON=$(jq -nc --arg path "$PATH" --arg fv "$(compgen -v | grep -E '^FV_[A-Z0-9_]*$' | LC_ALL=C sort | tr '\n' ' ')" \
  --arg vals "$(for v in $(compgen -v | grep -E '^FV_[A-Z0-9_]*$' | grep -vxE 'FV_(CFG_VIEW|INHERITED|OVERRIDES|ALLOW)'); do printf '%s=%s\n' "$v" "${!v}"; done)" \
  --arg ovr "$FV_OVERRIDES" --arg ssh "${fv_ssh_sock:+set}" --arg leantc "$LEAN_TC" \
  --arg clang "$(clang --version 2>/dev/null | head -1)" --arg cmake "$(cmake --version 2>/dev/null | head -1)" \
  --arg py3 "$(python3 --version 2>&1)" --arg lean "$("$LEAN_TC/bin/lean" --version 2>/dev/null)" \
  '{path: $path, fv_variables: ($fv | split(" ") | map(select(. != ""))),
    values: ($vals | split("\n") | map(select(. != "") | capture("^(?<k>[^=]*)=(?<v>.*)$")) | map({(.k): .v}) | add // {}),
    overrides: ($ovr | split(" ") | map(select(. != ""))), ssh_agent: ($ssh == "set"),
    paths: {lean_tc: $leantc},
    tools: {clang: $clang, cmake: $cmake, python3: $py3, lean: $lean}}')
env_tool() { ENV_JSON=$(jq -c --arg k "$1" --arg v "$2" '.tools[$k] = $v' <<< "$ENV_JSON"); }  # env_tool NAME VERSION
env_path() { ENV_JSON=$(jq -c --arg k "$1" --arg v "$2" '.paths[$k] = $v' <<< "$ENV_JSON"); }  # env_path NAME PATH
env_tree() { # env_tree NAME DIR PIN: a toolchain tree's digest (scripts/tree_digest.sh) into fuzz.json .env.trees;
  # with a host pin (config/hosts.env), a tree that differs is ERROR before anything is built
  local got m
  got=$("$HERE/../scripts/tree_digest.sh" "$2" 2>&1) || verdict 3 ERROR "the $1 toolchain tree $2 cannot be read: $got"
  m=$( [ -z "$3" ] && echo unpinned || { [ "$got" = "$3" ] && echo yes || echo no; })
  ENV_JSON=$(jq -c --arg k "$1" --arg p "$2" --arg g "$got" --arg w "$3" --arg m "$m" \
    '.trees[$k] = {path: $p, sha256: $g, pinned: (if $w == "" then null else $w end), match: $m}' <<< "$ENV_JSON")
  [ "$m" != no ] || verdict 3 ERROR "the $1 toolchain tree $2 has digest $got, not the host's pin $3"
}
[ -n "$runs" ] || [ -n "$secs" ] || runs=1000000
[[ "$jobs" =~ ^[1-9][0-9]*$ ]] || die "--jobs must be a positive whole number"
[ -z "$runs" ] || { [[ "$runs" =~ ^[1-9][0-9]{0,9}$ ]] && [ "$runs" -le 2147483647 ]; } || die "--runs must be a positive whole number below 2^31 (got '$runs')"
[ -z "$secs" ] || { [[ "$secs" =~ ^[1-9][0-9]{0,9}$ ]] && [ "$secs" -le 2147483647 ]; } || die "--time must be a positive whole number of seconds below 2^31 (got '$secs')"
rk=0; rname=""
if [ -n "$remote" ]; then
  if [[ "$remote" =~ ^local:([1-9][0-9]*)$ ]]; then rk=${BASH_REMATCH[1]}
  elif [[ "$remote" =~ ^ssh:([A-Za-z0-9_]+):([1-9][0-9]*)$ ]]; then rname=${BASH_REMATCH[1]}; rk=${BASH_REMATCH[2]}
  else die "--remote must be local:K or ssh:NAME:K"; fi
fi
corpus="${corpus:-$cmake_dir/corpus}"; mkdir -p "$corpus"; corpus="$(cd "$corpus" && pwd -P)"
cfg() { # cfg KEY DEFAULT -> [fuzz] KEY from CMAKE_DIR/fv.toml, or DEFAULT
  python3 -I -c 'import sys, tomllib
try: print(tomllib.load(open(sys.argv[1], "rb")).get("fuzz", {}).get(sys.argv[2], sys.argv[3]))
except OSError: print(sys.argv[3])' "$cmake_dir/fv.toml" "$1" "$2"
}
T_OUT=$(cfg timeout 10); RSS_MB=$(cfg rss_limit_mb 2048); MAL_MB=$(cfg malloc_limit_mb "$RSS_MB"); SLOW_S=$(cfg report_slow_units 2)
BAD_LIMIT=""  # 0 means "no limit" to libFuzzer, so it would silently switch HANG/OOM off: refused
for kv in "timeout=$T_OUT" "rss_limit_mb=$RSS_MB" "malloc_limit_mb=$MAL_MB" "report_slow_units=$SLOW_S"; do
  [[ "${kv#*=}" =~ ^[1-9][0-9]*$ ]] || BAD_LIMIT+="${kv} "
done
MAX_LEN=$(cfg max_len ""); LEN_CTL=$(cfg len_control "")
[ -z "$MAX_LEN" ] || [[ "$MAX_LEN" =~ ^[1-9][0-9]*$ ]] || BAD_LIMIT+="max_len=$MAX_LEN "
[ -z "$LEN_CTL" ] || [[ "$LEN_CTL" =~ ^(0|[1-9][0-9]*)$ ]] || BAD_LIMIT+="len_control=$LEN_CTL "
[ -z "$BAD_LIMIT" ] || { T_OUT=0; RSS_MB=0; MAL_MB=0; SLOW_S=0; MAX_LEN=""; LEN_CTL=""; }
LENS=(); [ -n "$MAX_LEN" ] && LENS+=(-max_len="$MAX_LEN"); [ -n "$LEN_CTL" ] && LENS+=(-len_control="$LEN_CTL")
LIMITS=(-timeout="$T_OUT" -rss_limit_mb="$RSS_MB" -malloc_limit_mb="$MAL_MB" -report_slow_units="$SLOW_S")
# Class-guided retention (step 4b): an execution budget and a fixed seed (libFuzzer's -seed=0 would be random).
RETAIN_RUNS=$(cfg retain_runs 200000); RETAIN_SEED=$(cfg retain_seed 1); BAD_RETAIN=""
[[ "$RETAIN_RUNS" =~ ^(0|[1-9][0-9]{0,9})$ ]] && [ "$RETAIN_RUNS" -lt 2147483648 ] || BAD_RETAIN+="retain_runs=$RETAIN_RUNS "
[[ "$RETAIN_SEED" =~ ^[1-9][0-9]{0,9}$ ]] && [ "$RETAIN_SEED" -lt 4294967296 ] || BAD_RETAIN+="retain_seed=$RETAIN_SEED "
[ -z "$BAD_RETAIN" ] || { RETAIN_RUNS=0; RETAIN_SEED=1; }
RETAIN_JSON=null
# Test hooks (FV_TEST_HOOK_*): for controls only. Each one set is recorded in fuzz.json (test_hooks), and CLOSE
# refuses such a run. Unset, no hook changes anything: every hook below is a no-op unless its variable is set.
#   FV_TEST_HOOK_RETAIN_NO_ARTIFACT=1  the retention generation's artifact directory is not writable and the classify
#     build does not record its current input, so a stop leaves nothing behind
#   FV_TEST_HOOK_REPLAY_STATUS=retention|merge  (--lang tron-tvm) after that replay, append one forged "ready"
#     observation (a driver that saw an interface other than lo), as a driver started in that replay would write
#     it; the driver checks that follow that replay must then refuse the run.
#   FV_TEST_HOOK_ORACLE_EDIT=REL  right after the lock check, append a line to the project's locked file REL (a regular
#     file, else ERROR; whether it lies inside the project is not checked): a writer between the check and the oracle
#     copy, which must be BLOCKED.
#   FV_TEST_HOOK_WORKER_STOP_AT_START=1  (fuzz/worker/fv_worker.sh, read from the worker's own environment) guard.stop
#     appears right after a batch started; the worker ends BLOCKED. A worker's hooks are listed in its worker-env.json and
#     recorded here as "worker:NAME".
#   FV_TEST_HOOK_SRC_EDIT=REL  after the build, append an empty line to the implementation file REL (a regular file
#     inside the implementation directory, else ERROR), so the re-check before the verdict must see the change.
#   FV_TEST_HOOK_JS_TREE_EDIT=REL  (--lang js) after the last process that loads the run's Jazzer.js tree (the
#     classification), append an empty line to its file REL (a regular file inside RUN/js/jz/node_modules, else ERROR),
#     so the tree's re-digest before the verdict must see the change.
#   FV_TEST_HOOK_JS_RUN_EDIT=1  (--lang js) at the same point, append an empty line to the run's Node-API bridge, oracle
#     library and both wrappers (never the Lean runtime or the harness's drivers), so their re-digest before the verdict
#     must see the change.
#   FV_TEST_HOOK_JS_DIGEST_UNREADABLE=1  (--lang js) just before the start digests, make the run's classify wrapper
#     unreadable, so the start digest must be ERROR.
# Shell variables, not only the environment: one set in config/hosts.env without export acts all the same.
TEST_HOOKS_JSON=$(compgen -v | grep -E '^FV_TEST_HOOK_[A-Z0-9_]*$' | grep -vx FV_TEST_HOOK_REHEARSAL_KEY | LC_ALL=C sort | jq -Rsc 'split("\n") | map(select(. != ""))')
# The pre-sign rehearsal's identifier (as in verify_proof.sh): recorded as fuzz.json "rehearsal", not in test_hooks.
REHEARSAL_ID=""
if [ -n "${FV_TEST_HOOK_REHEARSAL_KEY+x}" ]; then
  [[ "$FV_TEST_HOOK_REHEARSAL_KEY" =~ ^[A-Za-z0-9._-]{8,64}$ ]] || { echo "ERROR: FV_TEST_HOOK_REHEARSAL_KEY is not an identifier of 8-64 [A-Za-z0-9._-]" >&2; exit 3; }
  REHEARSAL_ID=$FV_TEST_HOOK_REHEARSAL_KEY
fi
test_hook_replay_status() { # test_hook_replay_status PHASE
  [ "$lang" = tron-tvm ] && [ -n "${FV_TEST_HOOK_REPLAY_STATUS:-}" ] && [ "$FV_TEST_HOOK_REPLAY_STATUS" = "$1" ] || return 0
  jq -nc --arg c "$(jq -r -s '[.[] | select(.event == "ready") | .config][0] // ""' "$RUN/tron-tvm/status.jsonl" 2>/dev/null)" \
    '{event: "ready", pid: 0, driver: "ready (test hook)", config: $c, net_ifaces: ["lo", "test0"], test_hook: true}' >> "$RUN/tron-tvm/status.jsonl"
}
RUN="${out:-$FV_ROOT/runs/fuzz-$target-$(date +%Y%m%dT%H%M%S)-$$}"
mkdir -p "$RUN"; RUN="$(cd "$RUN" && pwd)"
# One gate per run directory, for the gate's whole lifetime: a second run on the same --out would delete
# this run's artifacts, truncate its batch list and overwrite its logs.
exec 9> "$RUN/.lock"
flock -n 9 || die "another run holds $RUN (its .lock): use another --out"
# A reused --out never shows an earlier run's record or logs.
rm -f "$RUN/fuzz.json" "$RUN/fuzz.json.tmp" "$RUN/campaign.log" "$RUN/merge.log" "$RUN/replay.log" "$RUN/merge.json" "$RUN"/look-*.log "$RUN"/look-*.log.look "$RUN/look-inputs.txt"
# Interrupted, the gate takes its local fuzz processes and workers with it, each with its whole process
# tree (the remote side: remote_cleanup).
kill_tree() { local c; for c in $(pgrep -P "$1" 2>/dev/null); do kill_tree "$c"; done; kill "$1" 2>/dev/null; }
# --lang js: the run's own files made read-only for the campaign (its Jazzer.js tree, bridge, oracle and wrappers),
# writable again after it (verdict(), and the EXIT trap when the run is interrupted), so the run directory can be
# removed. Each is restored by its own stored path, only while it is no symbolic link and resolves inside the run
# directory: a link put in its place (or in place of a directory above it) never gets its target chmodded. SIGKILL
# skips the trap: chmod -R u+w such a run directory before removing it.
JS_RW=()
JVM_RW=()   # --lang jvm: the run's own files made read-only for the campaign; writable again after it (verdict, EXIT)
js_restore() { local p rp; rp=$(realpath -- "$RUN" 2>/dev/null) || return 0
  for p in ${JS_RW[@]+"${JS_RW[@]}"}; do
    [ -e "$p" ] && [ ! -L "$p" ] || continue
    case "$(realpath -- "$p" 2>/dev/null)/" in "$rp"/?*) chmod -R u+w -- "$p" 2>/dev/null ;; esac
  done; }
kill_local() { local p; for p in $(jobs -pr); do kill_tree "$p"; done; js_restore
  # --lang jvm: the run's compiled classes, bridge and oracle are read-only during the campaign; an interrupted run
  # makes them writable again, as verdict() does, so the run directory stays removable (the pinned toolchain trees stay
  # read-only, as installed). SIGKILL leaves them read-only: chmod -R u+w the run directory before removing it.
  [ ${#JVM_RW[@]} -eq 0 ] || chmod -R u+w -- "${JVM_RW[@]}" 2>/dev/null; }
trap kill_local EXIT; trap 'exit 130' INT TERM HUP
# The campaign's temporary files (libFuzzer's merge control file, which lists the corpus paths; the builds', Lake's)
# go to the run's own directory, never the host's /tmp: a fresh mode-700 RUN/tmp, exported as TMPDIR to every child
# (v0.3.5 and earlier: COUPLE's children used the host /tmp). Recorded in fuzz.json .env.tmpdir (control c139).
rm -rf -- "$RUN/tmp" && mkdir -m 700 -- "$RUN/tmp" && [ ! -L "$RUN/tmp" ] || die "cannot create $RUN/tmp"
export TMPDIR="$RUN/tmp"
# The jail of every command that builds or runs code under test (scripts/lib.sh offjail_args; control c172): writable
# only the run's directory and the corpus; read-only the harness, the Lean toolchain (ELAN_HOME), the project, the
# CMake directory, the implementation and the pinned trees a lane may use (each at its configured place or its
# default under FV_ROOT); not the rest of FV_ROOT (other tasks and runs, keys, private trees); /home, /root, /run,
# /var and /tmp masked.
fv_jail_abs() { local p o=""; for p in "$@"; do [ -n "$p" ] || continue; p=$(realpath -s -m -- "$p" 2>/dev/null) || continue; o+="${o:+:}$p"; done; printf '%s' "$o"; }
# fv_jail_opt VAR DEFAULT: the path VAR names, or DEFAULT when VAR is unset, if that path exists. A toolchain this host
# does not have is not bound: its lane names the missing path itself (controls c20, c29, c57 set missing ones). Every
# path of the list exists when it is made, so a bind that fails later is an error of the jail (lib.sh offjail_bind),
# never a path left out without a word.
fv_jail_opt() { fv_jail_if "${!1:-$2}"; }
fv_jail_if() { if [ -n "$1" ] && [ -e "$1" ]; then printf '%s' "$1"; fi; }
# fv_jail_py VAR DEFAULT: a Python interpreter's venv (the directory that holds pyvenv.cfg) and its base installation
# (pyvenv.cfg's `home`, one level up), or the interpreter itself; colon-separated, for fv_jail_abs.
fv_jail_py() { local py v h; py=$(fv_jail_opt "$1" "$2"); [ -n "$py" ] || return 0; v=$(dirname -- "$(dirname -- "$py")")
  if [ -f "$v/pyvenv.cfg" ]; then h=$(sed -n 's/^home *= *//p' "$v/pyvenv.cfg" | head -1); h=$(fv_jail_if "${h:+$(dirname -- "$h")}")
    printf '%s' "$v${h:+:$h}"
  else printf '%s' "$py"; fi; }
fv_jail_real() { [ -z "$1" ] || realpath -e -- "$1" 2>/dev/null || :; }   # the file a path names, links resolved, or nothing
# fv_jail_given WHAT PATH: a file or directory this run was given (the implementation, an absolute path in a CMake
# definition): bound at its physical path. One that is or holds a masked tree, the caller's home or FV_ROOT would open
# it to the code under test: refused by name below, as is a path with ":" (it separates the paths of the jail's lists).
# A path written through a link is bound under that name too, since the build gets it as written; not inside a
# directory that is bound anyway (the link is seen there, and bwrap cannot mount on a link).
JAIL_GIVEN=(); jailbad=""
fv_jail_given() { local r t w; r=$(fv_jail_real "$2"); { [ -f "$r" ] || [ -d "$r" ]; } || return 0
  case "$r$2" in *:*) jailbad+="${jailbad:+; }$1 $2 has a ':' in its path, which the fuzz jail cannot bind"; return 0 ;; esac
  for t in /home /root /run /var /tmp "$(realpath -m -- "${HOME:-/home}")" "$(realpath -m -- "$FV_ROOT")"; do
    # the slash inside the quotes: for r = / an empty quoted expansion followed by /* matches nothing (bash 5.2)
    case "$t/" in "${r%/}/"*) jailbad+="${jailbad:+; }$1 $2 $([ "$t" = "$r" ] && echo is || echo holds) $t, which is not given to the code under test: name the directory the build needs, not one above it"; return 0 ;; esac
  done
  JAIL_GIVEN+=("$r"); w=$(realpath -s -m -- "$2"); [ "$w" != "$r" ] || return 0
  for t in "$(realpath -m -- "$FV_HARNESS_DIR")" "$proj" "$cmake_dir" "${JAIL_GIVEN[@]}"; do case "$w" in "${t%/}/"*) return 0 ;; esac; done
  JAIL_GIVEN+=("$w"); }
# The implementation: --impl-dir, or the default beside the CMake directory (a missing one is an ERROR below, by name).
case "$lang" in evm|tron-tvm|ton-tvm) SRC_IMPL_DIR="${impl:-$cmake_dir/../contract}" ;; *) SRC_IMPL_DIR="${impl:-$cmake_dir/../impl}" ;; esac
# Resolved once, here, to its physical path: the jail, every build below and the source record use this value (a verdict
# given before the sources are read records the path as given, or "default").
if jd=$(CDPATH="" cd -- "$SRC_IMPL_DIR" 2> /dev/null && pwd -P); then SRC_IMPL_DIR="$jd"; fi
fv_jail_given "the implementation directory" "$SRC_IMPL_DIR"
read -r -a jargs <<< "${FV_CMAKE_ARGS:-}"   # the CMake definitions, as the build reads them (site, then command line)
for ja in "${jargs[@]}" "${cli_cmake_args[@]}"; do
  IFS=';' read -r -a jparts <<< "${ja#*=}"
  for jp in "${jparts[@]}"; do case "$jp" in /*) fv_jail_given "the path in the CMake definition ${ja%%=*}" "$jp" ;; esac; done
done
FV_JAIL_RW=$(fv_jail_abs "$RUN" "$corpus")
IFS=: read -r -a JPY <<< "$(fv_jail_py FV_PY "$FV_ROOT/py/venv/bin/python"):$(fv_jail_py FV_TON_PY "$FV_ROOT/ton/venv/bin/python")"
FV_JAIL_RO=$(fv_jail_abs "$FV_HARNESS_DIR" "$HERE" "$proj" "$cmake_dir" "$(fv_jail_if "${ELAN_HOME:-}")" "$(fv_jail_if "$LEAN_TC")" \
  "${JAIL_GIVEN[@]}" \
  "$(fv_jail_opt FV_GO_HOME "$FV_ROOT/go-${FV_GO_VERSION:-}")" "$(fv_jail_opt FV_RUST_HOME "$FV_ROOT/rust")" \
  "$(fv_jail_opt FV_TRON_TVM_HOME "$FV_ROOT/tron-tvm")" "$(fv_jail_opt FV_TON_TVM_HOME "$FV_ROOT/ton")" \
  "$(fv_jail_opt FV_TON_TVM_SRC_CACHE "$FV_ROOT/ton/src-cache")" "$(fv_jail_opt FV_JDK21_HOME "$FV_ROOT/jdk-${FV_JDK21_VERSION:-}")" \
  "$(fv_jail_opt FV_JAZZER_HOME "$FV_ROOT/jazzer-${FV_JAZZER_VERSION:-}")" \
  "$(fv_jail_opt FV_KOTLINC_HOME "$FV_ROOT/kotlinc-${FV_KOTLINC_VERSION:-}")" \
  "$(fv_jail_opt FV_NODE_HOME "$FV_ROOT/node-${FV_NODE_VERSION:-}")" "$(fv_jail_opt FV_NPM_CACHE "$FV_ROOT/npm-cache")" \
  "$(fv_jail_if "$FV_ROOT/evm")" "$(fv_jail_if "${FV_SOLC:-}")" "$(fv_jail_if "${FV_TRON_SOLC:-}")" \
  "$(fv_jail_real "${FV_SOLC:-$FV_ROOT/evm/solc-${FV_SOLC_VERSION:-}}")" \
  "$(fv_jail_real "${FV_TRON_SOLC:-${FV_TRON_TVM_HOME:-$FV_ROOT/tron-tvm}/tron-solc-${FV_TRON_SOLC_VERSION:-}}")" \
  "$(fv_jail_if "$FV_ROOT/py")" "${JPY[@]}" "$(fv_jail_if "${FV_BUILD_SYSROOT:-}")" "$(fv_jail_if "${FV_TEST_HOOK_TOOL_DIR:-}")")
# RUN/kept: what the configure step wrote and later steps read (the compile commands, CMake's list of the files it read,
# the fuzz target's link line), copied there outside the jail; read-only in every jail, so the build cannot change it.
rm -rf -- "${RUN:?}/kept" "$RUN/link"; mkdir -- "$RUN/kept" || verdict 3 ERROR "cannot make $RUN/kept"
FV_JAIL_RO_LAST="$RUN/kept"
export FV_JAIL_RO FV_JAIL_RW FV_JAIL_RO_LAST
ENV_JSON=$(jq -c --arg t "$TMPDIR" '.tmpdir = $t' <<< "$ENV_JSON")
# The CPUs: the set this run inherited and the set it uses (FV_CPUSET must lie within the inherited one).
ENV_JSON=$(jq -c --arg i "$FV_CPUSET_INHERITED" --arg u "$FV_CPUSET" '.cpuset = {inherited: $i, used: $u}' <<< "$ENV_JSON")
cpuw=$(cpuset_why)
if [ -n "$cpuw" ]; then   # before anything is built; verdict() is defined further down, so fuzz.json is written here
  jq -n --arg d "CONFIG FAIL: $cpuw" --argjson env "$ENV_JSON" '{verdict: "ERROR", exit: 3, detail: $d, env: $env}' > "$RUN/fuzz.json"
  echo "ERROR: CONFIG FAIL: $cpuw" >&2; exit 3
fi
jailw=$( (offjail_args) 2>&1 > /dev/null ) || jailw="${jailw:-the paths of the fuzz jail cannot be bound}"
[ -z "$jailbad" ] || jailw="$jailbad"
if [ -n "$jailw" ]; then   # a path the jail must bind does not exist: no lane would run as configured
  jq -n --arg d "CONFIG FAIL: $jailw" --argjson env "$ENV_JSON" '{verdict: "ERROR", exit: 3, detail: $d, env: $env}' > "$RUN/fuzz.json"
  echo "ERROR: CONFIG FAIL: $jailw" >&2; exit 3
fi
LOG="$RUN/fuzz.log"; : > "$LOG"
if [ -n "$rname" ] && ! [[ "fv-$(basename "$RUN")" =~ ^[A-Za-z0-9._-]+$ ]]; then  # checked before anything is built
  jq -n --arg d "run name 'fv-$(basename "$RUN")' has characters other than A-Z a-z 0-9 . _ -" '{verdict: "ERROR", exit: 3, detail: $d}' > "$RUN/fuzz.json"
  echo "ERROR: run name 'fv-$(basename "$RUN")' has characters other than A-Z a-z 0-9 . _ -" >&2; exit 3
fi
DRAFT_STAMP="DRAFT (unsigned, not countable)"
if [ "$draft" -eq 1 ]; then
  merge=0
  echo "$DRAFT_STAMP: run_fuzz.sh --draft, lock $lock is an unsigned manifest" | tee -a "$LOG" >&2
fi
# brief N: a check's message for the verdict line: a path of more than three parts by its last three, so that a long directory does
# not push out what the message says to do; then at most N characters. Checks that list findings write them whole to fuzz.log.
brief() { LC_ALL=C sed -E "s#(^|[][ '\"(=:;,])(/[^]/ '\"();:,]+)+((/[^]/ '\"();:,]+){3})#\\1...\\3#g" | cut -c1-"$1"; }
SRC_CHECKED=""   # set by verdict() once the sources are checked again; never inherited from the caller
BIN_SHA=""; BIN_CHECKED=""   # the fuzz binary's digest once it is locked (bin_locked), and verdict()'s check of it
JVM_CHECKED=""; JVM_DIGESTS_START=""   # --lang jvm: the same for the JVM's toolchains, classes, bridge and oracle
declare -gA JVM_BOUND=()   # --lang jvm: each read-only input as written -> the resolved path it is bound (and digested) at
JS_NM=""; JS_ND=""; JS_JZ=""   # --lang js: the run's Jazzer.js node_modules (in RUN/js/jz) and the Node.js tree, checked again by verdict()
JS_DIG=(); JS_DIGESTS_START=""   # --lang js: "name path" of the bridge, oracle, Lean runtime and wrappers; their digests at the start
js_digests() { local e; for e in ${JS_DIG[@]+"${JS_DIG[@]}"}; do echo "${e%% *} $(sha256sum < "${e#* }" 2>/dev/null | cut -d' ' -f1)"; done; }
verdict() { # verdict EXIT VERDICT DETAIL
  # The fuzz binary again: what fuzz.json records (link.binary_sha256, binary_sha256) must be what the campaign ran.
  if [ -n "$BIN_SHA" ] && [ -z "$BIN_CHECKED" ]; then
    BIN_CHECKED=1
    [ "$(sha256sum < "$BIN" 2> /dev/null | cut -d' ' -f1)" = "$BIN_SHA" ] \
      || set -- 3 ERROR "the fuzz binary $BIN is not the one the build made (sha256 changed); not coupled"
  fi
  # The sources again: what fuzz.json records must be what was built and run.
  if [ -n "${SRC_JSON_START:-}" ] && [ -z "$SRC_CHECKED" ]; then
    SRC_CHECKED=1; local jnow
    if [ "$(src_json)" != "$SRC_JSON_START" ]; then
      set -- 3 ERROR "the implementation or binding files changed during the campaign (fuzz.json records them as they were at the start)"
    elif [ -n "${JS_NM:-}" ] && [ "$("$HERE/../scripts/tree_digest.sh" "$JS_NM" 2>&1)" != "$FV_JAZZERJS_NODE_MODULES_SHA256" ]; then
      set -- 3 ERROR "the run's Jazzer.js tree $JS_NM changed during the campaign (it is no longer FV_JAZZERJS_NODE_MODULES_SHA256)"
    elif [ -n "${JS_ND:-}" ] && [ "$("$HERE/../scripts/tree_digest.sh" "$JS_ND" 2>&1)" != "$FV_NODE_TREE_SHA256" ]; then
      set -- 3 ERROR "the Node.js tree $JS_ND changed during the campaign (it is no longer FV_NODE_TREE_SHA256)"
    elif [ -n "$JS_DIGESTS_START" ] && jnow=$(js_digests) && [ "$jnow" != "$JS_DIGESTS_START" ]; then
      set -- 3 ERROR "the run's Node-API bridge, oracle, Lean runtime or wrappers changed during the campaign ($(LC_ALL=C comm -13 <(LC_ALL=C sort <<< "$JS_DIGESTS_START") <(LC_ALL=C sort <<< "$jnow") | cut -d' ' -f1 | tr '\n' ' ' | sed 's/ $//')): fuzz.json records them as they were at the start"
    fi
  fi
  # --lang jvm: the toolchain trees, the compiled classes, the JNI bridge and the oracle again (a change is ERROR); then
  # the run's own compiled files writable again, so the run directory can be removed like any other.
  if [ "$lang" = jvm ] && [ -z "$JVM_CHECKED" ]; then
    JVM_CHECKED=1
    if [ -n "$JVM_DIGESTS_START" ]; then
      # Each input must still resolve to the path it was bound at (a link on the way is not itself read-only).
      local jnow jb jmoved=""
      for jb in "${!JVM_BOUND[@]}"; do [ "$(realpath -e -- "$jb" 2>/dev/null)" = "${JVM_BOUND[$jb]}" ] || jmoved+="$jb "; done
      jnow=$(jvm_digests)
      if [ -n "$jmoved" ]; then
        set -- 3 ERROR "a read-only JVM input no longer resolves to the path it was bound at (${jmoved% }): a link on the way changed during the campaign"
      elif [ "$jnow" != "$JVM_DIGESTS_START" ]; then
        set -- 3 ERROR "the JVM toolchain, compiled classes, JNI bridge or oracle changed during the campaign ($(comm -13 <(sort <<< "$JVM_DIGESTS_START") <(sort <<< "$jnow") | cut -d' ' -f1 | tr '\n' ' ' | sed 's/ $//')): fuzz.json records them as they were at the start"
      fi
    fi
    [ ${#JVM_RW[@]} -eq 0 ] || chmod -R u+w -- "${JVM_RW[@]}" 2>/dev/null
  fi
  if [ "$lang" = tron-tvm ] && [ -f "$RUN/tron-tvm/runtime.bin" ] && [ -n "${EVM_JSON:-}" ] && [ "$EVM_JSON" != null ]; then
    # Contract coverage over every fuzz process of the run (labels only, never the verdict).
    python3 -I "$HERE/tron-tvm/contract_coverage.py" --runtime "$RUN/tron-tvm/runtime.bin" --solc-output "$RUN/tron-tvm/solc-output.json" \
      --source "$(jq -r .source <<< "$EVM_JSON")" --contract "$(jq -r .contract <<< "$EVM_JSON")" --pcs "$RUN/tron-tvm/coverage.pcs" \
      --out "$RUN/tron-tvm" > "$RUN/tron-tvm/coverage.json" 2> "$RUN/tron-tvm/coverage.err" \
      || echo '{"labels_only": true, "error": "coverage report failed"}' > "$RUN/tron-tvm/coverage.json"
    EVM_JSON=$(jq -c --slurpfile c "$RUN/tron-tvm/coverage.json" '. + {contract_coverage: $c[0]}' <<< "$EVM_JSON")
  fi
  if [ -n "${JS_JZ:-}" ]; then   # --lang js: read-only through the campaign (recorded, informational: neither the PASS
    # check nor CLOSE requires it), then the run's own files writable again so the run can be removed (js_restore)
    local ro=true; { [ -L "$JS_JZ" ] || [ -n "$(find "$JS_JZ" ! -type l -perm -u+w -print -quit 2>/dev/null)" ]; } && ro=false
    EVM_JSON=$(jq -c --argjson r "$ro" 'if type == "object" then . + {jazzer_tree_read_only_at_verdict: $r} else . end' <<< "${EVM_JSON:-null}")
  fi
  js_restore
  local v="$2"; [ "$draft" -eq 1 ] && v="DRAFT $2"
  # Large JSON parts go through files: an argument over the kernel's 128 KiB limit would fail jq.
  local J="$RUN/.verdict-parts"; mkdir -p "$J"
  printf '%s' "${EVM_JSON:-null}" > "$J/evm.json"; printf '%s' "${WORKERS_JSON:-null}" > "$J/workers.json"
  printf '%s' "${CLASSES_JSON:-null}" > "$J/classes.json"; printf '%s' "${REMOTE_JSON:-null}" > "$J/remote.json"
  printf '%s' "${BSIG_JSON:-null}" > "$J/bsig.json"
  { ! declare -F same_alone > /dev/null || same_alone; } > "$J/same.json"   # a refusal before it is defined: nothing was compared (null)
  printf '%s' "${SRC_JSON_START:-null}" > "$J/srcd.json"; printf '%s' "${ENV_JSON:-null}" > "$J/env.json"
  jq -n --arg v "$v" --arg draft "$([ "$draft" -eq 1 ] && echo "$DRAFT_STAMP")" --argjson e "$1" --arg d "$3" --arg t "$target" --arg runs "${runs:-}" \
    --arg secs "${secs:-}" --arg corpus "$corpus" --arg impl "${impl:-default}" \
    --arg lock "$(sha256sum "${lockc:-$lock}" | cut -d' ' -f1)" --arg el "${elapsed:-}" --arg seed "${seed0:-}" \
    --arg mm "$(cat "$RUN/campaign.log" "$RUN/merge.log" 2>/dev/null | grep -m1 'diff-oracle: MISMATCH')" \
    --arg art "$(ls "$RUN"/artifacts/ 2>/dev/null | head -1)" \
    --arg stats "$(grep -E '^(stat::number_of_executed_units|stat::average_exec_per_sec|stat::new_units_added)' "$RUN/campaign.log" 2>/dev/null | tr '\n' ' ')" \
    --argjson vend "${VENDORED_JSON:-{\}}" --slurpfile clsf "$J/classes.json" --argjson cmk "${CMAKE_ARGS_JSON:-[]}" --slurpfile evmf "$J/evm.json" --arg lang "$lang" \
    --argjson jobs "$jobs" --slurpfile workersf "$J/workers.json" --argjson total "${TOTAL_EXEC:-null}" \
    --slurpfile remotef "$J/remote.json" \
    --argjson lim "{\"timeout_s\":$T_OUT,\"rss_limit_mb\":$RSS_MB,\"malloc_limit_mb\":$MAL_MB,\"report_slow_units_s\":$SLOW_S,\"max_len\":${MAX_LEN:-null},\"len_control\":${LEN_CTL:-null}}" \
    --arg slow "$(ls "$RUN"/artifacts/ 2>/dev/null | grep 'slow-unit-' | tr '\n' ' ')" \
    --argjson hooks "${TEST_HOOKS_JSON:-[]}" --argjson tub "${topups:-0}" --argjson tuc "${topup_cap:-false}" --arg reh "$REHEARSAL_ID" --slurpfile srcdf "$J/srcd.json" --slurpfile bsigf "$J/bsig.json" --slurpfile samef "$J/same.json" --slurpfile envf "$J/env.json" --argjson fonly "${FONLY_JSON:-null}" --argjson lnk "${LINK_JSON:-null}" --argjson cnm "${CNAMES_JSON:-null}" --argjson rdy "${READY_JSON:-null}" --arg bsha "$BIN_SHA" --argjson orc "$(jq -nc --argjson a "${ORACLE_BUILD_JSON:-{\}}" --argjson s "${ORACLE_SO_JSON:-{\}}" '{archives: $a, shared: $s}')" \
    '$evmf[0] as $evm | $clsf[0] as $cls | $workersf[0] as $workers | $remotef[0] as $remote | $srcdf[0] as $srcd | $envf[0] as $env |
    (if $draft != "" then {draft:$draft} else {} end) + {lang:$lang, verdict:$v, exit:$e, detail:$d, target:$t, runs:$runs, max_total_time:$secs, impl_dir:$impl,
      corpus:$corpus, lock_digest:$lock, campaign_seconds:$el, mismatch:$mm, artifact:$art, stats:$stats,
      jobs:$jobs, seed:(if $seed == "" then null else ($seed | tonumber) end), workers:$workers, total_executions:$total, topup_batches:$tub, topup_cap_reached:$tuc, remote:$remote,
      binding_signature:$bsigf[0], fuzz_only:$fonly, link:$lnk, c_names:$cnm, ready_made:$rdy, same_alone:$samef[0], binary_sha256:(if $bsha == "" then null else $bsha end), oracle_build:$orc, vendored:$vend, classes:$cls, cmake_args:$cmk, evm:(if $lang == "tron-tvm" or $lang == "ton-tvm" or $lang == "go" or $lang == "jvm" or $lang == "js" then null else $evm end),
      tron_tvm:(if $lang == "tron-tvm" then $evm else null end), ton_tvm:(if $lang == "ton-tvm" then $evm else null end),
      go:(if $lang == "go" then $evm else null end), jvm:(if $lang == "jvm" then $evm else null end), js:(if $lang == "js" then $evm else null end), limits:$lim, slow_units:($slow | split(" ") | map(select(. != ""))), test_hooks:$hooks, rehearsal:(if $reh == "" then null else $reh end), source_digests:$srcd, env:$env}' \
    > "$RUN/fuzz.json.tmp" && jq -e '.verdict and .lang and (.limits | type) == "object"
        and (.lang != "js" or (.verdict | test("PASS") | not)
             or (.js.node_tree_sha256 and .js.node_modules_sha256 and .js.package_lock_sha256
                 and ([.js.napi_bridge_sha256, .js.oracle_sha256, .js.lean_runtime_sha256] | all(type == "string" and test("^[0-9a-f]{64}$")))))
        and (.lang != "tron-tvm" or (.verdict | test("PASS") | not)
             or (.tron_tvm.java_tron_commit and .tron_tvm.chain_profile.sha256 and .tron_tvm.driver_config
                 and .tron_tvm.classpath_manifest_sha256 and .tron_tvm.jdk_tree_sha256
                 and (.tron_tvm.processes.with_transactions // 0) >= 1))
        and (.lang != "ton-tvm" or (.verdict | test("PASS") | not)
             or (.ton_tvm.emulator_sha256 and .ton_tvm.install_tree_sha256 and .ton_tvm.config_profile.config_cell_hash
                 and .ton_tvm.code_hash and (.ton_tvm.processes.with_transactions // 0) >= 1))
        and (.lang != "go" or (.verdict | test("PASS") | not)
             or (.go.toolchain == $gov and (.go.toolchain_tree_sha256 | type == "string" and test("^[0-9a-f]{64}$"))
                 and (.go.go_mod_sum_sha256 | type == "string" and test("^[0-9a-f]{64}$"))
                 and .go.go_env.GOPROXY == "off" and .go.go_env.GOFLAGS == "" and .go.go_env.GOWORK == "off"
                 and .go.go_env.GOTOOLCHAIN == "local" and (.go.package_dirs | type == "array" and length > 0)))
        and (.lang != "jvm" or (.verdict | test("PASS") | not)
             or ((.jvm.binding // "" | length) > 0
                 and ([.jvm.jdk_tree_sha256, .jvm.jazzer_tree_sha256, .jvm.impl_classes_sha256, .jvm.driver_classes_sha256,
                       .jvm.binding_classes_sha256, .jvm.jni_bridge_sha256] | all(type == "string" and test("^[0-9a-f]{64}$")))
                 and (.jvm.kotlin_sources == false or (.jvm.kotlinc_tree_sha256 | type == "string" and test("^[0-9a-f]{64}$")))))' --arg gov "go${FV_GO_VERSION:-}" "$RUN/fuzz.json.tmp" > /dev/null \
    && mv "$RUN/fuzz.json.tmp" "$RUN/fuzz.json" \
    || { echo "ERROR: fuzz.json could not be written completely; the intended verdict was $v (exit $1): $3" >&2
         rm -f "$RUN/fuzz.json.tmp"
         printf '{"verdict": "ERROR", "exit": 3, "detail": "fuzz.json could not be written completely"}\n' > "$RUN/fuzz.json"
         note "fuzz verdict ERROR (exit 3): fuzz.json not written (intended $v)"; exit 3; }
  rm -rf "$RUN"/tron-tvm/db.* 2> /dev/null  # the TRON-TVM node stores of this run's processes
  note "fuzz verdict $v (exit $1): $3"
  local less; if [ "$1" -eq 0 ] && less=$(less_than_full) && [ -n "$less" ]; then
    note "THIS PASS IS OF LESS THAN A FULL CAMPAIGN (labels, class-guided inputs): $less. CLOSE will ask for --reduced-coverage REASON"; fi
  if [ "$1" -eq 0 ] && less=$(ready_made_said) && [ -n "$less" ]; then note "THIS PASS TAKES COMPILED FILES AS THEY ARE, not built from their sources here: $less"; fi
  if [ "$1" -eq 0 ] && less=$(jq -r '[.same_alone[] | select(startswith("`same` alone: ")) | ltrimstr("`same` alone: ")] | join("; ")' "$RUN/fuzz.json") && [ -n "$less" ]; then
    note "THIS PASS RESTS ON THE BINDING'S \`same\` ALONE for $less: the harness could not compare these values itself"; fi
  if [ "$1" -eq 0 ] && [ "$TO_LOOK" -gt 0 ] && jq -e 'any(.same_alone[]; startswith("`same` and the text of "))' "$RUN/fuzz.json" > /dev/null; then
    note "THIS PASS COMPARED STATES BY THEIR TEXT: the texts of $LOOKED replayed inputs were compared, not those of every input"; fi
  exit "$1"
}

[ -z "$BAD_LIMIT" ] || verdict 3 ERROR "fv.toml: limits must be positive whole numbers (0 disables a limit; len_control may be 0): ${BAD_LIMIT% }"
[ -z "$BAD_RETAIN" ] || verdict 3 ERROR "fv.toml: retain_runs must be a whole number below 2^31 (0 skips retention) and retain_seed one from 1 to 2^32-1 (0 would be random): ${BAD_RETAIN% }"

# The host guards (FV_GUARDS=1) in a local worker: it runs in the fuzz jail, where the default readings see no chain
# node (no network), no NTP state (no D-Bus) and no inference process (its own PID namespace, which would read as calm).
# Refused here by its cause, unless the caller gives all three readings as commands that work in the jail. The worker
# reads its environment, so what a site file set without `export` is exported first (control c45).
if [ "${FV_GUARDS:-0}" = 1 ] && [[ "$remote" == local:* ]]; then
  export FV_GUARDS; for v in $(compgen -v | grep -E '^FV_GUARD_[A-Z0-9_]+$'); do export "${v?}"; done
  gmiss=""; for v in FV_GUARD_TRON_CMD FV_GUARD_NTP_CMD FV_GUARD_INFER_CMD; do [ -n "${!v:-}" ] || gmiss+="$v "; done
  [ -z "$gmiss" ] || verdict 2 BLOCKED "FV_GUARDS=1 with --remote $remote: the guards read the host (the chain node over the network, NTP, the host's processes), and a local worker runs in the fuzz jail, which has no network and shows none of them. Use --remote ssh:NAME:K for a guarded worker, or leave FV_GUARDS unset (not set: ${gmiss% })"
fi

# 0b. The Lean toolchain the oracle is built with, by tree digest (FV_LEAN_TC_TREE_SHA256 in config/hosts.env).
env_tree lean "$LEAN_TC" "${FV_LEAN_TC_TREE_SHA256:-}"

# 1. Lock and trusted oracle copy. The lock (with its signature and allowed signers) is copied once into the run; the
# check reads the copies, the oracle copy is made from the copied lock and checked against it (sha256sum --check:
# a writer between the check and the copy is BLOCKED), and fuzz.json records the copy's sha256 (lock_digest).
lockd=$(mktemp -d "$RUN/lock.XXXXXX") || verdict 3 ERROR "cannot make the lock copy directory in $RUN"
for f in "$lock" "$lock.sig" "${lock%.sha256}.allowed_signers"; do
  [ -e "$f" ] || [ -L "$f" ] || continue
  [ -f "$f" ] && [ ! -L "$f" ] || verdict 2 BLOCKED "$f is not a regular file; oracle not built"
  cp -- "$f" "$lockd/" || verdict 3 ERROR "cannot copy $f into the run"
done
lockc="$lockd/$(basename "$lock")"
if [ "$draft" -eq 1 ]; then
  "$HERE/../scripts/spec_lock.sh" check-content "$proj" "$lockc" >> "$LOG" 2>&1 \
    || verdict 2 BLOCKED "draft spec project differs from its unsigned manifest; oracle not built"
elif ! "$HERE/../scripts/spec_lock.sh" check "$proj" "$lockc" >> "$LOG" 2>&1; then
  verdict 2 BLOCKED "spec project differs from its lock; oracle not built"
fi
# 1b. Vendored harness files in the fuzz directory.
VENDORED_JSON=$("$HERE/check_vendored.sh" "$cmake_dir" 2>> "$LOG"); vrc=$?
[ -n "$VENDORED_JSON" ] || VENDORED_JSON="{}"
if [ $vrc -ne 0 ]; then
  verdict 1 FAIL "vendored harness file differs from the harness copy at its cited commit: $(jq -r 'to_entries[] | select(.value.match | not) | "\(.key) (commit \(.value.cited_commit | if . == "" then "none" else . end))"' <<< "$VENDORED_JSON" | tr '\n' ' ')"
fi

if [ -n "${FV_TEST_HOOK_ORACLE_EDIT:-}" ]; then   # controls only (recorded in test_hooks): a writer after the lock check
  he="$proj/$FV_TEST_HOOK_ORACLE_EDIT"
  [ -f "$he" ] && [ ! -L "$he" ] || verdict 3 ERROR "FV_TEST_HOOK_ORACLE_EDIT names no regular file in the project"
  echo "-- edited after the lock check (test hook)" >> "$he"
fi
# Never an earlier run's copy (its .lake could hold archives built while the copy was writable to that run's project).
rm -rf -- "${RUN:?}/oracle_project" && [ ! -e "$RUN/oracle_project" ] || verdict 3 ERROR "cannot remove the previous run's $RUN/oracle_project"
mkdir -p "$RUN/oracle_project"
(cd "$proj" && cut -d' ' -f3- "$lockc" | tr '\n' '\0' | xargs -0 cp --parents --no-preserve=mode -t "$RUN/oracle_project")   # a read-only project's directories stay writable here
(cd "$RUN/oracle_project" && sha256sum --check --quiet --strict "$lockc") >> "$LOG" 2>&1 \
  || verdict 2 BLOCKED "the oracle copy differs from the lock it was checked against; oracle not built"
# The oracle, built by the harness from the checked copy before any step of the project runs (control c175 (ab)): every
# lean_lib of the lakefile as a static archive (lake build NAME:static, in a jail where only the copy is writable; a library
# whose sources are not in the copy, such as the solution, simply fails), each archive's sha256 recorded (fuzz.json
# oracle_build). From here the copy is read-only in every jail (FV_JAIL_RO_LAST): the project's configure and build, and
# the lake step that LeanOracle.cmake runs if it finds the archive out of date, cannot change the oracle; the archives are
# checked against their digests again after the build (oracle_unchanged) and by the harness's link.
ORACLE_BUILD_JSON='{}'
oracle_libs() { python3 -I - "$RUN/oracle_project" <<'PYL'
import os, re, sys, tomllib
d = sys.argv[1]
if os.path.isfile(os.path.join(d, "lakefile.toml")):
    with open(os.path.join(d, "lakefile.toml"), "rb") as f:
        names = [l.get("name") for l in tomllib.load(f).get("lean_lib", [])]
else:
    with open(os.path.join(d, "lakefile.lean"), encoding="utf-8") as f:
        names = [a or b for a, b in re.findall(r"^\s*(?:@\[[^\]\n]*\]\s*)?lean_lib\s+(?:\u00ab([^\u00bb]+)\u00bb|([A-Za-z_][\w.]*))", f.read(), re.M)]
print("\n".join(n for n in names if isinstance(n, str) and re.fullmatch(r"[A-Za-z_][\w.]*", n)))
PYL
}
oracle_archives() { find "$RUN/oracle_project/.lake/build/lib" -maxdepth 1 -name 'lib*.a' -type f 2> /dev/null | LC_ALL=C sort; }
if [ -f "$RUN/oracle_project/lakefile.toml" ] || [ -f "$RUN/oracle_project/lakefile.lean" ]; then
  olibs=$(oracle_libs) || verdict 3 ERROR "the oracle's lakefile cannot be read for its libraries"
  for ol in $olibs; do
    (cd "$RUN/oracle_project" && FV_JAIL_RW="$RUN/oracle_project" TMPDIR=/tmp capped_off "$LEAN_TC/bin/lake" build "$ol:static") >> "$LOG" 2>&1 \
      || echo "-- the harness's oracle build: $ol:static not built (see above)" >> "$LOG"
  done
  while IFS= read -r oa; do
    [ -n "$oa" ] || continue
    ORACLE_BUILD_JSON=$(jq -c --arg k "${oa##*/}" --arg s "$(sha256sum < "$oa" | cut -d' ' -f1)" '. + {($k): $s}' <<< "$ORACLE_BUILD_JSON")
  done < <(oracle_archives)
fi
FV_JAIL_RO_LAST="$FV_JAIL_RO_LAST:$RUN/oracle_project"; export FV_JAIL_RO_LAST
# The shared oracle (lean_oracle_shared: rust, evm, python, TRON-TVM, TON-TVM, JVM, JS): every shared object that the
# oracle's CMake build made, recorded right after that build and before any step that runs implementation code (cargo and
# the build scripts it runs), and read-only in every later jail; oracle_unchanged checks it too. A versioned object
# (lib.so -> lib.so.1 -> lib.so.1.0) is recorded with its links: each link by its target ("-> TARGET"), which
# oracle_unchanged reads again (a link cannot be bound read-only; repointing it is ERROR).
ORACLE_SO_JSON='{}'
oracle_so_kept() {
  local f v
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    if [ -L "$f" ]; then v="-> $(readlink -- "$f")"; else v=$(sha256sum < "$f" | cut -d' ' -f1); FV_JAIL_RO_LAST="$FV_JAIL_RO_LAST:$f"; fi
    ORACLE_SO_JSON=$(jq -c --arg k "${f#"$RUN"/}" --arg s "$v" '. + {($k): $s}' <<< "$ORACLE_SO_JSON")
  done < <(find "$RUN/build" \( -name '*.so' -o -name '*.so.*' \) \( -type f -o -type l \) 2> /dev/null | LC_ALL=C sort)
  export FV_JAIL_RO_LAST
}
# The oracle's library for the lanes that load one (python, TRON-TVM, TON-TVM, JVM, JS, rust, evm): made by the harness from its own
# archives (fuzz/oracle_shared.py; control c186), which name the exports, the modules to start and the types; the project's
# CMakeLists.txt gives no name to it. The library that the project's build made is compared: a function of it that ours lacks is
# ERROR. Ours is started once before any campaign. Sets so.
oracle_library() {
  local f="$RUN/build/lib${target}_oracle.so" d="$RUN/oracle-library" v rc
  [ -f "$f" ] || verdict 3 ERROR "no oracle library $f"
  [ ! -L "$f" ] || verdict 3 ERROR "the oracle library $f is a link (a versioned library): the oracle's shared object must be one regular file"
  oracle_so_kept; oracle_unchanged
  rm -rf -- "${d:?}" && mkdir -- "$d" "$d/tmp" || verdict 3 ERROR "cannot make $d anew"
  so="$d/lib${target}_oracle.so"; oracle_archive_args
  { capped_off python3 -I -B "$HERE/oracle_shared.py" reader "${OARGS[@]}" > "$d/Exports.lean" \
    && capped_off env LEAN_SYSROOT="$LEAN_TC" LEAN_PATH="$RUN/oracle_project/.lake/build/lib/lean" "$LEAN_TC/bin/lean" --run "$d/Exports.lean" > "$d/types.txt"; } 2> "$d/reader.txt"; rc=$?
  cat -- "$d/reader.txt" >> "$LOG"
  [ $rc -eq 0 ] || verdict 3 ERROR "the exports of the oracle and their types cannot be read: $(python3 -I -B "$HERE/oracle_shared.py" why --types "$d/reader.txt" | brief 600) (see $LOG)"
  v=$(FV_JAIL_RO="$FV_JAIL_RO:$RUN" FV_JAIL_RW="$d" TMPDIR="$d/tmp" capped_off python3 -I -B "$HERE/oracle_shared.py" link "${OARGS[@]}" \
      --types "$d/types.txt" --lean "$LEAN_TC" --project-library "$f" --work "$d" --out "$so" 2>> "$LOG"); rc=$?
  [ $rc -ne 1 ] || verdict 3 ERROR "the oracle's library that the project's CMakeLists.txt describes has more than the spec exports: $(head -2 <<< "$v" | tr '\n' ';' | brief 600)"
  [ $rc -eq 0 ] && [ -f "$so" ] || verdict 3 ERROR "the oracle's library could not be made: $(tail -1 "$LOG" | brief 400) (see $LOG)"
  # Its own calls stay in it (-Bsymbolic-functions): else a function of the implementation's process with an export's name would take them.
  v=$(capped_off python3 -I -B "$HERE/check_names.py" shared --oracle-archive "$so" 2>&1) \
    || verdict 3 ERROR "the oracle's library does not bind its own functions (another library could take the calls) or an exported constant (give the definition a Unit parameter), or cannot be read: $(tail -1 <<< "$v" | brief 400)"
  FV_JAIL_RO_LAST="$FV_JAIL_RO_LAST:$so"; export FV_JAIL_RO_LAST
  ORACLE_SO_JSON=$(jq -c --arg k "${so#"$RUN"/}" --arg s "$(sha256sum < "$so" | cut -d' ' -f1)" '. + {($k): $s}' <<< "$ORACLE_SO_JSON")
  v=$(capped_off python3 -I -B "$HERE/oracle_shared.py" start --out "$so" 2>&1) \
    || verdict 3 ERROR "the oracle does not start: $(grep -m1 'does not start' <<< "$v" | brief 300)$(tail -1 <<< "$v" | brief 300)"
}
so_now() { if [ -L "$1" ]; then echo "-> $(readlink -- "$1")"; else sha256sum < "$1" 2> /dev/null | cut -d' ' -f1; fi; }
oracle_unchanged() { # oracle_unchanged: every archive the harness built, as it built it, and no other archive beside them;
  # every shared object the oracle's build made, as recorded
  local oa k now=()
  for k in $(jq -r 'keys[]' <<< "$ORACLE_SO_JSON"); do
    [ "$(so_now "$RUN/$k")" = "$(jq -r --arg k "$k" '.[$k]' <<< "$ORACLE_SO_JSON")" ] \
      || verdict 3 ERROR "the oracle's shared object $k is not the one its build made (sha256 or link target changed); not coupled"
  done
  [ -z "$BIN_SHA" ] || [ "$(sha256sum < "$BIN" 2> /dev/null | cut -d' ' -f1)" = "$BIN_SHA" ] \
    || verdict 3 ERROR "the fuzz binary $BIN is not the one the build made (sha256 changed); not coupled"
  while IFS= read -r oa; do [ -n "$oa" ] && now+=("${oa##*/}"); done < <(oracle_archives)
  for k in $(jq -r 'keys[]' <<< "$ORACLE_BUILD_JSON"); do
    [ "$(sha256sum < "$RUN/oracle_project/.lake/build/lib/$k" 2> /dev/null | cut -d' ' -f1)" = "$(jq -r --arg k "$k" '.[$k]' <<< "$ORACLE_BUILD_JSON")" ] \
      || verdict 3 ERROR "the oracle's archive $k is not the one the harness built from the locked spec (sha256 changed); not coupled"
  done
  [ "${#now[@]}" -eq "$(jq length <<< "$ORACLE_BUILD_JSON")" ] \
    || verdict 3 ERROR "the oracle's build directory holds an archive the harness did not build: ${now[*]}; not coupled"
}
# The fuzz binary, once built (cpp: linked by the harness; rust, evm: cargo's), read-only in every later jail before any
# other step of the project runs (the classify build), its digest recorded; oracle_unchanged and verdict() compare it.
bin_locked() {
  [ -f "$BIN" ] && [ ! -L "$BIN" ] || verdict 3 ERROR "the fuzz binary $BIN is not a regular file"
  BIN_SHA=$(sha256sum < "$BIN" | cut -d' ' -f1); FV_JAIL_RO_LAST="$FV_JAIL_RO_LAST:$BIN"; export FV_JAIL_RO_LAST
}

# 2. Build.
cfg=(-S "$cmake_dir" -B "$RUN/build" -DCMAKE_CXX_COMPILER=clang++ -DCMAKE_C_COMPILER=clang
     -DCMAKE_BUILD_TYPE=RelWithDebInfo
     -DFV_HARNESS_DIR="$FV_HARNESS_DIR" -DLEAN_PROJECT="$RUN/oracle_project" -DLEAN_BIN_DIR="$LEAN_TC/bin")
# Extra project definitions (site defaults, then the command line); see the header.
read -r -a site_cmake_args <<< "${FV_CMAKE_ARGS:-}"
CMAKE_ARGS_JSON="[]"; bad_args=""
for src in site cli; do
  if [ "$src" = site ]; then list=("${site_cmake_args[@]}"); else list=("${cli_cmake_args[@]}"); fi
  for a in "${list[@]}"; do
    if ! [[ "$a" =~ ^-D([A-Za-z_][A-Za-z0-9_]*)(:[A-Z]+)?=([^[:space:]]*)$ ]]; then bad_args+="'$a' (not one -DNAME=VALUE) "; continue; fi
    name=${BASH_REMATCH[1]}; val=${BASH_REMATCH[3]}
    if [[ "$name" =~ ^(CMAKE_|FV_|LEAN_) ]] || [ "$name" = IMPL_DIR ] || [ "$name" = GO_IMPL_ARCHIVE ]; then bad_args+="'$a' (harness-owned name $name) "; continue; fi
    paths="[]"
    IFS=';' read -r -a parts <<< "$val"
    for v in "${parts[@]}"; do
      if [[ "$v" == /* ]]; then
        if [ -f "$v" ]; then h=$(sha256sum < "$v" | cut -d' ' -f1); k=file
        elif [ -d "$v" ]; then h=$( (cd "$v" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum) | sha256sum | cut -d' ' -f1); k=dir_manifest
        else h=""; k=missing; fi
        paths=$(jq -c --arg p "$v" --arg k "$k" --arg h "$h" '. + [{path: $p, kind: $k, sha256: $h}]' <<< "$paths")
      fi
    done
    CMAKE_ARGS_JSON=$(jq -c --arg a "$a" --arg s "$src" --argjson p "$paths" '. + [{arg: $a, source: $s, paths: $p}]' <<< "$CMAKE_ARGS_JSON")
    cfg+=("$a")
  done
done
[ -z "$bad_args" ] || verdict 3 ERROR "cmake args refused: ${bad_args% }"
# The build sysroot (fuzz/sysroot/): with FV_BUILD_SYSROOT set on the gate host, the C/C++ build links
# against that pinned Ubuntu 24.04 tree (glibc 2.39) and libstdc++/libgcc statically, so what the gate
# ships runs on older worker hosts. The tree must hash to FV_BUILD_SYSROOT_SHA256 (config/pins.env).
SYSROOT_SHA=""
if [ -n "${FV_BUILD_SYSROOT:-}" ]; then
  [ -d "$FV_BUILD_SYSROOT" ] || verdict 3 ERROR "FV_BUILD_SYSROOT $FV_BUILD_SYSROOT is not a directory"
  SYSROOT_SHA=$( (cd "$FV_BUILD_SYSROOT" && { find . -type f ! -name SYSROOT.sha256 -print0 | LC_ALL=C sort -z | xargs -0 sha256sum
                                                find . -type l -printf 'link %p -> %l\n' | LC_ALL=C sort; }) | sha256sum | cut -d' ' -f1)
  [ "$SYSROOT_SHA" = "${FV_BUILD_SYSROOT_SHA256:-}" ] \
    || verdict 3 ERROR "the build sysroot $FV_BUILD_SYSROOT (sha256 $SYSROOT_SHA) is not the pinned one (${FV_BUILD_SYSROOT_SHA256:-unset})"
  cfg+=(-DCMAKE_SYSROOT="$FV_BUILD_SYSROOT" -DCMAKE_EXE_LINKER_FLAGS="-static-libstdc++ -static-libgcc"
        -DCMAKE_SHARED_LINKER_FLAGS="-static-libstdc++ -static-libgcc")
fi
# The sources this campaign builds and runs: the implementation directory and the binding (fuzz) directory, hashed
# before the build and again before the verdict (a change in between is ERROR). fuzz.json records them, and CLOSE
# closes only a tree whose files are the same (scripts/source_digests.py, shared with CLOSE). Every regular file is
# recorded whatever its name; only the campaign's persisted corpus (which the campaign writes) is left out, by exact
# path. A link or any other non-regular entry in either directory is ERROR, and so is a missing implementation
# directory. The builds write to $RUN only; Python runs with -B, so it writes no bytecode next to the sources.
[ -d "$SRC_IMPL_DIR" ] || verdict 3 ERROR "the implementation directory $SRC_IMPL_DIR does not exist (--impl-dir)"
impl="$SRC_IMPL_DIR"   # the physical directory resolved with the jail's paths, above
src_json() { # src_json: {impl_dir, impl: {rel: sha256}, binding_dir, binding: {rel: sha256}, excluded, refused}
  python3 -I "$HERE/../scripts/source_digests.py" --impl-dir "$SRC_IMPL_DIR" --binding-dir "$cmake_dir" --exclude "$corpus"
}
if ! SRC_REC="$(src_json)"; then
  verdict 3 ERROR "the implementation or binding directory holds entries that are not regular files: $(jq -r '.refused | join("; ")' <<< "$SRC_REC" 2>/dev/null | brief 600)"
fi
SRC_JSON_START="$SRC_REC"
# No code that exists only in the fuzz build (fuzz/check_fuzz_only.py; control c175): a name the fuzz build sets and a
# release build does not. Read: the fuzz directory, except the corpus and the vendored harness files check_vendored.sh
# matched above, and the Rust implementation. A C or C++ implementation is judged after the build, by the files the build
# read (fuzz_only_read below): its directory may hold a whole source tree, of which the build compiles a part. Go's
# implementation has its own check (the go lane below).
case "$lang" in
  rust) fonly=("$SRC_IMPL_DIR" "$cmake_dir") ;;
  cpp) fonly=("$cmake_dir") ;;
  go|evm) fonly=("$cmake_dir") ;;
  *) fonly=() ;;
esac
fvend=()
fuzz_only() { # fuzz_only [--then FUNCTION] ARGS...: check_fuzz_only.py with the corpus and the vendored files left out;
  # FUNCTION runs before the result is judged; a finding is ERROR
  local fout frc then=:
  [ "${1:-}" != --then ] || { then=$2; shift 2; }
  fout=$(python3 -I "$HERE/check_fuzz_only.py" --exclude "$corpus" "${fvend[@]}" "$@" 2>&1); frc=$?
  "$then"
  if [ $frc -ne 0 ]; then
    printf 'fuzz-only code check (exit %s):\n%s\n' "$frc" "$fout" >> "$LOG"
    [ $frc -eq 1 ] || verdict 3 ERROR "fuzz-only code check failed: $(tail -1 <<< "$fout" | brief 600)"
    verdict 3 ERROR "fuzz-only code check: $(wc -l <<< "$fout") name(s) that only the fuzz build sets, or sets differently from a release build: $(head -2 <<< "$fout" | tr '\n' ';' | brief 900)"
  fi
}
if [ ${#fonly[@]} -gt 0 ]; then
  while IFS= read -r v; do fvend+=(--vendored "$cmake_dir/$v"); done < <(jq -r 'keys[]' <<< "$VENDORED_JSON")
  fuzz_only "${fonly[@]}"
fi
# C and C++, after the build: the implementation, judged by the files that the harness's own preprocessing of the kept compile
# commands read (check_expansion.py --read-out), every kept command's source (by the C rules, whatever its suffix), and
# CMake's list of the files it read; the lists are kept where the build cannot write (RUN/kept). Every file counts as read if
# the harness's own link (relink, below) took an input from the run or the project's directories that no kept compile
# command made, or if the harness could not link the target. Control c175 (r), (s), (u), (w) to (aa).
# A finding in a file not read is recorded in fuzz.json (fuzz_only.not_compiled). The expansion runs first and is judged
# after this check, so that a planted test is named by file, line and name.
FONLY_JSON=null
fuzz_only_read() {
  rm -f "$RUN/fuzz-only-not-compiled.txt"
  fuzz_only --then fuzz_only_record --read-set "$RUN/fuzz-only-read.json" --if-read "$SRC_IMPL_DIR" --not-read-out "$RUN/fuzz-only-not-compiled.txt" \
    "$SRC_IMPL_DIR" "$cmake_dir"
}
fuzz_only_record() { # the record of fuzz_only_read, also when it refuses
  [ -e "$RUN/fuzz-only-not-compiled.txt" ] || return 0   # the check failed before it judged anything: its exit says so
  FONLY_JSON=$(jq -Rsc 'split("\n") | map(select(. != "")) | {every_file_read: (map(select(startswith("# every file counts as read: "))) | .[0] // null | if . then ltrimstr("# every file counts as read: ") else null end), not_compiled: map(select(startswith("#") | not))}' \
    < "$RUN/fuzz-only-not-compiled.txt") || { FONLY_JSON=null; verdict 3 ERROR "fuzz-only code check: its record of the files not compiled cannot be read"; }
}
# The same question put to the compiler (fuzz/check_expansion.py; control c177): the project's own code, expanded as the fuzz
# build does and as a release build would, must be the same. It runs in the build jail, between the build (which makes the
# headers it generates) and the campaign. The C and C++ lanes take the commands that CMake configured, copied before the build.
expansion_refused() { # expansion_refused EXIT TEXT
  printf 'expansion check (exit %s):\n%s\n' "$1" "$2" >> "$LOG"
  [ "$1" -ne 0 ] || return 0
  [ "$1" -eq 1 ] || verdict 3 ERROR "expansion check failed: $(tail -1 <<< "$2" | brief 600)"
  verdict 3 ERROR "expansion check: the fuzz build expands the project's own code differently from a release build: $(head -2 <<< "$2" | tr '\n' ';' | brief 900)"
}
kept() { # kept FILE NAME: FILE (written by the configure step) to RUN/kept/NAME, if it is a regular file under the build
  local b; b=$(realpath -e -- "$RUN/build")
  [ -f "$1" ] && [ ! -L "$1" ] && [[ "$(realpath -e -- "$1")" == "$b/"* ]] && cp -- "$1" "$RUN/kept/$2"
}
commands_kept() { # after the configure step, outside the jail; a list that is missing: the check that reads it names it
  kept "$RUN/build/compile_commands.json" compile_commands.json; kept "$RUN/build/CMakeFiles/Makefile.cmake" Makefile.cmake
  case "$lang" in cpp|go) ;; *) return 0 ;; esac
  local l n; l=$(find "$RUN/build" -path "*/CMakeFiles/$target.dir/link.txt" -type f); n=$(grep -c . <<< "$l")
  printf '%s' "$n" > "$RUN/kept/link-count"   # several: relink refuses (its output is not this group's log)
  [ "$n" -eq 1 ] && kept "$l" link.txt && printf '%s' "${l%/CMakeFiles/*}" > "$RUN/kept/link-dir"
  return 0
}
# The lists as the build used them: a re-configure during the build (a configure dependency newer than the generated
# files: CMake's cmake_check_build_system runs the configure again in the build's jail) would compile with commands that
# were never kept. A difference is ERROR. (Regeneration is not suppressed: CMake then writes no CMakeFiles/Makefile.cmake,
# its list of the files it read, which the read set needs. A re-configure that writes the same lists changes nothing.)
configured_unchanged() {
  local d="" l
  same() { { [ ! -e "$1" ] && [ ! -e "$2" ]; } || cmp -s -- "$1" "$2"; }   # neither there: the check that reads it says so
  same "$RUN/kept/compile_commands.json" "$RUN/build/compile_commands.json" || d+="compile_commands.json "
  same "$RUN/kept/Makefile.cmake" "$RUN/build/CMakeFiles/Makefile.cmake" || d+="CMakeFiles/Makefile.cmake "
  l=$(find "$RUN/build" -path "*/CMakeFiles/$target.dir/link.txt" -type f)
  if [ "$(grep -c . <<< "$l")" != "$(cat -- "$RUN/kept/link-count" 2> /dev/null)" ]; then d+="the link lines of $target "
  elif [ -f "$RUN/kept/link-dir" ]; then
    [ "$l" = "$(cat -- "$RUN/kept/link-dir")/CMakeFiles/$target.dir/link.txt" ] && same "$RUN/kept/link.txt" "$l" || d+="${l#"$RUN"/} "
  fi
  [ -z "$d" ] || verdict 3 ERROR "the build re-configured: ${d% } differ from the lists the configure step wrote (a configure dependency newer than the build, or regeneration switched back on)"
}
# The fuzz target, linked by the harness: the link line CMake configured (RUN/kept/link.txt, one command), with the harness's
# own output and dependency file, in a jail of its own after the build (no process of the build is left: each jail is a
# pid namespace that ends with its command), where RUN is read-only but for RUN/link. Every binary the verdict reads is this
# one; the build's own is used only when the link line is not one command (LINK_WHY; then every file counts as read), and never
# for Go, whose archive is checked by this link's own report (control c186).
LINK_JSON=null; LINK_WHY=""; LINK_DIR=""
relink() {
  local n out rc
  n=$(cat -- "$RUN/kept/link-count" 2> /dev/null)
  [ "${n:-0}" -le 1 ] || verdict 3 ERROR "the configured build has $n link lines of $target (CMakeFiles/$target.dir/link.txt)"
  n=$(find "$RUN/build" -path "*/CMakeFiles/$target.dir/link.d" | grep -c .)
  [ "$n" -le 1 ] || verdict 3 ERROR "the build left $n link dependency files of $target (CMakeFiles/$target.dir/link.d)"
  oracle_unchanged   # the link takes the oracle's archive only as the harness built it
  mkdir -- "$RUN/link" "$RUN/link/tmp" || verdict 3 ERROR "cannot make $RUN/link"
  oracle_archive_args
  capped_off python3 -I -B "$HERE/check_names.py" exports "${OARGS[@]}" > "$RUN/kept/exports.txt" 2>> "$LOG" \
    || verdict 3 ERROR "C name check failed: the oracle's exported names cannot be read (see $LOG)"
  cp -- "$RUN/kept/exports.txt" "$RUN/kept/trace-names.txt" && { [ "$lang" != go ] || printf '%s\n' "$gnames" >> "$RUN/kept/trace-names.txt"; } \
    || verdict 3 ERROR "cannot write $RUN/kept/trace-names.txt"
  if [ -f "$RUN/kept/link.txt" ] && [ -f "$RUN/kept/link-dir" ]; then
    LINK_DIR=$(cat -- "$RUN/kept/link-dir")
    out=$(FV_JAIL_RO="$FV_JAIL_RO:$RUN" FV_JAIL_RW="$RUN/link" TMPDIR="$RUN/link/tmp" capped_off python3 -I -B "$HERE/check_expansion.py" link \
          --link-txt "$RUN/kept/link.txt" --link-dir "$LINK_DIR" --out "$RUN/link/$target" --link-deps "$RUN/link/link.d" \
          --trace-names "$RUN/kept/trace-names.txt" --trace-out "$RUN/link/trace.txt" 2>> "$LOG"); rc=$?
  else
    out="the configured build has no link line of $target (CMakeFiles/$target.dir/link.txt)"; rc=3
  fi
  case $rc in
    0) BIN="$RUN/link/$target"; LINK_JSON=$(jq -nc --arg s "$(sha256sum < "$BIN" | cut -d' ' -f1)" '{relinked: true, binary_sha256: $s}') ;;
    3) [ "$lang" != go ] || verdict 3 ERROR "the harness cannot link the fuzz target itself, so it cannot tell whether the campaign would test the Go code: $(brief 500 <<< "$out"). Change the link in the fuzz directory's CMakeLists.txt (docs/LANGUAGES.md, \"Which modules the oracle starts\")"
       LINK_WHY="$out"; BIN="$RUN/build/$target"
       LINK_JSON=$(jq -nc --arg w "$out" --arg s "$(sha256sum < "$BIN" 2>/dev/null | cut -d' ' -f1)" '{relinked: false, why: $w, binary_sha256: $s}') ;;
    *) verdict 3 ERROR "the harness's link of $target failed (see $LOG)" ;;
  esac
}
oracle_archive_args() { local k; OARGS=(); for k in $(jq -r 'keys[]' <<< "$ORACLE_BUILD_JSON"); do OARGS+=(--oracle-archive "$RUN/oracle_project/.lake/build/lib/$k"); done; }
# No C name of the oracle is also one of anything else in the binary (fuzz/check_names.py; control c180): one function would
# serve both calls, and the campaign would compare it with itself. Before any input runs; fuzz.json records it (c_names).
CNAMES_JSON=null
names_shared() { # names_shared FINDINGS: what to do depends on what was found; a finding of the binding's own files says it itself
  local fix=""
  [[ "$1" != "the check failed: "* ]] || verdict 3 ERROR "C name check failed: ${1#the check failed: }"
  [[ "$1" != "not started: "* ]] || verdict 3 ERROR "${1#not started: }"
  [[ "$1" != *"the link line has "* ]] || fix+=" Take that option out of the project's link line."
  [[ "$1" != *" is defined by the oracle"* && "$1" != *"met a definition of"* && "$1" != *", is defined in what "* ]] || fix+=" Rename the spec's export (a prefix of its own, such as fv_)."
  [[ "$1" != *"a definition of the implementation's"* ]] || verdict 3 ERROR "C name check: the campaign would not test the Go code: $1 Take the other definition out of the link"
  [[ "$1" != *", which is not the binding's: "* && "$1" != *" is declared as an external function in "* ]] \
    || fix+=" Only the binding may call the oracle: if the implementation means a function of its own, link the library that has it, and if that library has the spec's name, rename the spec's export (a prefix of its own, such as fv_)."
  verdict 3 ERROR "C name check: one function could serve the oracle's calls and the implementation's: $1$fix See docs/LANGUAGES.md, \"No C name on both sides\""
}
names_apart() {
  local a=() out rc
  oracle_archive_args; [ "$lang" != go ] || a+=(--impl-archive "$GD/impl.a")
  [ ! -f "$RUN/kept/link.txt" ] || a+=(--link-txt "$RUN/kept/link.txt" --link-dir "$(cat -- "$RUN/kept/link-dir")")
  if [ -z "$LINK_WHY" ]; then a+=(--link-deps "$RUN/link/link.d" --trace "$RUN/link/trace.txt")
  else a+=(--tree "$RUN/build" --tree "$SRC_IMPL_DIR" --tree "$cmake_dir"); fi
  out=$(FV_JAIL_RO="$FV_JAIL_RO:$RUN" FV_JAIL_RW="$RUN/link" TMPDIR="$RUN/link/tmp" capped_off python3 -I -B "$HERE/check_names.py" compare --starts "${OARGS[@]}" --lean "$LEAN_TC" \
        --binary "$BIN" "${a[@]}" --commands "$RUN/kept/compile_commands.json" --binding "$HERE" --binding "$cmake_dir" --impl "$SRC_IMPL_DIR" \
        --build "$RUN/build" --sysroot "${FV_BUILD_SYSROOT:-}" --json "$RUN/link/names.json" 2>&1); rc=$?
  printf 'C name check (exit %s):\n%s\n' "$rc" "$out" >> "$LOG"
  [ $rc -ne 1 ] || names_shared "$(head -2 <<< "$out" | tr '\n' ';' | brief 900)"
  [ $rc -eq 0 ] && CNAMES_JSON=$(jq -ce 'select(.files_compared > 0)' "$RUN/link/names.json" 2> /dev/null) \
    || { CNAMES_JSON=null; verdict 3 ERROR "C name check failed: $(tail -1 <<< "$out" | brief 600)"; }
}
# What the campaign ran without building it from its source here (control c184): in C, C++ and Go the libraries and objects of
# the harness's link that no kept compile command made, other than the system's, the toolchains' and the harness's own; in
# Python the implementation's compiled modules. fuzz.json "ready_made" and a line behind the PASS name them. CLOSE asks for a reason if
# a library or an object lies in the project's directories. "null": not known, or a lane without such a list.
READY_JSON=null
LOOKED=0 TO_LOOK=0 LOOK_LOST=0   # inputs whose texts the driver has compared, all that it had to, and those the time did not reach (look_behind)
driver_looks() { # in a replay of its own; an older driver that the project vendors does not, and says so (same_alone)
  case "$lang" in python|tron-tvm|ton-tvm|jvm|js) return 0 ;; cpp|go|rust|evm) [ -f "${BIN:-}" ] && LC_ALL=C grep -aqF 'diff-oracle: this driver compares the values behind an equal of the binding' "$BIN" ;; *) return 1 ;; esac
}
# Where the driver could not compare the values itself after the binding's `same` said "equal" (control c188): the places,
# from the NOTE lines of every process of the verdict binary. fuzz.json "same_alone"; also behind a PASS and in the closure.
# The states compared by their text come first: the list is cut at 40, and a line behind the PASS is asked from it.
# In C++, C, Go, Rust and EVM the driver may be an older one that the project vendors, which does not look: then every value is meant.
same_alone() { # a JSON array of "`same` alone: <place> (<type>)" and "`same` and the text of show_state: <type>"
  { case "$lang" in cpp|go|rust|evm) [ ! -f "${BIN:-}" ] || driver_looks \
      || echo "diff-oracle: NOTE compared by \`same\` alone: every value ($(jq -r --arg l "$lang" 'if $l == "cpp" or $l == "go" then "the vendored driver of commit \(.["diff_oracle_template.cpp"].cited_commit // "unknown")"
           elif .["fv_diff.rs"].cited_commit then "the vendored fv_diff.rs of commit \(.["fv_diff.rs"].cited_commit)" else "a driver that is not this release\u0027s" end' <<< "${VENDORED_JSON:-null}") does not look at the values itself)" ;; esac
  cat "$RUN/replay.log" "$RUN/campaign.log" "$RUN/retain-replay.log" "$RUN/merge.log" "$RUN"/look-*.log 2> /dev/null; } \
    | grep -aoE 'diff-oracle: NOTE compared by .*' | sed 's/^diff-oracle: NOTE compared by //' | LC_ALL=C sort -u \
    | case "$lang" in cpp|go|rust|evm|jvm) sed -E "/^\`same\` and the text of /s/\$/ (the texts were compared for $([ "$LOOKED" = "$TO_LOOK" ] && echo "the $LOOKED" || echo "$LOOKED of the $TO_LOOK") inputs of the replay, not for every input of the campaign)/" ;; *) cat ;; esac \
    | jq -Rcs 'split("\n") | map(select(. != "")) | (map(select(startswith("`same` and the text of "))) + map(select(startswith("`same` and the text of ") | not))) | .[:40] + (if length > 40 then ["`same` alone: \(length - 40) more places"] else [] end)'; }
ready_made_said() { # the line behind a PASS, or nothing
  jq -r --arg l "$lang" --arg w "$LINK_WHY" 'if . == null then (if $w != "" then "which libraries it took is not known: " + $w else empty end)
    elif length == 0 then empty
    else ([.[] | "\(if .where == "elsewhere" then "" else .where + "/" end)\(.file)" + (if .kind == "shipped module" then " (the owner names it as shipped, in the place of \(.in_place_of))" else " (\(.kind))" end)]
          | (.[:12] | join(", ")) + (if length > 12 then " and \(length - 12) more" else "" end))
      + (if $l != "python" and any(.[]; .where != "elsewhere") then ". CLOSE will ask for --reduced-coverage REASON" else "" end) end' <<< "$READY_JSON" 2> /dev/null; }
expansion_c() { # expansion_c [ARGS...]: the expansion, its result in EXP_RC and EXP_OUT; expansion_refused judges it
  local t=() d; for d in "$LEAN_TC" "${FV_BUILD_SYSROOT:-}" "$(clang -print-resource-dir 2> /dev/null)"; do [ -z "$d" ] || t+=(--toolchain "$d"); done
  oracle_archive_args; rm -f -- "$RUN/ready-made.json"
  [ -z "${GD:-}" ] || t+=(--harness-made "$GD/impl.a")
  expansion_c_run --build "$RUN/build" --ready-out "$RUN/ready-made.json" --link-deps "$RUN/link/link.d" --link-dir "$LINK_DIR" --link-why "$LINK_WHY" "${t[@]}" "${OARGS[@]}" "$@"
  [ $EXP_RC -gt 1 ] || READY_JSON=$(jq -ce 'select(. == null or type == "array")' "$RUN/ready-made.json" 2> /dev/null) || [ "$READY_JSON" = null ] \
    || verdict 3 ERROR "the list of the libraries that the link took cannot be read (see $LOG)"
}
expansion_c_run() {
  EXP_OUT=$(capped_off python3 -I -B "$HERE/check_expansion.py" c --commands "$RUN/kept/compile_commands.json" \
        --own "$SRC_IMPL_DIR" --own "$cmake_dir" --own "$RUN/build" "${fvend[@]}" "$@" 2>&1); EXP_RC=$?
}
# The binding under the spec owner's signature: spec/coupling.pins in the locked project (scripts/coupling.py; control
# c174). A section for this binding must name every file of the fuzz directory and every --cmake-arg as they are: a
# different, missing or extra one is BLOCKED before anything is built. Without a section the campaign runs, fuzz.json says
# so, and CLOSE asks for a reason (--unsigned-binding). TON-TVM calls this in its lane, once its own facts are known.
BSIG_JSON=null
binding_signature() { # binding_signature [FACTS_JSON CACHE_FILES_JSON]
  local pin="$RUN/oracle_project/spec/coupling.pins" lk a=()
  lk=$(awk '$2 == "spec/coupling.pins" { print $1 }' "$lockc")
  if [ -n "$lk" ]; then
    [ -f "$pin" ] && [ ! -L "$pin" ] && [ "$(sha256sum < "$pin" | cut -d' ' -f1)" = "$lk" ] \
      || verdict 2 BLOCKED "spec/coupling.pins: the copy differs from the lock; not coupled"
    a=(--pins "$pin")
  fi
  printf '%s' "$SRC_REC" > "$RUN/binding-record.json"
  BSIG_JSON=$(python3 -I "$HERE/../scripts/coupling.py" check "${a[@]}" --lang "$lang" --target "$target" --src "$RUN/binding-record.json" \
    --project "$proj" --lock "$lockc" --cmake-args "$CMAKE_ARGS_JSON" --facts "${1:-{\}}" --cache "${2:-{\}}" 2>> "$LOG") && [ -n "$BSIG_JSON" ] \
    || { BSIG_JSON=null; verdict 3 ERROR "spec/coupling.pins could not be checked (see $LOG)"; }
  [ "$(jq -r .state <<< "$BSIG_JSON")" != mismatch ] \
    || verdict 2 BLOCKED "spec/coupling.pins: $(jq -r '.problems | join("; ")' <<< "$BSIG_JSON" | brief 600); not coupled"
}
[ "$lang" = ton-tvm ] || binding_signature
BIN_CLS=""; CLS_FILE=()
case "$lang" in
  cpp)
    cfg+=(-DIMPL_DIR="$SRC_IMPL_DIR")   # always: never the CMakeLists' own default, which the record would not name
    if ! { capped_off cmake "${cfg[@]}" -DCMAKE_EXPORT_COMPILE_COMMANDS=ON && commands_kept \
           && capped_off cmake --build "$RUN/build" --target "$target" -j "$FV_JOBS"; } >> "$LOG" 2>&1; then
      verdict 3 ERROR "fuzzer build failed (see $LOG)"
    fi
    configured_unchanged
    relink
    bin_locked   # before the classify build: no later step of the project can replace what the campaign runs
    wr=(); IFS=: read -r -a jw <<< "$FV_JAIL_RW"; for w in "${jw[@]}"; do wr+=(--writable "$w"); done
    expansion_c --read-out "$RUN/fuzz-only-read.json" --cmake-list "$RUN/kept/Makefile.cmake" "${wr[@]}"
    fuzz_only_read
    expansion_refused $EXP_RC "$EXP_OUT"
    names_apart
    # The labels-only classify build is optional: without it (e.g. an older vendored
    # LeanOracle.cmake) the run is simply not classified. It never affects the verdict.
    if capped_off cmake --build "$RUN/build" --target "${target}_classify" -j "$FV_JOBS" >> "$RUN/build-classify.log" 2>&1 \
       && [ -x "$RUN/build/${target}_classify" ]; then
      BIN_CLS="$RUN/build/${target}_classify"
    fi
    ;;
  go)
    # Go (see the header and docs/LANGUAGES.md): the module is built by the pinned toolchain as a libFuzzer-instrumented
    # c-archive and linked into the C++ comparison loop, as cpp is.
    # The site file's exports reach this script's environment (the clean re-exec keeps only the caller's allowlisted
    # names). A GO* or CGO_* name among them would reach the Go runtime of every fuzz process (GODEBUG, GOTRACEBACK,
    # GOGC, GOMEMLIMIT, GOMAXPROCS) or a go command run without env -i: ERROR, never silently used.
    gox=$(compgen -e | grep -E '^GO[A-Z0-9]*$|^CGO_' | LC_ALL=C sort | tr '\n' ' ')   # Go's own names (not GOOGLE_*)
    [ -z "$gox" ] || verdict 3 ERROR "exported in the gate's environment (config/hosts.env?): ${gox% }; they would reach the go command or the Go runtime of the fuzz processes: unset them"
    gh="${FV_GO_HOME:-$FV_ROOT/go-$FV_GO_VERSION}"; env_path go_home "$gh"
    [ -x "$gh/bin/go" ] && [ ! -L "$gh" ] || verdict 3 ERROR "Go not installed at $gh, or it is a link (docs/LANGUAGES.md)"
    [[ "${FV_GO_TREE_SHA256:-}" =~ ^[0-9a-f]{64}$ ]] || verdict 3 ERROR "FV_GO_TREE_SHA256 is not set to a sha256 (config/pins.env): the Go toolchain must be pinned"
    env_tree go "$gh" "$FV_GO_TREE_SHA256"
    impl_dir="$SRC_IMPL_DIR"
    [ -f "$impl_dir/go.mod" ] || verdict 3 ERROR "no go.mod in the Go implementation directory $impl_dir"
    # Three layers refuse what the fuzz build would not instrument, or would build differently from production, each
    # with its own label in the detail: "go source check" (fuzz/go/check_sources.py, a first pass over the files),
    # "go parser check" (the preambles as the Go toolchain's parser reads them) and "go list check" (the go command's
    # own view of the build).
    if ! gsrc=$(python3 -I "$HERE/go/check_sources.py" "$impl_dir" 2>&1); then
      verdict 3 ERROR "go source check: the Go implementation holds what the fuzz build would not instrument or would build differently: $(head -3 <<< "$gsrc" | tr '\n' ';' | brief 600)"
    fi
    gcgo=$(sed -n 's/^cgo: //p' <<< "$gsrc")   # the files whose import "C" and preamble were checked
    GD="$RUN/go"
    rm -rf -- "${GD:?}" && [ ! -e "$GD" ] || verdict 3 ERROR "cannot remove the previous run's $GD"
    mkdir -p "$GD/home" "$GD/gopath" "$GD/modcache" "$GD/cache" || verdict 3 ERROR "cannot create $GD"
    # The whole environment of the go command, nothing inherited (env -i): no name the gate's environment holds reaches
    # it (XDG_CONFIG_HOME, CPATH, CC, ...), nor a go/env file under the caller's HOME, nor a go.work in a parent directory.
    goenv=(env -i HOME="$GD/home" PATH="$gh/bin:$FV_CLEAN_PATH" LC_ALL=C.UTF-8 TMPDIR="$TMPDIR" GOTMPDIR="$TMPDIR"
           GOROOT="$gh" GOTOOLCHAIN=local GOENV=off GOWORK=off GOFLAGS= GOPROXY=off GOSUMDB=off
           GOPATH="$GD/gopath" GOMODCACHE="$GD/modcache" GOCACHE="$GD/cache" CGO_ENABLED=1 CC=clang CXX=clang++)
    # The settings the go command sees, in the build's directory and environment, before the build: GOWORK "off" (no
    # go.work is read), GOENV empty (no go/env file), GOFLAGS and GOEXPERIMENT empty, GOPROXY "off", GOTOOLCHAIN "local",
    # the cgo flags at their defaults, GOMOD the module's own go.mod, GOPATH, GOMODCACHE and GOCACHE this run's, and the
    # pinned Go version. Anything else, or no answer, is ERROR. Recorded in fuzz.json.
    gv=$(cd "$impl_dir" && capped_off "${goenv[@]}" "$gh/bin/go" env -json GOVERSION GOROOT GOFLAGS GOPROXY GOSUMDB GOTOOLCHAIN \
           GOENV GOWORK GOMOD GOPATH GOMODCACHE GOCACHE GOTMPDIR GOEXPERIMENT CGO_ENABLED CC CXX CGO_CFLAGS CGO_CPPFLAGS \
           CGO_CXXFLAGS CGO_LDFLAGS 2>> "$LOG") || verdict 3 ERROR "go env failed in the build's environment (see $LOG)"
    jq -e 'type == "object" and (.GOVERSION | type) == "string"' <<< "$gv" > /dev/null 2>&1 \
      || verdict 3 ERROR "go env gave no settings object in the build's environment (see $LOG)"
    gbad=$(jq -r --arg g "$GD" --arg m "$impl_dir/go.mod" --arg v "go$FV_GO_VERSION" '[
        (if .GOVERSION != $v then "GOVERSION=\(.GOVERSION) (pinned \($v))" else empty end),
        (if .GOFLAGS != "" then "GOFLAGS=\(.GOFLAGS)" else empty end), (if .GOEXPERIMENT != "" then "GOEXPERIMENT=\(.GOEXPERIMENT)" else empty end),
        (if .GOPROXY != "off" then "GOPROXY=\(.GOPROXY)" else empty end), (if .GOWORK != "off" then "GOWORK=\(.GOWORK)" else empty end),
        (if .GOENV != "" then "GOENV=\(.GOENV)" else empty end), (if .GOTOOLCHAIN != "local" then "GOTOOLCHAIN=\(.GOTOOLCHAIN)" else empty end),
        (if .CGO_ENABLED != "1" then "CGO_ENABLED=\(.CGO_ENABLED)" else empty end), (if .CC != "clang" then "CC=\(.CC)" else empty end), (if .CXX != "clang++" then "CXX=\(.CXX)" else empty end),
        (if .CGO_CFLAGS != "-O2 -g" then "CGO_CFLAGS=\(.CGO_CFLAGS)" else empty end), (if .CGO_CPPFLAGS != "" then "CGO_CPPFLAGS=\(.CGO_CPPFLAGS)" else empty end),
        (if .CGO_CXXFLAGS != "-O2 -g" then "CGO_CXXFLAGS=\(.CGO_CXXFLAGS)" else empty end), (if .CGO_LDFLAGS != "-O2 -g" then "CGO_LDFLAGS=\(.CGO_LDFLAGS)" else empty end),
        (if .GOMOD != $m then "GOMOD=\(.GOMOD)" else empty end), (if .GOPATH != "\($g)/gopath" then "GOPATH=\(.GOPATH)" else empty end),
        (if .GOMODCACHE != "\($g)/modcache" then "GOMODCACHE=\(.GOMODCACHE)" else empty end),
        (if .GOCACHE != "\($g)/cache" then "GOCACHE=\(.GOCACHE)" else empty end)] | join(" ")' <<< "$gv") \
      || verdict 3 ERROR "the go settings could not be checked (jq failed on the go env output)"
    [ -z "$gbad" ] || verdict 3 ERROR "the go command would not run with the harness's settings: $gbad"
    # The preambles as the Go toolchain's own parser reads them (fuzz/go/cgo_preamble.go, built by the pinned go in the
    # build's environment): the files importing "C" must be exactly the ones check_sources.py checked, and every
    # preamble line must be blank or #include <name> of a system header (a relative name). Anything else is ERROR.
    # The reader is built as a module of its own (its own go.mod, in its own directory), so no go.mod above the run's
    # directory can become its main module.
    mkdir -p "$GD/reader" && cp -- "$HERE/go/cgo_preamble.go" "$GD/reader/" \
      && printf 'module fvcgopreamble\n\ngo 1.21\n' > "$GD/reader/go.mod" || verdict 3 ERROR "cannot set up the cgo preamble reader in $GD/reader"
    (cd "$GD/reader" && capped_off "${goenv[@]}" "$gh/bin/go" build -o "$GD/cgo_preamble" .) >> "$LOG" 2>&1 \
      || verdict 3 ERROR "the cgo preamble reader could not be built (see $LOG)"
    gpre=$(capped_off "${goenv[@]}" "$GD/cgo_preamble" "$impl_dir" 2>> "$LOG") \
      || verdict 3 ERROR "the Go parser could not read every file of $impl_dir: $(jq -r 'select(.error) | "\(.file): \(.error)"' <<< "$gpre" 2>/dev/null | head -1 | cut -c1-150)"
    gpbad=$(jq -rs --arg c "$gcgo" '($c | split("\n") | map(select(. != "")) | sort) as $checked
        | (map(.file) | sort) as $seen
        | (if $seen != ($checked | unique) or ($seen | length) != ($seen | unique | length)
             then ["the files importing \"C\" (\($seen | join(","))) are not the ones checked (\($checked | join(",")))"] else [] end)
          + [.[] | .file as $f | .preamble | split("\n")[]
             | select((test("^\\s*(#include\\s*<[A-Za-z0-9_][A-Za-z0-9_.+-]*(/[A-Za-z0-9_][A-Za-z0-9_.+-]*)*>\\s*)?$") | not) or contains(".."))
             | "\($f): preamble line \(.[0:80])"]
        | .[]' <<< "$gpre") || verdict 3 ERROR "the preambles could not be checked (jq failed)"
    [ -z "$gpbad" ] || verdict 3 ERROR "go parser check: the Go parser reads a cgo preamble the fuzz build does not instrument: $(head -2 <<< "$gpbad" | tr '\n' ';' | brief 600)"
    # The go command's own view of what it will build, before the build (go list -deps, the build's environment, flags
    # and tags): every non-standard package must lie inside the implementation directory (physical path, whole
    # components; a replace by a directory elsewhere is ERROR), may hold no C, C++, assembly, other non-Go or .syso
    # files and no #cgo flags, and its cgo files must be exactly ones whose canonical import "C" and preamble
    # check_sources.py checked. A requirement that is not vendored fails here (-mod=vendor: inconsistent vendoring).
    GLIST_FIELDS=ImportPath,Dir,Standard,CgoFiles,CFiles,CXXFiles,HFiles,SFiles,SysoFiles,MFiles,FFiles,SwigFiles,SwigCXXFiles,CgoCFLAGS,CgoCPPFLAGS,CgoCXXFLAGS,CgoFFLAGS,CgoLDFLAGS,CgoPkgConfig
    glist=$(cd "$impl_dir" && capped_off "${goenv[@]}" "$gh/bin/go" list -mod=vendor -tags=libfuzzer -deps -json="$GLIST_FIELDS" . 2>> "$LOG") \
      || verdict 3 ERROR "go list failed in the build's environment (see $LOG). If a module is missing or vendor/ does not fit go.mod, run \"go mod vendor\" in the implementation directory"
    gpk=$(jq -sc '[.[] | select(.Standard | not)]' <<< "$glist") || verdict 3 ERROR "go list gave no package list (see $LOG)"
    gdirs=$(jq -r '.[].Dir' <<< "$gpk") || verdict 3 ERROR "go list gave no package directories (see $LOG)"
    gout=""; GDEPS_JSON="[]"
    while IFS= read -r d; do
      [ -n "$d" ] || continue
      r=$(realpath -e -- "$d" 2>/dev/null) || { gout+="$d (unresolvable) "; continue; }
      case "$r/" in "$impl_dir"/*) GDEPS_JSON=$(jq -c --arg p "${r#"$impl_dir"}" '. + [if $p == "" then "." else ("." + $p) end]' <<< "$GDEPS_JSON") ;;
                    *) gout+="$r " ;; esac
    done <<< "$gdirs"
    [ -z "$gout" ] || verdict 3 ERROR "go list check: the Go build would compile packages from outside the implementation directory: ${gout% } (vendor them)"
    [ "$GDEPS_JSON" != "[]" ] || verdict 3 ERROR "go list named no package of the implementation directory (see $LOG)"
    gcbad=$(jq -r '.[] | . as $p | ["CFiles","CXXFiles","HFiles","SFiles","SysoFiles","MFiles","FFiles","SwigFiles","SwigCXXFiles",
                     "CgoCFLAGS","CgoCPPFLAGS","CgoCXXFLAGS","CgoFFLAGS","CgoLDFLAGS","CgoPkgConfig"][]
                   | select(($p[.] // []) | length > 0) | "\($p.ImportPath): \(.) \($p[.] | join(","))"' <<< "$gpk") \
      || verdict 3 ERROR "the go list output could not be checked (jq failed)"
    gcf=$(jq -r '.[] | .Dir as $d | (.CgoFiles // [])[] | "\($d)/\(.)"' <<< "$gpk") \
      || verdict 3 ERROR "the go list cgo files could not be read (jq failed)"
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      rel=${f#"$impl_dir"/}
      grep -qxF -- "$rel" <<< "$gcgo" || gcbad+=$'\n'"$rel: a cgo file whose import \"C\" and preamble were not checked"
    done <<< "$gcf"
    gcbad=$(sed '/^$/d' <<< "$gcbad")
    [ -z "$gcbad" ] || verdict 3 ERROR "go list check: the go command would build what the fuzz build does not instrument: $(head -3 <<< "$gcbad" | tr '\n' ';' | brief 600)"
    gosum() { cat "$impl_dir/go.mod" "$impl_dir/go.sum" 2>/dev/null | sha256sum | cut -d' ' -f1; }
    gm0=$(gosum)
    # -mod=vendor: dependencies come from vendor/ inside the implementation directory, hashed with the sources; a
    # requirement that is not vendored (a download, or a replace by a directory elsewhere) fails the build.
    # -buildvcs=false: no version-control stamp (git and the repository's configuration stay out of the build).
    GO_BUILD=(build -mod=vendor -buildvcs=false -tags=libfuzzer -buildmode=c-archive -gcflags=all=-d=libfuzzer -trimpath)
    if ! (cd "$impl_dir" && capped_off "${goenv[@]}" "$gh/bin/go" "${GO_BUILD[@]}" -o "$GD/impl.a" .) >> "$LOG" 2>&1; then
      verdict 3 ERROR "Go build of $impl_dir failed (see $LOG). A header that is not the system's is not found here: Go code that calls a C library of its own is not tested in this lane (docs/LANGUAGES.md, \"Go\")"
    fi
    [ "$(gosum)" = "$gm0" ] || verdict 3 ERROR "go.mod or go.sum changed during the build: dependencies must be pinned in the committed files"
    [ -f "$GD/impl.a" ] || verdict 3 ERROR "the Go build produced no archive at $GD/impl.a"
    # The archive's defined C-visible names. Any of them binds ahead of the same name in the shared C libraries, and
    # libFuzzer and the sanitizer runtimes call some names whenever one is defined (libFuzzer's weak __msan_unpoison
    # before every input, LLVMFuzzerCustomMutator, __lsan_is_turned_off, __sanitizer_report_error_summary, ...).
    # Two checks, each ERROR: (1) no name with a libFuzzer or sanitizer prefix (LLVMFuzzer*, __libfuzzer_*,
    # __sanitizer_*, __sancov_*, __asan_*, __lsan_*, __msan_*, __tsan_*, __ubsan_*, __dfsan_*); Go's instrumentation
    # only references the names it uses, so a clean archive defines none; (2) an allowlist: every name is the cgo
    # runtime's own (_cgo_*, x_cgo_*, _cgoexp_<hash>_<export>, crosscall1, crosscall2, fatalf, threadentry,
    # x_crosscall2_ptr) or a function the binding declares in an extern "C" block of binding.hpp (the Go code's
    # //export names it calls). nm must answer: an nm failure is ERROR, never "no names".
    command -v nm > /dev/null || verdict 3 ERROR "nm (binutils) is missing: the archive's exported symbols cannot be checked"
    gsyms=$(nm -g --defined-only "$GD/impl.a" 2> "$GD/nm.err") || verdict 3 ERROR "nm failed on the Go archive: $(head -1 "$GD/nm.err" | cut -c1-150)"
    [ -n "$gsyms" ] || verdict 3 ERROR "nm listed no symbol of the Go archive"
    gnames=$(awk 'NF >= 2 {print $NF}' <<< "$gsyms" | LC_ALL=C sort -u) || verdict 3 ERROR "the Go archive's names could not be listed"
    ghooks=$(grep -E '^(LLVMFuzzer|__(libfuzzer|sanitizer|sancov|asan|lsan|msan|tsan|ubsan|dfsan)_)' <<< "$gnames" | tr '\n' ' ')
    [ -z "$ghooks" ] || verdict 3 ERROR "the Go archive defines libFuzzer or sanitizer hooks: ${ghooks% }"
    [ -f "$cmake_dir/binding.hpp" ] || verdict 3 ERROR "no binding.hpp in $cmake_dir: the Go archive's exported names cannot be checked"
    gbind=$(python3 -I -c 'import re, sys
t = re.sub(r"//[^\n]*|/\*.*?\*/", "", open(sys.argv[1], encoding="utf-8", errors="replace").read(), flags=re.S)
names = set()
for blk in re.findall(r"extern\s+\"C\"\s*\{(.*?)\}", t, flags=re.S):
    names.update(re.findall(r"([A-Za-z_][A-Za-z0-9_]*)\s*\(", blk))
names.update(re.findall(r"extern\s+\"C\"\s+[^;{]*?([A-Za-z_][A-Za-z0-9_]*)\s*\(", t))
print("\n".join(sorted(names)))' "$cmake_dir/binding.hpp") || verdict 3 ERROR "the binding's extern \"C\" names could not be read from $cmake_dir/binding.hpp"
    gextra=$(GBIND="$gbind" awk 'BEGIN { n = split(ENVIRON["GBIND"], a, "\n"); for (i = 1; i <= n; i++) ok[a[i]] = 1 }
      !($0 in ok) && $0 !~ /^(_cgo_[A-Za-z0-9_]+|x_cgo_[A-Za-z0-9_]+|_cgoexp_[0-9a-f]+_[A-Za-z0-9_]+|crosscall1|crosscall2|fatalf|threadentry|x_crosscall2_ptr)$/' <<< "$gnames" | tr '\n' ' ') \
      || verdict 3 ERROR "the Go archive's names could not be checked (awk failed)"
    [ -z "$gextra" ] || verdict 3 ERROR "the Go archive defines C names that are neither the binding's (extern \"C\" in binding.hpp) nor the cgo runtime's: $(cut -c1-200 <<< "${gextra% }")"
    env_tree go "$gh" "$FV_GO_TREE_SHA256"   # again after the build: a toolchain that changed during it is ERROR too
    env_tool go "$(jq -r .GOVERSION <<< "$gv")"
    # The archive's sha256 changes with the module directory's path (the same sources elsewhere give another archive),
    # so it is no pin and no record field: logged only, marked informational.
    echo "go: archive $GD/impl.a sha256 $(sha256sum < "$GD/impl.a" | cut -d' ' -f1) (informational: depends on the module directory's path; not recorded)" >> "$LOG"
    # The Go runtime of every fuzz process: GOTRACEBACK set here (the goroutine line the "go panic" detail needs);
    # every other GO* name was refused above.
    export GOTRACEBACK=single
    EVM_JSON=$(jq -nc --arg v "$(jq -r .GOVERSION <<< "$gv")" --arg t "$(jq -r .trees.go.sha256 <<< "$ENV_JSON")" --arg m "$gm0" \
      --arg b "go ${GO_BUILD[*]}" --argjson e "$gv" --argjson d "$GDEPS_JSON" \
      '{toolchain: $v, toolchain_tree_sha256: $t, go_mod_sum_sha256: $m, build: $b, go_env: $e, package_dirs: $d,
        runtime_env: {GOTRACEBACK: "single"}}')
    cfg+=(-DGO_IMPL_ARCHIVE="$GD/impl.a")
    if ! { capped_off cmake "${cfg[@]}" -DCMAKE_EXPORT_COMPILE_COMMANDS=ON && commands_kept \
           && capped_off cmake --build "$RUN/build" --target "$target" -j "$FV_JOBS"; } >> "$LOG" 2>&1; then
      verdict 3 ERROR "fuzzer build failed (see $LOG)"
    fi
    configured_unchanged
    relink   # as for cpp: the binary is the harness's own link
    bin_locked
    expansion_c; expansion_refused $EXP_RC "$EXP_OUT"
    names_apart
    if capped_off cmake --build "$RUN/build" --target "${target}_classify" -j "$FV_JOBS" >> "$RUN/build-classify.log" 2>&1 \
       && [ -x "$RUN/build/${target}_classify" ]; then
      BIN_CLS="$RUN/build/${target}_classify"
    fi
    impl="$impl_dir"
    ;;
  rust|evm)
    rh="${FV_RUST_HOME:-$FV_ROOT/rust}"; env_path rust_home "$rh"
    # cargo runs under bwrap (scripts/lib.sh cargo_home_binds), resolved as for the TRON-TVM and TON-TVM lanes: checked
    # before anything of the build (the EVM lane's solc compile included)
    command -v bwrap > /dev/null && { offjail_args; bwrap "${OFFJ[@]}" -- true 2> /dev/null; } \
      || verdict 3 ERROR "cannot run bwrap (bwrap --unshare-net): the $lang build runs cargo under bwrap, its cache files in the run and the pinned Rust tree read-only"
    [ -x "$rh/cargo/bin/cargo-fuzz" ] || verdict 3 ERROR "cargo-fuzz not installed under $rh (docs/LANGUAGES.md)"
    impl_dir="$SRC_IMPL_DIR"
    # The comparison loop is the harness's (fuzz/rust/fv_diff.rs): the target must use it.
    tsrc="$cmake_dir/fuzz_targets/$target.rs"
    [ -f "$tsrc" ] || verdict 3 ERROR "no fuzz target source $tsrc"
    if grep -q 'fuzz_target!' "$tsrc" || ! grep -q 'fv_diff_main!' "$tsrc"; then
      verdict 3 ERROR "the Rust fuzz target must end with fv_diff_main!(...) and define no fuzz_target! of its own (fuzz/rust/fv_diff.rs)"
    fi
    # Overflow checks and debug assertions cannot be switched off by the project.
    off=$( { grep -HnE '^[[:space:]]*(overflow-checks|debug-assertions)[[:space:]]*=[[:space:]]*false' "$cmake_dir/Cargo.toml" 2>/dev/null
             d="$cmake_dir"; while :; do
               for c in "$d/.cargo/config" "$d/.cargo/config.toml"; do
                 [ -f "$c" ] && grep -HnE '(overflow-checks|debug-assertions)[[:space:]]*=[[:space:]]*false|overflow-checks=off|debug-assertions=off' "$c"
               done
               [ "$d" = / ] && break; d=$(dirname "$d")
             done
             for c in "$rh/cargo/config" "$rh/cargo/config.toml"; do
               [ -f "$c" ] && grep -HnE '(overflow-checks|debug-assertions)[[:space:]]*=[[:space:]]*false|overflow-checks=off|debug-assertions=off' "$c"
             done; } | head -3)
    [ -z "$off" ] || verdict 3 ERROR "overflow checks or debug assertions switched off for the Rust build: $(echo "$off" | tr '\n' ' ')"
    while IFS= read -r v; do unset "$v"; done < <(env | sed -n 's/^\(CARGO_PROFILE_[A-Z0-9_]*\)=.*/\1/p')
    unset CARGO_ENCODED_RUSTFLAGS CARGO_BUILD_RUSTFLAGS
    # The project's cargo configuration names no program or library that would stand in for the pinned toolchain's or the
    # harness's (control c177): what a variable overrides, cargo_build sets; the rest is refused.
    keys=$(capped_off python3 -I -B "$HERE/rust/cargo_config.py" "$cmake_dir" 2>&1); krc=$?
    [ $krc -ne 1 ] || verdict 3 ERROR "the project's cargo configuration could put another program or library in the build: $(head -3 <<< "$keys" | tr '\n' ';' | brief 900)"
    [ $krc -eq 0 ] || verdict 3 ERROR "the project's cargo configuration cannot be judged: $(head -3 <<< "$keys" | tr '\n' ';' | brief 600)"
    xenv=()
    if [ "$lang" = evm ]; then
      solc="${FV_SOLC:-$FV_ROOT/evm/solc-$FV_SOLC_VERSION}"
      [ -x "$solc" ] || verdict 3 ERROR "solc not installed at $solc (docs/LANGUAGES.md)"; env_path solc "$solc"
      ssha=$(sha256sum < "$solc" | cut -d' ' -f1)
      [ "$ssha" = "$FV_SOLC_SHA256" ] || verdict 3 ERROR "solc at $solc is not the pinned build: sha256 $ssha, pinned $FV_SOLC_SHA256"
      if ! EVM_JSON=$(capped_off python3 -I "$HERE/evm/compile.py" --solc "$solc" --src-dir "$impl_dir" \
                      --fv-toml "$cmake_dir/fv.toml" --out "$RUN/evm" 2> "$RUN/evm-compile.err"); then
        EVM_JSON=null; verdict 3 ERROR "contract compilation failed: $(tail -1 "$RUN/evm-compile.err" | brief 600)"
      fi
      EVM_JSON=$(jq -c --arg s "$ssha" '. + {solc_sha256: $s}' <<< "$EVM_JSON")
      exp=$(jq -r .expect_runtime_sha256 <<< "$EVM_JSON"); got=$(jq -r .runtime_sha256 <<< "$EVM_JSON")
      [ -z "$exp" ] || [ "$exp" = "$got" ] \
        || verdict 2 BLOCKED "runtime bytecode sha256 $got differs from expect_runtime_sha256 $exp (fv.toml); not coupled"
      xenv=(FV_EVM_RS="$HERE/evm/fv_evm.rs" FV_EVM_CREATION="$RUN/evm/creation.bin" FV_EVM_RUNTIME="$RUN/evm/runtime.bin"
            FV_EVM_SPEC="$(jq -r .settings.evm_version <<< "$EVM_JSON")" CARGO_NET_OFFLINE=true)
    fi
    # cargo's writable files in the run, the pinned Rust tree read-only to it (scripts/lib.sh cargo_home_binds)
    cargo_home_binds "$rh" "$RUN/cargo-home" || verdict 3 ERROR "cannot set up the run's cargo home $RUN/cargo-home"
    # The toolchain by its own path, asked for outside the project: a rust-toolchain file there would name another.
    rtc=$(cd / && offjail_args && bwrap "${OFFJ[@]}" "${CARGO_BINDS[@]}" -- env -u RUSTUP_TOOLCHAIN RUSTUP_HOME="$rh/rustup" CARGO_HOME="$rh/cargo" "$rh/cargo/bin/rustc" --print sysroot 2>> "$LOG")
    [[ "$rtc" == /* ]] && [ -x "$rtc/bin/rustc" ] && [ -x "$rtc/bin/cargo" ] || verdict 3 ERROR "no Rust toolchain under $rh/rustup: rustc --print sysroot gives [$rtc]"
    RENV=(RUSTUP_HOME="$rh/rustup" CARGO_HOME="$rh/cargo" RUSTUP_TOOLCHAIN="$rtc" RUSTC="$rtc/bin/rustc" RUSTC_WRAPPER= RUSTC_WORKSPACE_WRAPPER=
          CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_LINKER=cc)
    for w in rustc cargo; do   # the pinned release (config/pins.env)
      v="FV_${w^^}_VERSION"; got=$(cd / && offjail_args && bwrap "${OFFJ[@]}" "${CARGO_BINDS[@]}" -- env "${RENV[@]}" "$rtc/bin/$w" --version 2>> "$LOG")
      [ -n "${!v:-}" ] && [ "$got" = "${!v}" ] || verdict 3 ERROR "the Rust toolchain $rtc is not the pinned one: its $w says [${got:0:120}], pinned [${!v:-nothing}] (config/pins.env, docs/LANGUAGES.md)"
    done
    cargo_build() { # cargo_build TARGET_DIR EXTRA_RUSTFLAGS [NAME=VALUE for cargo]
      (cd "$cmake_dir" && offjail_args && capped bwrap "${OFFJ[@]}" "${CARGO_BINDS[@]}" -- env "${RENV[@]}" PATH="$rh/cargo/bin:$PATH" CARGO_NET_OFFLINE=true \
         FV_ORACLE_LIB_DIR="${so%/*}" FV_ORACLE_LIB="${target}_oracle" FV_IMPL_DIR="$impl_dir" \
         FV_DIFF_RS="$HERE/rust/fv_diff.rs" "${xenv[@]}" "${@:3}" RUSTFLAGS="-C overflow-checks=on -C debug-assertions=on$2" \
         cargo fuzz build -a --fuzz-dir "$cmake_dir" --target-dir "$1" "$target")
    }
    env_tool rustc "$(offjail_args; bwrap "${OFFJ[@]}" "${CARGO_BINDS[@]}" -- env "${RENV[@]}" "$rtc/bin/rustc" -vV 2>/dev/null | tr '\n' ' ')"
    TSRC_SHA=$(sha256sum < "$tsrc" | cut -d' ' -f1)  # the fv_class! sources as built (classify_report.py checks them)
    CLS_FILE=("--classes-file" "$tsrc" "--classes-file-sha256" "$TSRC_SHA")
    lock0=$(sha256sum < "$cmake_dir/Cargo.lock" 2>/dev/null)
    # The compiler goes through fuzz/check_expansion.py: it expands each crate of the project twice and stops at a difference.
    # A reused --out: cargo would link nothing anew, and the records would be an earlier run's.
    rm -rf -- "${RUN:?}/expansion" "$RUN/cargo-target"; [ ! -e "$RUN/expansion" ] && [ ! -e "$RUN/cargo-target" ] \
      || verdict 3 ERROR "cannot remove the previous run's $RUN/expansion and $RUN/cargo-target"
    mkdir -p "$RUN/expansion"; unset RUSTC_WRAPPER RUSTC_WORKSPACE_WRAPPER CARGO_BUILD_RUSTC_WRAPPER CARGO_BUILD_RUSTC_WORKSPACE_WRAPPER
    # It also makes fuzz/check_names.py the linker of the fuzz target: no C name of the oracle is one of anything else in it.
    printf '#!/bin/sh\nexec python3 -I -B %q rustc --out %q --own %q --own %q --linker %q --linker-crate %q -- "$@"\n' \
      "$HERE/check_expansion.py" "$RUN/expansion" "$impl_dir" "$cmake_dir" "$RUN/expansion/fv-cc" "${target//-/_}" > "$RUN/expansion/rustc"
    printf '#!/bin/sh\nexec python3 -I -B %q rustlink --crate %q --impl %q --oracle-archive %q --lean %q --json %q --findings %q -- "${FV_REAL_LINKER:?}" "$@"\n' \
      "$HERE/check_names.py" "${target//-/_}" "$impl_dir" "$RUN/oracle-library/lib${target}_oracle.so" "$LEAN_TC" "$RUN/expansion/names.json" "$RUN/expansion/names.findings" > "$RUN/expansion/fv-cc"
    chmod +x "$RUN/expansion/rustc" "$RUN/expansion/fv-cc"
    { capped_off cmake "${cfg[@]}" && capped_off cmake --build "$RUN/build" --target "${target}_oracle" -j "$FV_JOBS"; } >> "$LOG" 2>&1 \
      || verdict 3 ERROR "fuzzer build failed (see $LOG)"
    oracle_library   # before cargo: the build scripts it runs are the project's code
    cargo_build "$RUN/cargo-target" "" RUSTC_WRAPPER="$RUN/expansion/rustc" CARGO_PROFILE_RELEASE_LTO=off >> "$LOG" 2>&1; brc=$?
    [ ! -s "$RUN/expansion/failed" ] || expansion_refused 2 "$(cat "$RUN/expansion/failed")"
    [ ! -s "$RUN/expansion/findings" ] || expansion_refused 1 "$(cat "$RUN/expansion/findings")"
    [ ! -s "$RUN/expansion/names.findings" ] || names_shared "$(head -2 "$RUN/expansion/names.findings" | tr '\n' ';' | brief 900)"
    [ $brc -eq 0 ] || verdict 3 ERROR "fuzzer build failed (see $LOG)"
    CNAMES_JSON=$(jq -ce 'select(.files_compared > 0 and .traced > 0)' "$RUN/expansion/names.json" 2> /dev/null) \
      || { CNAMES_JSON=null; verdict 3 ERROR "C name check failed: the link of $target left no record of it"; }
    grep -q "^crate ${target//-/_}: " "$RUN/expansion/compared" 2> /dev/null || expansion_refused 2 "the crate $target (${target//-/_}) was not expanded"   # cargo names the crate with _
    expansion_refused 0 "$(cat "$RUN/expansion/compared")"
    if [ "$lang" = evm ] && { [ ! -f "$cmake_dir/Cargo.lock" ] || [ "$(sha256sum < "$cmake_dir/Cargo.lock")" != "$lock0" ]; }; then
      verdict 3 ERROR "Cargo.lock is missing or changed during the build: dependencies must be pinned in the committed Cargo.lock"
    fi
    BIN="$RUN/cargo-target/x86_64-unknown-linux-gnu/release/$target"
    [ -x "$BIN" ] || verdict 3 ERROR "cargo fuzz produced no binary at $BIN"
    bin_locked   # before the classify build, whose build scripts run again
    # The labels-only classify binary: a separate build with --cfg fv_classify (never compares).
    if [ "${FV_NO_CLASSIFY:-0}" != 1 ] && cargo_build "$RUN/cargo-target-classify" " --cfg fv_classify" CARGO_PROFILE_RELEASE_LTO=off >> "$RUN/build-classify.log" 2>&1 \
       && [ -x "$RUN/cargo-target-classify/x86_64-unknown-linux-gnu/release/$target" ]; then
      BIN_CLS="$RUN/cargo-target-classify/x86_64-unknown-linux-gnu/release/$target"
    fi
    impl="$impl_dir"
    ;;
  python)
    py="${FV_PY:-$FV_ROOT/py/venv/bin/python}"; env_path python "$py"
    { [ -x "$py" ] && "$py" -I -c 'import atheris' 2>/dev/null; } || verdict 3 ERROR "atheris not available to $py (docs/LANGUAGES.md)"
    env_tool python "$("$py" -I -c 'import sys, atheris; print(sys.version.split()[0], sys.prefix, "atheris", getattr(atheris, "__version__", "?"))' 2>&1)"
    env_tree python_venv "$(cd "$(dirname "$py")/.." && pwd -P)" "${FV_PY_TREE_SHA256:-}"
    impl_dir="$SRC_IMPL_DIR"
    bnd="$cmake_dir/binding.py"
    [ -f "$bnd" ] || verdict 3 ERROR "no Python binding $bnd"
    # The loop is the harness's (fuzz/python/fv_diff.py): the binding must not drive the fuzzer.
    if grep -qE '^[^#]*(def[[:space:]]+TestOneInput|atheris\.(Setup|Fuzz))' "$bnd"; then
      verdict 3 ERROR "the Python binding must not define TestOneInput or call atheris.Setup/Fuzz (fuzz/python/fv_diff.py drives the fuzzer)"
    fi
    # A compiled module runs in the place of the source of its name: refused, unless the owner's signed fv.toml names it as shipped.
    ready_signed=$(jq -r 'if .state == "signed" or (.state == "partial" and (.uncovered | index("fv.toml") | not)) then "yes" else "no" end' <<< "$BSIG_JSON" 2> /dev/null)
    READY_JSON=$("$py" -I -B "$HERE/python/compiled_modules.py" --impl "$impl_dir" --fv-toml "$cmake_dir/fv.toml" --signed "${ready_signed:-no}" 2> "$RUN/compiled-modules.err"); rc=$?
    cat -- "$RUN/compiled-modules.err" >> "$LOG"
    [ $rc -le 1 ] && [ -n "$READY_JSON" ] || { READY_JSON=null; verdict 3 ERROR "$(tail -1 "$RUN/compiled-modules.err" | brief 600)"; }
    [ $rc -eq 0 ] || verdict 3 ERROR "compiled module in the implementation: $(head -2 "$RUN/compiled-modules.err" | tr '\n' ';' | brief 700)"
    if ! { capped_off cmake "${cfg[@]}" && capped_off cmake --build "$RUN/build" --target "${target}_oracle" -j "$FV_JOBS"; } >> "$LOG" 2>&1; then
      verdict 3 ERROR "oracle build failed (see $LOG)"
    fi
    oracle_library
    BIN="$RUN/fuzz-$target"
    # FV_SELF: libFuzzer re-executes argv[0] for the corpus merge; fv_diff.py makes that this wrapper.
    # pycache_prefix, a path that cannot be: Python would run a compiled file in __pycache__ in the place of the source beside it.
    printf '#!/bin/sh\nexec env FV_HARNESS_PY= FV_SELF=%q FV_BINDING=%q FV_IMPL_DIR=%q FV_ORACLE_SO=%q %q -B -X pycache_prefix=/dev/null/none -I %q "$@"\n' \
      "$BIN" "$bnd" "$impl_dir" "$so" "$py" "$HERE/python/fv_diff.py" > "$BIN"
    chmod +x "$BIN"
    # The labels-only replay (fuzz/python/fv_classify.py): its own wrapper, never the implementation.
    if [ "${FV_NO_CLASSIFY:-0}" != 1 ]; then
      BIN_CLS="$RUN/classify-$target"
      # Fixed string hashing (PYTHONHASHSEED=0), so that the retained set does not also vary with it; every other PYTHON*
      # variable of the caller is removed (-s -P instead of -I, which would also ignore PYTHONHASHSEED).
      printf '#!/bin/sh\nfor v in $(env | sed -n "s/^\\(PYTHON[A-Za-z0-9_]*\\)=.*/\\1/p"); do unset "$v"; done\nPYTHONHASHSEED=0 exec env FV_HARNESS_PY= FV_BINDING=%q FV_ORACLE_SO=%q FV_CLASSES_PY=%q %q -B -X pycache_prefix=/dev/null/none -s -P %q "$@"\n' \
        "$bnd" "$so" "$cmake_dir/classes.py" "$py" "$HERE/python/fv_classify.py" > "$BIN_CLS"
      chmod +x "$BIN_CLS"
      CLS_FILE=(--classes-file "$cmake_dir/classes.py")
    fi
    impl="$impl_dir"
    ;;
  tron-tvm)
    py="${FV_PY:-$FV_ROOT/py/venv/bin/python}"; env_path python "$py"
    { [ -x "$py" ] && "$py" -I -c 'import atheris' 2>/dev/null; } || verdict 3 ERROR "atheris not available to $py (docs/LANGUAGES.md)"
    th="${FV_TRON_TVM_HOME:-$FV_ROOT/tron-tvm}"; jdk="$th/$FV_TRON_TVM_JDK"; jt="$th/java-tron"
    [ -x "$jdk/bin/java" ] && [ -f "$th/framework-test-classpath.txt" ] || verdict 3 ERROR "TRON-TVM reference executor not installed under $th (docs/LANGUAGES.md)"
    command -v bwrap > /dev/null && { offjail_args; bwrap "${OFFJ[@]}" -- true 2> /dev/null; } \
      || verdict 3 ERROR "cannot create a network namespace (bwrap --unshare-net): the TRON-TVM must run offline"
    old=$(compgen -v | grep '^FV_TVM_' | tr '\n' ' ')   # the pack's names before the TRON-TVM rename: never silently ignored
    [ -z "$old" ] || verdict 3 ERROR "old variable name(s) set: ${old% } (renamed to FV_TRON_TVM_*; set the new names in config/pins.env or hosts.env)"
    for v in FV_TRON_TVM_CLASSPATH_SHA256 FV_TRON_TVM_JDK_TREE_SHA256 FV_TRON_TVM_NODE_CONFIG_SHA256; do
      [[ "${!v:-}" =~ ^[0-9a-f]{64}$ ]] || verdict 3 ERROR "$v is not set to a sha256 (config/pins.env): the executed TRON-TVM build must be pinned"
    done
    for v in JAVA_TOOL_OPTIONS _JAVA_OPTIONS JDK_JAVA_OPTIONS LD_PRELOAD LD_LIBRARY_PATH; do
      [ -z "${!v+x}" ] || verdict 3 ERROR "$v is set in the environment ('${!v}'): it would change the reference executor; unset it"
    done
    jtc=$(git -C "$jt" rev-parse HEAD 2>/dev/null)
    [ "$jtc" = "$FV_JAVA_TRON_COMMIT" ] || verdict 3 ERROR "java-tron at $jt is ${jtc:-not a git tree}, pinned $FV_JAVA_TRON_COMMIT"
    # --no-optional-locks: git status must not refresh and rewrite the pinned tree's index (its stat cache)
    [ -z "$(git --no-optional-locks -C "$jt" status --porcelain --untracked-files=no 2>/dev/null)" ] || verdict 3 ERROR "java-tron tree at $jt has local changes"
    solc="${FV_TRON_SOLC:-$th/tron-solc-$FV_TRON_SOLC_VERSION}"
    [ -x "$solc" ] || verdict 3 ERROR "TRON solc not installed at $solc (docs/LANGUAGES.md)"; env_path tron_solc "$solc"; env_path tron_tvm_home "$th"
    ssha=$(sha256sum < "$solc" | cut -d' ' -f1)
    [ "$ssha" = "$FV_TRON_SOLC_SHA256" ] || verdict 3 ERROR "TRON solc at $solc is not the pinned build: sha256 $ssha, pinned $FV_TRON_SOLC_SHA256"
    impl_dir="$SRC_IMPL_DIR"
    bnd="$cmake_dir/binding.py"
    [ -f "$bnd" ] || verdict 3 ERROR "no Python binding $bnd"
    if grep -qE '^[^#]*(def[[:space:]]+TestOneInput|atheris\.(Setup|Fuzz))' "$bnd"; then
      verdict 3 ERROR "the Python binding must not define TestOneInput or call atheris.Setup/Fuzz (fuzz/python/fv_diff.py drives the fuzzer)"
    fi
    mkdir -p "$RUN/tron-tvm"
    if ! EVM_JSON=$(capped_off python3 -I "$HERE/evm/compile.py" --section tron-tvm --solc "$solc" --src-dir "$impl_dir" \
                    --fv-toml "$cmake_dir/fv.toml" --out "$RUN/tron-tvm" 2> "$RUN/tron-tvm-compile.err"); then
      EVM_JSON=null; verdict 3 ERROR "contract compilation failed: $(tail -1 "$RUN/tron-tvm-compile.err" | brief 600)"
    fi
    exp=$(jq -r .expect_runtime_sha256 <<< "$EVM_JSON"); got=$(jq -r .runtime_sha256 <<< "$EVM_JSON")
    [ -z "$exp" ] || [ "$exp" = "$got" ] \
      || verdict 2 BLOCKED "runtime bytecode sha256 $got differs from expect_runtime_sha256 $exp (fv.toml); not coupled"
    od -An -v -tx1 "$RUN/tron-tvm/creation.bin" | tr -d ' \n' > "$RUN/tron-tvm/creation.hex"
    od -An -v -tx1 "$RUN/tron-tvm/runtime.bin" | tr -d ' \n' > "$RUN/tron-tvm/runtime.hex"
    cp=$(cat "$th/framework-test-classpath.txt")
    # The executor as built, pinned: every classpath entry must lie under the TRON-TVM home (no stale
    # path elsewhere can run); jars by sha256, directories (java-tron's build/classes and resources with
    # config-test.conf) by the sha256 of their file manifest, paths taken relative to the home, so the
    # manifest's sha256 is the same on any host. The JDK by the sha256 of its whole tree. Both must equal
    # FV_TRON_TVM_CLASSPATH_SHA256 / FV_TRON_TVM_JDK_TREE_SHA256 (config/pins.env), else ERROR.
    # A tree's sha256: every regular file's sha256, and every symbolic link's target (a link cannot
    # point somewhere unhashed without changing the value).
    tree_sha() { (cd "$1" && { find . -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum
                                find . -type l -printf 'link %p -> %l\n' | LC_ALL=C sort; }) | sha256sum | cut -d' ' -f1; }
    thr=$(readlink -f "$th")
    tr ':' '\n' <<< "$cp" | while read -r e; do
      [ -n "$e" ] || continue
      r=$(readlink -f "$e" 2>/dev/null || echo "$e")
      case "$r" in "$thr"/*) ;; *) echo "outside  $e"; continue ;; esac
      if [ -f "$r" ]; then echo "$(sha256sum < "$r" | cut -d' ' -f1)  ${r#$thr/}"
      elif [ -d "$r" ]; then echo "$(tree_sha "$r")  ${r#$thr/}/"
      else echo "absent  $e"; fi
    done > "$RUN/tron-tvm/classpath.manifest"
    grep -q '^outside ' "$RUN/tron-tvm/classpath.manifest" && verdict 3 ERROR "TRON-TVM classpath entries outside $th: $(grep '^outside ' "$RUN/tron-tvm/classpath.manifest" | head -3 | tr '\n' ' ')"
    grep -q '^absent ' "$RUN/tron-tvm/classpath.manifest" && verdict 3 ERROR "TRON-TVM classpath entries missing: $(grep '^absent ' "$RUN/tron-tvm/classpath.manifest" | head -3 | tr '\n' ' ')"
    cpsha=$(sha256sum < "$RUN/tron-tvm/classpath.manifest" | cut -d' ' -f1)
    jdksha=$(tree_sha "$jdk")
    [ "$cpsha" = "$FV_TRON_TVM_CLASSPATH_SHA256" ] \
      || verdict 3 ERROR "the TRON-TVM executor's classpath (manifest sha256 $cpsha) is not the pinned build ($FV_TRON_TVM_CLASSPATH_SHA256)"
    [ "$jdksha" = "$FV_TRON_TVM_JDK_TREE_SHA256" ] \
      || verdict 3 ERROR "the JDK tree at $jdk (sha256 $jdksha) is not the pinned one ($FV_TRON_TVM_JDK_TREE_SHA256)"
    mkdir -p "$RUN/tron-tvm/drv"
    if ! capped_off "$jdk/bin/javac" -nowarn -encoding UTF-8 -cp "$cp" -d "$RUN/tron-tvm/drv" "$HERE/tron-tvm/FvTronTvmDriver.java" > "$RUN/tron-tvm/javac.log" 2>&1; then
      verdict 3 ERROR "TRON-TVM driver build failed (see $RUN/tron-tvm/javac.log)"
    fi
    prof=$(python3 -I -c 'import sys, tomllib
try: print(tomllib.load(open(sys.argv[1], "rb")).get("tron-tvm", {}).get("profile", ""))
except OSError: print("")' "$cmake_dir/fv.toml")
    pf="$HERE/tron-tvm/profiles/$prof.json"; pm="$HERE/tron-tvm/profiles/$prof.meta.json"
    [[ "$prof" =~ ^[a-z0-9][a-z0-9._-]*$ ]] && [ -f "$pf" ] && [ -f "$pm" ] \
      || verdict 3 ERROR "[tron-tvm] profile must name a chain-parameter profile in fuzz/tron-tvm/profiles/ (got '$prof')"
    psha=$(sha256sum < "$pf" | cut -d' ' -f1)
    [ "$psha" = "$(jq -r .sha256 "$pm")" ] || verdict 3 ERROR "chain-parameter profile $prof.json is not the recorded one: sha256 $psha, recorded $(jq -r .sha256 "$pm")"
    # The JVM loads only the pinned JDK's own extension directory and no preloaded or extra libraries.
    printf '#!/bin/sh\ncd "$1" || exit 2\nexec env -u LD_PRELOAD -u LD_LIBRARY_PATH %q -Xmx4g -Djava.ext.dirs=%q -cp %q FvTronTvmDriver "$1" %q 2>> %q\n' "$jdk/bin/java" "$jdk/jre/lib/ext" "$RUN/tron-tvm/drv:$cp" \
      "$pf" "$RUN/tron-tvm/driver.log" > "$RUN/tron-tvm/driver.sh"
    chmod +x "$RUN/tron-tvm/driver.sh"
    EVM_JSON=$(jq -c --arg s "$ssha" --arg jt "$jtc" --arg jdk "$FV_TRON_TVM_JDK" --arg prof "$prof" --arg psha "$psha" --argjson pmeta "$(cat "$pm")" \
      --arg jv "$("$jdk/bin/java" -version 2>&1 | sed -n 2p)" --arg ds "$(sha256sum < "$HERE/tron-tvm/FvTronTvmDriver.java" | cut -d' ' -f1)" \
      --arg cs "$(sha256sum < "$HERE/tron-tvm/fv_tron_tvm.py" | cut -d' ' -f1)" \
      --arg cpsha "$cpsha" --arg jdksha "$jdksha" \
      '{executor: "java-tron TRON-TVM (reference)", java_tron_commit: $jt, jdk: $jdk, jdk_version: $jv, jdk_tree_sha256: $jdksha,
        classpath_manifest_sha256: $cpsha, driver_sha256: $ds, client_sha256: $cs, jvm_heap: "-Xmx4g",
        chain_profile: {name: $prof, network: $pmeta.network, source: $pmeta.source, fetched: $pmeta.fetched, sha256: $psha},
        solc_sha256: $s} + .' <<< "$EVM_JSON")
    : > "$RUN/tron-tvm/status.jsonl"; : > "$RUN/tron-tvm/coverage.pcs"   # this run's own observations only
    if ! { capped_off cmake "${cfg[@]}" && capped_off cmake --build "$RUN/build" --target "${target}_oracle" -j "$FV_JOBS"; } >> "$LOG" 2>&1; then
      verdict 3 ERROR "oracle build failed (see $LOG)"
    fi
    oracle_library
    BIN="$RUN/fuzz-$target"
    # The merge's inner process (FV_SELF) runs inside this namespace already: no second bwrap, and a
    # fresh node store of its own (the outer process's node still holds its store).
    printf '#!/bin/sh\nFV_TRON_TVM_DB=$(mktemp -d %q) exec %q -B -X pycache_prefix=/dev/null/none -I %q "$@"\n' "$RUN/tron-tvm/db.XXXXXX" "$py" "$HERE/python/fv_diff.py" > "$BIN.inner"
    chmod +x "$BIN.inner"
    printf '#!/bin/sh\ndb=$(mktemp -d %q)\nexec bwrap %s-- env FV_SELF=%q FV_BINDING=%q FV_IMPL_DIR=%q FV_ORACLE_SO=%q FV_HARNESS_PY=%q FV_TRON_TVM_CMD=%q FV_TRON_TVM_CREATION=%q FV_TRON_TVM_RUNTIME=%q FV_TRON_TVM_DB="$db" FV_TRON_TVM_COVERAGE=%q FV_TRON_TVM_STATUS=%q %q -B -X pycache_prefix=/dev/null/none -I %q "$@"\n' \
      "$RUN/tron-tvm/db.XXXXXX" "$(offjail_q)" "$BIN.inner" "$bnd" "$impl_dir" "$so" "$HERE/tron-tvm" "$RUN/tron-tvm/driver.sh" "$RUN/tron-tvm/creation.hex" "$RUN/tron-tvm/runtime.hex" "$RUN/tron-tvm/coverage.pcs" "$RUN/tron-tvm/status.jsonl" \
      "$py" "$HERE/python/fv_diff.py" > "$BIN"
    chmod +x "$BIN"
    # The labels-only replay: the same deploy (warm_up) offline, then the oracle only; its own executor
    # store, status and coverage files, so nothing it does counts as the run's TRON-TVM observation.
    if [ "${FV_NO_CLASSIFY:-0}" != 1 ]; then
      BIN_CLS="$RUN/classify-$target"; mkdir -p "$RUN/classify"
      printf '#!/bin/sh\nfor v in $(env | sed -n "s/^\\(PYTHON[A-Za-z0-9_]*\\)=.*/\\1/p"); do unset "$v"; done\ndb=$(mktemp -d %q)\nPYTHONHASHSEED=0 exec bwrap %s-- env FV_BINDING=%q FV_ORACLE_SO=%q FV_CLASSES_PY=%q FV_HARNESS_PY=%q FV_TRON_TVM_CMD=%q FV_TRON_TVM_CREATION=%q FV_TRON_TVM_RUNTIME=%q FV_TRON_TVM_DB="$db" FV_TRON_TVM_COVERAGE=%q FV_TRON_TVM_STATUS=%q %q -B -X pycache_prefix=/dev/null/none -s -P %q "$@"\n' \
        "$RUN/tron-tvm/db.XXXXXX" "$(offjail_q)" "$bnd" "$so" "$cmake_dir/classes.py" "$HERE/tron-tvm" "$RUN/tron-tvm/driver.sh" "$RUN/tron-tvm/creation.hex" "$RUN/tron-tvm/runtime.hex" \
        "$RUN/classify/tron-tvm-coverage.pcs" "$RUN/classify/tron-tvm-status.jsonl" "$py" "$HERE/python/fv_classify.py" > "$BIN_CLS"
      chmod +x "$BIN_CLS"
      CLS_FILE=(--classes-file "$cmake_dir/classes.py")
    fi
    impl="$impl_dir"
    ;;
  ton-tvm)
    py="${FV_TON_PY:-$FV_ROOT/ton/venv/bin/python}"; env_path ton_python "$py"
    { [ -x "$py" ] && "$py" -B -I -c 'import atheris, pytoniq_core, nacl' 2>/dev/null; } \
      || verdict 3 ERROR "the TON-TVM Python environment is not installed at $py (atheris, pytoniq-core, PyNaCl; docs/TON-TVM-REFERENCE.md)"
    env_tool ton_python "$("$py" -B -I -c 'import sys, importlib.metadata as m; print(sys.version.split()[0], sys.prefix, *(f"{p} {m.version(p)}" for p in ("atheris", "pytoniq-core", "PyNaCl")))' 2>&1)"
    th="${FV_TON_TVM_HOME:-$FV_ROOT/ton}/${FV_TON_TVM_RELEASE:-v2026.10}"; env_path ton_tvm_home "$th"
    env_tree ton_venv "$(cd "$(dirname "$py")/.." && pwd -P)" "${FV_TON_VENV_TREE_SHA256:-}"
    emu="$th/emulator/libemulator.so"
    [ -f "$emu" ] && [ -x "$th/bin/fift" ] || verdict 3 ERROR "TON-TVM reference executor not installed under $th (docs/TON-TVM-REFERENCE.md)"
    command -v bwrap > /dev/null && { offjail_args; bwrap "${OFFJ[@]}" -- true 2> /dev/null; } \
      || verdict 3 ERROR "cannot create a network namespace (bwrap --unshare-net): the TON-TVM must run offline"
    for v in FV_TON_TVM_EMULATOR_SHA256 FV_TON_TVM_TREE_SHA256; do
      [[ "${!v:-}" =~ ^[0-9a-f]{64}$ ]] || verdict 3 ERROR "$v is not set to a sha256 (config/pins.env): the executed TON-TVM build must be pinned"
    done
    for v in LD_PRELOAD LD_LIBRARY_PATH; do
      [ -z "${!v+x}" ] || verdict 3 ERROR "$v is set in the environment ('${!v}'): it would change the reference executor; unset it"
    done
    esha=$(sha256sum < "$emu" | cut -d' ' -f1)
    [ "$esha" = "$FV_TON_TVM_EMULATOR_SHA256" ] || verdict 3 ERROR "the emulator at $emu (sha256 $esha) is not the pinned build ($FV_TON_TVM_EMULATOR_SHA256)"
    tsha=$( (cd "$th" && { find . -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum
                           find . -type l -printf 'link %p -> %l\n' | LC_ALL=C sort; }) | sha256sum | cut -d' ' -f1)
    [ "$tsha" = "$FV_TON_TVM_TREE_SHA256" ] || verdict 3 ERROR "the TON-TVM install tree $th (sha256 $tsha) is not the pinned one ($FV_TON_TVM_TREE_SHA256)"
    impl_dir="$SRC_IMPL_DIR"   # the one physical directory the source record names
    bnd="$cmake_dir/binding.py"
    [ -f "$bnd" ] || verdict 3 ERROR "no Python binding $bnd"
    if grep -qE '^[^#]*(def[[:space:]]+TestOneInput|atheris\.(Setup|Fuzz))' "$bnd"; then
      verdict 3 ERROR "the Python binding must not define TestOneInput or call atheris.Setup/Fuzz (fuzz/python/fv_diff.py drives the fuzzer)"
    fi
    # [ton-tvm] in fv.toml: the code source (Fift assembler) in the implementation directory, the config
    # profile (fuzz/ton-tvm/profiles/), the time the transactions run at, and the pinned code cell hash.
    tcfg=$(python3 -I -c 'import json, sys, tomllib
try: c = tomllib.load(open(sys.argv[1], "rb")).get("ton-tvm", {})
except OSError: c = {}
print(json.dumps(c))' "$cmake_dir/fv.toml")
    src=$(jq -r '.source // ""' <<< "$tcfg"); prof=$(jq -r '.profile // ""' <<< "$tcfg"); SRC_NOTE=""; CACHE_FILES_JSON=""; fver=""; fsha=""
    tnow=$(jq -r '.now // ""' <<< "$tcfg"); expc=$(jq -r '.expect_code_hash // ""' <<< "$tcfg")
    # source = "name.fif" (in the implementation directory) or "@release/<path>.fif" (a file of the pinned
    # release itself, e.g. its smartcont sources, covered by FV_TON_TVM_TREE_SHA256).
    # "@release/<path>.fif#code": the first "<{ SETCP0 ... }>c" code block of a release script (the
    # release's new-wallet*.fif carry the wallet code inline), extracted into the run directory.
    if [[ "$src" =~ ^@release/([A-Za-z0-9][A-Za-z0-9._/-]*\.fif)#code$ ]] && [[ "$src" != *..* ]] && [ -f "$th/${BASH_REMATCH[1]}" ]; then
      mkdir -p "$RUN/ton-tvm"; srcf="$RUN/ton-tvm/source-code.fif"
      { echo '"Asm.fif" include'
        awk '/^<\{ SETCP0/ { f = 1 } f { sub(/\}>c .*/, "}>c"); print } f && /^\}>c/ { exit }' "$th/${BASH_REMATCH[1]}"; } > "$srcf"
      grep -q '^}>c$' "$srcf" || srcf=""
    # "@cache/<repo>@<commit>/<path>.fc|.func": FunC source in the read-only source cache
    # ($FV_TON_TVM_SRC_CACHE, default $FV_ROOT/ton/src-cache: git clones, never part of any repository),
    # checked out at exactly <commit> and clean; compiled by the release's func from a copy of that commit
    # (git archive), with [ton-tvm] func_files (relative to <path>'s directory) in order. "#pragma version"
    # lines are removed from the copy, because the sources pin exact compiler versions: the code is still
    # accepted only when its hash equals expect_code_hash, so the result is byte-identical to the
    # published code. With [ton-tvm] func = "0.2.0" the source is compiled, unchanged, by the pinned
    # FunC 0.2.0 build instead ($FV_TON_TVM_HOME/func-0.2.0, config/pins.env), for sources that pin it.
    elif [[ "$src" =~ ^@cache/([A-Za-z0-9._-]+)@([0-9a-f]{7,40})/([A-Za-z0-9._/-]+\.(fc|func))$ ]] && [[ "$src" != *..* ]]; then
      repo=${BASH_REMATCH[1]}; com=${BASH_REMATCH[2]}; spath=${BASH_REMATCH[3]}
      cache="${FV_TON_TVM_SRC_CACHE:-$FV_ROOT/ton/src-cache}/$repo"
      # git as CLOSE uses it (v0.3.4): no replace objects, no system or global configuration
      # GIT_OPTIONAL_LOCKS=0: status must not refresh and rewrite the cache's index (its stat cache)
      tgit() { GIT_NO_REPLACE_OBJECTS=1 GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_OPTIONAL_LOCKS=0 git -C "$cache" "$@"; }
      chead=$(tgit rev-parse HEAD 2>/dev/null)
      [[ "$chead" == "$com"* ]] || verdict 3 ERROR "source cache $cache is at ${chead:-no commit}, not $com"
      [ -z "$(tgit status --porcelain 2>/dev/null)" ] || verdict 3 ERROR "source cache $cache has local changes"
      [ -z "$(tgit for-each-ref refs/replace 2>/dev/null)" ] && [ ! -e "$cache/.git/info/grafts" ] \
        || verdict 3 ERROR "source cache $cache has replace refs or grafts"
      fver=$(jq -r '.func // ""' <<< "$tcfg"); fbin="$th/bin/func"
      if [ "$fver" = "0.2.0" ]; then
        fbin="${FV_TON_TVM_HOME:-$FV_ROOT/ton}/func-0.2.0/bin/func"
        [ -n "${FV_TON_TVM_FUNC_0_2_0_SHA256:-}" ] || verdict 3 ERROR "config/pins.env has no FV_TON_TVM_FUNC_0_2_0_SHA256"
        fsha=$(sha256sum < "$fbin" 2>/dev/null | cut -d' ' -f1)
        [ "$fsha" = "$FV_TON_TVM_FUNC_0_2_0_SHA256" ] || verdict 3 ERROR "FunC 0.2.0 at $fbin (sha256 ${fsha:-missing}) is not the pinned build"
      elif [ -n "$fver" ]; then verdict 3 ERROR "[ton-tvm] func = \"$fver\": only the release's func or \"0.2.0\" is available"
      fi
      # the copy of the source lives only until func has run: it stays only in the read-only cache
      srcfail() { rm -rf -- "$RUN/ton-tvm/src"; verdict 3 ERROR "$1"; }
      mkdir -p "$RUN/ton-tvm/src"; tgit archive HEAD | tar -x -C "$RUN/ton-tvm/src"
      # Each FunC source as read from the cache, before any edit, by sha256 (git's object names are not
      # re-hashed on read): fuzz.json records them, and a signed coupling pin can bind them.
      CACHE_FILES_JSON=$(jq -nc --arg r "$repo" --arg c "$chead" '{repo: $r, commit: $c, files: {}}')
      while IFS= read -r f; do
        g="$RUN/ton-tvm/src/$(dirname "$spath")/$f"
        [[ "$f" != *..* ]] && [ -f "$g" ] && [ ! -L "$g" ] || srcfail "[ton-tvm] func_files: no regular file $f next to $spath"
        CACHE_FILES_JSON=$(jq -c --arg f "$f" --arg h "$(sha256sum < "$g" | cut -d' ' -f1)" '.files[$f] = $h' <<< "$CACHE_FILES_JSON")
      done < <(jq -r '.func_files // [] | .[]' <<< "$tcfg")
      [ -n "$fver" ] || find "$RUN/ton-tvm/src" -type f \( -name '*.fc' -o -name '*.func' \) -exec sed -i '/^[[:space:]]*#pragma version/d' {} +
      sd="$RUN/ton-tvm/src/$(dirname "$spath")"; ff=()
      while IFS= read -r f; do [[ "$f" != *..* ]] && [ -f "$sd/$f" ] && ff+=("$f") || srcfail "[ton-tvm] func_files: no $f next to $spath"; done \
        < <(jq -r '.func_files // [] | .[]' <<< "$tcfg")
      [ ${#ff[@]} -gt 0 ] || srcfail "[ton-tvm] a FunC source needs func_files"
      ( cd "$sd" && offjail_args && capped bwrap "${OFFJ[@]}" -- "$fbin" -SPA -o "$RUN/ton-tvm/func-out.fif" "${ff[@]}" ) > "$RUN/ton-tvm/func.log" 2>&1 \
        || srcfail "func failed (see $RUN/ton-tvm/func.log)"
      rm -rf -- "$RUN/ton-tvm/src"
      srcf="$RUN/ton-tvm/func-out.fif"
      if [ -n "$fver" ]; then SRC_NOTE="$repo@$chead, func_files ${ff[*]}, FunC 0.2.0 (ton v2022.09 ac9fc3a5, sha256 ${fsha:0:16})"
      else SRC_NOTE="$repo@$chead, func_files ${ff[*]}, '#pragma version' lines removed"; fi
    elif [[ "$src" =~ ^@release/([A-Za-z0-9][A-Za-z0-9._/-]*\.fif)$ ]] && [[ "$src" != *..* ]]; then srcf="$th/${BASH_REMATCH[1]}"
    elif [[ "$src" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*\.fif$ ]]; then srcf="$impl_dir/$src"
    else srcf=""; fi
    [ -n "$srcf" ] && [ -f "$srcf" ] \
      || verdict 3 ERROR "[ton-tvm] source must name a Fift assembler file in $impl_dir or @release/... (got '$src')"
    [[ "$tnow" =~ ^[1-9][0-9]{0,9}$ ]] && [ "$tnow" -lt 4294967296 ] || verdict 3 ERROR "[ton-tvm] now must be a unix time below 2^32 (got '$tnow')"
    pb="$HERE/ton-tvm/profiles/$prof.boc"; pm="$HERE/ton-tvm/profiles/$prof.meta.json"
    [[ "$prof" =~ ^[a-z0-9][a-z0-9._-]*$ ]] && [ -f "$pb" ] && [ -f "$pm" ] \
      || verdict 3 ERROR "[ton-tvm] profile must name a config profile in fuzz/ton-tvm/profiles/ (got '$prof')"
    psha=$(sha256sum < "$pb" | cut -d' ' -f1)
    [ "$psha" = "$(jq -r .boc_sha256 "$pm")" ] || verdict 3 ERROR "config profile $prof.boc is not the recorded one: sha256 $psha, recorded $(jq -r .boc_sha256 "$pm")"
    mkdir -p "$RUN/ton-tvm/fift"
    # Fift runs the contract's assembler source, which is the project's code: in a jail where only RUN/ton-tvm/fift is
    # writable (the run directory, the oracle's build among it, is not), before the oracle's shared object is built.
    printf '"%s" include 2 boc+>B "%s" B>file\n' "$srcf" "$RUN/ton-tvm/fift/code.boc" > "$RUN/ton-tvm/build.fif"
    if ! FV_JAIL_RO="$FV_JAIL_RO:$RUN/ton-tvm" FV_JAIL_RW="$RUN/ton-tvm/fift" TMPDIR=/tmp \
           capped_off "$th/bin/fift" -I "$th/lib" -s "$RUN/ton-tvm/build.fif" > "$RUN/ton-tvm/fift.log" 2>&1 \
       || [ ! -s "$RUN/ton-tvm/fift/code.boc" ] || [ -L "$RUN/ton-tvm/fift/code.boc" ] || ! cp -- "$RUN/ton-tvm/fift/code.boc" "$RUN/ton-tvm/code.boc"; then
      verdict 3 ERROR "code build failed (see $RUN/ton-tvm/fift.log)"
    fi
    chash=$("$py" -B -I -c 'import sys; from pytoniq_core import Cell; print(Cell.one_from_boc(open(sys.argv[1], "rb").read()).hash.hex())' "$RUN/ton-tvm/code.boc")
    [ -z "$expc" ] || [ "$expc" = "$chash" ] \
      || verdict 2 BLOCKED "code cell hash $chash differs from expect_code_hash $expc (fv.toml); not coupled"
    # What this campaign couples to beside the files: the code, the compiler it needs, the emulator and its tree, the
    # config profile, the venv's lock, the sources read from the cache. A signed (countable) TON-TVM campaign needs a
    # pin for each (binding_signature above; scripts/coupling.py); a draft is checked when its project has the pins.
    rlock="${FV_TON_TVM_HOME:-$FV_ROOT/ton}/requirements.lock"
    facts=$(jq -nc --arg c "$chash" --arg s "$src" --arg f "${fver:-release}" --arg e "$esha" --arg t "$tsha" --arg p "$psha" \
      --arg r "$(sha256sum < "$rlock" 2>/dev/null | cut -d' ' -f1)" --arg o "$([ "$fver" != "0.2.0" ] || echo "$fsha")" \
      '{code_hash: $c, source: $s, func: $f, emulator_sha256: $e, install_tree_sha256: $t, profile_boc_sha256: $p,
        venv_requirements_lock_sha256: $r} + (if $f == "0.2.0" then {func_0_2_0_sha256: $o} else {} end)')
    binding_signature "$facts" "$(jq -c '.files // {}' <<< "${CACHE_FILES_JSON:-null}" 2>/dev/null || echo '{}')"
    if [ "$draft" -eq 0 ] && [ "$(jq -r .state <<< "$BSIG_JSON")" = none ]; then
      verdict 2 BLOCKED "a signed TON-TVM spec must carry spec/coupling.pins (the binding, the code and the toolchain under the owner's signature); not coupled"
    fi
    COUPLING_JSON=$(jq -c 'if .file_sha256 == null or .state == "none" then null else {file_sha256, checked} end' <<< "$BSIG_JSON")
    EVM_JSON=$(jq -nc --arg rel "${FV_TON_TVM_RELEASE:-v2026.10}" --arg esha "$esha" --arg tsha "$tsha" --arg prof "$prof" --argjson pmeta "$(cat "$pm")" \
      --arg src "$src" --arg ssha "$(sha256sum < "$srcf" | cut -d' ' -f1)" --arg ch "$chash" --arg exp "$expc" --argjson now "$tnow" --arg snote "${SRC_NOTE:-}" \
      --arg cs "$(sha256sum < "$HERE/ton-tvm/fv_ton_tvm.py" | cut -d' ' -f1)" --argjson cf "${CACHE_FILES_JSON:-null}" --argjson cp "$COUPLING_JSON" \
      '{executor: "ton libemulator (reference), in process", release: $rel, emulator_sha256: $esha, install_tree_sha256: $tsha,
        config_profile: {name: $prof, config_cell_hash: $pmeta.config_cell_hash, boc_sha256: $pmeta.boc_sha256, key_block: $pmeta.key_block,
                         global_version: $pmeta.global_version},
        compiler: (if $snote == "" then "fift (Asm.fif)" else "func, then fift (Asm.fif)" end), source: $src, source_note: (if $snote == "" then null else $snote end),
        source_sha256: $ssha, cache_sources: $cf, coupling_pins: $cp, code_hash: $ch, expect_code_hash: (if $exp == "" then null else $exp end),
        now: $now, client_sha256: $cs}')
    : > "$RUN/ton-tvm/status.jsonl"
    if ! { capped_off cmake "${cfg[@]}" && capped_off cmake --build "$RUN/build" --target "${target}_oracle" -j "$FV_JOBS"; } >> "$LOG" 2>&1; then
      verdict 3 ERROR "oracle build failed (see $LOG)"
    fi
    oracle_library
    BIN="$RUN/fuzz-$target"
    tenv() { printf 'FV_TON_TVM_EMULATOR=%q FV_TON_TVM_CONFIG=%q FV_TON_TVM_CONFIG_HASH=%q FV_TON_TVM_CODE=%q FV_TON_TVM_CODE_HASH=%q FV_TON_TVM_NOW=%q FV_TON_TVM_STATUS=%q' \
      "$emu" "$pb" "$(jq -r .config_cell_hash "$pm")" "$RUN/ton-tvm/code.boc" "$chash" "$tnow" "$1"; }
    # The merge's inner process (FV_SELF) runs inside this namespace already: no second bwrap.
    printf '#!/bin/sh\nexec %q -B -X pycache_prefix=/dev/null/none -I %q "$@"\n' "$py" "$HERE/python/fv_diff.py" > "$BIN.inner"
    chmod +x "$BIN.inner"
    printf '#!/bin/sh\nexec bwrap %s-- env FV_SELF=%q FV_BINDING=%q FV_IMPL_DIR=%q FV_ORACLE_SO=%q FV_HARNESS_PY=%q %s %q -B -X pycache_prefix=/dev/null/none -I %q "$@"\n' \
      "$(offjail_q)" "$BIN.inner" "$bnd" "$impl_dir" "$so" "$HERE/ton-tvm" "$(tenv "$RUN/ton-tvm/status.jsonl")" "$py" "$HERE/python/fv_diff.py" > "$BIN"
    chmod +x "$BIN"
    # The labels-only replay: the same deployment offline, then the oracle only; its own status file.
    if [ "${FV_NO_CLASSIFY:-0}" != 1 ]; then
      BIN_CLS="$RUN/classify-$target"; mkdir -p "$RUN/classify"
      printf '#!/bin/sh\nfor v in $(env | sed -n "s/^\\(PYTHON[A-Za-z0-9_]*\\)=.*/\\1/p"); do unset "$v"; done\nPYTHONHASHSEED=0 exec bwrap %s-- env FV_BINDING=%q FV_ORACLE_SO=%q FV_CLASSES_PY=%q FV_HARNESS_PY=%q %s %q -B -X pycache_prefix=/dev/null/none -s -P %q "$@"\n' \
        "$(offjail_q)" "$bnd" "$so" "$cmake_dir/classes.py" "$HERE/ton-tvm" "$(tenv "$RUN/classify/ton-tvm-status.jsonl")" "$py" "$HERE/python/fv_classify.py" > "$BIN_CLS"
      chmod +x "$BIN_CLS"
      CLS_FILE=(--classes-file "$cmake_dir/classes.py")
    fi
    impl="$impl_dir"
    ;;
  jvm)
    # Java / Kotlin (docs/LANGUAGES.md): Jazzer (libFuzzer inside the JVM, bytecode coverage) on the pinned JDK 21
    # and, for .kt sources, the pinned Kotlin compiler. The loop is the harness's (fuzz/jvm/fv/FvDiff.java), the
    # labels-only replay too (fuzz/jvm/fv/FvClassify.java); the project supplies an fv.Binding class in its fuzz
    # directory ([jvm] binding in fv.toml); the oracle is called through the harness's JNI bridge.
    jvm_off() { local OFFJ; offjail_args; capped bwrap "${OFFJ[@]}" --bind "$TMPDIR" /tmp -- "$@"; }
    jdk="${FV_JDK21_HOME:-$FV_ROOT/jdk-$FV_JDK21_VERSION}"; jz="${FV_JAZZER_HOME:-$FV_ROOT/jazzer-$FV_JAZZER_VERSION}"
    kt="${FV_KOTLINC_HOME:-$FV_ROOT/kotlinc-$FV_KOTLINC_VERSION}"
    # Physical paths (as the Python venv's): what is digested, run and recorded is the directory itself.
    phys() { (cd "$1" 2>/dev/null && pwd -P) || printf '%s\n' "$1"; }
    jdk=$(phys "$jdk"); jz=$(phys "$jz"); kt=$(phys "$kt")
    env_path jdk21 "$jdk"; env_path jazzer "$jz"
    [ -x "$jdk/bin/javac" ] && [ -x "$jdk/bin/java" ] && [ -x "$jz/jazzer" ] && [ -f "$jz/jazzer_standalone.jar" ] \
      || verdict 3 ERROR "JDK 21 or Jazzer not installed ($jdk, $jz; docs/LANGUAGES.md)"
    for v in FV_JDK21_TREE_SHA256 FV_JAZZER_TREE_SHA256 FV_KOTLINC_TREE_SHA256; do
      [[ "${!v:-}" =~ ^[0-9a-f]{64}$ ]] || verdict 3 ERROR "$v is not set to a sha256 (config/pins.env): the JVM toolchain must be pinned"
    done
    # The JVM's influence channels. The clean re-exec already dropped the caller's; one set again here (a site file
    # that exports it) is refused, never silently used: the JVM, its launchers and Jazzer would read it, and the
    # dynamic loader's LD_* and GLIBC_TUNABLES would reach taskset, bwrap and env before env -i clears the rest. Every
    # JAZZER_*, JDK_* (JDK_JAVA_OPTIONS, JDK_JAVAC_OPTIONS) and LD_* name (LD_PRELOAD, LD_LIBRARY_PATH, LD_AUDIT, ...) counts.
    for v in CLASSPATH JAVA_HOME JAVA_TOOL_OPTIONS _JAVA_OPTIONS JAVA_OPTS JAVACMD JAVA_FUZZER_CLASSPATH \
             JAVA_RUNFILES KOTLIN_HOME KOTLIN_COMPILER KOTLIN_RUNNER KOTLIN_TOOL GLIBC_TUNABLES \
             $(compgen -v | grep -E '^(JAZZER|JDK|LD)_' || true); do
      [ -z "${!v+x}" ] || verdict 3 ERROR "$v is set in the environment: it would reach the JVM or a JVM tool; unset it"
    done
    env_tree jdk21 "$jdk" "$FV_JDK21_TREE_SHA256"
    env_tree jazzer "$jz" "$FV_JAZZER_TREE_SHA256"
    impl_dir="$SRC_IMPL_DIR"
    bcls=$(python3 -I -c 'import sys, tomllib
try: print(tomllib.load(open(sys.argv[1], "rb")).get("jvm", {}).get("binding", ""))
except OSError: print("")' "$cmake_dir/fv.toml")
    [[ "$bcls" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] && [ -f "$cmake_dir/$bcls.java" ] \
      || verdict 3 ERROR "[jvm] binding in fv.toml must name a class whose source $cmake_dir/<name>.java exists (got '$bcls')"
    # Hygiene: the project defines no fuzzer entry point of its own (Jazzer only ever runs fv.FvDiff / fv.FvClassify,
    # so one would never run; a text grep, so it is not a barrier). Captured, never piped into grep -q: under pipefail
    # an early exit there would read a hit as none. Classes in the harness's or Jazzer's packages are refused after
    # compiling (below).
    own=$(grep -rlE 'fuzzerTestOneInput|fuzzerInitialize|fuzzerTearDown' "$cmake_dir" "$impl_dir" --include='*.java' --include='*.kt' 2>/dev/null)
    if [ -n "$own" ]; then
      verdict 3 ERROR "the JVM binding or implementation must not define fuzzerTestOneInput / fuzzerInitialize / fuzzerTearDown (fuzz/jvm/fv/FvDiff.java drives the fuzzer)"
    fi
    mapfile -t kts < <(find "$impl_dir" -type f -name '*.kt' | LC_ALL=C sort)
    mapfile -t jvs < <(find "$impl_dir" -type f -name '*.java' | LC_ALL=C sort)
    [ ${#kts[@]} -gt 0 ] || [ ${#jvs[@]} -gt 0 ] || verdict 3 ERROR "no .java or .kt sources in $impl_dir"
    ktt=""
    if [ ${#kts[@]} -gt 0 ]; then   # Kotlin sources: the pinned kotlinc, checked before anything is built
      [ -x "$kt/bin/kotlinc" ] && [ -f "$kt/lib/kotlin-stdlib.jar" ] || verdict 3 ERROR "Kotlin sources but no Kotlin compiler at $kt (docs/LANGUAGES.md)"
      env_path kotlinc "$kt"; env_tree kotlinc "$kt" "$FV_KOTLINC_TREE_SHA256"; ktt="$FV_KOTLINC_TREE_SHA256"
    fi
    if ! { capped_off cmake "${cfg[@]}" && capped_off cmake --build "$RUN/build" --target "${target}_oracle" -j "$FV_JOBS"; } >> "$LOG" 2>&1; then
      verdict 3 ERROR "oracle build failed (see $LOG)"
    fi
    oracle_library
    J="$RUN/jvm"; [ ! -e "$J" ] || { chmod -R u+w -- "$J" 2>/dev/null; rm -rf -- "$J"; }
    mkdir -p "$J/impl" "$J/driver" "$J/binding" "$J/home" "$J/cwd" "$J/reproducers"
    # Resolved, as the read-only mounts below: the jail's own working directory is mounted there and entered there.
    jcwd=$(realpath -e -- "$J/cwd") || verdict 3 ERROR "cannot resolve $J/cwd"
    [[ "$TMPDIR$J$jdk$jz$kt" != *:* ]] || verdict 3 ERROR "the run directory or a JVM toolchain path holds a ':' (the JVM's path lists cannot carry it)"
    # Every JVM process: a clean environment, its own HOME and TMPDIR, started from RUN/jvm/cwd, an explicit class
    # path, offline, and with RUN/tmp as its /tmp (jvm_off): the JVM puts its perf data and attach socket in /tmp
    # whatever java.io.tmpdir says, and the attach has a trigger file in the working directory; Jazzer attaches its
    # agent through them. Their names hold the JVM's process number, which is the same small number in every jail, so
    # each jail of the fuzz processes, which may run at the same time (--jobs), has a /tmp and a working directory of
    # its own (jvm_run). The heap is half of rss_limit_mb.
    heap=$(( RSS_MB / 2 ))
    jclean=(env -i PATH=/usr/bin:/bin HOME="$J/home" LC_ALL=C.UTF-8 TMPDIR="$TMPDIR")
    jflags=("-Xmx${heap}m" "-Djava.io.tmpdir=$TMPDIR" "-Duser.home=$J/home")
    jrun() { (cd "$J/cwd" && jvm_off "${jclean[@]}" "$@"); }
    capped_off clang -shared -fPIC -O2 -I"$jdk/include" -I"$jdk/include/linux" "$HERE/jvm/fv_oracle_jni.c" -ldl -o "$J/libfv_oracle_jni.so" >> "$LOG" 2>&1 \
      || verdict 3 ERROR "the JNI bridge did not build (see $LOG)"
    cp_impl="$J/impl"; ktv=""
    if [ ${#kts[@]} -gt 0 ]; then
      jrun JAVA_HOME="$jdk" "$kt/bin/kotlinc" "${jflags[@]/#/-J}" -nowarn -jdk-home "$jdk" -d "$J/impl" "${kts[@]}" "${jvs[@]}" >> "$LOG" 2>&1 \
        || verdict 3 ERROR "kotlinc failed on $impl_dir (see $LOG)"
      cp_impl="$J/impl:$kt/lib/kotlin-stdlib.jar"
      ktv=$(jrun JAVA_HOME="$jdk" "$kt/bin/kotlinc" "${jflags[@]/#/-J}" -version 2>&1 | grep -m1 -oE 'kotlinc-jvm [^ ]+.*')
      env_tool kotlinc "$ktv"
    fi
    if [ ${#jvs[@]} -gt 0 ]; then
      jrun "$jdk/bin/javac" "${jflags[@]/#/-J}" -nowarn -encoding UTF-8 -implicit:none -proc:none -d "$J/impl" -cp "$cp_impl" "${jvs[@]}" >> "$LOG" 2>&1 \
        || verdict 3 ERROR "javac failed on $impl_dir (see $LOG)"
    fi
    # The harness's classes alone, then the binding against them: each output is then exactly what it should hold.
    jrun "$jdk/bin/javac" "${jflags[@]/#/-J}" -nowarn -encoding UTF-8 -implicit:none -proc:none -d "$J/driver" \
      "$HERE"/jvm/fv/*.java >> "$LOG" 2>&1 || verdict 3 ERROR "javac failed on the harness's driver (see $LOG)"
    jrun "$jdk/bin/javac" "${jflags[@]/#/-J}" -nowarn -encoding UTF-8 -implicit:none -proc:none -d "$J/binding" \
      -cp "$J/driver:$cp_impl" "$cmake_dir"/*.java >> "$LOG" 2>&1 || verdict 3 ERROR "javac failed on the binding (see $LOG)"
    # No class of the implementation or the binding in the harness's package (fv), in a package of the Jazzer jar
    # (com.code_intelligence, jaz), or in any package Jazzer never instruments, whatever the source spelled: checked on
    # the compiled output. Such a class would get no coverage feedback and no comparison hooks, and in fv package access
    # to the driver. The list was copied by hand from the pinned Jazzer jar (the built-in exclusions in
    # com/code_intelligence/jazzer/utils/ClassNameGlobberKt.class, and the jar's own top-level packages) and holds for
    # that tree only: another Jazzer tree is refused until the list is read again from it and this pin moved with it.
    JVM_PKG_LIST_JAZZER_TREE=33b1b5dfbe93f069b99136a684a76d5af8186c4e8a15a08b3a98be7b65c2ed99
    [ "$FV_JAZZER_TREE_SHA256" = "$JVM_PKG_LIST_JAZZER_TREE" ] \
      || verdict 3 ERROR "the uninstrumented-package list (fuzz/run_fuzz.sh) was read from Jazzer tree ${JVM_PKG_LIST_JAZZER_TREE:0:12}, not the pinned ${FV_JAZZER_TREE_SHA256:0:12}: read it again from the new jar"
    shadow=$(cd "$J" && for d in impl binding; do for k in fv com/code_intelligence jaz java javax jdk sun com/sun kotlin org/jetbrains \
               net/bytebuddy org/jacoco org/junit org/mockito com/azul/tooling com/google/testing/coverage; do
               [ ! -d "$d/$k" ] || find "$d/$k" -type f; done; done | LC_ALL=C sort | head -3 | tr '\n' ' ')
    [ -z "$shadow" ] || verdict 3 ERROR "the JVM implementation or binding compiled classes in package fv or com.code_intelligence (the harness's and Jazzer's) or in a package Jazzer never instruments: ${shadow% }"
    # Read-only from here on: the compiled classes and the bridge, and the pinned trees (their digests do not cover
    # modes); the fuzz processes also see them read-only (jvm_run), and verdict() digests them all again.
    JVM_RW=("$J" "$so")
    chmod -R a-w -- "$J/impl" "$J/driver" "$J/binding" "$J/libfv_oracle_jni.so" "$so" "$jdk" "$jz" >> "$LOG" 2>&1
    [ ${#kts[@]} -eq 0 ] || chmod -R a-w -- "$kt" >> "$LOG" 2>&1
    for t in "$J/impl" "$J/driver" "$J/binding" "$J/libfv_oracle_jni.so" "$so" "$jdk" "$jz" $([ ${#kts[@]} -eq 0 ] || printf '%s' "$kt"); do
      w=$(find "$t" -perm /222 ! -type l -print -quit 2>/dev/null)
      [ -z "$w" ] || verdict 3 ERROR "$w stays writable after chmod -R a-w (another owner?): the JVM run needs its pinned trees and compiled classes read-only"
    done
    jv=$(jrun "$jdk/bin/java" "${jflags[@]}" -version 2>&1 | head -1); env_tool java "$jv"
    tdg() { "$HERE/../scripts/tree_digest.sh" "$1" 2>/dev/null; }
    # The fuzz JVM also runs with Java assertions on (-ea), as the Rust build keeps debug assertions on.
    runflags=("${jflags[@]}" -ea)
    jzargs=(--instrumentation_excludes='fv.**' --reproducer_path="$J/reproducers" --jvm_args="$(IFS=:; echo "${runflags[*]}")")
    # Everything the JVM runs, one line each: the trees (observed digests), the compiled classes, the bridge and the oracle.
    # Each is read at the resolved path it is bound at (JVM_BOUND, filled where the mounts are made), not through links.
    jbp() { echo "${JVM_BOUND[$1]:-$1}"; }
    jvm_digests() {
      echo "jdk21 $(tdg "$(jbp "$jdk")")"; echo "jazzer $(tdg "$(jbp "$jz")")"; [ ${#kts[@]} -eq 0 ] || echo "kotlinc $(tdg "$(jbp "$kt")")"
      echo "impl $(tdg "$(jbp "$J/impl")")"; echo "driver $(tdg "$(jbp "$J/driver")")"; echo "binding $(tdg "$(jbp "$J/binding")")"
      echo "jni $(sha256sum < "$(jbp "$J/libfv_oracle_jni.so")" | cut -d' ' -f1)"; echo "oracle $(sha256sum < "$(jbp "$so")" | cut -d' ' -f1)"
      echo "lean_runtime $(sha256sum < "$(jbp "$LEAN_TC/lib/lean/libleanshared.so")" | cut -d' ' -f1)"
      local w; for w in "$RUN/fuzz-$target" "$RUN/classify-$target"; do w=$(jbp "$w"); [ ! -f "$w" ] || echo "wrapper_${w##*/} $(sha256sum < "$w" | cut -d' ' -f1)"; done
    }
    # The fuzzer: Jazzer takes libFuzzer's flags (replay, campaign, retention, merge) after its own.
    jwrap() { # jwrap FILE TARGET_CLASS CLASS_PATH EXTRA_ENV
      # A reused --out holds the previous run's wrapper (read-only): removed first, and the write checked.
      rm -f -- "$1" && printf '#!/bin/sh\ncd %q || exit 3\nexec env -i PATH=/usr/bin:/bin HOME=%q LC_ALL=C.UTF-8 TMPDIR=%q JAVA_HOME=%q FV_BINDING_CLASS=%q FV_ORACLE_SO=%q FV_ORACLE_JNI=%q FV_FUZZ_ARTIFACT_DIR=%q ${FV_FUZZ_WORKER:+FV_FUZZ_WORKER="$FV_FUZZ_WORKER"} ${FV_LOOK_MARK:+FV_LOOK_MARK="$FV_LOOK_MARK"} ${FV_LOOK_SECONDS:+FV_LOOK_SECONDS="$FV_LOOK_SECONDS"} %s %q --cp=%q --target_class=%q %s "$@"\n' \
        "$jcwd" "$J/home" "$TMPDIR" "$jdk" "$bcls" "$so" "$J/libfv_oracle_jni.so" "$RUN/artifacts" "$4" "$jz/jazzer" "$3" "$2" "$(printf '%q ' "${jzargs[@]}")" > "$1" \
        && chmod +x "$1" || verdict 3 ERROR "cannot write the JVM wrapper $1"
    }
    # Wrappers a previous run left in a reused --out (the classify one too, when this run has none) never survive.
    rm -f -- "$RUN/fuzz-$target" "$RUN/classify-$target" || verdict 3 ERROR "cannot remove a previous run's JVM wrapper in $RUN"
    BIN="$RUN/fuzz-$target"; jwrap "$BIN" fv.FvDiff "$J/driver:$J/binding:$cp_impl" ""
    # The labels-only replay: the binding and the harness only, without the implementation's classes.
    if [ "${FV_NO_CLASSIFY:-0}" != 1 ]; then
      BIN_CLS="$RUN/classify-$target"
      jwrap "$BIN_CLS" fv.FvClassify "$J/driver:$J/binding" \
        '${FV_CLASSIFY+FV_CLASSIFY="$FV_CLASSIFY"} ${FV_CLASSIFY_RENDER+FV_CLASSIFY_RENDER="$FV_CLASSIFY_RENDER"} ${FV_CLASSIFY_RETAIN+FV_CLASSIFY_RETAIN="$FV_CLASSIFY_RETAIN"} ${FV_CLASSIFY_RETAIN_CURRENT+FV_CLASSIFY_RETAIN_CURRENT="$FV_CLASSIFY_RETAIN_CURRENT"}'
    fi
    # The fuzz processes (replay, campaign, retention, merge, classification): offline as in jvm_off, but each jail with
    # an empty /tmp and working directory of its own, and with the pinned trees, the compiled classes, the bridge and
    # the oracle mounted read-only.
    chmod a-w -- "$BIN" ${BIN_CLS:+"$BIN_CLS"}
    jro=(); for t in "$jdk" "$jz" $([ ${#kts[@]} -eq 0 ] || printf '%s' "$kt") "$J/impl" "$J/driver" "$J/binding" "$J/libfv_oracle_jni.so" "$so" \
                     "$LEAN_TC/lib/lean/libleanshared.so" "$BIN" ${BIN_CLS:+"$BIN_CLS"}; do
      # Bound at its resolved path: bwrap cannot create a mount point below a symbolic link (a relocated FV_ROOT links
      # elan and the JVM trees into place), and every access through the link lands on the read-only mount.
      jrp=$(realpath -e -- "$t") || verdict 3 ERROR "cannot resolve $t for its read-only mount"
      jro+=(--ro-bind "$jrp" "$jrp"); JVM_BOUND["$t"]=$jrp
    done
    # The start digests (N3: the trees as observed must be the pins env_tree checked), then the test hook.
    JVM_DIGESTS_START=$(jvm_digests)
    for t in "jdk21 $FV_JDK21_TREE_SHA256" "jazzer $FV_JAZZER_TREE_SHA256" $([ ${#kts[@]} -eq 0 ] || printf '%s' "kotlinc:$FV_KOTLINC_TREE_SHA256"); do
      t=${t/:/ }; [ "$(awk -v k="${t%% *}" '$1 == k { print $2 }' <<< "$JVM_DIGESTS_START")" = "${t#* }" ] \
        || verdict 3 ERROR "the ${t%% *} tree changed between its pin check and the build"
    done
    dg() { awk -v k="$1" '$1 == k { print $2 }' <<< "$JVM_DIGESTS_START"; }
    EVM_JSON=$(jq -nc --arg j "$jv" --arg jt "$(dg jdk21)" --arg zv "$FV_JAZZER_VERSION" --arg zt "$(dg jazzer)" \
      --arg k "$ktv" --arg kt "$(dg kotlinc)" --arg b "$bcls" --arg ia "$(dg impl)" --arg da "$(dg driver)" --arg ba "$(dg binding)" \
      --arg lr "$(dg lean_runtime)" --argjson ks "$([ ${#kts[@]} -eq 0 ] && echo false || echo true)" \
      --arg jni "$(dg jni)" --arg fl "${runflags[*]}" --arg za "${jzargs[*]}" \
      '{jdk: $j, jdk_tree_sha256: $jt, jazzer: $zv, jazzer_tree_sha256: $zt, kotlinc: (if $k == "" then null else $k end),
        kotlin_sources: $ks, kotlinc_tree_sha256: (if $kt == "" then null else $kt end), binding: $b, impl_classes_sha256: $ia, driver_classes_sha256: $da,
        binding_classes_sha256: $ba, jni_bridge_sha256: $jni, lean_runtime_sha256: $lr, jvm_flags: $fl, jazzer_flags: $za,
        rechecked_at_verdict: "the trees, classes, bridge, oracle, Lean runtime and the two wrappers are digested again before the verdict; a change is ERROR",
        environment: "env -i: PATH=/usr/bin:/bin, HOME and TMPDIR under the run, LC_ALL=C.UTF-8; JAVA_HOME the pinned JDK for kotlinc and Jazzer (javac and java run by absolute path); class paths explicit; the toolchains, classes, bridge and oracle read-only in the fuzz processes"}')
    if [ -n "${FV_TEST_HOOK_JVM_EDIT:-}" ]; then   # controls only (recorded in test_hooks): a writer after the build
      chmod u+w "$J/impl" && printf 'written after the build (test hook)\n' > "$J/impl/fv-test-hook.txt" && chmod a-w "$J/impl" "$J/impl/fv-test-hook.txt" \
        || verdict 3 ERROR "FV_TEST_HOOK_JVM_EDIT: could not write into $J/impl"
    fi
    jvm_run() { local OFFJ; offjail_args; capped bwrap "${OFFJ[@]}" --tmpfs "$jcwd" "${jro[@]}" -- "$@"; }
    impl="$impl_dir"
    ;;
  js)
    # JavaScript (docs/LANGUAGES.md; see the header): Jazzer.js on the pinned Node.js, the harness's loop
    # (fuzz/js/fv_diff.js), the project's fuzz/binding.js, the oracle through the harness's Node-API bridge.
    nd="${FV_NODE_HOME:-$FV_ROOT/node-${FV_NODE_VERSION:-}}"
    [ -x "$nd/bin/node" ] && [ -f "$nd/lib/node_modules/npm/bin/npm-cli.js" ] || verdict 3 ERROR "Node.js not installed at $nd (docs/LANGUAGES.md)"
    nd="$(cd "$nd" && pwd -P)"; env_path node "$nd"   # the physical tree: what is digested is what runs
    for v in FV_NODE_TREE_SHA256 FV_JAZZERJS_NODE_MODULES_SHA256; do
      [[ "${!v:-}" =~ ^[0-9a-f]{64}$ ]] || verdict 3 ERROR "$v is not set to a sha256 (config/pins.env): the Node.js and Jazzer.js trees must be pinned"
    done
    env_tree node "$nd" "$FV_NODE_TREE_SHA256"
    JS_ND="$nd"
    npc="${FV_NPM_CACHE:-$FV_ROOT/npm-cache}"
    [ -d "$npc/_cacache" ] && [ ! -L "$npc/_cacache" ] || verdict 3 ERROR "no npm cache at $npc/_cacache (docs/LANGUAGES.md: the pinned Jazzer.js packages)"
    npc="$(cd "$npc" && pwd -P)"; env_path npm_cache "$npc"
    impl_dir="$SRC_IMPL_DIR"
    bnd="$cmake_dir/binding.js"
    [ -f "$bnd" ] || verdict 3 ERROR "no JS binding $bnd"
    # The loop is the harness's (fuzz/js/fv_diff.js): neither the binding nor the implementation exports a fuzz target.
    # (captured, not piped into grep -q: under pipefail a match could end grep -r with SIGPIPE and read as no match)
    own=$(grep -rlE '(module\.)?exports\.fuzz[[:space:]]*=|exports[[:space:]]*=[[:space:]]*\{[^}]*\bfuzz\b' "$bnd" "$impl_dir" \
         --include='*.js' --include='*.cjs' --include='*.mjs' --exclude-dir=node_modules 2>/dev/null)
    if [ -n "$own" ]; then
      verdict 3 ERROR "the JS binding or implementation must not export a fuzz target of its own (fuzz/js/fv_diff.js drives the fuzzer)"
    fi
    # Code the pinned Jazzer.js would not instrument gets no coverage guidance, and a campaign over it would PASS without
    # saying so: refused before any build (control c107b). An implementation or binding directory whose physical path
    # contains "node_modules" (Jazzer.js 4.0.0 excludes every file whose path contains that text, a substring test), and
    # any entry inside them whose name contains it, other than a directory named exactly node_modules (vendored code, not
    # instrumented either; docs/LANGUAGES.md); native addons (.node); TypeScript (.ts/.mts/.cts; .d.ts declarations are
    # allowed, Node never runs them); .cjs files, as not verified; and ES modules (.mjs files, a package.json with
    # "type": "module"), which the JS pack does not support in this release ("use CommonJS"). At run time Node has
    # require() of ES modules turned off (--no-require-module), the preload fuzz/js/fv_esm_guard.js refuses a dynamic
    # import() and any ES module outside the Jazzer.js tree, and fv_diff.js checks the implementation's exported
    # functions for Jazzer.js's coverage counters.
    for d in "$impl_dir" "$cmake_dir"; do
      case "$(cd "$d" && pwd -P)" in
        *node_modules*) verdict 3 ERROR "the JS implementation or binding directory $(cd "$d" && pwd -P) has \"node_modules\" in its path: Jazzer.js would not instrument it" ;;
      esac
    done
    # The harness's own look at the values (fuzz/js/fv_look.js) is excluded too, by its physical path; that is a piece of a
    # path to Jazzer.js as well, so no file of the project may have it in its own.
    look="$(cd "$HERE/js" && pwd -P)/fv_look.js"; [ -f "$look" ] && [ ! -L "$look" ] || verdict 3 ERROR "no harness file $look"
    unins=$(find "$(cd "$impl_dir" && pwd -P)" "$(cd "$cmake_dir" && pwd -P)" -print 2>/dev/null | grep -F -- "$look" | LC_ALL=C sort | head -3 | tr '\n' ' ')
    [ -z "$unins" ] || verdict 3 ERROR "entries in the JS implementation or binding with $look in their path (Jazzer.js would not instrument them): ${unins% }"
    unins=$(find "$impl_dir" "$cmake_dir" -name node_modules -prune -o -name '*node_modules*' -print 2>/dev/null | LC_ALL=C sort | head -3 | tr '\n' ' ')
    [ -z "$unins" ] || verdict 3 ERROR "entries in the JS implementation or binding whose names contain \"node_modules\" (Jazzer.js would not instrument them): ${unins% }"
    unins=$(find "$impl_dir" "$cmake_dir" -name node_modules -prune -o -name '*.mjs' -print 2>/dev/null | LC_ALL=C sort | head -3 | tr '\n' ' ')
    [ -z "$unins" ] || verdict 3 ERROR "${unins% }: ES modules are not supported by the JS pack in this release; use CommonJS"
    unins=$(find "$impl_dir" "$cmake_dir" -name node_modules -prune -o \( -name '*.cjs' -o -name '*.mts' -o -name '*.cts' -o \( -name '*.ts' ! -name '*.d.ts' \) -o -name '*.node' \) -print 2>/dev/null \
            | LC_ALL=C sort | head -3 | tr '\n' ' ')
    [ -z "$unins" ] || verdict 3 ERROR ".cjs, TypeScript or native addon files in the JS implementation or binding (CommonJS .js only): ${unins% }"
    unins=$(find "$impl_dir" "$cmake_dir" -name node_modules -prune -o -name package.json -type f -print 2>/dev/null | LC_ALL=C sort | while IFS= read -r f; do
              t=$(jq -r 'if type == "object" then (.type // "") else "not an object" end' "$f" 2>/dev/null) || t="not JSON"
              [ "$t" = module ] || [ "$t" = "not an object" ] || [ "$t" = "not JSON" ] && echo "$f ($t)"
            done | head -3 | tr '\n' ' ')
    [ -z "$unins" ] || verdict 3 ERROR "${unins% }: ES modules are not supported by the JS pack in this release; use CommonJS (a package.json in the JS implementation or binding declares them, or does not read)"
    J="$RUN/js"; chmod -R u+w -- "$J" 2>/dev/null; rm -rf -- "$J"; mkdir -p "$J/home" "$J/jz" || verdict 3 ERROR "cannot create $J"
    # Node's module search reads every directory above a module (node_modules, package.json): none may hold either,
    # above the implementation, the binding, the harness's driver or the run's Jazzer.js tree.
    anc=$(for d in "$impl_dir" "$cmake_dir" "$(cd "$HERE/js" && pwd -P)" "$J/jz"; do
            a=$(dirname "$d"); while :; do
              for n in node_modules package.json; do { [ -e "$a/$n" ] || [ -L "$a/$n" ]; } && echo "${a%/}/$n"; done
              [ "$a" = / ] && break; a=$(dirname "$a")
            done
          done | LC_ALL=C sort -u | head -5 | tr '\n' ' ')
    [ -z "$anc" ] || verdict 3 ERROR "Node would read ${anc% } (above the implementation, binding, driver or Jazzer.js tree): remove it or move the project (control c152)"
    # Every Node process: a fixed environment (env -i), a home of its own (no user .npmrc, no global folders).
    nenv=(/usr/bin/env -i HOME="$J/home" PATH="$nd/bin:/usr/bin:/bin" TMPDIR="$TMPDIR" LC_ALL=C.UTF-8)
    cp -- "$HERE/js/npm/package.json" "$HERE/js/npm/package-lock.json" "$J/jz/" && mkdir -- "$J/npm-cache" && cp -r -- "$npc/_cacache" "$J/npm-cache/" && chmod -R u+w -- "$J/npm-cache" \
      || verdict 3 ERROR "cannot copy the npm project or the npm cache into $J"
    if ! (cd "$J/jz" && capped_off "${nenv[@]}" "$nd/bin/node" "$nd/lib/node_modules/npm/bin/npm-cli.js" ci --offline --ignore-scripts \
            --no-audit --no-fund --no-update-notifier --cache "$J/npm-cache" --userconfig "$J/home/.npmrc") > "$J/npm-ci.log" 2>&1; then
      verdict 3 ERROR "npm ci --offline of fuzz/js/npm/package-lock.json from $npc failed: $(grep -m1 -E 'npm error (code|request|[A-Za-z])' "$J/npm-ci.log" | cut -c1-200)"
    fi
    rm -rf -- "$J/npm-cache"
    cmp -s "$HERE/js/npm/package-lock.json" "$J/jz/package-lock.json" || verdict 3 ERROR "npm ci changed the package-lock.json"
    env_tree jazzer_js_node_modules "$J/jz/node_modules" "$FV_JAZZERJS_NODE_MODULES_SHA256"
    JS_JZ="$J/jz"; JS_RW=("$JS_JZ")   # set before the chmod: an interrupt from here on restores it
    chmod -R a-w -- "$J/jz" || verdict 3 ERROR "cannot make $J/jz read-only"   # re-digested by verdict(), then made writable again
    JS_NM="$J/jz/node_modules"
    jcli="$J/jz/node_modules/@jazzer.js/core/dist/cli.js"; [ -f "$jcli" ] || verdict 3 ERROR "no Jazzer.js command line at $jcli"
    env_tool node "$("${nenv[@]}" "$nd/bin/node" --version 2>&1)"
    env_tool jazzer_js "$(jq -r .version "$J/jz/node_modules/@jazzer.js/core/package.json" 2>&1)"
    chmod u+w -- "$RUN/build/lib${target}_oracle.so" 2>/dev/null   # a reused --out after a SIGKILL: left read-only
    if ! { capped_off cmake "${cfg[@]}" && capped_off cmake --build "$RUN/build" --target "${target}_oracle" -j "$FV_JOBS"; } >> "$LOG" 2>&1; then
      verdict 3 ERROR "oracle build failed (see $LOG)"
    fi
    oracle_library
    capped_off clang -shared -fPIC -O2 -I"$nd/include/node" "$HERE/js/fv_oracle_napi.c" -ldl -o "$J/fv_oracle_napi.node" >> "$LOG" 2>&1 \
      || verdict 3 ERROR "the Node-API bridge did not build (see $LOG)"
    EVM_JSON=$(jq -nc --arg n "$("${nenv[@]}" "$nd/bin/node" --version 2>&1)" --arg nt "$(jq -r .trees.node.sha256 <<< "$ENV_JSON")" \
      --arg mt "$(jq -r .trees.jazzer_js_node_modules.sha256 <<< "$ENV_JSON")" --arg ntp "$FV_NODE_TREE_SHA256" --arg mtp "$FV_JAZZERJS_NODE_MODULES_SHA256" \
      --arg jv "$(jq -r .version "$J/jz/node_modules/@jazzer.js/core/package.json")" --arg pl "$(sha256sum < "$HERE/js/npm/package-lock.json" | cut -d' ' -f1)" \
      --arg npm "$("${nenv[@]}" "$nd/bin/node" "$nd/lib/node_modules/npm/bin/npm-cli.js" --version 2>&1)" \
      --arg dr "$(cat "$HERE/js/fv_diff.js" "$HERE/js/fv_input.js" "$HERE/js/fv_look.js" | sha256sum | cut -d' ' -f1)" \
      '{node: $n, node_tree_sha256: $nt, node_tree_pin: $ntp, jazzer_js: $jv, node_modules_sha256: $mt, node_modules_pin: $mtp,
        package_lock_sha256: $pl, npm: $npm,
        install: "npm ci --offline --ignore-scripts (per run, pinned cache copied)", driver_sha256: $dr,
        environment: "env -i: HOME, PATH, TMPDIR, LC_ALL and the driver'"'"'s FV_* only"}')
    # The wrapper: Jazzer.js takes corpus paths before "--" and libFuzzer flags after it; libFuzzer's -timeout is also
    # given as Jazzer.js's own --timeout (milliseconds), which it would otherwise append as -timeout=5 after ours.
    js_wrapper() { # js_wrapper OUT DRIVER EXTRA_ENV...
      local o="$1" drv="$2"; shift 2
      # A reused --out holds the previous run's wrapper (read-only after a SIGKILL): removed first, and the write checked.
      rm -f -- "$o" && { echo '#!/bin/bash -p'
        echo 'p=(); f=(); t=()'
        echo 'for a in "$@"; do case "$a" in -timeout=*) f+=("$a"); t=(--timeout=$(( ${a#-timeout=} * 1000 ))) ;; -*) f+=("$a") ;; *) p+=("$a") ;; esac; done'
        echo 'e=(); for v in FV_FUZZ_ARTIFACT_DIR FV_FUZZ_WORKER FV_LOOK_MARK FV_CLASSIFY FV_CLASSIFY_RENDER FV_CLASSIFY_RETAIN; do [ -z "${!v+x}" ] || e+=("$v=${!v}"); done'
        printf 'exec %s "${e[@]}"' "$(printf '%q ' "${nenv[@]}")"
        printf ' %q' FV_BINDING="$bnd" FV_ORACLE_SO="$so" FV_ORACLE_NAPI="$J/fv_oracle_napi.node" FV_JS_TREE="$J/jz" "$@" \
          "$nd/bin/node" --no-require-module --require "$HERE/js/fv_esm_guard.js" "$jcli" "$drv"
        # Jazzer.js's own default (everything but node_modules), and not the harness's look: naming one replaces the default.
        printf ' "${p[@]}" --includes=%q --excludes=node_modules --excludes=%q' '*' "$look"
        echo ' --sync "${t[@]}" -- "${f[@]}"'
      } > "$o" && chmod +x "$o" || verdict 3 ERROR "cannot write the JS wrapper $o"
    }
    # Wrappers a previous run left in a reused --out (the classify one too, when this run has none) never survive.
    rm -f -- "$RUN/fuzz-$target" "$RUN/classify-$target" || verdict 3 ERROR "cannot remove a previous run's JS wrapper in $RUN"
    BIN="$RUN/fuzz-$target"
    js_wrapper "$BIN" "$HERE/js/fv_diff.js" FV_IMPL_DIR="$impl_dir"
    # The labels-only replay (fuzz/js/fv_classify.js): its own wrapper, never the implementation.
    if [ "${FV_NO_CLASSIFY:-0}" != 1 ]; then
      BIN_CLS="$RUN/classify-$target"
      js_wrapper "$BIN_CLS" "$HERE/js/fv_classify.js" FV_CLASSES_JS="$cmake_dir/classes.js"
      CLS_FILE=(--classes-file "$cmake_dir/classes.js")
    fi
    # The run's own inputs of every Node process after the install: the bridge, the oracle and the wrappers are
    # read-only from here on (chmod a-w, made writable again by js_restore), and every fuzz process sees them, the Lean
    # runtime the oracle loads (the pinned toolchain's libleanshared.so) and the harness's JS drivers through read-only
    # mounts (js_run), in a PID namespace of its own (no /proc/<pid>/root of a process outside it). All of them are
    # digested now and again by verdict(); a change is ERROR naming it, and a file that cannot be read is ERROR now
    # (controls c102c, c102g, c102h, c106i).
    lrt="$LEAN_TC/lib/lean/libleanshared.so"; [ -f "$lrt" ] || verdict 3 ERROR "no Lean runtime $lrt"
    JS_DIG=("napi_bridge $J/fv_oracle_napi.node" "oracle $so" "lean_runtime $lrt" "wrapper_fuzz $BIN")
    [ -z "${BIN_CLS:-}" ] || JS_DIG+=("wrapper_classify $BIN_CLS")
    for jt in fv_diff fv_input fv_look fv_classify fv_sink fv_esm_guard; do JS_DIG+=("driver_$jt $HERE/js/$jt.js"); done
    JS_RW+=("$J/fv_oracle_napi.node" "$so" "$BIN" ${BIN_CLS:+"$BIN_CLS"})
    chmod a-w -- "$J/fv_oracle_napi.node" "$so" "$BIN" ${BIN_CLS:+"$BIN_CLS"} || verdict 3 ERROR "cannot make the run's bridge, oracle or wrappers read-only"
    # By physical path: bwrap cannot make a mount point through a symbolic link (an FV_ROOT whose elan is a link).
    jsro=(); for je in "${JS_DIG[@]}"; do
      jt="${je#* }"; jp=$(realpath -e -- "$jt") || verdict 3 ERROR "cannot resolve $jt for its read-only mount"; jsro+=(--ro-bind "$jp" "$jp"); done
    js_run() { local OFFJ; offjail_args; capped bwrap "${OFFJ[@]}" "${jsro[@]}" -- "$@"; }
    if [ -n "${FV_TEST_HOOK_JS_DIGEST_UNREADABLE:-}" ] && [ -n "${BIN_CLS:-}" ]; then   # controls only (recorded in test_hooks)
      chmod a-r -- "$BIN_CLS" || verdict 3 ERROR "FV_TEST_HOOK_JS_DIGEST_UNREADABLE: cannot make $BIN_CLS unreadable"
    fi
    JS_DIGESTS_START=$(js_digests)
    nodig=$(awk 'NF < 2 { printf "%s ", $1 }' <<< "$JS_DIGESTS_START")
    [ -z "$nodig" ] || verdict 3 ERROR "cannot read the run's ${nodig% } for its digest"
    dg() { awk -v k="$1" '$1 == k { print $2 }' <<< "$JS_DIGESTS_START"; }
    EVM_JSON=$(jq -c --arg br "$(dg napi_bridge)" --arg os "$(dg oracle)" --arg lr "$(dg lean_runtime)" \
      '. + {napi_bridge_sha256: $br, oracle_sha256: $os, lean_runtime_sha256: $lr,
            node_flags: "--no-require-module --require fuzz/js/fv_esm_guard.js",
            rechecked_at_verdict: "the Node.js and Jazzer.js trees, the bridge, the oracle, the Lean runtime, the wrappers and the harness JS drivers are digested again before the verdict; a change is ERROR"}' <<< "$EVM_JSON")
    impl="$impl_dir"
    ;;
  *) verdict 3 ERROR "unknown --lang $lang (cpp|go|rust|python|evm|tron-tvm|ton-tvm|jvm|js)" ;;
esac
classify_line_in() { # a verdict log must never come from the classify build
  local f; for f in "$@"; do [ -f "$f" ] && grep -q 'diff-oracle: CLASSIFY BUILD' "$f" && return 0; done; return 1
}
mkdir -p "$RUN/artifacts" "$RUN/new_corpus"
export LSAN_OPTIONS="detect_leaks=1"
export UBSAN_OPTIONS="print_stacktrace=1:halt_on_error=1"
export FV_FUZZ_ARTIFACT_DIR="$RUN/artifacts"
unset FV_LOOK_MARK FV_LOOK_KEEP   # set below, for the processes that need them

no_classify_why() { # why there is no binary for the labels, from its build's log
  local l="$RUN/build-classify.log"
  if grep -qE "(No rule to make target|unknown target|no such target).*${target}_classify" "$l" 2> /dev/null; then
    echo "the project's build has no target ${target}_classify; add_diff_fuzzer makes it, unless the project carries an older copy of LeanOracle.cmake (then bring its copies of the harness's files up to date, fuzz/check_vendored.sh lists them)"
  else echo "it failed: $(grep -m1 -iE 'error' "$l" 2> /dev/null | cut -c1-160)"; fi; }
less_than_full() { # what this campaign did not do of a full one, from CLASSES_JSON, or nothing (CLOSE asks for a reason then)
  jq -r 'if . == null then "no classification record" else ((.retention // {}) as $r
    | [.skipped, .error, (if .skipped or .error then null elif $r.skipped then "retention: " + $r.skipped
        elif $r.complete != true then "the retention pass is not complete"
        elif ($r.runs // 0) <= ((.inputs // 0) - (($r.retained // []) | length)) then "the retention pass generated nothing: its budget of \($r.runs // 0) executions is not above the number of inputs that it replays first" else null end)] | map(select(. != null)) | join("; ")) end' <<< "${CLASSES_JSON:-null}" 2> /dev/null; }
classify() { # classify corpus|findings — labels only; sets CLASSES_JSON, never the verdict
  # FV_NO_CLASSIFY=1 is recorded, never silent: no labels, and no retention inputs were generated or compared.
  [ "${FV_NO_CLASSIFY:-0}" = 1 ] && { CLASSES_JSON='{"labels_only": true, "skipped": "FV_NO_CLASSIFY=1 in the environment: no classification, and the class-guided retention pass did not run (no retained inputs were compared)", "retention": {"runs": 0, "skipped": "FV_NO_CLASSIFY=1"}}'; return 0; }
  [ -n "$BIN_CLS" ] || { CLASSES_JSON=$(jq -nc --arg l "$RUN/build-classify.log" --arg w "$(no_classify_why)" '{labels_only: true, error: "no classify build: \($w) (see \($l))"}'); return 0; }
  local C="$RUN/classify" hdr=() src=() fnd=() rrc=0
  mkdir -p "$C"; rm -f "$C/log.jsonl"
  [ -f "$cmake_dir/classes.hpp" ] && hdr=(--classes-header "$cmake_dir/classes.hpp")
  if [ "$1" = corpus ]; then
    src=("$corpus"); [ "$merge" -eq 1 ] || src+=("$RUN/new_corpus")
    [ -d "$C/retained" ] && src+=("$C/retained")  # class-guided inputs, each compared by the verdict binary (4b)
    FV_CLASSIFY="$C/log.jsonl" FV_CLASSIFY_TIME_IMPL=1 $CAP_CLS "$BIN_CLS" "${LIMITS[@]}" -runs=0 -artifact_prefix="$C/replay-artifact-" "${src[@]}" > "$C/replay.log" 2>&1
    rrc=$?  # a replay that stopped (a describe() or predicate that raised or panicked) classified only part of the corpus
  else
    for f in "$RUN"/artifacts/*; do [ -f "$f" ] && fnd+=("$f"); done
    [ ${#fnd[@]} -gt 0 ] || return 0
    fnd=(--findings "${fnd[@]}")
  fi
  if ! CLASSES_JSON=$($CAP_CLS python3 -I "$HERE/classify_report.py" --log "$C/log.jsonl" --bin "$BIN_CLS" --out "$C" \
       --corpus "${src[@]}" "${hdr[@]}" "${CLS_FILE[@]}" --retention "$RETAIN_JSON" "${fnd[@]}" 2>> "$C/report.log") || [ -z "$CLASSES_JSON" ]; then
    CLASSES_JSON='{"labels_only": true, "error": "classification failed (see classify/report.log)"}'
  fi
  if [ "$rrc" -ne 0 ]; then
    local why; why=$(grep -m1 -E 'CLASSIFY ERROR|panicked at|Error:|Exception|ERROR: (AddressSanitizer|libFuzzer|UndefinedBehaviorSanitizer)|runtime error:' "$C/replay.log" | cut -c1-200)
    CLASSES_JSON=$(jq -c --arg e "the classification replay exited $rrc, so only part of the corpus is classified: ${why:-see classify/replay.log}" \
      '.error = ((if .error then .error + "; " else "" end) + $e)' <<< "$CLASSES_JSON" 2>/dev/null || echo "$CLASSES_JSON")
  fi
  # Any retention error (a generation that stopped on its own error, one stopped by the time guard, a classify
  # build without retention) means the classification is not what a complete pass would give: classes.error.
  CLASSES_JSON=$(jq -c --argjson r "$RETAIN_JSON" '. + {retention: $r}
    | if (($r // {}).error // null) != null then .error = ((if .error then .error + "; " else "" end) + "retention: " + $r.error) else . end' \
    <<< "$CLASSES_JSON" 2>/dev/null || echo "$CLASSES_JSON")
}

fail_kind() { # fail_kind LOG -> a verdict detail naming what went wrong, or nothing
  local l="$1" jsf
  if grep -q 'diff-oracle: DOMAIN' "$l"; then  # Python: a value outside the declared integer width
    echo "domain: $(grep -m1 -oE 'diff-oracle: DOMAIN at step [0-9]+ \(.*\)' "$l" | sed 's/^diff-oracle: DOMAIN //' | cut -c1-140)"
  elif grep -q 'diff-oracle: MISMATCH' "$l"; then echo "oracle/implementation mismatch"
  elif grep -q 'ERROR: libFuzzer: timeout' "$l"; then echo "HANG: input exceeded ${T_NOW:-$T_OUT} s"   # T_NOW: in the replay that compares the texts
  elif grep -q 'ERROR: libFuzzer: out-of-memory' "$l"; then
    echo "OOM: $(grep -m1 -oE 'out-of-memory \([^)]*\)' "$l")"
  elif grep -q 'ERROR: LeakSanitizer' "$l"; then
    echo "LEAK: $(grep -m1 -oE '(Direct|Indirect) leak of [0-9]+ byte\(s\) in [0-9]+ object\(s\)' "$l")"
  elif grep -q 'Uncaught Python exception' "$l"; then
    echo "python exception: $(grep -A40 'Uncaught Python exception' "$l" | grep -m1 -E '^[A-Za-z_.]*(Error|Exception)' | cut -c1-140)"
  elif grep -q '^== Java Exception: ' "$l"; then  # JVM (Jazzer): an exception the implementation threw
    # Jazzer 0.30.0 reports an OutOfMemoryError or a StackOverflowError as its own FuzzerSecurityIssueLow ("Out of
    # memory", "Stack overflow") with the error as its cause: the class on the first "Caused by:" line of that same
    # finding (its stack trace, up to the first line that is neither indented nor "Caused by:") is named as well.
    local cause; cause=$(awk '/^== Java Exception: / { if (seen) exit; seen = 1; next }
      seen { if (match($0, /^Caused by: [A-Za-z_$][A-Za-z0-9_.$]*/)) { print substr($0, 12, RLENGTH - 11); exit }
             if ($0 !~ /^[ \t]/) exit }' "$l")
    echo "java exception: $(grep -m1 '^== Java Exception: ' "$l" | sed 's/^== Java Exception: //' | cut -c1-150)${cause:+ (caused by $cause)}"
  elif grep -qE '^==[0-9]+== Uncaught Exception: ' "$l"; then  # JavaScript (Jazzer.js): an exception the code threw
    echo "js exception: $(grep -m1 -E '^==[0-9]+== Uncaught Exception: ' "$l" | sed -E 's/^==[0-9]+== Uncaught Exception: //' | cut -c1-150)"
  elif [ "$lang" = js ] && jsf=$(grep -E '^==[0-9]+== ' "$l" | grep -vE '^==[0-9]+== (ERROR|WARNING|INFO|NOTE|SUMMARY):') && [ -n "$jsf" ]; then  # a Jazzer.js bug detector
    echo "js finding: $(head -1 <<< "$jsf" | sed -E 's/^==[0-9]+== //' | cut -c1-150)"
  elif grep -q "panicked at" "$l"; then  # Rust: overflow checks, explicit panics, unwraps
    echo "panic: $(grep -m1 -A1 'panicked at' "$l" | tr '\n' ' ' | sed -E "s/^thread '[^']*' //" | cut -c1-160)"
  elif grep -q '^panic: ' "$l" && grep -qE '^goroutine [0-9]+ .*\[running' "$l"; then  # Go: a panic the code did not recover (the
    # c-archive's runtime then aborts, and libFuzzer keeps the input as crash-*)
    echo "go panic: $(grep -m1 '^panic: ' "$l" | sed 's/^panic: //' | cut -c1-150)"
  elif grep -q '^fatal error: ' "$l" && grep -qE '^goroutine [0-9]+ ' "$l"; then  # Go: a runtime fatal error (concurrent map
    # writes, stack overflow, out of memory): the runtime aborts the fuzz process
    echo "go fatal error: $(grep -m1 '^fatal error: ' "$l" | sed 's/^fatal error: //' | cut -c1-150)"
  elif grep -qE 'ERROR: (AddressSanitizer|UndefinedBehaviorSanitizer)|runtime error:' "$l"; then
    echo "sanitizer: $(grep -m1 -oE '(AddressSanitizer|UndefinedBehaviorSanitizer): [A-Za-z-]+|runtime error: .{0,80}' "$l")"
  elif grep -q 'ERROR: libFuzzer' "$l"; then echo "fuzzer: $(grep -m1 -oE 'ERROR: libFuzzer: [a-z-]+' "$l")"
  fi
}

keep_reproducers() { # a failing input joins the persisted corpus, so replay fails until it is fixed
  [ "$merge" -eq 1 ] || return 0
  # The corpus holds content-named inputs (scripts/source_digests.py): an artifact whose name ends in another hash (the
  # C++ and Rust oracles' mismatch-<fnv1a>) joins it as <prefix>-<sha1 of its content>.
  local f b h n
  for f in "$RUN"/artifacts/*; do
    [ -f "$f" ] || continue
    b=$(basename "$f"); h=$(sha1sum < "$f" | cut -c1-40)
    case "$b" in "$h"|*-"$h") n="$b" ;; *-*) n="${b%-*}-$h" ;; *) n="$h" ;; esac
    cp "$f" "$corpus/$n"
  done
}

# Every process on this host that runs the implementation under test runs in the jail (offjail_args): inside
# capped_off, the local workers of --remote local:K included, except for a language whose driver wrapper enters the
# jail itself (TRON-TVM, TON-TVM: its bwrap call takes offjail_q; nested namespaces are not allowed on every host),
# whose wrapper must then say so, else ERROR. JVM and JS run through jvm_run and js_run, which take the jail too.
# A --remote ssh:NAME:K worker runs on that leased host under its own systemd scope (cgroup caps), not in this jail.
oracle_unchanged   # after every lane's build, before any input runs
# From here no step builds: the binaries and wrappers that hold or load the oracle are read-only in every jail (the code
# under test runs in them, and later processes, replays and the retention start from these files).
[ -n "$BIN_SHA" ] || [ ! -f "$BIN" ] || bin_locked
[ -z "$BIN_CLS" ] || [ ! -f "$BIN_CLS" ] || { FV_JAIL_RO_LAST="$FV_JAIL_RO_LAST:$BIN_CLS"; export FV_JAIL_RO_LAST; }
CAP_BIN=capped_off; CAP_CLS=capped_off
if [ "$lang" = tron-tvm ] || [ "$lang" = ton-tvm ]; then
  for w in "$BIN" ${BIN_CLS:+"$BIN_CLS"}; do
    grep -q -- '--unshare-net' "$w" 2>/dev/null || verdict 3 ERROR "the $lang wrapper $w does not enter its own network namespace"
  done
  CAP_BIN=capped; [ -n "$BIN_CLS" ] && CAP_CLS=capped
fi
# --lang jvm: offline too, each jail with its own /tmp and working directory, the JVM's inputs read-only (jvm_run, above).
[ "$lang" != jvm ] || { CAP_BIN=jvm_run; CAP_CLS=jvm_run; }
# --lang js: offline too, with the run's bridge, oracle, wrappers and the Lean runtime read-only (js_run, above).
[ "$lang" != js ] || { CAP_BIN=js_run; CAP_CLS=js_run; }
if [ -n "${FV_TEST_HOOK_SRC_EDIT:-}" ]; then   # controls only (recorded in test_hooks): a writer after the build
  he="$SRC_IMPL_DIR/$FV_TEST_HOOK_SRC_EDIT"
  case "$(realpath -m "$he")/" in "$(realpath "$SRC_IMPL_DIR")"/?*) ;; *) verdict 3 ERROR "FV_TEST_HOOK_SRC_EDIT names a path outside the implementation directory" ;; esac
  [ -f "$he" ] && [ ! -L "$he" ] || verdict 3 ERROR "FV_TEST_HOOK_SRC_EDIT names no regular file in the implementation directory"
  printf '\n' >> "$he"
fi
# A -runs=0 replay that exits 0 ran every input only if libFuzzer reached its INITED line with at least as many runs as
# the inputs it found: code that ends the process with status 0 (Go's os.Exit, log.Fatal after a zero status, a C
# _exit) skips libFuzzer's own report, and the inputs after it would never be compared. replay_runs LOG prints the
# INITED count, or nothing when the replay stopped short.
replay_runs() {
  local n found
  n=$(grep -m1 -oE '^#[0-9]+[[:space:]]+INITED' "$1" | grep -oE '[0-9]+')
  found=$(grep -oE '^INFO: +[0-9]+ files found in ' "$1" | grep -oE '[0-9]+' | awk '{s += $1} END {print s + 0}')
  [ -n "$n" ] && [ "$n" -ge "$found" ] && echo "$n"
}
# 3. Regression replay of the persisted corpus.
$CAP_BIN "$BIN" "${LIMITS[@]}" -runs=0 -artifact_prefix="$RUN/artifacts/" "$corpus" > "$RUN/replay.log" 2>&1
replay_rc=$?
if [ $replay_rc -eq 0 ] && [ -z "$(replay_runs "$RUN/replay.log")" ]; then
  verdict 3 ERROR "the regression replay exited 0 before running every input (no INITED line, or fewer runs than inputs): the implementation ended the process (os.Exit or log.Fatal in Go?); see $RUN/replay.log"
fi
classify_line_in "$RUN/replay.log" && verdict 3 ERROR "the replay ran a classify build, which never compares"
executor_verdict() { # executor_verdict LOG [EXIT]: an executor failure is ERROR / BLOCKED, never a finding
  # --lang js: the driver's ORACLE ERROR / SETUP ERROR lines count only with the driver's exit 88 (the implementation
  # runs in the same process and could print either line itself).
  local js88=1; [ "$lang" = js ] && [ "${2:-}" != 88 ] && js88=0
  if grep -q '^fv_ton_tvm: DEPLOYED CODE MISMATCH' "$1"; then
    verdict 2 BLOCKED "$(grep -m1 '^fv_ton_tvm: DEPLOYED CODE MISMATCH' "$1" | sed 's/^fv_ton_tvm: //' | cut -c1-200)"
  elif grep -q '^fv_ton_tvm: EXECUTOR ERROR' "$1"; then
    verdict 3 ERROR "TON-TVM reference executor: $(grep -m1 '^fv_ton_tvm: EXECUTOR ERROR' "$1" | sed 's/^fv_ton_tvm: EXECUTOR ERROR: //' | cut -c1-200)"
  elif [ "$lang" = ton-tvm ] && grep -q 'ERROR: libFuzzer: timeout' "$1"; then
    verdict 3 ERROR "TON-TVM reference executor: an input exceeded the per-input timeout (${T_NOW:-$T_OUT} s): the executor's time, not a finding"
  elif grep -q '^fv_tron_tvm: DEPLOYED CODE MISMATCH' "$1"; then
    verdict 2 BLOCKED "$(grep -m1 '^fv_tron_tvm: DEPLOYED CODE MISMATCH' "$1" | sed 's/^fv_tron_tvm: //' | cut -c1-200)"
  elif grep -q '^fv_tron_tvm: EXECUTOR ERROR' "$1"; then
    verdict 3 ERROR "TRON-TVM reference executor: $(grep -m1 '^fv_tron_tvm: EXECUTOR ERROR' "$1" | sed 's/^fv_tron_tvm: EXECUTOR ERROR: //' | cut -c1-200)"
  elif [ $js88 = 1 ] && grep -q '^diff-oracle: ORACLE ERROR' "$1"; then
    verdict 3 ERROR "oracle: $(grep -m1 '^diff-oracle: ORACLE ERROR' "$1" | sed 's/^diff-oracle: ORACLE ERROR: //' | cut -c1-200)"
  elif [ $js88 = 1 ] && grep -q '^diff-oracle: SETUP ERROR' "$1"; then   # --lang js: the binding, implementation or bridge did not load
    verdict 3 ERROR "setup: $(grep -m1 '^diff-oracle: SETUP ERROR' "$1" | sed 's/^diff-oracle: SETUP ERROR: //' | cut -c1-200)"
  elif [ "$lang" = tron-tvm ] && grep -q 'ERROR: libFuzzer: timeout' "$1"; then
    # The contract's own execution is bounded by energy; an input over the per-input timeout means the
    # reference executor was slow (JVM, trace, host), not a contract finding: ERROR, nothing kept.
    verdict 3 ERROR "TRON-TVM reference executor: an input exceeded the per-input timeout (${T_NOW:-$T_OUT} s): the executor's time, not a finding"
  fi
  # The process died in the driver's own look (look_behind): not a finding, but it may be damage that impl_step left. A mismatch
  # stays one. Memory used up: look_behind.
  local at; at=$(od -An -tu1 -N1 "$1.look" 2>/dev/null | tr -d ' ')
  if [ "${at:-0}" != 0 ] && ! grep -qE 'diff-oracle: MISMATCH|ERROR: [A-Za-z]+: out.of.memory' "$1"; then
    case "$at" in
      1) at="while the binding's print_state (show_state) printed the oracle's state" ;;
      2) at="while the binding's print_state (show_state) printed the state that impl_step returned, after it printed the oracle's: the fault is print_state's, or impl_step left it in that state (a pointer into freed memory, a value out of range)" ;;
      *) at="while it compared the texts of two states" ;; esac
    verdict 3 ERROR "setup: the driver was stopped $at. $(fail_kind "$1"); read the report in $1"
  fi
}
if [ $replay_rc -ne 0 ]; then
  executor_verdict "$RUN/replay.log" "$replay_rc"
  cp "$RUN/replay.log" "$RUN/campaign.log"
  classify findings
  rkind=$(fail_kind "$RUN/replay.log")
  [ -n "$rkind" ] || verdict 3 ERROR "regression replay exited $replay_rc without a finding (see $RUN/replay.log)"
  verdict 1 FAIL "regression replay failed on the persisted corpus: $rkind"
fi
rm -f "$RUN"/artifacts/*
# 3b. The look behind an equal of the binding. The search looks only with what the fuzzer cannot see, this replay with everything: the
# driver asks print_state (show_state, showState) for the texts of two states that `same` calls equal and whose bytes differ (JVM: that
# are no plain values), or u64_values (u64Values) for both lists. In the search the fuzzer would follow what happens there (control
# c191). First here for the corpus, so that a binding at fault is known before the campaign, and after the campaign for the first input
# of each process whose two states had other bytes, for the new inputs, and for those that the retention kept.
# FV_LOOK_MARK switches it on: a file in which the driver keeps a byte while it looks; executor_verdict reads it.
# The same binary has run every one of these inputs without the texts. So this replay looks for no leaks, an input has more time, and
# memory or time that is used up all the same is an ERROR. A mismatch, or a report from outside the look, is a finding as anywhere.
# What is lost between the search and the replay is no ERROR; it is said behind the PASS (same_alone reads look-notes.log).
look_note() { printf 'diff-oracle: NOTE compared by `same` alone: %s\n' "$1" >> "$RUN/look-notes.log"; }
look_behind() { # look_behind NAME DIR...: every input of these directories, once; the log is RUN/look-NAME.log
  local l="$RUN/look-$1.log" n rc kind T_NOW=$((2 * T_OUT + 10)); driver_looks || return 0
  n=$(find "${@:2}" -type f | wc -l); [ "$n" -gt 0 ] || [ "$1" = corpus ] || return 0   # an empty corpus: libFuzzer's own empty input
  shift
  printf '\0' > "$l.look" || verdict 3 ERROR "cannot write $l.look"
  LSAN_OPTIONS=detect_leaks=0 FV_LOOK_MARK="$l.look" FV_LOOK_SECONDS=600 $CAP_BIN "$BIN" "${LIMITS[@]}" -timeout="$T_NOW" -report_slow_units="$T_NOW" -detect_leaks=0 -runs=0 -artifact_prefix="$RUN/artifacts/look-" "$@" > "$l" 2>&1
  rc=$?
  classify_line_in "$l" && verdict 3 ERROR "the look behind \`same\` ran a classify build, which never compares"
  if [ $rc -ne 0 ]; then
    executor_verdict "$l" "$rc"
    kind=$(fail_kind "$l")
    if ! grep -q 'diff-oracle: MISMATCH' "$l" && grep -qE 'ERROR: libFuzzer: timeout|ERROR: [A-Za-z]+: out.of.memory|^== Java Exception: .*(Out of memory|OutOfMemoryError)|^fatal error: .*(out of memory|cannot allocate memory)|^memory allocation of [0-9]+ bytes failed' "$l"; then
      verdict 3 ERROR "setup: memory or time was used up in the replay that looks behind \`same\` (print_state, show_state, showState, u64_values); the same inputs passed without that look. $kind; read the report in $l"
    fi
    cat "$l" >> "$RUN/campaign.log"
    keep_reproducers
    classify findings
    [ -n "$kind" ] || verdict 3 ERROR "the replay that compares the texts exited $rc without a finding (see $l)"
    verdict 1 FAIL "the replay that compares the texts failed on an input that passed before: $kind"
  fi
  [ -n "$(replay_runs "$l")" ] || verdict 3 ERROR "the replay that compares the texts exited 0 before running every input (no INITED line, or fewer runs than inputs): the implementation ended the process (os.Exit or log.Fatal in Go?); see $l"
  # An input counts once, by its content, however many replays ran it. libFuzzer reads sub-directories too, and no empty file.
  find -L "$@" -type f -size +0c -exec sha256sum {} + | cut -c1-64 >> "$RUN/look-inputs.txt"; TO_LOOK=$(LC_ALL=C sort -u "$RUN/look-inputs.txt" | grep -c .)
  rc=$(grep -m1 -oE '^diff-oracle: LOOK ENDS after [0-9]+' "$l" | grep -oE '[0-9]+$')   # the time for the looks was used up; one of them was libFuzzer's empty input
  n=$(grep -oE '^INFO: +[0-9]+ files found in ' "$l" | grep -oE '[0-9]+' | awk '{s += $1} END {print s + 0}')
  [ -z "$rc" ] || { rc=$((rc > 0 ? rc - 1 : 0)); [ "$rc" -ge "$n" ] || LOOK_LOST=$((LOOK_LOST + n - rc)); }
  LOOKED=$((TO_LOOK > LOOK_LOST ? TO_LOOK - LOOK_LOST : 0))
}
look_behind corpus "$corpus"

# 4. Campaign.
# Every worker's -runs adds the corpus replay libFuzzer does first (one unit per input plus the empty
# input); only executions after INITED are counted (fuzz/worker/merge.py), and with --runs R the run
# is countable only when that total reaches R.
t0=$(date +%s.%N)
if [ -n "$remote" ] && [ "$lang" != cpp ]; then verdict 3 ERROR "--remote supports --lang cpp"; fi
replay_units() { echo $(( $(find "$@" -maxdepth 1 -type f 2>/dev/null | wc -l) + 1 )); }
q() { printf '%q ' "$@"; }
to_bytes() { # 32G / 512M / 1024K / plain bytes -> bytes, or nothing
  [[ "$1" =~ ^([0-9]+)([KMGT]?)$ ]] || return 0
  local n=${BASH_REMATCH[1]}; case "${BASH_REMATCH[2]}" in K) n=$((n << 10)) ;; M) n=$((n << 20)) ;; G) n=$((n << 30)) ;; T) n=$((n << 40)) ;; esac; echo "$n"; }
bundle_strict() { # bundle_strict DIR -> nothing if DIR holds exactly its manifest's files, else why not
  ( cd "$1" 2>/dev/null || { echo "no bundle directory"; exit 0; }
    [ -f MANIFEST.sha256 ] || { echo "no MANIFEST.sha256"; exit 0; }
    [ ! -e out ] || { echo "holds out/"; exit 0; }
    l=$(find . -type l -printf '%P ' | head -c 200); [ -z "$l" ] || { echo "holds symbolic links: $l"; exit 0; }
    o=$(find . ! -type f ! -type d -printf '%P ' | head -c 200); [ -z "$o" ] || { echo "holds special files (FIFO, device, socket): $o"; exit 0; }
    x=$(comm -23 <(find . -type f ! -path ./MANIFEST.sha256 -printf '%P\n' | LC_ALL=C sort) \
                 <(awk '{ sub(/^[0-9a-f]+  /, ""); print }' MANIFEST.sha256 | LC_ALL=C sort) | head -5 | tr '\n' ' ')
    [ -z "$x" ] || { echo "holds files not in MANIFEST.sha256: $x"; exit 0; }
    c=$(sha256sum --quiet -c MANIFEST.sha256 2>&1) || echo "files differ from MANIFEST.sha256: $(echo "$c" | head -3 | tr '\n' ' ')" )
}
per=""; [ -n "$runs" ] && per=$(( (runs + jobs + rk - 1) / (jobs + rk) ))   # post-replay executions per worker
if [ -n "$remote" ]; then
  # The bundle: this build's fuzzer and everything it needs at run time, hash-pinned.
  BD="$RUN/bundle"; rm -rf "${BD:?}"; mkdir -p "$BD/bin" "$BD/lib" "$BD/corpus"
  cp "$BIN" "$BD/bin/fuzzer"; cp "$LEAN_TC/lib/lean/libleanshared.so" "$BD/lib/"
  cp "$HERE/worker/fv_worker.sh" "$HERE/worker/fv_guard.sh" "$BD/"; find "$corpus" -maxdepth 1 -type f -exec cp -t "$BD/corpus" {} +
  # The symbol versions are read with objdump, which must succeed: a failed read would look like "needs nothing".
  dyn=$(objdump -T "$BD/bin/fuzzer" "$BD/lib/libleanshared.so" 2> "$RUN/objdump.err") \
    || verdict 3 ERROR "objdump -T could not read the bundle's binaries: $(head -c 200 "$RUN/objdump.err")"
  dynx=$(objdump -T "$BD/bin/fuzzer" 2>> "$RUN/objdump.err") || verdict 3 ERROR "objdump -T could not read the fuzzer: $(head -c 200 "$RUN/objdump.err")"
  { echo "glibc_max $(grep -oE 'GLIBC_[0-9.]+' <<< "$dyn" | sed 's/GLIBC_//' | sort -V | tail -1)"
    echo "glibcxx_max $(grep -oE 'GLIBCXX_[0-9.]+' <<< "$dynx" | sed 's/GLIBCXX_//' | sort -V | tail -1)"; } > "$BD/REQUIRES"
  # The worker's target, checked here, before anything is shipped or any ssh connection opens: an ssh
  # worker must declare it (FV_WORKER_GLIBC_MAX_<NAME>, FV_WORKER_GLIBCXX_MAX_<NAME>); a local one may
  # (_LOCAL). A bundle needing newer symbol versions than the target is BLOCKED.
  tn=${rname:-LOCAL}; gv="FV_WORKER_GLIBC_MAX_$tn"; xv="FV_WORKER_GLIBCXX_MAX_$tn"
  need_g=$(sed -n 's/^glibc_max //p' "$BD/REQUIRES"); need_x=$(sed -n 's/^glibcxx_max //p' "$BD/REQUIRES")
  # A dynamically linked fuzzer always needs some GLIBC_ version (GLIBCXX_ may be absent: libstdc++ linked statically).
  [ -n "$need_g" ] || verdict 3 ERROR "no GLIBC_ symbol version found in the bundle's binaries (objdump -T): the requirement cannot be checked"
  for v in "$gv" "$xv"; do   # a target is a version: digits and dots (anything else would compare arbitrarily)
    [ -z "${!v:-}" ] || [[ "${!v}" =~ ^[0-9]+(\.[0-9]+)*$ ]] || verdict 3 ERROR "$v=\"${!v}\" (config/hosts.env) is not a version such as 2.39 or 3.4.32"
  done
  if [ -n "$rname" ] && { [ -z "${!gv:-}" ] || [ -z "${!xv:-}" ]; }; then
    verdict 3 ERROR "worker $rname has no glibc / libstdc++ target ($gv, $xv in config/hosts.env): the gate checks a bundle against it before shipping"
  fi
  newer() { [ -n "$1" ] && [ -n "$2" ] && [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" = "$1" ]; }  # newer A B: A > B
  if newer "$need_g" "${!gv:-}" || newer "$need_x" "${!xv:-}"; then
    verdict 2 BLOCKED "the bundle needs glibc ${need_g:-none} / GLIBCXX ${need_x:-none}, worker ${rname:-local} provides ${!gv:-?} / ${!xv:-?} (build with the pinned sysroot: FV_BUILD_SYSROOT)"
  fi
  (cd "$BD" && find . -type f ! -name MANIFEST.sha256 -printf '%P\0' | LC_ALL=C sort -z | xargs -0 sha256sum -- > MANIFEST.sha256)
  built_sha=$(sha256sum < "$BD/MANIFEST.sha256" | cut -d' ' -f1)
  tar -cf "$RUN/bundle.tar" -C "$RUN" bundle
  [ -z "$bundle_out" ] || cp "$RUN/bundle.tar" "$bundle_out"
  ship="${bundle_in:-$RUN/bundle.tar}"
  # The gate checks what it ships: only bundle/ members, no '..', then (extracted) exactly the
  # manifest's files with their hashes, and the manifest must be this build's.
  # (The member list is read once into a variable: `tar -tf | grep -q` under pipefail is 141, "not found", when the
  # pattern is found early in a long list.)
  if members=$(tar -tf "$ship" 2>/dev/null); then bad=$(grep -vE '^bundle(/[^/]+)*/?$' <<< "$members" | head -3); else members=""; bad="unreadable"; fi
  [ -z "$bad" ] && ! grep -qE '(^|/)\.\.(/|$)' <<< "$members" \
    || verdict 2 BLOCKED "the bundle $ship has members outside bundle/: $(echo $bad | head -c 200)"
  RB="$RUN/remote-local"; rm -rf "${RB:?}"; mkdir -p "$RB"; tar -xf "$ship" -C "$RB" || verdict 3 ERROR "cannot read bundle $ship"
  why=$(bundle_strict "$RB/bundle")
  [ -z "$why" ] || verdict 2 BLOCKED "the bundle is not exactly its manifest: $why"
  given_sha=$(sha256sum < "$RB/bundle/MANIFEST.sha256" | cut -d' ' -f1)
  [ "$given_sha" = "$built_sha" ] || { REMOTE_JSON=$(jq -n --arg t "$([ -n "$rname" ] && echo "ssh:$rname" || echo local)" --arg b "$given_sha" --arg bb "$built_sha" '{transport: $t, bundle_sha256: $b, built_sha256: $bb}')
    verdict 2 BLOCKED "the remote bundle (manifest sha256 $given_sha) is not this build's ($built_sha)"; }
fi
rseed=$(( $(od -An -N4 -tu4 /dev/urandom) % 1000000000 + 1 ))
seed0=$rseed
rruns=""; [ -n "$runs" ] && rruns=$(( per * rk ))
# Remote worker over ssh: one ControlMaster per campaign, absolute paths, every word quoted, its own
# systemd scope with a run-time cap; whatever happens, the gate's exit stops the scope, removes the
# remote work dir and closes the connection.
# Cleanup touches only what this run created: the scope once this run started it, the work dir once
# this run's own mkdir made it (a name clash with another run never removes that run's files).
unit_started=0; rd_owned=0
remote_cleanup() {
  if [ -n "${ctl:-}" ] && [ -S "$ctl" ]; then
    local c=""
    [ "$unit_started" = 1 ] && c+="systemctl --user stop $(q "$unit.scope") 2>/dev/null; "
    [ "$rd_owned" = 1 ] && c+="rm -rf -- $(q "$RD"); "
    [ -z "$c" ] || "${SSH[@]}" "$c" < /dev/null > /dev/null 2>&1
    fv_ssh -o ControlPath="$ctl" -O exit "${dest[@]}" > /dev/null 2>&1
  fi
  # the control directory: this run's mktemp, holding only the socket
  [ -z "${ctld:-}" ] || { rm -f -- "$ctld/c"; rmdir -- "$ctld" 2>/dev/null; }
}
if [ -n "$rname" ]; then
  dv="FV_WORKER_SSH_$rname"; read -r -a dest <<< "${!dv:-}"
  [ ${#dest[@]} -gt 0 ] || verdict 3 ERROR "no ssh arguments for worker $rname (set $dv in config/hosts.env)"
  rid="fv-$(basename "$RUN")"; [[ "$rid" =~ ^[A-Za-z0-9._-]+$ ]] || verdict 3 ERROR "run name '$rid' has characters other than A-Z a-z 0-9 . _ -"
  rid="$rid-$(od -An -N4 -tx4 /dev/urandom | tr -d ' \n')"   # unique per run: two runs with one --out name never share
  unit="$rid"
  quota="${FV_WORKER_QUOTA_PCT:-$((rk * 100))}"; [[ "$quota" =~ ^[0-9]+$ ]] || verdict 3 ERROR "FV_WORKER_QUOTA_PCT '$quota' is not a number"
  memb=$(to_bytes "${FV_WORKER_MEMMAX:-32G}"); [ -n "$memb" ] || verdict 3 ERROR "FV_WORKER_MEMMAX '${FV_WORKER_MEMMAX:-}' is not a size"
  need=$(( rk * RSS_MB * 1048576 + ${FV_WORKER_MEM_MARGIN_MB:-2048} * 1048576 ))
  [ "$memb" -ge "$need" ] || verdict 3 ERROR "MemoryMax $memb B is below $rk x rss_limit_mb $RSS_MB + margin ($need B); lower K or raise FV_WORKER_MEMMAX"
  maxsec="${FV_WORKER_MAX_SEC:-$([ -n "$secs" ] && echo $(( secs * 3 + 3600 )) || echo 172800)}"
  [[ "$maxsec" =~ ^[0-9]+$ ]] || verdict 3 ERROR "FV_WORKER_MAX_SEC '$maxsec' is not a number"
  # The ControlMaster socket lives in a mode-700 directory of its own, short enough for a Unix socket path (108 bytes,
  # and ssh binds a 17-character temporary name beside it first): under the caller's XDG_RUNTIME_DIR when set, else
  # under /tmp (the directory holds only the socket, never data). Removed on exit; which one is recorded
  # (remote.control_dir). Under RUN (v0.3.x) a long --out made the path too long and ssh failed without a reason.
  if [ -n "$fv_xdg_rt" ] && [ -d "$fv_xdg_rt" ] && [ ! -L "$fv_xdg_rt" ]; then cbase="$fv_xdg_rt"; ckind=xdg_runtime_dir; else cbase=/tmp; ckind=tmp; fi
  trap 'remote_cleanup; kill_local' EXIT; trap 'exit 130' INT TERM HUP
  ctld=$(/usr/bin/mktemp -d "$cbase/fv-ssh.XXXXXXXX") && [ -d "$ctld" ] && [ ! -L "$ctld" ] && chmod 700 "$ctld" \
    || { ctld=""; verdict 3 ERROR "cannot create the ssh control directory under $cbase"; }
  ctl="$ctld/c"
  [ $(( ${#ctl} + 17 )) -lt 108 ] || verdict 3 ERROR "the ssh control socket path $ctl is too long for a Unix socket (${#ctl} + 17 bytes, limit 107)"
  SSH=(fv_ssh -o ControlPath="$ctl" -o BatchMode=yes "${dest[@]}")
  fv_ssh -o ControlMaster=yes -o ControlPath="$ctl" -o ControlPersist=no -o BatchMode=yes -o ConnectTimeout=20 -fN "${dest[@]}" \
    || { ctl=""; verdict 3 ERROR "cannot open the ssh connection to worker $rname"; }
  rhome=$("${SSH[@]}" 'printf %s "$HOME"' < /dev/null)
  [[ "$rhome" =~ ^/[A-Za-z0-9._/-]+$ ]] || verdict 3 ERROR "worker $rname reports an unusable home directory '$rhome'"
  rv="FV_WORKER_ROOT_$rname"; wroot="${!rv:-$rhome/fv-work}"   # the worker's work root (default ~/fv-work)
  [[ "$wroot" =~ ^/[A-Za-z0-9._/-]+$ ]] || verdict 3 ERROR "worker $rname: unusable work root '$wroot'"
  RD="$wroot/$rid"
  if "${SSH[@]}" "systemctl --user list-units --all --plain --no-legend $(q "$unit.scope") 2>/dev/null | grep -q ." < /dev/null; then
    verdict 3 ERROR "worker $rname already has a unit $unit.scope: refusing to run under its name"
  fi
  "${SSH[@]}" "mkdir -p -m 0700 $(q "$wroot") && mkdir -m 0700 $(q "$RD")" < /dev/null \
    || verdict 3 ERROR "cannot create the work directory $RD on worker $rname (it may exist: another run's; left untouched)"
  rd_owned=1
  "${SSH[@]}" "cat > $(q "$RD/bundle.tar")" < "$ship" || verdict 3 ERROR "cannot copy the bundle to worker $rname"
  # Guard overrides (FV_GUARD_*: fake probes and thresholds) reach the worker only if the gate's
  # environment sets them, and fuzz.json lists their names: a production run shows none.
  genv=(); while IFS= read -r v; do [[ "$v" =~ ^FV_GUARD_[A-Z0-9_]+$ ]] && genv+=("$v=${!v}"); done < <(compgen -e | LC_ALL=C sort)
  # The lease's restart unit for this worker (config/hosts.env), if any: a site policy, not an override.
  lrv="FV_WORKER_RESTART_UNIT_$rname"; lru="${!lrv:-}"
  [ -z "$lru" ] || [[ "$lru" =~ ^[A-Za-z0-9@._-]+\.(service|timer)$ ]] || verdict 3 ERROR "$lrv '$lru' is not a systemd unit name"
  GUARD_OVERRIDES=$(printf '%s\n' "${genv[@]%%=*}" | jq -Rsc 'split("\n") | map(select(. != ""))')
  rcmd="tar -xf $(q "$RD/bundle.tar") -C $(q "$RD") && rm -f -- $(q "$RD/bundle.tar") && $(q env "${genv[@]}" FV_GUARDS="${FV_WORKER_GUARDS:-1}" \
    FV_EXPECT_CPU_PCT="$quota" FV_EXPECT_MEM_BYTES="$memb" FV_LEASE_RESTART_UNIT="$lru" systemd-run --user --scope --quiet --unit="$unit" \
    -p CPUQuota="$quota%" -p MemoryMax="$memb" -p RuntimeMaxSec="$maxsec" nice -n 19 ionice -c3 \
    bash "$RD/bundle/fv_worker.sh" "$RD/bundle" "$jobs" "$rk" "$rruns" "${secs:-}" "$seed0" "${LIMITS[@]}" "${LENS[@]}")"
  unit_started=1   # from here the scope may exist: cleanup stops it
  "${SSH[@]}" "$rcmd" < /dev/null > "$RUN/remote.log" 2>&1 &
  rpid=$!
elif [ -n "$remote" ]; then
  # The local worker inherits this environment: record the FV_GUARD_* names it sees.
  GUARD_OVERRIDES=$(compgen -e | grep -E '^FV_GUARD_[A-Z0-9_]+$' | LC_ALL=C sort | jq -Rsc 'split("\n") | map(select(. != ""))')
  # Its jail may write only $RB (the unpacked bundle; its temporary files in $RB/tmp), not the run directory or the
  # corpus: out/ comes back to the gate through unpack_out.py, as from an ssh worker (control c172).
  rm -rf -- "${RB:?}/tmp" && mkdir -m 700 -- "$RB/tmp" || verdict 3 ERROR "cannot create $RB/tmp"
  FV_JAIL_RW="$RB" TMPDIR="$RB/tmp" capped_off bash "$RB/bundle/fv_worker.sh" "$RB/bundle" "$jobs" "$rk" "$rruns" "${secs:-}" "$seed0" \
    "${LIMITS[@]}" "${LENS[@]}" > "$RUN/remote.log" 2>&1 &
  rpid=$!
fi
rm -rf -- "${RUN:?}/look-kept" "${RUN:?}/look-first" "${RUN:?}/look-again" && mkdir -- "$RUN/look-kept" || verdict 3 ERROR "cannot create $RUN/look-kept"
export FV_LOOK_KEEP="$RUN/look-kept"   # the search only: the driver leaves the first input there whose two states have other bytes
mkdir -p "$RUN/workers"; : > "$RUN/batches.tsv"; extra=$(replay_units "$RUN/new_corpus" "$corpus"); camp_t0=$(date +%s)
if [ "$jobs" -eq 1 ] && [ -z "$remote" ]; then
  limit=(); [ -n "$secs" ] && limit+=(-max_total_time="$secs"); [ -n "$runs" ] && limit+=(-runs="$(( runs + extra ))")
  # The seed is drawn here (rseed) and passed, never left to libFuzzer's clock: fuzz.json "seed" and the batch line
  # record it (control c142); a replay from it is not guaranteed bit-exact (libFuzzer's feedback can depend on addresses).
  $CAP_BIN "$BIN" "${limit[@]}" "${LIMITS[@]}" "${LENS[@]}" -seed="$seed0" -print_final_stats=1 -artifact_prefix="$RUN/artifacts/" \
    "$RUN/new_corpus" "$corpus" > "$RUN/campaign.log" 2>&1
  e=$?; printf '0\t0\t0\t%s\tdone\t%s\t%s\n' "$seed0" "$e" "$RUN/campaign.log" >> "$RUN/batches.tsv"
  single=1
else
  single=0; wlimit=(); [ -n "$secs" ] && wlimit+=(-max_total_time="$secs"); [ -n "$per" ] && wlimit+=(-runs="$(( per + extra ))")
  pids=()
  for ((w = 0; w < jobs; w++)); do
    $CAP_BIN env FV_FUZZ_WORKER="$w" "$BIN" "${wlimit[@]}" "${LIMITS[@]}" "${LENS[@]}" -seed=$((seed0 + w)) -print_final_stats=1 \
      -artifact_prefix="$RUN/artifacts/w$w-" "$RUN/new_corpus" "$corpus" > "$RUN/workers/w$w.log" 2>&1 &
    pids+=($!)
  done
  for ((w = 0; w < jobs; w++)); do
    wait "${pids[$w]}"; e=$?
    printf '%s\t0\t0\t%s\tdone\t%s\t%s\n' "$w" "$((seed0 + w))" "$e" "$RUN/workers/w$w.log" >> "$RUN/batches.tsv"
    { echo "=== worker $w (seed $((seed0 + w)), exit $e)"; cat "$RUN/workers/w$w.log"; } >> "$RUN/campaign.log"
  done
fi
# --runs: top-up batches for the local workers. A worker's corpus replay can be longer than `extra` counted: the
# workers share new_corpus, so one that lists it later also replays the units the others added (any other replay
# overrun, such as libFuzzer's leak check running an input again, is handled the same way). That leaves the worker's
# post-replay executions short of its share. Each local worker then runs further batches, as the remote runner does (fuzz/worker/fv_worker.sh),
# until its share is done: the corpus recounted, -runs = what is left + the recounted replay + the replay overrun its
# last batch showed (INITED minus the replay counted; more executions than asked are harmless), the seed
# seed0 + W + 1000003 * B, one batches.tsv line per batch; at most TOPUP_MAX batches after the first. A batch that
# failed, or ended without final stats or an INITED line, ends the top-up (merge.py decides). merge.py still requires
# a post-replay total >= R.
TOPUP_MAX=10; topups=0; topup_cap=false; topup_time=false
if [ -n "$runs" ]; then
  batch_stats() { # batch_stats LOG -> "POST_REPLAY INITED" (as merge.py reads them), or nothing
    local ex ini
    ex=$(grep -E '^stat::number_of_executed_units: *[0-9]+ *$' "$1" 2>/dev/null | tail -1 | grep -oE '[0-9]+')
    ini=$(grep -m1 -oE '^#[0-9]+[[:space:]]+INITED[[:space:]]+cov:' "$1" 2>/dev/null | grep -oE '^#[0-9]+' | tr -d '#')
    [[ "$ex" =~ ^[0-9]+$ ]] && [[ "$ini" =~ ^[0-9]+$ ]] && [ "$ex" -ge "$ini" ] && echo "$(( ex - ini )) $ini"
  }
  share=$([ "$single" -eq 1 ] && echo "$runs" || echo "$per"); rem=(); over=(); topup_ok=1
  for ((w = 0; w < jobs; w++)); do
    lg=$([ "$single" -eq 1 ] && echo "$RUN/campaign.log" || echo "$RUN/workers/w$w.log")
    ex0=$(awk -F'\t' -v w="$w" '$1 == w && $2 == 0 && $3 == 0 { print $6 }' "$RUN/batches.tsv")
    read -r d ini <<< "$(batch_stats "$lg")"
    if [ "$ex0" = 0 ] && [ -n "${d:-}" ]; then rem[$w]=$(( share - d )); over[$w]=$(( ini > extra ? ini - extra : 0 ))
    else rem[$w]=0; over[$w]=0; topup_ok=0; fi
  done
  mkdir -p "$RUN/workers"
  # One worker: its first batch wrote campaign.log, and the top-up logs are appended there. Its batches.tsv line then
  # points to a copy of that first log (workers/w0.b0.log), so merge.py reads batch 0's own stats, not the last batch's.
  if [ "$single" -eq 1 ] && [ "$topup_ok" -eq 1 ] && [ "${rem[0]}" -gt 0 ]; then
    { cp "$RUN/campaign.log" "$RUN/workers/w0.b0.log" \
      && printf '0\t0\t0\t-\tdone\t%s\t%s\n' "$(awk -F'\t' 'NR == 1 { print $6 }' "$RUN/batches.tsv")" "$RUN/workers/w0.b0.log" > "$RUN/batches.tsv.new" \
      && mv "$RUN/batches.tsv.new" "$RUN/batches.tsv"; } || verdict 3 ERROR "could not keep batch 0's log apart for the top-up (workers/w0.b0.log)"
  fi
  # With --time as well, a top-up gets the campaign's remaining time as its -max_total_time, and none starts once it
  # is spent (as the remote runner, fuzz/worker/fv_worker.sh): a batch 0 that stopped on time ends ERROR, not countable.
  # One worker: its top-ups run without FV_FUZZ_WORKER, as its batch 0 did.
  for ((b = 1; b <= TOPUP_MAX && topup_ok == 1; b++)); do
    todo=(); for ((w = 0; w < jobs; w++)); do [ "${rem[$w]}" -gt 0 ] && todo+=("$w"); done
    [ ${#todo[@]} -gt 0 ] || break
    tl=(); if [ -n "$secs" ]; then left=$(( secs - ($(date +%s) - camp_t0) )); [ "$left" -gt 0 ] || { topup_time=true; break; }; tl=(-max_total_time="$left"); fi
    extra=$(replay_units "$RUN/new_corpus" "$corpus"); pids=(); topups=$((topups + ${#todo[@]}))
    for w in "${todo[@]}"; do
      wenv=(); [ "$single" -eq 1 ] || wenv=(FV_FUZZ_WORKER="$w")
      $CAP_BIN env "${wenv[@]}" "$BIN" -runs="$(( rem[w] + extra + over[w] ))" "${tl[@]}" "${LIMITS[@]}" "${LENS[@]}" \
        -seed=$(( seed0 + w + 1000003 * b )) -print_final_stats=1 -artifact_prefix="$RUN/artifacts/w$w-b$b-" \
        "$RUN/new_corpus" "$corpus" > "$RUN/workers/w$w.b$b.log" 2>&1 &
      pids+=($!)
    done
    i=0
    for w in "${todo[@]}"; do
      wait "${pids[$i]}"; e=$?; i=$((i + 1)); s=$(( seed0 + w + 1000003 * b ))
      printf '%s\t0\t%s\t%s\tdone\t%s\t%s\n' "$w" "$b" "$s" "$e" "$RUN/workers/w$w.b$b.log" >> "$RUN/batches.tsv"
      { echo "=== worker $w batch $b (top-up: ${rem[$w]} post-replay executions left; seed $s, exit $e)"; cat "$RUN/workers/w$w.b$b.log"; } >> "$RUN/campaign.log"
      d=""; ini=""; read -r d ini <<< "$(batch_stats "$RUN/workers/w$w.b$b.log")"
      if [ "$e" -eq 0 ] && [ -n "$d" ]; then rem[$w]=$(( rem[w] - d )); over[$w]=$(( ini > extra ? ini - extra : 0 )); else topup_ok=0; fi
    done
  done
  if [ "$topup_ok" -eq 1 ] && [ "$b" -gt "$TOPUP_MAX" ]; then
    for ((w = 0; w < jobs; w++)); do [ "${rem[$w]}" -le 0 ] || topup_cap=true; done
  fi
fi
if [ -n "$remote" ]; then
  # Wait for the remote side, at most its run-time cap plus 10 minutes.
  wdl=$(( $(date +%s) + ${maxsec:-172800} + 600 ))
  while kill -0 "$rpid" 2>/dev/null && [ "$(date +%s)" -lt "$wdl" ]; do sleep 5; done
  if kill -0 "$rpid" 2>/dev/null; then kill "$rpid" 2>/dev/null; verdict 3 ERROR "the remote worker did not finish within its cap (${maxsec:-172800} s + 600 s)"; fi
  wait "$rpid"; rrc=$?
  if [ -n "$rname" ]; then  # bring out/ back over the same connection; the EXIT trap removes the rest
    rm -rf "${RB:?}/bundle/out"
    ocap=$(( ${FV_OUT_MAX_BYTES:-17179869184} + 1073741824 ))   # file content cap + 1 GiB of tar headers
    "${SSH[@]}" "tar -cf - -C $(q "$RD/bundle") out" < /dev/null | head -c $((ocap + 1)) > "$RUN/out.tar" \
      || verdict 3 ERROR "could not copy out/ back from worker $rname"
    [ "$(stat -c %s "$RUN/out.tar")" -le "$ocap" ] || verdict 3 ERROR "worker $rname sent back more than $ocap bytes of out/"
    python3 -I "$HERE/worker/unpack_out.py" "$RUN/out.tar" "$RB/bundle" 2> "$RUN/unpack_out.err" \
      || verdict 3 ERROR "worker $rname sent back an out/ the gate refuses: $(head -1 "$RUN/unpack_out.err" | cut -c1-200)"
    rm -f "$RUN/out.tar"
    remote_cleanup; trap kill_local EXIT
    RO="$RB/bundle/out"
  else  # the local workers wrote $RB: their out/ is read only through unpack_out.py, into a fresh directory of the gate
    [ -d "$RB/bundle" ] && [ ! -L "$RB/bundle" ] || verdict 3 ERROR "the local worker's $RB/bundle is no longer a directory"
    LO="$RUN/local-out"; rm -rf -- "${LO:?}" && mkdir -m 700 -- "$LO" || verdict 3 ERROR "cannot create $LO"
    if [ -e "$RB/bundle/out" ] || [ -L "$RB/bundle/out" ]; then
      [ -d "$RB/bundle/out" ] && [ ! -L "$RB/bundle/out" ] || verdict 3 ERROR "the local worker's out/ is not a directory"
      ocap=$(( ${FV_OUT_MAX_BYTES:-17179869184} + 1073741824 ))
      tar -cf - -C "$RB/bundle" out 2> "$RUN/out.tar.err" | head -c $((ocap + 1)) > "$RUN/out.tar" \
        || verdict 3 ERROR "could not read the local worker's out/: $(head -1 "$RUN/out.tar.err" | cut -c1-200)"
      [ "$(stat -c %s "$RUN/out.tar")" -le "$ocap" ] || verdict 3 ERROR "the local worker left more than $ocap bytes of out/"
      python3 -I "$HERE/worker/unpack_out.py" "$RUN/out.tar" "$LO" 2> "$RUN/unpack_out.err" \
        || verdict 3 ERROR "the local worker left an out/ the gate refuses: $(head -1 "$RUN/unpack_out.err" | cut -c1-200)"
      rm -f "$RUN/out.tar" "$RUN/out.tar.err"
    fi
    mkdir -p "$LO/out"; RO="$LO/out"   # no out/ (a worker that stopped early): the checks below say what is missing
  fi
  # Nothing is read from out/ through a link (both transports; unpack_out.py already refuses them).
  { [ -d "$RO" ] && [ ! -L "$RO" ] && [ -z "$(find "$RO" -type l -print -quit 2>/dev/null)" ]; } \
    || verdict 3 ERROR "the worker's out/ is not a directory free of symbolic links"
  REMOTE_JSON=$(jq -c --arg t "$([ -n "$rname" ] && echo "ssh:$rname" || echo local)" --arg b "$given_sha" --arg bb "$built_sha" --argjson k "$rk" \
    --arg rrc "$rrc" --argjson go "${GUARD_OVERRIDES:-[]}" --slurpfile pz <(cat "$RO/pauses.jsonl" 2>/dev/null) '{transport: $t, workers: $k, exit: $rrc, guard_overrides: $go,
    bundle_sha256: $b, built_sha256: $bb, worker_env: ., pauses: $pz,
    requires: {glibc: $ng, glibcxx: $nx}, target: {glibc: $tg, glibcxx: $tx}, build_sysroot_sha256: $sr,
    lease: {restart_unit: $lru}, control_dir: (if $ckd == "" then null else {kind: $ckd, path: $ckp} end)}' --arg lru "${lru:-}" --arg ckd "${ckind:-}" --arg ckp "${ctld:-}" \
    --arg ng "${need_g:-}" --arg nx "${need_x:-}" --arg tg "${!gv:-}" --arg tx "${!xv:-}" --arg sr "$SYSROOT_SHA" "$RO/worker-env.json" 2>/dev/null \
    || jq -nc --arg rrc "$rrc" --arg b "$given_sha" --arg ckd "${ckind:-}" --arg ckp "${ctld:-}" '{exit: $rrc, bundle_sha256: $b,
      worker_env: null, control_dir: (if $ckd == "" then null else {kind: $ckd, path: $ckp} end)}')
  # Test hooks set in the worker's own environment (worker-env.json) are this run's test hooks too: recorded, and CLOSE
  # refuses the record.
  wth=$(jq -c '[(.worker_env.test_hooks // [])[] | select(type == "string") | "worker:" + .]' <<< "$REMOTE_JSON" 2>/dev/null) || wth='["worker:unreadable"]'
  TEST_HOOKS_JSON=$(jq -c --argjson w "${wth:-[]}" '. + $w' <<< "$TEST_HOOKS_JSON")
  if grep -q '^BLOCKED:' "$RUN/remote.log"; then
    verdict 2 BLOCKED "remote worker refused: $(grep -m1 '^BLOCKED:' "$RUN/remote.log" | sed 's/^BLOCKED: //' | cut -c1-200)"
  fi
  [ -f "$RO/post-check" ] || verdict 3 ERROR "the remote worker left no post-check (exit $rrc): $(tail -2 "$RUN/remote.log" | tr '\n' ' ' | cut -c1-200)"
  [ "$rrc" -ne 3 ] || verdict 2 BLOCKED "the bundle changed on the worker while it ran: $(head -2 "$RO/post-check" | tr '\n' ' ')"
  [ "$rrc" -eq 0 ] || verdict 3 ERROR "the remote worker exited $rrc: $(tail -2 "$RUN/remote.log" | tr '\n' ' ' | cut -c1-200)"
  [ -f "$RO/batches.tsv" ] || verdict 3 ERROR "the remote worker recorded no batches"
  # Remote batches: worker numbers jobs..jobs+rk-1, logs named wN.bM.log inside out/ (anything else is refused).
  declare -A seenwb=()
  while IFS=$'\t' read -r w _ b s en ex lg; do
    [[ "$w" =~ ^[0-9]+$ ]] && [[ "$b" =~ ^[0-9]+$ ]] && [ "$w" -ge "$jobs" ] && [ "$w" -lt $((jobs + rk)) ] && [ "$lg" = "w$w.b$b.log" ] \
      || verdict 3 ERROR "malformed remote batch record: worker '$w' batch '$b' log '$lg' (the log must be w<worker>.b<batch>.log)"
    [ -z "${seenwb[$w.$b]:-}" ] || verdict 3 ERROR "remote batch record for worker $w batch $b occurs twice"
    seenwb[$w.$b]=1
    [ -f "$RO/$lg" ] && [ ! -L "$RO/$lg" ] || verdict 3 ERROR "remote batch log $lg is missing or not a regular file"
    cp "$RO/$lg" "$RUN/workers/$lg"
    printf '%s\t1\t%s\t%s\t%s\t%s\t%s\n' "$w" "$b" "$s" "$en" "$ex" "$RUN/workers/$lg" >> "$RUN/batches.tsv"
    { echo "=== remote worker $w batch $b (seed $s, ended $en, exit ${ex:-?})"; cat "$RO/$lg"; } >> "$RUN/campaign.log"
  done < "$RO/batches.tsv"
  find "$RO/new_corpus" -maxdepth 1 -type f -exec cp -t "$RUN/new_corpus/" {} + 2>/dev/null
  find "$RO/artifacts" -maxdepth 1 -type f -exec cp -t "$RUN/artifacts/" {} + 2>/dev/null
  if [ -d "$RO/look-kept" ]; then find "$RO/look-kept" -maxdepth 1 -type f -exec cp -t "$RUN/look-kept/" {} + || look_note "inputs of the remote worker whose two states had other bytes in the search (not all could be copied)"; fi
fi
unset FV_LOOK_KEEP
elapsed=$(echo "$(date +%s.%N) - $t0" | bc)
MERGE=$(python3 -I "$HERE/worker/merge.py" --list "$RUN/batches.tsv" ${runs:+--runs "$runs"}) || verdict 3 ERROR "merge.py failed"
echo "$MERGE" > "$RUN/merge.json"
TOTAL_EXEC=$(jq -r .total_executions <<< "$MERGE")
[ "$single" -eq 1 ] && [ "$topups" -eq 0 ] || WORKERS_JSON=$(jq -c '[.workers[] | {worker, remote, executions, batches: [.batches[] | {batch, seed, ended, exit, executed, inited, post_replay}]}]' <<< "$MERGE")
classify_line_in "$RUN/campaign.log" && verdict 3 ERROR "the campaign ran a classify build, which never compares"
mrc=$(jq -r .rc <<< "$MERGE")
if [ "$mrc" = 1 ]; then
  flog=$(jq -r .fail.log <<< "$MERGE"); fw=$(jq -r .fail.worker <<< "$MERGE"); rc=$(jq -r .fail.exit <<< "$MERGE")
  executor_verdict "$flog" "$rc"
  keep_reproducers
  classify findings
  kind=$(fail_kind "$flog")
  [ "$single" -eq 1 ] || [ -z "$kind" ] || kind="$kind (worker $fw of $((jobs + rk))$([ "$fw" -ge "$jobs" ] && echo ", remote"))"
  if [ -n "$kind" ]; then verdict 1 FAIL "$kind"; else verdict 3 ERROR "fuzzer exited $rc"; fi
elif [ "$mrc" != 0 ]; then
  verdict 3 ERROR "$(jq -r .reason <<< "$MERGE")$([ "$topup_cap" = true ] && echo " (the top-up stopped at its cap of $TOPUP_MAX batches)")$([ "$topup_time" = true ] && echo " (--time $secs s spent before the share was done)")"
fi
# A PASS is cross-checked against what the batches left: a saved failing input (any artifact but a slow
# unit) means a failure that no exit status reported (e.g. a pause signal during its report): FAIL.
art=$(find "$RUN/artifacts" -maxdepth 1 -type f ! -name '*slow-unit-*' -printf '%f\n' | LC_ALL=C sort | head -3 | tr '\n' ' ')
if [ -n "$art" ]; then
  keep_reproducers
  classify findings
  kind=$(fail_kind "$RUN/campaign.log")
  verdict 1 FAIL "${kind:-a failing input was saved} (artifact ${art% }; no batch exit reported it)"
fi
# A PASS needs the TRON-TVM to have run: observed, not assumed. Every driver any verdict-binary process started
# (campaign, retention replay, merge) appends to status.jsonl, so this runs again after each of them.
tron_tvm_observed() {
  [ "$lang" = tron-tvm ] || return 0
  S="$RUN/tron-tvm/status.jsonl"
  nready=$(jq -s '[.[] | select(.event == "ready")] | length' "$S" 2>/dev/null || echo 0)
  ndebug=$(jq -s '[.[] | select(.event == "ready" and (.config | split(" ") | index("debug=true")))] | length' "$S" 2>/dev/null || echo 0)
  ncall=$(jq -s '[.[] | select(.event == "call")] | length' "$S" 2>/dev/null || echo 0)
  nlo=$(jq -s '[.[] | select(.event == "ready" and .net_ifaces == ["lo"])] | length' "$S" 2>/dev/null || echo 0)
  if [ "$nready" -lt 1 ] || [ "$ndebug" -ne "$nready" ] || [ "$ncall" -lt 1 ] || [ ! -s "$RUN/tron-tvm/coverage.pcs" ]; then
    verdict 3 ERROR "the TRON-TVM reference did not demonstrably run: $nready driver start(s), $ndebug with debug=true, $ncall process(es) with a transaction, coverage $( [ -s "$RUN/tron-tvm/coverage.pcs" ] && echo present || echo empty) (does the binding call fv_tron_tvm?)"
  fi
  [ "$nlo" -eq "$nready" ] || verdict 3 ERROR "a fuzz process saw network interfaces other than lo: $(jq -c -s '[.[] | select(.event == "ready") | .net_ifaces] | unique' "$S")"
  nfork=$(jq -s '[.[] | select(.event == "ready" and (.config | split(" ") | index("energy_limit_hard_fork=true")))] | length' "$S" 2>/dev/null || echo 0)
  [ "$nfork" -eq "$nready" ] || verdict 3 ERROR "the energy-limit fork was not active in every driver ($nfork of $nready): not mainnet semantics"
  ncfg=$(jq -s --arg c "node_config_sha256=$FV_TRON_TVM_NODE_CONFIG_SHA256" '[.[] | select(.event == "ready" and (.config | split(" ") | index($c)))] | length' "$S" 2>/dev/null || echo 0)
  [ "$ncfg" -eq "$nready" ] || verdict 3 ERROR "the node config (config-test.conf) differs from the pinned FV_TRON_TVM_NODE_CONFIG_SHA256 in $((nready - ncfg)) driver(s): observed $(jq -r -s '[.[] | select(.event == "ready") | .config | capture("node_config_sha256=(?<h>[^ ]*)").h] | unique | join(",")' "$S" 2>/dev/null)"
  cfg1=$(jq -r -s '[.[] | select(.event == "ready") | .config] | unique | join(" | ")' "$S")
  EVM_JSON=$(jq -c --arg c "$cfg1" --argjson n "$nready" --argjson k "$ncall" \
    '. + {network: "none (observed: only lo in every fuzz process, \($n) of \($n))", driver_config: $c,
          cpu_time_limit: (if ($c | contains("debug=true")) then "disabled (--debug, observed in every driver); OUT_OF_TIME not covered" else "UNKNOWN" end),
          processes: {driver_starts: $n, with_transactions: $k}}' <<< "$EVM_JSON")
}
# A PASS needs the TON-TVM to have run, as for the TRON-TVM: every emulator any verdict-binary process started
# reports to status.jsonl (only lo, the pinned emulator build), so this runs again after each of those processes.
ton_tvm_observed() {
  [ "$lang" = ton-tvm ] || return 0
  S="$RUN/ton-tvm/status.jsonl"
  nready=$(jq -s '[.[] | select(.event == "ready")] | length' "$S" 2>/dev/null || echo 0)
  ncall=$(jq -s '[.[] | select(.event == "call")] | length' "$S" 2>/dev/null || echo 0)
  nlo=$(jq -s '[.[] | select(.event == "ready" and .net_ifaces == ["lo"])] | length' "$S" 2>/dev/null || echo 0)
  nver=$(jq -s --arg c "857b8a57a178e6ae0fe7fa86e7d81c5233de8560" '[.[] | select(.event == "ready" and .emulator.emulatorLibCommitHash == $c)] | length' "$S" 2>/dev/null || echo 0)
  if [ "$nready" -lt 1 ] || [ "$ncall" -lt 1 ]; then
    verdict 3 ERROR "the TON-TVM reference did not demonstrably run: $nready emulator start(s), $ncall process(es) with a transaction (does the binding call fv_ton_tvm?)"
  fi
  [ "$nlo" -eq "$nready" ] || verdict 3 ERROR "a fuzz process saw network interfaces other than lo: $(jq -c -s '[.[] | select(.event == "ready") | .net_ifaces] | unique' "$S")"
  [ "$nver" -eq "$nready" ] || verdict 3 ERROR "an emulator reported another build than ton 857b8a57 ($((nready - nver)) of $nready)"
  EVM_JSON=$(jq -c --argjson n "$nready" --argjson k "$ncall" \
    '. + {network: "none (observed: only lo in every fuzz process, \($n) of \($n))", processes: {emulator_starts: $n, with_transactions: $k}}' <<< "$EVM_JSON")
}
tron_tvm_observed
ton_tvm_observed

# 4b. Class-guided retention. libFuzzer's corpus keeps only inputs that add coverage, so an edge class the
# campaign generated can be missing from it. The classify build (oracle only, never the implementation)
# runs as a fuzzer from the corpus with a FIXED seed and an execution budget ([fuzz] retain_runs, default
# 200000; retain_seed, default 1), with value profiling (it steers toward the equalities the classes
# test), and keeps the first input per class (FV_CLASSIFY_RETAIN). The same seed, budget, binary and corpus need not
# give the same retained set (measured: 22, 23, 25 and 25 inputs in four runs of one binary); fuzz.json records the
# set's hashes. Then the VERDICT binary replays those inputs, under the rules of the
# corpus replay: a finding is FAIL with the reproducer kept, an executor failure is ERROR. Retention only
# adds compared inputs; it never removes one. On the gate only, after the campaign's verdict. A classify
# build without retention support (an older vendored fv_classify.hpp), or a generation that did not
# complete its budget, is recorded and changes nothing (the inputs it kept are still replayed).
retention() {
  rm -rf -- "${RUN:?}/classify/retain-replay-set"   # a reused --out: look_behind would replay an earlier run's
  [ "${FV_NO_CLASSIFY:-0}" = 1 ] && { RETAIN_JSON='{"runs": 0, "skipped": "FV_NO_CLASSIFY=1"}'; return 0; }
  [ -n "$BIN_CLS" ] || { RETAIN_JSON='{"runs": 0, "skipped": "no classify build"}'; return 0; }
  local C="$RUN/classify" K="$RUN/classify/retained" W="$RUN/classify/retain-work" src=("$corpus") rc rr n done_ ok=true
  rm -rf "$K" "$W"   # a reused --out: an earlier run's retained inputs are never labelled as this run's
  [ "$RETAIN_RUNS" -gt 0 ] || { RETAIN_JSON='{"runs": 0, "skipped": "retain_runs = 0"}'; return 0; }
  mkdir -p "$C" "$K" "$W"
  find "$C" -maxdepth 1 -type f -name 'retain-artifact-*' -delete   # a reused --out: only this generation's stops count
  [ -d "$RUN/new_corpus" ] && src+=("$RUN/new_corpus")
  # The first directory receives libFuzzer's own new units (W, discarded); -reload=0: no timed re-reads.
  # The hook: an artifact directory that exists (libFuzzer checks that at start) but cannot be written.
  [ -z "${FV_TEST_HOOK_RETAIN_NO_ARTIFACT:-}" ] || { mkdir -p "$C/ro" && chmod a-w "$C/ro"; }
  # The C++ classify build also writes each input to retain-current before running it (the hook turns that off too).
  rm -f "$C/retain-current"; local cur="$C/retain-current"; [ -z "${FV_TEST_HOOK_RETAIN_NO_ARTIFACT:-}" ] || cur=""
  FV_CLASSIFY=/dev/null FV_CLASSIFY_RETAIN="$K" FV_CLASSIFY_RETAIN_CURRENT="$cur" $CAP_CLS "$BIN_CLS" "${LIMITS[@]}" "${LENS[@]}" -seed="$RETAIN_SEED" \
    -runs="$RETAIN_RUNS" -use_value_profile=1 -reload=0 -max_total_time="${FV_RETAIN_GUARD_S:-3600}" \
    -artifact_prefix="$C/${FV_TEST_HOOK_RETAIN_NO_ARTIFACT:+ro/}retain-artifact-" "$W" "${src[@]}" > "$C/retain.log" 2>&1
  rc=$?
  done_=$(grep -oE '^Done [0-9]+ runs' "$C/retain.log" | tail -1 | grep -oE '[0-9]+')  # libFuzzer, once -runs is reached
  [ -n "$done_" ] || done_=$(grep -oE '^#[0-9]+' "$C/retain.log" | tail -1 | tr -d '#')
  n=$(find "$K" -maxdepth 1 -type f | wc -l)
  local err=null
  if ! grep -q '^diff-oracle: CLASSIFY RETAIN' "$C/retain.log"; then
    err='"this classify build has no retention (an older vendored fv_classify.hpp?)"'; ok=false
  elif [ $rc -ne 0 ]; then
    err=$(jq -Rn --arg t "the generation exited $rc: $(grep -m1 -E 'ERROR|CLASSIFY ERROR|panicked|Uncaught' "$C/retain.log" | cut -c1-160)" '$t'); ok=false
  elif [ "${done_:-0}" -lt "$RETAIN_RUNS" ]; then
    err=$(jq -Rn --arg t "the generation stopped after ${done_:-0} of $RETAIN_RUNS executions (time guard): not reproducible" '$t'); ok=false
  fi
  # An input on which the generation itself stopped (libFuzzer's crash-, timeout-, oom- or leak- artifact) was
  # never compared: the verdict binary replays it with the retained inputs. If the verdict binary fails on it,
  # that is a finding; if not, the stop was the classifier's own (a describe() or predicate that raised).
  local A="$C/retain-replay-set" arts nk na f
  rm -rf "$A"; mkdir -p "$A"
  # Any non-zero exit of the generation is a stop on an input (a signal, libFuzzer's crash / timeout / OOM, an
  # AddressSanitizer / UndefinedBehaviorSanitizer / LeakSanitizer report, "fuzz target exited", an uncaught Python
  # exception, a Rust panic), except the classify build's own refusal (exit 3, "CLASSIFY ERROR": a classes file that
  # does not load, a describe() that sends a transaction), which is a classification error, not an input.
  local stop=0
  [ $rc -ne 0 ] && ! { [ $rc -eq 3 ] && grep -q 'CLASSIFY ERROR' "$C/retain.log"; } && stop=1
  have_art() { [ -n "$(find "$C" -maxdepth 1 -type f -name 'retain-artifact-*' ! -name '*slow-unit-*' -print -quit)" ]; }
  # A stop libFuzzer could not record (its crash handler died first: clang 18's ASan) is recorded from retain-current,
  # the input the classify build was running (an empty input too).
  if [ $stop = 1 ] && [ -f "$C/retain-current" ] && ! have_art; then
    cp -- "$C/retain-current" "$C/retain-artifact-current-$(sha1sum < "$C/retain-current" | cut -c1-40)"
  fi
  # Fail closed: a stop must have left its input behind, or it can never be compared. A stop with nothing captured
  # (libFuzzer killed inside its own handler and no recording, an unwritable artifact path) is ERROR, never a PASS.
  if [ $stop = 1 ] && ! have_art; then
    verdict 3 ERROR "the retention generation stopped on an input that was not captured (exit $rc: $(grep -m1 -E 'ERROR|Uncaught|panicked|fuzz target exited' "$C/retain.log" | cut -c1-120)), so it was never compared"
  fi
  arts=$(find "$C" -maxdepth 1 -type f -name 'retain-artifact-*' ! -name '*slow-unit-*' -printf '%f\n' | LC_ALL=C sort | tr '\n' ' ')
  nk=0; na=0
  while IFS= read -r -d '' f; do cp -- "$f" "$A/"; nk=$((nk + 1)); done < <(find "$K" -maxdepth 1 -type f -print0)
  while IFS= read -r -d '' f; do cp -- "$f" "$A/"; na=$((na + 1)); done \
    < <(find "$C" -maxdepth 1 -type f -name 'retain-artifact-*' ! -name '*slow-unit-*' -print0)
  RETAIN_JSON=$(jq -nc --argjson runs "$RETAIN_RUNS" --argjson seed "$RETAIN_SEED" --argjson done "${done_:-0}" --argjson err "$err" \
    --argjson complete "$ok" --arg hashes "$(find "$K" -maxdepth 1 -type f -printf '%f\n' | LC_ALL=C sort | tr '\n' ' ')" --arg arts "$arts" \
    '{runs: $runs, seed: $seed, executions: $done, complete: $complete, error: $err, value_profile: true,
      retained: ($hashes | split(" ") | map(select(. != ""))), generation_artifacts: ($arts | split(" ") | map(select(. != ""))),
      replayed: null}')
  n=$(find "$A" -maxdepth 1 -type f | wc -l)
  # The set replayed must be exactly the retained inputs and the generation's stops: anything else (a name
  # collision, a copy that failed) would leave an input uncompared.
  [ "$n" -eq $((nk + na)) ] || verdict 3 ERROR "the retention replay set holds $n inputs, not the $nk retained and $na the generation stopped on"
  [ "$n" -gt 0 ] || return 0
  # The verdict binary compares every retained input, and every input the generation stopped on.
  local pre_art; pre_art=$(find "$RUN/artifacts" -maxdepth 1 -type f -printf '%f\n' 2>/dev/null | LC_ALL=C sort)
  $CAP_BIN "$BIN" "${LIMITS[@]}" -runs=0 -artifact_prefix="$RUN/artifacts/retain-" "$A" > "$RUN/retain-replay.log" 2>&1
  rr=$?
  classify_line_in "$RUN/retain-replay.log" && verdict 3 ERROR "the retention replay ran a classify build, which never compares"
  RETAIN_JSON=$(jq -c --argjson n "$n" '.replayed = $n' <<< "$RETAIN_JSON")
  if [ $rr -eq 0 ]; then   # every retained input compared, counted (replay_runs): a process that ended early is ERROR
    local rn; rn=$(replay_runs "$RUN/retain-replay.log")
    [ -n "$rn" ] || verdict 3 ERROR "the retention replay exited 0 before comparing every retained input ($n in the set; no INITED line, or fewer runs): the implementation ended the process (os.Exit or log.Fatal in Go?); see $RUN/retain-replay.log"
    RETAIN_JSON=$(jq -c --argjson r "$rn" '.replay_runs = $r' <<< "$RETAIN_JSON")
  fi
  if [ $rr -ne 0 ]; then
    executor_verdict "$RUN/retain-replay.log" "$rr"
    cat "$RUN/retain-replay.log" >> "$RUN/campaign.log"
    # The verdict binary can die inside libFuzzer's crash handler too (clang 18's ASan) and leave no reproducer: every
    # input this replay ran is then kept as a candidate (the failing one is among them; libFuzzer did not name it).
    # A reproducer is any file this replay added to the artifacts other than a slow unit: libFuzzer's retain-* or the
    # oracle's own mismatch-<hash>.
    local note="" new_art
    new_art=$(comm -13 <(printf '%s\n' "$pre_art") <(find "$RUN/artifacts" -maxdepth 1 -type f -printf '%f\n' | LC_ALL=C sort) \
      | grep -v 'slow-unit-' | grep -v '^$' || true)
    if [ -z "$new_art" ]; then
      while IFS= read -r -d '' f; do cp -- "$f" "$RUN/artifacts/retain-candidate-$(basename "$f")"; done \
        < <(find "$A" -maxdepth 1 -type f -print0)
      note=" (no reproducer written by libFuzzer: the $n inputs this replay ran are kept as retain-candidate-*, the failing one among them)"
    fi
    keep_reproducers
    classify findings
    rkind=$(fail_kind "$RUN/retain-replay.log")
    [ -n "$rkind" ] || verdict 3 ERROR "retention replay exited $rr without a finding (see $RUN/retain-replay.log)"
    verdict 1 FAIL "retention replay (class-guided inputs, seed $RETAIN_SEED, $RETAIN_RUNS executions) failed: $rkind$note"
  fi
}
retention
# The inputs that the search kept: the first 64 by name are replayed, and each whose bytes differ again goes to look-again.
lk=$(find "$RUN/look-kept" -maxdepth 1 -type f ! -name '*.tmp' -printf '%f\n' | LC_ALL=C sort); ln_=$(grep -c . <<< "$lk")
lt_=$(find "$RUN/look-kept" -maxdepth 1 -name '*.tmp' | wc -l)
[ "$lt_" -eq 0 ] || look_note "$lt_ input(s) whose two states had other bytes in the search (not written to the end)"
if [ "$ln_" -gt 64 ]; then look_note "$((ln_ - 64)) of $ln_ inputs whose two states had other bytes in the search (the other 64 were replayed)"; lk=$(head -64 <<< "$lk"); fi
if [ "$ln_" -gt 0 ]; then
  mkdir -- "$RUN/look-first" "$RUN/look-again" || verdict 3 ERROR "cannot create $RUN/look-first"
  while IFS= read -r f; do cp -- "$RUN/look-kept/$f" "$RUN/look-first/$f"; done <<< "$lk"
  FV_LOOK_KEEP="$RUN/look-again" look_behind kept "$RUN/look-first"
  while IFS= read -r f; do [ -e "$RUN/look-again/$f" ] || look_note "the input look-kept/$f, whose two states had other bytes in the search and not in the replay"; done <<< "$lk"
fi
look_behind new "$RUN/new_corpus"
[ ! -d "$RUN/classify/retain-replay-set" ] || look_behind retained "$RUN/classify/retain-replay-set"   # a process of its own: many are copies of new ones
[ "$LOOKED" = "$TO_LOOK" ] || look_note "$((TO_LOOK - LOOKED)) of the $TO_LOOK inputs of the replay (the time for the looks ran out)"
test_hook_replay_status retention
tron_tvm_observed   # the retention replay's drivers too
ton_tvm_observed

# 5. Corpus persistence.
# The merge re-runs every input in a fresh inner process. A failure there is a finding: libFuzzer would
# retry without that input and report success, so the run must not PASS. And with inputs to merge, the
# merge must complete in one attempt, or something went wrong that it did not report.
if [ "$merge" -eq 1 ]; then
  a0=$(find "$RUN/artifacts" -maxdepth 1 -type f ! -name '*slow-unit-*' | wc -l)
  nin=$(find "$corpus" "$RUN/new_corpus" -maxdepth 1 -type f | wc -l)
  $CAP_BIN "$BIN" "${LIMITS[@]}" -artifact_prefix="$RUN/artifacts/merge-" -merge=1 "$corpus" "$RUN/new_corpus" > "$RUN/merge.log" 2>&1
  mrc=$?
  classify_line_in "$RUN/merge.log" && verdict 3 ERROR "the merge ran a classify build"
  a1=$(find "$RUN/artifacts" -maxdepth 1 -type f ! -name '*slow-unit-*' | wc -l)
  executor_verdict "$RUN/merge.log" "$mrc"   # TRON-TVM: the executor's failure is ERROR / BLOCKED, never a finding
  # A finding (mismatch, sanitizer, panic, exception, timeout, OOM, deadly signal) or a new artifact: FAIL,
  # the reproducer joins the corpus. An inner process that died without a finding: ERROR.
  if grep -qE 'diff-oracle: (MISMATCH|DOMAIN)|ERROR: (AddressSanitizer|LeakSanitizer|UndefinedBehaviorSanitizer|libFuzzer)|runtime error:|panicked at|Uncaught Python exception|^== Java Exception: |^==[0-9]+== Uncaught Exception: ' "$RUN/merge.log" \
     || [ "$a1" -gt "$a0" ]; then
    keep_reproducers
    classify findings
    kind=$(fail_kind "$RUN/merge.log")
    verdict 1 FAIL "during the corpus merge: ${kind:-a new artifact in the inner merge process} ($(grep -c '^MERGE-OUTER: attempt' "$RUN/merge.log") attempt(s); the campaign itself passed)"
  fi
  if grep -q 'caused a failure at the previous merge step' "$RUN/merge.log"; then
    verdict 3 ERROR "an inner merge process failed without a finding: $(grep -m1 'caused a failure at the previous merge step' "$RUN/merge.log" | cut -c1-200) ($(grep -c '^MERGE-OUTER: attempt' "$RUN/merge.log") attempts)"
  fi
  [ $mrc -eq 0 ] || verdict 3 ERROR "corpus merge failed (exit $mrc)"
  if [ "$nin" -gt 0 ] && ! { grep -qx 'MERGE-OUTER: successful in 1 attempt(s)' "$RUN/merge.log" && grep -qE '^MERGE-OUTER: [0-9]+ new files' "$RUN/merge.log"; }; then
    verdict 3 ERROR "corpus merge did not complete in one attempt: $(grep -m1 -vE '^(MERGE-OUTER|INFO|WARNING|#)' "$RUN/merge.log" | cut -c1-160) ($(grep -c '^MERGE-OUTER: attempt' "$RUN/merge.log") attempts)"
  fi
fi
[ "$merge" -eq 1 ] && test_hook_replay_status merge
tron_tvm_observed   # and the merge's
ton_tvm_observed
# 6. Edge-case classification (labels only).
classify corpus
if [ -n "${FV_TEST_HOOK_JS_TREE_EDIT:-}" ] && [ -n "$JS_NM" ]; then   # controls only (recorded in test_hooks)
  he="$JS_NM/$FV_TEST_HOOK_JS_TREE_EDIT"
  case "$(realpath -m "$he")/" in "$(realpath "$JS_NM")"/?*) ;; *) verdict 3 ERROR "FV_TEST_HOOK_JS_TREE_EDIT names a path outside the Jazzer.js tree" ;; esac
  [ -f "$he" ] && [ ! -L "$he" ] || verdict 3 ERROR "FV_TEST_HOOK_JS_TREE_EDIT names no regular file in the Jazzer.js tree"
  chmod u+w -- "$he" && printf '\n' >> "$he"
fi
if [ -n "${FV_TEST_HOOK_JS_RUN_EDIT:-}" ] && [ ${#JS_DIG[@]} -gt 0 ]; then   # controls only (recorded in test_hooks)
  for je in "${JS_DIG[@]}"; do
    case "${je%% *}" in napi_bridge|oracle|wrapper_fuzz|wrapper_classify) ;; *) continue ;; esac   # the run's own files only
    he="${je#* }"; chmod u+w -- "$he" && printf '\n' >> "$he" && chmod a-w -- "$he" || verdict 3 ERROR "FV_TEST_HOOK_JS_RUN_EDIT: cannot append to $he"
  done
fi
verdict 0 PASS "no mismatch"
