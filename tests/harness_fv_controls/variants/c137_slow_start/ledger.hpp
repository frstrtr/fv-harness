// Production implementation of the ledger transfer (the code under differential test).
#pragma once
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <string>
#include <sys/stat.h>
#include <unistd.h>

namespace ledger {

// A SLOW START (Control 137 (b), (c)): the implementation is correct; in a fuzz worker (FV_FUZZ_WORKER set), a static
// initializer sleeps 8 s before main, so before libFuzzer installs its SIGINT handler. A worker started in the
// background by a non-interactive shell has SIGINT ignored until then, so a SIGINT sent in those 8 s is lost.
inline const bool c137_slow = [] {
  if (std::getenv("FV_FUZZ_WORKER") == nullptr) return false;
  sleep(8);
  return true;
}();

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
inline Ledger transfer(const Ledger& l, uint64_t amt, uint64_t bps) {
  const uint64_t x = amt < l.a ? amt : l.a;
  const uint64_t f = fee_of(x, bps);
  return Ledger{l.a - x, l.b + (x - f), l.fee + f};
}

}  // namespace ledger
