#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# Sprint 0 unified clean: remove build outputs this checkout produced. Never touches the
# git tree, the workspace .tools toolchain, or work/ (staged firmware roots) unless asked.
#   scripts/clean.sh          build/ (android, host, apk, gpu, logs, java-classes)
#   scripts/clean.sh --all    build/ and work/ (staged firmware, ~tens of GB)
#   scripts/clean.sh --logs   build/logs only
set -e
cd "$(dirname "$0")/.."
MODE="${1:-build}"
case "$MODE" in
  build) rm -rf build; echo "clean: removed build/" ;;
  --all) rm -rf build work; echo "clean: removed build/ and work/" ;;
  --logs) rm -rf build/logs; echo "clean: removed build/logs/" ;;
  *) echo "usage: scripts/clean.sh [--all|--logs]" >&2; exit 2 ;;
esac
