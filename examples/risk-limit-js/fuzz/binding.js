// Binding for fuzz/js/fv_diff.js: risk.step (production JavaScript) vs RiskSpec.Oracle (Lean).
// The decode, the loop and the verdict are the harness's; uint64 values are BigInt end to end.
"use strict";
module.exports = {
  ORACLE_FUNCS: { fv_risk_pos: 5, fv_risk_open: 5, fv_risk_last: 5 },
  IMPL_MODULE: "risk.js",
  // Only admissible states: pos + open <= limit (the statements' hypothesis), last = 0.
  initialState(inp) {
    const limit = inp.pickU64(); const pos = inp.range(0n, limit); const open = inp.range(0n, limit - pos);
    return { limit, pos, open, last: 0n };
  },
  makeOp(inp) { return { op: inp.range(0n, 3n), q: inp.pickU64() }; },
  oracleStep(lean, s, o) {
    const a = [s.limit, s.pos, s.open, o.op, o.q];
    return { limit: s.limit, pos: lean.call("fv_risk_pos", ...a), open: lean.call("fv_risk_open", ...a), last: lean.call("fv_risk_last", ...a) };
  },
  implStep(impl, s, o) { return impl.step(s, o.op, o.q); },
  u64Values(s) { return [["limit", s.limit], ["pos", s.pos], ["open", s.open], ["last", s.last]]; },
  same(a, b) { return a.limit === b.limit && a.pos === b.pos && a.open === b.open && a.last === b.last; },
  showState(s) { return `limit=${s.limit} pos=${s.pos} open=${s.open} last=${s.last}`; },
  showOp(o) { return `${["submit", "cancel", "fill", "reduce"][Number(o.op)]} q=${o.q}`; },
};
