# Example: the pre-trade risk check in Java and Kotlin

The same signed Lean specification as `examples/risk-limit` (`locks/risk-limit.*`), coupled to a JVM
implementation under Jazzer (`--lang jvm`, docs/LANGUAGES.md). One spec; C++, Rust, Python, Java and Kotlin
implementations; one gate.

| Path | What |
|---|---|
| `impl/risk/Risk.java` | the production check in Java (uint64 in `long`, unsigned comparisons) |
| `impl-kotlin/Risk.kt` | the same check in Kotlin (`ULong`) |
| `impl-drift/risk/Risk.java` | drift control: a reduction removes one unit less than it should |
| `impl-wrap/risk/Risk.java` | wrap control: the check adds before comparing, and Java longs wrap silently |
| `fuzz/RiskBinding.java` | the binding (`fv.Binding`) with its edge-case classes (`describe`); the loop is the harness's `fuzz/jvm/fv/FvDiff.java` |
| `fuzz/fv.toml` | `[jvm] binding = "RiskBinding"` |
| `fuzz/CMakeLists.txt` | builds only the oracle, as a shared library, from the locked spec |

```sh
W=$FV_ROOT/work/rl-jvm; rm -rf "$W"; cp -r examples/risk-limit/lean "$W"
fuzz/run_fuzz.sh --lang jvm --lean-project "$W" --lock locks/risk-limit.sha256 \
  --cmake-dir examples/risk-limit-jvm/fuzz --target diff_risk --runs 200000                                   # PASS
fuzz/run_fuzz.sh --lang jvm --lean-project "$W" --lock locks/risk-limit.sha256 \
  --cmake-dir examples/risk-limit-jvm/fuzz --target diff_risk --impl-dir examples/risk-limit-jvm/impl-kotlin --runs 200000   # PASS
fuzz/run_fuzz.sh --lang jvm --lean-project "$W" --lock locks/risk-limit.sha256 \
  --cmake-dir examples/risk-limit-jvm/fuzz --target diff_risk --impl-dir examples/risk-limit-jvm/impl-drift --runs 200000    # FAIL
```

Note that `pos + open + q <= limit`, which `impl-wrap` uses, is correct in Python but wraps in Java and Kotlin, as it
does in C++: each implementation is checked against the same model. Controls c96–c101 and c151:
`tests/harness_fv_controls/run_jvm_controls.sh`.
