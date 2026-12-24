// fv_oracle_jni.c — the JNI bridge from the harness's JVM driver (fv/FvDiff.java) to the Lean oracle
// (oracle_shared, built from the locked spec): dlopen it, run fv_oracle_init, resolve exported functions
// by name, call them with up to 16 uint64 arguments (Java long, the same 64 bits). Harness-owned.
#define _GNU_SOURCE
#include "../fv_oracle_own.h"
#include <jni.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

typedef uint64_t u;
static void* lib;
static char so[PATH_MAX];

JNIEXPORT jint JNICALL Java_fv_Oracle_open(JNIEnv* env, jclass c, jstring path) {
  (void)c;
  const char* p = (*env)->GetStringUTFChars(env, path, 0);
  if (!p) { fprintf(stderr, "diff-oracle: ORACLE ERROR: out of memory reading the oracle path\n"); return 3; }
  if (strlen(p) >= sizeof so) { fprintf(stderr, "diff-oracle: ORACLE ERROR: the oracle's path is too long\n"); return 3; }
  strcpy(so, p);
  lib = dlopen(p, RTLD_NOW | RTLD_LOCAL);
  (*env)->ReleaseStringUTFChars(env, path, p);
  if (!lib) { fprintf(stderr, "diff-oracle: ORACLE ERROR: cannot load the oracle: %s\n", dlerror()); return 1; }
  int (*init)(void) = (int (*)(void))dlsym(lib, "fv_oracle_init");
  if (init && fv_not_own(so, "fv_oracle_init", (void*)init)) return 4;
  if (!init || init() != 0) { fprintf(stderr, "diff-oracle: ORACLE ERROR: Lean oracle initialisation failed\n"); return 2; }
  return 0;
}

JNIEXPORT jlong JNICALL Java_fv_Oracle_resolve(JNIEnv* env, jclass c, jstring name) {
  (void)c;
  const char* n = (*env)->GetStringUTFChars(env, name, 0);
  if (!n) return 0;  /* out of memory: reported by the caller as an unresolved name (ORACLE ERROR) */
  void* f = lib ? dlsym(lib, n) : NULL;
  if (f && fv_not_own(so, n, f)) { fflush(stderr); _exit(88); }  /* as Oracle.java ends an ORACLE ERROR */
  (*env)->ReleaseStringUTFChars(env, name, n);
  return (jlong)(intptr_t)f;
}

JNIEXPORT jlong JNICALL Java_fv_Oracle_call(JNIEnv* env, jclass c, jlong fn, jlongArray args) {
  (void)c;
  jsize n = (*env)->GetArrayLength(env, args);
  u a[16] = {0};
  if (n > 16) { fprintf(stderr, "diff-oracle: ORACLE ERROR: more than 16 arguments\n"); abort(); }
  (*env)->GetLongArrayRegion(env, args, 0, n, (jlong*)a);
  void* f = (void*)(intptr_t)fn;
  switch (n) {
    case 0: return (jlong)((u (*)(void))f)();
    case 1: return (jlong)((u (*)(u))f)(a[0]);
    case 2: return (jlong)((u (*)(u, u))f)(a[0], a[1]);
    case 3: return (jlong)((u (*)(u, u, u))f)(a[0], a[1], a[2]);
    case 4: return (jlong)((u (*)(u, u, u, u))f)(a[0], a[1], a[2], a[3]);
    case 5: return (jlong)((u (*)(u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4]);
    case 6: return (jlong)((u (*)(u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5]);
    case 7: return (jlong)((u (*)(u, u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6]);
    case 8: return (jlong)((u (*)(u, u, u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7]);
    case 9: return (jlong)((u (*)(u, u, u, u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8]);
    case 10: return (jlong)((u (*)(u, u, u, u, u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9]);
    case 11: return (jlong)((u (*)(u, u, u, u, u, u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10]);
    case 12: return (jlong)((u (*)(u, u, u, u, u, u, u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11]);
    case 13: return (jlong)((u (*)(u, u, u, u, u, u, u, u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11], a[12]);
    case 14: return (jlong)((u (*)(u, u, u, u, u, u, u, u, u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11], a[12], a[13]);
    case 15: return (jlong)((u (*)(u, u, u, u, u, u, u, u, u, u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11], a[12], a[13], a[14]);
    case 16: return (jlong)((u (*)(u, u, u, u, u, u, u, u, u, u, u, u, u, u, u, u))f)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11], a[12], a[13], a[14], a[15]);
  }
  return 0;
}
