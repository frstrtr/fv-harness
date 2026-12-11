// fv_sink.js — what a JavaScript binding's classes.js declares about one step (labels only).
//
// The JavaScript counterpart of fvfuzz::Sink in fuzz/fv_classify.hpp and of fuzz/python/fv_sink.py: the class
// names are the same strings, so fuzz/classify_report.py treats every language alike. Loaded only by classes.js
// (as require("fv_sink"), which the labels-only replay provides) and by that replay (fuzz/js/fv_classify.js); the
// verdict driver (fv_diff.js) never loads either. Values are BigInt, as everywhere in the JavaScript pack.
//
// classes.js (next to binding.js) may export:
//   describe(k, before, op, after)   k: Sink; before/op: the step's input; after: the ORACLE's state after it
//   CLASSES = [fv_class("name", (before, op, after) => <expression>), ...]   domain classes
//   UNIVERSE = ["outcome: ...", ...]  outcome labels a reviewer should see exercised (else informational)
// Each fv_class must be a literal call with a string name and an arrow function whose body is one expression: the
// replay shows that expression to the reviewer and the report checks it against the file.
"use strict";

class Class {
  constructor(name, pred) { this.name = name; this.pred = pred; }
}

function fv_class(name, pred) {
  if (typeof name !== "string" || typeof pred !== "function") throw new TypeError("fv_class(name, (before, op, after) => ...)");
  return new Class(name, pred);
}

const pow2 = (x) => x > 0n && (x & (x - 1n)) === 0n;
const big = (v) => (typeof v === "bigint" ? v : BigInt(v));

class Sink { // collects the edge classes one step hits, and the classes it could have hit (its universe)
  constructor() { this.hits = []; this.infos = []; this.universe = new Set(); }
  add(c, hit) { this.universe.add(c); if (hit) this.hits.push(c); }

  // --- the C++ Sink's classes, identical names ---
  field(name, v, bits = 64, signed = false) {
    const b = BigInt(bits), mask = (1n << b) - 1n;
    v = BigInt.asUintN(bits, big(v)); // two's complement for negative values, as the C++ Sink sees the bit pattern
    if (signed) {
      const sign = 1n << (b - 1n);
      this.add(`${name} = -1`, v === mask);
      this.add(`${name} = 0`, v === 0n);
      this.add(`${name} = 1`, v === 1n);
      this.add(`${name} = min`, v === sign);
      this.add(`${name} = max`, v === sign - 1n);
      return;
    }
    this.add(`${name} = 0`, v === 0n);
    this.add(`${name} = 1`, v === 1n);
    this.add(`${name} = max`, v === mask);
    this.add(`${name} = max-1`, v === mask - 1n);
    const mid = v >= 3n && v <= mask - 2n;
    this.add(`${name} = 2^k or 2^k±1`, mid && (pow2(v) || pow2(v + 1n) || pow2(v - 1n)));
  }

  size(name, n, hasEqualElements = false) {
    this.add(`${name} empty`, n === 0 || n === 0n);
    this.add(`${name} single element`, n === 1 || n === 1n);
    this.add(`${name} has equal elements`, Boolean(hasEqualElements));
  }

  division(name, num, den) { // unsigned (BigInt division truncates, as C does)
    num = big(num); den = big(den);
    if (den === 0n) { this.add(`${name}: divisor 0`, true); return; }
    const r = num % den;
    this.add(`${name}: exact`, r === 0n);
    this.add(`${name}: remainder = divisor-1`, den > 1n && r === den - 1n);
  }

  outcome(label) { this.infos.push(`outcome: ${label}`); }

  // --- arithmetic boundaries (as the Rust and Python sinks) ---
  arith(name, a, op, b, bits = 64, signed = false) { // the exact result of a op b (op in + - *) against the N-bit range
    a = big(a); b = big(b);
    const r = { "+": a + b, "-": a - b, "*": a * b }[op];
    if (r === undefined) throw new TypeError(`arith: op must be + - or *, got ${op}`);
    const n = BigInt(bits);
    const [lo, hi] = signed ? [-(1n << (n - 1n)), (1n << (n - 1n)) - 1n] : [0n, (1n << n) - 1n];
    const t = `${signed ? "i" : "u"}${bits}`;
    if (signed || op !== "-") {
      this.add(`${name}: overflows ${t}`, r > hi);
      this.add(`${name}: result = max`, r === hi);
    }
    if (signed || op === "-") this.add(`${name}: underflows ${t}`, r < lo);
    this.add(`${name}: result = 0`, r === 0n);
  }

  // --- JavaScript: a Number is a double ---
  float_exact(name, v) { // above 2^53 a value is not exact as a Number: Number(x), Math.*, JSON round there
    v = big(v);
    this.add(`${name} > 2^53 (not exact as float)`, (v < 0n ? -v : v) > (1n << 53n));
  }
}

module.exports = { Class, fv_class, Sink };
