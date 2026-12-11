# Third-party tools and models

The harness **references** these components; it does not vendor or redistribute any of them. The
scripts download or build them at the pinned versions on your hosts, and each keeps its own
licence. Each licence was checked at its source on 2026-11-22 (the TON-TVM components on 2026-11-30): the repository's licence file, or
the model card's licence field and the licence file at the pinned revision.

## Lean toolchain and checkers

| Component | Pinned version | Licence | Source |
|---|---|---|---|
| Lean 4 (compiler, kernel, Lake, `lake comparator`, bundled `leanexport`, bundled con-leche and con-ron binaries) | v4.36.0 release, commit 611c117b | Apache-2.0 | github.com/leanprover/lean4 |
| elan (toolchain manager) | 4.4.0 | Apache-2.0 or MIT | github.com/leanprover/elan |
| con-leche (master build, for `--compare`) | 5ea446d5c79d23ef1f954215d094db2162f1ab6f | Apache-2.0 | github.com/leanprover/con-leche |
| con-ron (bundled with Lean v4.36.0) | cb54c9a4 | Apache-2.0 | github.com/leanprover/con-ron |
| comparator (standalone; archived, superseded by `lake comparator`) | not used | Apache-2.0 | github.com/leanprover/comparator |
| lean4export (standalone; the bundled `leanexport` is used) | not used | Apache-2.0 | github.com/leanprover/lean4export |

## Synthesis-side tools

| Component | Pinned version | Licence | Source |
|---|---|---|---|
| lean-lsp-mcp | 0.33.0 (PyPI; dependency freeze in `config/lean-lsp-mcp.freeze.txt`) | MIT | github.com/oOo0oOo/lean-lsp-mcp |
| uv | 0.13.9 | Apache-2.0 or MIT | github.com/astral-sh/uv |
| llama.cpp (`llama-server`) | b12387 = a956a852c9c8bc1fb07206364838ddef299178c0: source build on the gate host; official `ubuntu-cuda-12.8-x64` release binaries on remote GPU hosts | MIT | github.com/ggml-org/llama.cpp |

## Rust (optional; only for Rust implementations under test)

| Component | Pinned version | Licence | Source |
|---|---|---|---|
| rustup | 1.29.3 (rustup-init sha256 `b1c8cb14e30889e7e2999e6b69e62d9e9b9ffc0f4df8180564d306d9680e6c55`) | Apache-2.0 or MIT | static.rust-lang.org, github.com/rust-lang/rustup |
| Rust toolchain | nightly-2026-11-10 (rustc 1.102.0-nightly ac8310ba6) | Apache-2.0 or MIT | static.rust-lang.org |
| cargo-fuzz | 0.13.2 | Apache-2.0 or MIT | github.com/rust-fuzz/cargo-fuzz |
| libfuzzer-sys | 0.4.13 (crate checksum `a9fd2f41…29d2`, pinned in Cargo.lock) | (MIT OR Apache-2.0) AND NCSA | crates.io/crates/libfuzzer-sys |

## Go (optional; only for Go implementations under test)

