import Demo
def main (args : List String) : IO Unit := do
  IO.println s!"{shout "hello"} {collatz 27} {← bump} {args}"
