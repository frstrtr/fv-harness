// fv_classify.js — the labels-only replay for JavaScript bindings (never compares).
//
// The JavaScript counterpart of fuzz/python/fv_classify.py and the C++ <target>_classify build. fuzz/run_fuzz.sh
// runs it under Jazzer.js through its own wrapper ($RUN/classify-<target>), never as the verdict driver; it prints
// "diff-oracle: CLASSIFY BUILD", and a verdict log holding that line is ERROR.
//
// It walks each input through the ORACLE only, with the verdict driver's decode (fv_input.js): the implementation
// module (IMPL_MODULE) is never required and implStep is never called. The classes come from FV_CLASSES_JS
// (classes.js next to binding.js; fuzz/js/fv_sink.js). classes.js is read once; its sha256 is taken over the bytes
// that are compiled and run, and each fv_class's expression is taken from those same bytes. The first log line of
// every process is a header {"classes_header": {file, file_sha256, classes: [{name, source}]}}; classify_report.py
// re-reads the file and requires the same sha256, names and sources.
//
// Modes (as the C++ template): FV_CLASSIFY=<log> appends one JSON line per input; FV_CLASSIFY_RENDER=1 prints each
// step with its classes; FV_CLASSIFY_RETAIN=<dir> (the class-guided retention pass, run as a fuzzer with a fixed
// -seed) writes the first input that hits each class to <dir>/<fnv1a>.
"use strict";
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");
const Module = require("module");
const { Input, prefix, loadOracle, loadBinding, fnv1a } = require("./fv_input.js");
const sink = require("./fv_sink.js");

process.stderr.write("diff-oracle: CLASSIFY BUILD (labels only, no comparison)\n");
const LOG = process.env.FV_CLASSIFY || null;
const RENDER = process.env.FV_CLASSIFY_RENDER !== undefined;
const RETAIN = process.env.FV_CLASSIFY_RETAIN || null;
const RETAINED = new Set(); // classes that already have an input in RETAIN (this process)
if (RETAIN) process.stderr.write(`diff-oracle: CLASSIFY RETAIN ${RETAIN}\n`);

// fv_class("name", (before, op, after) => expression) -> [[name, expression source]], sorted by name. The same
// reading as classify_report.py's: line comments removed, a double-quoted name, the arrow's parameters dropped.
function classSources(text) {
  const src = text.replace(/\/\/[^\n]*/g, "");
  const out = [];
  let i = 0;
  for (;;) {
    i = src.indexOf("fv_class(", i);
    if (i < 0) break;
    const j = i + "fv_class(".length;
    const m = /^\s*"((?:[^"\\]|\\.)*)"\s*,/.exec(src.slice(j));
    if (!m) { i = j; continue; }
    const name = JSON.parse(`"${m[1]}"`);
    let k = j + m[0].length, depth = 1, e = k;
    while (e < src.length && depth) { depth += src[e] === "(" ? 1 : src[e] === ")" ? -1 : 0; e++; }
    let body = src.slice(k, e - 1);
    const arrow = /^\s*(\([^)]*\)|[A-Za-z_$][\w$]*)\s*=>/.exec(body);
    if (!arrow) throw new Error(`fv_class("${name}", ...) needs an arrow function (before, op, after) => expression`);
    body = body.slice(arrow[0].length);
    out.push([name, body.replace(/\s+/g, " ").trim()]);
    i = e;
  }
  return out.sort((a, b) => (a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : 0));
}

function headerError(msg) {
  if (LOG) fs.appendFileSync(LOG, JSON.stringify({ error: msg }) + "\n");
  process.stderr.write(`diff-oracle: CLASSIFY ERROR: ${msg}\n`);
}

