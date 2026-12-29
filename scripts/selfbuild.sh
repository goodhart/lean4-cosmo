#!/bin/bash
# Milestone 3: re-elaborate core modules with the Cosmopolitan lean and compare each output with the
# official release. Each output is deleted after comparison. Resumable.
R=$(cd "$(dirname "$0")/.." && pwd); TC=${TC:?set TC to the packaged toolchain}; W=${W:-$R/build/self}; mkdir -p $W/tmp; export TC W R
[ -f $R/gen/c.sha ] || (cd $R/gen/core/c && find . -name '*.c' | sed 's|^\./||' | sort | xargs sha256sum) > $R/gen/c.sha
one() {
  m=$1; tag=${m//\//.}
  [ -f "$W/done/$tag" ] && exit 0
  case $m in Lake|Lake/*|LakeMain) f=$TC/src/lean/lake/$m.lean;; *) f=$TC/src/lean/$m.lean;; esac
  d=$W/tmp/$tag; mkdir -p $d
  mod=false; [ -f "$TC/lib/lean/$m.ir" ] && mod=true
  printf '{"name":"%s","isModule":%s,"importArts":{},"dynlibs":[],"plugins":[],"options":{"linter.coreInternal":true}}' "$tag" $mod > $d/setup.json
  b=${m##*/}
  if $TC/bin/lean "$f" -o $d/$b.olean -i $d/$b.ilean -c $d/$b.c --setup $d/setup.json -Dinterpreter.prefer_native=false -Dpp.rawOnError=true > $d/log 2>&1; then
    r=ok; rm $d/log $d/setup.json
    for g in $d/*; do
      case $g in
        *.c) h=$(sha256sum < $g | cut -c1-64); grep -q "^$h  $m.c\$" $R/gen/c.sha || r="$r DIFF:c";;
        *) cmp -s $g $TC/lib/lean/${m%$b}${g##*/} || r="$r DIFF:${g##*/}";;
      esac
      n=$((n+1))
    done
    r="$r n=$n"
  else r="FAIL $(tail -3 $d/log | tr '\n' ' ' | cut -c1-300)"; fi
  rm -rf $d; mkdir -p $W/done; echo "$r" > $W/done/$tag
}
export -f one
timeout ${T:-165} xargs -P4 -I{} bash -c 'one {}' < $R/gen/modules
echo "done: $(ls $W/done | wc -l) / $(wc -l < $R/gen/modules)"; cat $W/done/* | sed 's/ n=.*//' | cut -c1-120 | sort | uniq -c | sort -rn | head
