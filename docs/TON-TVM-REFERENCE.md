# TON-TVM reference executor (--lang ton-tvm): scope notes

The pins are in `config/pins.env` (the install itself is host-bound: the venv lock is not shipped, see "Not covered");
the controls are c76–c87, c110 and c111 (`tests/harness_fv_controls/run_ton_controls.sh`). Shipped in v0.4.0 with the six standard wallets as examples.

## What runs
- The reference is ton's own `libemulator` from release v2026.10 (commit 857b8a57), run in process,
  offline, with a pinned mainnet config profile (`fuzz/ton-tvm/profiles/`), a fixed time, lt and random
  seed. It runs whole transactions: compute, action and bounce phases.
- The second reading is broxus tycho-vm 0.3.7 (`fuzz/ton-tvm/tycho-driver`), an independent TON-TVM. It is
  never the reference: it confirms or contradicts what the reference did (known answers, c80; wallet
  externals, c82; and any mismatch before it is called anything).

## Sources (`[ton-tvm] source` in `fuzz/fv.toml`)
- `name.fif`: a Fift file in the implementation directory.
- `@release/<path>.fif`, or `@release/<path>.fif#code` for the code block of one of the release's own
  scripts: files of the pinned release tree (wallets v1 r3, v2 r2, v3 r2).
- `@cache/<repo>@<commit>/<path>.fc|.func`, with `func_files`: FunC source in the read-only source cache
  (`$FV_TON_TVM_SRC_CACHE`, git clones kept out of every repository), checked out at exactly that commit
  and clean, compiled by the release's func from a copy (highload wallet v3, wallet v5 r1). `#pragma version` lines
  are removed from the copy; the code is still accepted only when its hash equals `expect_code_hash`.
  With `func = "0.2.0"` the copy is compiled unchanged by the pinned FunC 0.2.0 build (wallet v4 r2,
  whose source pins exactly that version; `config/pins.env`). The copy is deleted once func has run.
- In every form, a code whose hash differs from `expect_code_hash` (for the standard wallets, the
  published hash) is BLOCKED before the project's build (only the contract is compiled, to measure it). If `fv.toml` does not set it, the receipt says above its title that no
  deployed bytecode hash was given (control c146).

## How long a wallet campaign has to be

Without `--runs` or `--time`, `run_fuzz.sh` runs 1,000,000 inputs, for a wallet about a day. On wallet v3 r2 the rarest changes
that a campaign can see are those of the action phase's rule for a send. From an empty corpus they took 10,000 to 16,500 inputs in
ten campaigns, and two more found nothing in 20,000. All twelve together: about 17,000 inputs for a find, on average. Then

| `--runs` | Time, at 11 to 13 inputs a second | Chance to miss such a fault |
|---|---|---|
| 20,000 (what the green controls use) | about half an hour | about 3 in 10 |
| 260,000 (15 times the average) | 5.5 to 7 hours | about 1 in 5 million |

20,000 inputs show that the setup works. Use 260,000 for a campaign that you rely on. A longer one does not help with the places
under "Not covered". A corpus kept from earlier runs makes the search shorter, since its inputs are replayed first.

## Limits
- **The second reading has no blockchain config.** tycho-vm 0.3.7 cannot parse the current mainnet
  config ("invalid tag"), so its driver runs the TON-TVM directly with a c7 built from the time, the
  balance, the address and a zero seed. It covers the compute phase of code that does not read the
  config (the standard wallets v1–v5 and highload do not). A target whose behaviour depends on the
  config (gas prices, forward fees, config parameters read through CONFIGPARAM) is not covered by the
  second reading; such a slice needs a config-capable second executor first.
- The second reading compares the compute phase only (acceptance, exit code, new data, the action list,
  get-methods); action-phase results come from the reference alone.
- Gas is recorded, not compared.

