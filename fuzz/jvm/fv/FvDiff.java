package fv;

import java.io.FileOutputStream;
import java.io.PrintStream;

/**
 * FvDiff — harness-owned differential driver for JVM implementations (Java, Kotlin) under Jazzer
 * (libFuzzer inside the JVM). The JVM counterpart of fuzz/diff_oracle_template.cpp and
 * fuzz/python/fv_diff.py: it loads the Lean oracle through JNI, decodes an admissible initial state, 1..64
 * operations or one operation repeated, and after EVERY step requires the oracle's and the
 * implementation's states to be equal; a difference prints both states, writes the input to
 * $FV_FUZZ_ARTIFACT_DIR/mismatch-&lt;sha1&gt; and halts with status 86 (libFuzzer's exit callback reports it as 77).
 * An exception the implementation throws (implStep) is Jazzer's finding (a crash artifact and a Crash_*.java
 * reproducer): a FAIL. An exception or error anywhere else, in the binding (initialState, makeOp, oracleStep,
 * same, show*) or in loading the binding and the oracle, is the harness's or the binding's: it prints
 * "diff-oracle: ORACLE ERROR" with the whole cause chain, writes the input to binding-error-&lt;sha1&gt; and halts with
 * status 88, which fuzz/run_fuzz.sh reports as ERROR, never as a finding of the implementation. Except an
 * OutOfMemoryError or a StackOverflowError during the steps: that can be the implementation's (a leak, or
 * implementation code the binding reached), so it is rethrown and stays Jazzer's finding, a FAIL.
 * Only implStep should call implementation code; the binding's own code inside implStep counts as the
 * implementation's (a FAIL).
 * Environment: FV_BINDING_CLASS, FV_ORACLE_SO, FV_ORACLE_JNI.
 */
public final class FvDiff {
  static final int MISMATCH_EXIT = 86;
  static final int ERROR_EXIT = 88;
  @SuppressWarnings("rawtypes") private static Binding B;
  private static Oracle LEAN;

  /** The binding and the oracle, loaded once per process (by FvDiff or FvClassify). */
  @SuppressWarnings("rawtypes")
  static final class Loaded {
    final Binding binding; final Oracle oracle;
    Loaded(Binding b, Oracle o) { binding = b; oracle = o; }
  }

  /** The binding named by FV_BINDING_CLASS and the oracle, or an ORACLE ERROR (exit 88). */
  @SuppressWarnings({"rawtypes", "unchecked"})
  static Loaded load() {
    try {
      Binding b = (Binding) Class.forName(System.getenv("FV_BINDING_CLASS")).getDeclaredConstructor().newInstance();
      java.util.Map<String, Integer> f = b.oracleFunctions();
      return new Loaded(b, new Oracle(System.getenv("FV_ORACLE_JNI"), System.getenv("FV_ORACLE_SO"), f));
    } catch (Throwable e) {
      error(null, "loading the binding " + System.getenv("FV_BINDING_CLASS") + " and the oracle", e);
      return null;
    }
  }

  /** A failure of the harness or the binding: ORACLE ERROR, the input kept as binding-error-<sha1>, exit 88. */
  static void error(byte[] data, String phase, Throwable e) {
    PrintStream err = System.err;
    err.println("diff-oracle: ORACLE ERROR: " + phase + " threw " + e);
    int depth = 0;
    for (Throwable c = e; c != null && depth++ < 10; c = c.getCause()) {
      if (c != e) err.println("    caused by " + c);
      for (StackTraceElement t : c.getStackTrace()) { err.println("        at " + t); }
    }
    if (data != null) {
      String dir = System.getenv("FV_FUZZ_ARTIFACT_DIR");
      String path = (dir == null || dir.isEmpty() ? "." : dir) + "/binding-error-" + Input.sha1(data);
      try (FileOutputStream f = new FileOutputStream(path)) { f.write(data); err.println("diff-oracle: input written to " + path); }
      catch (java.io.IOException x) { err.println("diff-oracle: could not write the input to " + path + ": " + x); }
    }
    err.flush();
    Runtime.getRuntime().halt(ERROR_EXIT);
  }

  public static void fuzzerInitialize() {
    Loaded l = load();
    B = l.binding;
    LEAN = l.oracle;
  }

  @SuppressWarnings("unchecked")
  static void fail(byte[] data, int step, Object before, Object op, Object want, Object got) {
    PrintStream e = System.err;
    e.println("diff-oracle: MISMATCH at step " + step);
    try {
      e.println("  before " + B.showState(before));
      e.println("  op     " + B.showOp(op));
      e.println("  oracle " + B.showState(want));
      e.println("  impl   " + B.showState(got));
    } catch (Throwable t) { e.println("  (the binding's showState / showOp threw " + t + ")"); }
    String dir = System.getenv("FV_FUZZ_ARTIFACT_DIR");
    String path = (dir == null || dir.isEmpty() ? "." : dir) + "/mismatch-" + Input.sha1(data);
    try (FileOutputStream f = new FileOutputStream(path)) { f.write(data); e.println("diff-oracle: reproducer written to " + path); }
    catch (java.io.IOException x) { e.println("diff-oracle: could not write reproducer to " + path + ": " + x); }
    e.flush();
    Runtime.getRuntime().halt(MISMATCH_EXIT);
  }

  /** A binding failure during the steps: ERROR, unless memory or stack ran out (rethrown: Jazzer's finding, a FAIL). */
  static void stepError(byte[] data, String phase, Throwable e) {
    if (e instanceof OutOfMemoryError || e instanceof StackOverflowError) throw (VirtualMachineError) e;
    error(data, phase, e);
  }

  @SuppressWarnings("unchecked")
  public static void fuzzerTestOneInput(byte[] data) {
    Input in = new Input(data);
    Input.Prefix p = null;
    String phase = "initialState / makeOp (the input's header)";
    try { p = new Input.Prefix(B, in); } catch (Throwable e) { stepError(data, phase, e); }
    Object s = p.state;
    for (int i = 0; i < p.steps; i++) {
      Object op = null, want = null;
      try {
        phase = "makeOp (step " + i + ")";
        op = p.saturate ? p.repeated : B.makeOp(in, s);
        phase = "oracleStep (step " + i + ")";
        want = B.oracleStep(LEAN, s, op);
      } catch (Throwable e) { stepError(data, phase, e); }
      Object got = B.implStep(s, op);   // the implementation: what it throws is Jazzer's finding (FAIL)
      boolean same = false;
      try { same = B.same(want, got); } catch (Throwable e) { stepError(data, "same (step " + i + ")", e); }
      if (!same) fail(data, i, s, op, want, got);
      s = want;
    }
  }
}
