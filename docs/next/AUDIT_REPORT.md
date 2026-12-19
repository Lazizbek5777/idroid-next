# AUDIT_REPORT — upstream source audit (Sprint 0)

Audit of `tiann/iDroid` as the base of **iDroid Next**.
Snapshot: `main` at `e74136f` (`v0.11.0-30-ge74136f`), 2026-12-19, 1 290 commits.
Method: full clone, file/line census, build attempts on the Windows host (see
[BUILD_MATRIX.md](BUILD_MATRIX.md)), reading of `docs/`, `gpu/README.md`, `AGENTS.md`, scripts and key
sources. Every number below is measured from the tree, not estimated.

## 1. Identity and licence

| Item | Value |
| --- | --- |
| Upstream | https://github.com/tiann/iDroid (GPL-3.0-or-later, trademark carve-out in `TRADEMARKS.md`) |
| Derivative | https://github.com/Lazizbek5777/idroid-next (this repository) |
| Firmware in repo | None. The app downloads iOS 27.2.1 (24B156) for `iPhone14,7` from Apple's CDN (~11 GB) |
| Contribution rules | DCO 1.1 (`git commit -s`), `SPDX-License-Identifier` on line 1 of every source file, clean-room policy (no Apple code, no APSL sources, no firmware blobs) |
| Upstream state at audit | 16 870 ★, 1 919 forks, 147 contributors, 345 open issues, 82 open PRs, 1 598 closed PRs |

Licence compatibility of every upstream component is documented in the root `LICENSE` and
`gpu/README.md` ("Licenses"): `gpu/patches/` and `gpu/bundle/compat/` are
`GPL-2.0-or-later OR LGPL-3.0-or-later`; `tools/fwprep/aea/` is MIT (blacktop).

## 2. Code inventory (measured)

| Area | Files | Lines | Language |
| --- | ---: | ---: | --- |
| `kernel/` (ikernel) | 126 | 71 225 | C++20, one `.S` (`entry.S`) |
| `app/` (Android app) | 148 Java | 42 713 | Java 8 target, plain javac + d8, no Gradle |
| `gpu/patches/` | 179 patch files | 79 595 | diff (reims-vgpu 62, metal2vulkan 113, mesa 1) |
| `tools/fwprep/` | 71 files (64 `.go`) | — | Go 1.26 + cgo (LZFSE, zlib) |
| `guest/` | 41 files across 10 dirs | — | Objective-C/C for arm64e iOS SDK, built with `xcrun` |
| `tests/guest` | 89 `.c`/`.m` | — | arm64e self-checking guest tests |
| `tests/host` | 145 files | — | C++ unit tests on device + Java/Python host tests |
| `tests/abi` | 137 files | — | Programs run on XNU and ikernel, records must agree |
| `tests/android` | 33 files | — | Java host tests of app logic |
| `spikes/` | 12 probes | — | Feasibility probes (`p0probe.c`, camera, avc, Mac probes) |

Totals for the whole tree: 1 409 tracked files, ~370 000 lines (C++ 112.7k, patches 79.6k,
Java 52.1k, Go 28.9k, C 27.5k, headers 13.3k, Python 9.7k, Objective-C 7.7k, XML 9.5k).

`kernel/` largest units: `iokit.cpp` 6 057, `bsd_net.cpp` 4 714, `ipc.cpp` 4 309,
`bsd.cpp` 4 207, `proc.cpp` 4 074, `bsd_fs.cpp` 3 259, `memobj.cpp` 3 021, `kevent.cpp` 2 828,
`signals.cpp` 2 320, `hostlink.cpp` 2 037, `mig.cpp` 1 961, `loader.cpp` 1 596, `iosurface.cpp` 1 548.
`app/` largest classes: `SettingsActivity.java` 3 252, `PanelView.java` 2 429,
`MainActivity.java` 1 406, `Kernel.java` 1 131, `Gpu.java` 976, `SetupActivity.java` 951.

## 3. Entry points and build targets