## What the wallet slices cover, and what they do not
- **Drafts in the controls, signed specs in the release.** In the controls each wallet slice runs with
  `run_fuzz.sh --draft` against a manifest the control writes itself (`spec_lock.sh lock`, unsigned): it validates
  the coupling but never counts. The six signed specs (`locks/wallet-*.sha256`, `locks/highload-v3.sha256`, each with
  its `spec/coupling.pins`) are coupled and closed by the language rehearsal (`tests/lang_rehearsal.sh`).
  The release's evidence run ran it with all six CLOSED.
- **Compared:** outcome (accepted or not), exit code, the action list (kind, mode, message cell hash, in
  order), the action phase's result, the whole stored c4 cell (its hash against the cell the model's state
  serialises to, so trailing bits or references are seen) and the decoded fields, and the get-methods.
- **Generated:** valid and invalid keys, signatures by the stored key over a different cell, wrong seqno /
  subwallet / expiry, malformed heads, bits after the last message, message references without their mode
  byte, send modes 0..3 and above 3 (always with +2 on highload v3 and W5), and internal messages from another
  account (v1 r3, v2 r2, v3 r2, v4 r2, v5 r1).
- **The action phase (v1 r3, v2 r2, v3 r2, v4 r2):** modelled in Lean (`Model.transact`): the sends in order, the
  forward fee of each from the pinned config's msg_forward_prices (param 25), +1, +2, +128. A send without +2
  that does not fit fails the phase with 37, the new c4 is discarded (v4 r2's committed seqno too, verified on
  the pinned emulator), and the same signed message can be replayed (`a1_replay_after_action_failure`; a2–a10 the
  fit rules). Generated: values from 1 nanoton to above the balance and aimed at both sides of the fit boundary,
  a value equal to its forward fee and one less, +128 followed by another send, +2 sends that do not fit. Control
  c110: those classes exercised, and a model that keeps the new c4 on failure, or fails a +2 send, FAILs.
- **Not covered:**
  - three changes of the wallet v3 r2 model that its campaign cannot see (found by changing one rule of the model at a
    time, as `scripts/oracle_mutants.py` does). A wallet that is wrong at one of these places would PASS (none is known to be):
    - a +128 send when the balance is exactly its fee. The generator never leaves exactly that;
    - a +1 send that leaves up to 10^7 nanoton (GAS_MARGIN) too much. The model does not know the gas, so the generator
      keeps that distance from the boundary. This and the +128 place hold for v1 r3, v2 r2 and v4 r2 too: their bindings
      make the sends in the same way, and none of the lists of sends that they can make shows either (12,874,248 for each,
      modes and values that act alike counted once);
    - whether an internal message counts as accepted. No export carries it; the binding writes the value itself;
  - +64 on an external (it takes the compute phase's fees from the value): not modelled. The generators keep every
    send's fit the same whether or not gas is credited (`GAS64` per +64 send, control c110 (f)), and never aim a
    +64 send at its own fee boundary; gas itself, so the model's action phase starts from the deploy value less a
    margin (GAS_MARGIN, 10^7 nanoton) that every generated value clears on the side that decides the outcome;
  - balance, fees and gas: recorded by the reference, never compared;
  - replay after a failure past the accept: an accepted message that then fails (seqno at 2^32 − 1, a
    malformed tail) leaves the state unchanged, so the same signed message is accepted again and pays gas
    again. This is the wallets' design and is stated as a theorem (`replay_after_failure`), not prevented;
  - highload wallet v3's internal path (`internal_transfer` from itself) is not modelled; wallet v4 r2's
    bounced internals cannot be sent by the client; wallet v5 r1's exotic and library cells are not
    generated;
  - the second reading (tycho-vm) is asked externals only, compute phase only, without a blockchain config;
  - the install is host-bound: the venv lock (`requirements.lock`, under `$FV_ROOT/ton`) is not shipped, and the
    FunC 0.2.0 build is pinned by its binary's sha256; the signed coupling pins of the six example specs name the
    reference host's lock (and wallet v4 r2's its FunC build), so another host re-signs them with its own pins;
  - the config profile's `.meta.json` records how the profile was fetched and checked at fetch time (two public API
    services, and two scripts that are not shipped); only the `.boc`'s sha256 is pinned.

