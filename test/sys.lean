def work (i : Nat) : Nat := Id.run do
  let mut s := 0
  for j in [0:100000] do s := s + j*i
  return s
def main : IO Unit := do
  let ts ← (List.range 200).mapM fun i => IO.asTask (prio := .dedicated) (pure (work i))
  let rs ← ts.mapM fun t => IO.ofExcept t.get
  IO.println s!"tasks {rs.foldl (·+·) 0}"
  let out ← IO.Process.output {cmd := "sh", args := #["-c", "echo child; cat; exit 3"]} 
  IO.println s!"proc {out.stdout.trimAscii} {out.exitCode}"
  let c ← IO.Process.spawn {cmd := "cat", stdin := .piped, stdout := .piped}
  let (si, c) ← c.takeStdin
  si.putStr "piped"; si.flush
  IO.FS.writeFile "x1" "data"
  try IO.FS.removeFile "x2" catch _ => pure ()
  IO.FS.rename "x1" "x2"; IO.println (← IO.FS.readFile "x2")
  IO.FS.createDirAll "dd/ee"; IO.println s!"{(← System.FilePath.readDir "dd").size} {(← System.FilePath.isDir "dd")}"
  try discard <| IO.FS.readFile "nope" catch e => IO.println e
  try discard <| IO.Process.output {cmd := "no-such-cmd"} catch e => IO.println e
  IO.println s!"{(← IO.appPath).fileName}"
  let h ← IO.FS.Handle.mk "lk" .write; h.lock
  let h2 ← IO.FS.Handle.mk "lk" .read
  IO.println s!"lock {← h2.tryLock}"
  let t0 ← IO.monoMsNow; IO.sleep 50; IO.println s!"slept {decide ((← IO.monoMsNow) - t0 ≥ 50)}"
  IO.println s!"{(← IO.getRandomBytes 8).size} {decide ((← IO.Process.getPID) > 0)}"
  c.kill; discard c.wait
