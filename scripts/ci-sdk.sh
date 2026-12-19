#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# Sprint 1: provision the Android SDK pieces the builds and host tests need on a CI runner
# (Linux/macOS; Windows: install by hand or let the workflow do it before calling this).
#   scripts/ci-sdk.sh [sdkmanager]
# Installs only what is missing: NDK $NDK_VERSION (default 29.0.14206865), platform
# android-37.0 (android.jar for build-apk.sh and the Java host tests), and on Linux
# ninja-build if no ninja is on PATH. Exports ANDROID_NDK and ANDROID_HOME for the caller
# when the workflow sources it with `echo ... >> $GITHUB_ENV` (prints KEY=VALUE lines).
# Idempotent; no-op on a machine that already has everything (the local Windows setup).
set -e
cd "$(dirname "$0")/.."
. scripts/next-win-env.sh

NDK_VERSION="${NDK_VERSION:-29.0.14206865}"
SDK="${ANDROID_HOME:-}"
if [ -z "$SDK" ] || [ ! -d "$SDK" ]; then
  echo "ci-sdk: ANDROID_HOME is not set or missing: $SDK" >&2
  exit 1
fi
SDKMANAGER="${1:-}"
if [ -z "$SDKMANAGER" ]; then
  for cand in "$SDK/cmdline-tools/latest/bin/sdkmanager" "$SDK/cmdline-tools/"*/bin/sdkmanager; do
    [ -x "$cand" ] && { SDKMANAGER="$cand"; break; }
  done
fi

need_sdk() { # need_sdk PACKAGE TEST_PATH
  [ -e "$2" ] && return 0
  [ -n "$SDKMANAGER" ] && [ -x "$SDKMANAGER" ] || { echo "ci-sdk: missing $2 and no sdkmanager" >&2; return 1; }
  echo "ci-sdk: installing $1" >&2
  yes | "$SDKMANAGER" "$1" >/dev/null 2>&1 || yes | "$SDKMANAGER" "$1" >/dev/null
}

NDK_DIR="$SDK/ndk/$NDK_VERSION"
need_sdk "ndk;$NDK_VERSION" "$NDK_DIR"
need_sdk "platforms;android-37.0" "$SDK/platforms/android-37.0/android.jar"
if [ "$IDROID_ON_WINDOWS" = 1 ]; then
  # build-apk.sh on Windows runs d8.bat and apksigner.bat: build-tools must be there.
  BT="$SDK/build-tools/37.0.0"
  [ -f "$BT/d8.bat" ] || need_sdk "build-tools;37.0.0" "$BT/d8.bat"
fi

if [ "$IDROID_ON_WINDOWS" = 0 ] && ! command -v ninja >/dev/null 2>&1; then
  if command -v apt-get >/dev/null 2>&1; then
    SUDO=""; [ "$(id -u)" = 0 ] || SUDO="sudo"
    $SUDO apt-get update -q && $SUDO apt-get install -y -q ninja-build >/dev/null
  fi
fi

# Report the effective environment (the workflow appends these to $GITHUB_ENV).
if [ "$IDROID_ON_WINDOWS" = 1 ]; then
  echo "ANDROID_HOME=$(idroid_winpath "$SDK")"
  echo "ANDROID_NDK=$(idroid_winpath "$NDK_DIR")"
else
  echo "ANDROID_HOME=$SDK"
  echo "ANDROID_NDK=$NDK_DIR"
fi
