#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# Sourced (`. scripts/next-win-env.sh`) by the iDroid Next wrapper scripts on Windows
# (Git Bash / MSYS2). It fills in what the upstream scripts assume a POSIX host already
# has, without touching the upstream scripts themselves:
#
#   - ANDROID_HOME / ANDROID_NDK as POSIX paths (the scripts glob them with `ls`)
#   - NDK 29.0.14206865, CMake and Ninja from the Android SDK (CMake/Ninja on PATH)
#   - Go from IDROID_GO or <workspace>/.tools/go/bin
#   - zip and javac shims (IDROID_SHIM_BIN, default <workspace>/.tools/bin)
#   - MSYS_NO_PATHCONV=1 so `docker -w /src/...` is not rewritten
#
# On Linux and macOS this file is a no-op (it only clears IDROID_ON_WINDOWS).
# Every variable can be overridden by the caller before sourcing.

case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) IDROID_ON_WINDOWS=1 ;;
  *) IDROID_ON_WINDOWS=0; return 0 2>/dev/null || exit 0 ;;
esac

_win_to_posix() {
  # C:/a/b or C://a//b -> /c/a/b ; already POSIX stays as is.
  # (Backslashes are normalised first: a case pattern in this sh treats a backslash inside a
  # variable value as an escape, so C://Users would not match [A-Za-z]:/*.)
  _p="$(printf '%s' "$1" | tr '\\' '/')"
  case "$_p" in
    [A-Za-z]:/*) printf '/%s/%s\n' "$(printf '%s' "${_p%%:*}" | tr 'A-Z' 'a-z')" "${_p#?:/}" ;;
    *) printf '%s\n' "$_p" ;;
  esac
}

# Android SDK: honour an explicit ANDROID_HOME, otherwise the default install location.
# GitHub's Windows runners set ANDROID_HOME to the C://... form; convert it too.
if [ -n "${ANDROID_HOME:-}" ]; then
  ANDROID_HOME="$(_win_to_posix "$ANDROID_HOME")"
fi
if [ -z "${ANDROID_HOME:-}" ]; then
  for cand in "${LOCALAPPDATA:-$HOME/AppData/Local}/Android/Sdk" "$HOME/Android/Sdk" "$HOME/dev/env/android-sdk"; do
    if [ -d "$cand/platforms" ]; then ANDROID_HOME="$cand"; break; fi
  done
fi
[ -n "${ANDROID_HOME:-}" ] && ANDROID_HOME="$(_win_to_posix "$ANDROID_HOME")"
export ANDROID_HOME

# NDK: prefer the pinned 29.0.14206865, then any 29.*, then ANDROID_NDK_ROOT, then newest.
if [ -z "${ANDROID_NDK:-}" ] && [ -n "${ANDROID_HOME:-}" ]; then
  if [ -d "$ANDROID_HOME/ndk/29.0.14206865" ]; then
    ANDROID_NDK="$ANDROID_HOME/ndk/29.0.14206865"
  else
    ANDROID_NDK="$(ls -d "$ANDROID_HOME"/ndk/29.* 2>/dev/null | sort -V | tail -1)"
  fi
  [ -n "$ANDROID_NDK" ] || ANDROID_NDK="${ANDROID_NDK_ROOT:-}"
fi
[ -n "${ANDROID_NDK:-}" ] && ANDROID_NDK="$(_win_to_posix "$ANDROID_NDK")"
export ANDROID_NDK

# CMake and Ninja: the SDK's own copies (newest cmake first), so no system install is needed.
if [ -n "${ANDROID_HOME:-}" ] && [ -d "$ANDROID_HOME/cmake" ]; then
  _sdk_cmake="$(ls -d "$ANDROID_HOME"/cmake/* 2>/dev/null | sort -V | tail -1 || true)"
  if [ -n "$_sdk_cmake" ] && [ -d "$_sdk_cmake/bin" ]; then
    PATH="$_sdk_cmake/bin:$PATH"
  fi
fi

# Go: project-local toolchain first, then a Go already on PATH (CI setup-go, or a system
# install). PATH is never set to a directory that does not exist: on a CI runner the
# project-local .tools toolchain is absent, and the old loop could leave PATH=/go/bin for a
# nonexistent /go (setup-go puts go on PATH, GOROOT=/opt/hostedtoolcache/go/...).
if [ -z "${IDROID_GO:-}" ]; then
  _here="$(cd "$(dirname "$0")" && pwd)"
  for _cand in "$_here/../../.tools/go/bin/go" "$_here/../.tools/go/bin/go" \
               "$HOME/Desktop/Idroid/.tools/go/bin/go" "$HOME/go/bin/go" "$HOME/sdk/go/bin/go"; do
    if [ -x "$_cand" ]; then IDROID_GO="$_cand"; break; fi
  done
fi
if [ -z "${IDROID_GO:-}" ] && command -v go >/dev/null 2>&1; then IDROID_GO="$(command -v go)"; fi
if [ -n "${IDROID_GO:-}" ] && [ -d "$(dirname "$IDROID_GO")" ]; then PATH="$(dirname "$IDROID_GO"):$PATH"; fi

# Shims for zip (missing on Git Bash) and javac (POSIX classpath separator).
if [ -z "${IDROID_SHIM_BIN:-}" ]; then
  _here="$(cd "$(dirname "$0")" && pwd)"
  for _cand in "$_here/../../.tools/bin" "$_here/../.tools/bin" "$HOME/Desktop/Idroid/.tools/bin"; do
    if [ -d "$_cand" ]; then IDROID_SHIM_BIN="$_cand"; break; fi
  done
fi
[ -n "${IDROID_SHIM_BIN:-}" ] && [ -d "$IDROID_SHIM_BIN" ] && PATH="$IDROID_SHIM_BIN:$PATH"
export IDROID_SHIM_BIN

# Docker on MSYS rewrites container paths (/src/...) into the Git install dir without this.
MSYS_NO_PATHCONV=1
export MSYS_NO_PATHCONV
export PATH

# A POSIX absolute path (/c/...) as a Windows path (C:/...) for programs that are not MSYS
# (Go's linker, the SDK's tools, apksigner.bat). `pwd -W` is MSYS-only.
idroid_winpath() {
  if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s\n' "$1"; fi
}

# The Android SDK's batch-file tools (apksigner.bat, d8.bat, ...) run under cmd.exe, which
# does not understand the MSYS /c/... form the scripts pass in ANDROID_HOME. This helper
# writes a one-line wrapper beside the original (apksigner.idroid.bat) that rewrites the
# known path arguments to Windows form, then calls the original batch file unchanged.
# The caller runs the wrapper as `"$(idroid_bat "$BT/apksigner.bat")" args...`; the batch
# file's exit code is the command's.
#   idroid_bat FILE.bat [args...]   (args: what will be passed; only path arguments matter)
idroid_bat() {
  _bat="$1"; shift
  _dir="$(dirname "$_bat")"; _base="$(basename "$_bat" .bat)"
  _real="$(basename "$_bat")"
  _win="$_dir/${_base}.idroid.bat"
  _a=""
  while [ $# -gt 0 ]; do
    _v="$1"; shift
    case "$_v" in
      /[A-Za-z]/*|[A-Za-z]:/*) _v="$(idroid_winpath "$_v")" ;;
    esac
    _a="$_a $_v"
  done
  # Rewritten on every call: the arguments (paths, output files) change between calls.
  # The batch file runs with the caller's current directory (pushd), so relative @argfiles
  # (d8 reads a file of arguments) resolve as the script intended.
  printf '@echo off\r\npushd "%%CD%%" >nul\r\ncall "%%~dp0%s"%s\r\nset "_idroid_rc=%%ERRORLEVEL%%"\r\npopd >nul\r\nexit /b %%_idroid_rc%%\r\n' "$_real" "$_a" > "$_win"
  printf '%s\n' "$_win"
}
