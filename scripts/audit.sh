#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# Sprint 0: audit the checkout and the machine. Prints what is present, what is missing and
# the measured code inventory. Read-only; writes nothing.
#   scripts/audit.sh [--json]
set -e
cd "$(dirname "$0")/.."
. scripts/next-win-env.sh

JSON=0
[ "${1:-}" = "--json" ] && JSON=1

have() { command -v "$1" >/dev/null 2>&1 && echo yes || echo no; }
# Not `"$@" | head -1`: under pipefail a tool that is killed by SIGPIPE (head closing the pipe
# after one line of `cmake --version` or `go version`) makes the pipeline fail and set -e exits.
first_line() { _l="$("$@" 2>&1)" || true; printf '%s\n' "$_l" | head -1 | tr -d '\r'; }

GO="$(command -v go 2>/dev/null || true)"
CMAKE="$(command -v cmake 2>/dev/null || true)"
NINJA="$(command -v ninja 2>/dev/null || true)"
ADB="$(command -v adb 2>/dev/null || true)"
NDK_VER=""
[ -n "${ANDROID_NDK:-}" ] && [ -f "$ANDROID_NDK/source.properties" ] && NDK_VER="$(sed -n 's/^Pkg\.Revision *= *//p' "$ANDROID_NDK/source.properties")"
BT_VER=""
[ -n "${ANDROID_HOME:-}" ] && [ -d "$ANDROID_HOME/build-tools" ] && BT_VER="$(ls "$ANDROID_HOME/build-tools" | sort -V | tail -1)"
PLATFORM_OK=no
[ -n "${ANDROID_HOME:-}" ] && { [ -f "$ANDROID_HOME/platforms/android-37.0/android.jar" ] || [ -f "$ANDROID_HOME/platforms/android-37/android.jar" ]; } && PLATFORM_OK=yes

DEVICE="none"
if [ -n "$ADB" ]; then
  # adb without a running server (a fresh CI runner, no device) exits 1: that is "none".
  DEVICE="$( (adb devices 2>/dev/null || true) | awk 'NR>1 && $2=="device" {print $1; exit}')"
  [ -n "$DEVICE" ] || DEVICE="none"
fi

count_files() { # count_files DIR [find -name PATTERN...]
  dir="$1"; shift
  [ -d "$dir" ] || { echo 0; return; }
  find "$dir" -type f "$@" 2>/dev/null | wc -l | tr -d ' '
}

if [ "$JSON" = 1 ]; then
  printf '{\n'
  printf '  "os": "%s",\n' "$(uname -s)"
  printf '  "windows": %s,\n' "$IDROID_ON_WINDOWS"
  printf '  "git_head": "%s",\n' "$(git rev-parse --short HEAD 2>/dev/null || echo none)"
  printf '  "git_branch": "%s",\n' "$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo none)"
  printf '  "go": "%s",\n' "$( [ -n "$GO" ] && first_line "$GO" version | awk '{print $3}' || echo missing)"
  printf '  "cmake": "%s",\n' "$( [ -n "$CMAKE" ] && first_line "$CMAKE" --version | awk '{print $3}' || echo missing)"
  printf '  "ninja": "%s",\n' "$( [ -n "$NINJA" ] && first_line "$NINJA" --version || echo missing)"
  printf '  "android_home": "%s",\n' "$(printf '%s' "${ANDROID_HOME:-missing}" | tr -d '\\')"
  printf '  "ndk": "%s",\n' "${NDK_VER:-missing}"
  printf '  "build_tools": "%s",\n' "${BT_VER:-missing}"
  printf '  "platform37": "%s",\n' "$PLATFORM_OK"
  printf '  "adb": "%s",\n' "$( [ -n "$ADB" ] && echo yes || echo no)"
  printf '  "device": "%s",\n' "$DEVICE"
  printf '  "zip": "%s",\n' "$(have zip)"
  printf '  "javac": "%s",\n' "$(have javac)"
  printf '  "python": "%s",\n' "$(have python3)"
  printf '  "docker": "%s",\n' "$(have docker)"
  printf '  "rustc": "%s",\n' "$(have rustc)"
  printf '  "files_kernel": %s,\n' "$(count_files kernel)"
  printf '  "files_app_java": %s,\n' "$(count_files app/src -name '*.java')"
  printf '  "files_tests_host": %s,\n' "$(count_files tests/host)"
  printf '  "files_tests_guest": %s,\n' "$(count_files tests/guest)"
  printf '  "files_tests_abi": %s,\n' "$(count_files tests/abi)"
  printf '  "files_gpu_patches": %s,\n' "$(count_files gpu/patches -name '*.patch')"
  printf '  "files_fwprep": %s\n' "$(count_files tools/fwprep)"
  printf '}\n'
  exit 0
