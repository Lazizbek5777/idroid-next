#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# Sprint 0: check (and on a fresh Linux/macOS machine install) the host toolchain.
#   scripts/setup-dev.sh            check only (default)
#   scripts/setup-dev.sh --check    same as default
#   scripts/setup-dev.sh --install  install missing pieces (apt on Debian/Ubuntu, brew on macOS);
#                                   Windows: only checks, the toolchain is installed by hand or
#                                   by scripts/next-win-env.sh (see docs/next/BUILD_MATRIX.md)
# Exit 1 if anything required is still missing. Required: git, python3, go >= 1.26, cmake,
# ninja, JDK 17+ (javac), zip, unzip, Android SDK (platform 37, build-tools, NDK 29), adb
# (optional: device tests).
set -e
cd "$(dirname "$0")/.."
. scripts/next-win-env.sh

MODE="${1:---check}"
case "$MODE" in --check|--install) ;; *) echo "usage: scripts/setup-dev.sh [--check|--install]" >&2; exit 2 ;; esac

MISSING=0
need() { # need NAME CMD
  if command -v "$2" >/dev/null 2>&1; then echo "  ok      $1"; else echo "  MISSING $1 ($2)"; MISSING=$((MISSING+1)); fi
}
need git git
need python3 python3
need cmake cmake
need ninja ninja
need javac javac
need java java
need zip zip
need unzip unzip
need adb adb

GO_OK=0
if command -v go >/dev/null 2>&1; then
  GV="$(go version | sed -n 's/.*go\([0-9][0-9]*\.[0-9]*\).*/\1/p')"
  GM="$(printf '%s\n' "$GV" | awk -F. '{print $1*100+$2}')"
  if [ "$GM" -ge 126 ]; then GO_OK=1; echo "  ok      go $GV"; else echo "  MISSING go >= 1.26 (have $GV)"; MISSING=$((MISSING+1)); fi
else
  echo "  MISSING go (>= 1.26)"; MISSING=$((MISSING+1))
fi

if [ -n "${ANDROID_HOME:-}" ] && [ -d "$ANDROID_HOME" ]; then echo "  ok      ANDROID_HOME=$ANDROID_HOME"; else echo "  MISSING ANDROID_HOME"; MISSING=$((MISSING+1)); fi
if [ -n "${ANDROID_NDK:-}" ] && [ -d "$ANDROID_NDK" ]; then
  NV="$(sed -n 's/^Pkg\.Revision *= *//p' "$ANDROID_NDK/source.properties" 2>/dev/null || echo '?')"
  echo "  ok      ANDROID_NDK=$ANDROID_NDK (r$NV)"
else
  echo "  MISSING ANDROID_NDK"; MISSING=$((MISSING+1))
fi
if [ -n "${ANDROID_HOME:-}" ] && { [ -f "$ANDROID_HOME/platforms/android-37.0/android.jar" ] || [ -f "$ANDROID_HOME/platforms/android-37/android.jar" ]; }; then
  echo "  ok      platform android-37"
else
  echo "  MISSING Android SDK platform 37 (build-apk.sh needs its android.jar)"; MISSING=$((MISSING+1))
fi
if [ "$IDROID_ON_WINDOWS" = 1 ] && [ -n "${ANDROID_HOME:-}" ] && [ -d "$ANDROID_HOME/build-tools" ]; then
  # build-apk.sh calls d8.bat and apksigner.bat; on Windows their wrapper needs cmd.exe, and
  # build-apk.sh runs them through scripts/next-win-env.sh (idroid_bat). Nothing to install;
  # this line only records that the SDK's build-tools are present for the check.
  BT="$(ls "$ANDROID_HOME/build-tools" | sort -V | tail -1)"
  if [ -f "$ANDROID_HOME/build-tools/$BT/d8.bat" ] || [ -f "$ANDROID_HOME/build-tools/$BT/d8" ]; then
    echo "  ok      build-tools $BT (d8, apksigner, aapt2, zipalign)"
  else
    echo "  MISSING build-tools (d8/apksigner)"; MISSING=$((MISSING+1))
  fi
fi

# Optional: GPU host (Rust) and a connected device. Reported, never counted.
if command -v rustc >/dev/null 2>&1; then echo "  info    rustc $(rustc --version | awk '{print $2}') — GPU host buildable"; else echo "  info    rustc not installed — GPU host cannot be built here (needs macOS or Linux + Rust nightly)"; fi
if command -v adb >/dev/null 2>&1; then
  DEV="$( (adb devices 2>/dev/null || true) | awk 'NR>1 && $2=="device" {print $1; exit}')"
  echo "  info    device: ${DEV:-none attached}"
fi

if [ "$MISSING" = 0 ]; then
  echo "setup-dev: ready (0 missing)"
  exit 0
fi

if [ "$MODE" = --install ] && [ "$IDROID_ON_WINDOWS" = 0 ]; then
  if command -v apt-get >/dev/null 2>&1; then
    SUDO=""; [ "$(id -u)" = 0 ] || SUDO="sudo"
    $SUDO apt-get update -q
    # No golang-go here: Ubuntu 24.04 ships Go 1.22, the fwprep toolchain needs >= 1.26
    # (the CI job gets it from actions/setup-go; on a fresh machine see https://go.dev/dl/).
    $SUDO apt-get install -y -q git python3 cmake ninja-build openjdk-21-jdk-headless zip unzip libc6-dev zlib1g-dev patch adb
    echo "setup-dev: apt packages installed; re-run scripts/setup-dev.sh --check and install Android SDK platform 37 + NDK 29 with sdkmanager if still missing"
  elif command -v brew >/dev/null 2>&1; then
    brew install git python cmake ninja openjdk go zip unzip
    echo "setup-dev: brew packages installed; re-run scripts/setup-dev.sh --check"
  else
    echo "setup-dev: no known package manager (apt-get/brew); install manually: see docs/next/BUILD_MATRIX.md" >&2
  fi
  exit 1
fi

echo "setup-dev: $MISSING item(s) missing — see docs/next/BUILD_MATRIX.md for per-OS instructions" >&2
# IDROID_SETUP_INFO=1 (CI: the job has its own gates per step) reports without failing.
[ "${IDROID_SETUP_INFO:-0}" = 1 ] && exit 0
exit 1
