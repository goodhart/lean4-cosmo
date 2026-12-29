#!/bin/bash
# Build libuv for Cosmopolitan (arm64) with the posix-poll backend.
cd "$(dirname "$0")/.."
ROOT=$PWD; export PATH=$ROOT/cosmocc/bin:$PATH
U=$ROOT/dl/libuv; O=$ROOT/build/uv; mkdir -p "$O"
# treat Cosmopolitan as a generic POSIX platform in the public header (idempotent)
grep -q __COSMOPOLITAN__ $U/include/uv/unix.h || sed -i '0,/#elif defined(__CYGWIN__) || \\/s//#elif defined(__CYGWIN__) || \\\n      defined(__COSMOPOLITAN__) || \\/' $U/include/uv/unix.h
cp patches/uv-cosmo.c $U/src/unix/cosmo.c
SRC="fs-poll idna inet random strscpy strtok thread-common threadpool timer uv-common uv-data-getter-setters version"
UNIX="async core dl fs getaddrinfo getnameinfo loop-watcher loop pipe poll process random-devurandom signal stream tcp thread tty udp cosmo bsd-ifaddrs no-fsevents no-proctitle posix-hrtime posix-poll"
fail=0
for f in $SRC; do echo "src/$f"; done > $O/list; for f in $UNIX; do echo "src/unix/$f"; done >> $O/list
while read f; do
  aarch64-unknown-cosmo-cc -mcosmo -O2 -fpatchable-function-entry=0 -D_GNU_SOURCE -w -I$U/include -I$U/src -c $U/$f.c -o $O/$(echo $f | tr / _).o 2>$O/err.txt || { fail=1; echo "FAIL $f"; grep -E 'error' $O/err.txt | head -12; }
done < $O/list
[ $fail = 0 ] || exit 1
aarch64-linux-cosmo-ar rcs $ROOT/deps/lib/libuv.a $O/*.o && cp -r $U/include/uv.h $U/include/uv $ROOT/deps/include/ && ls -la $ROOT/deps/lib/libuv.a
