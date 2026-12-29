#!/bin/sh
# Run the tests on a Mac and keep the output in mac-results.txt next to this file.
D=$(cd "$(dirname "$0")" && pwd -P)
{ date; sw_vers; sysctl -n machdep.cpu.brand_string hw.memsize; echo "cc: $(xcrun -f cc 2>&1)"
  sh "$D/test/run.sh" "${TOOLCHAIN:-$D/toolchain}"; date; } 2>&1 | tee "$D/mac-results.txt"
