#!/bin/bash
# Compile the generated C of all core modules (skips objects that are already newer than the C).
cd "$(dirname "$0")/.."; . scripts/env.sh
GEN=${GEN:-$R/gen/core/c}; OUT=${OUT:-$R/build/c}; OPT=${OPT:--O2}
export R GEN OUT OPT
one() {
  m=$1; f=$GEN/$m.c; o=$OUT/$m.o
  [ -f "$f" ] || exit 0
  [ "$o" -nt "$f" ] && exit 0
  mkdir -p "$(dirname "$o")"
  d=; case $m in
    LakeMain) d="-Dmain=lake_tool_main -D_lean_main=_lean_main_lake -Drun_main=_run_main_lake";;
    LeanIR) d="-Dmain=leanir_tool_main -D_lean_main=_lean_main_leanir -Drun_main=_run_main_leanir -Dlean_initialize=lean_initialize_minimal";;
    LeanChecker) d="-Dmain=leanchecker_tool_main -D_lean_main=_lean_main_leanchecker -Drun_main=_run_main_leanchecker";;
    LeanExport) d="-Dmain=leanexport_tool_main -D_lean_main=_lean_main_leanexport -Drun_main=_run_main_leanexport";;
    LeanExport/Main) d="-Dmain=leanexport_tool_main -D_lean_main=_lean_main_leanexport -Drun_main=_run_main_leanexport";;
    Leanc) exit 0;;
  esac
  aarch64-unknown-cosmo-cc $OPT -DNDEBUG -w -ffp-contract=off -fstack-clash-protection -fpatchable-function-entry=0 \
    -fasynchronous-unwind-tables $d -I$R/inc -c "$f" -o "$o.tmp.o" 2>"$o.err" && \
  { case $m in LakeMain|LeanIR|LeanChecker|LeanExport|LeanExport/Main)
      # several tools define `main` helpers under the same names; keep only what others link against
      aarch64-linux-cosmo-objcopy -w --keep-global-symbol='*_tool_main' --keep-global-symbol='*initialize_*' "$o.tmp.o";; esac; } && mv "$o.tmp.o" "$o" || { echo "FAIL $m"; head -5 "$o.err"; exit 1; }
}
export -f one
xargs -P"$JOBS" -I{} bash -c 'one {}' < "${LIST:-$R/gen/modules}"
