# fv_diff.py — harness-owned differential driver for Python implementations (Atheris / libFuzzer).
#
# The Python counterpart of fuzz/diff_oracle_template.cpp and fuzz/rust/fv_diff.rs. The project
# supplies only a binding module (fuzz/binding.py); this file owns everything a project must not
# be able to weaken:
#   - loading the Lean oracle (oracle_shared, built from the locked spec) through ctypes;
#   - decoding: an admissible initial state, 1..64 operations or one operation repeated;
#   - the step loop: after EVERY step the oracle's and the implementation's states must be equal;
#   - the integer domain: Python integers are unbounded, so every value the implementation returns
#     must lie in [0, 2^64) (the oracle's C boundary); a value outside FAILs ("DOMAIN") instead of
#     being reduced, so a difference that only shows above 2^64 cannot be masked;
#   - the values behind `same`: it compares with the `==` of the types it is given, and such a type may be the
#     implementation's (an int subclass with a tolerance). Where `same` says "equal", the values are compared again
#     without the types' own operators; a difference is an ERROR of the comparison (exit 88);
#   - the mismatch report: both states printed, the input written to
#     $FV_FUZZ_ARTIFACT_DIR/mismatch-<sha1>, exit status 86.
# fuzz/run_fuzz.sh --lang python runs it as `python -I fv_diff.py <libFuzzer args>` with
#   FV_BINDING    the project's binding.py      FV_IMPL_DIR  the implementation's directory
#   FV_ORACLE_SO  the oracle shared library
#   FV_HARNESS_PY (optional) harness module directories the binding may import (--lang tron-tvm: fuzz/tron-tvm)
# and refuses a binding that defines its own TestOneInput or calls atheris.Setup/Fuzz.
#
# The binding module defines:
#   ORACLE_FUNCS = {"c_name": n_args, ...}      exported oracle functions (uint64 in, uint64 out)
#   IMPL_MODULE  = "name" or None                module in FV_IMPL_DIR (instrumented for coverage);
#                                                None when the implementation runs elsewhere (a contract)
#   initial_state(inp) -> state                  an ADMISSIBLE state (the statements' hypotheses)
#   make_op(inp, state) -> op
#   oracle_step(lib, state, op) -> state         lib = the loaded oracle
#   impl_step(impl, state, op) -> state          impl = the imported implementation module
#   u64_values(state) -> [(name, value), ...]    the values that must lie in [0, 2^64)
#   same(a, b) -> bool;  show_state(state) -> str;  show_op(op) -> str

import datetime
import decimal
import enum
import hashlib
import os
import re
import struct
import sys
import types

import atheris

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # fv_input (python -I adds no script dir)
from fv_input import U64, Input, fnv1a as _fnv1a, harness_paths, load, load_oracle, prefix  # noqa: E402

REPLAY = bool(os.environ.get("FV_LOOK_MARK"))  # set by fuzz/run_fuzz.sh for the replays that look with everything
MISMATCH_EXIT = 86
SETUP_EXIT = 88  # as the C++, JVM and JavaScript drivers: an ERROR, no finding

harness_paths()
B = load(os.environ["FV_BINDING"], "fv_binding")
LIB = load_oracle(B)
# The implementation is a contract on a reference executor: the TRON-TVM (fuzz/tron-tvm/fv_tron_tvm.py)
# or the TON-TVM (fuzz/ton-tvm/fv_ton_tvm.py). VM is that client's module name, VM_NAME the executor's.
VM, VM_NAME = (("fv_tron_tvm", "TRON-TVM") if os.environ.get("FV_TRON_TVM_CMD")
               else ("fv_ton_tvm", "TON-TVM") if os.environ.get("FV_TON_TVM_EMULATOR") else (None, None))
TRON_TVM = VM is not None  # (name kept: any reference-executor contract, TRON-TVM or TON-TVM)


def _executor_error(msg: str) -> None:
    """A contract VM: a failure that is the binding's or the executor's, never a finding: ERROR (exit 87)."""
    sys.stderr.write(f"{VM}: EXECUTOR ERROR: {msg}\n")
    sys.stderr.flush()
    os._exit(87)


