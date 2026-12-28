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

import enum
import hashlib
import marshal
import os
import re
import struct
import sys

import atheris

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # fv_input (python -I adds no script dir)
from fv_input import U64, Input, fnv1a as _fnv1a, harness_paths, load, load_oracle, prefix  # noqa: E402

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
# Every read below goes through the built-in type's own method (int.__int__, tuple.__iter__, ...), so no operator of a
# project's class runs.
def _plain(x):
    """(kind, exact value) of x: a subclass of a built-in type counts as the built-in value it holds."""
    if x is None:
        return "none", None
    if isinstance(x, int):  # bool and IntEnum too
        return "int", int.__int__(x)
    if isinstance(x, str):
        return "str", str.__str__(x)
    if isinstance(x, (bytes, bytearray, memoryview)):
        return "bytes", b"".join((x,))
    if isinstance(x, float):
        return "float", struct.pack("<d", float.__float__(x))
    if isinstance(x, tuple):
        return "list", list(tuple.__iter__(x))
    if isinstance(x, list):
        return "list", list(list.__iter__(x))
    if isinstance(x, (set, frozenset)):
        return "set", list((set if isinstance(x, set) else frozenset).__iter__(x))
    if isinstance(x, dict):
        return "dict", list(dict.items(x))
    if isinstance(x, enum.Enum):
        return "enum", object.__getattribute__(x, "_value_")
    if isinstance(x, type) or callable(x):
        return "other", None
    fields = {}
    for c in type.__dict__["__mro__"].__get__(type(x)):
        slots = c.__dict__.get("__slots__", ())
        for n in (slots,) if isinstance(slots, str) else slots:
            d = c.__dict__.get(f"_{c.__name__.lstrip('_')}{n}" if n.startswith("__") and not n.endswith("__") else n)
            if type(d).__name__ == "member_descriptor":
                try:
                    fields[n] = d.__get__(x)
                except AttributeError:
                    pass
    try:
        fields.update(object.__getattribute__(x, "__dict__"))
    except AttributeError:
        if not fields:
            return "other", None
    return "object", fields


def _key(x):
    """x as a hashable exact value, or None if it has none (an object in a set)."""
    k, v = _plain(x)
    if k in ("none", "int", "str", "bytes", "float"):
        return k, v
    if k == "list":
        v = [_key(e) for e in v]
        return None if None in v else (k, tuple(v))
    return None


def _compare(a, b, at, unknown, depth=0):
    """The first place where a and b hold different values, or None; places that cannot be judged go into unknown."""
    if a is b:
        return None
    (k, x), (m, y) = _plain(a), _plain(b)
    here = at or "(the state)"
    if k != m or k == "other" or depth > 60:
        unknown.append((here, f"{type(a).__name__} and {type(b).__name__}"))
        return None
    if k in ("none", "int", "str", "bytes", "float"):
        return None if x == y else here
    if k == "enum":
        return _compare(x, y, here, unknown, depth + 1)
    if k == "object":
        if set(x) != set(y):
            unknown.append((here, f"{type(a).__name__} and {type(b).__name__}"))
        for n in x:
            if n in y:
                d = _compare(x[n], y[n], f"{at}.{n}" if at else n, unknown, depth + 1)
                if d:
                    return d
        return None
    if len(x) != len(y):
        return f"{here} (its length)"
    if k == "list":
        for i, (u, v) in enumerate(zip(x, y)):
            d = _compare(u, v, f"{at}[{i}]", unknown, depth + 1)
            if d:
                return d
        return None
    left, right = ([_key(e[0] if k == "dict" else e) for e in z] for z in (x, y))
    if None in left or None in right or len(set(left)) != len(left):
        unknown.append((here, f"a {k} of objects"))
        return None
    if set(left) != set(right):
        return f"{here} (its {'keys' if k == 'dict' else 'elements'})"
    if k == "dict":
        other = dict(zip(right, (e[1] for e in y)))
        for kk, (_, v) in zip(left, x):
            d = _compare(v, other[kk], f"{at}[{kk[1]!r}]"[:120], unknown, depth + 1)
            if d:
                return d
    return None


SAID = set()  # places already named as resting on `same` alone


def _check_equal(data, step, before, op, want, got) -> None:
    """`same` said "equal": are the values?"""
    try:
        if marshal.dumps(want, 2) == marshal.dumps(got, 2):  # exact built-in values only: a subclass raises ValueError
            return
    except ValueError:
        pass
    unknown = []
    d = _compare(want, got, "", unknown)
    if d is None:  # u64_values may reach values that the walk cannot (a state of the implementation's own kind)
        x, y = ([(n, _plain(v)) for n, v in B.u64_values(z)] for z in (want, got))
        d = next((f"u64_values: {p[0]}" for p, q in zip(x, y) if p != q), None) or ("u64_values (its length)" if len(x) != len(y) else None)
    if d is not None:
        e = sys.stderr
        e.write(f"diff-oracle: SETUP ERROR: `same` must be bit-exact, and calls two states equal that differ in {d[:60]}: "
                f"a type with a loose == of its own, or a field that `same` leaves out (step {step})\n")
        e.write(f"  before {B.show_state(before)}\n  op     {B.show_op(op)}\n")
        e.write(f"  oracle {B.show_state(want)}\n  impl   {B.show_state(got)}\n")
        path = f"{os.environ.get('FV_FUZZ_ARTIFACT_DIR') or '.'}/binding-error-{hashlib.sha1(data).hexdigest()}"
        try:
            with open(path, "wb") as f:
                f.write(data)
            e.write(f"diff-oracle: input written to {path}\n")
        except OSError as err:
            e.write(f"diff-oracle: could not write the input to {path}: {err}\n")
        e.flush()
        os._exit(SETUP_EXIT)
    for at, what in unknown:
        at = _INDEX.sub("[]", at)
        if at not in SAID and len(SAID) < 20:
            SAID.add(at)
            sys.stderr.write(f"diff-oracle: NOTE compared by `same` alone: {at} ({what[:100]})\n")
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
        for name, v in B.u64_values(got):
            if not isinstance(v, int) or not 0 <= int.__int__(v) < U64:
                _fail("DOMAIN", data, i, s, op, want, got, f" ({name} = {v!r} is outside [0, 2^64))")
        if not B.same(want, got):
            _fail("MISMATCH", data, i, s, op, want, got)
        _check_equal(data, i, s, op, want, got)
        s = want


if __name__ == "__main__":
    if os.environ.get("FV_SELF"):  # the corpus merge re-executes argv[0]: make it the run's wrapper
        sys.argv[0] = os.environ["FV_SELF"]
    atheris.Setup(sys.argv, TestOneInput)
    atheris.Fuzz()
