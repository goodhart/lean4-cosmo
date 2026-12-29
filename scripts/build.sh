#!/bin/bash
# Build and package everything. Each step skips work that is already done.
set -euo pipefail
cd "$(dirname "$0")/.."; . scripts/env.sh
step() { echo "=== $(date +%T) $*"; "$@"; }
step scripts/setup.sh
step scripts/deps.sh
step scripts/uv.sh
step scripts/cadical.sh
step scripts/cpp.sh
echo "=== $(date +%T) generate C"; xargs -P"$JOBS" -I{} scripts/genone.sh {} < gen/modules
step scripts/cc.sh
step scripts/link.sh
step scripts/package.sh "$@"
