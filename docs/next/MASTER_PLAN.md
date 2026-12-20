# MASTER_PLAN — iDroid Next engineering plan (Sprint 0 deliverable)

Owner: ho'jayin (Lazizbek5777). Base: `tiann/iDroid` at `e74136f` (upstream `v0.11.0-30`,
1290 commits), fork `Lazizbek5777/idroid-next`, branch `main`, remotes `origin` (fork) and
`upstream` (tiann/iDroid). Companion documents (all in `docs/next/`):

| Document | Answers |
| --- | --- |
| `AUDIT_REPORT.md` | what upstream is, measured; what must not break; risks |
| `BUILD_MATRIX.md` | what each OS can build; measured builds and tests on the audit machine |
| `ARCHITECTURE.md` | layers, invariants, five frozen interfaces, module ownership |
| `DEVICE_MATRIX.md` | hardware requirements, GPU support, qualification, first run, report format |
| `FIRMWARE_DESIGN.md` | IPSW → root pipeline (`fwprep`), formats, limits, Next changes |
| `GPU_DESIGN.md` | Metal→Vulkan model, driver selection, Adreno-first plan |
| `TEST_PLAN.md` | test tiers, measured baseline, gaps, gates |
| `PERFORMANCE_PLAN.md` | metrics, tools, procedure, budgets |
| `ROADMAP.md` | phases 0–8, P0/P1/P2, release criteria, v0.1.0 Developer Preview |

## 1. Goal

Run unmodified iOS (27.2.1, iPhone14,7 firmware) on as many arm64 Android phones as
possible — **Snapdragon/Adreno first** — inside an ordinary app, no root, no flashing, with
a repeatable build, test and release process that a small team can run.

Non-goals for v0.1.0: upstream feature parity beyond the Home Screen + basic apps; flashing
or rooting; shipping Apple software (the app downloads the IPSW from Apple; Apple's licence
applies); CPU emulation.

## 2. Starting position (facts, not plans)

- Code: ~1 409 files / ~370k lines — kernel 126 source files 71 225 lines (129 files incl. build files), app 148 Java
  files (140 under `app/src`, 42 713 lines), `gpu/patches` 179 patches / 79 595 lines, `tools/fwprep` 71 files, guest 41,
  `tests/guest` 89, `tests/host` 145, `tests/abi` 137 (AUDIT_REPORT §2).
- Upstream CI: 8 workflows; `test.yml` jobs plan, checks, build-ikernel, build-host,
  scripts, fwprep (ubuntu-24.04-arm), local (arm), guest-kept, guest-build (xcode-27),
  guest (arm); `apk.yml` on ubuntu-24.04 + xcode-27. **No Windows runner.**
- Audit machine (Windows 11 x86_64, Git Bash): ikernel PASS, fwprep Android PASS, APK PASS
  (10 674 344 B, version `0.11.0-30-ge74136f`, code 1290); fwprep Go suite PASS in a Linux
  container; host Python/Java suites green except POSIX-semantics cases on Windows; no
  device, no Rust, no WSL, no macOS (BUILD_MATRIX §4–§6).
- GPU: upstream supports Adreno (test phone Adreno 840; Adreno 740 through Turnip), Mali
  (G715, G78, G2 Ultra NX, G925, G615), PowerVR C/D series; Android 11+ required
  (KNOWN-ISSUES GPU).

## 3. Corrections to the original plan (decided, with reasons)

