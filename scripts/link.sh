#!/bin/bash
# Link everything into one arm64 executable and wrap it as an APE. usage: link.sh <outdir>
set -e
cd "$(dirname "$0")/.."; R=$PWD; B=$R/cosmocc/bin; export PATH=$B:$PATH
OUT=${1:-$R/build/link}; C=${C:-$R/build/c}; mkdir -p $OUT
# archive member lists
(cd $C; find . -name '*.o' ! -name '*.tmp.o' | sed 's|^\./||' | sort) > $OUT/all
grep -vE '^(Lake|LakeMain|LeanChecker|LeanExport|LeanIR|Leanc)(/|\.o)' $OUT/all | sed "s|^|$C/|" > $OUT/core.objs
grep -E '^(Lake|LeanExport)(/|\.o)|^(LakeMain|LeanChecker|LeanIR)\.o' $OUT/all | sed "s|^|$C/|" > $OUT/lake.objs
{ cat $OUT/core.objs; ls $R/build/cpp/*.o; ls $R/build/uv/*.o; echo $R/deps/lib/libgmp.a; } > $OUT/coretab.list
python3 scripts/mksymtab.py $B/aarch64-linux-cosmo-nm $OUT/symtab.S $R/cosmocc/aarch64-linux-cosmo/lib/libcosmo.a patches/libc-names.txt $OUT/coretab.list $OUT/lake.objs
aarch64-linux-cosmo-as $OUT/symtab.S -o $OUT/symtab.o
aarch64-unknown-cosmo-c++ -O2 -fpatchable-function-entry=0 -c patches/multicall.cpp -o $OUT/multicall.o
{ echo $OUT/multicall.o; echo $OUT/symtab.o; cat $OUT/core.objs $OUT/lake.objs; ls $R/build/cpp/*.o; } > $OUT/rsp
aarch64-unknown-cosmo-c++ -fexceptions -frtti -Wl,--no-gc-sections -Wl,-z,separate-code $LDX @$OUT/rsp -L$R/deps/lib -L$R/build/cadical -lcadical -luv -lssl -lcrypto -lgmp -o $OUT/lean.elf
aarch64-linux-cosmo-readelf -lW $OUT/lean.elf | grep -E 'LOAD|TLS'
apelink -s -l $B/ape-aarch64.elf -M $B/ape-m1.c -o $OUT/lean.ape $OUT/lean.elf
ls -la $OUT/lean.elf $OUT/lean.ape
