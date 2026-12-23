/-
FvInitNames — the names the kernel replay adds to its export (v0.4.2) must be the toolchain's own Init constants.

The replay (scripts/spec_stages.sh, spec_replay) exports the accepted companions, kills and equivalence proofs and,
besides them, a fixed list of the harness (REPLAY_ADDED, never taken from the spec): Nat operations that con-leche's
install guard for the certified Nat operations needs in the stream before it accepts one of them (natOpDeps), which
an export from the accepted names alone can lack. Each added name is checked here before the export, against the
Challenge as the replay exports it:

  REPLAY-NAME <name> INIT <module>      the constant is declared in a module whose root is Init, and that module's
                                        .olean was found in the toolchain's library directory and lies, with every
                                        link resolved, inside the toolchain's directory
  REPLAY-NAME <name> NOTINIT <why>      otherwise (no such constant; declared in a module of the spec; a module
                                        named under Init that was read from outside the toolchain)

and a last line "REPLAY-NAMES-DONE <n>". Exit 0 when every name is INIT, 4 otherwise; the gate reads anything but
exit 0 with n INIT lines and the done line as SPEC-REPLAY ERROR.

Run as `lean --run FvInitNames.lean ARGS.json` (ARGS: {"challenge": module, "names": [..]}): elaborated against the
toolchain alone, the Challenge imported at run time (FV_CHALLENGE_PATH) with no initializer run, as FvSpecCheck.
-/
import Lean

open Lean

namespace FvInitNames

structure Args where
  challenge : String
  names : List String
  deriving FromJson

/-- `p` lies below `dir` (path components compared, never a string prefix). -/
def under (dir p : System.FilePath) : Bool :=
  let a := dir.components; let b := p.components; b.length > a.length && b.take a.length == a

/-- The module file `p` is the toolchain's: found under its library directory `lib`, and inside the toolchain's
directory `rootR` with every link resolved (as FvMutCheck's `inToolchain`). -/
def inToolchain (lib rootR p : System.FilePath) : IO Bool := do
  unless under lib p do return false
  return under rootR (← IO.FS.realPath p)

def check (env : Environment) (lib rootR : System.FilePath) (n : Name) : IO String := do
  unless env.contains n do return "NOTINIT no such constant"
  let some i := env.getModuleIdxFor? n | return "NOTINIT declared in no imported module"
  let m := env.header.moduleNames[i.toNat]!
  unless m.getRoot == `Init do return s!"NOTINIT declared in {m}, not a module of Init"
  unless ← inToolchain lib rootR (← findOLean m) do
    return s!"NOTINIT declared in {m}, read from outside the toolchain's library directory"
  return s!"INIT {m}"

def run (path : String) : IO UInt32 := do
  let a : Args ← IO.ofExcept ((Json.parse (← IO.FS.readFile path)).bind fromJson?)
  let sp := ((← IO.getEnv "FV_CHALLENGE_PATH").getD "").splitOn ":" |>.filter (· != "") |>.map System.FilePath.mk
  let some bin := (← IO.appPath).parent | throw <| IO.userError "no toolchain directory"
  let some root := bin.parent | throw <| IO.userError "no toolchain directory"
  initSearchPath root sp
  let env ← importModules #[{ module := a.challenge.toName }] {}
  let rootR ← IO.FS.realPath root
  let lib := root / "lib" / "lean"
  let mut bad := false
  for s in a.names do
    let r ← check env lib rootR s.toName
    if !r.startsWith "INIT " then bad := true
    IO.println s!"REPLAY-NAME {s} {r}"
  IO.println s!"REPLAY-NAMES-DONE {a.names.length}"
  return if bad then 4 else 0

end FvInitNames

def main (args : List String) : IO UInt32 := do
  match args with
  | [p] => FvInitNames.run p
  | _ => IO.eprintln "usage: lean --run FvInitNames.lean ARGS.json"; return 2
