#!/bin/bash
# Assemble the toolchain folder, laid out like an official release. usage: package.sh [folder]
set -euo pipefail
cd "$(dirname "$0")/.."; . scripts/env.sh
T=${1:-$R/toolchain}; L=$R/build/link; AR=aarch64-linux-cosmo-ar
[ ! -e "$T" ] || { echo "$T already exists"; exit 1; }
mkdir -p "$T"/{bin,include/lean,lib,libexec/leantar}

# from the official release: compiled Lean modules (they do not depend on the platform) and sources
cp "$OFFICIAL"/LICENSE* "$T/"
cp -r "$OFFICIAL/share" "$OFFICIAL/src" "$T/"
rsync -a --exclude '*.a' --exclude '*.so' "$OFFICIAL/lib/lean" "$T/lib/"
cp "$OFFICIAL/bin/leanmake" "$T/bin/"

cp inc/lean/*.h "$T/include/lean/"
cp "$L/lean.ape" "$T/bin/lean"
cp "$L/cadical.ape" "$T/bin/cadical"
for t in lake leanir leanchecker leanexport; do ln -s lean "$T/bin/$t"; done
cp wrappers/* "$T/bin/"
cp dl/leantar/*linux-musl/leantar "$T/libexec/leantar/linux-arm64"
cp dl/leantar/*apple-darwin/leantar "$T/libexec/leantar/macos-arm64"

# symbol libraries for plugins; the others are empty in official releases too
for ext in so dylib; do
  cp "$L/libleanshared.$ext" "$L/libLake_shared.$ext" "$T/lib/lean/"
  for n in Init_shared leanshared_1 leanshared_2 leanshared_3; do : > "$T/lib/lean/lib$n.$ext"; done
done

# static libraries for `lean_exe`
lib() { # <name>, object paths on stdin
  xargs "$AR" rcs "$T/lib/lean/lib$1.a"
}
(cd build/c && for n in Init Std Lean Lake LeanExport; do
  { [ ! -f $n.o ] || echo $n.o; find $n -name '*.o' ! -name '*.tmp.o' ! -path LeanExport/Main.o; } | sort | grep -vx "$([ $n = LeanExport ] && echo LeanExport.o || echo -)" | lib $n; done)
ls build/cpp/runtime_*.o | lib leanrt
ls build/cpp/*.o | grep -v '/runtime_' | lib leancpp
cp deps/lib/{libgmp,libssl,libcrypto,libuv}.a build/cadical/libcadical.a "$T/lib/lean/"

# the C compiler: the arm64 half of cosmocc
G=libexec/gcc/aarch64-linux-cosmo; D=$T/libexec/cosmocc
mkdir -p "$D/bin" "$D/aarch64-linux-cosmo/lib" "$D/libexec/gcc"
cp cosmocc/LICENSE* cosmocc/README.md "$D/"
cp -rL cosmocc/include "$D/"
cp -L cosmocc/aarch64-linux-cosmo/lib/*.{a,o,lds} "$D/aarch64-linux-cosmo/lib/"
cp -rL cosmocc/$G "$D/libexec/gcc/"
for t in ar c++ g++ gcc nm objcopy objdump ranlib strip; do cp -L cosmocc/bin/aarch64-linux-cosmo-$t "$D/bin/"; done
for t in as ld ld.bfd; do
  printf '#!/bin/sh\nexec "${0%%/*}/../%s/%s" "$@"\n' "$G/$(ls cosmocc/$G)" $t > "$D/bin/aarch64-linux-cosmo-$t"
  chmod +x "$D/bin/aarch64-linux-cosmo-$t"
done
cp -L cosmocc/bin/{aarch64-unknown-cosmo-c++,aarch64-unknown-cosmo-cc,ape-aarch64.elf,ape-m1.c,apelink,fixupobj} "$D/bin/"
python3 scripts/check-loader-rules.py "$T/bin"; python3 scripts/check-loader-rules.py "$T/libexec"
du -sh "$T"
