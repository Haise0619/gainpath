# 02 — Development Environment and System Scale Metrics

**Inspection Date:** 10 December 2026  
**Git Branch:** `codex/hybrid-workouts`  
**Commit SHA:** `f81fb2d5d48857c75cb5f1b8491086fc4bcceba6`  

---

## 1. Development and Evaluation Environment

| Component | Configured / CI Specification | Observed Local Evaluation Environment |
| --- | --- | --- |
| **Workstation CPU** | Ubuntu Linux (GitHub Actions CI) | Intel(R) Core(TM) i7-14700HX |
| **Installed / Usable RAM** | Standard CI runner | 24 GB installed (23.7 GB usable) |
| **Operating System** | Ubuntu (CI); Android 8.0+ (mobile target) | Microsoft Windows 11 Home Single Language |
| **Flutter SDK** | Flutter 3.38.9 (channel `stable`) | Flutter 3.38.9 (rev `67323de285`) |
| **Dart SDK** | `>=3.6.0 <4.0.0` (`pubspec.yaml`) | Dart 3.10.8 (Tools / DevTools 2.51.1) |
| **Android SDK / NDK** | `minSdk 26`, `compileSdk`/`targetSdk` inherited (36), NDK `28.2.13676358` | Inherited `compileSdk 36`, `targetSdk 36`, NDK `28.2.13676358` |
| **Android Build Tools** | AGP 8.11.1, Kotlin 2.2.20, Gradle 8.14, JVM target 17 | Verified in `apps/mobile/android/app/build.gradle.kts` & `settings.gradle.kts` |
| **Java Runtime** | Temurin 17 (Flutter CI), Temurin 21 (Backend CI) | Java(TM) SE Runtime Environment 20.0.2 |
| **Node.js & Package Mgr** | Node.js 22 (Cloud Functions runtime), `pnpm` 11 (frozen lockfile) | Node.js `v24.19.0` (global `pnpm` not on PATH; local binaries invoked via `node_modules`) |
| **Functions Toolchain** | TypeScript `^5.7.0`, `firebase-functions` `^6.4.0`, `firebase-admin` `^13.0.0`, `vitest` `^2.1.0` | Resolved: TypeScript 5.9.3, Firebase Functions 6.6.0, Admin SDK 13.10.0, Vitest 2.1.9 |
| **Android Evaluation Device** | Physical Xiaomi handset (historical Oct–Nov 2026 pose/PDF trials) | No physical Android device attached via `adb devices -l` during 10 Dec 2026 session |

---

## 2. Source Code and Test Suite Scale Metrics

### Counting Methodology
Metrics were computed directly across maintained source and test directories using PowerShell (`Get-ChildItem` + `[System.IO.File]::ReadAllLines`), including `.dart`, `.ts`, `.java`, and `.kt` files. Generated build outputs (`build/`, `.dart_tool/`, `node_modules/`, `functions/lib/`, `.pnpm-store/`) and third-party packages were strictly excluded. Comment lines (`//`, `/*`, `*`) and blank lines were separated from executable code-only lines. Raw CSV output is preserved in `metrics/codebase_metrics.csv`.

### Production Source Code Metrics

| Component / Package | Language(s) | Files | Total Lines | Code-Only Lines | Comment Lines | Blank Lines | Size (Bytes) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `apps/mobile/lib` | Dart | 571 | 135,496 | 128,589 | 1,569 | 5,338 | 5,207,388 |
| `apps/mobile/android/app/src` | Java / Kotlin | 17 | 1,901 | 1,761 | 47 | 93 | 95,909 |
| `apps/admin_web/lib` | Dart | 194 | 86,439 | 82,497 | 854 | 3,088 | 3,337,887 |
| `functions/src` | TypeScript | 288 | 25,644 | 24,282 | 686 | 676 | 2,073,468 |
| `packages/gainpath_ui/lib` | Dart | 49 | 14,170 | 13,363 | 188 | 619 | 520,896 |
| `packages/gainpath_domain/lib` | Dart | 127 | 10,686 | 9,769 | 266 | 651 | 375,229 |
| `packages/gainpath_pose/lib` | Dart | 33 | 5,850 | 5,456 | 172 | 222 | 205,924 |
| `packages/gainpath_data/lib` | Dart | 54 | 4,188 | 3,708 | 145 | 335 | 143,720 |
| `packages/gainpath_identity/lib` | Dart | 4 | 493 | 450 | 3 | 40 | 14,614 |
| **Total Production Source** | **Dart / TS / Java / Kt** | **1,337** | **284,867** | **269,875** | **3,930** | **11,062** | **11,975,035** |

### Test Code Metrics