fi

echo "iDroid Next audit — $(uname -s) ($( [ "$IDROID_ON_WINDOWS" = 1 ] && echo Windows/Git Bash || echo POSIX ))"
echo "checkout: $(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo '?') @ $(git rev-parse --short HEAD 2>/dev/null || echo '?')"
echo
echo "Toolchain:"
if [ -n "$GO" ]; then printf '  %-14s %s\n' "go" "$(first_line "$GO" version | awk '{print $3}')"; else printf '  %-14s %s\n' "go" "MISSING — set IDROID_GO or install Go 1.26"; fi
if [ -n "$CMAKE" ]; then printf '  %-14s %s\n' "cmake" "$(first_line "$CMAKE" --version | awk '{print $3}')"; else printf '  %-14s %s\n' "cmake" "MISSING"; fi
if [ -n "$NINJA" ]; then printf '  %-14s %s\n' "ninja" "$(first_line "$NINJA" --version)"; else printf '  %-14s %s\n' "ninja" "MISSING"; fi
printf '  %-14s %s\n' "ANDROID_HOME" "${ANDROID_HOME:-MISSING}"
printf '  %-14s %s\n' "ANDROID_NDK" "${ANDROID_NDK:-MISSING}${NDK_VER:+ (r$NDK_VER)}"
printf '  %-14s %s\n' "build-tools" "${BT_VER:-MISSING}"
printf '  %-14s %s\n' "platform 37" "$PLATFORM_OK"
printf '  %-14s %s\n' "zip" "$(have zip)"
printf '  %-14s %s\n' "javac" "$(have javac)"
printf '  %-14s %s\n' "adb" "$( [ -n "$ADB" ] && echo yes || echo no) — device: $DEVICE"
printf '  %-14s %s\n' "rustc" "$(have rustc) (needed for GPU host only)"
echo
echo "Inventory (files):"
printf '  %-22s %s\n' "kernel/" "$(count_files kernel)"
printf '  %-22s %s\n' "app/src Java" "$(count_files app/src -name '*.java')"
printf '  %-22s %s\n' "tools/fwprep" "$(count_files tools/fwprep)"
printf '  %-22s %s\n' "tests/host" "$(count_files tests/host)"
printf '  %-22s %s\n' "tests/guest" "$(count_files tests/guest)"
printf '  %-22s %s\n' "tests/abi" "$(count_files tests/abi)"
printf '  %-22s %s\n' "gpu/patches" "$(count_files gpu/patches -name '*.patch')"
echo
echo "Verdict:"
MISSING=""
[ -n "$GO" ] || MISSING="$MISSING go"
[ -n "$CMAKE" ] || MISSING="$MISSING cmake"
[ -n "$NINJA" ] || MISSING="$MISSING ninja"
[ -n "${ANDROID_HOME:-}" ] || MISSING="$MISSING ANDROID_HOME"
[ -n "${ANDROID_NDK:-}" ] || MISSING="$MISSING ANDROID_NDK"
[ "$PLATFORM_OK" = yes ] || MISSING="$MISSING platform37"
[ "$(have zip)" = yes ] || MISSING="$MISSING zip"
[ "$(have javac)" = yes ] || MISSING="$MISSING javac"
if [ -n "$MISSING" ]; then
  echo "  NOT READY — missing:$MISSING"
  echo "  Run scripts/setup-dev.sh, or on Windows source scripts/next-win-env.sh (see docs/next/BUILD_MATRIX.md)."
  # IDROID_AUDIT_INFO=1 (CI: the job goes on to its own gates) prints the verdict, exits 0.
  [ "${IDROID_AUDIT_INFO:-0}" = 1 ] && exit 0
  exit 1
fi
echo "  READY for kernel + fwprep + APK builds"
[ "$DEVICE" = none ] && echo "  no Android device attached — device suites (tests/guest, tests/host C++, tests/abi) cannot run"
exit 0
