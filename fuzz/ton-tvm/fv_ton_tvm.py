# fv_ton_tvm.py — harness-owned client of the TON-TVM reference executor (ton's libemulator, in process).
#
# A TON-TVM binding (fuzz/binding.py, run by the harness's Python loop fuzz/python/fv_diff.py) imports
# this module. fuzz/run_fuzz.sh --lang ton-tvm builds the contract's code cell with the pinned compiler,
# checks the executor and the config profile against their pins, and sets:
#   FV_TON_TVM_EMULATOR  path of the pinned libemulator.so (ton release v2026.10)
#   FV_TON_TVM_CONFIG    the config profile: the masterchain config dictionary as a BoC
#   FV_TON_TVM_CONFIG_HASH  that config cell's hash, as recorded with the profile
#   FV_TON_TVM_CODE      the contract's code cell (BoC) as the pinned compiler built it
#   FV_TON_TVM_CODE_HASH the code cell hash the run is pinned to (fv.toml expect_code_hash)
#   FV_TON_TVM_NOW       the unix time every transaction runs at (fixed per run, recorded)
#   FV_TON_TVM_STATUS    file the client appends what it observed to (JSON lines): "ready" with the
#                        emulator's version and the network interfaces this process sees, and "call"
#                        at its first transaction; run_fuzz.sh requires both before a PASS
# This module owns what a binding must not be able to weaken:
#   - the executor: the pinned libemulator, given exactly the pinned config, time, lt and random seed;
#   - deployment: the account is created by an internal message carrying the StateInit with the pinned
#     code; the code the account holds afterwards must have the pinned hash, else the process ends with
#     DEPLOY_MISMATCH (88, BLOCKED);
#   - each message's outcome as the emulator reports it, decoded the same way for every binding:
#     "accepted" (a transaction: compute exit code, the action list exactly, the action phase's
#     result, the new persistent data, bounce) or "rejected" (an external the contract did not accept,
#     with the VM exit code; no transaction, the account unchanged);
#   - the executor failing is never a finding: an emulator that will not load, refuses the config,
#     answers anything but these two shapes, or reports its own error, ends the process with
#     EXECUTOR_ERROR (87, "fv_ton_tvm: EXECUTOR ERROR: ..."), which run_fuzz.sh reports as ERROR and
#     never keeps as a reproducer.
# What it does not decide: which fields of the persistent data are compared and what the oracle's
# state means as an outcome. That is the binding's, which is trusted and human-reviewed.
# Offline only: the library runs in the run's network namespace, and nothing here opens a socket.

import base64
import ctypes
import json
import os
import sys
from dataclasses import dataclass

from pytoniq_core import Address, Builder, Cell, CurrencyCollection, ExternalMsgInfo, InternalMsgInfo, MessageAny, StateInit, \
    Transaction, VmStack

EXECUTOR_ERROR = 87
DEPLOY_MISMATCH = 88
DEPLOY_VALUE = 10 ** 12          # nanoton the account is created with
DEPLOYER = Address((0, b"\x11" * 32))
TX_COUNT = 0                     # step messages (not deployments) run by this process; fv_diff.py requires one per step


def _die(msg, kind="EXECUTOR ERROR", code=EXECUTOR_ERROR):
    sys.stderr.write(f"fv_ton_tvm: {kind}: {msg}\n")
    sys.stderr.flush()
    os._exit(code)


def _ifaces():
    """The network interfaces of this process's network namespace, as the kernel lists them (not
    /sys/class/net, which shows the namespace sysfs was mounted in)."""
    import socket
    return sorted(name for _, name in socket.if_nameindex())


def _status(rec):
    path = os.environ.get("FV_TON_TVM_STATUS")
    if path:
        with open(path, "a") as f:
            f.write(json.dumps(rec) + "\n")


@dataclass(frozen=True)
class Action:
    """One entry of the action list, in order: what the contract asked for."""
    kind: str        # "send", "set_code", "reserve", "other"
    mode: int        # send / reserve mode
    cell_hash: str   # hash of the message cell (send), the new code (set_code), or the action cell


@dataclass(frozen=True)
class Outcome:
    kind: str                # "accepted" or "rejected"
    exit_code: int           # compute phase exit code (accepted), or the VM exit code (rejected)
    actions: tuple = ()      # Action, in the order the contract emitted them (accepted only)
    action_result: int = 0   # action phase result code (accepted only); 0 when the phase succeeded
    action_skipped: bool = False
    bounced: bool = False    # an internal message produced a bounce


