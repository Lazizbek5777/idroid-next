# GPU_DESIGN — Metal on Adreno/Mali through Vulkan (Sprint 0)

Source of truth: `gpu/README.md`, `docs/gpu/adreno-740-turnip.md`, `docs/gpu/mali-panvk.md`,
`gpu/sources.lock`, `gpu/patches/`, `kernel/gpu_link.h`, `app/src/dev/idroid/panel/Gpu.java`.
This document fixes the model and the Adreno-first plan for iDroid Next; the upstream notes
hold the root-cause detail.

## 1. Model

```
iOS process (Metal)  --IOKit-->  ikernel (gpu.cpp, gpu_link.h)  --SOCK_SEQPACKET-->  gpu-host (Android)
   reims-graphics.bundle          the accelerator's user clients    socket             libreims_vgpu.so
   (Metal driver, iOS arm64e)     maps memory the host grants                          metal2vulkan -> Vulkan
                                                                                        AHardwareBuffer -> app layer
```

- **Bundle** `reims-graphics.bundle` (arm64e, iOS SDK) is the guest Metal driver; it is
  placed in the root at `/System/Library/Extensions` and loaded for `RgfxAccelerator` in
  the registry. Built only with the iOS SDK (`scripts/build-gpu.sh bundle`).
- **ikernel** carries the bundle's calls unchanged over `gpu_link` (ops: `kHello=1`,
  `kOpen=2`, `kAttach=3`, `kMethod=4`, `kEventPort=5`, …). One connection opens the client
  (`kOpen`), others join it (`kAttach`); the client lives until one connection ends.
- **gpu-host** (`gpu/host`, Rust + C) owns the graphics device and draws each swap into an
  `AHardwareBuffer` delivered to the app's layer (`kernel/display_link.h`), no copy.
- **Translation**: `reims-vgpu` (host library) + `metal2vulkan` (Vulkan command translation,
  workarounds, feature floor, XR10 blends). Patches: `gpu/patches/` — reims-vgpu (62),
  metal2vulkan (113), mesa (1); pinned in `gpu/sources.lock` (reims-vgpu `35ae0d81…`,
  metal2vulkan `13d88d6e…`, libadrenotools `8fae8ce2…`, mesa `fe24cbae…`, panvk `f4343750…`).

## 2. Driver selection in the app (`Gpu.java`)

| Type | Values | Meaning |
| --- | --- | --- |
| `Driver` | `SYSTEM` ("the device's driver"), `TURNIP` ("Turnip"), `PANVK` ("PanVK") | which Vulkan driver `gpu-host` uses |
| `DriverMode` | `AUTO`, `TURNIP`, `PANVK`, `SYSTEM` | user preference (`gpu_driver_mode` in shared prefs) |
| `Probe` | `YES`, `EXPERIMENTAL`, `APPS`, `SERVICES`, `NO_HOST`, `REFUSED`, `FAILED`, … | what an attempt is allowed to check / what it reported |
| `Attempt(driver, small, adapt, probe)` | ordered list | `small` = the reduced-feature floor; `adapt` = the Vulkan 1.1/1.2 adapter (`libidroid_vulkan.so`) |
| `DRIVER` file | `gpu-driver` beside the root | the driver the last host that took a device had: `system` / `turnip` / `panvk` + stamp + mode; `promoteRemembered` moves it first when the stamp matches |
| `cpuChosen` / `cpuAllowed` | `no-gpu` file or user choice | whether an attempt that leaves iOS drawn on the CPU is allowed |

Ordering rules (from `attempts(...)`):

1. Each driver in policy order: full probe (`PANVK` starts `EXPERIMENTAL`, others `YES`;
   `appsOnly` → `APPS`).
2. For phone/pad: a `small` attempt for `SYSTEM`; for `PANVK` only when PanVK precedes
   System (explicit or remembered PanVK) — its small floor is the full-GPU attempt for
   drivers that only lack `shaderOutputLayer` or 1024-thread compute workgroups (e.g.
   Mali-G78).
3. With the adapter present on a phone: `SYSTEM small adapt APPS` before lower fallbacks.
4. Watch: `small APPS` per driver. Phone non-system: `small SERVICES`. Non-phone with
   adapter: `SYSTEM small adapt` (`YES` for Mac, `APPS` otherwise).
5. If CPU rendering is not allowed, attempts whose probe renders on CPU are removed.

## 3. Adreno (Snapdragon) path — the Next priority

