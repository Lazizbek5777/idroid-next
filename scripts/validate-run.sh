#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# Sprint 0 run validation: after a boot on a device, verify the run is healthy and produce
# the diagnostics report (docs/next/TEST_PLAN.md §6, docs/next/DEVICE_MATRIX.md §5).
#   scripts/validate-run.sh [--serial SERIAL] [--out DIR] [--boot-timeout SEC]
# Steps:
#   1. device-check.sh — hard requirements
#   2. adb forward tcp:27042 tcp:27042 and one panel screenshot via tools/panel.py (if the
#      app is running); a non-blank PNG proves the panel link and the compositor are alive
#   3. collect-logs.sh — ikernel.log + triage table into OUT (default build/logs/run-<ts>)
#   4. summary: PASS/FAIL per check, with the triage counts
# Exit 1 if the device is missing or a hard check fails. Without a device it prints the
# checks it would run and exits 2 (cannot validate without a device).
set -u
cd "$(dirname "$0")/.."
. scripts/next-win-env.sh
SER="${ANDROID_SERIAL:-}"; OUT=""; TIMEOUT=120
while [ $# -gt 0 ]; do
  case "$1" in
    --serial) SER="$2"; shift 2 ;;
    --out) OUT="$2"; shift 2 ;;
    --boot-timeout) TIMEOUT="$2"; shift 2 ;;
    *) echo "usage: scripts/validate-run.sh [--serial SERIAL] [--out DIR] [--boot-timeout SEC]" >&2; exit 2 ;;
  esac
done
if [ -z "$SER" ] && command -v adb >/dev/null 2>&1; then SER="$(adb devices 2>/dev/null | awk 'NR>1 && $2=="device" {print $1; exit}')"; fi
if [ -z "$SER" ]; then
  echo "validate-run.sh: no Android device attached — cannot validate a run." >&2
  echo "  With a device this script runs: device-check.sh, panel screenshot (tcp:27042), collect-logs.sh, triage." >&2
  exit 2
fi
ANDROID_SERIAL="$SER"; export ANDROID_SERIAL
OUT="${OUT:-build/logs/run-$(date -u +%Y%m%dT%H%M%SZ)}"
mkdir -p "$OUT"
RC=0
echo "== device-check"
sh scripts/device-check.sh --serial "$SER" | tee "$OUT/device-check.txt" || RC=1
echo "== panel link"
if adb -s "$SER" forward tcp:27042 tcp:27042 >/dev/null 2>&1 && command -v python >/dev/null 2>&1; then
  if python tools/panel.py shot "$OUT/panel.png" >/dev/null 2>&1 && [ -s "$OUT/panel.png" ]; then
    echo "  panel screenshot: $OUT/panel.png ($(wc -c < "$OUT/panel.png" | tr -d ' ') bytes)"
  else
    echo "  panel screenshot FAILED (app not running or panel link down)"; RC=1
  fi
else
  echo "  panel: skipped (adb forward failed)"; RC=1
fi
echo "== logs"
sh scripts/collect-logs.sh "$OUT/logs" || true
echo "== summary"
if [ -s "$OUT/logs/ikernel.log" ]; then
  LINES="$(wc -l < "$OUT/logs/ikernel.log" | tr -d ' ')"
  echo "  ikernel.log: $LINES lines"
  sed -n '1,25p' "$OUT/logs/triage.txt" 2>/dev/null | sed 's/^/    /'
else
  echo "  ikernel.log: not collected (run from the app: IDROID_TARGET=app; from the shell: default)"
fi
echo "validate-run: report in $OUT (rc=$RC)"
exit $RC