| Component | Pinned version | Licence | Source |
|---|---|---|---|
| Go (the archive's LICENSE checked on 2026-12-09) | 1.27.4 (`go1.27.4.linux-amd64.tar.gz` sha256 `7226736c2339719cda28fbf3a54d71aa63bcefe376e98cef00034268dab24840`; unpacked tree digest `889a09a4450d6579a215d323b545d09f31266b88268e20adaf32d0a56163fc82`) | BSD-3-Clause | go.dev, github.com/golang/go |

## Python (optional; only for Python implementations under test)

| Component | Pinned version | Licence | Source |
|---|---|---|---|
| Atheris | 3.1.0 (cp314 manylinux x86_64 wheel sha256 `315a0b5c819852b1ffe1ca72efc389c7724881f2c33e4aacb8c6bcec49bd5011`) | Apache-2.0 | pypi.org/project/atheris, github.com/google/atheris |

## Java and Kotlin (optional; only for JVM implementations under test, `--lang jvm`)

| Component | Pinned version | Licence | Source |
|---|---|---|---|
| Jazzer | v0.30.0 (`jazzer-linux-x86-64.tar.gz` sha256 `6eeaf0026d75599b07527d93b576593ce847cfca8b337a579971a5a9cdf792d0`; tree `FV_JAZZER_TREE_SHA256`); run as a separate program | Apache-2.0 | github.com/CodeIntelligenceTesting/jazzer |
| Eclipse Temurin JDK | 21.0.13.1+2 (`OpenJDK21U-jdk_x64_linux_hotspot_21.0.13.1_2.tar.gz` sha256 `bb8a93f9ae6e7a693b2b721e85dbeff26ae1a77447985a8d7afcdd9c7cf6222e`; tree `FV_JDK21_TREE_SHA256`); its headers build the JNI bridge | GPL-2.0 with Classpath Exception | adoptium.net, github.com/adoptium/temurin21-binaries |
| Kotlin compiler | 2.4.21 (`kotlin-compiler-2.4.21.zip` sha256 `7cc140e76daf416a0424a5557f99afd7ca89ebd463ea1101261e3e01c33e75cd`; tree `FV_KOTLINC_TREE_SHA256`); a compiler, and its `kotlin-stdlib.jar` on a Kotlin implementation's class path | Apache-2.0 | github.com/JetBrains/kotlin |

Both archives bundle third-party components: the Kotlin compiler lists theirs, with each licence, in the archive's
`kotlinc/license/third_party`; `jazzer_standalone.jar` carries no licence files, and its bundled components were not
checked one by one. Nothing from either archive is redistributed here; of their contents only `kotlin-stdlib.jar`
(Apache-2.0) is ever on an implementation's class path.

## EVM (optional; only for contracts under test)

| Component | Pinned version | Licence | Source |
|---|---|---|---|
| solc (static Linux build) | 0.8.39+commit.ce47f2c8 (sha256 `b8b0642d46838575d3177628b685564b52f51f2aee546cb4dce781951d23c666`); a compiler, run as a separate program | GPL-3.0 | github.com/ethereum/solidity |
| revm | 43.0.3 (crate checksum `62b2fbb3bdce72fef4f156e2164bdfde44dc3aeebc5b4f31a413fba0c09c524c`), `default-features = false, features = ["std"]`; 130 packages for linux x86_64, pinned in `examples/risk-limit-evm/fuzz/Cargo.lock`, all MIT, Apache-2.0, BSD-2/3-Clause, CC0-1.0 or Zlib | MIT | github.com/bluealloy/revm |

## TRON virtual machine (TRON-TVM) reference executor (optional; only for TRON-TVM contracts under test)

| Component | Pinned version | Licence | Source |
|---|---|---|---|
| java-tron | GreatVoyage-v4.8.2.4, commit `4e8389f159d0782f1ebcd9dab2fd88388c0e6fe9`, built from source and used unmodified as a separate process; its build dependencies are checksum-verified by its own `gradle/verification-metadata.xml` | LGPL-3.0 | github.com/tronprotocol/java-tron |
| Temurin JDK 8 | 8u514-b01 (tarball sha256 `27eda854481d20806d918b30cdd417c6bed4fd15882e24f3595dc8ae7fb5d095`) | GPL-2.0 with Classpath Exception | adoptium.net |
| Gradle | 7.6.4 distribution (sha256 `bed1da33cca0f557ab13691c77f38bb67388119e4794d113e051039b80af9bb1`), build only | Apache-2.0 | services.gradle.org |
| TRON solc | 0.5.18 (`tv_0.5.18`), binary sha256 `27ebd5dcc78f99e60d138cebcf642dc01dcd3cd7d4c7ce24569bbdd136cdbc27`; a compiler, run as a separate program | GPL-3.0 | github.com/tronprotocol/solidity |
| TRON mainnet chain parameters | `fuzz/tron-tvm/profiles/mainnet-20261122.json`, the public `wallet/getchainparameters` answer of 2026-11-22 | public chain data | api.trongrid.io |

## TON virtual machine (TON-TVM) reference executor (optional; only for TON-TVM contracts under test)

| Component | Pinned version | Licence | Source |
|---|---|---|---|
| ton (libemulator, run in process; fift, func and tolk, run as separate programs; the Fift library and smartcont sources) | release v2026.10, commit 857b8a57; the emulator by its sha256 (`FV_TON_TVM_EMULATOR_SHA256`), the install tree by the sha256 of its file manifest (`FV_TON_TVM_TREE_SHA256`) | LGPL-2.0 (`LICENSE.LGPL`) | github.com/ton-blockchain/ton |
| FunC 0.2.0 (for wallet v4r2's source only) | built offline from ton tag v2022.09, commit ac9fc3a5 (with its crc32c submodule 02e65f4f), binary sha256 `FV_TON_TVM_FUNC_0_2_0_SHA256`; run as a separate program | LGPL-2.0 | github.com/ton-blockchain/ton |
| tycho-vm (the second reading, in controls only) | 0.3.7 (crates.io), in `fuzz/ton-tvm/tycho-driver`, built offline with `--locked`; its dependencies and their licences are listed in the driver's `licences.txt` | MIT or Apache-2.0 | crates.io/crates/tycho-vm |
| pytoniq-core | 0.2.1, installed with `--require-hashes` from the gate host's `requirements.lock` (not shipped; its sha256 is in the signed coupling pins) | MIT | pypi.org/project/pytoniq-core (home page github.com/yungwine/pytoniq) |
| PyNaCl | 1.6.2, the same way | Apache-2.0 | github.com/pyca/pynacl |
| Wallet sources: wallet v4r2, W5 (v5r1), highload wallet v3 | read at a pinned commit from a read-only source cache (`spec/coupling.pins` pins each file read); not redistributed | MIT | github.com/ton-blockchain/wallet-contract, github.com/ton-blockchain/wallet-contract-v5 (a fork of github.com/tonkeeper/w5, the name the W5 example's files use), github.com/ton-blockchain/highload-wallet-contract-v3 |
| TON mainnet config | `fuzz/ton-tvm/profiles/mainnet-key107303851.boc`, the public configuration of masterchain key block 107303851 (fetched 2026-11-24; its metadata in the `.meta.json` beside it) | public chain data | the TON mainnet |

## JavaScript (optional; only for JavaScript implementations under test)

<!-- JavaScript pack (v0.4.2) begins -->
Checked at source on 2026-12-09: each package's `license` field in its installed `package.json` (equal to the one
in `fuzz/js/npm/package-lock.json` for all 105 packages) and Node's own `LICENSE`.

| Component | Pinned version | Licence | Source |
|---|---|---|---|
| Node.js (with its bundled npm 11.19.1, Artistic-2.0) | v24.22.3 LTS, `node-v24.22.3-linux-x64.tar.xz` sha256 `4f2b175a6d53a5c617a80dba2676238a0688cef28c6da4eba35c7d844e66fcfb` (as listed in the release's `SHASUMS256.txt`); tree digest `FV_NODE_TREE_SHA256` | MIT (`LICENSE`; it lists the licences of the components Node bundles) | nodejs.org/dist/v24.22.3 |
| Jazzer.js (`@jazzer.js/core`, `fuzzer`, `instrumentor`, `hooking`, `bug-detectors`) | 4.0.0, by the integrity of each package in `fuzz/js/npm/package-lock.json`; the native addon (libFuzzer inside) ships prebuilt in `@jazzer.js/fuzzer` | Apache-2.0 | npmjs.com/package/@jazzer.js/core, github.com/CodeIntelligenceTesting/jazzer.js |
| Their dependencies (100 packages, installed by `npm ci --offline` from the lock, not shipped) | as in the lock (lockfile v3, sha512 integrity for each) | MIT (69), ISC (16), BlueOak-1.0.0 (6: chownr, graceful-fs, isexe, minipass, tar, yallist 5), BSD-3-Clause (6: istanbul-lib-coverage, -hook, -instrument, -report, istanbul-reports, source-map), Apache-2.0 (1: baseline-browser-mapping), CC-BY-4.0 (1: caniuse-lite, a data package), BSD-2-Clause OR MIT OR Apache-2.0 (1: rc) | registry.npmjs.org |

The counts are over all 105 packages in the lock: the 5 Jazzer.js packages are the 5 Apache-2.0 entries not listed
in the dependencies row. No package has an install script; `npm ci` runs with `--ignore-scripts` in any case.
<!-- JavaScript pack (v0.4.2) ends -->

## Sandbox, compiler and fuzzer (distribution packages)

| Component | Version used | Licence | Source |
|---|---|---|---|
| bubblewrap | 0.11.1 | LGPL (the repository's COPYING is the LGPL 2.1 text) | github.com/containers/bubblewrap |
| clang, libFuzzer, AddressSanitizer, UndefinedBehaviorSanitizer, LeakSanitizer | clang 21.1.8 | Apache-2.0 with LLVM Exceptions | github.com/llvm/llvm-project |
| CUDA toolkit and runtime | 12.4 (gate host, distribution packages); 12.8 cudart bundle of the llama.cpp release (remote hosts) | NVIDIA CUDA Toolkit EULA | developer.nvidia.com/cuda-toolkit |

## Prover models (Tier 2)

| Model | Pinned file and revision | Licence | Source |
|---|---|---|---|
| Goedel-Prover-V2-8B | weights revision dfd02e6271a58375dfbf3ece0175277cf6b6a89a; GGUF quantizations Q6_K and IQ4_XS at revision 43fab68ec71738a75b0a84738e18b222d2d4e249 (sha256 in README) | Apache-2.0 (model card); base model Qwen3-8B, Apache-2.0 | huggingface.co/Goedel-LM/Goedel-Prover-V2-8B; GGUF: huggingface.co/mradermacher/Goedel-Prover-V2-8B-GGUF (community quantization) |
| DeepSeek-Prover-V2-7B | weights revision a8d9e14432b2e8dd9df2a4d4e70f1ba9bc8d9b7b; GGUF Q4_K_M at revision 23686f34b32c167b32dfe84e612c5b15fb5554eb (sha256 in README) | DeepSeek License Agreement v1.0 (23 October 2023), use-based restrictions. See the note below | huggingface.co/deepseek-ai/DeepSeek-Prover-V2-7B; GGUF: huggingface.co/mradermacher/DeepSeek-Prover-V2-7B-GGUF (community quantization) |

**Note on DeepSeek-Prover-V2-7B.** At the pinned revision, the model repository's `LICENSE` file is
the MIT licence, but its model card says use "is subject to the Model License". That model licence
is `LICENSE-MODEL` in github.com/deepseek-ai/DeepSeek-Prover-V2: "DEEPSEEK LICENSE AGREEMENT,
Version 1.0, 23 October 2023". The harness treats the weights as under that agreement. The model is
optional: the cascade runs without its `fast` stage.

The prover models only propose proofs. Every proof they propose is re-checked by the Lean kernel
and by the independent checkers, so no model is part of the trusted base.
