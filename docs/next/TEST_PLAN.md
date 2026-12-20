# TEST_PLAN — what is tested, how, and what "green" means (Sprint 0)

Baseline facts: AUDIT_REPORT.md §7 (coverage table) and BUILD_MATRIX.md §4–§6 (measured
results on 2026-12-19). Entry point: `scripts/test-all.sh [--full]`.

## 1. Test pyramid

| Tier | Suite | Where | Count (e74136f) | Runs on | Runner |
| --- | --- | --- | --- | --- | --- |
| L0 static | `scripts/check-pr-hygiene.py` (DCO, SPDX, patch manifests), `scripts/check-translations.py`, `tests/android/test_translations.py` | repo | 15 translation tests | any | `test-all.sh` |
| L0 unit (host) | `tests/host/*.py` (21 files), `gpu/perf/test_*.py` | Python | 21 + 12 (1 skip) | any | `test-all.sh` |
| L0 unit (host) | `scripts/test_*.py` | Python | 5 files | POSIX (Windows: semantics failures) | `test-all.sh` |
| L0 unit (Java) | `tests/android/*.java` + `tests/host/*.java` via `scripts/test-java-host.sh` | JVM | 41 classes | any with JDK + android.jar | `test-all.sh` |
| L0 unit (Go) | `tools/fwprep` `./with-apfs.sh vet/test ./...` | Go 1.26 cgo | 71 files, 2 packages + go-apfs reader | Linux container (Docker) | `test-all.sh` |
| L0 shell | `tests/host/triagelogtest.sh` | sh | 1 | POSIX / Git Bash | `test-all.sh` |
| L1 host binaries | `tests/host/*.cpp` (92), `*.c`/`*.m` (6 files) via `scripts/test-host.sh` | C++/C/ObjC host libs, arm64 Linux/Android | 109 program entries in the two lists (`PREBUILT_TESTS` 20 + `HOST_TESTS` 89, some shared) | arm64 Android device (`IDROID_TARGET=shell|app`) or arm64 Linux (`local`) | `test-all.sh --full` |
| L2 guest | `tests/guest` (89 arm64e programs) via `scripts/test-guest.sh` | iOS SDK (macOS), run under ikernel | 89 | arm64 device | `test-all.sh --full` |
| L2 ABI | `tests/abi` (137 XNU records) via `scripts/test-abi.sh` | iOS SDK + Mac XNU records | 137 records, `deviations.txt` | arm64 device vs kept records; `xnu`/`record` on a Mac | `test-all.sh --full` (device only) |
| L2 GPU | `scripts/test-gpu.sh`, `gpu/tests/*.sh`, `gpu/perf/*` | device + GPU host | metaltri, stress, perf | GPU device | `benchmark.sh`, `test-gpu.sh` |
| L3 end-to-end | `scripts/demo.sh`, `scripts/validate-run.sh`, `scripts/triage-log.sh` | device | boot to SpringBoard, panel PNG, triage | device | `validate-run.sh` |

## 2. What each tier must prove

- **L0** — every host-side decision (path parsing, image/format code, registry, firmware
  data rules, Java app logic, translations, Go fwprep) is covered without hardware. Green =
  all suites exit 0.
- **L1** — the kernel's host-side libraries behave as the guest expects: Mach ports, VM,
  shared memory, locks (`locktest` last, prints `done`), kevents, signals, sockets, paths,
  credentials, sandbox, task/thread info, timers, qos, workqueues, memory objects.
- **L2 guest** — each guest program prints `done` when everything held; one ikernel per
  test (`scripts/test-guest.sh`).
- **L2 ABI** — every `tests/abi` program's record under ikernel equals the XNU record in
  `tests/abi/expected/`, except lines listed with a reason in `tests/abi/deviations.txt`
  (`scripts/abi-compare.py`). A new deviation needs a `deviations.txt` entry in the same PR.
- **L2 GPU** — `metaltri` draws a triangle and reads it back; `gpu/tests/stress.sh`;
  `--record` runs the bundle against a recorded device (`gpu/record/adreno840.igdv`) with no
  host, proving the bundle loads and creates a device.
- **L3** — a boot reaches SpringBoard, the panel link produces a frame, and the log
  triage has no unexplained crash kinds (DEVICE_MATRIX.md §5–§6).

## 3. Measured Sprint 0 baseline (see BUILD_MATRIX.md §5–§6 for commands and logs)

| Suite | Result | Note |
| --- | --- | --- |
| translations | 15/15 OK | |
| check-translations | OK | `values-tr` 626/672, `values-vi` 672/672, `values-zh` 663/672 present (partial allowed) |
| gpu/perf | 12 OK, 1 skipped | |
| tests/host Python | 62 run: 30 pass, 18 fail, 14 error, 18 skip | Windows: POSIX/shell/fixture assumptions (XFAIL in `test-all.sh`, matched exactly) |
| scripts Python | 57 run: 45 pass, 2 fail, 10 error | Windows: wrapper tests assume a POSIX runner (XFAIL, matched exactly) |
| Java host | 41 classes: 36 pass, 5 fail | Windows: POSIX permissions / symlink (`SileoBootstrapTest`, `BundleAssetsTest`, `PosterCacheTest`, `IpaPayloadTest`, `IosFileTreeTest`); `HostPrivilegeTest` passes after the Windows `;` classpath fix (XFAIL, matched exactly) |
| triagelogtest.sh | ok | |
| fwprep Go (Linux container) | PASS | `vet`, `test ./...`, `go-apfs` reader tests |
| tests/host C++, tests/guest, tests/abi | **not run** | no device, no macOS |

