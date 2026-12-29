#!/bin/bash
# Compile Lean's C++ runtime, kernel and library for Cosmopolitan (arm64). Incremental by mtime.
cd "$(dirname "$0")/.."; R=$PWD; export PATH=$R/cosmocc/bin:$PATH
S=$R/lean4/src; O=$R/build/cpp; mkdir -p $O $R/build/gen $R/inc/lean
# headers and configured files
cp $S/include/lean/lean.h $S/include/lean/lean_libuv.h $R/inc/lean/
sed 's/^#define LEAN_PLATFORM_TARGET.*/#define LEAN_PLATFORM_TARGET "aarch64-unknown-cosmo"/' off/lean-4.38.0-rc2-linux/include/lean/version.h > $R/inc/lean/version.h.new
cmp -s $R/inc/lean/version.h.new $R/inc/lean/version.h || cp $R/inc/lean/version.h.new $R/inc/lean/version.h
echo '#define LEAN_GITHASH "f0762daa887268d43a6198ba4c4eed7f8e3ad59b"' > $R/build/gen/githash.h
sed -e 's/@LEANC_EXTRA_CC_FLAGS@/-fstack-clash-protection -ffp-contract=off/' -e 's/@LEANC_STATIC_LINKER_FLAGS@/-Wl,--start-group -lleancpp -lLean -lStd -lInit -lleanrt -lLake -lLeanExport -lcadical -luv -lssl -lcrypto -lgmp -Wl,--end-group -Wl,--gc-sections/' -e 's/@LEANC_[A-Z_]*@//g' -e 's/@LEAN_EXTRA_LINKER_FLAGS@//g' $S/util/ffi.cpp > $R/build/gen/ffi.cpp
CX="-std=c++20 -O3 -fexceptions -frtti -fpatchable-function-entry=0 -ffp-contract=off -mcosmo -D_GNU_SOURCE -DNDEBUG -DLEAN_MMAP -DLEAN_MULTI_THREAD -DLEAN_BUILD_TYPE=Release -DLEAN_EXPORTING -w -I$S -I$R/build/gen -I$R/inc -I$R/deps/include"
CAD=$R/build/cadical/src
MI="-DMI_SHARED_LIB -DMI_SHARED_LIB_EXPORT -DMI_WIN_NOREDIRECT -DMI_MAX_ALIGN_SIZE=8 -DMI_SECURE=0 -I$R/dl/mimalloc/include -I$R/dl/mimalloc/src"
export CX CAD MI S O R
cc1() {
  f=$1; o=$O/$(echo "$f" | sed -e "s|^$S/||" -e "s|^$R/build/||" | tr / _).o
  [ "$o" -nt "$f" ] && [ -z "$FORCE" ] && exit 0
  extra=; case $f in */runtime/cadical.cpp) extra="-I$CAD -DLEAN_CADICAL";; */mimalloc.cpp) extra="$MI";; esac
  aarch64-unknown-cosmo-c++ $CX $extra -c "$f" -o "$o" 2>"$o.err" || { echo "FAIL $f"; grep -E 'error|Error' "$o.err" | head -8; }
}
export -f cc1
{ ls $S/runtime/*.cpp $S/runtime/uv/*.cpp $S/kernel/*.cpp $S/library/*.cpp $S/library/constructions/*.cpp $S/util/*.cpp $S/initialize/init.cpp | grep -v '/util/ffi.cpp'; echo $R/build/gen/ffi.cpp; } | xargs -P${J:-2} -I{} bash -c 'cc1 {}'