| Original assumption | Reality (upstream code) | Decision |
| --- | --- | --- |
| "Adreno-only, system driver enough" | Adreno 740's Qualcomm driver is below metal2vulkan's floor → Turnip via libadrenotools + 1 Mesa patch; GPU host needs Android 11+ | Adreno-first = keep `SYSTEM` first, `TURNIP` as carried fallback, track pins in `gpu/sources.lock` (GPU_DESIGN §3) |
| "Build everything on any host" | Metal bundle + guest services need the iOS SDK (macOS); GPU host needs Rust + Android target; host `fwprep` needs a C compiler; ABI records need a Mac | Per-OS build matrix (BUILD_MATRIX §2); Windows covers kernel + fwprep(android) + APK; macOS/Linux arm64 for the rest |
| "One toolchain, Linux dev env" | ho'jayin's machine is Windows; the tree is POSIX sh + Go + CMake + JDK | `scripts/next-win-env.sh` (SDK/NDK 29, Go, CMake/Ninja, zip/javac shims, `MSYS_NO_PATHCONV`) + wrapper scripts; upstream scripts untouched |
| "Firmware pipeline is simple unpack" | AEA decrypt, UDIF (64 MiB chunk cap), APFS via patched `go-apfs` (3 patches, `-F 0`), in-place dyld cache patch with a versioned list (`phone-10`) | Firmware design documented; changes only as data or versioned lists (FIRMWARE_DESIGN §4, §6) |
| "Kernel is a VM/interpreter to optimize" | ikernel is a native Linux program; each iOS process is a Linux fork; fast path is `entry.S` for two time calls; IPC is a futex-locked shared arena | Optimize syscall classes and IPC paths, never add per-wake allocation (PERFORMANCE_PLAN §5) |
| "v0.1.0 is the first runnable build" | Upstream already releases v0.11.0; the fork is a derivative, not a rewrite | v0.1.0 **Developer Preview** = first tagged fork build on the unified interface (ROADMAP §5) |

## 4. The unified script interface (implemented, Sprint 0)

All in `scripts/`, POSIX `sh`, SPDX `GPL-3.0-or-later`, LF; they source
`scripts/next-win-env.sh` (no-op off Windows) and call upstream scripts:

| Script | Does | Verified on Windows |
| --- | --- | --- |
| `setup-dev.sh [--check|--install]` | toolchain check; apt/brew install on Linux/macOS | ready, 0 missing |
| `audit.sh [--json]` | read-only inventory + readiness verdict | READY; JSON valid |
| `next-win-env.sh` | SDK/NDK/CMake/Ninja/Go/shim paths, `MSYS_NO_PATHCONV` | sourced by all |
| `build-android.sh` | `scripts/build.sh` (ikernel → build/android) | PASS (19 414 520 B) |
| `build-host.sh` | host `fwprep` (needs C compiler) | exits 1 with container hint (expected) |
| `build-firmware-tools.sh [android|host|both]` | `tools/fwprep` (Windows: android with `C:/` output path) | android PASS (8 363 024 B) |
| `build-all.sh` | kernel + firmware tools + APK with release check, logs in `build/logs/` | PASS (with `IDROID_SKIP_KERNEL=1` reuse) |
| `package-apk.sh [--release-check]` | `scripts/build-apk.sh`; release check: required libs present, optional GPU libs warned | PASS, 10 674 344 B, 4 required entries |
| `test-all.sh [--full]` | host suites (translations, gpu-perf, java, host-python, scripts-python, triage, fwprep-go in Docker); `--full` adds device suites when a device is attached | see §6 |
| `benchmark.sh [--host|--compare …|--gaps …]` | host gate (`gpu/perf`, bench-compare); device compare/gaps | host gate OK (Windows note) |
| `test-java-host.sh` | the CI "Java unit tests" job locally (platform jar `android-37.0` first; hidden-api stubs the jar already declares are skipped) | 36/41 pass on Windows (5 POSIX-only classes); Linux CI: all 41 + `HostPrivilegeTest` pass |
| `ci-sdk.sh` | idempotent SDK pieces for CI (NDK 29, platform 37.0, Windows build-tools) | no-op when present |
| `install-device.sh [--start]` | adb install + arm64 check + phantom-process switches | requires device |
| `collect-logs.sh [OUT]` | ikernel.log / gpu-host.log / logcat / getprop + `triage-log.sh` | offline mode OK |
| `device-check.sh` | requirements PASS/FAIL per line | requires device |
| `validate-run.sh` | device-check + panel shot + logs + summary | exits 2 without device |
| `clean.sh [--all|--logs]` | build/ (or build+work) | — |

## 5. How the project works (process)

- **Upstream first**: rebase `main` on `upstream/main` daily (`AUDIT_REPORT §11`: upstream
  merges several PRs a day); Next changes are additive files under `scripts/`, `docs/next/`
  and later `next/`; touching an upstream file needs a reason and a commit upstream could take.
- **DCO**: every commit `git commit -s` (`Signed-off-by:`); `scripts/check-pr-hygiene.py
  --base BASE --head HEAD` must pass (SPDX on new sources, patch manifests, unnumbered patch names).
