# BUILD_MATRIX — host toolchains and measured baseline builds (Sprint 0)

Baseline measured on 2026-12-19 on the audit machine. Every result below was executed, not
assumed. Re-run with `scripts/setup-dev.sh --check` and `scripts/build-all.sh`.

## 1. Audit machine (factual)

| Item | Value |
| --- | --- |
| OS / arch | Windows 11, x86_64 (Git Bash / MSYS) |
| Shell | Git Bash 2.55 (`git version 2.55.0.windows.3`) |
| Python | 3.13.14 |
| JDK | Eclipse Temurin 21.0.12.1 (`javac --release 8` works) |
| adb | 1.0.41 (platform-tools 37.0.1); **no device attached** |
| Docker | 29.9.3, linux/x86_64 containers (no arm64 execution) |
| Android SDK | `C:\Users\Admin\AppData\Local\Android\Sdk` — platforms 34, 35, 36, 37.0; build-tools 34–37; cmake 3.22.1 + 4.1.2 (bundled `ninja.exe`); cmdline-tools 22.0 |
| NDK | 28.2.13676358 (preinstalled) + **29.0.14206865 installed during audit** (2.4 GB) |
| Go | **not installed** → installed Go 1.26.12 into `C:/Users/Admin/Desktop/Idroid/.tools/go` (project-local, not system) |
| Rust | not installed (`rustup` needed for GPU stack) |
| WSL | blocked by security policy on this machine |
| Missing shell tools | `zip`, `gh`, system `cmake`/`ninja`/`clang` (SDK copies used instead) |

## 2. Host support matrix (what each OS can build)

| Component | Windows (Git Bash) | Linux x86_64 | Linux arm64 | macOS + Xcode |
| --- | --- | --- | --- | --- |
| `ikernel` (NDK 29 + CMake + Ninja) | **works** (measured) | works | works | works |
| `fwprep` android `.so` (Go cgo + NDK clang) | **works** (measured) | works | works | works |
| `fwprep` host binary (Go cgo + host cc) | **blocked** — no host C compiler | works | works | works |
| Android APK (`build-apk.sh`) | **works with 2 shims** (measured) | works | works | works |
| GPU host lib + driver adapter | not supported (Rust + bash) | possible (Rust nightly) | works | works (CLT sufficient for `lib host`) |
| Metal bundle (`reims-graphics.bundle`) | **no** | **no** | **no** | **required** (iOS SDK) |
| `guest/*` services (audio, camera, dns, installer, location, panel, share, maps) | **no** | **no** | **no** | **required** (`xcrun -sdk iphoneos`) |
| `tests/abi` records (`test-abi.sh xnu\|record`) | **no** | **no** | **no** | **required** (Mac XNU) |
| Docker image (`ghcr.io/tiann/idroid`) | builds via buildx only | builds | runs natively (≥8 GB RAM) | runs via OrbStack/Docker Desktop |

**Conclusion:** Windows covers kernel, fwprep (Android) and the APK. Guest services, the Metal
bundle and ABI records require macOS + Xcode; the GPU stack needs Rust nightly. A full
end-user APK with sound, camera, installer and GPU needs a Mac (or a macOS CI runner).

## 3. Windows shims created (`.tools/bin/`, not committed — documented here)

| Shim | Why | Behaviour |
| --- | --- | --- |
| `zip` → `zipshim.py` | Git Bash has no `zip`; `build-apk.sh` packs the APK with it | Python `zipfile`: append to existing archive, `-q`, `-j` (junk paths), `-r` (recurse), `-0` (store) |
| `javac` → `javacshim.py` | MSYS does not convert POSIX `:` classpaths for `javac.exe`, so `android.jar` is not found | Rewrites the argument after `-cp`/`-classpath`: `/c/...` → `C:/...`, `:` → `;`, then execs real `javac.exe` |
| env | `build-apk.sh` globs `$ANDROID_HOME/platforms/...` with `ls` | `ANDROID_HOME`/`ANDROID_NDK` must be POSIX paths (`/c/Users/...`) for the shell, not `C:\...` |
| Docker `-w` | MSYS rewrites `/src/...` into the Git install dir | prefix `MSYS_NO_PATHCONV=1` |

These belong in `scripts/next-win-env.sh` (sourced by the wrapper scripts) so a fresh Windows
checkout works without manual steps.