// describe, CLASSES, UNIVERSE from FV_CLASSES_JS, and the header record (hash what is run).
function loadClasses() {
  const file = process.env.FV_CLASSES_JS || "";
  const hdr = { file: file || null, file_sha256: null, classes: [] };
  if (!file || !fs.existsSync(file) || !fs.statSync(file).isFile()) return { describe: null, classes: [], universe: [], hdr };
  const raw = fs.readFileSync(file);
  hdr.file_sha256 = crypto.createHash("sha256").update(raw).digest("hex");
  const text = raw.toString("utf8");
  const srcs = classSources(text);
  const m = new Module(file, null);
  m.filename = file;
  m.paths = []; // relative paths and Node's own modules only: no node_modules search
  const req = m.require.bind(m);
  m.require = (id) => (id === "fv_sink" ? sink : req(id));
  m._compile(text, file);
  const ex = m.exports || {};
  const classes = Array.from(ex.CLASSES || []);
  for (const c of classes) if (!(c instanceof sink.Class)) throw new Error("CLASSES must hold fv_class(...) entries only");
  const ran = classes.map((c) => c.name).sort(), declared = srcs.map(([n]) => n);
  if (JSON.stringify(ran) !== JSON.stringify(declared)) {
    throw new Error(`CLASSES must be literal fv_class("name", (before, op, after) => ...) calls, one per class: names in the file ${JSON.stringify(declared)}, at run time ${JSON.stringify(ran)}`);
  }
  hdr.classes = srcs.map(([name, source]) => ({ name, source }));
  return { describe: typeof ex.describe === "function" ? ex.describe : null, classes, universe: Array.from(ex.UNIVERSE || []), hdr };
}

const B = loadBinding();
const lean = loadOracle(B);
let C;
try { C = loadClasses(); } catch (e) { headerError(`classes.js: ${e.name}: ${e.message}`); process.reallyExit(3); }
if (LOG) fs.appendFileSync(LOG, JSON.stringify({ classes_header: C.hdr }) + "\n");

module.exports.fuzz = function (data) {
  const inp = new Input(data);
  const { s: s0, steps, saturate, repeated } = prefix(B, inp);
  let s = s0, regular = 0;
  const hits = new Map(), universe = new Set(C.universe);
  for (const c of C.classes) universe.add("domain: " + c.name);
  const h = fnv1a(data).toString(16).padStart(16, "0");
  if (RENDER) process.stdout.write(`=== input ${h} (${data.length} bytes, ${steps} steps${saturate ? ", one operation repeated" : ""})\n`);
  for (let i = 0; i < steps; i++) {
    const op = saturate ? repeated : B.makeOp(inp, s);
    const want = B.oracleStep(lean, s, op);
    const k = new sink.Sink();
    if (C.describe) C.describe(k, s, op, want);
    const dom = C.classes.filter((c) => c.pred(s, op, want)).map((c) => c.name);
    for (const c of k.universe) universe.add("generic: " + c);
    const names = k.hits.map((c) => "generic: " + c).concat(dom.map((c) => "domain: " + c));
    if (names.length === 0) regular++;
    for (const c of names.concat(k.infos)) {
      const v = hits.get(c) || [i, 0];
      hits.set(c, [v[0], v[1] + 1]);
    }
    if (RENDER) {
      process.stdout.write(`--- step ${i}\n  before ${B.showState(s)}\n  op     ${B.showOp(op)}\n  oracle ${B.showState(want)}\n`);
      process.stdout.write("  classes:" + names.concat(k.infos).map((c) => ` [${c}]`).join("") + "\n");
    }
    s = want;
  }
  if (RETAIN) {
    const fresh = [...hits.keys()].filter((c) => !RETAINED.has(c));
    if (fresh.length) {
      for (const c of fresh) RETAINED.add(c);
      const p = path.join(RETAIN, h);
      if (!fs.existsSync(p)) fs.writeFileSync(p, data);
    }
  }
  if (LOG) {
    const sorted = [...hits.entries()].sort((a, b) => (a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : 0));
    const rec = { h, n: data.length, steps, regular, impl_ns: 0, hits: Object.fromEntries(sorted), universe: [...universe].sort() };
    fs.appendFileSync(LOG, JSON.stringify(rec) + "\n");
  }
};
