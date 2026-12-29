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
 * Where the binding's same says "equal", the driver looks itself (checkEqual): same may call an equals of the
 * implementation that is loose. A difference is a SETUP ERROR (status 88).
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
    if (data != null) keepInput(data, err);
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

  /** Whether two values are equal, without any method of the project; null: not a type of the JDK that is known here. */
  static Boolean plainEqual(Object a, Object b) {
    if (a == b) return true;
    if (a == null || b == null || a.getClass() != b.getClass()) return null;
    if (a instanceof long[]) return java.util.Arrays.equals((long[]) a, (long[]) b);
    if (a instanceof int[]) return java.util.Arrays.equals((int[]) a, (int[]) b);
    if (a instanceof byte[]) return java.util.Arrays.equals((byte[]) a, (byte[]) b);
    if (a instanceof boolean[]) return java.util.Arrays.equals((boolean[]) a, (boolean[]) b);
    Class<?> c = a.getClass();
    if (c == java.math.BigDecimal.class) return ((java.math.BigDecimal) a).compareTo((java.math.BigDecimal) b) == 0;   // 1.0 and 1.00 are one number
    if (c == Long.class || c == Integer.class || c == Boolean.class || c == String.class || c == java.math.BigInteger.class) return a.equals(b);
    if (c == Object[].class || c == java.util.ArrayList.class) {
      Object[] x = c == Object[].class ? (Object[]) a : ((java.util.ArrayList<?>) a).toArray(), y = c == Object[].class ? (Object[]) b : ((java.util.ArrayList<?>) b).toArray();
      if (x.length != y.length) return false;
      Boolean r = true;
      for (int i = 0; i < x.length; i++) {
        Boolean e = plainEqual(x[i], y[i]);
        if (Boolean.FALSE.equals(e)) return false;
        if (e == null) r = null;
      }
      return r;
    }
    return null;
  }

  private static final java.util.regex.Pattern IDENTITY = java.util.regex.Pattern.compile("(\\[*[A-Za-z_$][\\w$./-]*;?)@[0-9a-f]{1,8}(?![\\w@])");

  /** t without identity hashes: Name@1b2c3d where Name is a class that can be loaded (or a lambda's); "BUY 5@100" stays. */
  static String withoutIdentity(String t) {
    java.util.regex.Matcher m = IDENTITY.matcher(t);
    StringBuilder r = new StringBuilder();
    while (m.find()) {
      boolean known = m.group(1).contains("$$Lambda");
      if (!known) try { Class.forName(m.group(1), false, B.getClass().getClassLoader()); known = true; } catch (Throwable e) { /* no class */ }
      m.appendReplacement(r, java.util.regex.Matcher.quoteReplacement(known ? m.group(1) + "@" : m.group()));
    }
    return m.appendTail(r).toString();
  }

  /** What a word of a text says, without what does not make a value another one: the sign of a zero, zeros at the end of a decimal fraction. */
  static String wordValue(String w) {
    int at = Math.max(w.lastIndexOf('='), w.lastIndexOf(':')) + 1;
    String name = w.substring(0, at), v = w.substring(at);
    if (v.matches("-?[0-9]+\\.[0-9]+")) v = v.replaceAll("0+$", "").replaceAll("\\.$", "");
    return name + (v.matches("-(0+|0[.]0*E[0-9]+)") ? v.substring(1) : v);
  }

  /** The words of a text: "pos=5", "pos: 5" and "5" are one word each; blanks, commas and brackets part them. */
  static java.util.List<String> words(String t) {
    java.util.List<String> r = new java.util.ArrayList<>();
    for (String w : t.replaceAll("([:=])\\s+", "$1").split("[\\s,;()\\[\\]{}]+")) if (!w.isEmpty()) r.add(w);
    return r;
  }

  /** Do two different texts say different things? {null, what the difference is} if not, else {the first two words that differ}. */
  static String[] sayDifferent(String a, String b) {
    java.util.List<String> x = words(withoutIdentity(a)), y = words(withoutIdentity(b)), u = new java.util.ArrayList<>(), v = new java.util.ArrayList<>();
    for (String w : x) u.add(wordValue(w));
    for (String w : y) v.add(wordValue(w));
    if (u.equals(v)) return new String[] {null, "the two texts differ only in an identity hash, in the sign of a zero, in zeros at a number's end or in blanks"};
    int i = 0;
    while (i < u.size() && i < v.size() && u.get(i).equals(v.get(i))) i++;
    String p = i < x.size() ? x.get(i) : "nothing", q = i < y.size() ? y.get(i) : "nothing";
    java.util.Collections.sort(u);
    java.util.Collections.sort(v);
    if (u.equals(v)) return new String[] {null, "the texts have the same words in another order: an unordered container, or two values exchanged"};
    return new String[] {p.substring(0, Math.min(40, p.length())) + " and " + q.substring(0, Math.min(40, q.length()))};
  }

  private static final java.util.Set<String> SAID = new java.util.HashSet<>();
  private static final long MAX_TEXT = 16L << 20;
  private static long spent = 0;   // characters of text in this input: a large state must not end as a HANG

  /** same said "equal": are the values? Plain values are compared here, others by the text of showState. */
  @SuppressWarnings("unchecked")
  static void checkEqual(byte[] data, int step, Object before, Object op, Object want, Object got) {
    Boolean eq = plainEqual(want, got);
    if (Boolean.TRUE.equals(eq)) return;
    if (step == 0) spent = 0;
    if (spent > MAX_TEXT) return;
    String w = B.showState(want), g = B.showState(got), type = want == null ? "null" : want.getClass().getName();
    PrintStream e = System.err;
    spent += String.valueOf(w).length() + String.valueOf(g).length();
    if (eq == null && spent > MAX_TEXT) {
      if (SAID.add("long")) e.println("\ndiff-oracle: NOTE compared by `same` alone: " + type + " (more than 16 MiB of text in one input: the later steps are not looked at)");
      return;
    }
    if (eq == null && String.valueOf(w).equals(String.valueOf(g))) {
      if (SAID.add("")) e.println("\ndiff-oracle: NOTE compared by `same` and the text of showState: " + type);
      return;
    }
    String[] d = eq == null ? sayDifferent(String.valueOf(w), String.valueOf(g)) : new String[] {"other plain values"};
    if (d[0] == null) {
      if (SAID.add(d[1])) e.println("\ndiff-oracle: NOTE compared by `same` alone: " + type + " (" + d[1] + ")\n  oracle: " + w + "\n  impl:   " + g);
      return;
    }
    e.println("\ndiff-oracle: SETUP ERROR: `same` must be bit-exact, and calls two states equal that have " + d[0]
        + ". Give the binding a state of plain values: a type has a loose equals, `same` leaves a field out, or storage that is not in use is printed (step " + step + ")");
    e.println("  before " + B.showState(before));
    e.println("  op     " + B.showOp(op));
    e.println("  oracle " + w);
    e.println("  impl   " + g);
    keepInput(data, e);
    e.flush();
    Runtime.getRuntime().halt(ERROR_EXIT);
  }

  /** The input of an ERROR, as binding-error-<sha1>. */
  static void keepInput(byte[] data, PrintStream err) {
    String dir = System.getenv("FV_FUZZ_ARTIFACT_DIR");
    String path = (dir == null || dir.isEmpty() ? "." : dir) + "/binding-error-" + Input.sha1(data);
    try (FileOutputStream f = new FileOutputStream(path)) { f.write(data); err.println("diff-oracle: input written to " + path); }
    catch (java.io.IOException x) { err.println("diff-oracle: could not write the input to " + path + ": " + x); }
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
      try { checkEqual(data, i, s, op, want, got); } catch (Throwable e) {   // the driver asked for the text: the binding's fault, unless memory ran out
        String f = "showState, which the driver asks for the text of every state that same calls equal (step " + i + ")";
        if (e instanceof OutOfMemoryError) stepError(data, f, e); else error(data, f, e);
      }
      s = want;
    }
  }
}
