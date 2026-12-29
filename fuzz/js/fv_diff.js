// fv_diff.js — harness-owned differential driver for JavaScript implementations under Jazzer.js (libFuzzer
// inside Node). The JavaScript counterpart of fuzz/python/fv_diff.py. The project supplies only a binding module
// (fuzz/binding.js); this file owns everything a project must not be able to weaken:
//   - loading the Lean oracle (oracle_shared, built from the locked spec) through the harness's Node-API bridge
//     (fv_oracle_napi.node);
//   - decoding (fv_input.js): an admissible initial state, 1..64 operations or one operation repeated;
//   - the step loop: after EVERY step the oracle's and the implementation's states must be equal;
//   - the integer domain: uint64 values are BigInt end to end, so every value the implementation returns must be a
//     BigInt in [0, 2^64); a Number, or a value outside, FAILs ("DOMAIN") instead of being compared loosely;
//   - the mismatch report: both states printed, the input written to $FV_FUZZ_ARTIFACT_DIR/mismatch-<sha1>, exit 86.
// fuzz/run_fuzz.sh --lang js runs it through Jazzer.js with
//   FV_BINDING     the project's binding.js      FV_IMPL_DIR  the implementation's directory
//   FV_ORACLE_SO   the oracle shared library     FV_ORACLE_NAPI  the bridge
// Before that, run_fuzz.sh refuses a binding or implementation file whose text visibly exports a fuzz target of its own
// (a text check against confusion, not a proof: Jazzer.js only ever calls this file's export).
//
// The binding module exports:
//   ORACLE_FUNCS = { c_name: n_args, ... }      exported oracle functions (uint64 in, uint64 out, as BigInt)
//   IMPL_MODULE  = "file.js"                     CommonJS module in FV_IMPL_DIR (instrumented by Jazzer.js for coverage;
//                                                an ES module is refused: run_fuzz.sh, and the check after the require)
//   initialState(inp) -> state                   an ADMISSIBLE state (the statements' hypotheses)
//   makeOp(inp, state) -> op
//   oracleStep(lean, state, op) -> state         lean.call(name, ...BigInt args) -> BigInt
//   implStep(impl, state, op) -> state           impl = the required implementation module
//   u64Values(state) -> [[name, value], ...]     the values that must be BigInt in [0, 2^64)
//   same(a, b) -> bool;  showState(state) -> str;  showOp(op) -> str
// An exception the implementation throws is a finding: Jazzer.js reports it ("Uncaught Exception") and the run FAILs
// as "js exception: ...". So is one the binding throws while the input runs (initialState, makeOp, oracleStep outside
// lean.call, implStep, u64Values, same, showState, showOp): it is blamed on the implementation, a FAIL, where the JVM
// pack makes the binding's own errors ERROR (docs/LANGUAGES.md). A binding, implementation or oracle that cannot be
// loaded, and an oracle call the bridge refuses (an argument that is not a BigInt in [0, 2^64), from the binding), is
// ERROR ("diff-oracle: SETUP ERROR" / "ORACLE ERROR", exit 88), never a finding; exit 88 keeps no input (no
// reproducer is written for it).
"use strict";
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");
const util = require("util");
const { U64, Input, prefix, setupError, hardExit, loadOracle, loadBinding } = require("./fv_input.js");

const MISMATCH_EXIT = 86;
const B = loadBinding();
const lean = loadOracle(B);
if (typeof B.IMPL_MODULE !== "string" || B.IMPL_MODULE === "" || path.isAbsolute(B.IMPL_MODULE) || B.IMPL_MODULE.split(/[\\/]/).includes("..")) {
  setupError("IMPL_MODULE must name a file inside the implementation directory");
}
let IMPL;
const NO_ESM = "ES modules are not supported by the JS pack in this release; use CommonJS";
try { IMPL = require(path.join(process.env.FV_IMPL_DIR, B.IMPL_MODULE)); } catch (e) {
  // With --no-require-module an ES module reached through require() fails here: by its error code, or as a SyntaxError
  // on its import/export statements.
  if (e && (e.code === "ERR_REQUIRE_ESM" || e.code === "ERR_REQUIRE_ASYNC_MODULE" || (e instanceof SyntaxError && /\b(import|export)\b/.test(e.message)))) {
    setupError(`the implementation ${B.IMPL_MODULE} (or a module it requires): ${NO_ESM} [${String(e.message).split("\n")[0].slice(0, 160)}]`);
  }
  setupError(`the implementation ${B.IMPL_MODULE} does not load: ${e.stack || e}`);
}
// An ES module comes back from require() (Node 24's require(esm)) as its namespace object. The wrappers run Node with
// --no-require-module, so require() of an ES module fails to load; this check stays as a second line (control c107b).
if (Object.prototype.toString.call(IMPL) === "[object Module]") {
  setupError(`the implementation ${B.IMPL_MODULE} loaded as an ES module: ${NO_ESM}`);
}
// An error that says an ES module was reached through require() (--no-require-module): ERR_REQUIRE_ESM, or a
// SyntaxError on its import/export statements.
const isEsmError = (e) => !!e && (e.code === "ERR_REQUIRE_ESM" || e.code === "ERR_REQUIRE_ASYNC_MODULE"
  || (e instanceof SyntaxError && /\b(import|export)\b/.test(String(e.message))));

