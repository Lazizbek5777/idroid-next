# FIRMWARE_DESIGN — firmware preparation pipeline (Sprint 0)

Source of truth: `tools/fwprep` (Go 1.26, cgo for LZFSE/zlib; 71 files at `e74136f`).
This document describes what the pipeline does today and where the Next layer is expected
to change it. Verified against `install.go`, `cache.go`, `data.go`, `launchd.go`,
`registry.go`, `locale.go`, `udif.go`, `sparse.go`, `aea/reader.go`, `hfs.go`, `image.go`.

## 1. Input: IPSW members

`fwprep install` reads a device's IPSW members from a directory (the app downloads them;
`FirmwareDownload.java` holds the same member names). The table is `firmwares` in
`install.go`:

| Device | IPSW size | System image (AEA) | Cryptex (AEA) | App cryptex | Device tree | Source |
| --- | --- | --- | --- | --- | --- | --- |
| iPhone14,7 | 11 435 790 353 | `141-10327-223.dmg.aea` (8 388 608 000) | `141-09773-235.dmg.aea` (2 415 919 104) | `141-08824-252.dmg` (16 777 216) | `Firmware/all_flash/DeviceTree.d27ap.im4p` (51 568) | iOS 27.2.1 (24B156) |
| Watch7,1 | 5 578 255 034 | `141-08453-168.dmg.aea` (5 033 164 800) | — | — | `DeviceTree.n207sap.im4p` (39 613) | watchOS 27.2 |
| MacBookAir10,1 | 25 595 954 706 | `141-12228-174.dmg.aea` (11 274 289 152) | `141-12293-176.dmg.aea` (2 415 919 104) | `141-12233-179.dmg` (54 525 952) | `DeviceTree.j313ap.im4p` (43 208) | macOS 27.2.1 (26B131) |
| iPad14,1 | 11 076 975 641 | `141-10472-224.dmg.aea` (8 053 063 680) | `141-09336-234.dmg.aea` (2 415 919 104) | `141-08824-252.dmg` | `DeviceTree.j310ap.im4p` (40 079) | iPadOS 27.2.1 (24B156) |

The large AEA images are read in place (not copied), so they must be stored uncompressed in
the IPSW. A firmware set is data, not code: adding a device is a new entry in `firmwares`
plus `Device.java` (app) and a matching test.

## 2. Steps of `fwprep install` (order is the contract; stdout markers are parsed by the app)

| Step marker | What happens | Code |
| --- | --- | --- |
| `step system` | AEA decrypt of the System image (AEA reader, `aea/reader.go`), UDIF open (`udif.go`), APFS volume extract (`image.go` + `go-apfs` with 3 patches applied by `with-apfs.sh`), filtered by `installEntries` (drops the `.file` placeholder at the volume root and symbol/dyldlinkedit leftovers in the cache dir; moves `*.dyldlinkedit` first so its pages are hot). Each cache subcache is rebased and rewritten as it is written (`installOptions` → `afterWrite`). | `install.go`, `image.go`, `cache.go` |
| `step cryptex` | OS cryptex (Safari settings and its daemons) extracted under the cryptex root; same filter, no system-only rules. | `install.go` |
| `step cache` | `patchCache(dir)`: `selectCodePatches`, then for every `dyld_shared_cache_arm64e*` file `applyCodePatches` (slide info v5 with slide 0 → raw pointers, auth pointers unsigned; `mrs tpidrro_el0` → `mov x18`; PAC instructions to plain forms; LDAPR → LDAR on hosts without RCpc; the code patches list). Then `saveRestoreFiles`. Not idempotent per file: a cache is prepared once, from the firmware's own. | `cache.go:1366` |
| `step registry` | `installRegistry(root, DeviceTree)`: builds the IOKit registry binary (`registry.go`) into `System/Library/Caches/idroid/registry.bin` + `registry.version`. The app's boot calls `fwprep registry -root DIR` to rebuild it when an older fwprep made it. | `registry.go`, `install.go` |
| `step data` | `prepareData(root, ikernel, lockscreen, islandFill)`: Data volume directories, disk, persona manifest, Setup Assistant finished, lock screen off (unless asked), daemons of missing hardware disabled, island fill (yes/no/keep). Same code as `scripts/prepare-data.sh` runs on the device before every boot from a computer. | `data.go` |
| marker | what `scripts/demo.sh` uses to mark a root it installed. | `install.go` |

After install, on the device or on the host:

- `fwprep job -root DIR [-packages] [-island-fill yes|no]` — puts iDroid's own daemons in
  launchd's job cache (`launchd.go`), and refreshes the cache patches if the root was made
  by an older fwprep (`refreshCachePatches`, versioned `phone-10` / watch `2`).
- `fwprep locale -root DIR -locale L …` — Android language, region, clock format, appearance.
- `fwprep wifi`, `fwprep sileo`, `fwprep camera`, `fwprep dns`-related helpers — device
  services that need host-side state.
