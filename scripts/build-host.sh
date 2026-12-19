#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# Sprint 0 unified build: the host-side tools for THIS machine — tools/fwprep as a native
# binary (build/host/fwprep: the cache and registry tools). Needs a host C compiler (cgo).
# On Windows there is none: use the Linux container path in docs/next/BUILD_MATRIX.md §6.
#   scripts/build-host.sh
set -e
cd "$(dirname "$0")/.."
. scripts/next-win-env.sh
if [ "$IDROID_ON_WINDOWS" = 1 ]; then
  echo "build-host.sh: fwprep host build needs a C compiler for cgo; Windows has none in this workspace." >&2
  echo "  Use the Linux container: docs/next/BUILD_MATRIX.md §6. Android fwprep works on Windows (build-firmware-tools.sh android)." >&2
  exit 1
fi
sh scripts/build-fwprep.sh host
ls -l build/host/fwprep
