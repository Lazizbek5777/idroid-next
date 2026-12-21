#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# Sprint 0 unified build: everything this machine can build, in order, with a summary table.
#   1. ikernel (Android arm64)            scripts/build-android.sh
#   2. fwprep (Android; host too on POSIX) scripts/build-firmware-tools.sh
#   3. APK + release check                scripts/package-apk.sh --release-check
# Optional: IDROID_SKIP_APK=1 stops after the firmware tools. IDROID_SKIP_KERNEL=1 reuses an
# existing build/android/ikernel. Exit 1 if any step fails; a failed step does not hide
# earlier successes (the table is printed either way).
#   scripts/build-all.sh
set -u
cd "$(dirname "$0")/.."
. scripts/next-win-env.sh
LOG=build/logs
mkdir -p "$LOG"
FAILED=0
run() { # run NAME cmd...
  name="$1"; shift
  start=$(date +%s)
  echo "==> $name"
  if "$@" > "$LOG/build-$name.log" 2>&1; then
    echo "    PASS ($(( $(date +%s) - start ))s) — $LOG/build-$name.log"
  else
    rc=$?
    echo "    FAIL (rc=$rc) — tail of $LOG/build-$name.log:"
    tail -15 "$LOG/build-$name.log" | sed 's/^/      /'
    FAILED=1
  fi
}
[ "${IDROID_SKIP_KERNEL:-0}" = 1 ] && [ -f build/android/ikernel ] || run android sh scripts/build-android.sh
if [ "$IDROID_ON_WINDOWS" = 1 ]; then
  run firmware-tools sh scripts/build-firmware-tools.sh android
else
  run firmware-tools sh scripts/build-firmware-tools.sh both
fi
if [ "${IDROID_SKIP_APK:-0}" != 1 ] && [ -f build/android/ikernel ] && [ -f build/android/fwprep ]; then
  run apk sh scripts/package-apk.sh --release-check
elif [ "${IDROID_SKIP_APK:-0}" != 1 ]; then
  echo "    APK skipped: kernel or fwprep missing"
  FAILED=1
fi
echo
echo "Summary:"
for f in build/android/ikernel build/android/fwprep build/host/fwprep build/apk/AppDroid.apk; do
  if [ -f "$f" ]; then printf '  %-28s %s bytes\n' "$f" "$(wc -c < "$f" | tr -d ' ')"; fi
done
exit $FAILED
