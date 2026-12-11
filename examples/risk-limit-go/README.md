# Example: the pre-trade risk check in Go

The same signed Lean specification as `examples/risk-limit` (`locks/risk-limit.*`), coupled to a **Go**
implementation. The Go code exports `FvRiskStep` through cgo; `fuzz/run_fuzz.sh --lang go` builds it with
the pinned Go toolchain as a libFuzzer-instrumented c-archive and links it into the harness's C++
comparison loop.

| Path | What |
|---|---|
| `impl/risk.go` | the production check (headroom form `q <= limit - pos - open`) |
| `impl-drift/risk.go` | drift control: a reduction removes one unit less than it should |
| `impl-wrap/risk.go` | wrap control: the check adds before comparing (`pos + open + q <= limit`); Go wraps silently |
| `fuzz/CMakeLists.txt` | the oracle from the locked spec, and the diff fuzzer linked with `GO_IMPL_ARCHIVE` |
| `fuzz/binding.hpp` | the binding (C++): the same as `examples/risk-limit`, calling `FvRiskStep` |

```sh
W=$FV_ROOT/work/rl-go; rm -rf "$W"; cp -r examples/risk-limit/lean "$W"
fuzz/run_fuzz.sh --lang go --lean-project "$W" --lock locks/risk-limit.sha256 \
  --cmake-dir examples/risk-limit-go/fuzz --target diff_risk --runs 1000000          # PASS
fuzz/run_fuzz.sh --lang go --lean-project "$W" --lock locks/risk-limit.sha256 \
  --cmake-dir examples/risk-limit-go/fuzz --target diff_risk \
  --impl-dir examples/risk-limit-go/impl-wrap --time 60                             # FAIL: mismatch
```

Go has no overflow checks: the wrap variant accepts an order of 2^64 - 1 units and only the comparison
with the model shows it. The module has no dependencies; a module that has them must vendor them
(`vendor/`), since the build runs offline with an empty module cache of its own. Controls c91–c95 and c150
run all of this (`tests/harness_fv_controls/run_go_controls.sh`; setup in `docs/LANGUAGES.md`).
