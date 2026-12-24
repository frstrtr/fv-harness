// fv_oracle_napi.c — the Node-API bridge from the harness's JS drivers (fv_diff.js, fv_classify.js) to the Lean oracle
// (oracle_shared, built from the locked spec): dlopen it, run fv_oracle_init, resolve exported functions by name, call
// them with up to 16 uint64 arguments passed and returned as BigInt (an argument that is not a BigInt in [0, 2^64) is
// refused, never truncated). Harness-owned; fuzz/run_fuzz.sh --lang js builds it with clang against the pinned Node's headers.
#define _GNU_SOURCE
#include "../fv_oracle_own.h"
#include <node_api.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

typedef uint64_t u;
static void* lib;
static char so[4096];

static napi_value fail(napi_env env, const char* m) { napi_throw_error(env, NULL, m); return NULL; }

static napi_value Open(napi_env env, napi_callback_info info) {
  size_t argc = 1; napi_value argv[1]; char p[4096]; size_t n;
  napi_get_cb_info(env, info, &argc, argv, NULL, NULL);
  if (argc < 1 || napi_get_value_string_utf8(env, argv[0], NULL, 0, &n) != napi_ok || n >= sizeof p) return fail(env, "open(path): a string shorter than 4096 bytes");
  if (napi_get_value_string_utf8(env, argv[0], p, sizeof p, &n) != napi_ok) return fail(env, "open(path)");
  lib = dlopen(p, RTLD_NOW | RTLD_LOCAL);
  if (!lib) { fprintf(stderr, "diff-oracle: cannot load the oracle: %s\n", dlerror()); return fail(env, "oracle not loaded"); }
  strcpy(so, p);
  int (*init)(void) = (int (*)(void))dlsym(lib, "fv_oracle_init");
  if (init && fv_not_own(so, "fv_oracle_init", (void*)init)) return fail(env, "fv_oracle_init is not the oracle's own");
  if (!init || init() != 0) { fprintf(stderr, "diff-oracle: Lean oracle initialisation failed\n"); return fail(env, "oracle init"); }
  napi_value r; napi_get_undefined(env, &r); return r;
}

static napi_value Resolve(napi_env env, napi_callback_info info) {
  size_t argc = 1; napi_value argv[1]; char nm[256]; size_t n;
  napi_get_cb_info(env, info, &argc, argv, NULL, NULL);
  // a name that does not fit is refused, never truncated (a truncated name could resolve another symbol)
  if (argc < 1 || napi_get_value_string_utf8(env, argv[0], NULL, 0, &n) != napi_ok || n >= sizeof nm) return fail(env, "resolve(name): a string shorter than 256 bytes");
  if (napi_get_value_string_utf8(env, argv[0], nm, sizeof nm, &n) != napi_ok) return fail(env, "resolve(name)");
  void* f = lib ? dlsym(lib, nm) : NULL;
  if (f && fv_not_own(so, nm, f)) return fail(env, "not the oracle's own function (one function would serve both sides)");
  napi_value r; napi_create_bigint_uint64(env, (uint64_t)(uintptr_t)f, &r); return r;
}

static napi_value Call(napi_env env, napi_callback_info info) {
  size_t argc = 17; napi_value argv[17]; u a[16] = {0}; uint64_t h; bool lossless;
  napi_get_cb_info(env, info, &argc, argv, NULL, NULL);
  if (argc < 1 || argc > 17 || napi_get_value_bigint_uint64(env, argv[0], &h, &lossless) != napi_ok) return fail(env, "call(handle, ...args)");
  for (size_t i = 1; i < argc; i++) {
    if (napi_get_value_bigint_uint64(env, argv[i], &a[i - 1], &lossless) != napi_ok || !lossless)
      return fail(env, "oracle arguments must be BigInt in [0, 2^64)");
  }
  void* f = (void*)(uintptr_t)h; u r = 0;
  switch (argc - 1) {
    case 0: r = ((u (*)(void))f)(); break;
    case 1: r = ((u (*)(u))f)(a[0]); break;
    case 2: r = ((u (*)(u, u))f)(a[0], a[1]); break;
    case 3: r = ((u (*)(u, u, u))f)(a[0], a[1], a[2]); break;
    case 4: r = ((u (*)(u, u, u, u))f)(a[0], a[1], a[2], a[3]); break;
    case 5: r = ((u (*)(u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4]); break;
    case 6: r = ((u (*)(u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5]); break;
    case 7: r = ((u (*)(u, u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6]); break;
    case 8: r = ((u (*)(u, u, u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7]); break;
    case 9: r = ((u (*)(u, u, u, u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8]); break;
    case 10: r = ((u (*)(u, u, u, u, u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9]); break;
    case 11: r = ((u (*)(u, u, u, u, u, u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10]); break;
    case 12: r = ((u (*)(u, u, u, u, u, u, u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11]); break;
    case 13: r = ((u (*)(u, u, u, u, u, u, u, u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11], a[12]); break;
    case 14: r = ((u (*)(u, u, u, u, u, u, u, u, u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11], a[12], a[13]); break;
    case 15: r = ((u (*)(u, u, u, u, u, u, u, u, u, u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11], a[12], a[13], a[14]); break;
    case 16: r = ((u (*)(u, u, u, u, u, u, u, u, u, u, u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11], a[12], a[13], a[14], a[15]); break;
  }
  napi_value v; napi_create_bigint_uint64(env, r, &v); return v;
}

// exit(code): _exit, as Python's os._exit. Inside the fuzz loop, a normal exit runs libFuzzer's atexit hook, which reports
// "fuzz target exited" and replaces the driver's status (86 mismatch, 88 setup / oracle error) with its own.
static napi_value Exit(napi_env env, napi_callback_info info) {
  size_t argc = 1; napi_value argv[1]; int32_t c = 1;
  napi_get_cb_info(env, info, &argc, argv, NULL, NULL);
  if (argc >= 1) napi_get_value_int32(env, argv[0], &c);
  fflush(stdout); fflush(stderr);
  _exit(c & 0xff);
}

NAPI_MODULE_INIT() {
  napi_property_descriptor d[] = {{"exit", NULL, Exit, NULL, NULL, NULL, napi_default, NULL},
                                  {"open", NULL, Open, NULL, NULL, NULL, napi_default, NULL},
                                  {"resolve", NULL, Resolve, NULL, NULL, NULL, napi_default, NULL},
                                  {"call", NULL, Call, NULL, NULL, NULL, napi_default, NULL}};
  napi_define_properties(env, exports, 4, d);
  return exports;
}
