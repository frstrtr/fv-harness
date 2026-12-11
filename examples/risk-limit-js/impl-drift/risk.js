// DRIFT CONTROL: a reduction removes one unit less. Production pre-trade risk check in JavaScript (the code under differential test). uint64 values are BigInt.
"use strict";
const min = (a, b) => (a < b ? a : b);

// op % 4: 0 submit a buy of q, 1 cancel q, 2 fill q, 3 reduce the position by q.
function step(s, op, q) {
  let { limit, pos, open, last } = s;
  switch (Number(op % 4n)) {
    case 0:
      // Headroom form: callers keep pos + open <= limit, so the difference is never negative.
      if (q <= limit - pos - open) { open += q; last = 1n; } else { last = 0n; }
      break;
    case 1: open -= min(q, open); last = 0n; break;
    case 2: { const f = min(q, open); open -= f; pos += f; last = 0n; break; }
    default: pos -= min(q, pos) - (min(q, pos) > 0n ? 1n : 0n); last = 0n;  // drift: one unit less
  }
  return { limit, pos, open, last };
}
module.exports = { step };
