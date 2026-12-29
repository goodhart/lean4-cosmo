import Init
import Std
open Std
#eval (HashMap.ofList [(1,"a"),(2,"b")])[2]?
#eval 2^200
#eval System.Platform.target
theorem t (a b : Nat) (h : a < b) : a + 1 ≤ b := by omega
example (x y : BitVec 8) : x + y = y + x := by bv_decide
example (x y : Nat) (h : x = y) : y = x := by grind
def fib : Nat → Nat | 0 => 0 | 1 => 1 | n+2 => fib (n+1) + fib n
#eval fib 24
