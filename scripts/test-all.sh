#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# Sprint 0 unified test runner: every suite this machine can run, in order, with a table.
#   scripts/test-all.sh            host-side suites (no device, no ARM needed)
#   scripts/test-all.sh --full     also device suites if an arm64 Android device is attached:
#                                  scripts/test-host.sh, scripts/test-guest.sh (needs builds)
# Suites (host):
#   translations   tests/android/test_translations.py + scripts/check-translations.py
#   gpu-perf       python -m unittest discover -s gpu/perf
#   java           scripts/test-java-host.sh (41 classes, mirrors CI job)
#   host-python    python -m unittest discover -s tests/host -p 'test_*.py'
#   scripts-python python -m unittest discover -s scripts -p 'test_*.py'
#   triage         sh tests/host/triagelogtest.sh
#   fwprep-go      docker golang:1.26 (needs Docker; skipped without it)
#   bench-compare  python -m unittest tests.host.test_bench_compare
# On Windows some host-python/scripts-python/java cases fail on POSIX semantics; the table
# prints the counts, docs/next/BUILD_MATRIX.md §5 lists the known ones. Exit 1 if any suite
# fails; --full device suites are reported but do not turn a host-green run red when no
# device is attached.
set -u
cd "$(dirname "$0")/.."
. scripts/next-win-env.sh
FULL=0
[ "${1:-}" = --full ] && FULL=1
LOG=build/logs/tests
# Container paths for Docker on Windows (Git Bash rewrites /src/... in an argument to a
# Windows path; MSYS_NO_PATHCONV=1 from next-win-env.sh stops that, so -v gets the
# C:/... form from `pwd -W` and the container gets /src).
HOSTROOT="$(pwd)"
[ "$IDROID_ON_WINDOWS" = 1 ] && HOSTROOT="$(pwd -W)"
export HOSTROOT
mkdir -p "$LOG"
FAILED=0
XFAILED=0
PY="${PYTHON:-python}"
command -v "$PY" >/dev/null 2>&1 || PY=python3

# Suite result: 0 PASS, 1 FAIL, 2 XFAIL (known environment-only failures on Windows, matched
# exactly — any different failure is a real FAIL; see docs/next/TEST_PLAN.md §3).
suite() { # suite NAME cmd...
  name="$1"; shift
  start=$(date +%s)
  "$@" > "$LOG/$name.log" 2>&1
  rc=$?
  st=PASS
  if [ $rc -ne 0 ]; then
    st=FAIL
    # XFAIL is recorded only in XFAILED (a suite marked XFAIL never sets FAILED), so a later
    # PASS cannot reset an earlier real failure.
    if [ "$IDROID_ON_WINDOWS" = 1 ]; then
      case "$name" in
        java)           tr -d '\r' < "$LOG/$name.log" | grep -q "^test-java-host: failed: SileoBootstrapTest PosterCacheTest IpaPayloadTest BundleAssetsTest IosFileTreeTest$" && { st=XFAIL; XFAILED=1; } ;;
        host-python)    tr -d '\r' < "$LOG/$name.log" | grep -q "FAILED (failures=18, errors=14, skipped=18)" && { st=XFAIL; XFAILED=1; } ;;
        scripts-python) tr -d '\r' < "$LOG/$name.log" | grep -q "FAILED (failures=2, errors=10)" && { st=XFAIL; XFAILED=1; } ;;
        triage)         tr -d '\r' < "$LOG/$name.log" | grep -q "triagelogtest: all ok" && { st=XFAIL; XFAILED=1; } ;;
      esac
    fi
    [ "$st" = FAIL ] && FAILED=1
  fi
  printf '  %-16s %-5s (%ss)  %s\n' "$name" "$st" "$(( $(date +%s) - start ))" "$LOG/$name.log"
}

echo "Host suites:"
suite translations sh -c "$PY tests/android/test_translations.py && $PY scripts/check-translations.py"
suite gpu-perf     $PY -m unittest discover -s gpu/perf
suite java         sh scripts/test-java-host.sh
suite host-python  $PY -m unittest discover -s tests/host -p 'test_*.py'
suite scripts-python $PY -m unittest discover -s scripts -p 'test_*.py'
suite triage       sh tests/host/triagelogtest.sh
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  suite fwprep-go sh -c 'MSYS_NO_PATHCONV=1 docker run --rm -v "$HOSTROOT":/src -w /src/tools/fwprep golang:1.26 bash -c "apt-get update -q >/dev/null 2>&1; apt-get install -y -q gcc libc6-dev zlib1g-dev patch >/dev/null 2>&1; ./with-apfs.sh vet ./... && ./with-apfs.sh test ./... && ./with-apfs.sh test -run \"^TestReader\" github.com/blacktop/go-apfs"'
else
  printf '  %-16s SKIP (no Docker)\n' fwprep-go
fi

if [ "$FULL" = 1 ]; then
  echo "Device suites:"
  DEV=""
  command -v adb >/dev/null 2>&1 && DEV="$(adb devices 2>/dev/null | awk 'NR>1 && $2=="device" {print $1; exit}')"
  if [ -z "$DEV" ]; then
    echo "  SKIP — no Android device attached (adb devices)"
  else
    suite device-host  sh scripts/test-host.sh
    suite device-guest sh scripts/test-guest.sh --no-host
  fi
fi
echo
if [ "$FAILED" != 0 ]; then
  echo "test-all: FAILURES — see logs under $LOG"
  exit 1
fi
if [ "$XFAILED" != 0 ]; then
  echo "test-all: host suites passed (XFAIL = known Windows-only environment failures, see TEST_PLAN.md §3)"
else
  echo "test-all: all host suites passed"
fi
exit 0
