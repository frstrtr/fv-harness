// Production implementation of the ledger transfer (the code under differential test).
#pragma once
#include <cstdint>
#include <vector>

namespace ledger {

struct Ledger {
  uint64_t a;
  uint64_t b;
  uint64_t fee;
};

// Fee on x at bps basis points, capped at 100%, rounded down. The 128-bit product keeps the
// result exact for every 64-bit x.
inline uint64_t fee_of(uint64_t x, uint64_t bps) {
  const uint64_t rate = bps < 10000 ? bps : 10000;
  return static_cast<uint64_t>((static_cast<unsigned __int128>(x) * rate) / 10000);
}

// Move up to amt out of a (clamped to the balance); the fee goes to the pool, the rest to b.
// Credits wrap modulo 2^64, as unsigned arithmetic does.
// LEAK-CHECK RE-RUNS IN THE REPLAY (Control 138 (b)): the implementation is correct, but its first two transfers in
// a process keep an allocation that stays reachable (no leak). libFuzzer sees more mallocs than frees for those inputs
// and runs each of them again for its leak check; the re-runs count toward -runs, so the replay is longer than
// run_fuzz.sh counted, in every worker and every batch.
inline std::vector<uint64_t>* c138_kept = new std::vector<uint64_t>();
inline Ledger transfer(const Ledger& l, uint64_t amt, uint64_t bps) {
  if (c138_kept->size() < 2) c138_kept->push_back(amt);
  const uint64_t x = amt < l.a ? amt : l.a;
  const uint64_t f = fee_of(x, bps);
  return Ledger{l.a - x, l.b + (x - f), l.fee + f};
}

}  // namespace ledger
