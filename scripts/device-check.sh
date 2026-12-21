#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# Sprint 0 device qualification: check the attached Android device against iDroid's
# requirements (docs/next/DEVICE_MATRIX.md) and print a PASS/FAIL line per requirement.
#   scripts/device-check.sh [--serial SERIAL]
# Requirements checked (from upstream README/KNOWN-ISSUES):
#   arm64-v8a ABI, LSE atomics (ro.product.cpu.abilist / cpu features), Android >= 11 for
#   the GPU host (>= 13 for the phantom-process switch), RAM >= 6 GB (8 recommended),
#   free storage >= 50 GB, kernel >= 5.13 (5.10+ with the PAuth backport), SELinux mode,
#   page size (4K vs 16K), Adreno/Mali GPU by ro.hardware.egl / vulkan properties.
# Exit 1 if a hard requirement fails.
set -u
. "$(dirname "$0")/next-win-env.sh" 2>/dev/null || true
command -v adb >/dev/null 2>&1 || { echo "device-check.sh: adb not found" >&2; exit 1; }
SER="${2:-${ANDROID_SERIAL:-}}"
if [ -z "$SER" ]; then SER="$(adb devices 2>/dev/null | awk 'NR>1 && $2=="device" {print $1; exit}')"; fi
[ -n "$SER" ] || { echo "device-check.sh: no device in 'device' state (adb devices)" >&2; exit 1; }
p() { adb -s "$SER" shell getprop "$1" 2>/dev/null | tr -d '\r'; }
FAIL=0
chk() { # chk LABEL VALUE
  printf '  %-26s %s\n' "$1" "$2"
}
bad() { FAIL=$((FAIL+1)); printf '  %-26s %s  <-- FAIL\n' "$1" "$2"; }

echo "device: $SER ($(p ro.product.manufacturer) $(p ro.product.model))"
ABI="$(p ro.product.cpu.abilist)"
case ",$ABI," in *,arm64-v8a,*) chk "abi" "$ABI" ;; *) bad "abi" "$ABI (needs arm64-v8a)" ;; esac
API="$(p ro.build.version.sdk)"
if [ "${API:-0}" -ge 33 ] 2>/dev/null; then chk "android sdk" "$API (>= 33: GPU host + phantom switch)"
elif [ "${API:-0}" -ge 30 ] 2>/dev/null; then chk "android sdk" "$API (11+: GPU host; phantom switch not available)"
else bad "android sdk" "$API (needs >= 30 for the GPU host)"; fi
REL="$(p ro.build.version.release)"
KREL="$(p ro.kernel.version)"
KM="$(printf '%s\n' "$KREL" | sed -n 's/^\([0-9]*\)\.\([0-9]*\).*/\1\2/p')"
chk "kernel" "$KREL"
if [ -n "$KM" ] && [ "$KM" -ge 513 ] 2>/dev/null; then chk "kernel version" ">= 5.13 (PAuth path)"
elif [ -n "$KM" ] && [ "$KM" -ge 510 ] 2>/dev/null; then chk "kernel version" "5.10/5.11/5.12 — needs the PAuth backport (docs/next/DEVICE_MATRIX.md)"
else chk "kernel version" "$KREL — 4.19+ runs without PAuth (slower arm64e emulation)"; fi
FEAT="$(p ro.product.cpu.features) $(p ro.product.cpu.features.arm64 2>/dev/null)"
# Some ROMs (MIUI/HyperOS) leave the property empty: the kernel's own list is authoritative.
[ -n "$(printf '%s' "$FEAT" | tr -d ' ')" ] || FEAT="$(adb -s "$SER" shell 'grep -m1 -E "^Features|^flags" /proc/cpuinfo' 2>/dev/null | tr -d '\r')"
case "$FEAT" in *ASIMD*|*asimd*) chk "cpu features" "arm64 baseline (ASIMD)" ;; *) chk "cpu features" "unreported" ;; esac
case "$FEAT" in *LSE*|*lse*|*atomics*) chk "lse atomics" "present" ;; *) chk "lse atomics" "not reported (ikernel needs LSE — see DEVICE_MATRIX)" ;; esac
MEMK="$(adb -s "$SER" shell cat /proc/meminfo 2>/dev/null | tr -d '\r' | awk '/MemTotal/ {printf "%d", $2/1024}')"
if [ -n "$MEMK" ] && [ "$MEMK" -ge 8192 ] 2>/dev/null; then chk "ram" "${MEMK} MB (>= 8 GB recommended)"
elif [ -n "$MEMK" ] && [ "$MEMK" -ge 5600 ] 2>/dev/null; then chk "ram" "${MEMK} MB (>= 6 GB minimum)"
else bad "ram" "${MEMK:-?} MB (needs >= 6 GB)"; fi
FREE="$(adb -s "$SER" shell df -k /data 2>/dev/null | tr -d '\r' | awk 'NR==2 {printf "%d", $4/1048576}')"
if [ -n "$FREE" ] && [ "$FREE" -ge 50 ] 2>/dev/null; then chk "free storage /data" "${FREE} GB (>= 50 GB)"
else bad "free storage /data" "${FREE:-?} GB (needs >= 50 GB)"; fi
EGL="$(p ro.hardware.egl)"; VK="$(p ro.hardware.vulkan)"
chk "gpu (egl/vulkan)" "$EGL / $VK"
case "$EGL $VK" in *adreno*|*qcom*|*turnip*) chk "gpu family" "Adreno (Turnip path: docs/next/GPU_DESIGN.md §3)" ;; *mali*|*panfrost*|*panvk*) chk "gpu family" "Mali (PanVK path)" ;; *) chk "gpu family" "unknown — system driver only" ;; esac
chk "selinux" "$(adb -s "$SER" shell getenforce 2>/dev/null | tr -d '\r')"
PAGE="$(adb -s "$SER" shell getconf PAGE_SIZE 2>/dev/null | tr -d '\r')"
chk "page size" "${PAGE:-?} bytes"
echo
if [ "$FAIL" = 0 ]; then echo "device-check: PASS (no hard requirement failed)"; exit 0; fi
echo "device-check: $FAIL hard requirement(s) failed"; exit 1
