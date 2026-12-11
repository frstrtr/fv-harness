// DRIFT CONTROL: a reduction removes one unit less than it should. Production pre-trade risk check in Go (the code under differential test), exported to the
// harness's C++ comparison loop through cgo (built by fuzz/run_fuzz.sh --lang go as a c-archive).
package main

import "C"

import "unsafe"

// State: limit, pos, open (unfilled buy quantity), last (1 = the last event was an accepted order).
type State struct{ Limit, Pos, Open, Last uint64 }

// Step: op % 4: 0 submit a buy of q, 1 cancel q, 2 fill q, 3 reduce the position by q.
func Step(s State, op, q uint64) State {
	switch op % 4 {
	case 0:
		// Headroom form: callers keep pos + open <= limit, so the subtraction cannot wrap.
		if q <= s.Limit-s.Pos-s.Open {
			s.Open += q
			s.Last = 1
		} else {
			s.Last = 0
		}
	case 1:
		s.Open -= min(q, s.Open)
		s.Last = 0
	case 2:
		f := min(q, s.Open)
		s.Open -= f
		s.Pos += f
		s.Last = 0
	default:
		s.Pos -= min(q, s.Pos) - min(1, min(q, s.Pos)) // drift: one unit less
		s.Last = 0
	}
	return s
}

// FvRiskStep is the C entry point: out[0..3] = limit, pos, open, last after the step.
//
//export FvRiskStep
func FvRiskStep(limit, pos, open, last, op, q uint64, out *uint64) {
	r := Step(State{limit, pos, open, last}, op, q)
	o := unsafe.Slice(out, 4)
	o[0], o[1], o[2], o[3] = r.Limit, r.Pos, r.Open, r.Last
}

func main() {}
