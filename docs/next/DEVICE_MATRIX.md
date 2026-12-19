# DEVICE_MATRIX — supported hardware, qualification and first run (Sprint 0)

Requirements are taken from upstream `README.md` (Requirements table), `KNOWN-ISSUES.md`
(GPU section) and the app's own check (`scripts/device-check.sh` mirrors it). "Qualified"
means measured on this project's audit hardware; "supported" means upstream reports it
working; "untested" means no evidence yet.

## 1. Hard requirements (all must hold)

| # | Requirement | Detail | Source | Checked by |
| --- | --- | --- | --- | --- |
| 1 | CPU | arm64-v8a with LSE atomics | README, ikernel uses LSE | `device-check.sh` abi/lse |
| 2 | Kernel | Linux 4.19+ without pointer authentication; with PAuth Linux 5.13+ or PAC key control backported (e.g. Android 5.10 GKI) | README | `device-check.sh` kernel |
| 3 | Android | 11+ for the GPU host; 13+ for the phantom-process switch (`device_config`); 12+ for `adb` wireless debugging; 10 = CPU rendering only | KNOWN-ISSUES GPU, demo.sh | `device-check.sh` android sdk |
| 4 | RAM | 6 GB minimum, 8 GB recommended; 4 GB experimental ("memory expansion" if offered) | README | `device-check.sh` ram |
| 5 | Storage | 50 GB free (less with a local IPSW) | README | `device-check.sh` free storage |
| 6 | GPU | Android 11+ and a GPU metal2vulkan's floor accepts (see §2); otherwise CPU rendering only, slow | KNOWN-ISSUES GPU | `device-check.sh` gpu + app probe |
| 7 | Firmware | iOS 27.2.1 (24B156) for iPhone 14 (`iPhone14,7`), downloaded from Apple during setup; Apple's licence applies | README | app first run |
| 8 | App | `dev.idroid.panel`, minSdk 26, targetSdk 37, arm64-v8a only | `app/AndroidManifest.xml` | `package-apk.sh` |
| 9 | Page size | 4 KiB pages assumed by upstream tests; 16 KiB devices are untested | — | `device-check.sh` page size |

## 2. GPU support status (upstream KNOWN-ISSUES.md, GPU)

| GPU family | State | Notes |
| --- | --- | --- |
| Adreno | Mostly supported | Test phone: Adreno 840. First-boot fix on 750, 825, 829, 830 in v0.2. Adreno 740 (Snapdragon 8 Gen 2): Qualcomm driver below the floor → draws through Mesa Turnip carried in the package (`docs/gpu/adreno-740-turnip.md`). Next priority (GPU_DESIGN.md §3). |
| Mali | Tested | Mali-G715 (Pixel 9a, 9 Pro XL), Mali-G2 Ultra NX (Dimensity 9600 Pro), Mali-G925-Immortalis (Xiaomi 15S Pro), Mali-G615 MC6 (moto edge 60 pro, driver r44p1). PanVK path is experimental. |
| PowerVR | Supported | C-Series (driver 26.1, Pixel 11 Pro XL) and D-Series (DXT-48-1536 MC1, driver 26.1, Pixel 10 Pro; `docs/gpu/powervr.md`). Known D-Series limitation #663 (derivative of framebuffer color in helper lane). |
| Anything else | Not supported | The setup guide stops at the GPU step; CPU rendering can be chosen there. |

The app's driver preference (`Gpu.java` `DriverMode`): `AUTO` (default), `TURNIP`, `PANVK`,
`SYSTEM`; the last working driver is remembered in `gpu-driver` beside the root
(`promoteRemembered`). `no-gpu` file or the user's choice allows CPU rendering.

## 3. Device classes for iDroid Next