def _tx_count() -> int:
    m = sys.modules.get(VM) if VM else None
    return m.TX_COUNT if m is not None else -1


IMPL = None
if B.IMPL_MODULE:
    sys.path.insert(0, os.environ["FV_IMPL_DIR"])
    with atheris.instrument_imports():
        IMPL = __import__(B.IMPL_MODULE)
else:
    # No implementation module (TRON-TVM: the implementation runs outside Python, so nothing above gives
    # coverage feedback). Instrument the binding's own functions: their branches follow the outcome
    # cases the binding distinguishes, which guides the fuzzer over those. Harness modules (the
    # executor client) are not instrumented. Guidance only: nothing here changes what is compared.
    import inspect
    _n_instr = 0
    for _k, _v in list(vars(B).items()):
        if inspect.isfunction(_v) and _v.__module__ == B.__name__:
            setattr(B, _k, atheris.instrument_func(_v))
            _n_instr += 1
    sys.stderr.write(f"diff-oracle: no IMPL_MODULE: {_n_instr} binding function(s) instrumented for coverage guidance\n")
if hasattr(B, "warm_up"):
    try:
        B.warm_up()  # e.g. start the reference executor and deploy, before the first input
    except Exception as _e:
        if TRON_TVM:
            _executor_error(f"warm_up raised {type(_e).__name__}: {str(_e)[:200]}")
        raise



def _fail(kind: str, data: bytes, step: int, before, op, want, got, extra: str = "") -> None:
    e = sys.stderr
    e.write(f"diff-oracle: {kind} at step {step}{extra}\n")
    e.write(f"  before {B.show_state(before)}\n  op     {B.show_op(op)}\n")
    e.write(f"  oracle {B.show_state(want)}\n  impl   {B.show_state(got)}\n")
    d = os.environ.get("FV_FUZZ_ARTIFACT_DIR") or "."
    path = f"{d}/mismatch-{hashlib.sha1(data).hexdigest()}"   # prefix + SHA-1, as libFuzzer names its artifacts
    try:
        with open(path, "wb") as f:
            f.write(data)
        e.write(f"diff-oracle: reproducer written to {path}\n")
    except OSError as err:
        e.write(f"diff-oracle: could not write reproducer to {path}: {err}\n")
    e.flush()
    os._exit(MISMATCH_EXIT)


# --- the values behind `same` -----------------------------------------------------------------------------------------
# A list of what this walk knows; everything else rests on `same` alone and is named. It is an ERROR only where Python's own
# == on built-in values says "different". Every read goes through the built-in type's own method (int.__int__,
# tuple.__iter__, ...), so no operator of a project's class runs.
KNOWN = [(int, "int", int.__int__), (str, "str", str.__str__), (bytes, "bytes", lambda x: b"".join((x,))), (bytearray, "bytes", lambda x: b"".join((x,))),
         (float, "float", float.__float__), (tuple, "list", lambda x: list(tuple.__iter__(x))), (list, "list", lambda x: list(list.__iter__(x))),
         (set, "set", lambda x: list(set.__iter__(x))), (frozenset, "set", lambda x: list(frozenset.__iter__(x))), (dict, "dict", lambda x: list(dict.items(x))),
         (decimal.Decimal, "decimal", lambda x: x), (datetime.datetime, "datetime", lambda x: x), (datetime.date, "date", lambda x: x),
         (datetime.time, "time", lambda x: x), (datetime.timedelta, "timedelta", lambda x: x)]
KNOWN = {t: (kind, read) for t, kind, read in KNOWN}
FLAT = frozenset({int, bool, str, bytes, type(None)})   # on these alone the built-in == is exact
MISSING = object()
LEFT = [0]   # how many values may still be looked at in this input, so that a large state does not end as a HANG


LAYOUT = {}


