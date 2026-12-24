// fv_oracle_own.h — for the bridges that open the Lean oracle with dlopen (fuzz/js/fv_oracle_napi.c, fuzz/jvm/fv_oracle_jni.c;
// fuzz/python/fv_input.py makes the same two checks): is NAME the oracle's own function? Otherwise one function could serve
// both the oracle's and the implementation's calls, and the campaign would compare it with itself. Harness-owned.
//   1. the address that dlsym gave lies in the oracle's file (dladdr), not in a library that the oracle needs;
//   2. the process has no other definition of NAME in its global scope. The oracle's own calls are bound
//      inside its file when it is linked (LeanOracle.cmake); this is a second line, for one that is not.
// Include after defining _GNU_SOURCE. Returns 0 if so; else prints why, as an ORACLE ERROR, and returns 1.
#include <dlfcn.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int fv_not_own(const char* so, const char* name, void* f) {
  Dl_info i, j; char a[PATH_MAX], b[PATH_MAX]; void* g;
  if (!dladdr(f, &i) || !i.dli_fname || !realpath(i.dli_fname, a) || !realpath(so, b)) {
    fprintf(stderr, "diff-oracle: ORACLE ERROR: cannot tell which file defines %s\n", name); return 1; }
  if (strcmp(a, b)) { fprintf(stderr, "diff-oracle: ORACLE ERROR: %s is not the oracle's own: %s defines it\n", name, a); return 1; }
  g = dlsym(RTLD_DEFAULT, name);
  if (g && g != f) {
    fprintf(stderr, "diff-oracle: ORACLE ERROR: %s has a second definition in this process: %s\n", name, dladdr(g, &j) && j.dli_fname ? j.dli_fname : "?");
    return 1; }
  return 0;
}