Interpretation: the Windows failures are environment semantics, not code regressions (each
failure was traced to POSIX file modes, symlinks or `sh` stubs; see BUILD_MATRIX §5). On a
Linux/macOS runner the same suites are expected green; that expectation is unverified here
and is the first thing Sprint 1 CI must measure.

### 3.1 Linux CI result (Sprint 1, `.github/workflows/next-ci.yml`, job `linux`)

Measured on `ubuntu-24.04` for `fd6b3a6` (run `50634900841`; same result on `5084e3c`,
`9a6ca41`, `36b60a3`): job `linux` = **success** — `scripts/test-all.sh` (host suites),
`scripts/build-all.sh` (ikernel arm64, fwprep arm64, APK release check) and
`scripts/benchmark.sh --host`. So the suites the Windows job pins as XFAIL are green on a
POSIX runner: the 5 Java classes (`SileoBootstrapTest`, `BundleAssetsTest`, `PosterCacheTest`,
`IpaPayloadTest`, `IosFileTreeTest`), the Python `tests/host` and `scripts` failures, and
`HostPrivilegeTest` with the `:` classpath. The job log is private on a fork; the green
check is the evidence.

The Windows job is still red at `Java host tests` (see BUILD_MATRIX §5.1) — a runner-SDK
problem, not a suite result.

## 4. Known gaps (from AUDIT_REPORT §7 and this run)

1. No Windows CI runner upstream (`.github/workflows/` has none): the Windows path is proven
   only by this audit. The fork adds `.github/workflows/next-ci.yml` (windows-latest pins
   the 36/41 Java baseline, builds kernel + fwprep + APK; ubuntu-24.04 runs `test-all.sh`).
   First real run pending push — the Linux run is what confirms the XFAIL suites are green
   on a POSIX host.
2. `scripts/test-host.sh` / `test-guest.sh` need an arm64 host or device; no emulator run
   was recorded here (Docker is linux/x86_64, cannot execute arm64 ikernel natively).
3. `test_bench_compare.py` and `test_host_wrapper.py` execute shell scripts via
   `subprocess`: Windows `CreateProcess` cannot run them (WinError 193); they need a POSIX
   runner or WSL (blocked on the audit machine).
4. ABI records are only regenerated on a Mac with the Xcode 27 SDK; drift is caught only by
   running `scripts/test-abi.sh` on a device.
5. No test exercises a full `fwprep install` against a real IPSW (needs ~11 GB download and
   an arm64 host).

## 5. Regression gates for iDroid Next

| Gate | Command | Blocking |
| --- | --- | --- |
| Host suites (all) | `scripts/test-all.sh` | yes, on the CI OS that runs them |
| PR hygiene | `python scripts/check-pr-hygiene.py --base BASE --head HEAD` | yes |
| Kernel build + APK | `scripts/build-all.sh` | yes |
| Device smoke | `scripts/validate-run.sh` on the reference device | yes for release candidates |
| Performance | `scripts/benchmark.sh --compare ROOT BASE HEAD --rounds 10 --limit 15` | regression > 15% on median and fastest run blocks release (PERFORMANCE_PLAN.md) |
| GPU patches | `scripts/test-gpu-patches.sh` | yes when `gpu/patches/**` changes |

## 6. Diagnostics report (from `validate-run.sh`)

Produced per run: `build/logs/run-<ts>/device-check.txt`, `panel.png`, `logs/ikernel.log`,
`logs/triage.txt`, `logs/gpu-host.log`, `logs/getprop.txt`, `logs/logcat.txt`. The summary
format is DEVICE_MATRIX.md §6. `scripts/triage-log.sh` kinds: guest crashes (fault /
breakpoint), aborts with a reason, library messages, processes ended by another guest's
SIGKILL (launchd/RunningBoard housekeeping), host signal observations, reported faults
(`os_fault_with_payload`), display/GPU lines, jetsam, links that did not come up.

## 7. Test-writing rules (from upstream practice)

- One host test program per behaviour in `tests/host/<name>test.cpp`, listed in
  `scripts/test-host.sh` `HOST_TESTS` (one name per line — concurrent PRs do not collide);
  `PREBUILT_TESTS` stays sorted; `locktest` stays last and prints `done`.
- ABI tests: one source built twice (iOS + macOS XNU); deviations only in
  `tests/abi/deviations.txt` with a reason.
- Guest tests: self-checking, print `done`.
- New `.py`/`.sh`/`.c`/`.cpp`/`.java`/`.go` files need an SPDX header line (GPL-3.0-or-later
  for this tree; MIT for `tools/fwprep/aea` derived files) or `check-pr-hygiene.py` fails.
