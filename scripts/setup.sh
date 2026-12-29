#!/bin/bash
# Download cosmocc, Lean's source, the official Linux release and the dependencies, and apply the patches.
# Needs: curl, git, unzip, zstd, patch, python3, a host gcc, make and perl. About 10 GB of disk.
set -eu
cd "$(dirname "$0")/.."; . scripts/env.sh
LEAN=$LEAN_VERSION COMMIT=$LEAN_COMMIT
mkdir -p dl build off inc/lean gen deps/include deps/lib
get() { [ -f "dl/$1" ] || { curl -fsSL --retry 5 --retry-all-errors --connect-timeout 30 -C - -o "dl/$1.part" "$2" && mv "dl/$1.part" "dl/$1"; }; }
clone() { [ -d "$3/.git" ] || git -c advice.detachedHead=false clone -q --depth 1 -b "$2" "$1" "$3"; }
patched() { git -C "$1" apply --reverse --check "$R/patches/$2" 2>/dev/null || git -C "$1" apply "$R/patches/$2"; }

get cosmocc.zip https://cosmo.zip/pub/cosmocc/cosmocc-$COSMOCC_VERSION.zip
[ -d cosmocc/bin ] || unzip -q dl/cosmocc.zip -d cosmocc
lds=cosmocc/aarch64-linux-cosmo/lib/aarch64.lds
grep -q 'with -z separate-code' $lds || patch -s $lds < patches/aarch64.lds.diff

get lean.tar.zst https://github.com/leanprover/lean4/releases/download/v$LEAN/lean-$LEAN-linux.tar.zst
[ -d off/lean-$LEAN-linux ] || zstd -dc dl/lean.tar.zst | tar x -C off
clone https://github.com/leanprover/lean4 v$LEAN lean4
[ "$(git -C lean4 rev-parse HEAD)" = $COMMIT ] || { echo "unexpected Lean commit"; exit 1; }
if [ ! -f lean4/src/library/cosmo_dl.cpp ]; then for p in patches/lean4/*.patch; do git -C lean4 apply "$R/$p"; done; fi

get gmp-6.3.0.tar.xz https://gmplib.org/download/gmp/gmp-6.3.0.tar.xz
get cadical.tgz https://github.com/arminbiere/cadical/archive/refs/tags/rel-3.0.1.tar.gz
[ -d build/cadical/src ] || { mkdir -p build/cadical; tar xf dl/cadical.tgz -C build/cadical --strip-components=1; }
clone https://github.com/libuv/libuv v1.53.0 dl/libuv;                 patched dl/libuv libuv-cosmo.patch
clone https://github.com/microsoft/mimalloc v3.6.1 dl/mimalloc;        patched dl/mimalloc mimalloc-cosmo.patch
clone https://github.com/openssl/openssl openssl-4.1.1 build/openssl;  patched build/openssl openssl-armcap.patch

cp dl/mimalloc/include/mimalloc.h off/lean-$LEAN-linux/include/lean/config.h inc/lean/

# leantar is an upstream Rust program; ship its official binaries
for t in aarch64-unknown-linux-musl aarch64-apple-darwin; do
  get leantar-$t.tar.gz https://github.com/Kha/leangz/releases/download/v0.1.22-pre3/leantar-v0.1.22-pre3-$t.tar.gz
  mkdir -p dl/leantar && tar xf dl/leantar-$t.tar.gz -C dl/leantar
done

# every core module that the release ships, as a path without extension
(cd lean4/src && { find Init Std Lean LeanExport -name '*.lean'; ls Init.lean Std.lean Lean.lean LeanExport.lean LeanIR.lean LeanChecker.lean Leanc.lean; cd lake; find Lake -name '*.lean'; ls Lake.lean LakeMain.lean; }) \
  | sed 's/\.lean$//' | sort | while read -r m; do [ ! -f off/lean-$LEAN-linux/lib/lean/$m.olean ] || echo "$m"; done > gen/modules
echo "setup done: $(wc -l < gen/modules) modules"
