# Final Automated Test Results and Code Coverage

**Execution Date:** 10 December 2026  
**Baseline Commit:** `f81fb2d5d48857c75cb5f1b8491086fc4bcceba6` (`codex/hybrid-workouts`)  
**Workstation:** Windows 11 Home, Intel Core i7-14700HX, 23.7 GB usable RAM, Flutter 3.38.9, Dart 3.10.8, Node v24.19.0, Java 20.0.2.

---

## 1. Automated Test Suite Execution Matrix

All test suites were executed directly against the 10 December 2026 workspace; raw logs and machine-readable JSON outputs are preserved in `raw_test_logs/`.

| Suite / Package | Toolchain & Command | Files / Suites | Executed Tests | Passed | Failed | Skipped | Load Errors | Exit Code | Log File |
|---|---|---|---|---:|---:|---:|---:|---:|---|
| **`gainpath_pose`** | `flutter test --machine --coverage` | — | 407 | 407 | 0 | 0 | 0 | 0 | `raw_test_logs/gainpath_pose_test.json` |
| **`gainpath_domain`** | `flutter test --machine --coverage` | — | 199 | 199 | 0 | 0 | 0 | 0 | `raw_test_logs/gainpath_domain_test.json` |
| **`gainpath_data`** | `flutter test --machine --coverage` | — | 166 | 166 | 0 | 0 | 0 | 0 | `raw_test_logs/gainpath_data_test.json` |
| **`gainpath_identity`** | `flutter test --machine --coverage` | — | 26 | 26 | 0 | 0 | 0 | 0 | `raw_test_logs/gainpath_identity_test.json` |
| **`gainpath_ui`** | `flutter test --machine --coverage` | — | 68 | 67 | 1 | 0 | 0 | 1 | `raw_test_logs/gainpath_ui_test.json` |
| **Root Architecture Tests (`test/`)** | `flutter test --machine` | — | 22 | 22 | 0 | 0 | 0 | 0 | `raw_test_logs/root_arch_test.json` |
| **Mobile App (`apps/mobile`)** | `flutter test --machine` | 477 | 2,831 | 2,747 | 29 | 55 | 0 | 1 | `raw_test_logs/mobile_test.json` |
| **Admin Web (`apps/admin_web`)** | `flutter test --machine` | 156 | 850 | 803 | 17 | 30 | 0 | 1 | `raw_test_logs/admin_web_test.json` |
| **Backend Unit (`functions`)** | `node node_modules/vitest/vitest.mjs run --reporter=json` | 212 (208 pass, 3 fail, 1 skip) | 2,556 | 2,539 | 15 | 2 | — | 1 | `raw_test_logs/functions_vitest.json` |
| **Firebase Emulator Suites (`functions`)** | `node emulator/run-suites.cjs` (`vitest.emulator.config.ts`) | 46 (43 pass, 3 fail) | 239 | 230 | 1 | 8 | 2 | 1 | `raw_test_logs/emulator_suites.log` |
| **Total Observed Automated Checks** | — | — | **7,364** | **7,206** | **63** | **95** | **2** | — | — |

> **Methodological Note:** Suite-load errors (e.g., `emulator/member-measurements.test.ts` expecting guarded port `18127` and `emulator/pair-chat-media.test.ts`) are reported separately from individual assertion failures (`63` assertions across all suites). Notably, `apps/mobile` improved from **25 suite-load errors** in the November baseline to **0 suite-load errors** and **2,747 passing tests** following resolution of `D-01`.

---

## 2. Static Analysis, Type Checking, and Build Verification

| Check | Command | Result | Details | Log / Artifact |
|---|---|---|---|---|
| **Backend Prod TypeScript** | `node node_modules/typescript/bin/tsc -p tsconfig.json --noEmit` | **PASS (Exit 0)** | 0 errors across production Cloud Functions | — |
| **Backend Test TypeScript** | `node node_modules/typescript/bin/tsc -p tsconfig.test.json --noEmit` | **FAIL (Exit 2)** | 7 type errors in `group-classes-coach-read.test.ts` (6) & `reach-tap-participation.test.ts` (1) | `raw_test_logs/functions_tsc_test.log` |
| **Dart Package Analysis** | `dart analyze packages/... tool` | **INFO ONLY (Exit 2)** | 25 lint infos (`curly_braces_in_flow_control_structures`, 1 `unnecessary_import`, 1 `prefer_const_declarations`); **0 errors, 0 warnings** | `raw_test_logs/dart_analyze.log` |
| **Workspace Architecture Checker** | `dart --packages=.dart_tool/package_config.json tool/check_architecture.dart` | **FAIL (Exit 1)** | 5 cross-feature imports in `apps/mobile` (`D-04`) | Documented in `05_Defect_Resolution_and_Regression_Results.md` |
| **Existing Android APK Artifacts** | `build/app/outputs/flutter-apk/` | **PRESENT** | `app-release.apk` (101.95 MB), `app-profile.apk` (124.81 MB), `app-debug.apk` (225.41 MB) | Verified on disk (10 Dec 2026) |
| **Existing Admin Web Build** | `apps/admin_web/build/web/` | **PRESENT** | 51 files, 37,948,638 B (36.19 MB) | Verified on disk (10 Dec 2026) |

---

## 3. Code Coverage Report (LCOV — 10 December 2026)

Line coverage was collected via `flutter test --coverage` for all five shared Dart/Flutter packages. Raw LCOV files are archived in `coverage/`.

| Package | LCOV File | Lines Hit (`LH`) | Lines Found (`LF`) | Line Coverage (%) | Critical Logic Covered |
|---|---|---:|---:|---:|---|
| **`gainpath_pose`** | `coverage/gainpath_pose_lcov.info` | 2,906 | 3,012 | **96.48%** | 6 exercise biomechanical state machines, One Euro filter, `LatestPoseProcessor`, angle geometry |
| **`gainpath_data`** | `coverage/gainpath_data_lcov.info` | 1,023 | 1,186 | **86.26%** | Firestore/HTTP repository adapters, offline backup queue, digest verification |
| **`gainpath_identity`** | `coverage/gainpath_identity_lcov.info` | 146 | 190 | **76.84%** | `AuthBloc` session lifecycle, revision invalidation, role claims |
| **`gainpath_ui`** | `coverage/gainpath_ui_lcov.info` | 3,591 | 5,579 | **64.37%** | Shared Member/Admin UI components, workout controls, group class sheets |
| **`gainpath_domain`** | `coverage/gainpath_domain_lcov.info` | 2,581 | 4,114 | **62.74%** | Entities, membership quotes, booking state invariants, domain validation |
| **Combined Shared Packages (Weighted)** | — | **10,247** | **14,081** | **72.77%** | Weighted sum (`sum(LH) / sum(LF)`), not an unweighted mean |

### Coverage Tooling Limitation (Backend TypeScript)
Running Vitest with `--coverage` in `functions/` reported `MISSING DEPENDENCY Cannot find dependency '@vitest/coverage-v8'`. Rather than modifying `functions/package.json` or lockfiles outside task scope, this genuine tooling limitation is recorded explicitly.