| Target | Entry point | Build |
| --- | --- | --- |
| `ikernel` | `kernel/main.cpp` → `install_seccomp()` → guest entry | CMake ≥ 3.22 + Ninja + NDK 29 (`scripts/build.sh`), 54 translation units, static arm64 |
| Android APK | `app/AndroidManifest.xml` (`dev.idroid.panel`), `MainActivity`, `SetupActivity` | `scripts/build-apk.sh`: aapt2 → javac (--release 8) → d8 → zip → zipalign → apksigner |
| `fwprep` (host + Android `.so`) | `tools/fwprep` CLI (`install`, `cache`, `registry`, `data`, `job`, `extract`, …) | `scripts/build-fwprep.sh [android\|host]`, cgo, `with-apfs.sh` patches `go-apfs` |
| `gpu-host` + `libreims_vgpu.so` + Metal bundle | `gpu/host/gpu-host.cpp`, `gpu/bundle` | `scripts/gpu-sources.sh` + `scripts/build-gpu.sh` (Rust nightly, Mesa, NDK) |
| Guest services | `guest/audio/idroid_audio.c`, `guest/installer/idroid-installd.m`, `guest/dns`, `guest/location`, `guest/panel`, `guest/share`, `guest/maps`, `guest/clipboard`, `guest/camera`, `guest/gamepad` | `scripts/build-*.sh` — **macOS + Xcode only** (`xcrun -sdk iphoneos`) |
| Docker image | `Dockerfile` (gcc:14 + golang:1.26, arm64 Linux) | `.github/workflows/docker.yml` → `ghcr.io/tiann/idroid` |

Generated tables in `kernel/gen/` (`trap_names.inc`, `mig_names.inc`, `island_phones.inc`) come
from `tools/gen_*_names.py` and Apple's open-source XNU tables (names only — allowed by the
clean-room policy).

## 4. Dependency pins (must be tracked, not upgraded blindly)

| Dependency | Pin | Where |
| --- | --- | --- |
| Android NDK | 29.0.14206865 | `scripts/build.sh`, `scripts/build-fwprep.sh`, `build-apk.sh` defaults |
| Android platform jar | android-37 / android-37.0 | `scripts/build-apk.sh` |
| Go | 1.26.0 (module directive) | `tools/fwprep/go.mod` |
| `blacktop/go-apfs` | v1.0.34 + 3 local patches (`go-apfs.patch`, `-owner`, `-meta`) | `tools/fwprep/with-apfs.sh` |
| `blacktop/lzfse-cgo` | v1.3.0 (cgo) | `go.mod` |
| `reims-vgpu` | `35ae0d81e4ed4563c852cbee201f7913cca32817` | `gpu/sources.lock` |
| `metal2vulkan` | `13d88d6e636b3b8052906604d8ec29a11eb212ec` | `gpu/sources.lock` |
| `libadrenotools` | `8fae8ce254dfc1344527e05301e43f37dea2df80` | `gpu/sources.lock` |
| `mesa` | `fe24cbaefe403aad62f8f4705612a68cbf68cc9a` | `gpu/sources.lock` |
| `mali-panvk` (PanVK) | `f43437501d8cd8c0733327adaf87d818d86ce64b` (r11) | `gpu/sources.lock` |
| Firmware | iOS 27.2.1 / 24B156 / iPhone14,7 (watchOS 27.2 / iPadOS 27.2.1 experimental) | `README.md`, `AGENTS.md` |

## 5. Interfaces that must not break

1. **Guest kernel ABI** — syscall/trap/MIG numbers and struct layouts as XNU defines them.
   Guarded by `tests/abi` (records captured from real XNU on a Mac, compared on ikernel) and
   `kernel/gen/*.inc`.
2. **Host link protocol** — `kernel/hostlink.h` (16-byte headers: `IDFB` frames, `IDTC` touches,
   `IDPW` panel power, `IDSR` sensors, `IDKB/IDMD/IDKK` input, `IDCX` colour matrix …). The app
   (`PanelView`, `DisplayLink`, `AudioLink`, `CameraLink`, `WifiLink`, `Haptics`, `Gamepad`) and
   `tools/panel.py` both speak it. Any change is a protocol version bump.
