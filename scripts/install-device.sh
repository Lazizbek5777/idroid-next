#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# Sprint 0 unified device step: install the APK on the attached device and prepare it for
# the app's firmware (phantom-process limit, package reachable via run-as).
#   scripts/install-device.sh            install build/apk/AppDroid.apk (or $APK)
#   scripts/install-device.sh --start    also launch MainActivity
# ANDROID_SERIAL selects the device. Does not copy the firmware (scripts/demo.sh does that
# once the staged root exists; docs/next/DEVICE_MATRIX.md "first run").
set -e
cd "$(dirname "$0")/.."
. scripts/next-win-env.sh
APK="${APK:-build/apk/AppDroid.apk}"
PKG="${APP_ID:-dev.idroid.appdroid}"
[ -f "$APK" ] || { echo "install-device.sh: no $APK — run scripts/package-apk.sh first" >&2; exit 1; }
command -v adb >/dev/null 2>&1 || { echo "install-device.sh: adb not found" >&2; exit 1; }
DEV="$(adb devices 2>/dev/null | awk 'NR>1 && $2=="device" {print $1; exit}')"
[ -n "$DEV" ] || { echo "install-device.sh: no Android device in 'device' state (adb devices)" >&2; exit 1; }
echo "device: $DEV"
ABI="$(adb -s "$DEV" shell getprop ro.product.cpu.abi | tr -d '\r')"
echo "abi: $ABI"
[ "$ABI" = arm64-v8a ] || { echo "install-device.sh: device ABI is $ABI, ikernel needs arm64-v8a" >&2; exit 1; }
adb -s "$DEV" install -r "$APK"
# Android 12+: allow the ~210 phantom processes a boot has (same switches as scripts/demo.sh).
adb -s "$DEV" shell "device_config set_sync_disabled_for_tests persistent; device_config put activity_manager max_phantom_processes 2147483647" || true
adb -s "$DEV" shell "settings put global settings_enable_monitor_phantom_procs false" >/dev/null 2>&1 || true
if [ "${1:-}" = --start ]; then
  adb -s "$DEV" shell am start -n "$PKG/.MainActivity" >/dev/null
  echo "started $PKG/.MainActivity"
fi
echo "install-device.sh: installed $APK"
