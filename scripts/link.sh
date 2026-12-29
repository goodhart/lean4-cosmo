#!/bin/bash
# Link everything into one arm64 executable, wrap it as an APE, and generate the symbol libraries for plugins.
# usage: link.sh [out dir]
set -euo pipefail
cd "$(dirname "$0")/.."; . scripts/env.sh
B=$R/cosmocc/bin; OUT=${1:-$R/build/link}; C=$R/build/c; mkdir -p "$OUT"
tools='LakeMain|LeanChecker|LeanExport|LeanIR'
find "$C" -name '*.o' ! -name '*.tmp.o' | sort > "$OUT/all"
grep -E "^$C/((Lake|LeanExport)/|(Lake|$tools)\.o)" "$OUT/all" > "$OUT/lake.objs"
grep -vxFf "$OUT/lake.objs" "$OUT/all" > "$OUT/lean.objs"
{ cat "$OUT/lean.objs"; ls "$R"/build/cpp/*.o "$R"/build/uv/*.o; echo "$R/deps/lib/libgmp.a"; } > "$OUT/core.objs"
python3 scripts/mksymtab.py table "$B/aarch64-linux-cosmo-nm" "$B/aarch64-linux-cosmo-readelf" "$OUT" "$OUT/core.objs" "$OUT/lake.objs"
aarch64-linux-cosmo-as "$OUT/symtab.S" -o "$OUT/symtab.o"
aarch64-unknown-cosmo-c++ -O2 -fpatchable-function-entry=0 -c patches/multicall.cpp -o "$OUT/multicall.o"
{ echo "$OUT/multicall.o"; echo "$OUT/symtab.o"; cat "$OUT/lean.objs" "$OUT/lake.objs"; ls "$R"/build/cpp/*.o; } > "$OUT/rsp"
aarch64-unknown-cosmo-c++ -fexceptions -frtti -Wl,--no-gc-sections -Wl,-z,separate-code @"$OUT/rsp" \
  -L"$R/deps/lib" -L"$R/build/cadical" -lcadical -luv -lssl -lcrypto -lgmp -o "$OUT/lean.elf"
apelink -s -l "$B/ape-aarch64.elf" -M "$B/ape-m1.c" -o "$OUT/lean.ape" "$OUT/lean.elf"
apelink -s -l "$B/ape-aarch64.elf" -M "$B/ape-m1.c" -o "$OUT/cadical.ape" "$R/build/cadical/cadical.elf"

stub() { # <library name> <names> <table>
  python3 scripts/mksymtab.py stub "$B/aarch64-linux-cosmo-nm" "$OUT/lean.elf" "$OUT/$2.names" "$3" "$1" elf > "$OUT/$1.elf.s"
  aarch64-linux-cosmo-as "$OUT/$1.elf.s" -o "$OUT/$1.elf.o"
  aarch64-linux-cosmo-ld -s -shared -soname "$1.so" -z max-page-size=65536 "$OUT/$1.elf.o" -o "$OUT/$1.so"
  python3 scripts/mksymtab.py stub "$B/aarch64-linux-cosmo-nm" "$OUT/lean.elf" "$OUT/$2.names" "$3" "$1" macho > "$OUT/$1.macho.s"
  clang -target arm64-apple-macos13 -c "$OUT/$1.macho.s" -o "$OUT/$1.macho.o"
  "${LD64:-$(command -v ld64.lld || ls /usr/bin/ld64.lld-* | tail -1)}" -arch arm64 -platform_version macos 13.0 13.0 -dylib \
    -install_name "@rpath/$1.dylib" "$OUT/$1.macho.o" -o "$OUT/$1.dylib"
}
stub libleanshared core lean_cosmo_symtab
stub libLake_shared lake lean_cosmo_symtab_lake
ls -la "$OUT"/*.ape "$OUT"/*.so "$OUT"/*.dylib