| Test Suite Directory | Language | Files | Total Lines | Code-Only Lines | Comment Lines | Blank Lines | Size (Bytes) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `apps/mobile/test` | Dart | 509 | 84,017 | 80,478 | 447 | 3,092 | 3,235,176 |
| `apps/admin_web/test` | Dart | 168 | 31,181 | 29,145 | 286 | 1,750 | 1,198,388 |
| `functions/test` | TypeScript | 236 | 18,214 | 17,620 | 72 | 522 | 1,539,231 |
| `functions/emulator` | TypeScript | 73 | 6,847 | 6,627 | 62 | 158 | 580,229 |
| `packages/gainpath_pose/test` | Dart | 39 | 5,465 | 5,306 | 29 | 130 | 194,370 |
| `packages/gainpath_domain/test` | Dart | 49 | 3,945 | 3,784 | 1 | 160 | 137,900 |
| `packages/gainpath_data/test` | Dart | 36 | 3,330 | 3,203 | 3 | 124 | 115,237 |
| `packages/gainpath_ui/test` | Dart | 10 | 2,268 | 2,072 | 35 | 161 | 82,963 |
| `packages/gainpath_identity/test` | Dart | 4 | 583 | 545 | 1 | 37 | 19,941 |
| `test` (workspace architecture) | Dart | 1 | 255 | 243 | 2 | 10 | 11,694 |
| **Total Test Code** | **Dart / TypeScript** | **1,125** | **156,105** | **149,023** | **938** | **6,144** | **7,115,129** |

---

## 3. Architecture, Screen, Cloud Function, and Asset Metrics

### Screens & Routes
- **Mobile (`apps/mobile/lib`)**: **125** screen/page/route Dart files (`*_screen.dart`, `*_page.dart`, `*_route.dart`).
- **Admin Web (`apps/admin_web/lib`)**: **20** screen/page/route Dart files.

### Exported Firebase Cloud Functions (`functions/src/index.ts`)
Total exported entrypoints: **88** (verified 10 Dec 2026; updated from 85 on 25 Nov 2026 with `memberMeasurementsCommand`, `pairChatMediaCommand`, and `cleanupPairChatMedia`):

| Backend Module | Exported Functions | Representative Entrypoints |
| --- | ---: | --- |
| `coaching` | 37 | `createBookingHold`, `bookingConsultationNotesCommand`, `getCoachAvailabilityCommand`, `pairChatMediaCommand` |
| `commerce` | 17 | `getMembershipQuoteCommand`, `createMembershipPaymentCommand`, `paymentWebhook`, `createBookingPaymentCommand` |
| `recommendation` | 8 | `module13MemberCommand`, `module13AdminCommand`, `module13AcceptedWorkoutCreated`, `module13WorkoutBackupCreated` |
| `identity` | 6 | `provisionMemberRegistration`, `branchManagementCommand`, `adminMemberProvisioning`, `requestMemberDeactivationCommand` |
| `workouts` | 5 | `workoutBackupCommand`, `identifyEquipmentCommand`, `submitWorkoutSessionCommand`, `acknowledgeWorkoutConsentCommand` |
| `content` | 4 | `publishRoutineCommand`, `exerciseCatalogCommand`, `workoutProgramCommand`, `miniGameContentCommand` |
| `analytics` | 4 | `adminReportingCommand`, `adminWorkoutReportingCommand`, `adminCheckInReportingCommand`, `memberMeasurementsCommand` |
| `gamification` | 3 | `verifiedRewardsCommand`, `appCheckInCommand`, `rewardCatalogCommand` |
| `group-classes` | 1 | `groupClassesCommand` |
| `support` | 1 | `supportRequestCommand` |
| `chatbot` | 1 | `fitnessAssistantCommand` |
| `compliance` | 1 | `complianceCommand` |
| **Total** | **88** | |

### Database, AI Models, Audio Assets, and Build Artifacts
- **Firestore Composite Indexes**: **14** composite indexes and **1** field override (`firebase/firestore.indexes.json`); 2 additional indexes in `firebase/module13-demo.firestore.indexes.json`.
- **On-Device TFLite Models (`apps/mobile/assets/models/`)**:
  - `pose_detection.tflite`: **2,959,046 bytes** (2.82 MiB)
  - `pose_landmark_full.tflite`: **6,440,512 bytes** (6.14 MiB)
  - Total TFLite model footprint: **9,399,558 bytes** (8.96 MiB)
- **Voice Audio Assets (`apps/mobile/assets/audio/`)**:
  - `.ogg`: 47 files (622,259 bytes)
  - `.wav`: 37 files (971,874 bytes)
  - Total audio clips: **84 files** (**1,594,133 bytes** / 1.52 MiB), including the 77-clip V1 Kokoro coaching pack (`manifest.json`).
- **Compiled Build Artifacts (observed in `build/` outputs)**:
  - Android Release APK (`app-release.apk`): **106,901,617 bytes** (**101.95 MB**)
  - Android Profile APK (`app-profile.apk`): **130,876,709 bytes** (**124.81 MB**)
  - Android Debug APK (`app-debug.apk`): **236,357,808 bytes** (**225.41 MB**)
  - Admin Web Build (`apps/admin_web/build/web`): **51 files**, **37,948,638 bytes** (**36.19 MB**)
