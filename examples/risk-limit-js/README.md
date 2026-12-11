# Example: the pre-trade risk check in JavaScript

The same signed Lean specification as `examples/risk-limit` (`locks/risk-limit.*`), coupled to a **JavaScript**
implementation under Jazzer.js on a pinned Node.js. Every uint64 is a BigInt end to end.

| Path | What |
|---|---|
| `impl/risk.js` | the production check (BigInt, headroom form) |
| `impl-drift/risk.js` | drift control: a reduction removes one unit less than it should |
| `impl-number/risk.js` | the same check with Numbers (doubles): exact only below 2^53, so it FAILs |
| `fuzz/binding.js` | the binding only; the loop is the harness's `fuzz/js/fv_diff.js` |
| `fuzz/classes.js` | edge-case classes (labels only; `fuzz/js/fv_sink.js`) |
| `fuzz/CMakeLists.txt` | builds only the oracle, as a shared library, from the locked spec |

```sh
W=$FV_ROOT/work/rl-js; rm -rf "$W"; cp -r examples/risk-limit/lean "$W"
fuzz/run_fuzz.sh --lang js --lean-project "$W" --lock locks/risk-limit.sha256 \
  --cmake-dir examples/risk-limit-js/fuzz --target diff_risk --runs 200000          # PASS
fuzz/run_fuzz.sh --lang js --lean-project "$W" --lock locks/risk-limit.sha256 \
  --cmake-dir examples/risk-limit-js/fuzz --target diff_risk \
  --impl-dir examples/risk-limit-js/impl-number --runs 200000 --time 600            # FAIL: mismatch
```

The limit check is written in headroom form, `q <= limit - pos - open`: callers keep `pos + open <= limit`, so with
BigInt the difference is exact and never negative. With Numbers (`impl-number`) the same expression rounds once a
quantity passes 2^53, which is exactly what the comparison with the model shows.

Controls c102–c107 and c152: `tests/harness_fv_controls/run_js_controls.sh`. Setup and pins: `docs/LANGUAGES.md`.
