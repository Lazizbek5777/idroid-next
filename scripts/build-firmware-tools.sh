#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# Sprint 0 unified build: tools/fwprep (Go 1.26, cgo LZFSE/zlib, 3 go-apfs patches).
#   scripts/build-firmware-tools.sh [android|host|both]   (default both)
# android -> build/android/fwprep (the app's libfwprep.so); host -> build/host/fwprep.
# On Windows "both" falls back to android only (no host C compiler).
#
# Windows note: scripts/build-fwprep.sh sets ROOT from `pwd` (/c/...), and Go's linker on
# Windows does not write to that path form. So on Windows this wrapper does the same steps
# with a Windows output path ($ROOT/build/android/fwprep, C:/...) instead of calling it.
set -e
cd "$(dirname "$0")/.."
. scripts/next-win-env.sh
WANT="${1:-both}"
[ "$WANT" = both ] && [ "$IDROID_ON_WINDOWS" = 1 ] && WANT=android

build_android() {
  command -v go >/dev/null || { echo "build-firmware-tools.sh: needs Go (tools/fwprep/go.mod)" >&2; exit 1; }
  NDK="${ANDROID_NDK:?set ANDROID_NDK (or run scripts/next-win-env.sh)}"
  CC="$NDK/toolchains/llvm/prebuilt/$(ls "$NDK/toolchains/llvm/prebuilt" | head -1)/bin/aarch64-linux-android29-clang"
  # Go's cgo driver on Windows wants an absolute CC (C:/...), and its linker a Windows -o path.
  [ "$IDROID_ON_WINDOWS" = 1 ] && CC="$(idroid_winpath "$CC")"
  mkdir -p build/android
  OUT="$(pwd)/build/android/fwprep"
  [ "$IDROID_ON_WINDOWS" = 1 ] && OUT="$(idroid_winpath "$OUT")"
  rm -f build/android/fwprep
  (cd tools/fwprep && CGO_ENABLED=1 GOOS=android GOARCH=arm64 CC="$CC" ./with-apfs.sh build -trimpath -ldflags="-s -w" -o "$OUT" . 2>&1 | grep -v -e "__packed" -e "cdefs.h" -e "^# github.com/blacktop/lzfse-cgo" || true)
  [ -f build/android/fwprep ] || { echo "build-firmware-tools.sh: the Android build failed" >&2; exit 1; }
}
build_host() {
  [ "$IDROID_ON_WINDOWS" = 1 ] && { echo "build-firmware-tools.sh: host fwprep needs a C compiler for cgo; Windows has none — use the Linux container (docs/next/BUILD_MATRIX.md §6)" >&2; exit 1; }
  sh scripts/build-fwprep.sh host
}
case "$WANT" in
  android) build_android ;;
  host)    build_host ;;
  both)    build_android; build_host ;;
  *) echo "usage: scripts/build-firmware-tools.sh [android|host|both]" >&2; exit 2 ;;
esac
[ -f build/android/fwprep ] && ls -l build/android/fwprep
[ -f build/host/fwprep ] && ls -l build/host/fwprep
exit 0
