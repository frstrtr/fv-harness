//! fv-tycho-driver — the second reading for TON-TVM: runs a request on tycho-vm and prints the outcome.
//!
//! One request per stdin line, tab-separated, one answer per stdout line:
//!   external <shard_account hex> <message hex> <body hex> <now>
//!     -> "exit=<code> accepted=<0|1> success=<0|1> c4=<hash|-> actions=<kind:mode:hash,...|->"
//!   getter <shard_account hex> <method id> <now>
//!     -> "exit=<code> stack=<int|cell:hash,...|->"
//!   code <code hex> <data hex> <method id> <now>   (a code cell run as a getter on an
//!     account built from these cells; the known-answer probes)
//!     -> as getter
//! Any failure prints "error=<text>". The account comes from the reference's own ShardAccount, so both
//! readings start from exactly the same state; the time and a zero random seed are the run's. No
//! blockchain config is given (tycho-vm 0.3.7 cannot parse the current mainnet one): the second reading
//! covers the compute phase of code that does not read the config, which the standard wallets do not.

use std::io::{BufRead, Write};

use tycho_vm::__export::tycho_types::boc::Boc;
use tycho_vm::__export::tycho_types::cell::{Cell, CellBuilder, HashBytes, Load};
use tycho_vm::__export::tycho_types::models::{Account, AccountState, CurrencyCollection, IntAddr, ShardAccount, StdAddr};
use tycho_vm::{GasParams, OwnedCellSlice, RcStackValue, SafeRc, SmcInfoBase, VmState};

fn int(v: i64) -> RcStackValue {
    RcStackValue::new_dyn_value(tycho_vm::__export::num_bigint::BigInt::from(v))
}

/// A BoC given as hex (the protocol carries no base64: the crate's base64 support is an optional feature).
fn boc(hex: &str, what: &str) -> Result<Cell, String> {
    let h = hex.as_bytes();
    if h.len() % 2 != 0 {
        return Err(format!("{what}: odd hex length"));
    }
    let nib = |c: u8| -> Result<u8, String> {
        match c {
            b'0'..=b'9' => Ok(c - b'0'),
            b'a'..=b'f' => Ok(c - b'a' + 10),
            b'A'..=b'F' => Ok(c - b'A' + 10),
            _ => Err(format!("{what}: not hex")),
        }
    };
    let mut bytes = Vec::with_capacity(h.len() / 2);
    for i in (0..h.len()).step_by(2) {
        bytes.push(nib(h[i])? << 4 | nib(h[i + 1])?);
    }
    Boc::decode(bytes).map_err(|e| format!("{what} boc: {e}"))
}

fn account_of(hex: &str) -> Result<Account, String> {
    let cell = boc(hex, "account")?;
    let sa = ShardAccount::load_from(&mut cell.as_slice().map_err(|e| e.to_string())?).map_err(|e| format!("shard account: {e}"))?;
    sa.load_account().map_err(|e| format!("account: {e}"))?.ok_or_else(|| "no account".to_string())
}

/// The account's address, balance, code and data, as the reference left them.
fn parts(account: &Account) -> Result<(IntAddr, CurrencyCollection, Cell, Cell), String> {
    match &account.state {
        AccountState::Active(si) => Ok((
            account.address.clone(),
            account.balance.clone(),
            si.code.clone().ok_or("no code")?,
            si.data.clone().ok_or("no data")?,
        )),
        _ => Err("account not active".to_string()),
    }
}

/// One TVM run: c7 from the time, the balance, the address and a zero random seed (no blockchain
/// config: the second reading covers the compute phase of code that does not read it), the given
/// stack and gas. Returns (exit code, accepted, committed (c4, c5), result stack).
fn run(addr: IntAddr, balance: CurrencyCollection, code: Cell, data: Cell, now: u32,
       stack: Vec<tycho_vm::RcStackValue>, gas: GasParams) -> (i32, bool, Option<(Cell, Cell)>, Vec<tycho_vm::RcStackValue>) {
    let info = SmcInfoBase::new()
        .with_now(now)
        .with_block_lt(1_000_000)
        .with_tx_lt(1_000_000)
        .with_raw_rand_seed(HashBytes::ZERO)
        .with_account_balance(balance)
        .with_account_addr(addr)
        .require_ton_v4()
        .with_code(code.clone());
    let mut vm = VmState::builder()
        .with_smc_info(info)
        .with_stack(stack)
        .with_code(code)
        .with_data(data)
        .with_gas(gas)
        .build();
    let exit = !vm.run();
    let accepted = vm.gas.credit() == 0;
    let committed = vm.committed_state.as_ref().map(|c| (c.c4.clone(), c.c5.clone()));
    let st: Vec<tycho_vm::RcStackValue> = vm.stack.items.iter().cloned().collect();
    (exit, accepted, committed, st)
}

