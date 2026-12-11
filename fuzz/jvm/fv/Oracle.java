package fv;

/** The Lean oracle (oracle_shared from the locked spec), through fv_oracle_jni.c. Harness-owned. */
public final class Oracle {
  private static native int open(String path);
  private static native long resolve(String name);
  private static native long call(long fn, long[] args);

  private final java.util.Map<String, long[]> fns = new java.util.HashMap<>();  // name -> {handle, arity}

  Oracle(String jni, String so, java.util.Map<String, Integer> functions) {
    System.load(jni);
    if (open(so) != 0) { System.err.flush(); Runtime.getRuntime().halt(88); }
    for (var e : functions.entrySet()) {
      Integer n = e.getValue();
      if (n == null || n < 0 || n > 16) {  // the JNI bridge calls with 0..16 uint64 arguments
        System.err.println("diff-oracle: ORACLE ERROR: " + e.getKey() + " is declared with " + n + " arguments (0 to 16)");
        Runtime.getRuntime().halt(88);
      }
      long h = resolve(e.getKey());
      if (h == 0) {
        System.err.println("diff-oracle: ORACLE ERROR: the oracle exports no " + e.getKey());
        Runtime.getRuntime().halt(88);
      }
      fns.put(e.getKey(), new long[] {h, e.getValue()});
    }
  }

  /** Calls an exported oracle function; arguments and result are uint64 in a Java long. */
  public long call(String name, long... args) {
    long[] f = fns.get(name);
    if (f == null || f[1] != args.length) {
      System.err.println("diff-oracle: ORACLE ERROR: " + name + " is not declared with " + args.length + " arguments");
      Runtime.getRuntime().halt(88);
    }
    return call(f[0], args);
  }
}
