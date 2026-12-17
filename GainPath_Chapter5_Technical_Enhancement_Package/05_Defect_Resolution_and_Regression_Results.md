# Defect Resolution and Regression Results (`D-01` – `D-07`)

**Inspection Date:** 10 December 2026  
**Baseline Commit:** `f81fb2d5d48857c75cb5f1b8491086fc4bcceba6` (`codex/hybrid-workouts`)  
**Scope:** Independent verification of the seven original Chapter 5 defect register items (`D-01`–`D-07`) and current automated regression status across Mobile, Admin Web, shared packages, and Cloud Functions.

---

## 1. Executive Summary of Defect Status

| Defect ID | Original Summary (Nov 2026 Baseline) | Current Status (10 Dec 2026) | Root Cause / Technical Explanation |
|---|---|---|---|
| **D-01** | Mobile `MemberShell` / `CoachProfileFactory` `onOpenGroupClasses` named-parameter mismatch causing 25 suite-load failures | **RESOLVED** | Constructor contracts in `MemberShell`, `CoachProfileFactory`, and affected Mobile test fixtures are aligned. `flutter test` across `apps/mobile/test` now reports **0 suite-load failures** (down from 25) and **2,747 passing tests**. |
| **D-02** | 16 Mobile widget assertion failures | **OPEN (Updated: 29 fails across 14 files / 477 suites)** | Zero compilation/load failures remain; remaining 29 assertions reflect updated UI/UX layouts, flow refinements, and test-fixture alignment (e.g., `fitness_profile_flow_test.dart`: 7, `coach_directory_flow_test.dart`: 4, `coach_schedule_dashboard_ux_test.dart`: 3, `move_and_catch_view_test.dart`: 2, `routine_history_ui_test.dart`: 2). |
| **D-03** | 13 Admin Web assertion failures | **OPEN (Updated: 17 fails across 15 suites / 156 suites)** | 803 tests pass; remaining 17 failures stem from updated unified Overview Analytics PDF/reporting wording and layout/viewport assertions (e.g., `Partial: canonical backups only; FYP source unavailable`, `admin_operational_report_test.dart`, `branch_analytics_redesign_render_test.dart`). |
| **D-04** | 2 cross-feature architecture import violations | **OPEN (Updated: 5 imports across 4 files)** | Verified via `dart --packages=.dart_tool/package_config.json tool/check_architecture.dart` (exit `1`). Note: `test/` architecture-checker unit tests pass (22/22), which test the checker tool rather than the workspace itself. |
| **D-05** | Optional OTP password recovery flag | **OUT OF SCOPE / SUPERSEDED** | `ENABLE_PASSWORD_RECOVERY_OTP` is absent from the repository; production recovery uses Firebase email-link reset (`password_reset_test.dart`: 8 pass, 1 skip; `password_recovery_screen_test.dart`: 1 pass). |
| **D-06** | Announcement audience contract mismatch | **VERIFIED INTENTIONAL ALLOWLIST** | `firebase/firestore.rules` (lines 495–510) strictly allowlists the 12 announcement keys (`schemaVersion`, `title`, `body`, `status`, `revision`, `validFrom`, `validTo`, `createdAt`, `updatedAt`, `createdBy`, `updatedBy`, `publishedAt`). Client-only audience filtering does not require undocumented Firestore keys. |
| **D-07** | Missing physical Android device evaluation and live UAT | **PENDING HARDWARE ACCESS** | `adb devices -l` confirmed no physical Android handset was attached during the 10 Dec 2026 inspection. Exact physical measurement protocols are provided in `10_Manual_Physical_Testing_Checklist.md`. |

---

## 2. Detailed Investigation and Regression Evidence

### D-01 — Mobile Constructor Mismatch (`MemberShell` / `CoachProfileFactory`) — RESOLVED
- **Original Defect:** `CoachProfileFactory` and `MemberShell` expected an `onOpenGroupClasses` parameter not supplied by 25 legacy Mobile test files, causing immediate Dart compilation failures before any test assertions executed.
- **Verification Method:**
  1. Repository-wide search for `onOpenGroupClasses` across `apps/mobile` returned **0 unresolved call-site mismatches**.
  2. Full execution of `flutter test --machine` across `apps/mobile/test` (477 suites) completed with **0 suite-load errors** and **2,747 passing tests**.
- **Recovered Scenarios:** This resolution directly restored execution for `TC-5-01` (`mobile_auth_lifetime_test.dart`: 3/3 pass), `TC-5-03` (`password_reset_test.dart`: 8/8 pass, 1 skip; `password_recovery_screen_test.dart`: 1/1 pass), and `TC-5-46` (`fitness_profile_gate_test.dart`: 3/3 pass).

