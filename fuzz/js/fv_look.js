// fv_look.js — the harness's own look at two states that the binding's `same` calls equal (fv_diff.js asks for it after every
// step). A file of its own, because Jazzer.js instruments what it loads: with counters and value profiles in this code the
// fuzzer would search here and not in the implementation (control c107), so fuzz/run_fuzz.sh excludes this file, by its full
// path, and nothing else of the project or the harness (control c107b).
// module.exports(B, setupError) -> (step, want, got, values) => undefined; VALUES is u64Values(got), which the step loop has. It does not
// return if the values differ. QUICK is for the controls: it gets the short way for plain states and returns what stands in its place.
"use strict";
const util = require("util");
const fs = require("fs");
module.exports = function (B, setupError, quick) {
// `same` said "equal": are the values? It may call an equality of the implementation that is loose. The values
// themselves are compared, and in a replay of the inputs (FV_LOOK_MARK, set by fuzz/run_fuzz.sh) the two lists of u64Values
// (BigInt) too: the binding is instrumented, and in the search the fuzzer would follow what the look calls in it (control c191). A list of what this walk knows; everything else rests on `same` alone and
// is named. It is an ERROR only where the language's own == on primitive values says "different". No getter and no method of
// the project runs.
const REPLAY = Boolean(process.env.FV_LOOK_MARK);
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
// The common case without the walk: two objects that are nothing but fields, with the same names in the same order, each a data
// field that holds the same primitive value. The walk says nothing about them either (control c189 (c) compares the two).
function plain(a, b) {
  if (primitive(a) || primitive(b) || typeof a === "function" || typeof b === "function" || T.isProxy(a) || T.isProxy(b)) return false;
  const p = Object.getPrototypeOf(a);
  if ((p !== Object.prototype && p !== null) || Object.getPrototypeOf(b) !== p) return false;
  if (T.isMap(a) || T.isSet(a) || T.isTypedArray(a) || T.isDate(a) || Array.isArray(a)) return false;   // one whose prototype was replaced
  if (T.isMap(b) || T.isSet(b) || T.isTypedArray(b) || T.isDate(b) || Array.isArray(b)) return false;
  const x = Object.getOwnPropertyNames(a), y = Object.getOwnPropertyNames(b);
  if (x.length !== y.length || x.length > 64 || Object.getOwnPropertySymbols(a).length || Object.getOwnPropertySymbols(b).length) return false;
  for (let i = 0; i < x.length; i++) {
    if (x[i] !== y[i]) return false;
    const v = desc(a, x[i]), w = desc(b, x[i]);
    if (!("value" in v) || !("value" in w) || !primitive(v.value) || !Object.is(v.value, w.value)) return false;
  }
  left -= x.length + 1;   // as the walk counts
  return true;
}
const short = quick === undefined ? plain : quick(plain);
const SAID = new Set();   // places already named as resting on `same` alone
return (step, want, got, values) => {
  if (step === 0) left = 200000;
  if (left < 0) return;
  let w = null, d = null;
  try {
    if (!REPLAY && left > 64 && short(want, got)) return;   // equal in every field: no list and no walk, and no code of the binding
    d = (w = new Walk()).differ(want, got, "");
    if (d === null && REPLAY) {
      const x = [...B.u64Values(want)], y = values;
      if (x.length !== y.length) d = "the length of u64Values";
      for (let i = 0; d === null && i < x.length; i++) if (x[i][0] !== y[i][0] || x[i][1] !== y[i][1]) d = `u64Values: ${String(x[i][0])}`;
    }
  } catch (e) {
    w = w || new Walk();
    w.note("", want, got, e === ENOUGH ? "more than 200,000 values in one input: the rest is not looked at"
      : `the look at the values ended with ${e instanceof Error ? e.name : "an error"}`);   // the look itself must never make a finding
  }
  if (d !== null) {
    let texts = "";
    try { texts = `; oracle ${B.showState(want)}, impl ${B.showState(got)}`; } catch (e) { /* the reason stands without them */ }
    fs.writeSync(2, "\n");
    setupError(`\`same\` must be bit-exact, and calls two states equal that differ in ${d.slice(0, 60)}. Give the binding a state of plain values: a type has a loose equality, \`same\` leaves a field out, or a field is not in use (step ${step})${texts}`);
  }
  for (const [at, why] of w ? w.unknown : []) {
    const p = at.replace(/\[[^\]]*\]/g, "[]");
    if (SAID.has(p) || SAID.size > 20) continue;
    SAID.add(p);
    fs.writeSync(2, `\ndiff-oracle: NOTE compared by \`same\` alone: ${SAID.size <= 20 ? `${p} (${why.slice(0, 100)})` : "more than these 20 places"}\n`);
  }
};
};
