#!/bin/sh
# Test a packaged toolchain on the current system (arm64 Linux or macOS). usage: run.sh <toolchain folder>
# PROJECT=<dir> also builds another Lake project there; TARGET=<target> picks one of its targets.
T=$(cd "$1" && pwd -P) || exit 1
D=$(cd "$(dirname "$0")" && pwd -P)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
export PATH="$T/bin:$PATH"
unset LEAN_CC LEAN_SYSROOT LEAN_PATH
failed=
now() { perl -MTime::HiRes=time -e 'printf "%.2f", time'; }
check() { # <name> <seconds allowed> <command...>
  name=$1 limit=$2; shift 2; s=$(now)
  if perl -e 'alarm shift; exec @ARGV or die "exec: $!\n"' "$limit" "$@" > "$W/log" 2>&1; then r=ok; else r="FAILED ($?)"; failed="$failed [$name]"; fi
  echo "$r: $name, $(perl -e "printf '%.2f', $(now) - $s") s"
  if [ "$r" = ok ]; then tail -4 "$W/log" | sed 's/^/    /'; else tail -40 "$W/log" | sed 's/^/    /'; fi
}
same() { diff "$1" "$2"; }

uname -a
check "first start (macOS compiles the loader)" 120 sh "$T/bin/lean" --version
check "start without a shell" 60 "$T/bin/lean" --version
check "lake" 60 lake --version
cd "$W" || exit 1
check "Init and Std" 120 lean "$D/basic.lean"
lean --run "$D/sys.lean" < /dev/null > sys.out 2>&1
check "tasks, processes, files, locks" 10 diff sys.out "$D/sys.official"
printf 'partial def f (n : Nat) : Nat := f (n+1) + 1\n#eval f 0\n' > so.lean
check "deep recursion is reported" 60 sh -c 'lean so.lean 2>&1 | grep -o "deep recursion was detected"'
cp -r "$D/project" p && cd p || exit 1
check "compile plugins" 300 lake build Demo
check "run plugins in the elaborator" 300 lake build Checks
check "programs" 300 lake build hello interp
check "run a program" 60 sh -c 'lake exe hello a b | tee /dev/stderr | grep -qx "HELLO! 111 42 \[a, b\]"'
check "run a program with an interpreter" 60 sh -c 'lake exe interp | tee /dev/stderr | grep -qx "interp true true"'
check "nothing is rebuilt" 60 lake build --no-build
if [ -n "${PROJECT:-}" ]; then cd "$PROJECT" && check "build $PROJECT" 1800 lake build ${TARGET:-}; fi
echo
if [ -n "$failed" ]; then echo "failed:$failed"; exit 1; fi
echo "all tests passed"
