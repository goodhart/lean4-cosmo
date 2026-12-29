initialize counter : IO.Ref Nat ← IO.mkRef 41

def bump : IO Nat := counter.modifyGet fun n => (n + 1, n + 1)

def failing : IO Unit := throw <| IO.userError "from a plugin"