3. **GPU link** — `kernel/gpu_link.h`, `kernel/gpu.cpp` ↔ `gpu-host` socket; Metal bundle
   (`reims-graphics.bundle`) is built from patched upstream sources, so patch order in
   `gpu/patches/*/series` is part of the contract.
4. **Firmware root layout** — `System/Library/Caches/idroid/registry.bin`, `identity`,
   `idroid-tsd-<address>` sidecar files, `System/Cryptexes/App` layout. `fwprep` is the single
   source of truth (`AGENTS.md` rule).
5. **APK asset contract** — `build-apk.sh` packs `libikernel.so`, `libfwprep.so`,
   `libidroidpanel.so`, `libidroidrelay.so`, optional `libgpuhost.so`, `reims-graphics.bundle`,
   guest daemons under `assets/daemons`, `assets/audio`, `assets/gpu*`.

## 6. Concurrency, error handling, memory model

- **Process model**: every iOS process is a Linux process created by `fork`; kernel state
  (ports, messages, process table, IOSurfaces, memory entries) lives in one shared-memory arena
  (`kernel/shm.cpp`). `exec` retires sibling threads before replacing the guest image (#3634).
- **Locking**: `kernel/lock.h` — futex-based `Lock`/`Hold`, usable from the trap handler; a
  lock held > 5 s logs a diagnostic (treated as a kernel bug). Trap path must not hold locks
  across guest execution.
- **Traps**: `seccomp` filter keyed on the `svc #0x80` instruction address; the guest's PC is
  the demux key. Every new trap handler must tolerate re-entry from signals.
- **Errors**: `logf` to `files/ikernel.log`; guest crash reports in `app/.../AppCrashes.java`;
  `KNOWN-ISSUES.md` is the user-facing triage contract ("report without logs is closed").
- **Memory**: dyld shared cache rebased at slide 0 with `TPIDRRO_EL0` reads redirected to
  `ThreadHost::tsd`; arm64e PAC keys disabled (needs Linux 5.13+ or backported prctl);
  patched RX pages kept as file-backed memfds to make `fork` cheap (200 forks 1147 ms → 373 ms).
- **Observability**: `--log trap`, `kill -30 PID` guest stack dump, `scripts/sym.sh`,
  `scripts/triage-log.sh`, boot stats (`BootStats.java`), GPU frame traces.

## 7. Test coverage — what exists and what it needs

| Suite | Count | Runs on | Status at audit |
| --- | ---: | --- | --- |
| `tests/guest` (arm64e, self-checking) | 89 programs | Android device / arm64 Linux (`IDROID_TARGET=local`) | not run (no device) |
| `tests/host` C++ (device-side unit tests) | ~87 listed in `scripts/test-host.sh` | Android device | not run (no device) |
| `tests/abi` | 137 files | Mac records + device | not run (no device/Mac) |
| `tests/android` Java host tests | 41 classes | any JDK | 36 pass, 5 Windows-specific failures (see BUILD_MATRIX) |
| `tests/host` Python | 62 tests | Python 3 | 30 pass, 32 fail/error on Windows (POSIX/shell assumptions) |
| `scripts` Python unit tests | 57 tests | Python 3 | 45 pass, 12 fail/error on Windows |
| `gpu/perf` Python | 12 tests | Python 3 | 12 pass (1 skipped) |
| Translations | 15 tests | Python 3 | 15 pass |
| `triagelogtest.sh` | 1 | sh | pass |
| `tools/fwprep` Go tests | — | Linux/macOS + cgo | run in Linux container (see BUILD_MATRIX) |

Gap: there is **no CI job that runs on Windows**. That is the first CI gap iDroid Next must close
or explicitly document as unsupported.

## 8. Known issues carried over from upstream

From `KNOWN-ISSUES.md` at audit time (high level):

- Wi-Fi and cellular show off in iOS (traffic works through Android) — #96, #235.
- Network failures in some apps (`getaddrinfo` path) — #210.
- Photos full-size draws black — #193.
- Android edge gestures conflict with iOS edge swipes — #87.
- GPU support matrix is narrow and driver-dependent (Adreno mostly, selected Mali/PowerVR);
  CPU rendering is opt-in and slow.
- Devices without LSE atomics are permanently unsupported (#17); Linux kernel floor applies (#33).
- App Store IPAs are encrypted and will not run; only unencrypted builds install.

Open issue hotspots (by reactions): Mali GPU support #28 (29 👍), log handling #2044,
edge swipes/Settings stall #87, PowerVR floor #16, Safari/Google search stall #377,
video playback #1919, audio on SM8750 #327, multitasking restart #472.

## 9. Security risk register (for iDroid Next)

| Risk | Where | Mitigation / status |
| --- | --- | --- |
| Guest processes are not sandboxed (upstream acknowledges "nothing sandboxed") | `kernel/sandbox.cpp`, process model | Documented limitation; future work: per-process policy layer |
| Local control surface reachable from other apps | `kernel/hostlink.h` comment (#1521) | App uses a Unix socket in its private dir; TCP loopback only for dev tools |
| Firmware parser attack surface (AEA, APFS, dyld cache, device tree) | `tools/fwprep/`, `aea/` | Untrusted input: enforce size limits, path traversal/symlink checks, decompression bounds; add fuzz targets |
| `go-apfs` carries 3 local patches | `tools/fwprep/go-apfs*.patch` | Pin module checksum (`go.sum`), review patches on every bump |
| GPU patch stack (175 patches over 3 upstreams) | `gpu/patches/` | `scripts/test-gpu-patches.sh series`, `sources.lock` pins commits |
| Hidden Android APIs | `app/hidden-api`, `app/src` | Compile-only stubs verified not to leak into `classes.dex` (`build-apk.sh` check) |
| Debug-only paths in release | `--debug-mode`, `run-as` deploy paths | Must stay debug-build only; verify before release packaging |
| Signing key | upstream key is private | iDroid Next signs with its own key and its own package name (trademark rule) |
| Third-party licence notices | `NOTICES.txt` built by `build-apk.sh` | Keep generation in every APK build |

## 10. Highest-risk code areas (order for Sprint 1)

1. `kernel/trap.cpp` + `kernel/entry.S` — every guest syscall crosses here; seccomp per-PC
   demux, signal safety, x18/TLS handling.
2. `kernel/ipc.cpp`, `mig.cpp`, `mach.cpp` — Mach ports/rights/messages in shared memory; lock
   contention and lifetime bugs show up as SpringBoard restarts.
3. `kernel/threads.cpp`, `proc.cpp`, `signals.cpp`, `kevent.cpp` — fork/exec, thread retirement,
   workqueue; recent fixes (#3634, #3635) show this is where crashes concentrate.
4. `kernel/memobj.cpp`, `vm.cpp`, `shm.cpp` — VM entries, COW, shared arena layout.
5. `tools/fwprep/cache.go` + `data.go` — binary patching of Apple's shared cache; a wrong patch
   is a boot-loop that looks like a GPU/kernel bug.
6. `gpu/patches/metal2vulkan` (113 patches) — driver workarounds; the main performance and
   compatibility lever on Adreno.
7. `kernel/iokit.cpp` (6 057 lines) — device tree → registry → IOService matching; largest
   single file and the bridge to every hardware service.

## 11. Upstream velocity warning

Upstream merged ~1 600 PRs in 10 days (≈160/day) at audit time. A long-lived divergent fork
will conflict constantly. Policy for iDroid Next:

- Keep `upstream` remote and rebase the Next layer (`docs/next/`, `scripts/next-*`,
  `scripts/test-java-host.sh`, later `next/` code) on `upstream/main` daily.
- Anything that is a general fix goes upstream as a PR first; only derivative-specific work
  (naming, packaging, Windows support, Adreno tuning, extra diagnostics) lives on the fork.
