#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# Sprint 0 unified diagnostics: gather what ended or troubled a boot into one report.
#   scripts/collect-logs.sh [OUT_DIR]      (default build/logs/<UTC timestamp>)
# Copies ikernel.log (shell target: /data/local/tmp/idroid, app target: run-as
# dev.idroid.appdroid files/), the GPU host log if any, logcat tail, device props, and runs
# scripts/triage-log.sh on ikernel.log (the per-kind crash table).
# IDROID_TARGET=shell|app selects the source. Without a device, triages $IKERNEL_LOG if set.
set -e
cd "$(dirname "$0")/.."
. scripts/next-win-env.sh
OUT="${1:-build/logs/$(date -u +%Y%m%dT%H%M%SZ)}"
mkdir -p "$OUT"
have_device=0
if command -v adb >/dev/null 2>&1; then
  DEV="$(adb devices 2>/dev/null | awk 'NR>1 && $2=="device" {print $1; exit}')"
  [ -n "$DEV" ] && have_device=1
fi
if [ "$have_device" = 1 ]; then
  echo "device: $DEV"
  adb -s "$DEV" shell getprop > "$OUT/getprop.txt" 2>/dev/null || true
  adb -s "$DEV" logcat -d -t 2000 > "$OUT/logcat.txt" 2>/dev/null || true
  if [ "${IDROID_TARGET:-shell}" = app ]; then
    adb -s "$DEV" shell run-as dev.idroid.appdroid cat files/ikernel.log > "$OUT/ikernel.log" 2>/dev/null || true
  else
    adb -s "$DEV" shell cat /data/local/tmp/idroid/boot.log > "$OUT/ikernel.log" 2>/dev/null || true
    adb -s "$DEV" shell cat /data/local/tmp/idroid/ikernel.log > "$OUT/ikernel-shell.log" 2>/dev/null || true
    [ -s "$OUT/ikernel.log" ] || mv "$OUT/ikernel-shell.log" "$OUT/ikernel.log" 2>/dev/null || true
  fi
  adb -s "$DEV" shell cat /data/local/tmp/idroid-gpu/host.log > "$OUT/gpu-host.log" 2>/dev/null || true
else
  if [ -n "${IKERNEL_LOG:-}" ] && [ -f "$IKERNEL_LOG" ]; then cp "$IKERNEL_LOG" "$OUT/ikernel.log"; fi
  echo "collect-logs.sh: no device attached — collected local log only (set IKERNEL_LOG to triage one)" >&2
fi
if [ -s "$OUT/ikernel.log" ]; then
  sh scripts/triage-log.sh "$OUT/ikernel.log" > "$OUT/triage.txt" 2>&1 || true
  echo "triage:"
  sed -n '1,40p' "$OUT/triage.txt"
else
  echo "no ikernel.log collected" > "$OUT/triage.txt"
fi
echo "logs: $OUT"
ls -l "$OUT"
