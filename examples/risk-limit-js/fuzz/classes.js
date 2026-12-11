// Edge-case classes of the risk check (labels only; fuzz/js/fv_sink.js). Never part of the verdict: the harness's
// labels-only replay (fuzz/js/fv_classify.js) walks each corpus input through the oracle alone and counts which of
// these each step hits. The report shows each expression as it ran. Values are BigInt.
"use strict";
const { fv_class } = require("fv_sink");

const KIND = ["submit", "cancel", "fill", "reduce"];

function describe(k, before, op, after) {
  k.field("limit", before.limit);
  k.field("q", op.q);
  k.arith("pos+open+q", before.pos + before.open, "+", op.q); // the limit check's sum: past 2^64 a fixed-width implementation wraps
  k.float_exact("q", op.q); // above 2^53 a Number rounds (examples/risk-limit-js/impl-number)
  k.outcome(op.op % 4n === 0n ? `submit -> ${after.last === 1n ? "accepted" : "rejected"}` : KIND[Number(op.op % 4n)]);
}

const CLASSES = [
  fv_class("order exactly fills the limit", (before, op, after) => op.op % 4n === 0n && before.pos + before.open + op.q === before.limit),
  fv_class("q at or above 2^32", (before, op, after) => op.q >= 1n << 32n),
  fv_class("reduce more than the position", (before, op, after) => op.op % 4n === 3n && op.q > before.pos),
];
const UNIVERSE = ["outcome: submit -> accepted", "outcome: submit -> rejected"];

module.exports = { describe, CLASSES, UNIVERSE };
