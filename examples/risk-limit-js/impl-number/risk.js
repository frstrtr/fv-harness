// NUMBER CONTROL: the same check written with JavaScript Numbers (doubles): exact only below 2^53, so large
// quantities round. The values are converted back to BigInt at the boundary, as careless code would do.
"use strict";
function step(s, op, q) {
  let limit = Number(s.limit), pos = Number(s.pos), open = Number(s.open), last = Number(s.last), n = Number(q);
  switch (Number(op % 4n)) {
    case 0: if (n <= limit - pos - open) { open += n; last = 1; } else { last = 0; } break;
    case 1: open -= Math.min(n, open); last = 0; break;
    case 2: { const f = Math.min(n, open); open -= f; pos += f; last = 0; break; }
    default: pos -= Math.min(n, pos); last = 0;
  }
  const b = (x) => BigInt(Math.max(0, Math.round(x)));
  return { limit: s.limit, pos: b(pos), open: b(open), last: BigInt(last) };
}
module.exports = { step };
