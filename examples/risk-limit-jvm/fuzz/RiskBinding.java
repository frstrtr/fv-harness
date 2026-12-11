// Binding for fuzz/jvm/fv/FvDiff.java: risk.Risk.step (production Java or Kotlin) vs RiskSpec.Oracle (Lean).
// The decode, the loop and the verdict are the harness's; uint64 values travel in Java longs.
import fv.Binding;
import fv.Input;
import fv.Oracle;
import fv.Sink;
import java.util.Map;

public final class RiskBinding implements Binding<long[], long[]> {
  static final String[] KIND = {"submit", "cancel", "fill", "reduce"};

  public Map<String, Integer> oracleFunctions() { return Map.of("fv_risk_pos", 5, "fv_risk_open", 5, "fv_risk_last", 5); }

  // Only admissible states: pos + open <= limit (the statements' hypothesis), last = 0.
  public long[] initialState(Input in) {
    long limit = in.pickU64();
    long pos = in.range(0, limit);
    long open = in.range(0, limit - pos);
    return new long[] {limit, pos, open, 0};
  }

  public long[] makeOp(Input in, long[] s) { return new long[] {in.u8() % 4, in.pickU64()}; }

  public long[] oracleStep(Oracle lean, long[] s, long[] o) {
    return new long[] {s[0], lean.call("fv_risk_pos", s[0], s[1], s[2], o[0], o[1]),
        lean.call("fv_risk_open", s[0], s[1], s[2], o[0], o[1]), lean.call("fv_risk_last", s[0], s[1], s[2], o[0], o[1])};
  }

  public long[] implStep(long[] s, long[] o) { return risk.Risk.step(s[0], s[1], s[2], s[3], o[0], o[1]); }

  public boolean same(long[] a, long[] b) { return java.util.Arrays.equals(a, b); }

  public String showState(long[] s) {
    return "limit=" + Long.toUnsignedString(s[0]) + " pos=" + Long.toUnsignedString(s[1]) + " open=" + Long.toUnsignedString(s[2])
        + " last=" + Long.toUnsignedString(s[3]);
  }

  public String showOp(long[] o) { return KIND[(int) o[0]] + " q=" + Long.toUnsignedString(o[1]); }

  // Edge-case classes (labels only; the harness's fv/FvClassify.java runs this with the oracle's state, never the
  // implementation): the same generic classes as the Python binding's classes.py.
  public void describe(Sink k, long[] before, long[] op, long[] after) {
    k.field("limit", before[0]);
    k.field("q", op[1]);
    k.arith("pos+open+q", before[1] + before[2], '+', op[1]);  // the limit check's sum: past 2^64 a long wraps
    k.outcome(op[0] == 0 ? "submit -> " + (after[3] != 0 ? "accepted" : "rejected") : KIND[(int) op[0]]);
  }
}
