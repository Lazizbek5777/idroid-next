# ROADMAP — iDroid Next phases 0–8, priorities, release criteria (Sprint 0)

Companion to MASTER_PLAN.md. Phases are sequential in dependencies but may overlap in time.
"Exit" is the observable condition that closes a phase; anything not measured is open.

## 1. Phase table

| Phase | Name | Scope | Exit criterion | Depends on |
| --- | --- | --- | --- | --- |
| 0 | Audit & Sprint 0 | upstream audit, 10 docs, unified scripts, Windows toolchain, host baseline | docs complete; `scripts/test-all.sh` host suites run; builds measured (BUILD_MATRIX) | — |
| 1 | CI for the fork | GitHub Actions on `Lazizbek5777/idroid-next` (`.github/workflows/next-ci.yml`): Linux (ubuntu-24.04) host suites + `build-all.sh` + `benchmark.sh --host`; Windows (windows-latest, Git Bash) `test-java-host.sh` 36/41 pin + ikernel + fwprep + APK release check; `scripts/ci-sdk.sh`; PR hygiene | every job green on `main`; Windows job pins 36/41 baseline (or 41/41 after POSIX-free fixes) | 0 |
| 2 | Device lab | one Adreno 740/840 phone + one Mali phone; `device-check.sh` PASS; scripted first run (`demo.sh`); `validate-run.sh` PASS; baseline numbers (PERFORMANCE_PLAN §4) | two qualified devices in DEVICE_MATRIX; run report per device | 0 |
| 3 | Kernel fast paths | profile `bench.c` classes; optimize one hot class; ABI tests unchanged | bench-compare: no regression > 15 %; ≥ 1 class improved ≥ 10 % with numbers | 2 |
| 4 | Firmware tooling | `fwprep verify -root`; device profile table keyed by model+build; install timing on device | verify catches a half-installed root; new device added as data only | 1, 2 |
| 5 | GPU Adreno path | driver matrix per SoC measured; Turnip fallback verified on Adreno 740; failed-probe cache in `Gpu.java`; frame pacing numbers | GPU_DESIGN §3 matrix filled with measured rows; no GPU regression | 2 (Rust + macOS build host) |
| 6 | App & packaging | release-signed APK with GPU libs; first-run flow on 3 devices; install-device/validate-run in release checklist | signed APK built by CI (`apk.yml` equivalent on the fork); 3 devices PASS | 1, 2, 5 |
| 7 | Stabilization | triage zero unexplained crash kinds over 3 boots × 3 devices; perf gates in CI; docs frozen for the tag | release criteria §5 met | 3–6 |
| 8 | v0.1.0 Developer Preview | tag `v0.1.0-next.1` on the fork; release notes with measured results | §5 all checked; tag pushed | 7 |

## 2. Priorities (P0/P1/P2)

**P0 — blocks the Developer Preview**

1. Phase 1 CI: Linux job running `scripts/test-all.sh` (host) and `scripts/build-all.sh`;
   confirm on a POSIX host that the 23 host-python + 12 scripts-python + 5 Java Windows
   failures do not exist there (TEST_PLAN §3).
2. Phase 2: one arm64 Android device qualified; first `validate-run.sh` report.
3. Phase 3: performance baseline recorded (`benchmark.sh --compare` BASE=HEAD sanity first).
4. Phase 4: `fwprep verify` + full install measured on device.
5. Phase 6: signed APK built from CI with release check passing.

**P1 — quality and Adreno focus**

6. Phase 5: Adreno driver matrix (740 vs 840 vs older), Turnip fallback verification,
   failed-probe cache.
7. Phase 2: second device (Mali) for the matrix.
8. Phase 7: crash triage zero unexplained kinds.

**P2 — later**

9. More device profiles (iPad, watch, Mac guest sets already exist in `install.go`).
10. Windows CI job improvements (shims inside the job, not only workspace).
11. Upstream contributions: wrapper scripts, `.gitattributes`, `test-java-host.sh` as PRs
    to `tiann/iDroid` if they fit upstream's conventions.

## 3. Team roles (minimum viable)

| Role | Owns | Phases |
| --- | --- | --- |
| Kernel | `kernel/`, ABI tests, `tests/host` C++ | 3, 7 |
| Firmware | `tools/fwprep`, firmware docs | 4 |
| GPU | `gpu/`, `gpu_link`, `Gpu.java` | 5 |
| App | `app/src`, `app/jni` | 5, 6 |
| Build/CI | `scripts/`, `.github/`, packaging | 1, 6 |
| Device lab | phones, `validate-run.sh`, perf runs | 2, 7 |

## 4. Issue template for the fork (labels: area/*, phase/*, prio/*)

```
### What
<one paragraph: the behaviour or change>

### Evidence
<command + output, machine, device (model, SoC, Android, kernel), commit>

### Area / phase / priority
area/kernel|firmware|gpu|app|build · phase/N · P0|P1|P2

### Frozen interfaces touched?
guest ABI / hostlink / gpu_link / root layout / APK assets — yes/no, how

### Done when
<observable exit criterion>
```

## 5. Release criteria — v0.1.0 Developer Preview

