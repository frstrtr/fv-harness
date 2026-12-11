// Production pre-trade risk check in Kotlin (the same check as impl/risk/Risk.java), uint64 as ULong.
package risk

object Risk {
    /** op % 4: 0 submit a buy of q, 1 cancel q, 2 fill q, 3 reduce the position by q. Returns {limit, pos, open, last}. */
    @JvmStatic
    fun step(limit: Long, pos: Long, open: Long, last: Long, op: Long, q: Long): LongArray {
        val l = limit.toULong(); var p = pos.toULong(); var o = open.toULong(); var a = last.toULong(); val n = q.toULong()
        when ((op.toULong() % 4u).toInt()) {
            0 -> if (n <= l - p - o) { o += n; a = 1u } else { a = 0u }   // headroom form: no wrap for admissible states
            1 -> { o -= minOf(n, o); a = 0u }
            2 -> { val f = minOf(n, o); o -= f; p += f; a = 0u }
            else -> { p -= minOf(n, p); a = 0u }
        }
        return longArrayOf(l.toLong(), p.toLong(), o.toLong(), a.toLong())
    }
}
