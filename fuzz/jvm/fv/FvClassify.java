package fv;

import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;

/**
 * FvClassify — the labels-only replay for JVM bindings (never compares). The JVM counterpart of the C++
 * &lt;target&gt;_classify build and fuzz/python/fv_classify.py. fuzz/run_fuzz.sh runs it through its own wrapper
 * ($RUN/classify-&lt;target&gt;), never as the verdict driver, with a class path that holds the binding and the
 * harness but NOT the implementation's classes: implStep is never called (a call could not even load them).
 * It prints "diff-oracle: CLASSIFY BUILD"; a verdict log holding that line is ERROR.
 *
 * It walks each input through the ORACLE only, with the verdict driver's decode (Input.Prefix), and asks the
 * binding's describe() which generic classes each step hits. The JVM pack has no domain classes (no classes
 * file, so no class header). Modes (as the C++ template): FV_CLASSIFY=&lt;log&gt; appends one JSON line per
 * input; FV_CLASSIFY_RENDER=1 prints each step with its classes; FV_CLASSIFY_RETAIN=&lt;dir&gt; (the class-guided
 * retention pass, run as a fuzzer with a fixed -seed) writes the first input that hits each class to
 * &lt;dir&gt;/&lt;fnv1a&gt;; FV_CLASSIFY_RETAIN_CURRENT=&lt;file&gt; receives each input before it runs.
 */
public final class FvClassify {
  @SuppressWarnings("rawtypes") private static Binding B;
  private static Oracle LEAN;
  private static String LOG, RETAIN, CURRENT;
  private static boolean RENDER;
  private static final Set<String> RETAINED = new HashSet<>();

  public static void fuzzerInitialize() {
    System.err.println("diff-oracle: CLASSIFY BUILD (labels only, no comparison)");
    LOG = nz(System.getenv("FV_CLASSIFY"));
    RENDER = System.getenv("FV_CLASSIFY_RENDER") != null;
    RETAIN = nz(System.getenv("FV_CLASSIFY_RETAIN"));
    CURRENT = nz(System.getenv("FV_CLASSIFY_RETAIN_CURRENT"));
    if (RETAIN != null) System.err.println("diff-oracle: CLASSIFY RETAIN " + RETAIN);
    FvDiff.Loaded l = FvDiff.load();
    B = l.binding;
    LEAN = l.oracle;
  }

  static String nz(String s) { return s == null || s.isEmpty() ? null : s; }

  static String q(String s) {
    StringBuilder b = new StringBuilder("\"");
    for (char c : s.toCharArray()) {
      if (c == '"' || c == '\\') b.append('\\').append(c);
      else if (c < 0x20) b.append(String.format("\\u%04x", (int) c));
      else b.append(c);
    }
    return b.append('"').toString();
  }

  static void write(String path, byte[] bytes, boolean append) {
    try (FileOutputStream f = new FileOutputStream(path, append)) { f.write(bytes); }
    catch (IOException e) { System.err.println("diff-oracle: CLASSIFY ERROR: cannot write " + path + ": " + e); System.err.flush(); Runtime.getRuntime().halt(3); }
  }

  @SuppressWarnings("unchecked")
  public static void fuzzerTestOneInput(byte[] data) {
    if (CURRENT != null) write(CURRENT, data, false);
    Input in = new Input(data);
    Input.Prefix p = new Input.Prefix(B, in);
    Object s = p.state;
    Map<String, int[]> hits = new LinkedHashMap<>();
    Set<String> universe = new TreeSet<>();
    int regular = 0;
    StringBuilder out = RENDER ? new StringBuilder() : null;
    if (RENDER) out.append("=== input ").append(Input.fnv1a(data)).append(" (").append(data.length).append(" bytes, ").append(p.steps)
        .append(" steps").append(p.saturate ? ", one operation repeated" : "").append(")\n");
    for (int i = 0; i < p.steps; i++) {
      Object op = p.saturate ? p.repeated : B.makeOp(in, s);
      Object want = B.oracleStep(LEAN, s, op);
      Sink k = new Sink();
      B.describe(k, s, op, want);
      for (String c : k.universe) universe.add("generic: " + c);
      List<String> names = new ArrayList<>();
      for (String c : k.hits) names.add("generic: " + c);
      if (names.isEmpty()) regular++;
      List<String> all = new ArrayList<>(names);
      all.addAll(k.infos);
      for (String c : all) {
        int[] v = hits.get(c);
        if (v == null) hits.put(c, new int[] {i, 1}); else v[1]++;
      }
      if (RENDER) {
        out.append("--- step ").append(i).append('\n').append("  before ").append(B.showState(s)).append('\n')
            .append("  op     ").append(B.showOp(op)).append('\n').append("  oracle ").append(B.showState(want)).append('\n')
            .append("  classes:");
        for (String c : all) out.append(" [").append(c).append(']');
        out.append('\n');
      }
      s = want;
    }
    if (RETAIN != null) {
      boolean fresh = false;
      for (String c : hits.keySet()) fresh |= RETAINED.add(c);
      Path path = Path.of(RETAIN, Input.fnv1a(data));
      if (fresh && !Files.exists(path)) write(path.toString(), data, false);
    }
    if (LOG != null) {
      StringBuilder r = new StringBuilder("{\"h\": ").append(q(Input.fnv1a(data))).append(", \"n\": ").append(data.length)
          .append(", \"steps\": ").append(p.steps).append(", \"regular\": ").append(regular).append(", \"impl_ns\": 0, \"hits\": {");
      String sep = "";
      for (String c : new TreeSet<>(hits.keySet())) {
        int[] v = hits.get(c);
        r.append(sep).append(q(c)).append(": [").append(v[0]).append(", ").append(v[1]).append(']');
        sep = ", ";
      }
      r.append("}, \"universe\": [");
      sep = "";
      for (String c : universe) { r.append(sep).append(q(c)); sep = ", "; }
      r.append("]}\n");
      write(LOG, r.toString().getBytes(StandardCharsets.UTF_8), true);
    }
    if (RENDER) { System.out.print(out); System.out.flush(); }
  }
}