All must be true and evidenced in the release notes:

1. `scripts/check-pr-hygiene.py --base upstream/main --head HEAD` passes; every commit has DCO sign-off.
2. `scripts/build-all.sh` PASS on Linux (CI) and Windows (documented); `package-apk.sh
   --release-check` PASS; APK signed (upstream `apk.yml` signing path or a fork key).
3. `scripts/test-all.sh` host suites: all PASS on Linux CI (no Windows-only failures);
   fwprep Go suite PASS.
4. Device: `validate-run.sh` PASS on at least two devices (one Adreno, one Mali or second
   Adreno), each with a report in the release notes (DEVICE_MATRIX §6 format).
5. `benchmark.sh --compare` between the previous build and the candidate: no regression
   > 15 % (median and fastest run).
6. Triage: zero unexplained crash kinds over 3 consecutive boots on each release device.
7. Known limitations listed (from KNOWN-ISSUES + this fork): CPU-only rendering on
   unsupported GPUs, no Wi-Fi/cellular in iOS, unencrypted IPA only, no Windows GPU build.

## 6. Git branch policy (fork)

- `main` — upstream `main` + the Next layer (docs/next, scripts wrappers, `.gitattributes`).
  Rebased on `upstream/main` daily; force-pushed to `origin` only while nobody else has
  branches off it; otherwise merge.
- `next/<topic>` — work branches, PR into `main` (squash or rebase, DCO kept).
- `upstream` remote is read-only for us; upstream PRs go from a separate branch named
  `upstream/<topic>` without the Next layer.
- Tags: `v0.1.0-next.N` on the fork; never reuse upstream tags.

## 7. Sprint 1 backlog (first concrete tasks, in order)

1. DONE (2026-12-20): `.github/workflows/next-ci.yml` — job `linux` (ubuntu-24.04) →
   `setup-dev.sh --install`, `ci-sdk.sh`, `audit.sh`, `test-all.sh`, `build-all.sh`,
   `benchmark.sh --host`; job `windows` (windows-latest, Git Bash) → SDK packages,
   `audit.sh`, `setup-dev.sh`, `test-java-host.sh` (36/41 pin), `build-android.sh`,
   `build-firmware-tools.sh android`, `package-apk.sh --release-check`, `benchmark.sh --host`.
   `linux` green on `41d2f83`/`a5b54ea`/`36b60a3`. `windows` still fails at `Java host tests`
   on the runner: its `ANDROID_HOME` is `C://Android//android-sdk` with canary platforms
   (android-37.1, -37.2, -38.0-beta1) next to `android-37.0`; `javac` there fails on
   `app/hidden-api/android/app/ContentProviderHolder.java:21` (`@Override` against a class the
   platform jar declares itself). Fixes so far: platform jar pinned to `android-37.0`
   (`36b60a3`), hidden-api stubs the jar declares are skipped — the probe reads the jar as
   a zip with python because `javap` is not beside the `javac` shim on the runner
   (`9a6ca41`); diagnostics go out as `::warning::` annotations (`51f16e5`). Run
   `50634900841` (`fd6b3a6`): the javac-driven probe dropped all 7 stubs and the app
   compile failed on the runner jar (`cannot find symbol: Binder`), so the probe must
   keep the stubs for the app compile. OPEN.
2. DONE for the Linux side (2026-12-20): the Windows-failing Java tests stay pinned
   (`test-all.sh` XFAIL, `next-ci.yml` `JAVA_XFAIL_CLASSES`); the `linux` job of
   `next-ci.yml` passed `test-all.sh` (host suites), `build-all.sh` and `benchmark.sh
   --host` on `ubuntu-24.04` (run `50634900841` on `fd6b3a6`, same on `5084e3c`/`9a6ca41`)
   — the 5 Java classes and the Python failures are Windows semantics only. Recorded in
   BUILD_MATRIX §5.1 and TEST_PLAN §3.1.
3. DONE (2026-12-20, `fc7decc`): `fwprep verify -root DIR [--json]` (`tools/fwprep/verify.go`,
   `verify_test.go`): 7 checks (system-version, volume-markers, device-identity, registry
   stamp, device-tree, shared-cache, cache-patches), kind detection phone/iPad/watch/mac,
   exit 1 on failure. Go suite in the `golang:1.26` container: `vet` clean, `test ./...`
   PASS (`ok idroid/tools/fwprep 5.043s`, `aea 0.050s`). Not yet run on a real root.
4. OPEN — needs a phone: `scripts/validate-run.sh` dry-run against a device; DEVICE_MATRIX
   §3 rows; first PERFORMANCE_PLAN §4 baseline.
5. DONE (2026-12-20, `5760014`): `Gpu.java` failed-probe cache (`gpu-probe-failed` beside
   the root: stamp + `driver mode PROBE` lines of refused attempts; skipped on the next
   check of the same build, asked again after a new stamp, dropped on success) + unit test
   `checkFailedProbeCache` in `tests/android/GpuDriverTest.java` (run locally against the
   real `Gpu.java` with stubs for `Kernel`/`PosterCache`/etc.: PASS).
