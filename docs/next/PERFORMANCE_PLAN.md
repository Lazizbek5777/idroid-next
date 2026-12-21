# PERFORMANCE_PLAN — how performance is measured and protected (Sprint 0)

Nothing in this document is a performance number: the audit machine has no device and
Docker is x86_64. What is fixed here is the method and the tools that already exist in the
tree, so Sprint 1 measures on real hardware against the same procedure.

## 1. What upstream measures (code, not claims)

| Tool | Path | Measures |
| --- | --- | --- |
| `bench` guest program | `tests/guest/bench.c`, put in the root at `/usr/local/bin/bench` by `scripts/run.sh` | per-operation timings of ikernel fast paths (prints `<name> <ms> ms` lines and `done`) |
| `bench-compare.py` | `scripts/bench-compare.py` | runs two ikernel binaries (BASE, HEAD) on the same root, N rounds alternating `BASE HEAD HEAD BASE`, flags an operation as slower when **both** HEAD median and HEAD fastest run are more than `--limit` (default 15 %) above BASE; exit 1 on regression or invalid run; Markdown table to `--summary` |
| `bench-watchers.sh` | `scripts/bench-watchers.sh` | kevent-watcher workload: eight idle guest processes watch SIGUSR1 while a workload runs (from an arm64 Mac over a guest SSH wrapper; compiles `tests/perf/kqidle.c`) — wakeup cost under load |
| GPU perf | `gpu/perf/present.py`, `gaps.py`, `drag.sh`, `app-drag.sh`, `cpu.sh`, `boot-wait.sh` | ready→present waits per frame, long presentation gaps (`--min-ms`), drag frame pacing, CPU time, boot-to-SpringBoard wait |
| GPU host perf tests | `tests/host/gpuperftest.cpp`, `tests/host/framepacetest.cpp`, `frametracetest.cpp`, `displayrefreshtest.cpp`, `cputopotest.cpp` | host-side counters and pacing (arm64 device) |
| Triage | `scripts/triage-log.sh` | crash kinds per boot (a performance run with crashes is invalid) |

## 2. Host-side gate (works without a device)

`scripts/benchmark.sh` (default `--host`): runs `gpu/perf` unit tests (12 tests, 1 skipped)
and, on a POSIX host, `tests/host/test_bench_compare.py` (7 tests) — the synthetic-timing
gate of `bench-compare.py` (valid run, regression, improvement, invalid timing, invalid
`--limit`, etc.). On Windows the gate tests cannot run (they execute stub shell scripts via
`CreateProcess`): `benchmark.sh` then checks `bench-compare.py` syntax + `--help` and says
so. Measured on Windows 2026-12-19: `gpu-perf` 12 OK 1 skip; `bench-compare` gate tests
fail with `WinError 193` (environment, not code).

`scripts/benchmark.sh --compare ROOT BASE HEAD [--rounds N] [--limit PCT]` is the device
regression gate and is run unchanged from upstream.

## 3. Metric definitions (frozen for reports)

| Metric | Definition | Tool | Target (to be set by measurement) |
| --- | --- | --- | --- |
| Boot to SpringBoard | seconds from ikernel start to first panel frame showing the Home Screen | `gpu/perf/boot-wait.sh`, log timestamps | first boot ~10 min (system app install); later boots < 60 s (README) |
| Fast-path syscall | ns per call of time calls answered in `entry.S` (no context save) | `tests/guest/bench.c` | no regression > 15 % (bench-compare) |
| Slow-path syscall | µs per call of a generic Mach trap through `idroid_fast_svc_dispatch` | `bench.c` | same gate |
| Frame present | ready→present wait per frame, median and p95 | `gpu/perf/present.py`, `gaps.py` | p95 ≤ 1 refresh interval at the panel rate; gaps ≥ 50 ms counted |
| Frame rate | displayed frames / second during drag | `gpu/perf/drag.sh`, `app-drag.sh` | up to panel refresh (120 FPS claimed by README; measure per device) |
| CPU time | host CPU seconds of ikernel + gpu-host during a drag | `gpu/perf/cpu.sh` | no regression > 10 % release-over-release |
| Wakeup under load | workload time with 8 idle kevent watchers (`kqidle`) | `bench-watchers.sh` | no regression > 15 % |
| Thermal | device skin temperature / CPU freq during a 10-minute run | device sensors (`adb shell dumpsys thermalservice`), frame-rate floor | no throttling below the frame-rate floor |

All numbers must be reported with: device model, SoC, Android version, kernel version,
driver (`system|turnip|panvk`), firmware build (24B156), ikernel git commit, rounds, and
whether the run was on battery or charging.

## 4. Procedure (Sprint 1+, on the reference device)

