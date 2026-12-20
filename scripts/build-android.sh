#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# Sprint 0 unified build: ikernel (arm64 Android, NDK 29 + CMake + Ninja) into build/android.
# Thin wrapper over scripts/build.sh that sources the Windows environment first.
set -e
cd "$(dirname "$0")/.."
. scripts/next-win-env.sh
# cmake.exe is a native Windows program: the NDK toolchain file must be the C:/... form
# (the POSIX /c/... path only worked on a machine whose build dir already had a cache).
if [ "${IDROID_ON_WINDOWS:-0}" = 1 ]; then
  ANDROID_NDK="$(idroid_winpath "$ANDROID_NDK")"
  export ANDROID_NDK
fi
sh scripts/build.sh
ls -l build/android/ikernel
