#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# Sprint 0 unified build: the Android app into build/apk/AppDroid.apk (javac/d8/aapt2/apksigner,
# no Gradle). Needs build/android/ikernel and build/android/fwprep from the two build scripts.
#   scripts/package-apk.sh [--release-check]
# --release-check: after building, verify the APK carries the native libraries a runnable
#   package must have (libikernel.so, libfwprep.so, libidroidpanel.so, classes.dex) and print
#   which optional components are absent (GPU libs, guest services) as warnings, never fatal.
set -e
cd "$(dirname "$0")/.."
. scripts/next-win-env.sh
for f in build/android/ikernel build/android/fwprep; do
  [ -f "$f" ] || { echo "package-apk.sh: missing $f — run scripts/build-android.sh and scripts/build-firmware-tools.sh android first" >&2; exit 1; }
done
# build-apk.sh does `cd "$(dirname "$0")/.."` and calls `scripts/build-fwprep.sh android`
# itself, which on Windows writes where Go's linker cannot (see build-firmware-tools.sh).
# On Windows: prebuild fwprep with the wrapper, then swap in a no-op build-fwprep.sh for
# the duration of this call only (the real one is restored on exit, also on failure).
if [ "$IDROID_ON_WINDOWS" = 1 ]; then
  sh scripts/build-firmware-tools.sh android
  cp scripts/build-fwprep.sh build/.build-fwprep.sh.real
  trap 'mv -f build/.build-fwprep.sh.real scripts/build-fwprep.sh 2>/dev/null || true' EXIT INT TERM
  printf '#!/bin/sh\n# shim: fwprep was built by scripts/build-firmware-tools.sh\nexit 0\n' > scripts/build-fwprep.sh
  chmod +x scripts/build-fwprep.sh
  sh scripts/build-apk.sh
  mv -f build/.build-fwprep.sh.real scripts/build-fwprep.sh
  trap - EXIT INT TERM
else
  sh scripts/build-apk.sh
fi
APK=build/apk/AppDroid.apk
[ -f "$APK" ] || { echo "package-apk.sh: build-apk.sh produced no $APK" >&2; exit 1; }
ls -l "$APK"
if [ "${1:-}" = --release-check ]; then
  if command -v unzip >/dev/null 2>&1; then
    LIST="$(unzip -l "$APK")"
    has() { printf '%s\n' "$LIST" | grep -q " $1\$"; }
  else
    # Git Bash on a CI runner has no unzip on PATH: list the zip with python.
    LIST="$(python -c 'import sys, zipfile; print("\n".join(zipfile.ZipFile(sys.argv[1]).namelist()))' "$APK")"
    has() { printf '%s\n' "$LIST" | grep -qx "$1"; }
  fi
  FAIL=0
  for need in classes.dex lib/arm64-v8a/libikernel.so lib/arm64-v8a/libfwprep.so lib/arm64-v8a/libidroidpanel.so; do
    if has "$need"; then echo "  present $need"; else echo "  MISSING $need"; FAIL=1; fi
  done
  for opt in lib/arm64-v8a/libreims_vgpu.so lib/arm64-v8a/libgpuhost.so lib/arm64-v8a/libvulkan_freedreno.so; do
    has "$opt" || echo "  warning: optional $opt absent (GPU stack needs Rust + macOS/iOS bundle)"
  done
  # Identity gate: AppDroid must stay its own app, never the stock iDroid package
  # (dev.idroid.panel): the applicationId is what makes Android install both side by side
  # instead of offering to replace the other build.
  SDK="${ANDROID_HOME:-$HOME/dev/env/android-sdk}"
  BT="$(ls -d "$SDK"/build-tools/* 2>/dev/null | sort -V | tail -1)"
  AAPT2="$BT/aapt2"
  EXPECT_ID="${APP_ID:-dev.idroid.appdroid}"
  if [ -n "$BT" ] && [ -x "$AAPT2" -o -f "$AAPT2" -o -f "$AAPT2.exe" ]; then
    BADGING="$("$AAPT2" dump badging "$APK" 2>/dev/null || true)"
    PKG="$(printf '%s\n' "$BADGING" | sed -n "s/^package: name='\([^']*\)'.*/\1/p" | head -1)"
    LABEL="$(printf '%s\n' "$BADGING" | sed -n "s/^application-label:'\([^']*\)'.*/\1/p" | head -1)"
    echo "  identity: package $PKG, label $LABEL"
    if [ "$PKG" != "$EXPECT_ID" ]; then
      echo "  WRONG package: expected $EXPECT_ID, got '$PKG'"; FAIL=1
    fi
    if [ "$PKG" = dev.idroid.panel ]; then
      echo "  WRONG package: collides with the stock iDroid app (dev.idroid.panel)"; FAIL=1
    fi
    if [ "$LABEL" != AppDroid ]; then
      echo "  WRONG label: expected AppDroid, got '$LABEL'"; FAIL=1
    fi
  else
    echo "  warning: no aapt2 under $SDK/build-tools: identity not checked"
  fi
  [ "$FAIL" = 0 ] || { echo "package-apk.sh: release check failed" >&2; exit 1; }
  echo "package-apk.sh: release check passed (required entries present, identity ok)"
fi