| Class | Example | Firmware set (`install.go`) | GPU default | Status |
| --- | --- | --- | --- | --- |
| Phone, Snapdragon 8 Gen 2 class | Adreno 740 | iPhone14,7 (24B156) | SYSTEM → small → adapt → TURNIP | supported upstream (Turnip) |
| Phone, Snapdragon 8 Elite class | Adreno 840 | iPhone14,7 | SYSTEM (measured working) → … → TURNIP | supported upstream |
| Phone, Tensor G4 | Mali-G715 | iPhone14,7 | SYSTEM; PANVK experimental | tested upstream |
| Phone, Dimensity 9600 Pro | Mali-G2 Ultra NX | iPhone14,7 | SYSTEM; PANVK experimental | tested upstream |
| Tablet | iPad14,1 firmware set exists (`install.go`) | iPadOS 27.2.1 (24B156) | as phone | firmware set present; app device type `PAD` in `Gpu.java` |
| Watch | Watch7,1 firmware set exists | watchOS 27.2 | `small APPS` per driver | firmware set present; `Device.WATCH` |
| Mac (guest) | MacBookAir10,1 firmware set exists | macOS 27.2.1 (26B131) | `YES` + adapter | experimental (macOS guest, `macapps.go`, `macos.go`) |

The audit machine has **no Android device attached** (`adb devices` empty on 2026-12-19):
nothing in this matrix is qualified on this project's hardware yet.

## 4. Qualification procedure (per device)

```
adb devices                              # one device, state "device"
sh scripts/device-check.sh --serial X    # PASS/FAIL per requirement, exit 1 on a hard fail
sh scripts/install-device.sh             # installs build/apk/idroid.apk + phantom-process switch
```

First run with the app's setup guide (downloads the IPSW from Apple, runs `fwprep install`,
then boots). For the scripted shell-target path (development, `scripts/demo.sh`):

1. Stage the firmware root at `/data/local/tmp/idroid/root` and unpack to `work/rootfs`
   (upstream `docs/building.md`; needs a Linux/arm64 or macOS host with `fwprep host`).
2. `scripts/demo.sh` — installs the app, copies the System volume into the app data dir
   (~23 GB, once), creates the Data volume, pushes registry + device tree, runs
   `scripts/prepare-data.sh` and `scripts/install-audio.sh`, opens the app.
3. First boot of that volume: data migration + system app install, about ten minutes in the
   app at the Apple logo; later boots under a minute to the Home Screen.

## 5. Run validation (after every boot, for the report)

`scripts/validate-run.sh [--serial X] [--out DIR]` runs:

1. `device-check.sh` — hard requirements (PASS/FAIL lines).
2. `adb forward tcp:27042 tcp:27042` + `python tools/panel.py shot OUT/panel.png` — a
   non-blank PNG proves panel link and compositor are alive.
3. `scripts/collect-logs.sh` — `ikernel.log` (shell: `/data/local/tmp/idroid/boot.log` or
   `ikernel.log`; app: `run-as dev.idroid.panel cat files/ikernel.log`), GPU host log,
   logcat tail, `getprop`, and `scripts/triage-log.sh` (per-kind crash table).
4. Summary with the triage counts.

Without a device `validate-run.sh` exits 2 and prints the steps it would run; `collect-logs.sh`
with `IKERNEL_LOG=path` still triages a saved log offline.

## 6. First-run diagnostics report format (what a device report must contain)

```
device: <serial> (<manufacturer> <model>)  android <release> (sdk <api>)  kernel <ro.kernel.version>
abi: <ro.product.cpu.abilist>  features: <ro.product.cpu.features>  page: <bytes>
mem: <MemTotal MB>  storage free: <GB>  gpu: <ro.hardware.egl> / <ro.hardware.vulkan>
app: dev.idroid.panel <versionName> (<versionCode>)  apk sha256 <hash>
firmware: iPhone14,7 24B156  root markers: .system-volume=<y/n> .data-volume=<y/n>  registry=<version>  cache patches=<version>
boot: <time to SpringBoard>  panel: <png bytes>  gpu-host: <started y/n, driver system|turnip|panvk, mode>
triage: <kind>: <count> ...   (scripts/triage-log.sh output, top lines)
result: PASS | FAIL (<first failing check>)
```

## 7. Known device-side limits (from upstream)

- Phantom-process limit: Android 12+ kills "phantom" child processes of an app beyond 32; a
  boot has about 210 — `demo.sh` / `install-device.sh` set
  `max_phantom_processes 2147483647` (some vendors refuse the second switch; the limit is
  what counts).
- SELinux can deny the shell user pathname Unix sockets: the app and local targets run the
  device tests with the socket by default (`scripts/test-guest.sh`).
- No Wi-Fi/cellular inside iOS: network goes through Android's outbound connection;
  internal listeners stay on loopback (KNOWN-ISSUES).
- Unencrypted `.ipa`/`.tipa` only; App Store downloads are encrypted and will not run.
