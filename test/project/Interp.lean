import Lean
open Lean
def main : IO Unit := do
  initSearchPath (← findSysroot)
  let env ← importModules #[{ module := `Init }] {}
  let (e, _) ← (Core.CoreM.toIO · { fileName := "", fileMap := default } { env }) do
    return (← getEnv).contains ``Nat.add_comm
  IO.println s!"interp {e} {System.Platform.isOSX || System.Platform.isLinux}"