- `fwprep verify -root DIR [--json]` (Next layer, `verify.go`) — read-only self-test of an
  installed root: prints `ok`/`FAIL` per check and a verdict line, exits 1 if any check
  failed. The root kind (phone / iPad / watch / mac / unknown) comes from the root itself
  (`SystemVersion.plist`, `DeviceTree` model). Seven checks:

  | Check | Passes when |
  | --- | --- |
  | `system-version` | `System/Library/CoreServices/SystemVersion.plist` parses (ProductName, Version, BuildVersion) |
  | `volume-markers` | `.system-volume` exists; `private/var/.data-volume` may be absent (the app keeps the data volume), reported as such |
  | `device-identity` | `private/var/db/idroid/device-identity` parses (`loadDeviceIdentity`) |
  | `registry` | `System/Library/Caches/idroid/registry.bin` reads (`readRegistry`) and `registry.version` equals the stamp of the kept `DeviceTree` (or the kind's default) |
  | `device-tree` | kept `DeviceTree` parses; missing is allowed for a phone only |
  | `shared-cache` | `dyld_shared_cache_arm64e*` found in the phone/iPad cryptex dir, the watch dir or the mac dir (≥ 1 file) |
  | `cache-patches` | `System/Library/Caches/idroid/cache-patches.version` equals `phone-10` / watch `2` / `mac-5` |

  `--json` prints `{root, kind, checks:[{name, ok, detail}], ok}` for the app or a script.
  Tests: `tools/fwprep/verify_test.go` — complete phone root (text + JSON), app root without
  the data marker, interrupted install (2 checks fail: markers, identity), stale registry
  stamp, cache patch versions (old / missing / no cache), watch root, empty root, CLI
  output for text and `--json`.

## 3. Image formats and limits (frozen)

| Format | Where | Limit / note |
| --- | --- | --- |
| AEA (Apple Encrypted Archive) | `aea/reader.go`, `aea/aea.go` | MIT reader; keys from the IPSW's `Firmware/…/Restore`/AEA key blob; decrypts in place |
| UDIF (dmg) | `udif.go` | `udifMaxCompressedChunk = 64 << 20` (64 MiB); `maxIndexedSegments = 1<<20`; sparse (sparse.go) and raw images |
| APFS | `go-apfs` v1.0.34 + `go-apfs.patch`, `go-apfs-owner.patch`, `go-apfs-meta.patch` | the patches are mandatory (`with-apfs.sh` fails hard if any does not apply: `-F 0`) |
| HFS (for `fwprep dmg` → guest mount) | `hfs.go` | read-only volume view for the guest |

## 4. Why the cache patch list is versioned

`phoneCachePatchVersion = "phone-10"` (watch: `"2"`) names the list: 1 display gamut,
2 display query retry budget, 3 ChronoServices PNG icons, 4 snapshots' gamut, 5 also iPad,
6 SpringBoard snapshot, 7 App Library search, 8 Clock and Calendar bases, 9 skip
cameracaptured ISP shader prewarm, 10 AirPlay real-time PTP clock on host time. A root
whose `restore` version file is older is patched in place once (`fwprep job`), not
re-extracted. Adding a patch means bumping the version string — an old root never gets a
half-applied list.

## 5. Failure and recovery rules

- Every step returns an error; `fwprep` prints `error <msg>` on stdout and exits 1. A failed
  install leaves the root marked incomplete (no final marker) so the app re-runs it.
- `fwprep cache -patch-only` applies only the code patches to an existing cache;
  `-from SRC` copies a prepared cache from another root; `-ldar` / `-nolse2` / `-nopauth`
  select host capabilities (devices without RCpc / LSE2 / PAuth).
- The cache patch is not reversible: never patch a root you cannot re-extract.

## 6. Next-layer changes (what Sprint 1+ may touch here)

| Item | Why | Risk |
| --- | --- | --- |
| Firmware profile table keyed by device model + build, validated against `Device.java` | adding devices without editing Go | low — data only |
| ~~`fwprep` self-test mode (`fwprep verify -root DIR`)~~ **done** (Sprint 1, `verify.go`: markers, identity, registry stamp, device tree, shared cache, cache patch version; 8 tests) | catch half-installed roots before boot | low |
| Second cache patch list for Snapdragon devices only if a patch is Adreno-specific | performance, not correctness | medium — must stay versioned |
| Host build of `fwprep` on Windows | not supported (no C compiler for cgo); documented as container-only | out of scope |

Nothing in this list changes the five frozen interfaces (ARCHITECTURE.md §4): root layout,
markers, `step`/`progress`/`error` stdout lines and the `fwprep` CLI stay as they are.

## 7. Verification (Sprint 0)

- `tools/fwprep` Go suite: PASS in Linux container (BUILD_MATRIX.md §6) — `vet`, `test ./...`,
  `go-apfs` reader tests. After `verify` was added (2026-12-20, commit `fc7decc`):
  `./with-apfs.sh vet ./... && ./with-apfs.sh test ./...` in the `golang:1.26` container →
  `ok idroid/tools/fwprep 5.043s`, `ok idroid/tools/fwprep/aea 0.050s`; `gofmt -l` clean.
- `fwprep verify -root` has not been run against a real installed root yet (needs a phone,
  Sprint 1 backlog item 4); the synthetic roots in `verify_test.go` are its only evidence.
- `scripts/build-firmware-tools.sh android`: PASS on Windows (8 363 024 B) and through the
  wrapper; `scripts/package-apk.sh --release-check` confirms `libfwprep.so` in the APK.
- Not verified: a full install against a real IPSW (needs the ~11 GB iPhone14,7 IPSW and an
  arm64 host; `fwprep host` cannot be built on Windows).
