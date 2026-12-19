# ARCHITECTURE — iDroid Next (Sprint 0)

Status: baseline, derived from the upstream tree at `e74136f` (see AUDIT_REPORT.md).
This document fixes the vocabulary and the boundaries the Next layer is allowed to change.
Nothing here replaces upstream docs (`docs/architecture.md`); where they differ, the code is
the source of truth and this file is the summary.

## 1. What iDroid is, in one paragraph

An unmodified iOS user-space (dyld shared cache + system daemons + SpringBoard, from a real
IPSW) runs on an ordinary Android arm64 phone inside a normal app (`dev.idroid.panel`).
The XNU kernel is replaced by **ikernel**: a C++20 static arm64 Linux program that turns
every iOS process into a Linux `fork()` and every Mach/BSD call into a Linux syscall or a
shared-memory operation. The app owns no privileges: it starts `libikernel.so` (a renamed
`ikernel` binary) from its private directory, with the firmware root in its data dir.

## 2. Layers (bottom → top)

| Layer | Where | Language | Role |
| --- | --- | --- | --- |
| Host Linux kernel | Android device | — | scheduler, memory, futex, seccomp, binder, sockets |
| Trap / syscall demux | `kernel/entry.S`, `kernel/trap.cpp` | arm64 asm, C++ | `svc #0x80` from guest code → per-PC seccomp filter → `idroid_fast_svc_entry`; fast path for time calls |
| ikernel core | `kernel/main.cpp`, `proc.cpp`, `threads.cpp`, `vm.cpp`, `ipc.cpp`, `shm.cpp` | C++20 | process/thread model, Mach ports, VM, shared-memory arena with futex locks |
| Loader | `kernel/loader.cpp` | C++20 | maps the dyld shared cache at its unslid base, rewrites `svc` sites, PAC/LSE handling |
| Host link | `kernel/hostlink.h` | C++20 | 16-byte framed protocol (`IDFB`, `IDPW`, `IDSR`, …) over a Unix socket (private dir) or TCP loopback 27042 (dev) |
| GPU link | `kernel/gpu_link.h`, `gpu/` | C++20, Rust, C | `SOCK_SEQPACKET` ops (kHello/kOpen/kAttach/kMethod/kEventPort/…) to `gpu-host` |
| Firmware preparation | `tools/fwprep` | Go 1.26 (cgo) | IPSW members → root: AEA decrypt, UDIF/sparse images, APFS extract, dyld cache patch, IOKit registry, data volume, locale, launchd jobs |
| Guest services | `guest/`, `tests/guest/` | C/ObjC arm64e | audio, camera, DNS, installer, location, gamepad, panel — built with the iOS SDK |
| Android app | `app/` | Java 8 (no Gradle), JNI C | UI, firmware download/install, boot, panel rendering, input, GPU driver selection |
| Build/test | `scripts/`, `tests/` | sh, Python, CMake, Go | see BUILD_MATRIX.md and TEST_PLAN.md |

## 3. Process and memory model (the invariants)

1. **One iOS process = one Linux process.** `fork()` is the only process creation; iOS
   `posix_spawn`/`execve` land in `kernel/proc.cpp` hooks. `init_first` is pid 1 of the
   guest view; ikernel is a Linux subreaper so orphaned guests are reparented, not lost.
2. **Threads are Linux threads** with a guest-visible thread pointer in `x18` (Apple's
   platform register; Linux keeps `TPIDRRO_EL0` at zero). `kernel/threads.cpp` owns the
   thread-info block; `kernel/loader.cpp` rewrites `mrs xN, tpidrro_el0` to `mov xN, x18`
   in executable mappings and keeps the original sites for TSD reads.
3. **Shared memory is the IPC substrate.** `kernel/shm.cpp` is a single arena with
   `shm::Lock`/`Lock` futex-based locks and a quiesce protocol; `kernel/ipc.cpp` holds the
   `Ipc` object table (`kMaxIoObjects`), `IpcHold`, and `WakeBatch` for batched wakeups.
   Any change to object lifetime must go through `IpcHold`; no raw pointers across a wake.
4. **Time calls never trap to the slow path.** `mach_absolute_time` (-3) and
   `mach_continuous_time` (-4) are answered in `entry.S` with no context save.
5. **The dyld shared cache is mapped once, at slide 0**, with PAC keys off and rebases
   applied in place by `fwprep cache` (`patchCache`, `applyCodePatches`). The patch list is
   versioned (`phoneCachePatchVersion`, `watchCachePatchVersion`) and idempotent per version.
6. **No guest code runs on the host stack.** `entry.S` saves q0..q31 to `TH_FAST_Q`,
   switches to the host stack/TLS, calls `idroid_fast_svc_dispatch`, restores.

## 4. The five interfaces that must not break (from AUDIT_REPORT §5)