fn actions(c5: &Cell) -> Result<String, String> {
    let mut out = Vec::new();
    let mut c = c5.clone();
    loop {
        let mut s = c.as_slice().map_err(|e| e.to_string())?;
        if s.size_bits() == 0 && s.size_refs() == 0 {
            break;
        }
        let prev = s.load_reference_cloned().map_err(|e| e.to_string())?;
        let tag = s.load_u32().map_err(|e| e.to_string())?;
        out.push(match tag {
            0x0ec3c86d => {
                let mode = s.load_u8().map_err(|e| e.to_string())?;
                let m = s.load_reference_cloned().map_err(|e| e.to_string())?;
                format!("send:{mode}:{}", m.repr_hash())
            }
            0xad4de08e => format!("set_code:0:{}", s.load_reference_cloned().map_err(|e| e.to_string())?.repr_hash()),
            0x36e6b809 => format!("reserve:{}:{}", s.load_u8().map_err(|e| e.to_string())?, c.repr_hash()),
            _ => format!("other:0:{}", c.repr_hash()),
        });
        c = prev;
    }
    out.reverse();
    Ok(if out.is_empty() { "-".to_string() } else { out.join(",") })
}

fn stack_str(stack: &[tycho_vm::RcStackValue]) -> String {
    let v: Vec<String> = stack
        .iter()
        .map(|x| {
            if let Some(i) = x.as_int() {
                i.to_string()
            } else if let Some(c) = x.as_cell() {
                format!("cell:{}", c.repr_hash())
            } else {
                "other".to_string()
            }
        })
        .collect();
    if v.is_empty() { "-".to_string() } else { v.join(",") }
}

fn handle(line: &str) -> Result<String, String> {
    let f: Vec<&str> = line.split('\t').collect();
    match f.as_slice() {
        ["external", acct, msg, body, now] => {
            let (addr, bal, code, data) = parts(&account_of(acct)?)?;
            let msg = boc(msg, "message")?;
            let body = boc(body, "body")?;
            let now: u32 = now.parse().map_err(|e| format!("now: {e}"))?;
            let grams = bal.tokens.into_inner() as u64;
            // an external: limit 0 and a credit, which ACCEPT turns into a limit (credit then 0)
            let gas = GasParams { max: 1_000_000, limit: 0, credit: 10_000, ..GasParams::getter() };
            let (exit, accepted, committed, _) = run(addr, bal, code, data, now,
                vec![int(grams as i64), int(0), SafeRc::into_dyn_value(SafeRc::new(msg)),
                     RcStackValue::new_dyn_value(OwnedCellSlice::new_allow_exotic(body)), int(-1)], gas);
            let success = exit == 0 || exit == 1;
            let (c4, acts) = match (&committed, success) {
                (Some((c4, c5)), true) => (c4.repr_hash().to_string(), actions(c5)?),
                _ => ("-".to_string(), "-".to_string()),
            };
            Ok(format!("exit={exit} accepted={} success={} c4={c4} actions={acts}", accepted as u8, success as u8))
        }
        ["getter", acct, method, now] => {
            let (addr, bal, code, data) = parts(&account_of(acct)?)?;
            let now: u32 = now.parse().map_err(|e| format!("now: {e}"))?;
            let m: u32 = method.parse().map_err(|e| format!("method: {e}"))?;
            let (exit, _, _, st) = run(addr, bal, code, data, now, vec![int(m as i64)], GasParams::getter());
            Ok(format!("exit={exit} stack={}", stack_str(&st)))
        }
        ["code", code, data, method, now] => {
            let code = boc(code, "code")?;
            let data = boc(data, "data")?;
            let now: u32 = now.parse().map_err(|e| format!("now: {e}"))?;
            let m: u32 = method.parse().map_err(|e| format!("method: {e}"))?;
            let (exit, _, _, st) = run(IntAddr::Std(StdAddr::new(0, HashBytes::ZERO)), CurrencyCollection::new(1_000_000_000_000),
                                       code, data, now, vec![int(m as i64)], GasParams::getter());
            Ok(format!("exit={exit} stack={}", stack_str(&st)))
        }
        _ => Err(format!("unknown request ({} fields)", f.len())),
    }
}

fn main() {
    let _ = CellBuilder::new(); // (keeps the import set stable across tycho-types versions)
    let stdin = std::io::stdin();
    let mut out = std::io::stdout().lock();
    for line in stdin.lock().lines() {
        let line = match line { Ok(l) => l, Err(_) => break };
        let answer = handle(line.trim_end_matches('\n')).unwrap_or_else(|e| format!("error={}", e.replace('\n', " ")));
        let _ = writeln!(out, "{answer}");
        let _ = out.flush();
    }
}