def _out_list(c: Cell):
    """OutList n as a list of actions, oldest first."""
    acts = []
    while len(c.bits) or len(c.refs):  # out_list_empty$_ is the empty cell
        s = c.begin_parse()
        prev = s.load_ref()
        tag = s.load_uint(32)
        if tag == 0x0ec3c86d:
            acts.append(Action("send", s.load_uint(8), s.load_ref().hash.hex()))
        elif tag == 0xad4de08e:
            acts.append(Action("set_code", 0, s.load_ref().hash.hex()))
        elif tag == 0x36e6b809:
            acts.append(Action("reserve", s.load_uint(8), c.hash.hex()))
        else:
            acts.append(Action("other", 0, c.hash.hex()))
        c = prev
    return tuple(reversed(acts))


class Ton:
    """The reference executor and one deployed account."""

    def __init__(self):
        path = os.environ.get("FV_TON_TVM_EMULATOR", "")
        try:
            lib = ctypes.CDLL(path)
        except OSError as e:
            _die(f"cannot load the emulator {path!r}: {e}")
        sig = [("transaction_emulator_create", ctypes.c_void_p, [ctypes.c_char_p, ctypes.c_int]),
               ("transaction_emulator_set_unixtime", ctypes.c_bool, [ctypes.c_void_p, ctypes.c_uint32]),
               ("transaction_emulator_set_lt", ctypes.c_bool, [ctypes.c_void_p, ctypes.c_uint64]),
               ("transaction_emulator_set_rand_seed", ctypes.c_bool, [ctypes.c_void_p, ctypes.c_char_p]),
               ("transaction_emulator_emulate_transaction", ctypes.c_void_p, [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_char_p]),
               ("string_destroy", None, [ctypes.c_void_p]), ("emulator_version", ctypes.c_void_p, []),
               ("emulator_set_verbosity_level", ctypes.c_bool, [ctypes.c_int]),
               ("tvm_emulator_create", ctypes.c_void_p, [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_int]),
               ("tvm_emulator_set_c7", ctypes.c_bool, [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_uint32, ctypes.c_uint64,
                                                       ctypes.c_char_p, ctypes.c_char_p]),
               ("tvm_emulator_run_get_method", ctypes.c_void_p, [ctypes.c_void_p, ctypes.c_int, ctypes.c_char_p]),
               ("tvm_emulator_destroy", None, [ctypes.c_void_p])]
        for name, rt, at in sig:
            f = getattr(lib, name, None)
            if f is None:
                _die(f"the emulator lacks {name}")
            f.restype, f.argtypes = rt, at
        self.lib = lib
        lib.emulator_set_verbosity_level(0)
        self.version = json.loads(self._take(lib.emulator_version()))
        cfg = open(os.environ["FV_TON_TVM_CONFIG"], "rb").read()
        if Cell.one_from_boc(cfg).hash.hex() != os.environ.get("FV_TON_TVM_CONFIG_HASH", ""):
            _die("the config profile's cell hash is not the recorded one")
        self.cfg_b64 = base64.b64encode(cfg)
        self.em = lib.transaction_emulator_create(self.cfg_b64, 0)
        if not self.em:
            _die("the emulator refused the config profile")
        self.now = int(os.environ["FV_TON_TVM_NOW"])
        self.lt = 1_000_000
        if not lib.transaction_emulator_set_unixtime(self.em, self.now):   # a fixed time and seed, or nothing runs
            _die(f"the emulator refused the time {self.now}")
        if not lib.transaction_emulator_set_rand_seed(self.em, b"00" * 32):
            _die("the emulator refused the random seed")
        _status({"event": "ready", "emulator": self.version, "config_hash": os.environ.get("FV_TON_TVM_CONFIG_HASH"),
                 "now": self.now, "net_ifaces": _ifaces()})
        self.code = Cell.one_from_boc(open(os.environ["FV_TON_TVM_CODE"], "rb").read())
        self.code_hash = os.environ.get("FV_TON_TVM_CODE_HASH", "")
        if self.code.hash.hex() != self.code_hash:
            _die(f"code cell hash {self.code.hash.hex()} is not the pinned {self.code_hash}", "DEPLOYED CODE MISMATCH", DEPLOY_MISMATCH)
        self.account = None
        self.address = None
        self.data = None

    def _take(self, p):
        if not p:
            _die("the emulator returned nothing")
        s = ctypes.string_at(p).decode()
        self.lib.string_destroy(p)
        return s

    def _run(self, msg: MessageAny, count=True):
        global TX_COUNT
        self.lt += 1000
        if not self.lib.transaction_emulator_set_lt(self.em, self.lt):
            _die(f"the emulator refused the logical time {self.lt}")
        r = json.loads(self._take(self.lib.transaction_emulator_emulate_transaction(
            self.em, self.account.encode(), base64.b64encode(msg.serialize().to_boc()))))
        if count:  # a step's message; deployments (setting the step's starting state) never count
            if TX_COUNT == 0:
                _status({"event": "call"})
            TX_COUNT += 1
        return r

    def deploy(self, data: Cell):
        """Create the account from the pinned code and the binding's initial persistent data."""
        si = StateInit(code=self.code, data=data)
        self.address = Address((0, si.serialize().hash))
        self.account = base64.b64encode(Builder().store_ref(Builder().store_bit(0).end_cell())
                                        .store_uint(0, 256).store_uint(0, 64).end_cell().to_boc()).decode()
        msg = MessageAny(InternalMsgInfo(True, False, False, DEPLOYER, self.address, CurrencyCollection(DEPLOY_VALUE),
                                         0, 0, self.lt, self.now), si, Cell.empty())
        r = self._run(msg, count=False)
        if not r.get("success"):
            _die(f"deployment failed: {r.get('error')}")
        self._accept(r)
        code, data = self._state()
        if code.hash.hex() != self.code_hash:
            _die(f"the deployed account holds code {code.hash.hex()}, not the pinned {self.code_hash}",
                 "DEPLOYED CODE MISMATCH", DEPLOY_MISMATCH)

    def _accept(self, r):
        for k in ("transaction", "shard_account"):
            if not isinstance(r.get(k), str):
                _die(f"a successful emulation without {k}")
        self.account = r["shard_account"]

    def _state(self):
        """The account's code and data cells after the last transaction."""
        sa = Cell.one_from_boc(base64.b64decode(self.account))
        from pytoniq_core import ShardAccount
        acct = ShardAccount.deserialize(sa.begin_parse()).account
        st = acct.storage.state.state_init
        return st.code, st.data

    def fwd_fee(self, msg: Cell, workchain: int = 0) -> int:
        """The forward fee of an outbound message, from the pinned config's msg_forward_prices (param 25 for
        workchain 0, 24 for the masterchain): lump_price + ceil((bit_price * bits + cell_price * cells) / 2^16),
        over the message's cells other than its root, each counted once."""
        prices = getattr(self, "_fwd_prices", None)
        if prices is None:  # parsed once per process: the config never changes during a run
            from pytoniq_core import HashMap
            cfg = HashMap.parse(Cell.one_from_boc(base64.b64decode(self.cfg_b64)).begin_parse(), 32,
                                value_deserializer=lambda v: v.load_ref())
            prices = {}
            for wc, param in ((0, 25), (-1, 24)):
                p = cfg[param].begin_parse()
                if p.load_uint(8) != 0xEA:
                    _die("config msg_forward_prices: unexpected tag")
                prices[wc] = (p.load_uint(64), p.load_uint(64), p.load_uint(64))
            self._fwd_prices = prices
        lump, bit_price, cell_price = prices[0 if workchain == 0 else -1]
        seen, bits, cells, todo = set(), 0, 0, list(msg.refs)
        while todo:
            c = todo.pop()
            if c.hash in seen:
                continue
            seen.add(c.hash); cells += 1; bits += len(c.bits); todo.extend(c.refs)
        return lump + -(-(bit_price * bits + cell_price * cells) // 2 ** 16)

    def data_cell(self) -> Cell:
        return self._state()[1]

    def set_data(self, data: Cell):
        """Start the next step from this persistent data: a fresh account with the pinned code and these
        fields (the oracle's state), so every step runs from exactly the state the model is in."""
        self.deploy(data)

    def get_method(self, method_id: int, stack=(), code: Cell = None, data: Cell = None):
        """Run a get-method on the account's current code and data (or on the given cells): the TON-TVM
        emulator with c7 from the pinned config, the run's time and the fixed random seed. Returns
        (exit code, the result stack as a tuple of ints and cell hashes)."""
        if code is None or data is None:
            code, data = self._state()
        b64 = lambda c: base64.b64encode(c.to_boc())
        vm = self.lib.tvm_emulator_create(b64(code), b64(data), 0)
        if not vm:
            _die("the TON-TVM emulator refused the code or data")
        try:
            addr = (self.address or Address((0, bytes(32)))).to_str(is_user_friendly=False).encode()
            if not self.lib.tvm_emulator_set_c7(vm, addr, self.now, DEPLOY_VALUE, b"00" * 32, self.cfg_b64):
                _die("the TON-TVM emulator refused c7")
            r = json.loads(self._take(self.lib.tvm_emulator_run_get_method(vm, method_id, b64(VmStack.serialize(list(stack))))))
        finally:
            self.lib.tvm_emulator_destroy(vm)
        if not r.get("success") or not isinstance(r.get("vm_exit_code"), int):
            _die(f"get-method {method_id} failed: {str(r.get('error'))[:200]}")
        out = []
        if isinstance(r.get("stack"), str):
            for v in VmStack.deserialize(Cell.one_from_boc(base64.b64decode(r["stack"])).begin_parse()):
                out.append(v if isinstance(v, int) else (v.hash.hex() if hasattr(v, "hash") else repr(v)))
        return r["vm_exit_code"], tuple(out)

    def external(self, body: Cell) -> Outcome:
        return self._outcome(self._run(MessageAny(ExternalMsgInfo(None, self.address, 0), None, body)), external=True)

    def internal(self, src: Address, value: int, body: Cell, bounce=True) -> Outcome:
        msg = MessageAny(InternalMsgInfo(True, bounce, False, src, self.address, CurrencyCollection(value), 0, 0,
                                         self.lt, self.now), None, body)
        return self._outcome(self._run(msg), external=False)

    def _outcome(self, r, external) -> Outcome:
        if not r.get("success"):
            if external and r.get("external_not_accepted") and isinstance(r.get("vm_exit_code"), int):
                return Outcome("rejected", r["vm_exit_code"])
            _die(f"emulation failed: {str(r.get('error'))[:200]}")
        self._accept(r)
        tx = Transaction.deserialize(Cell.one_from_boc(base64.b64decode(r["transaction"])).begin_parse())
        d = tx.description
        cp = getattr(d, "compute_ph", None)
        exit_code = getattr(cp, "exit_code", None)
        if exit_code is None:
            exit_code = -1  # compute phase skipped (e.g. no state): reported, never guessed
        ap = getattr(d, "action", None)
        acts = _out_list(Cell.one_from_boc(base64.b64decode(r["actions"]))) if isinstance(r.get("actions"), str) else ()
        return Outcome("accepted", exit_code, acts,
                       getattr(ap, "result_code", 0) if ap is not None else 0,
                       ap is None, getattr(d, "bounce", None) is not None)


class Tycho:
    """The second reading: fv-tycho-driver (broxus tycho-vm, an independent TON-TVM), given the
    reference's own account state, the same time, a zero random seed and the same config. Never the
    reference: it is asked only to confirm or contradict what the reference did."""

    def __init__(self, cmd):
        import subprocess
        self.p = subprocess.Popen([cmd], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)

    def ask(self, *fields) -> str:
        self.p.stdin.write("\t".join(str(f) for f in fields) + "\n")
        self.p.stdin.flush()
        line = self.p.stdout.readline()
        if not line:
            _die("the second reading (fv-tycho-driver) ended")
        return line.strip()


def second_reading(T: "Ton", what: str, arg) -> dict:
    """what = "external" (arg: the body cell) or "getter" (arg: method id), on T's current account.
    Returns the second executor's answer as a dict of its key=value fields."""
    global _TY
    cmd = os.environ.get("FV_TON_TVM_TYCHO", "")
    if not cmd:
        _die("FV_TON_TVM_TYCHO is not set: no second reading available")
    if _TY is None:
        _TY = Tycho(cmd)
    acct = base64.b64decode(T.account).hex()   # the driver takes hex BoCs
    if what == "external":
        msg = MessageAny(ExternalMsgInfo(None, T.address, 0), None, arg).serialize()
        line = _TY.ask("external", acct, msg.to_boc().hex(), arg.to_boc().hex(), T.now)
    else:
        line = _TY.ask("getter", acct, int(arg), T.now)
    if line.startswith("error="):
        return {"error": line[6:]}
    return dict(kv.split("=", 1) for kv in line.split(" ") if "=" in kv)


_TY = None
_T = None


def get():
    """The process's emulator (created on first use, inside fv_diff's initialisation)."""
    global _T
    if _T is None:
        _T = Ton()
    return _T