Upstream evidence (`docs/gpu/adreno-740-turnip.md`): tested on Adreno 840 (Qualcomm driver,
Vulkan 1.4.295, Android 16) and the Turnip route is documented for Adreno 740. Turnip is
Mesa's Freedreno Vulkan driver built for Android as `libvulkan_freedreno.so`, loaded
through `libadrenotools` (`vulkan_shim.c`, `--driver`), with one Mesa patch (gralloc
modifier import) from `gpu/patches/mesa`.

| Device class | Expected default order | Notes |
| --- | --- | --- |
| Adreno 7xx (e.g. 740, Snapdragon 8 Gen 2) | `SYSTEM` (Qualcomm) full → `SYSTEM small` → `SYSTEM small adapt` → `TURNIP` | Turnip is the fallback when Qualcomm's driver fails metal2vulkan's floor or the adapter cannot bridge ordered attachment access |
| Adreno 8xx (e.g. 840, 8 Elite) | `SYSTEM` full (measured working upstream) → … → `TURNIP` | Qualcomm 1.4 driver passes the floor; keep Turnip as fallback |
| Older Adreno (6xx) | `SYSTEM small adapt` → `TURNIP` | adapter path first; Turnip may be the only Vulkan 1.3 route |
| Mali (G715, G78, G2 Ultra) | `PANVK` only when chosen/remembered, else `SYSTEM` | PanVK `libvulkan_panfrost.so` is `EXPERIMENTAL`; not a Next optimization target |

Next work items for Adreno (not done in Sprint 0 — no Rust toolchain, no device, no macOS):

1. **Device profile matrix** (DEVICE_MATRIX.md): SoC → Adreno model → expected driver order,
   filled from `gpu/perf` and `gpu/tests` runs on real phones.
2. **Turnip build pin** per Mesa commit (`gpu/sources.lock`); a Turnip regression is a pin
   bump + `scripts/test-gpu-patches.sh`.
3. **Probe result cache**: `gpu-driver` already remembers the working driver; extend to
   remember the *failed* probe reason per (device, driver, app version) to skip the
   expensive full probe on every cold start (app change, low risk).
4. **Frame pacing / present** on Adreno: `gpu/perf/present.py`, `gaps.py`, `cpu.sh`,
   `drag.sh` — collect before/after numbers on the reference device.

## 4. What cannot be built where (BUILD_MATRIX.md §2)

| Part | Needs | Windows | Linux x86_64 | Linux arm64 | macOS |
| --- | --- | --- | --- | --- | --- |
| `lib` (reims-vgpu host library, `gpu-host`, harness) | Rust (toolchain from the working copy) + aarch64-linux-android target | no | possible | yes | yes (CLT) |
| `bundle` (reims-graphics.bundle, arm64e) | iOS SDK (`xcrun -sdk iphoneos`) | no | no | no | **yes** |
| `driver` (Turnip/PanVK, `libidroid_vulkan.so`) | Mesa cross build | no | possible | yes | — |
| `host` record test (`gpu/record`) | NDK | no | possible | yes | — |

A runnable GPU APK therefore needs macOS (bundle) + Linux/macOS with Rust (host). The
Windows-built APK carries no GPU libraries: `package-apk.sh --release-check` prints them as
optional-absent warnings and `Gpu.java` falls back to CPU rendering where chosen.

## 5. Tests and gates

- Host: `tests/host/gpulocktest.cpp`, `gpuperftest.cpp`, `vulkanadapttest.c`,
  `vulkanshimtest.c` (C++/C, need an arm64 device: `scripts/test-host.sh`).
- Patches: `scripts/test-gpu-patches.sh` (series manifest, `Upstream-Status:` trailers,
  unnumbered `<slug>.patch` — enforced also by `scripts/check-pr-hygiene.py`).
- Device: `scripts/test-gpu.sh /usr/local/bin/metaltri` (draws a triangle, reads it back),
  `scripts/test-gpu.sh --script gpu/tests/stress.sh`, `scripts/test-gpu.sh --record …`
  (no host: bundle answered from `gpu/record/adreno840.igdv`).
- Perf: `gpu/perf/*.py|sh` (12 host unit tests pass, 1 skipped on Windows).
- Android 11+ is required for `gpu-host`; Android 12+ uses platform buffer IDs, Android 11
  assigns buffer IDs until the reader removes them (README of `gpu/`).

## 6. Security notes

- The GPU path runs a second Android process (`gpu-host`) beside ikernel; it is started by
  the app, same UID, talks only over the app's socket. No new permissions.
- `gpu_link` is a positional binary protocol: version it with a hello capability word
  before changing any op layout (frozen interface, ARCHITECTURE.md §4).
