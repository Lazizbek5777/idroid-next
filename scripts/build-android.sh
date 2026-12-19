#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# Sprint 0 unified build: ikernel (arm64 Android, NDK 29 + CMake + Ninja) into build/android.
# Thin wrapper over scripts/build.sh that sources the Windows environment first.
set -e
cd "$(dirname "$0")/.."
. scripts/next-win-env.sh
sh scripts/build.sh
ls -l build/android/ikernel