- **Branch policy**: `main` = tracked upstream + Next layer; work on `next/<topic>`; PRs
  into `main`; `upstream` remote never pushed to.
- **Evidence rule**: every claim in `docs/next/` names command + machine (BUILD_MATRIX is
  the model). Unmeasured = "not measured", never a number.
- **Roles** (small team, one person can hold several): kernel, firmware, gpu, app, build/CI,
  device lab (one reference Adreno 740/840 phone + one Mali phone).

## 6. Sprint 0 result (2026-12-19)

Done: repo + fork (`origin`), Go 1.26.12 + NDK 29.0.14206865 in the workspace, LF
normalization (`.gitattributes`, fixes the CRLF failure of `with-apfs.sh` in Linux), 10
Sprint-0 documents, unified script interface (15 scripts), `test-java-host.sh`, fwprep Go
suite PASS in Docker, ikernel/fwprep/APK built and release-checked.

Open (needs hardware/OS the audit machine lacks): Android device runs (tests/host C++,
tests/guest, tests/abi, device-check, validate-run), GPU build (Rust) and bundle (macOS),
`fwprep host` (C compiler).

Closed since (Sprint 1): CI for the fork (`.github/workflows/next-ci.yml`: linux job green
— the Windows-failing Python/Java suites pass on POSIX; windows job pins the 36/41 Java
baseline and builds kernel + fwprep + APK), `fwprep verify -root` with Go tests,
`Gpu.java` failed-probe cache with a `GpuDriverTest` case. Still open: a device for
`validate-run.sh` / DEVICE_MATRIX / PERFORMANCE_PLAN baseline.

## 7. Phases 0–8 (summary; detail in ROADMAP.md)

| Phase | Name | Exit criterion |
| --- | --- | --- |
| 0 | Audit & Sprint 0 | this document set + unified scripts + green host baseline (done) |
| 1 | CI for the fork | Windows + Linux jobs run `test-all.sh` and `build-all.sh`; all green on POSIX |
| 2 | Device lab | reference Adreno phone qualified (DEVICE_MATRIX §4), `validate-run.sh` PASS, first performance baseline recorded |
| 3 | Kernel fast paths | syscall class profile from `bench.c`; at least one measured improvement, no regression > 15 % |
| 4 | Firmware tooling | `fwprep verify`, device profile table, full install on device measured |
| 5 | GPU Adreno path | driver matrix per SoC measured; Turnip fallback verified on Adreno 740; failed-probe cache |
| 6 | App & packaging | release-signed APK with GPU libs; first-run flow measured on 3 devices |
| 7 | Stabilization | crash triage zero unexplained kinds on reference devices; performance gates in CI |
| 8 | v0.1.0 Developer Preview | release criteria in ROADMAP §5 met; tag `v0.1.0-next.1` on the fork |

## 8. Risks (top 5, from AUDIT_REPORT §9–§10)

1. Upstream velocity: rebase daily; Next layer additive only.
2. No device in this workspace: every device-dependent claim is open until Phase 2.
3. GPU stack needs Rust + macOS + a real GPU phone: schedule Phase 5 after the device lab.
4. Windows semantics gaps (POSIX tests): CI on Linux/macOS is the source of truth; Windows
   is a build host, not a test oracle.
5. Apple licence / firmware redistribution: never ship firmware; the app downloads from
   Apple; docs say so (README).

## 9. Decisions log

| Date | Decision | Why |
| --- | --- | --- |
| 2026-12-19 | Fork `Lazizbek5777/idroid-next`, `main` tracks upstream `e74136f` | derivative, not rewrite |
| 2026-12-19 | Wrapper scripts instead of editing upstream scripts | rebase-safe; upstream could take them later |
| 2026-12-19 | `.gitattributes` LF for all text | CRLF broke `with-apfs.sh` `patch -F 0` in Linux |
| 2026-12-19 | Go 1.26.12 installed project-local (`.tools/go`), not system-wide | no admin, reproducible path |
| 2026-12-19 | Adreno-first = SYSTEM driver first, Turnip fallback carried | upstream evidence on Adreno 740/840 |
| 2026-12-19 | Windows is a build host only; tests oracle = Linux/macOS CI + device | measured POSIX-semantics failures |
