#!/bin/sh
# run.sh <cosmocc dir>
set -ex
B=$1/bin; uname -a
sh "$B/aarch64-unknown-cosmo-cc" -mcosmo -O2 host.c -o host.elf
sh "$B/apelink" -s -l "$B/ape-aarch64.elf" -M "$B/ape-m1.c" -o host host.elf
if [ "$(uname)" = Darwin ]; then
  sh mkstub.sh host.elf "$B/aarch64-linux-cosmo-nm" macho > stub.s; cat stub.s
  cc -dynamiclib stub.s -o stub.dylib; nm -m stub.dylib
  cc -O2 -ffixed-x28 -dynamiclib -undefined dynamic_lookup plugin.c -o plugin.dylib
  sh ./host ./stub.dylib ./plugin.dylib
  if command -v ld64.lld; then clang -c stub.s -o stub.o; ld64.lld -arch arm64 -platform_version macos 13.0 13.0 -dylib stub.o -o stub2.dylib; sh ./host ./stub2.dylib ./plugin.dylib; fi
else
  sh mkstub.sh host.elf "$B/aarch64-linux-cosmo-nm" elf > stub.s; cat stub.s
  cc -shared -nostdlib stub.s -o stub.so
  cc -O2 -fPIC -shared plugin.c -o plugin.so
  sh ./host ./stub.so ./plugin.so
fi
