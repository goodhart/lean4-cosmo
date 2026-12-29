# Versions and paths shared by the build scripts. Source it from the repository root.
LEAN_VERSION=4.38.0-rc2
LEAN_COMMIT=f0762daa887268d43a6198ba4c4eed7f8e3ad59b
COSMOCC_VERSION=5.1.0
R=$PWD
OFFICIAL=$R/off/lean-$LEAN_VERSION-linux
JOBS=${JOBS:-$(getconf _NPROCESSORS_ONLN)}
PATH=$R/cosmocc/bin:$PATH
export LEAN_VERSION LEAN_COMMIT COSMOCC_VERSION R OFFICIAL JOBS PATH
