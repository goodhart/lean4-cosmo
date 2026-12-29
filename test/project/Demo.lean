import Demo.Basic
import Demo.State

/-- Uses another plugin's code and data. -/
def countDivisors (n : Nat) : Nat :=
  (smallPrimes.filter (n % · == 0)).size + collatz n
