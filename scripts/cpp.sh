#!/bin/bash
# Compile Lean's C++ runtime, kernel and library for Cosmopolitan (arm64). Incremental by mtime.
cd "$(dirname "$0")/.."; . scripts/env.sh
S=$R/lean4/src; O=$R/build/cpp; mkdir -p $O $R/build/gen $R/inc/lean
# headers and configured files
cp $S/include/lean/lean.h $S/include/lean/lean_libuv.h $R/inc/lean/
python3 - "$OFFICIAL/include/lean/version.h" $S/version.h.in > $R/inc/lean/version.h.new <<'P'
import re, sys
official, template = (open(p).read() for p in sys.argv[1:])
values = dict(re.findall(r'^#define (\w+) "?(.*?)"?$', official, re.M))
print(re.sub(r'@(\w+)@', lambda m: values[m[1]], template), end='')
P
cmp -s $R/inc/lean/version.h.new $R/inc/lean/version.h || cp $R/inc/lean/version.h.new $R/inc/lean/version.h
echo '#define LEAN_GITHASH "'$LEAN_COMMIT'"' > $R/build/gen/githash.h
sed -e 's/@LEANC_EXTRA_CC_FLAGS@/-fstack-clash-protection -ffp-contract=off/' -e 's/@LEANC_STATIC_LINKER_FLAGS@/-Wl,--start-group -lleancpp -lLean -lStd -lInit -lleanrt -lLake -lLeanExport -lcadical -luv -lssl -lcrypto -lgmp -Wl,--end-group -Wl,--gc-sections/' -e 's/@LEANC_[A-Z_]*@//g' -e 's/@LEAN_EXTRA_LINKER_FLAGS@//g' $S/util/ffi.cpp > $R/build/gen/ffi.cpp
CX="-std=c++20 -O3 -fexceptions -frtti -fpatchable-function-entry=0 -ffp-contract=off -mcosmo -D_GNU_SOURCE -DNDEBUG -DLEAN_MMAP -DLEAN_MULTI_THREAD -DLEAN_BUILD_TYPE=Release -DLEAN_EXPORTING -w -I$S -I$R/build/gen -I$R/inc -I$R/deps/include"
CAD=$R/build/cadical/src
MI="-DMI_SHARED_LIB -DMI_SHARED_LIB_EXPORT -DMI_WIN_NOREDIRECT -DMI_MAX_ALIGN_SIZE=8 -DMI_SECURE=0 -I$R/dl/mimalloc/include -I$R/dl/mimalloc/src"
export CX CAD MI S O R
cc1() {
  f=$1; o=$O/$(echo "$f" | sed -e "s|^$S/||" -e "s|^$R/build/||" | tr / _).o
  [ "$o" -nt "$f" ] && [ -z "$FORCE" ] && exit 0
  extra=; case $f in */runtime/cadical.cpp) extra="-I$CAD -DLEAN_CADICAL";; */mimalloc.cpp) extra="$MI";; esac
  aarch64-unknown-cosmo-c++ $CX $extra -c "$f" -o "$o" 2>"$o.err" || { echo "FAIL $f"; grep -E 'error|Error' "$o.err" | head -8; exit 1; }
}
export -f cc1
{ ls $S/runtime/*.cpp $S/runtime/uv/*.cpp $S/kernel/*.cpp $S/library/*.cpp $S/library/constructions/*.cpp $S/util/*.cpp $S/initialize/init.cpp | grep -v '/util/ffi.cpp'; echo $R/build/gen/ffi.cpp; } | xargs -P"$JOBS" -I{} bash -c 'cc1 {}'
