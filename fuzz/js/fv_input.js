// fv_input.js — the decode and the oracle loading shared by fuzz/js/fv_diff.js (the verdict driver) and
// fuzz/js/fv_classify.js (the labels-only replay). The JavaScript counterpart of fuzz/python/fv_input.py.
//
// Both drivers must walk an input through the same sequence of states and operations, so the decoding lives
// here once: the fuzzer's bytes, an admissible initial state, 1..64 operations or one operation repeated.
// uint64 values are BigInt throughout. Nothing in this file compares or classifies.
"use strict";
const path = require("path");

const U64 = 1n << 64n;
const EDGES = [0n, 1n, 2n, 3n, 9999n, 10000n, 10001n, 0xffn, 0x100n, 0xffffn, 0x10000n, 0xffffffffn, 0x100000000n,
  0x7fffffffffffffffn, 0x8000000000000000n, 0xfffffffffffffffen, 0xffffffffffffffffn];

class Input { // the fuzzer's bytes, front to back; past the end every read is 0
  constructor(d) { this.d = d; this.i = 0; }
  byte() { const b = this.i < this.d.length ? this.d[this.i] : 0; this.i++; return b; }
  bool() { return (this.byte() & 1) === 1; }
  rawU64() { let v = 0n; for (let k = 0n; k < 8n; k++) v |= BigInt(this.byte()) << (8n * k); return v; }
  range(lo, hi) { // a value in [lo, hi] (lo <= hi)
    const r = this.rawU64(), span = hi - lo;
    return span === U64 - 1n ? r : lo + r % (span + 1n);
  }
  pickU64() { // favours boundaries: an edge value, a neighbour of one (wrapping), a small value, any value
    const k = this.byte() % 4;
    if (k === 0) return EDGES[this.byte() % EDGES.length];
    if (k === 1) { const e = EDGES[this.byte() % EDGES.length]; return (((e + BigInt(this.byte() % 7) - 3n) % U64) + U64) % U64; }
    if (k === 2) return this.range(0n, 1n << 20n);
    return this.rawU64();
  }
}

// The input's header: initial state, number of steps, one operation repeated?, that operation.
function prefix(B, inp) {
  const s = B.initialState(inp);
  const steps = 1 + inp.byte() % 64;
  const saturate = inp.bool();
  const repeated = B.makeOp(inp, s);
  return { s, steps, saturate, repeated };
}

// The driver's own exit statuses (86 mismatch, 88 setup / oracle error) by _exit through the bridge once it is loaded:
// a normal exit inside the fuzz loop would become libFuzzer's "fuzz target exited" with its own status.
let NAPI = null;
function hardExit(code) { if (NAPI) NAPI.exit(code); process.reallyExit(code); }

// A failure of the setup (binding, implementation or oracle cannot be loaded): never a finding, the run is ERROR.
function setupError(msg) {
  process.stderr.write(`diff-oracle: SETUP ERROR: ${msg}\n`);
  hardExit(88);
}

// The Lean oracle through the harness's Node-API bridge (FV_ORACLE_NAPI), typed from the binding's ORACLE_FUNCS.
function loadOracle(B) {
  let napi;
  try { napi = require(process.env.FV_ORACLE_NAPI); } catch (e) { setupError(`the Node-API bridge does not load: ${e.message}`); }
  NAPI = napi;
  try { napi.open(process.env.FV_ORACLE_SO); } catch (e) { setupError(`the oracle does not load: ${e.message}`); }
  const handles = {};
  if (!B.ORACLE_FUNCS || typeof B.ORACLE_FUNCS !== "object") setupError("the binding exports no ORACLE_FUNCS");
  for (const [name, n] of Object.entries(B.ORACLE_FUNCS)) {
    let h;
    try { h = napi.resolve(name); } catch (e) { process.stderr.write(`diff-oracle: ORACLE ERROR: ${String(name).slice(0, 80)}: ${e.message}\n`); hardExit(88); }
    if (h === 0n) { process.stderr.write(`diff-oracle: ORACLE ERROR: the oracle exports no ${name}\n`); hardExit(88); }
    if (!Number.isInteger(n) || n < 0 || n > 16) { process.stderr.write(`diff-oracle: ORACLE ERROR: ${name} is declared with ${n} arguments (0..16)\n`); hardExit(88); }
    handles[name] = [h, n];
  }
  return {
    call(name, ...args) {
      const f = handles[name];
      if (!f || f[1] !== args.length) {
        process.stderr.write(`diff-oracle: ORACLE ERROR: ${name} is not declared in ORACLE_FUNCS with ${args.length} arguments\n`);
        hardExit(88);
      }
      // The bridge refuses an argument that is not a BigInt in [0, 2^64): the binding's error, never the implementation's
      // finding, so ERROR (exit 88) rather than an exception Jazzer.js would report as one.
      try { return napi.call(f[0], ...args); } catch (e) {
        process.stderr.write(`diff-oracle: ORACLE ERROR: ${name}(${args.map((a) => `${String(a)} (${typeof a})`).join(", ").slice(0, 200)}): ${e.message}\n`);
        hardExit(88);
      }
    },
  };
}

// The project's binding (FV_BINDING), by absolute path.
function loadBinding() {
  try { return require(path.resolve(process.env.FV_BINDING)); } catch (e) { setupError(`the binding ${process.env.FV_BINDING} does not load: ${e.stack || e}`); }
}

function fnv1a(d) { let h = 0xcbf29ce484222325n; for (const b of d) { h ^= BigInt(b); h = (h * 0x100000001b3n) % U64; } return h; }

module.exports = { U64, EDGES, Input, prefix, setupError, hardExit, loadOracle, loadBinding, fnv1a };