## 4. Measured baseline builds (2026-12-19, Windows x86_64)

| Build | Command | Result | Artifact |
| --- | --- | --- | --- |
| `ikernel` | `cmake -S . -B build/android -G Ninja -DCMAKE_BUILD_TYPE=RelWithDebInfo -DCMAKE_TOOLCHAIN_FILE=$NDK/build/cmake/android.toolchain.cmake -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-33` + `cmake --build build/android` | **PASS**, 54 targets, no errors | `build/android/ikernel` 19 414 520 B (unstripped, static arm64) |
| `fwprep` (Android) | `scripts/build-fwprep.sh android` (Go 1.26.12, `CGO_ENABLED=1 GOOS=android GOARCH=arm64 CC=aarch64-linux-android29-clang`, `with-apfs.sh` applies 3 `go-apfs` patches) | **PASS** | `build/android/fwprep` 8 363 024 B |
| `fwprep` (host) | `scripts/build-fwprep.sh host` | **FAIL** — cgo needs a host C compiler; `lzfse.DecodeBuffer` etc. undefined with `CGO_ENABLED=0` | none on Windows; Linux container run recorded in §6 |
| APK | `scripts/build-apk.sh` | **PASS** with `zip` + `javac` shims | `build/apk/idroid.apk` 10 674 344 B, version `0.11.0-30-ge74136f` (code 1290) |
| APK contents | `unzip -l build/apk/idroid.apk` | `classes.dex` 1 188 984 B; `lib/arm64-v8a/libikernel.so` 19 414 520 B; `libidroidpanel.so` 47 192 B; `libidroidrelay.so` 8 888 B; `libfwprep.so` 8 363 024 B; `assets/NOTICES.txt` 68 784 B | — |
| Missing from APK (expected, macOS-only) | `build-apk.sh` warnings | `build/gpu` (no GPU), `build/camera`, `build/guest-audio`, `build/guest-installer`, `build/guest-dns`, `build/guest-location`, `build/guest-gamepad`, `*-mac` | — |

Build times observed (wall clock, warm Go module cache for the second run): `ikernel` configure
~6 s + build ~90 s; `fwprep android` ~60 s (first run includes Go module downloads); APK ~60 s.

## 5. Measured baseline test results (host-side, Windows)

| Suite | Command | Result |
| --- | --- | --- |
| Translations (Android resources) | `python tests/android/test_translations.py` | **15/15 OK** (29.4 s) |
| Translation coverage | `python scripts/check-translations.py` | OK; `values-tr` 626/672, `values-vi` 672/672, `values-zh` 663/672 present |
| `gpu/perf` | `python -m unittest discover -s gpu/perf` | **12 OK**, 1 skipped |
| `tests/host` Python | `python -m unittest discover -s tests/host -p 'test_*.py'` | 62 run: **30 pass**, 18 fail, 14 error, 18 skip — failures are POSIX/shell/fixture assumptions (e.g. `test_ipa_preflight`, `test_invalid_timings`, surface-queue fixtures) |
| `scripts` Python | `python -m unittest discover -s scripts -p 'test_*.py'` | 57 run: **45 pass**, 2 fail, 10 error — wrapper tests assume a POSIX runner (`test_guest_requires_success_and_done`, `test_host_execution_order_and_success`, …) |
| `triagelogtest.sh` | `sh tests/host/triagelogtest.sh` | **ok** |
| Java host tests | `scripts/test-java-host.sh` (new, mirrors CI job) | 41 classes: **36 pass**, 5 fail — all Windows semantics: `SileoBootstrapTest` and `BundleAssetsTest` (`Files.setPosixFilePermissions` unsupported), `PosterCacheTest` (cache scope), `IpaPayloadTest`, `IosFileTreeTest` (symlink). `HostPrivilegeTest` passes after the script was fixed to build the classpath with `;` on Windows (a JVM on Windows splits only on `;`; the first run with `:` reported a false `ClassNotFoundException`) |
| Go `tools/fwprep` | `./with-apfs.sh vet/test ./...` | **PASS** in Linux container — see §6 |
| Device suites (`tests/guest`, `tests/host` C++, `tests/abi`) | `scripts/test-guest.sh`, `scripts/test-host.sh` | **not run** — no Android device attached, no macOS for ABI records |

