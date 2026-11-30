The wallet's code is not copied here: `fuzz/fv.toml` names the FunC source of ton-blockchain/wallet-contract
at 4111fd9e3313ec17d99ca9b5b1656445b5b49d8f in the read-only source cache (`@cache/...`), compiled unchanged by
the pinned FunC 0.2.0 build (the version the source pins), and pins its code cell hash (feb5ff68…d5c0).

Scope (a known design property, not a finding): a signed message whose sends fail the action phase (a send
without +2 that does not fit the balance) is accepted, pays gas and leaves c4 unchanged, so it can be replayed
until valid_until. Wallet v4 r2 commits the incremented seqno before its sends; the action-phase failure discards it all the same (verified on the pinned emulator). Highload wallet v3 (which ORs +2 into every send) and wallet v5 r1 (which requires +2 on
externals) avoid this by design. The preconditions are owner-signed. The action phase is modelled
(`Model.transact`: the sends in order, forward fees from the pinned config's msg_forward_prices, +1, +2, +128;
result 37 and the new c4 discarded when a send without +2 does not fit), the replay is a proved statement
(`a1_replay_after_action_failure`), and the generator exercises it (class "action phase failed (37)", both
sides of the fit boundary, a +2 send skipped). +16 changes nothing for an external; +64 takes the compute
fees from the value and is not modelled (a +64 send is never aimed at the fee boundary). Gas and balances
themselves are not compared.
