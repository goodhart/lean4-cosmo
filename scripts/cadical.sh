#!/bin/bash
# CaDiCaL: static library for Lean plus the standalone solver
cd "$(dirname "$0")/.."; R=$PWD; export PATH=$R/cosmocc/bin:$PATH; export D=$R/build/cadical; mkdir -p $D/obj
one() { f=$1; o=$D/obj/$(basename $f).o; [ $o -nt $f ] && exit 0; x=; std=-std=c++17; cc=aarch64-unknown-cosmo-c++; case $f in *.c) cc=aarch64-unknown-cosmo-cc; std=-std=gnu17;; *) x="-fexceptions -frtti";; esac
  $cc $std $x -O3 -w -DNDEBUG -DNBUILD -DNCLOSEFROM -mcosmo -fpatchable-function-entry=0 -c $f -o $o 2>$o.err || { echo FAIL $f; grep error $o.err | head -5; }; }
export -f one
ls $D/src/*.cpp $D/src/*.c 2>/dev/null | grep -v mobical | xargs -P2 -I{} bash -c 'one {}'
aarch64-linux-cosmo-ar rcs $D/libcadical.a $(ls $D/obj/*.o | grep -v '/cadical.cpp.o')
aarch64-unknown-cosmo-c++ -fexceptions -frtti $D/obj/cadical.cpp.o $D/libcadical.a -o $D/cadical.elf && ls -la $D/cadical.elf $D/libcadical.a
