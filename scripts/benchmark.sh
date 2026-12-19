#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# Sprint 0 benchmark entry point. Three modes, none needs a device except --compare:
#   scripts/benchmark.sh            host baseline: run the host-side benchmark gate tests
#                                   (tests/host/test_bench_compare.py, scripts/bench-compare.py)
#                                   and print the timing comparison tool's help; exit 0
#   scripts/benchmark.sh --compare ROOT BASE HEAD [--rounds N] [--limit PCT]
#                                   ikernel bench regression gate (scripts/bench-compare.py):
#                                   BASE and HEAD are two ikernel binaries on ROOT (a root with
#                                   /usr/local/bin/bench); exit 1 on a regression
#   scripts/benchmark.sh --gaps LATENCY.txt [--min-ms MS]
#                                   presentation gaps in a SurfaceFlinger latency snapshot
#                                   (gpu/perf/gaps.py)
# Device benchmarks (gpu/perf/*.sh, scripts/test-gpu.sh, bench watchers) need a GPU device;
# see docs/next/PERFORMANCE_PLAN.md §4.
set -e
cd "$(dirname "$0")/.."
. scripts/next-win-env.sh
PY="${PYTHON:-python}"
command -v "$PY" >/dev/null 2>&1 || PY=python3
case "${1:-}" in
  ""|--host)
    RC=0
    $PY -m unittest discover -s gpu/perf -p 'test_*.py' > build/bench-gpu.log 2>&1 || RC=1
    tail -3 build/bench-gpu.log | sed 's/^/  gpu-perf:      /'
    if [ "$IDROID_ON_WINDOWS" = 1 ]; then
      # test_bench_compare runs stub "ikernel" scripts through the kernel: on Windows that
      # is CreateProcess on a shell script (WinError 193). Syntax + help only there.
      if $PY -c "import ast,sys; ast.parse(open('scripts/bench-compare.py').read())" && $PY scripts/bench-compare.py --help >/dev/null 2>&1; then
        echo "  bench-compare: syntax + CLI OK (gate tests need a POSIX host: scripts/bench-compare.py on Linux/macOS or a device)"
      else
        echo "  bench-compare: FAILED"; RC=1
      fi
    else
      $PY -m unittest tests.host.test_bench_compare > build/bench-host.log 2>&1 || RC=1
      tail -3 build/bench-host.log | sed 's/^/  bench-compare: /'
    fi
    if [ $RC = 0 ]; then
      echo "benchmark.sh: host benchmark gate OK — use --compare ROOT BASE HEAD on a device, or --gaps LATENCY"
    else
      echo "benchmark.sh: host benchmark gate FAILED — see build/bench-host.log and build/bench-gpu.log" >&2
    fi
    exit $RC
    ;;
  --compare)
    shift
    exec $PY scripts/bench-compare.py "$@"
    ;;
  --gaps)
    shift
    exec $PY gpu/perf/gaps.py "$@"
    ;;
  *) echo "usage: scripts/benchmark.sh [--host | --compare ROOT BASE HEAD | --gaps LATENCY.txt]" >&2; exit 2 ;;
esac