1. `scripts/device-check.sh` — PASS.
2. `sh scripts/benchmark.sh --host` on the build machine (gate tests).
3. Device: push the two ikernels as `BASE` and `HEAD` beside a root with
   `/usr/local/bin/bench` (`scripts/run.sh` installs it), then
   `sh scripts/benchmark.sh --compare ROOT BASE HEAD --rounds 10 --limit 15 --summary bench.md`.
   Run with the screen on, fixed brightness, airplane mode with Wi-Fi on (no cellular),
   device not charging, 10-minute soak first (thermal steady state).
4. GPU: `gpu/perf/drag.sh` → `gpu/perf/gaps.py latency.txt --min-ms 50`; `present.py` for
   ready→present; `cpu.sh` for host CPU.
5. Attach `bench.md`, the gap summary and the triage table to the run report
   (DEVICE_MATRIX.md §6).

## 5. Performance budget for iDroid Next (qualitative, Sprint 0)

- **No slow-path growth per syscall.** Every new feature must say which syscall class it
  touches and why it cannot be on the fast path. `mach_absolute_time` /
  `mach_continuous_time` stay in `entry.S`.
- **No per-wake allocation.** `WakeBatch` and `IpcHold` exist to avoid it; new IPC work must
  reuse them.
- **No lock held across guest faults** (`ARCHITECTURE.md` §6).
- **GPU**: first try the device's own driver (`SYSTEM`), then the adapter, then Turnip; a
  Turnip-only regression is a Mesa pin change (`GPU_DESIGN.md` §3).

## 6. Known measurement limits on the audit machine

- No Android device → none of the device metrics above were measured here.
- Docker is linux/x86_64: `ikernel` (arm64) cannot run in it natively; no emulator run was
  recorded.
- Windows `subprocess` cannot execute the shell stubs `test_bench_compare.py` uses; the
  gate test needs Linux/macOS CI or a device.

## Frame rate: 120 Hz device, slow guest animation (AppDroid, 2026-12-21)

Measured on Xiaomi 13 Lite (1080x2400, modes 60/90/120 Hz, `peak_refresh_rate=120`). The
performance overlay (`Settings > Performance`, file `files/perf-overlay`) showed
`Mode 60 Hz | Req 60 Hz` while the phone itself ran at 120 Hz. Causes, in order:

1. **Artificial 60 Hz beat.** On the CPU path `Kernel.boot` passed `--refresh` only when the
   user chose 60/30 Hz; with Auto it left ikernel's 60 Hz default. `PanelView.applyRate`
   then asked the window for a 60 Hz mode from that reported beat. The GPU path already used
   the screen's rate.
2. **CPU-rendered guest at 2x.** The Windows APK has no `gpu-host`, so iOS draws 780x1732
   pixels on the CPU and sends each frame through the panel link. Guest frames during the
   same swipe sequence: 8 (60 Hz beat), 13 (120 Hz beat), 10 (`--no-frame-pace`); a 320 pt
   framebuffer gave 35 but lost app icons. Full 120 Hz is not reachable on this CPU path.
3. **No automatic performance feedback.** Battery saver was capped, but heat and the rate
   actually delivered were not consulted; the app kept requesting an unsustainable rate.

Fix: `FrameRatePolicy` combines the screen's fastest allowed mode, the user's choice,
battery saver, `PowerManager` thermal status and the rate the guest has actually sustained.
`PanelView.applyRate` now asks the **window** for the screen's own fastest mode regardless of
the guest's beat, so Android's sheets, dialogs and animations run at 120 Hz on this phone;
only the GPU layer follows the guest's beat. `PanelView` samples delivered frames every 2 s,
steps 120 -> 90 -> 60 when three samples are below 65 % of the target and back up after 20 s
of good samples (60 s cooldown).

On the CPU path an unconditional 120 Hz beat was tried and rejected: boot took over two
minutes instead of ~40 s, and delivered frames only rose from 8 to 13 per swipe sequence.
`Gpu.cpuBootRate` therefore starts at ikernel's safe 60 Hz and raises the beat only after a
previous session has actually sustained the higher rate (stored in `sustained_hz`); a GPU
boot ignores and clears that CPU-only ceiling. Setting a manual rate clears it too. The
guest's beat is fixed at boot, so a raised rate needs a new boot to reach `--refresh`.
No main-thread render work was added: the link thread still copies and draws frames; the
sampler only reads counters.

After the fix the overlay reads `Mode 120 Hz | Req 60 Hz` on the CPU build: the app's own UI
is paced by the 120 Hz screen, while the guest keeps a beat it can actually hold. Full
120 Hz guest animation needs the GPU host built in macOS/Linux CI (Phase 2 of
`IOS_EXPERIENCE_PLAN.md`); on CPU rendering the guest remains CPU-bound.
