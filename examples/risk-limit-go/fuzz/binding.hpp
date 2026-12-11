// Binding for diff_oracle_template.cpp: the Go implementation (impl/risk.go, FvRiskStep through cgo,
// linked as a c-archive built by fuzz/run_fuzz.sh --lang go) vs RiskSpec.Oracle (Lean).
#pragma once
#include <cinttypes>
#include <cstdint>
#include <cstdio>


extern "C" {
void FvRiskStep(uint64_t limit, uint64_t pos, uint64_t open, uint64_t last, uint64_t op, uint64_t q, uint64_t* out);
uint64_t fv_risk_pos(uint64_t limit, uint64_t pos, uint64_t open, uint64_t op, uint64_t q);
uint64_t fv_risk_open(uint64_t limit, uint64_t pos, uint64_t open, uint64_t op, uint64_t q);
uint64_t fv_risk_last(uint64_t limit, uint64_t pos, uint64_t open, uint64_t op, uint64_t q);
}

namespace binding {

struct State {
  uint64_t limit;
  uint64_t pos;
  uint64_t open;
  uint64_t last;
};
struct Op {
  uint64_t op;
  uint64_t q;
};

// Only admissible states: pos + open <= limit (the invariant the statements assume). The fuzzer
// then checks that the C++ keeps agreeing with the model along any event sequence from there.
inline State initial_state(FuzzedDataProvider& in) {
  const uint64_t limit = fvfuzz::pick_u64(in);
  const uint64_t pos = in.ConsumeIntegralInRange<uint64_t>(0, limit);
  const uint64_t open = in.ConsumeIntegralInRange<uint64_t>(0, limit - pos);
  return State{limit, pos, open, 0};
}

inline Op make_op(FuzzedDataProvider& in, const State&) {
  return Op{in.ConsumeIntegralInRange<uint64_t>(0, 3), fvfuzz::pick_u64(in)};
}

inline State oracle_step(const State& s, const Op& o) {
  return State{s.limit, fv_risk_pos(s.limit, s.pos, s.open, o.op, o.q),
               fv_risk_open(s.limit, s.pos, s.open, o.op, o.q),
               fv_risk_last(s.limit, s.pos, s.open, o.op, o.q)};
}

inline State impl_step(const State& s, const Op& o) {
  uint64_t r[4];
  FvRiskStep(s.limit, s.pos, s.open, s.last, o.op, o.q, r);
  return State{r[0], r[1], r[2], r[3]};
}

inline bool same(const State& x, const State& y) {
  return x.limit == y.limit && x.pos == y.pos && x.open == y.open && x.last == y.last;
}

inline void print_state(FILE* f, const char* tag, const State& s) {
  std::fprintf(f, "  %s limit=%" PRIu64 " pos=%" PRIu64 " open=%" PRIu64 " last=%" PRIu64 "\n", tag,
               s.limit, s.pos, s.open, s.last);
}

inline void print_op(FILE* f, const Op& o) {
  static const char* kName[] = {"submit", "cancel", "fill", "reduce"};
  std::fprintf(f, "  op     %s q=%" PRIu64 "\n", kName[o.op % 4], o.q);
}

// Edge-case classification (labels only; fuzz/fv_classify.hpp), from the input and the ORACLE's
// state after the step; the C++ result is never consulted.
#define FV_BINDING_DESCRIBE 1
inline void describe(fvfuzz::Sink& k, const State& before, const Op& o, const State& after) {
  k.field("state.limit", before.limit);
  k.field("state.pos", before.pos);
  k.field("state.open", before.open);
  k.field("op.q", o.q);
  static const char* kKind[] = {"submit", "cancel", "fill", "reduce"};
  const char* kind = kKind[o.op % 4];
  if (o.op % 4 == 0) k.outcome(after.last == 1 ? "submit accepted" : "submit rejected");
  else k.outcome(kind);
}

// Runs under LSan's ScopedDisabler: one oracle call with values above 2^63.
inline void warm_up() {
  const uint64_t m = UINT64_MAX;
  (void)oracle_step(State{m, m / 2, m / 4, 0}, Op{0, m / 8});
}

}  // namespace binding