def _layout(cls):
    """(built-in base or None, the slots' readers, whether there is a __dict__). None: its objects may hold more than that."""
    base = next((c for c in cls.__mro__ if c in KNOWN), None)
    get = lambda n, c: type.__dict__[n].__get__(c)
    slots, size = [], get("__basicsize__", base or object)
    if cls is base:
        return base, slots, False
    for i, c in enumerate(reversed(cls.__mro__)):   # a class and its base may each have a slot of one name
        for n, d in vars(c).items() if c is not base else ():
            if type(d) is types.MemberDescriptorType and n != "__dict__":
                slots.append(((i, n), d))
    for n in ("__dictoffset__", "__weakrefoffset__"):   # above 0: a pointer of its own in the object
        size += 8 if get(n, cls) > 0 and not get(n, base or object) > 0 else 0
    if size + 8 * len(slots) != get("__basicsize__", cls):   # a class written in C with data that nothing here reads
        return None
    return base, slots, bool(get("__dictoffset__", cls))


def _own(x):
    """(built-in base or None, {(place of the class, name): value} of the attributes and slots of x), or None."""
    cls = type(x)
    if cls not in LAYOUT:
        LAYOUT[cls] = _layout(cls)
    if LAYOUT[cls] is None:
        return None
    base, slots, has_dict = LAYOUT[cls]
    fields = {}
    for k, d in slots:
        try:
            fields[k] = d.__get__(x)
        except AttributeError:   # not set
            pass
    if has_dict:
        try:
            fields.update(((None, n), v) for n, v in dict.items(object.__getattribute__(x, "__dict__")))
        except (AttributeError, TypeError):
            return None
    return (base, fields) if base or slots or has_dict else None   # object() says nothing about itself


class _Enough(Exception):
    pass


def _count(n):
    LEFT[0] -= n
    if LEFT[0] < 0:
        raise _Enough


def _member(x):
    return enum.Enum in type(x).__mro__   # isinstance would believe an object that lies about its class


def _key(x):
    """x as a hashable exact value, or None if it has none (an object in a set)."""
    if _member(x) and not isinstance(x, (int, str)):
        return "enum", id(x)   # its members are single objects
    o = _own(x) if x is not None else (None, {})
    if o is None or o[1] and not _member(x):
        return None
    kind, v = ("none", None) if x is None else (KNOWN[o[0]][0], KNOWN[o[0]][1](x)) if o[0] else ("", None)
    if kind in ("none", "int", "str", "bytes"):
        return kind, v
    if kind == "list":
        _count(len(v))
        v = [_key(e) for e in v]
        return None if None in v else (kind, tuple(v))
    return None


