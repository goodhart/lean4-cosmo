#!/bin/bash
# Test the packaged toolchain on macOS (Apple silicon). Results go to mac-results.txt next to this file.
#   TOOLCHAIN=<dir>  toolchain folder (default: ./toolchain)
#   PROJECT=<dir>    optional Lake project to build; TARGET=<target> picks one target
# The first start compiles the small APE loader into $TMPDIR with Apple's `cc`.
D=$(cd "$(dirname "$0")" && pwd); T=${TOOLCHAIN:-$D/toolchain}; OUT=$D/mac-results.txt
export PATH=$T/bin:$PATH
unset LEAN_CC LEAN_SYSROOT LEAN_PATH
lim() { perl -e 'alarm shift; exec @ARGV or die "exec: $!"' "$@"; }
step() { echo; echo "=== $1"; shift; local s=$(perl -MTime::HiRes=time -e 'print time'); "$@" 2>&1 | tail -${LINES_MAX:-25}; local rc=${PIPESTATUS[0]}; echo "--- rc=$rc, $(perl -MTime::HiRes=time -e "printf '%.2f', time-$s") s"; }
{
  date; sw_vers; uname -a; sysctl -n machdep.cpu.brand_string hw.ncpu hw.memsize
  echo "cc: $(xcrun -f cc 2>&1)"; echo "ape: $(command -v ape || echo none)"
  echo "quarantined files: $(xattr -r "$T/bin" "$T/libexec" 2>/dev/null | grep -c quarantine)"
  step "first start (compiles the loader)" lim 120 sh "$T/bin/lean" --version
  step "start 2" lim 60 sh "$T/bin/lean" --version
  step "start 3" lim 60 sh "$T/bin/lean" --version
  step "start without a shell, as elan and editors do" lim 60 "$T/bin/lean" --version
  step "lake" lim 60 sh "$T/bin/lake" --version
  step "Init and Std, interpreter" lim 120 sh "$T/bin/lean" "$D/test/basic.lean"
  cd "$D/test"
  echo; echo "=== system calls (compared with the official build; no diff lines = same)"
  lim 120 sh "$T/bin/lean" --run sys.lean < /dev/null > sys.mac 2>&1; echo "rc=$?"; diff sys.mac sys.official
  if [ -n "${PROJECT:-}" ]; then
    cd "$PROJECT"
    step "lake build in $PROJECT" lim 1800 sh "$T/bin/lake" build ${TARGET:-}
  fi
  echo; echo "finished"; date
} > "$OUT" 2>&1
echo "Done. Results are in $OUT"
