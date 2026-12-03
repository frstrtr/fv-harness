/-
FvFalsify: falsify before prove (v0.4.0 method (c)). `#fv_falsify NAME` looks for a counterexample to the statement
of constant NAME by evaluating it on samples, and confirms any counterexample in the kernel.

Supported statements: `∀ (x₁ : T₁) … (h₁ : P₁) …, Q`, where every data binder has a sampleable type (Nat, Int,
Bool, UInt8/16/32/64) and every hypothesis and the conclusion are decidable once the data binders are fixed.
Anything else is reported as "not checked".

Samples: boundary values first (0, 1, 2, 2^k ± 1 up to 2^64, each width's max), then `seed`-ed pseudo-random values,
over at most `budget` assignments.
For a sample where the conclusion is false, a proof of `¬ T` (T the constant's type) is built from `decide`
proofs of the hypotheses and of the negated conclusion at the sample, and added as `NAME.fv_refuted`; the line
`FV-FALSIFY CANDIDATE <name> <sample>` is printed. The kernel checks that declaration, possibly after this command
returns: prover/falsify.sh counts a refutation only when the whole Lean run exits 0 with no error, never on the line
alone. Other lines: `FV-FALSIFY NOT-REFUTED <name> <n> samples`, `FV-FALSIFY NOT-CHECKED <name> <reason>`,
`FV-FALSIFY UNCONFIRMED <name> <sample> <error>` (the declaration was refused before the kernel).
-/
import Lean
open Lean Meta Elab Command

namespace FvFalsify

def natBoundary : List Nat :=
  [0, 1, 2, 3] ++ ((List.range 64).filterMap fun k =>
    if k ∈ [3, 4, 7, 8, 15, 16, 31, 32, 63] then some (2 ^ k) else none).flatMap (fun p => [p - 1, p, p + 1])
    ++ [2 ^ 64 - 1, 2 ^ 64, 2 ^ 64 + 1]

/-- A 64-bit linear congruential generator (Knuth's MMIX constants). -/
def lcg (s : UInt64) : UInt64 := s * 6364136223846793005 + 1442695040888963407

def randoms (seed : UInt64) (n : Nat) : List Nat := Id.run do
  let mut s := seed; let mut out := #[]
  for _ in [0:n] do
    s := lcg s
    -- spread over small and large magnitudes
    out := out.push ((s >>> 33).toNat % (2 ^ ((s.toNat % 64) + 1)))
  return out.toList

/-- Candidate values of a binder type, or none if the type is not sampleable. -/
def candidates (ty : Expr) (seed : UInt64) (nrand : Nat) : MetaM (Option (List Expr)) := do
  let ty ← whnfR ty
  let nats := (natBoundary ++ randoms seed nrand).eraseDups
  let withMax (m : Nat) := (nats.filter (· ≤ m) ++ [m]).eraseDups
  if ty.isConstOf ``Nat then return some (nats.map mkNatLit)
  if ty.isConstOf ``Bool then return some [mkConst ``false, mkConst ``true]
  if ty.isConstOf ``Int then
    return some ((nats.take 40).flatMap fun n => [toExpr (Int.ofNat n), toExpr (-(Int.ofNat n))])
  if ty.isConstOf ``UInt8 then return some ((withMax (2 ^ 8 - 1)).map fun n => toExpr (UInt8.ofNat n))
  if ty.isConstOf ``UInt16 then return some ((withMax (2 ^ 16 - 1)).map fun n => toExpr (UInt16.ofNat n))
  if ty.isConstOf ``UInt32 then return some ((withMax (2 ^ 32 - 1)).map fun n => toExpr (UInt32.ofNat n))
  if ty.isConstOf ``UInt64 then return some ((withMax (2 ^ 64 - 1)).map fun n => toExpr (UInt64.ofNat n))
  return none

/-- Evaluate a closed decidable proposition, or none if no `Decidable` instance is found. -/
def evalProp (p : Expr) : MetaM (Option Bool) := do
  let some inst ← (synthInstance? (mkApp (mkConst ``Decidable) p)) | return none
  let e := mkApp2 (mkConst ``Decidable.decide) p inst
  try
    let v ← unsafe evalExpr Bool (mkConst ``Bool) e
    return some v
  catch _ => return none

/-- The assignments to try: index tuples into the candidate lists, the diagonal first (every binder at its i-th
boundary value), then pseudo-random tuples, `budget` at most. -/
def assignments (lens : List Nat) (seed : UInt64) (budget : Nat) : List (List Nat) := Id.run do
  let maxLen := lens.foldl max 0
  let mut out : Array (List Nat) := #[]
  for i in [0:maxLen] do
    if out.size ≥ budget then break
    out := out.push (lens.map fun l => min i (l - 1))
  let mut s := seed
  while out.size < budget do
    let mut t := #[]
    for l in lens do
      s := lcg s
      t := t.push ((s >>> 17).toNat % l)
    out := out.push t.toList
  return out.toList

def say (s : String) : MetaM Unit := IO.println s

/-- Look for a counterexample to the statement of `name`. `force` (a list of indices into the candidates, from the
test hook `FV_TEST_HOOK_FALSIFY_LIE`) skips the evaluation and claims that assignment, so that only the kernel
decides. -/
def falsify (name : Name) (seed : UInt64) (nrand budget : Nat) (force : Option (List Nat)) : MetaM Unit := do
  let info ← getConstInfo name
  let T := info.type
  forallTelescope T fun xs body => do
    let mut data : Array (Expr × List Expr) := #[]
    let mut hyps : Array Expr := #[]
    for x in xs do
      let ty ← inferType x
      if ← isProp ty then
        if ty.hasAnyFVar (fun f => hyps.any (·.fvarId! == f)) then
          return (← say s!"FV-FALSIFY NOT-CHECKED {name} a hypothesis depends on another hypothesis")
        hyps := hyps.push x
      else
        if ty.hasFVar then return (← say s!"FV-FALSIFY NOT-CHECKED {name} a binder type depends on another binder")
        let some cs ← candidates ty seed nrand | return (← say s!"FV-FALSIFY NOT-CHECKED {name} binder type {← ppExpr ty} is not sampleable")
        data := data.push (x, cs)
    unless ← isProp body do return (← say s!"FV-FALSIFY NOT-CHECKED {name} the statement is not a proposition")
    if body.hasAnyFVar (fun f => hyps.any (·.fvarId! == f)) then
      return (← say s!"FV-FALSIFY NOT-CHECKED {name} the conclusion depends on a hypothesis proof")
    let dvars := data.map (·.1)
    -- a forced tuple names one index per sampled binder (missing ones are 0)
    let tuples := match force with
      | some f => [(List.range data.size).map fun i => f.getD i 0]
      | none => assignments (data.toList.map fun (d : Expr × List Expr) => d.2.length) seed budget
    let mut tried := 0
    for tup in tuples do
      let vals := (data.toList.zip tup).map fun (d : (Expr × List Expr) × Nat) => d.1.2[min d.2 (d.1.2.length - 1)]!
      let inst (e : Expr) := e.replaceFVars dvars vals.toArray
      -- every hypothesis must hold at the sample, or the sample says nothing
      let mut holds := true
      if force.isNone then
        for h in hyps do
          match ← evalProp (inst (← inferType h)) with
          | none => return (← say s!"FV-FALSIFY NOT-CHECKED {name} a hypothesis is not decidable")
          | some false => holds := false; break
          | some true => pure ()
      unless holds do continue
      tried := tried + 1
      let bad ← if force.isSome then pure (some false) else evalProp (inst body)
      match bad with
      | none => return (← say s!"FV-FALSIFY NOT-CHECKED {name} the conclusion is not decidable")
      | some true => continue
      | some false =>
        let sample := ", ".intercalate (← vals.mapM fun v => do return toString (← ppExpr v))
        -- the kernel decides: a proof of ¬ T from decide proofs at the sample
        try
          let hName ← mkFreshUserName `h
          let args ← xs.mapM fun x => do
            match dvars.findIdx? (· == x) with
            | some i => pure vals[i]!
            | none => mkDecideProof (inst (← inferType x))
          let notBody ← mkDecideProof (mkNot (inst body))
          let value ← withLocalDeclD hName T fun h => do
            mkLambdaFVars #[h] (mkApp notBody (mkAppN h args))
          addDecl (Declaration.thmDecl { name := name ++ `fv_refuted, levelParams := info.levelParams,
                                         type := mkNot T, value })
          return (← say s!"FV-FALSIFY CANDIDATE {name} {sample}")
        catch e =>
          return (← say s!"FV-FALSIFY UNCONFIRMED {name} {sample} {(← e.toMessageData.toString).take 200}")
    say s!"FV-FALSIFY NOT-REFUTED {name} {tried} samples"

end FvFalsify

open FvFalsify in
/-- `#fv_falsify NAME` with seed 1, 64 random values per binder, 4096 assignments at most. The environment variables
FV_FALSIFY_SEED, FV_FALSIFY_BUDGET and the test hook FV_TEST_HOOK_FALSIFY_LIE (comma-separated indices) override. -/
elab "#fv_falsify " id:ident : command => do
  let name ← liftCoreM <| realizeGlobalConstNoOverloadWithInfo id
  let seed := ((← IO.getEnv "FV_FALSIFY_SEED").bind String.toNat?).getD 1
  let budget := ((← IO.getEnv "FV_FALSIFY_BUDGET").bind String.toNat?).getD 4096
  let force := (← IO.getEnv "FV_TEST_HOOK_FALSIFY_LIE").map fun s => (s.splitOn ",").filterMap String.toNat?
  liftTermElabM <| falsify name (UInt64.ofNat seed) 64 budget force
