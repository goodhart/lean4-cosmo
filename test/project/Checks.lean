import Demo

/-! These run the plugins while the file is elaborated. -/

set_option trustEvalAsAxioms true in
theorem collatz27 : collatz 27 = 111 := by native_decide
set_option trustEvalAsAxioms true in
theorem divisors : countDivisors 30 = 21 := by native_decide

#guard smallPrimes.size == 46
#guard bigSum 200 == (List.range 8).foldl (fun s i => (List.range 200).foldl (fun s k => s + (k + i) ^ 40) s) 0
#guard shout "plugin" == "PLUGIN!"

/-- info: 42 -/
#guard_msgs in #eval bump

/-- error: from a plugin -/
#guard_msgs in #eval failing

/-- Fast only in native code: about 10 million steps. -/
def slowSum : Nat := (List.range 80000).foldl (fun s n => s + collatz n) 0
#guard slowSum == 8419699
