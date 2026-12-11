// fv_esm_guard.js — harness-owned preload (node --require) for every --lang js fuzz and classify process: the JS pack
// supports CommonJS implementations only. With module.registerHooks it refuses, as a SETUP ERROR (exit 88):
//   - a dynamic import() from anywhere but the run's Jazzer.js tree (FV_JS_TREE), at the call itself (the resolve hook
//     runs synchronously inside import());
//   - any URL that is not a file: or node: URL (a data: URL, for example);
//   - any module whose format is an ES module (or WebAssembly) outside the run's Jazzer.js tree, when it loads.
// require() of an ES module is already off (--no-require-module); this closes import(). Jazzer.js's own ES modules
// and its import() of the harness's driver come from its tree and stay allowed.
"use strict";
const fs = require("fs");
const { registerHooks } = require("node:module");
const { pathToFileURL } = require("node:url");

const NO_ESM = "ES modules are not supported by the JS pack in this release; use CommonJS";
let tree = "";
try { tree = pathToFileURL(fs.realpathSync(process.env.FV_JS_TREE || "")).href + "/"; } catch (e) { tree = ""; }
const inTree = (u) => tree !== "" && typeof u === "string" && u.startsWith(tree);
// A URL as short as it can be read: relative to the implementation directory when it lies there (the verdict detail
// keeps 200 characters).
let impl = "";
try { impl = pathToFileURL(fs.realpathSync(process.env.FV_IMPL_DIR || "")).href + "/"; } catch (e) { impl = ""; }
const short = (u) => {
  const s = String(u || "?");
  if (impl !== "" && s.startsWith(impl)) return s.slice(impl.length);
  if (s.startsWith("file:")) return `${s.slice(s.lastIndexOf("/") + 1)} (outside the implementation directory)`;
  return s.slice(0, 80);
};

function refuse(what) {
  fs.writeSync(2, `diff-oracle: SETUP ERROR: ${NO_ESM}: ${what}\n`);
  try { require(process.env.FV_ORACLE_NAPI).exit(88); } catch (e) { /* the bridge did not load */ }
  process.reallyExit(88);
}

registerHooks({
  resolve(specifier, context, nextResolve) {
    const r = nextResolve(specifier, context);
    const url = String(r.url);
    if (url.startsWith("node:")) return r;
    if ((context.conditions || []).includes("import") && !inTree(context.parentURL)) {
      refuse(`a dynamic import() of ${short(url)} from ${short(context.parentURL)}`);
    }
    if (!url.startsWith("file:")) refuse(`a module from ${short(url)}`);
    return r;
  },
  load(url, context, nextLoad) {
    const r = nextLoad(url, context);
    if (["module", "module-typescript", "wasm"].includes(r.format) && !inTree(url)) refuse(`the ${r.format} ${short(url)}`);
    return r;
  },
});
