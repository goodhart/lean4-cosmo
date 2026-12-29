def collatz (n : Nat) : Nat := Id.run do
  let mut x := n
  let mut steps := 0
  while x > 1 do
    x := if x % 2 == 0 then x / 2 else 3 * x + 1
    steps := steps + 1
  return steps

/-- A constant that is computed when the plugin is initialized. -/
def smallPrimes : Array Nat :=
  (Array.range 200).filter fun n => n ≥ 2 && (List.range n).all fun d => d < 2 || n % d != 0

/-- Calls back into the runtime: big numbers, strings, closures and tasks. -/
def bigSum (n : Nat) : Nat :=
  let tasks := (List.range 8).map fun i => Task.spawn fun _ => (List.range n).foldl (fun s k => s + (k + i) ^ 40) 0
  tasks.foldl (fun s t => s + t.get) 0

def shout (s : String) : String := s.toUpper ++ "!"
