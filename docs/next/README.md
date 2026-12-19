# docs/next — iDroid Next (Sprint 0)

Sprint 0 deliverable set for the iDroid Next derivative of `tiann/iDroid` (base `e74136f`).
Every number in these files was measured on the audit machine unless marked otherwise
(see `BUILD_MATRIX.md` for the machine and the commands).

| File | Content |
| --- | --- |
| `MASTER_PLAN.md` | goal, starting position, corrections to the original plan, unified script interface, process, Sprint 0 result, phases, risks, decisions |
| `AUDIT_REPORT.md` | upstream audit: identity, inventory, entry points, dependency pins, frozen interfaces, concurrency model, test coverage, known issues, risk register |
| `ARCHITECTURE.md` | layers, process/memory invariants, five frozen interfaces, boot sequence, Next boundaries |
| `BUILD_MATRIX.md` | per-OS build support, measured baseline builds/tests, Linux container results, CI gaps |
| `DEVICE_MATRIX.md` | hard requirements, GPU support status, device classes, qualification procedure, first-run report format |
| `FIRMWARE_DESIGN.md` | IPSW members, `fwprep install` steps, image formats and limits, cache patch versioning, Next changes |
| `GPU_DESIGN.md` | Metal→Vulkan model, driver selection (`Gpu.java`), Adreno-first plan, build matrix, tests |
| `TEST_PLAN.md` | test tiers, measured baseline, gaps, gates, diagnostics |
| `PERFORMANCE_PLAN.md` | tools, metric definitions, procedure, budgets |
| `ROADMAP.md` | phases 0–8, P0/P1/P2, roles, issue template, release criteria, branch policy, Sprint 1 backlog |

Unified scripts (see `MASTER_PLAN.md` §4): `scripts/setup-dev.sh`, `audit.sh`,
`next-win-env.sh`, `build-android.sh`, `build-host.sh`, `build-firmware-tools.sh`,
`build-all.sh`, `package-apk.sh`, `test-all.sh`, `benchmark.sh`, `test-java-host.sh`,
`install-device.sh`, `collect-logs.sh`, `device-check.sh`, `validate-run.sh`, `clean.sh`.

Sprint 1 (fork CI): `.github/workflows/next-ci.yml` (ubuntu-24.04 + windows-latest jobs) and
`scripts/ci-sdk.sh` (idempotent SDK provisioning for CI runners).