### D-02 — Mobile Widget Assertion Failures (29 / 2,831 tests)
- **Observed Distribution (10 Dec 2026, `raw_test_logs/mobile_test.json`):**
  - `fitness_profile_flow_test.dart`: 7 failures
  - `coach_directory_flow_test.dart`: 4 failures
  - `coach_schedule_dashboard_ux_test.dart`: 3 failures
  - `coach_availability_flow_test.dart`: 2 failures
  - `coaching_mock_presentation_continuity_test.dart`: 2 failures
  - `move_and_catch_view_test.dart`: 2 failures (large-text scroll/viewport assertions)
  - `routine_history_ui_test.dart`: 2 failures
  - Single-failure files (1 each): `arcade_redemption_confirmation_test.dart`, `connected_auxiliary_screens_test.dart`, `member_equipment_test.dart`, `member_local_progress_flow_test.dart`, `member_routine_discovery_flow_test.dart`, `real_workout_ui_test.dart`, `rewards_dashboard_layout_test.dart`.
- **Root Cause Analysis:** All 2,747 passing tests and 29 failing assertions occur within compiled, running widget trees. The failures reflect UI widget-tree and provider/copy refinements (such as updated dashboard layout, arcade ordering, and routine history day labels) where older test expectations have not yet been synchronised with the newer `MemberShell` / `Coaching` / `Arcade` UI widgets.

### D-03 — Admin Web Assertion Failures (17 / 850 tests)
- **Observed Distribution (10 Dec 2026, `raw_test_logs/admin_web_test.json`):**
  - `admin_operational_report_test.dart`: 2 failures
  - `admin_original_reporting_layout_test.dart`: 2 failures
  - Single-failure files (1 each): `admin_reporting_regression_test.dart`, `admin_shared_people_test.dart`, `admin_shared_reporting_test.dart`, `admin_shared_unavailable_sections_test.dart`, `admin_workout_reporting_test.dart` (`Expected: contains 'Partial: canonical backups only; FYP source unavailable'`), `admin_workout_reporting_ui_test.dart`, `branch_analytics_redesign_render_test.dart`, `branch_management_admin_render_test.dart`, `coaching_analytics_redesign_render_test.dart`, `exercise_catalog_status_ui_test.dart`, `firebase_feature_availability_test.dart`, `group_classes_admin_redesign_test.dart`, `reports_navigation_test.dart`.
- **Root Cause Analysis:** Following the 4–5 Nov and 10 Dec 2026 unified Admin and Overview Analytics PDF updates (which consolidated reporting projections and removed separate testing-only banners), legacy Admin tests asserting superseded provenance strings or fixed two-column viewport constraints fail against the updated production widgets.

### D-04 — Workspace Architecture Cross-Feature Imports (5 Imports)
- **Command:** `dart --packages=.dart_tool/package_config.json tool/check_architecture.dart` (exit code `1`).
- **Observed Violations:**
  1. `apps/mobile/lib/features/coaching/presentation/live_coach_earnings_view.dart:13`
  2. `apps/mobile/lib/features/fitness_profile/presentation/body_metrics_screen.dart:14`
  3. `apps/mobile/lib/features/workouts/presentation/workout_achievement_feedback.dart:6`
  4. `apps/mobile/lib/features/workouts/presentation/workout_achievement_feedback.dart:8`
  5. `apps/mobile/lib/features/workouts/presentation/workout_check_in_card.dart:8`
- **Important Distinction:** The 22 passing tests in root `test/` (`root_arch_test.json`) validate the architecture-checker parser itself; they do not establish zero architectural violations across `apps/mobile`.

### D-05 — Backend TypeScript & Vitest Failures (Non-Production / Test Harness)
- **Production TypeScript (`functions/tsconfig.json`):** **0 errors** (exit code `0`).
- **Test TypeScript (`functions/tsconfig.test.json`):** Exit code `2` with 7 type errors confined to two test files:
  - `test/group-classes-coach-read.test.ts` (6 `TS2322` errors assigning `{}` to `DocumentData`)
  - `test/reach-tap-participation.test.ts` (1 `TS18046` error: `'policy.games' is of type 'unknown'`)
- **Vitest Unit Suite (`functions_vitest.json`):** 2,539 passed, 15 failed, 2 skipped across 212 files:
  - `test/assistant-booking-callable.test.ts` (6 failures) and `test/assistant-booking-tools.test.ts` (8 failures): triggered `An active Basic or Premium membership is required for this action` because the callable now enforces `requireMembershipCapability` and the test mocks lack an active membership entitlement fixture.
  - `test/emulator-suites.test.ts` (1 failure): flags that `emulator/member-measurements.test.ts` expects guarded Firestore port `18127` (`firebase/member-measurements.emulator.test.json`) rather than the shared runner port list.

### D-06 — `gainpath_ui` Group Classes Failure (1 / 68 tests)
- `packages/gainpath_ui` reports 67 passed, 1 failed (`group_classes_redesign_test.dart`: `Member Group Classes Experience Class Details enforces membership tier eligibility`).

### D-07 — Physical Hardware & Unexecuted External Evaluations
- No physical Android device was connected at inspection time (`adb devices -l` empty). Consequently, current-build on-device BlazePose latency, live 6-exercise human repetition accuracy, live camera equipment recognition, SAF physical PDF export, and Xendit Test Mode end-to-end payment callbacks remain pending manual execution using `10_Manual_Physical_Testing_Checklist.md`.
