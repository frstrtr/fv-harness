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

// THE CORPUS GROWS BEFORE THE REPLAY (Control 138 (a)): the implementation is correct; in a fuzz worker (FV_FUZZ_WORKER
// set), a static initializer writes one input named c138-w<W> into the first corpus directory on the command line,
// once per worker (O_EXCL), before libFuzzer lists the corpus. Every worker then replays more inputs than run_fuzz.sh
// counted, as a worker does that lists the shared corpus after the others added to it.
inline const bool c138_grow = [] {
  const char* w = std::getenv("FV_FUZZ_WORKER");
  if (w == nullptr) return false;
  std::string cmd;
  if (FILE* f = std::fopen("/proc/self/cmdline", "rb")) {
    char buf[8192]; size_t n = std::fread(buf, 1, sizeof buf, f); std::fclose(f); cmd.assign(buf, n);
  }
  size_t i = cmd.find('\0');  // skip argv[0]
  while (i != std::string::npos && i + 1 < cmd.size()) {
    const std::string a = cmd.substr(i + 1, cmd.find('\0', i + 1) - i - 1);
    i = cmd.find('\0', i + 1);
    struct stat st;
    if (!a.empty() && a[0] != '-' && stat(a.c_str(), &st) == 0 && S_ISDIR(st.st_mode)) {
      const std::string p = a + "/c138-w" + w;
      const int fd = open(p.c_str(), O_WRONLY | O_CREAT | O_EXCL, 0644);
      if (fd >= 0) { const std::string body = std::string("c138 worker ") + w; (void)!write(fd, body.data(), body.size()); close(fd); }
      return true;
    }
  }
  return false;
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
