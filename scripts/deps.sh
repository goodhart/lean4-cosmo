#!/bin/bash
# Build GMP, libuv, OpenSSL and CaDiCaL for aarch64 with cosmocc.
set -u
cd "$(dirname "$0")/.."
ROOT=$PWD
export PATH=$ROOT/cosmocc/bin:$PATH
export CC=aarch64-unknown-cosmo-cc CXX=aarch64-unknown-cosmo-c++ AR=aarch64-linux-cosmo-ar RANLIB=aarch64-linux-cosmo-ranlib
P=$ROOT/deps; mkdir -p "$P/lib" "$P/include" build
step() { echo "=== $1 $(date +%T)"; }

if [ ! -f "$P/lib/libgmp.a" ]; then
  step gmp
  mkdir -p build/gmp && tar xf dl/gmp-6.3.0.tar.xz -C build/gmp --strip-components=1
  (cd build/gmp && CC="$CC -std=gnu17" ./configure --host=aarch64-linux-gnu --build=x86_64-linux-gnu --disable-shared --enable-static --prefix="$P" CC_FOR_BUILD=gcc CFLAGS="-O2 -fpatchable-function-entry=0" >c.log 2>&1 && make -j2 >m.log 2>&1 && make install >i.log 2>&1) || { echo GMP FAILED; tail -20 build/gmp/*.log; }
fi
if [ ! -f "$P/lib/libssl.a" ]; then
  step openssl
  [ -d build/openssl ] || git clone -q --depth 1 -b openssl-4.1.1 https://github.com/openssl/openssl build/openssl 2>/dev/null
  (cd build/openssl && ./Configure linux-aarch64 no-shared no-dso no-engine no-tests no-apps no-docs no-afalgeng no-ktls no-async no-secure-memory --prefix="$P" --libdir=lib CC="$CC" AR="$AR" RANLIB="$RANLIB" >c.log 2>&1 && make -j2 build_libs >m.log 2>&1 && make install_dev >i.log 2>&1) || { echo OPENSSL FAILED; tail -5 build/openssl/c.log; grep -E 'error|Error' build/openssl/m.log | head -20; }
fi
step done
ls -la "$P/lib"
