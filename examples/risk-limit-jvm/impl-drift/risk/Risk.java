package risk;

/** DRIFT CONTROL: a reduction removes one unit less. Production pre-trade risk check in Java (the code under differential test). uint64 in long. */
public final class Risk {
  private Risk() {}

  /** op % 4: 0 submit a buy of q, 1 cancel q, 2 fill q, 3 reduce the position by q. Returns {limit, pos, open, last}. */
  public static long[] step(long limit, long pos, long open, long last, long op, long q) {
    switch ((int) Long.remainderUnsigned(op, 4)) {
      case 0:
        // Headroom form: callers keep pos + open <= limit, so the subtraction cannot wrap.
        if (Long.compareUnsigned(q, limit - pos - open) <= 0) { open += q; last = 1; } else { last = 0; }
        break;
      case 1: open -= umin(q, open); last = 0; break;
      case 2: { long f = umin(q, open); open -= f; pos += f; last = 0; break; }
      default: pos -= umin(q, pos) - (umin(q, pos) == 0 ? 0 : 1); last = 0;  // drift: one unit less
    }
    return new long[] {limit, pos, open, last};
  }

  private static long umin(long a, long b) { return Long.compareUnsigned(a, b) <= 0 ? a : b; }
}