### 5.1 Linux CI baseline (Sprint 1)

`.github/workflows/next-ci.yml`, job `linux` (`ubuntu-24.04`), measured 2026-12-20 on
`fd6b3a6` (run `50634900841`; identical on `5084e3c`, `9a6ca41`, `36b60a3`): **success** —
`scripts/test-all.sh` (host suites: translations, `gpu/perf`, Python `tests/host` and
`scripts`, Java host incl. `HostPrivilegeTest`, `triagelogtest.sh`), `scripts/build-all.sh`
and `scripts/benchmark.sh --host`. Every suite that is XFAIL on Windows is green here, so
the Windows failures in the table above are Windows semantics only.

Windows job (`windows-latest`, Git Bash): `audit.sh`, `setup-dev.sh`, `Java host tests`
(36/41 pin), `build ikernel`, `build fwprep (Android arm64)`, `package APK`,
`benchmark.sh --host`. Status on `fd6b3a6`: red at `Java host tests` — the runner's
`ANDROID_HOME` (`C:/Android/android-sdk`) carries canary platforms and its `android-37.0`
jar declares the hidden classes the compile-only stubs replace, so every stub is dropped
and `PrivilegeRootServer.java` fails to compile (`cannot find symbol: Binder`,
`ContentProviderHolder`). The job's log is private on a fork; its diagnostics are the
`::warning::` annotations of the run. Fix is pending (the probe must keep the stubs for
the app compile even when the jar declares the class).

## 6. Linux container results

Docker (`golang:1.26`, linux/x86_64, Debian trixie userland) was used for the Go test suite
because Windows has no cgo C compiler. The container cannot run `ikernel` (x86_64 host, and
`ikernel` needs arm64). Run on 2026-12-19 against commit `e74136f` with the LF-normalized
checkout (`.gitattributes`):

```
docker run --rm -v "$PWD":/src -w /src/tools/fwprep golang:1.26 bash -c '
  apt-get update -q && apt-get install -y -q gcc libc6-dev zlib1g-dev patch &&
  ./with-apfs.sh vet ./... &&
  ./with-apfs.sh test ./... &&
  ./with-apfs.sh test -run "^TestReader" github.com/blacktop/go-apfs'
```

| Step | Result |
| --- | --- |
| `go version` | `go1.26.12 linux/amd64` |
| `./with-apfs.sh vet ./...` | **PASS** (exit 0, no diagnostics; the 3 `go-apfs` patches apply cleanly — the CRLF blocker is gone) |
| `./with-apfs.sh test ./...` | **PASS** — `ok idroid/tools/fwprep 4.599s`, `ok idroid/tools/fwprep/aea 0.023s` |
| `./with-apfs.sh test -run '^TestReader' github.com/blacktop/go-apfs` | **PASS** — `ok github.com/blacktop/go-apfs 0.011s` |

Prerequisites the CI `fwprep` job gets from the `ubuntu-24.04-arm` runner image but the bare
`golang:1.26` image lacks: `gcc`, `libc6-dev`, `zlib1g-dev` (cgo for LZFSE/zlib) and `patch`
(applied by `with-apfs.sh`). This matches the three steps of the CI `fwprep` job in
`.github/workflows/test.yml`. The same sequence with `golang:1.26` on x86_64 is the
reproducible Linux check for the Go suite from a Windows host.

Remaining unmeasured items (no hardware / no macOS on the audit machine): `fwprep host` binary,
C++ `tests/host` binaries, `tests/guest` (89 arm64e), `tests/abi`, GPU stack.

## 7. CI gaps found

1. No Windows runner in `.github/workflows/` — the Windows path is community-maintained by
   hand (this document is the first record of it working end-to-end for kernel + fwprep + APK).
2. `scripts/build-apk.sh` tolerates missing guest components with warnings; the release APK must
   assert presence instead (upstream `apk.yml` does this check outside the script).
3. Go host tests and Java tests only run on `ubuntu-24.04`; a Windows job for
   `scripts/test-java-host.sh` (with the shims) would lock in the 36/41 baseline.
   Addressed on the fork by `.github/workflows/next-ci.yml` (windows-latest job pins
   `JAVA_XFAIL_CLASSES` = the 5 POSIX-only classes; linux job runs `test-all.sh` +
   `build-all.sh` + `benchmark.sh --host`); first real run pending push.