// Instrumented, positively (control c107b). Every function exported by a module loaded so far from the implementation
// directory (outside vendored node_modules) is located through the inspector: the export itself, the own properties of
// the export and of its prototype chain (a class instance's methods), the prototype methods of an exported class, and,
// for a bound function, its target. Then:
//   - a function defined in the implementation directory must carry Jazzer.js's coverage counter call in its compiled
//     text (Jazzer.js puts one at the top of every function with a block body); an arrow function with an expression
//     body carries none and is exempt;
//   - a function compiled at run time (eval, new Function, the vm module) is refused, and so is a Proxy (export the
//     plain function);
//   - a function defined outside (a vendored package's wrapper, such as a memoizer; a builtin, native or with a node:
//     URL) is not checked; a class is checked through its methods, not its own text.
// At least one exported function of the implementation must have been checked this way.
{
  const MARK = /Fuzzer\.coverageTracker\.incrementCounter|__jazzer_cov/;
  // An arrow function with an expression body: its first "=>" outside any bracket, string or template is followed by
  // something other than "{" (a parameter list may itself hold calls and destructuring, as in (a = f()) => a).
  const exprArrow = (t) => {
    if (/^(async\s+)?function\b|^class\b/.test(t)) return false;
    let depth = 0, q = "";
    for (let i = 0; i < t.length; i++) {
      const c = t[i];
      if (q) { if (c === "\\") i++; else if (c === q) q = ""; continue; }
      if (c === "'" || c === '"' || c === "`") q = c;
      else if ("([{".includes(c)) depth++;
      else if (")]}".includes(c)) depth--;
      else if (depth === 0 && c === "=" && t[i + 1] === ">") return !/^\s*\{/.test(t.slice(i + 2));
    }
    return false;
  };
  const { fileURLToPath } = require("node:url");
  const root = fs.realpathSync(process.env.FV_IMPL_DIR) + path.sep;
  const inImpl = (p) => p.startsWith(root) && !p.slice(root.length).split(path.sep).includes("node_modules");
  let ses;
  try { ses = new (require("node:inspector").Session)(); ses.connect(); } catch (e) { setupError(`cannot check the implementation's instrumentation: ${e.message}`); }
  const scripts = new Map();
  ses.on("Debugger.scriptParsed", (m) => scripts.set(m.params.scriptId, m.params.url));
  ses.post("Debugger.enable");
  const call = (method, params) => { let out = null; ses.post(method, params, (e, r) => { if (!e) out = r; }); return out; };
  const idOf = (fn) => {
    globalThis.__fvCheckFn = fn;
    const r = call("Runtime.evaluate", { expression: "globalThis.__fvCheckFn" });
    delete globalThis.__fvCheckFn;
    return r && r.result ? r.result.objectId : null;
  };
  const verdict = (fn) => {   // -> [kind, detail]: kind ok | exempt | skip | refuse
    let id = idOf(fn);
    for (let i = 0; id && i < 8; i++) {
      const ip = (call("Runtime.getProperties", { objectId: id, ownProperties: true }) || {}).internalProperties || [];
      const tgt = ip.find((p) => p.name === "[[TargetFunction]]");
      if (tgt) { id = tgt.value && tgt.value.objectId; continue; }
      if (ip.some((p) => p.name === "[[Handler]]")) return ["refuse", "a Proxy (export the plain function)"];
      const loc = ip.find((p) => p.name === "[[FunctionLocation]]");
      if (!loc) return ["skip", "native"];
      const url = scripts.get(loc.value.value.scriptId) || "";
      if (url.startsWith("node:")) return ["skip", "a Node.js builtin"];
      const file = url.startsWith("file:") ? fileURLToPath(url) : url;
      if (!path.isAbsolute(file)) return ["refuse", "compiled at run time (eval, new Function or the vm module), outside Jazzer.js's instrumentation"];
      if (!inImpl(file)) return ["skip", "defined outside the implementation directory"];
      const t = (call("Runtime.callFunctionOn", { objectId: id, returnByValue: true,
        functionDeclaration: "function () { return Function.prototype.toString.call(this); }" }) || { result: {} }).result.value || "";
      if (MARK.test(t)) return ["ok", path.relative(root, file)];
      if (exprArrow(t)) return ["exempt", "an arrow function with an expression body"];
      // A class is checked through its methods (walked separately); its own text may hold none (class E extends Error {}).
      if (/^class\b/.test(t)) return ["exempt", "a class (its methods are checked)"];
      return ["refuse", "not instrumented by Jazzer.js (no coverage counter in its compiled text)"];
    }
    return ["skip", "unresolved"];
  };
  const collect = (v) => {   // [name, function] pairs: v itself, own data properties along its prototype chain, a class's prototype methods
    const out = [], seen = new Set();
    const walk = (o, label) => {
      for (; o !== null && (typeof o === "object" || typeof o === "function") && o !== Object.prototype && o !== Function.prototype && !seen.has(o); o = Object.getPrototypeOf(o)) {
        seen.add(o);
        for (const k of Object.getOwnPropertyNames(o)) {
          let d; try { d = Object.getOwnPropertyDescriptor(o, k); } catch (x) { continue; }
          if (d && "value" in d && typeof d.value === "function" && d.value !== v) out.push([`${label}.${k}`, d.value]);
        }
      }
    };
    if (typeof v === "function") out.push(["module.exports", v]);
    walk(v, "module.exports");
    if (typeof v === "function" && v.prototype && typeof v.prototype === "object") walk(v.prototype, "module.exports.prototype");
    return out;
  };
  let checked = 0;
  for (const [f, m] of Object.entries(require.cache)) {
    if (!inImpl(f)) continue;
    for (const [name, fn] of collect(m.exports)) {
      const [kind, detail] = verdict(fn);
      if (kind === "refuse") setupError(`${path.relative(root, f)} in the implementation exports ${name}: ${detail}`);
      if (kind === "ok") checked++;
    }
  }
  try { ses.post("Debugger.disable"); ses.disconnect(); } catch (e) { /* closed already */ }
  if (checked === 0) setupError(`the implementation ${B.IMPL_MODULE} exports no function defined in the implementation directory whose instrumentation could be checked`);
}

function fail(kind, data, step, before, op, want, got, extra) {
  const e = (s) => fs.writeSync(2, s + "\n");
  e(`diff-oracle: ${kind} at step ${step}${extra || ""}`);
  e(`  before ${B.showState(before)}`); e(`  op     ${B.showOp(op)}`);
  e(`  oracle ${B.showState(want)}`); e(`  impl   ${B.showState(got)}`);
  const d = process.env.FV_FUZZ_ARTIFACT_DIR || ".";
  const p = `${d}/mismatch-${crypto.createHash("sha1").update(data).digest("hex")}`;   // prefix + SHA-1, as libFuzzer names its artifacts
  try { fs.writeFileSync(p, data); e(`diff-oracle: reproducer written to ${p}`); } catch (x) { e(`diff-oracle: could not write reproducer to ${p}: ${x}`); }
  hardExit(MISMATCH_EXIT);
}

// `same` said "equal": are the values? It may call an equality of the implementation that is loose. First the two lists of
// u64Values (BigInt), then the values themselves. A list of what this walk knows; everything else rests on `same` alone and
// is named. It is an ERROR only where the language's own == on primitive values says "different". No getter and no method of
// the project runs.
const T = util.types, desc = Object.getOwnPropertyDescriptor;
const typedBytes = desc(Object.getPrototypeOf(Uint8Array.prototype), "byteLength").get, typedAt = desc(Object.getPrototypeOf(Uint8Array.prototype), "byteOffset").get;
const typedBuffer = desc(Object.getPrototypeOf(Uint8Array.prototype), "buffer").get, typedTag = desc(Object.getPrototypeOf(Uint8Array.prototype), Symbol.toStringTag).get, typedValues = Object.getPrototypeOf(Uint8Array.prototype).values;
const mapSize = desc(Map.prototype, "size").get, setSize = desc(Set.prototype, "size").get, typedLength = desc(Object.getPrototypeOf(Uint8Array.prototype), "length").get;
const primitive = (v) => v === null || (typeof v !== "object" && typeof v !== "function");
const nameOf = (v) => primitive(v) ? (v === null ? "null" : typeof v) : typeof v === "function" ? "a function" : T.isProxy(v) ? "a Proxy" : (() => {
  const p = Object.getPrototypeOf(v), c = p && desc(p, "constructor"), n = c && typeof c.value === "function" && desc(c.value, "name");
  return n && typeof n.value === "string" ? n.value : "an object"; })();
// May an object with these prototypes hold what no one outside can read? A class may have private fields (#x), and a class of
// the language itself (Promise, RegExp, ...) has slots of its own.
function hides(v, base) {
  for (let p = Object.getPrototypeOf(v); p !== null && p !== Object.prototype && p !== base; p = Object.getPrototypeOf(p)) {
    const c = desc(p, "constructor");
    if (T.isProxy(p) || !c || typeof c.value !== "function" || T.isProxy(c.value)) return true;
    const t = Function.prototype.toString.call(c.value);
    if (/#|\[native code\]|rivate|\.set\(this\b/.test(t)) return true;   // a compiler may write #x as a WeakMap beside the class
  }
  return false;
}
const ENOUGH = new Error("enough");
let left = 0;   // how many values may still be looked at in this input, so that a large state does not end as a HANG
class Walk {
  constructor() { this.unknown = []; this.seen = new Map(); }
  note(at, a, b, why) { this.unknown.push([at || "(the state)", why || [...new Set([nameOf(a), nameOf(b)])].join(" and ")]); return null; }
  // The first place where a and b hold different values, or null.
  differ(a, b, at) {
    const here = at || "(the state)";
    if (--left < 0) throw ENOUGH;
    if (Object.is(a, b)) return null;
    if (primitive(a) && primitive(b)) {
      if (typeof a === "symbol" || typeof b === "symbol") return this.note(at, a, b);
      if (typeof a === typeof b && a !== b) return here;
      if (a === null || b === null || a === undefined || b === undefined) return a == b ? this.note(at, a, b) : here;
      if (typeof a === "string" || typeof b === "string") return this.note(at, a, b);
      return a == b ? this.note(at, a, b, typeof a === typeof b ? "0 and -0" : "") : here;
    }
    if (primitive(a) || primitive(b)) return this.note(at, a, b);
    if (typeof a === "function" || typeof b === "function" || T.isProxy(a) || T.isProxy(b)) return this.note(at, a, b);
    const known = this.seen.get(a);
    if (known && known.has(b)) return null;   // objects that name each other
    if (known) known.add(b); else this.seen.set(a, new Set([b]));
    let base = null, skip = () => false, d = null;
    const both = (f) => f(a) && f(b);
    if (both(Array.isArray)) {
      base = Array.prototype; skip = (k) => k === "length";
      if (a.length !== b.length) return `${here} (its length)`;
    } else if (both(T.isMap) || both(T.isSet)) {
      if ((left -= Reflect.apply(T.isMap(a) ? mapSize : setSize, a, [])) < 0) throw ENOUGH;
      const P = T.isMap(a) ? Map.prototype : Set.prototype, of = (v) => [...Reflect.apply(P.entries, v, [])];
      base = P;
      const x = of(a), y = new Map(of(b));
      if (x.length !== y.size) return `${here} (its size)`;
      if (![...x.map((e) => e[0]), ...y.keys()].every((k) => primitive(k) && typeof k !== "symbol")) return this.note(at, a, b, "keys that are objects");
      for (const [k, v] of x) {
        if (!y.has(k)) return `${here} (its keys)`;
        if (P === Map.prototype && (d = this.differ(v, y.get(k), `${at}[${String(k).slice(0, 40)}]`)) !== null) return d;
      }
    } else if (both(T.isTypedArray)) {
      const tag = Reflect.apply(typedTag, a, []);
      if (tag !== Reflect.apply(typedTag, b, [])) return this.note(at, a, b);
      base = Object.getPrototypeOf(Uint8Array.prototype); skip = (k) => typeof k === "string" && /^\d+$/.test(k);
      if ((left -= Reflect.apply(typedLength, a, []) >> 2) < 0) throw ENOUGH;   // its indices are listed below
      const bytes = (v) => Buffer.from(Reflect.apply(typedBuffer, v, []), Reflect.apply(typedAt, v, []), Reflect.apply(typedBytes, v, []));
      if (Buffer.compare(bytes(a), bytes(b)) !== 0) {
        if (!tag.startsWith("Float")) return here;
        const x = [...Reflect.apply(typedValues, a, [])], y = [...Reflect.apply(typedValues, b, [])];
        if (x.length !== y.length) return `${here} (its length)`;
        for (let i = 0; i < x.length; i++) if ((d = this.differ(x[i], y[i], `${at}[${i}]`)) !== null) return d;
      }
      if (hides(a, globalThis[tag].prototype)) this.note(at, a, b);
      base = undefined;
    } else if (both(T.isDate)) {
      base = Date.prototype;
      if (!Object.is(Reflect.apply(Date.prototype.getTime, a, []), Reflect.apply(Date.prototype.getTime, b, []))) return here;
    }
    if (Object.getPrototypeOf(a) !== Object.getPrototypeOf(b) || (base !== undefined && hides(a, base))) this.note(at, a, b);
    const x = Reflect.ownKeys(a).filter((k) => !skip(k)), y = new Set(Reflect.ownKeys(b).filter((k) => !skip(k)));
    if (base === null && x.length === 0 && ![null, Object.prototype].includes(Object.getPrototypeOf(a))) this.note(at, a, b, `${nameOf(a)} without a field`);   // its value may lie outside it
    const mine = new Set(x), one = [...x.filter((k) => !y.has(k)), ...[...y].filter((k) => !mine.has(k))];
    if (one.length) this.note(at, a, b, `only one side has ${one.slice(0, 3).map(String).join(", ")}`);
    for (const k of x) {
      if (!y.has(k)) continue;
      const p = desc(a, k), q = desc(b, k), n = Array.isArray(a) && typeof k === "string" && /^\d+$/.test(k) ? `${at}[${k}]` : `${at}${at ? "." : ""}${String(k)}`;
      if (!("value" in p) || !("value" in q)) this.note(n, a, b, "a getter");
      else if ((d = this.differ(p.value, q.value, n)) !== null) return d;
    }
    return null;
  }
}
const SAID = new Set();   // places already named as resting on `same` alone
function checkEqual(step, want, got) {
  if (step === 0) left = 200000;
  if (left < 0) return;
  const w = new Walk();
  let d = null;
  try {
    const x = B.u64Values(want), y = B.u64Values(got);
    if (x.length !== y.length) d = "the length of u64Values";
    for (let i = 0; d === null && i < x.length; i++) if (x[i][0] !== y[i][0] || x[i][1] !== y[i][1]) d = String(x[i][0]);
    if (d === null) d = w.differ(want, got, "");
  } catch (e) {
    w.note("", want, got, e === ENOUGH ? "more than 200,000 values in one input: the rest is not looked at"
      : `the look at the values ended with ${e instanceof Error ? e.name : "an error"}`);   // the look itself must never make a finding
  }
  if (d !== null) {
    let texts = "";
    try { texts = `; oracle ${B.showState(want)}, impl ${B.showState(got)}`; } catch (e) { /* the reason stands without them */ }
    fs.writeSync(2, "\n");
    setupError(`\`same\` must be bit-exact, and calls two states equal that differ in ${d.slice(0, 60)}. Give the binding a state of plain values: a type has a loose equality, \`same\` leaves a field out, or a field is not in use (step ${step})${texts}`);
  }
  for (const [at, why] of w.unknown) {
    const p = at.replace(/\[[^\]]*\]/g, "[]");
    if (SAID.has(p) || SAID.size > 20) continue;
    SAID.add(p);
    fs.writeSync(2, `\ndiff-oracle: NOTE compared by \`same\` alone: ${SAID.size <= 20 ? `${p} (${why.slice(0, 100)})` : "more than these 20 places"}\n`);
  }
}

module.exports.fuzz = function (data) {
  const inp = new Input(data);
  const { s: s0, steps, saturate, repeated } = prefix(B, inp);
  let s = s0;
  for (let i = 0; i < steps; i++) {
    const op = saturate ? repeated : B.makeOp(inp, s);
    const want = B.oracleStep(lean, s, op);
    let got;
    try { got = B.implStep(IMPL, s, op); } catch (e) {
      // An ES module first required while an input runs is the setup's error, not the implementation's finding.
      if (isEsmError(e)) setupError(`a module the implementation required while an input ran: ${NO_ESM} [${String(e.message).split("\n")[0].slice(0, 160)}]`);
      throw e;
    }
    for (const [name, v] of B.u64Values(got)) {
      if (typeof v !== "bigint" || v < 0n || v >= U64) {
        fail("DOMAIN", data, i, s, op, want, got, ` (${name} = ${String(v)} (${typeof v}) is outside [0, 2^64) or not a BigInt)`);
      }
    }
    if (!B.same(want, got)) fail("MISMATCH", data, i, s, op, want, got);
    checkEqual(i, want, got);
    s = want;
  }
};
