#!/bin/bash
# genone.sh <module path relative to its source root, no extension>, e.g. Lean/Meta/Basic
# Re-elaborates one core module with ${LEAN_BIN} and writes C and .olean files under $GEN.
R=$(cd "$(dirname "$0")/.." && pwd)
GEN=${GEN:-$R/gen/x86}
SRC=$R/lean4/src
LEAN_BIN=${LEAN_BIN:-$R/off/lean-4.38.0-rc2-linux/bin/lean}
m=$1
case $m in Lake|Lake/*|LakeMain) root=$SRC/lake;; *) root=$SRC;; esac
f=$root/$m.lean
[ -f "$GEN/c/$m.c" ] && exit 0
mkdir -p "$GEN/c/$(dirname "$m")" "$GEN/o/$(dirname "$m")" "$GEN/log"
name=${m//\//.}
tag=${m//\//_}
ismod=false; [ -f "$R/off/lean-4.38.0-rc2-linux/lib/lean/$m.ir" ] && ismod=true
printf '{"name":"%s","isModule":%s,"importArts":{},"dynlibs":[],"plugins":[],"options":{"linter.coreInternal":true}}' "$name" $ismod > "$GEN/o/$m.setup.json"
args=(-o "$GEN/o/$m.olean" -i "$GEN/o/$m.ilean" -c "$GEN/c/$m.c.tmp" --setup "$GEN/o/$m.setup.json" -Dinterpreter.prefer_native=false -Dpp.rawOnError=true)
[ $ismod = true ] && args+=(-b /dev/null)
[ $ismod = true ] && unset 'args[-1]' 'args[-1]'
if "$LEAN_BIN" "$f" "${args[@]}" > "$GEN/log/$tag.log" 2>&1; then
  mv "$GEN/c/$m.c.tmp" "$GEN/c/$m.c"
else
  echo "FAIL $m"; tail -5 "$GEN/log/$tag.log"
fi