class _Walk:
    def __init__(self):
        self.unknown, self.seen = [], set()

    def note(self, at, a, b, why=""):
        self.unknown.append((at or "(the state)", why or " and ".join(dict.fromkeys(f"{type(z).__module__}.{type(z).__qualname__}".removeprefix("builtins.") for z in (a, b)))))

    def differ(self, a, b, at=""):
        """The first place where a and b hold different values, or None. What cannot be judged goes into `unknown`."""
        here = at or "(the state)"
        _count(1)
        if a is b:
            return None
        if a is None or b is None:
            return here   # None equals nothing else
        if _member(a) and _member(b):
            if type(a) is not type(b):
                return self.note(at, a, b)
            x, y = (object.__getattribute__(z, "_value_") for z in (a, b))
            return self.differ(x, y, here) or self.note(at, a, b, f"two members of {type(a).__name__} with one value")
        x, y = _own(a), _own(b)
        if x is None or y is None:
            return self.note(at, a, b)
        if (id(a), id(b)) in self.seen:   # objects that name each other
            return None
        self.seen.add((id(a), id(b)))
        (base, fields), (other, more) = x, y
        if _member(a) or _member(b):   # a member against a plain value: its name is no part of it
            fields = more = {}
        if not base or not other:
            if type(a) is not type(b):
                return self.note(at, a, b)
            if not fields and not more:   # it says nothing of its own: its value may lie outside it
                self.note(at, a, b, f"{type(a).__name__} without a field")
        else:
            d = self.values(KNOWN[base], KNOWN[other], a, b, at)
            if d:
                return d
        if fields.keys() != more.keys():
            self.note(at, a, b, f"{type(a).__name__} and {type(b).__name__}: other attributes")
        for k, v in fields.items():
            w = more.get(k, MISSING)
            d = None if w is MISSING else self.differ(v, w, f"{at}.{k[1]}" if at else k[1])
            if d:
                return d
        return None

    def values(self, x, y, a, b, at):
        """The same for the built-in values of a and b."""
        here = at or "(the state)"
        (k, read), (m, read2) = x, y
        u, v = read(a), read2(b)
        if k in ("int", "float") and m in ("int", "float"):
            if k == m == "int" or u != v and (u == u or v == v):
                return None if u == v else here
            if k == m and struct.pack("<d", u) == struct.pack("<d", v):
                return None
            return self.note(at, a, b, "an integer and a float" if k != m else "a NaN in other bits" if u != u else "0.0 and -0.0")
        if k != m:
            return self.note(at, a, b)
        if k in ("str", "bytes"):
            return None if u == v else here
        if k in ("set", "dict"):   # each key is read: counted before
            _count(len(u))
        if k not in ("list", "set", "dict"):   # Decimal and datetime: the base class's own ==
            try:
                if vars(next(t for t in KNOWN if KNOWN[t][0] == k))["__eq__"](u, v) is True:
                    return None
                return self.note(at, a, b, "a NaN") if k == "decimal" and any(map(decimal.Decimal.is_nan, (u, v))) else here
            except Exception:   # a signalling NaN, a time zone of the project
                return self.note(at, a, b)
        if len(u) != len(v):
            return f"{here} (its length)"
        if k == "list":
            _count(len(u) // 16)   # plain values are read much faster
            if FLAT.issuperset(map(type, u)) and FLAT.issuperset(map(type, v)) and u == v:
                return None
            return next((d for i, (p, q) in enumerate(zip(u, v)) if (d := self.differ(p, q, f"{at}[{i}]"))), None)
        left, right = ([_key(e[0] if k == "dict" else e) for e in z] for z in (u, v))
        if None in left or None in right or len(set(left)) != len(left):
            return self.note(at, a, b, f"a {k} of objects")
        if set(left) != set(right):
            return f"{here} (its {'keys' if k == 'dict' else 'elements'})"
        if k == "dict":
            by_key = dict(zip(right, (e[1] for e in v)))
            return next((d for n, (_, p) in zip(left, u) if (d := self.differ(p, by_key[n], f"{at}[{str(n[1])[:40]!r}]"))), None)
        return None


SAID = set()  # places already named as resting on `same` alone


def _check_equal(data, step, before, op, want, got, values) -> None:
    """`same` said "equal": are the values? In the search no code of the project runs here: it may be instrumented, and the
    fuzzer would follow it (control c191). In a replay of the inputs (REPLAY) the two lists of u64_values are compared too; `values` is
    that of got, which the loop has."""
    if step == 0:
        LEFT[0] = 200_000
    if LEFT[0] < 0:
        return
    if type(want) is type(got) and type(want) in (tuple, list) and FLAT.issuperset(map(type, want)) and FLAT.issuperset(map(type, got)) and want == got:
        LEFT[0] -= len(want) // 16
        if LEFT[0] >= 0 and not REPLAY:
            return   # the common state, a list of numbers: nothing is left to ask. Below 0 the walk stops at once and says so
    w, d = _Walk(), None
    try:
        try:
            d = w.differ(want, got)
        except _Enough:
            w.note("", want, got, "more than 200,000 values in one input: the rest is not looked at")
        if d is None and REPLAY:   # u64_values may reach values that the walk cannot, inside an object or outside it
            x, y = list(B.u64_values(want)), values
            d = "u64_values (its length)" if len(x) != len(y) else next((f"u64_values: {p[0]}" for p, q in zip(x, y) if int.__int__(p[1]) != int.__int__(q[1])), None)
    except Exception as err:   # the look itself must never make a finding
        w.note("", want, got, f"the look at the values ended with {type(err).__name__}")
    if d is not None:
        e = sys.stderr
        e.write(f"\ndiff-oracle: SETUP ERROR: `same` must be bit-exact, and calls two states equal that differ in {d[:60]}. Give the "
                f"binding a state of plain values: a type has a loose ==, `same` leaves a field out, or a field is not in use (step {step})\n")
        for name, show, v in (("before", "show_state", before), ("op    ", "show_op", op), ("oracle", "show_state", want), ("impl  ", "show_state", got)):
            try:
                e.write(f"  {name} {getattr(B, show)(v)}\n")
            except Exception as err:
                e.write(f"  {name} ({show} raised {type(err).__name__})\n")
        path = f"{os.environ.get('FV_FUZZ_ARTIFACT_DIR') or '.'}/binding-error-{hashlib.sha1(data).hexdigest()}"
        try:
            with open(path, "wb") as f:
                f.write(data)
            e.write(f"diff-oracle: input written to {path}\n")
        except OSError as err:
            e.write(f"diff-oracle: could not write the input to {path}: {err}\n")
        e.flush()
        os._exit(SETUP_EXIT)
    for at, what in w.unknown:
        at = _INDEX.sub("[]", at)
        if at not in SAID and len(SAID) <= 20:
            SAID.add(at)
            sys.stderr.write(f"\ndiff-oracle: NOTE compared by `same` alone: {f'{at} ({what[:100]})' if len(SAID) <= 20 else 'more than these 20 places'}\n")
            sys.stderr.flush()


_INDEX = re.compile(r"\[[^\]]*\]")  # one line for all elements of a list
PHASE = ["start"]  # where in one input the loop is (named when the binding raises)


def TestOneInput(data: bytes) -> None:
    if not TRON_TVM:
        return _test_one(data)
    try:
        _test_one(data)
    except Exception as e:  # TRON-TVM has no Python implementation: an exception is the binding's or the harness's
        # Kept for debugging as artifacts/binding-error-<sha1> (the run is ERROR; the input never joins
        # the corpus).
        path = f"{os.environ.get('FV_FUZZ_ARTIFACT_DIR') or '.'}/binding-error-{hashlib.sha1(data).hexdigest()}"
        try:
            with open(path, "wb") as f:
                f.write(data)
        except OSError:
            path = "(could not be written)"
        _executor_error(f"the binding or the client raised {type(e).__name__} in {PHASE[0]}: {str(e)[:200]} (input: {path})")


def _test_one(data: bytes) -> None:
    inp = Input(data)
    s, steps, saturate, repeated = prefix(B, inp, PHASE)
    for i in range(steps):
        PHASE[0] = f"make_op (step {i})"
        op = repeated if saturate else B.make_op(inp, s)
        PHASE[0] = f"oracle_step (step {i})"
        want = B.oracle_step(LIB, s, op)
        c0 = _tx_count()
        PHASE[0] = f"impl_step (step {i})"
        got = B.impl_step(IMPL, s, op)
        if TRON_TVM and (c0 < 0 or _tx_count() <= c0):
            _executor_error(f"step {i}: impl_step sent no transaction to the {VM_NAME} (every step must run on the reference)")
        PHASE[0] = f"u64_values / same (step {i})"
        values = []
        for name, v in B.u64_values(got):
            values.append((name, v))
            if not isinstance(v, int) or not 0 <= int.__int__(v) < U64:
                _fail("DOMAIN", data, i, s, op, want, got, f" ({name} = {v!r} is outside [0, 2^64))")
        if not B.same(want, got):
            _fail("MISMATCH", data, i, s, op, want, got)
        _check_equal(data, i, s, op, want, got, values)
        s = want


if __name__ == "__main__":
    if os.environ.get("FV_SELF"):  # the corpus merge re-executes argv[0]: make it the run's wrapper
        sys.argv[0] = os.environ["FV_SELF"]
    atheris.Setup(sys.argv, TestOneInput)
    atheris.Fuzz()
