package fv;

import java.math.BigInteger;
import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;

/**
 * What a JVM binding's describe() declares about one step (labels only). The JVM counterpart of fvfuzz::Sink
 * (fuzz/fv_classify.hpp) and fuzz/python/fv_sink.py: the class names are the same strings, so
 * fuzz/classify_report.py treats every language alike. Used only by the labels-only replay (FvClassify).
 * A long is read as the uint64 it carries unless a method says signed.
 */
public final class Sink {
  final List<String> hits = new ArrayList<>();
  final List<String> infos = new ArrayList<>();
  final Set<String> universe = new LinkedHashSet<>();

  void add(String c, boolean hit) {
    universe.add(c);
    if (hit) hits.add(c);
  }

  static BigInteger u(long v) { return new BigInteger(Long.toUnsignedString(v)); }

  static boolean pow2(BigInteger x) { return x.signum() > 0 && x.bitCount() == 1; }

  /** A uint64 field. */
  public void field(String name, long v) { field(name, v, 64, false); }

  /** A field of the given width (bits 1..64); the low bits of v, two's complement when signed. */
  public void field(String name, long v, int bits, boolean signed) {
    BigInteger mask = BigInteger.ONE.shiftLeft(bits).subtract(BigInteger.ONE);
    BigInteger x = u(v).and(mask);
    if (signed) {
      BigInteger sign = BigInteger.ONE.shiftLeft(bits - 1);
      add(name + " = -1", x.equals(mask));
      add(name + " = 0", x.signum() == 0);
      add(name + " = 1", x.equals(BigInteger.ONE));
      add(name + " = min", x.equals(sign));
      add(name + " = max", x.equals(sign.subtract(BigInteger.ONE)));
      return;
    }
    add(name + " = 0", x.signum() == 0);
    add(name + " = 1", x.equals(BigInteger.ONE));
    add(name + " = max", x.equals(mask));
    add(name + " = max-1", x.equals(mask.subtract(BigInteger.ONE)));
    boolean mid = x.compareTo(BigInteger.valueOf(3)) >= 0 && x.compareTo(mask.subtract(BigInteger.TWO)) <= 0;
    add(name + " = 2^k or 2^k±1", mid && (pow2(x) || pow2(x.add(BigInteger.ONE)) || pow2(x.subtract(BigInteger.ONE))));
  }

  public void size(String name, int n, boolean hasEqualElements) {
    add(name + " empty", n == 0);
    add(name + " single element", n == 1);
    add(name + " has equal elements", hasEqualElements);
  }

  /** num / den, both uint64. */
  public void division(String name, long num, long den) {
    if (den == 0) { add(name + ": divisor 0", true); return; }
    long r = Long.remainderUnsigned(num, den);
    add(name + ": exact", r == 0);
    add(name + ": remainder = divisor-1", Long.compareUnsigned(den, 1) > 0 && r == den - 1);
  }

  public void outcome(String label) { infos.add("outcome: " + label); }

  /** The exact result of a op b (op one of + - *, uint64 operands) against the uint64 range. */
  public void arith(String name, long a, char op, long b) {
    BigInteger x = u(a), y = u(b);
    BigInteger r = op == '+' ? x.add(y) : op == '-' ? x.subtract(y) : op == '*' ? x.multiply(y) : null;
    if (r == null) throw new IllegalArgumentException("arith: op must be + - or *");
    BigInteger hi = BigInteger.ONE.shiftLeft(64).subtract(BigInteger.ONE);
    if (op != '-') {
      add(name + ": overflows u64", r.compareTo(hi) > 0);
      add(name + ": result = max", r.equals(hi));
    } else {
      add(name + ": underflows u64", r.signum() < 0);
    }
    add(name + ": result = 0", r.signum() == 0);
  }
}
