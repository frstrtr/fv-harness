package fv;

/**
 * What a project supplies for --lang jvm (a class in its fuzz directory, named by [jvm] binding in fv.toml):
 * everything else, the decode, the loop and the verdict, is the harness's (fv/FvDiff.java). uint64 values
 * travel in Java longs (the same 64 bits); compare them with Long.compareUnsigned, never &lt;.
 */
public interface Binding<S, O> {
  /** The oracle functions the binding calls: name to number of uint64 arguments. */
  java.util.Map<String, Integer> oracleFunctions();
  /** An ADMISSIBLE initial state (the statements' hypotheses). */
  S initialState(Input in);
  O makeOp(Input in, S s);
  S oracleStep(Oracle lean, S s, O op);
  /** The implementation under test: its classes are on the class path, instrumented by Jazzer. */
  S implStep(S s, O op);
  boolean same(S a, S b);
  String showState(S s);
  String showOp(O op);
  /**
   * Edge-case classes of one step (labels only, never the verdict): run by the labels-only replay
   * (fv/FvClassify.java) with the ORACLE's state after the step; the implementation is not called there.
   */
  default void describe(Sink k, S before, O op, S after) {}
}
