package fv;

/**
 * The fuzzer's bytes, read front to back; past the end every read is 0 (as fuzz/python/fv_input.py), and the
 * input's header (initial state, number of steps, one operation repeated?) that the verdict loop
 * (FvDiff) and the labels-only replay (FvClassify) both decode, so they walk an input alike.
 */
public final class Input {
  static final long[] EDGES = {0L, 1L, 2L, 3L, 9999L, 10000L, 10001L, 0xFFL, 0x100L, 0xFFFFL, 0x10000L, 0xFFFFFFFFL,
      0x100000000L, 0x7FFFFFFFFFFFFFFFL, 0x8000000000000000L, 0xFFFFFFFFFFFFFFFEL, 0xFFFFFFFFFFFFFFFFL};
  private final byte[] d;
  private int i;

  Input(byte[] data) { d = data; }

  public int u8() { int b = i < d.length ? d[i] & 0xFF : 0; i++; return b; }

  public boolean bool() { return (u8() & 1) == 1; }

  /** Eight bytes, little-endian: any uint64 (in a long). */
  public long rawU64() { long v = 0; for (int k = 0; k < 8; k++) v |= ((long) u8()) << (8 * k); return v; }

  /** A value in [lo, hi] (unsigned, lo <= hi). */
  public long range(long lo, long hi) {
    long r = rawU64(), span = hi - lo;
    return span == -1L ? r : lo + Long.remainderUnsigned(r, span + 1);
  }

  /** Favours boundaries: an edge value, a neighbour of one (wrapping), a small value, any value. */
  public long pickU64() {
    switch (u8() % 4) {
      case 0: return EDGES[u8() % EDGES.length];
      case 1: { long e = EDGES[u8() % EDGES.length]; return e + (u8() % 7) - 3; }
      case 2: return range(0, 1L << 20);
      default: return rawU64();
    }
  }

  /** The input's header, decoded in this order: initial state, steps (1..64), saturate, the repeated operation. */
  static final class Prefix {
    final Object state; final int steps; final boolean saturate; final Object repeated;

    @SuppressWarnings({"unchecked", "rawtypes"})
    Prefix(Binding b, Input in) {
      state = b.initialState(in);
      steps = 1 + in.u8() % 64;
      saturate = in.bool();
      repeated = b.makeOp(in, state);
    }
  }

  static String sha1(byte[] data) {
    try {
      StringBuilder s = new StringBuilder();
      for (byte x : java.security.MessageDigest.getInstance("SHA-1").digest(data)) s.append(String.format("%02x", x & 0xFF));
      return s.toString();
    } catch (java.security.NoSuchAlgorithmException e) { throw new IllegalStateException(e); }
  }

  static String fnv1a(byte[] data) {
    long h = 0xcbf29ce484222325L;
    for (byte b : data) { h ^= (b & 0xFF); h *= 0x100000001b3L; }
    return String.format("%016x", h);
  }
}