| Interface | File(s) | Why it is frozen |
| --- | --- | --- |
| Guest kernel ABI | `kernel/*.h`, `tests/abi/expected/` | 89 arm64e guest tests + 137 XNU records compare answers; a deviation must be listed in `tests/abi/deviations.txt` |
| Host link protocol | `kernel/hostlink.h` | app (Java) and ikernel speak the same 16-byte frames; adding an opcode is fine, changing a header is not |
| GPU link | `kernel/gpu_link.h` | `gpu-host` (Rust) and ikernel; `SOCK_SEQPACKET` ops are positional |
| Firmware root layout | `tools/fwprep/install.go`, `data.go` | the app's installer and `scripts/prepare-data.sh` both call `fwprep`; markers `.system-volume`, `.data-volume`, `System/Library/Caches/idroid/{registry.bin,registry.version,DeviceTree}` |
| APK asset contract | `scripts/build-apk.sh`, `app/src/.../Gpu.java` | library names `libikernel.so`, `libfwprep.so`, `libidroidpanel.so`, `libidroidrelay.so`, `libgpuhost.so`, `libreims_vgpu*.so`; assets `gpu/`, `gpu-watch/`, `gpu-mac/`, `NOTICES.txt` |

## 5. Boot sequence (measured from code, not assumed)

1. App starts `libikernel.so` with `--root <app data>/root --scratch … --panel-port 27042`
   (app target) or `scripts/boot.sh` runs it as the shell user from `/data/local/tmp/idroid`.
2. `ikernel` maps the root, opens the panel link (Unix socket in the private dir; TCP
   loopback only when asked), loads `System/Library/Caches/idroid/registry.bin` if present.
3. `launchd` (guest pid 1) starts; `fwprep job` has put iDroid's own daemons in its job
   cache; `fwprep data` has prepared the Data volume (directories, persona manifest, Setup
   Assistant finished, lock screen off unless `IDROID_LOCKSCREEN=1`, missing-hardware
   daemons off).
4. `SpringBoard` draws; frames go through the display link (`libidroidpanel.so` +
   `libidroidrelay.so`) or the panel link to `tools/panel.py`.
5. With a GPU: `gpu-host` is started beside ikernel, ikernel connects over `gpu_link`
   (`--gpu`), Metal calls are translated by `reims-vgpu` + `metal2vulkan` to Vulkan on the
   system driver, Turnip (`libvulkan_freedreno.so`, Adreno) or PanVK (`libvulkan_panfrost.so`,
   Mali) per `Gpu.java` `Driver`/`DriverMode`.

## 6. Concurrency and error rules

- Locks: `shm::Lock` (futex) and `kernel/lock.h`; no lock is held across a guest call that
  can fault. `locktest` runs last in `scripts/test-host.sh` and prints `done`.
- Wakeups are batched (`WakeBatch`); a wake must not allocate.
- Errors from guest syscalls are returned as negative errno in x0; host-side failures
  surface as the documented errno, never as a crash of ikernel.
- `fwprep` reports progress as `step NAME` / `progress N TOTAL` lines on stdout and the
  final `error …` line on failure (the app parses these; do not change the format).

## 7. What "iDroid Next" adds (boundaries for this derivative)

- **No fork of upstream semantics.** Next changes live in `scripts/` (unified interface),
  `docs/next/` (design + evidence), and later `next/` overlays for device profiles. Upstream
  files are only touched when a Next requirement cannot be met by a wrapper — and then as a
  separate, reviewable commit that upstream could take.
- **Device-agnostic first.** The baseline target is iPhone14,7 firmware (iOS 27.2.1, 24B156)
  on arm64 Android; Snapdragon/Adreno is the first optimized family (GPU_DESIGN.md §3),
  Mali/PanVK stays on the generic path.
- **Measured, not claimed.** Every number in `docs/next/` names the command and the machine
  that produced it (BUILD_MATRIX.md §4–§6 is the model).

## 8. Module ownership map (for the roadmap)

| Area | Upstream files | Next owner role |
| --- | --- | --- |
| Trap / fast path | `kernel/entry.S`, `trap.cpp` | kernel |
| IPC / shm / threads | `ipc.cpp`, `shm.cpp`, `threads.cpp`, `lock.h` | kernel |
| VM / loader | `vm.cpp`, `loader.cpp` | kernel |
| Host link | `hostlink.h`, `app/src/.../*Link*.java` | kernel + app |
| Firmware | `tools/fwprep/*.go` | firmware |
| GPU | `gpu/`, `kernel/gpu_link.h`, `app/src/.../Gpu.java` | gpu |
| App | `app/src/dev/idroid/panel/*.java`, `app/jni/*.c` | app |
| CI / scripts | `scripts/`, `.github/workflows/` | build |
