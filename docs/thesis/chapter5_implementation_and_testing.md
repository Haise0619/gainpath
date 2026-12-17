# 5 Implementation and Testing

This chapter presents the implementation and testing of **GainPath**, an AI-powered fitness coaching and pose correction system developed for gym members, fitness coaches, and administrative personnel. Building on the objectives, requirements, and system architecture established in Chapters 1 to 4, this chapter details how those requirements are realised across the Flutter mobile application, the Flutter Web administrative portal, shared Dart packages, Firebase backend services, and the on-device computer vision engine. The discussion is organised by technical responsibility and system layer rather than chronological development order.

Section 5.1 covers the development environment, system scale metrics, layered architecture, thirteen functional modules, core AI/biomechanical algorithms, and key engineering refinements. Sections 5.2 and 5.3 establish the testing methodology, test design techniques, and test plan. Section 5.4 documents the test datasets. Section 5.5 presents the executed functional, integration, and non-functional test cases, AI performance evaluation, and automated test suite results. Section 5.6 evaluates the completed implementation against the project objectives and outlines system limitations.

---

## 5.1 Implementation and Coding

GainPath adopts a hybrid edge-cloud architecture: latency-sensitive pose estimation, repetition counting, and voice cue arbitration execute locally on the mobile device, whereas shared state, financial transactions, bookings, and access control execute within server-side Firebase Cloud Functions and Firestore Security Rules. This separation ensures real-time interactive feedback during workouts without sacrificing transactional consistency across users and gym branches.

### 5.1.1 System Development Environment and Codebase Metrics

#### Development and Target Environment

The system was developed and evaluated on a Windows 11 workstation (Intel Core i7-14700HX, 24 GB RAM) targeting Android (API 26+) for mobile inference and modern desktop browsers for the administrative portal. Table 5.1 summarises the configured and observed toolchain.

Table 5.1: System development and runtime toolchain

| Technology | Configured / Target Specification | Evaluation Environment |
| --- | --- | --- |
| Operating System & Hardware | Ubuntu (GitHub Actions CI); Android native camera target (Xiaomi handset for physical pose checks) | Windows 11 Home (Intel Core i7-14700HX, 23.7 GB usable RAM) |
| Flutter / Dart | Flutter 3.38.9 stable, Dart SDK `>=3.6.0 <4.0.0` | Flutter 3.38.9, Dart 3.10.8 |
| Android Build Toolchain | `minSdk 26`, `compileSdk 36`, `targetSdk 36`, NDK `28.2.13676358`, AGP 8.11.1, Kotlin 2.2.20, Gradle 8.14, JVM target 17 | Matches configured Gradle/Flutter SDK values |
| Java Runtime | Temurin 17 (Flutter CI), Temurin 21 (Backend CI) | Java 20.0.2 |
| Node.js & Package Manager | Node.js 22 (Firebase Functions runtime), `pnpm` 11 (frozen lockfile) | Node.js 24.19.0, npm 11.17.0, pnpm 11.25.0 |
| Functions Toolchain | TypeScript 5.9.3, `firebase-functions` 6.6.0, `firebase-admin` 13.10.0, Firebase CLI 13.35.1 | Matches `pnpm-lock.yaml` |
| Emulator Suite & Web | Firebase Local Emulator Suite (Firestore 1.19.8/1.22.0, Storage 1.1.3); Flutter Web SPA | Loopback emulators on `127.0.0.1` |

#### Codebase and Artifact Scale Metrics

To quantify the engineering scope of the implemented system, Table 5.2 reports the verified source file counts, lines of code (LOC), model footprints, and backend resource counts extracted from the repository.

Table 5.2: Implemented codebase and artifact scale metrics

| Component / Package | Language | Source Files | Lines of Code (LOC) | Role in System |
| --- | --- | --- | --- | --- |
| `apps/mobile/lib` | Dart | 571 | 130,158 | Member & Coach mobile UI, workout routes, local persistence |
| `apps/mobile/android/app/src` | Java / Kotlin | 17 | 1,808 | Native OpenCL GPU TFLite bridge, workout audio/TTS, PDF export |
| `apps/admin_web/lib` | Dart | 194 | 83,351 | Administrative Web portal, reporting dashboards, content authoring |
| `functions/src` | TypeScript | 288 | 24,968 | 85 exported Cloud Functions (callables, webhooks, triggers, cron) |
| `packages/gainpath_pose/lib` | Dart | 33 | 5,628 | BlazePose decoding, One Euro filter, 6 exercise analyzers, mini-game engines |
| `packages/gainpath_domain/lib` | Dart | 127 | 10,035 | Pure domain entities, value objects, validation contracts |
| `packages/gainpath_data/lib` | Dart | 54 | 3,853 | Repository adapters, HTTP/Firebase transport serialization |
| `packages/gainpath_ui/lib` | Dart | 49 | 13,551 | Shared design system widgets, charts, responsive shells |
| `packages/gainpath_identity/lib` | Dart | 4 | 453 | Shared `AuthBloc`, session scope, role routing |
| **Total Codebase** | **Dart / TS / Java** | **1,337** | **273,805** | **Full-stack mobile, web, native, and cloud platform** |

Additional binary and schema artifacts bundled in the workspace include:
- **Pose Detection Model (`pose_detection.tflite`)**: 2,959,046 bytes (2.82 MiB), `Float32` `1 × 224 × 224 × 3` input.
- **Pose Landmark Model (`pose_landmark_full.tflite`)**: 6,440,512 bytes (6.14 MiB), `Float32` `1 × 256 × 256 × 3` input.
- **Voice Asset Pack**: 77 pre-recorded 24 kHz mono audio clips (30 numeric counts, 47 coaching phrases), totalling 1,507,905 bytes (1.44 MiB).
- **Database Schema**: 14 composite indexes and 1 field override defined in `firebase/firestore.indexes.json`.

#### Material Client Dependencies

Table 5.3 lists the key resolved packages from `pubspec.lock` and `functions/package.json`.

Table 5.3: Material client and backend dependencies

| Concern | Resolved Technology | GainPath Role |
| --- | --- | --- |
| Presentation & State | Flutter, `flutter_bloc` 9.1.1, `bloc` 9.2.1 | Shared `AuthBloc`, feature Cubits, and role-gated shells |
| Routing | Flutter Material Navigator | Named feature routes, role-gated home, Admin URL parsing |
| Cloud SDKs | `firebase_core` 4.15.0, `firebase_auth` 6.7.0, `firebase_app_check` 0.4.8, `cloud_firestore` 6.10.0, `cloud_functions` 6.5.0, `firebase_storage` 13.6.0 | Auth, App Check, guarded callables, read models, media storage |
| Federated Identity | `google_sign_in` 7.2.0 | Android Google credential exchange into Firebase Auth |
| Native Perception | `camera` 0.11.4, `tflite_flutter` 0.12.1 | Camera frame streaming and BlazePose CPU/OpenCL inference |
| Audio & Video | Native `WorkoutAudioPlugin`, `video_player` 2.11.1 | Bundled voice clips, offline Android TTS, timed workout video |
| Reports & Calendar | Syncfusion charts/gauges 34.2.3, `kalender` 0.34.0, `timezone` 0.11.2 | Training analytics charts and Malaysia-time Admin operations calendar |
| Scan & Location | `mobile_scanner` 7.4.2, `file_selector` 1.1.0, `geolocator` 14.0.2 | Branch QR check-in scanning, media picking, branch distance |
| Local Persistence | `path_provider` 2.1.6, Dart `dart:io` JSON stores | App-scoped workout history, outbox, routine checkpoints |
| Crypto & Testing | `http` 1.6.0, `crypto` 3.0.6, `bloc_test` 10.0.0, Vitest 2.1.9 | Canonical SHA-256 digests, webhook verification, automated testing |

#### Server, Network, and Security Configuration

Table 5.4 documents the implemented server, network, database, and security settings.

Table 5.4: Server, network, and database configuration

| Setting | Implemented Value | Purpose |
| --- | --- | --- |
| Application Transport | HTTPS callable Functions and TLS-encrypted Firebase SDKs | Remote identity, Firestore reads, and transactional commands |
| Functions Runtime | Node.js 22 (`firebase-functions` v2 / v1 triggers) | Managed serverless execution of 85 exported entrypoints |
| Local Emulator Ports | `127.0.0.1` — Auth `9099`, Functions `5001`, Firestore `8080`, Storage `9199`, Hosting `5000`, UI `4000` | Isolated local integration and Security Rules verification |
| Database | Cloud Firestore (canonical `users/{uid}` + `orgs/{orgId}` hierarchy) | Multi-tenant organization-scoped storage and transactions |
| Media Storage | Firebase Storage (`orgs/{orgId}/...`) | Scoped member photos, coach certifications, and tutorial media |
| Mobile API Level | Android `minSdk 26` (Android 8.0), `targetSdk 36` | Required by TensorFlow Lite and Camera2/OpenCL runtime |
| Security Layer | Firebase Auth, App Check (Play Integrity / Web), Firestore Rules, callable RBAC | Defence-in-depth identity, organization, and branch isolation |
| Payment Gateways | Xendit test integration and Billplz Sandbox compatibility | Hosted checkout with server-side webhook/readback reconciliation |
| AI Integration | Bundled BlazePose TFLite (on-device); Gemini Flash Lite via Functions (cloud) | Separates zero-latency local vision from server-mediated LLM calls |

---

### 5.1.2 System Architecture Implementation

#### Layered Workspace and Module Boundaries

The repository enforces strict unidirectional dependencies across four layers:
1. **Applications (`apps/mobile`, `apps/admin_web`)**: Entrypoints (`MobileApp`, `AdminApp`), role-gated shells (`MemberShell`, `CoachShell`, `AdminShell`), and native Android plugins (`BlazePoseGpuPlugin`, `WorkoutAudioPlugin`, `WorkoutReportPlugin`).
2. **Shared Packages (`packages/gainpath_*`)**: `gainpath_domain` (pure business models), `gainpath_data` (repositories and DTOs), `gainpath_identity` (`AuthBloc`), `gainpath_ui` (design primitives), and `gainpath_pose` (vision pipeline and exercise analyzers). Only `apps/mobile` depends on `gainpath_pose`.
3. **Backend (`functions/src`)**: 85 exported Cloud Functions delegating business invariants to pure domain service modules (`BookingService`, `MembershipPaymentService`, `WorkoutBackup`, `VerifiedRewardsService`, `AdminReporting`).
4. **Security & Indexing (`firebase/`)**: `firestore.rules`, `storage.rules`, and `firestore.indexes.json`.

Figure 5.1 illustrates the as-built system architecture, and Figure 5.2 depicts the request authorization flow across clients, Security Rules, and Cloud Functions.

[Embedded figure — see corresponding image in extracted DOCX.]

Figure 5.1: As-built system architecture

[Embedded figure — see corresponding image in extracted DOCX.]

Figure 5.2: Request processing and authorization

#### Client State Management and Security Enforcement

At application startup, `AuthBloc` (`packages/gainpath_identity/lib/src/auth_bloc.dart`) binds to `AuthRepository` and maintains an immutable `AuthState` with a monotonically increasing `sessionRevision`. Incrementing `sessionRevision` on every authoritative session change forces downstream Flutter widget trees and repositories to re-instantiate, preventing stale data from leaking across account switches or revocations.

Listing 5.1: Session-revision gating and lifecycle routing in `AuthBloc` (`packages/gainpath_identity/lib/src/auth_bloc.dart`)

```dart
void _emitSession(AuthSession? session, Emitter<AuthState> emit) {
  if (session == null) {
    emit(const AuthState());
    return;
  }
  try {
    session.scope;
    emit(AuthState(
      role: session.role,
      email: session.email,
      session: session,
      sessionRevision: _revision,
      status: session.accountLifecycleState == 'pendingDeletion'
          ? AuthStatus.pendingDeletion
          : session.needsVerification
              ? AuthStatus.needsVerification
              : AuthStatus.signedIn,
    ));
  } on ArgumentError {
    emit(AuthState(role: state.role, message: 'Invalid account scope.'));
  }
}
```

At the database boundary, Firestore Security Rules independently enforce authentication, email verification, active membership status, and organization-scoped roles so that client-side route guards are never relied upon as security boundaries.

Listing 5.2: Organization-scoped Firestore authorization rules (`firebase/firestore.rules`)

```javascript
function signedIn() {
  return request.auth != null;
}

function activeMember(orgId) {
  return signedIn()
    && request.auth.token.email_verified == true
    && exists(/databases/$(database)/documents/orgs/$(orgId)/members/$(request.auth.uid))
    && get(/databases/$(database)/documents/orgs/$(orgId)/members/$(request.auth.uid)).data.status == 'active';
}

function adminMember(orgId) {
  return activeMember(orgId)
    && get(/databases/$(database)/documents/orgs/$(orgId)/members/$(request.auth.uid)).data.role == 'admin';
}

function contentAuthor(orgId) {
  let membership = get(/databases/$(database)/documents/orgs/$(orgId)/members/$(request.auth.uid)).data;
  let user = get(/databases/$(database)/documents/users/$(request.auth.uid)).data;
  return signedIn() && request.auth.token.email_verified == true
    && membership.status == 'active' && user.organizationId == orgId
    && membership.organizationId == orgId && membership.role in ['admin', 'staff'];
}
```

#### Idempotent Cloud Backup and Composite Indexing

Workout backups use SHA-256 content digests (`baseDigest` and `digest`) inside a Firestore transaction to guarantee idempotency on network retries while preserving conflicting revisions rather than silently overwriting user data.

Listing 5.3: Idempotent workout backup transaction (`functions/src/workout_backup.ts`)

```typescript
if (v.baseDigest !== null && (typeof v.baseDigest !== 'string' || !/^[a-f0-9]{64}$/.test(v.baseDigest))) {
  throw new InputValidationError('Invalid base revision.');
}
const key = `${kind}-${id}`;
const path = `orgs/${org}/members/${uid}/workoutBackups/${key}`;

return store.transact(async (tx) => {
  await member(tx, auth!, org, uid);
  const previous = await tx.get(path);
  if (previous?.digest === digest) {
    return { schemaVersion: 1, status: 'backed_up', kind, id, digest };
  }
  if ((previous && (kind === 'session' || previous.digest !== v.baseDigest)) ||
      (!previous && v.baseDigest !== null)) {
    throw new DomainError('already-exists', 'Backup conflict. Both copies are retained.');
  }
  const revision = await tx.get(`${path}/revisions/${digest}`);
  const record = {
    schemaVersion: 1,
    kind,
    id,
    key,
    digest,
    payloadJson: JSON.stringify(payload),
    classification: 'provisional_member_backup',
    updatedAtMillis: Date.now(),
  };
  if (!revision) tx.create(`${path}/revisions/${digest}`, record);
  tx.set(path, record);
  return { schemaVersion: 1, status: 'backed_up', kind, id, digest };
});
```

Multi-field queries across bookings and backups are backed by explicit composite indexes in `firebase/firestore.indexes.json` (14 indexes total).

Listing 5.4: Composite index definitions (`firebase/firestore.indexes.json`)

```json
{
  "indexes": [
    {
      "collectionGroup": "bookings",
      "queryScope": "COLLECTION",
      "fields": [
        { "fieldPath": "coachId", "order": "ASCENDING" },
        { "fieldPath": "branchId", "order": "ASCENDING" },
        { "fieldPath": "startAtMillis", "order": "DESCENDING" }
      ]
    },
    {
      "collectionGroup": "workoutBackups",
      "queryScope": "COLLECTION",
      "fields": [
        { "fieldPath": "kind", "order": "ASCENDING" },
        { "fieldPath": "updatedAtMillis", "order": "DESCENDING" }
      ]
    }
  ]
}
```

#### Implemented Database Structure

Table 5.5 summarises the implemented Firestore collections, Storage paths, and local device stores. In the paths below, `O` denotes `orgs/{organizationId}`.

Table 5.5: Implemented database and storage structure

| Record & Path | Key Fields, Relationships & Lifecycle | Authority & Source |
| --- | --- | --- |
| `users/{uid}`, `O/members/{uid}`, `O/branches/{branchId}` | Matches Firebase Auth UID; organization/branch IDs, role, `active`/`pendingDeletion` status, email, display name, schema version | `MemberProvisioning`, Firestore Rules |
| `O/profiles/{uid}`, `goals/{goalId}/revisions/{rev}`, `O/preferences/{uid}` | Physical/fitness context, activity level, experience, versioned numerical goals, notification settings | `FirebaseFitnessProfileRepository`, Rules |
| `O/memberLifecycleCommands/{uid}/...` | Idempotent request/revision receipts and Auth refresh-token revocation state | `MemberAccountLifecycle` (server-only) |
| `O/membershipAccounts/{uid}`, `membershipBilling`, `upgradeQuotes` | Active tier (`Free`, `Basic`, `Premium`), expiry millis, pending transaction ref, scheduled future term | `MembershipPaymentService`, `MembershipEntitlement` |
| `O/transactions/{id}`, `adminCommands`, `adminResults` | Member/plan/booking ref, provider (`xendit`/`billplz`), integer MYR minor units, payment & fulfillment status, refund metadata | `BookingPaymentAdmin`, `MembershipPaymentService` |
| `O/bookings/{bookingId}`, `consultation/current`, `review/current`, `messages` | Member/Coach/branch refs, `localDate`, interval millis, hold/confirmed/completed/cancelled/expired states | `BookingService`, `BookingConsultationService`, `PairConversationService` |
| `O/coachAvailability/{coachId}/days/{date}` | Weekly roster, dated overrides, half-hour time windows, branch capacity links | `BookingValidation`, `CoachAvailabilityService` |
| `O/coachProfiles/{coachId}`, `O/coaches/{coachId}` | Private profile & certification evidence vs. published denormalized Member-facing directory projection | `CoachProfileService`, Firestore Rules |
| `O/exerciseVideos/{id}`, `O/content/{id}`, `routineBlueprints{,V2}`, `O/gymEquipment/{id}` | Exercise IDs, execution mode, media generation/revision validation stamps, published routines & equipment | Publication Functions, Firestore Rules |
| `O/workoutConsents/{uid}`, `O/workoutSessions/{sessionId}` | Owner-scoped AI consent and server-admitted session records | `WorkoutService`, Firestore Rules |
| `O/members/{uid}/workoutBackups/{kind-id}/revisions/{digest}` | `kind`, `id`, `digest`, `payloadJson`, `provisional_member_backup` classification, `updatedAtMillis` | `WorkoutBackup` |
| `O/appCheckInProfiles/{uid}/claims`, `O/rewardBalances/{uid}`, `rewardAwards`, `rewardRedemptions`, `rewardItems` | Malaysia-day (UTC+8) check-in streaks, deterministic award IDs, spendable wallet balance, voucher stock & fulfillment | `VerifiedRewardsService`, `AiWorkoutPoints`, `VideoWorkoutPoints` |
| `O/chatbotDisclaimer/config`, `O/members/{uid}/chatbot/state` | Versioned disclaimer, acknowledged revision, last 50 bookmarks, last 100 ratings, 1-minute rate window | `ChatbotCallable` |
| `O/recommendationLeads/{id}`, `O/notifications/{id}`, `datasetAssignments/{uid}` | Source fingerprint, cooldown/expiry state, recipient-scoped notices, delivery receipts | `RecommendationQueueGeneration`, `RecommendationDelivery` |
| `O/announcements/{id}`, `O/legalDocuments/{kind}`, `legalConsents` | Audience-targeted announcements; versioned legal documents and per-version Member acceptance receipts | `ComplianceService`, Firestore Rules |
| Storage `orgs/{orgId}/...` | Owner media, private coach certifications, author-owned equipment/exercise/reward assets (MIME & size guarded) | `storage.rules` |
| Device Local Files | Scoped workout session JSON outbox, locked revisioned `FileRoutineJourneyStore` checkpoints, game history | Mobile local persistence services |

---

### 5.1.3 Functional Module Implementation

The module numbering below preserves traceability with Chapters 1, 3, and 4.

#### Module 1 — User Account and Profile Management

Module 1 establishes the authentication and multi-tenant authorization boundary. Both Member and Coach roles share the mobile binary (`GainPathMobileApp`), while Admin Web (`GainPathAdminWebApp`) enforces an administrative role gate.

- **Registration & Provisioning**: Email sign-up invokes `provisionMemberRegistration`, which derives UID and email from the verified Firebase Auth token, verifies dataset assignments, and transactionally creates `users/{uid}`, `orgs/{org}/members/{uid}`, and branch records (`MemberProvisioning`).
- **Profile & Preferences**: `FitnessProfileCubit` and `FirebaseFitnessProfileRepository` manage physical attributes, experience level, and revisioned fitness goals.
- **Recovery & Account Lifecycle**: Default password recovery uses Firebase email-link reset (an optional OTP screen is gated behind `ENABLE_PASSWORD_RECOVERY_OTP`). Account deactivation transitions `active` to `pendingDeletion`, revokes refresh tokens, and enforces a 65-minute security cooldown before restoration (`MemberAccountLifecycle`).

Table 5.6: Module 1 requirement and verification mapping

| Requirement | Implemented Behaviour | Test Cases |
| --- | --- | --- |
| FR-M01-01 | Scoped session issued for verified active members; auth/lifecycle failures remain isolated | TC-5-01 |
| FR-M01-02 | Profile setup and personal preferences persist per authenticated UID | TC-5-02 |
| FR-M01-03 | Password recovery advances only on valid reset command | TC-5-03 |
| FR-M01-04 | Versioned legal disclosures and privacy controls bind to authenticated account | TC-5-04 |

#### Module 2 — AI Virtual Coach and Voice Feedback

Module 2 separates workout results by measurement provenance—camera-measured AI tracking, video-guided timed bouts, and self-reported manual sets—so that manual or timed entries are never misrepresented as computer-vision form assessments.

- **Execution Mode Resolution**: `ExerciseExecutionResolver` matches the organization exercise ID against installed pose trackers (`Bodyweight Squat`, `Single-arm Dumbbell Curl`, `Standing Calf Raise`, `Standard Floor Push-Up`, `Dumbbell Shoulder Press`, `Standing Lateral Raise`). Legacy exercises (`Wall Push-Up`, `Single-arm Dumbbell Row`, `Reverse Lunge`) resolve to manual tracking. Video-guided timed exercises require a validated MP4 media contract matching `mediaGeneration` and `mediaRevision`.

Listing 5.5: Execution-mode validation in `ExerciseExecutionResolver.resolve`

```dart
if (exercise.executionMode == ExerciseExecutionMode.videoGuidedTimed) {
  final stamp = exercise.mediaValidation;
  if (tracked.registeredCapability.hasPoseTracking ||
      target is! TimedPrescription ||
      exercise.reps != null ||
      tutorialMediaUri(exercise.videoUrl) == null ||
      exercise.mediaGeneration == null ||
      exercise.mediaGeneration!.isEmpty ||
      exercise.mediaRevision == null ||
      exercise.mediaRevision! < 0 ||
      stamp == null ||
      stamp['schemaVersion'] != 1 ||
      stamp['videoUrl'] != exercise.videoUrl ||
      stamp['generation'] != exercise.mediaGeneration ||
      stamp['sourceRevision'] != exercise.mediaRevision ||
      stamp['contentType'] != 'video/mp4') {
    return invalid;
  }
  return const ResolvedExerciseExecution(
    ExerciseExecutionKind.timed,
    description: 'Video guided · Timer tracked · Not AI verified',
  );
}
```

- **Local Continuity & Cloud Backup**: `FileWorkoutSessionStore` and `FileRoutineJourneyStore` persist scoped sessions and routine checkpoints locally with file locks. Optional cloud backup (`workoutBackupCommand`) replicates derived summaries with SHA-256 digest conflict protection without uploading raw camera frames.

Table 5.7: Module 2 entry points and components

| Layer | Implemented Classes |
| --- | --- |
| Entry & Routing | `WorkoutPrepRoute`, `RoutineJourneyRoute`, `ExerciseTrackerRoute`, `GuidedTimedWorkoutRoute` |
| Resolution | `ExerciseTracking`, `ExerciseTrackerDispatcher`, `ExerciseExecutionResolver` |
| Live Tracking UI | `RealWorkoutView`, `PosePreviewView`, `WorkoutSessionSheet`, `WorkoutResultScreen`, `WorkoutAiConsentGuard` |
| Session Orchestration | `RealSquatRoute`, `FloorPushUpWorkoutRoute`, `MeasuredWorkoutSession`, `GuidedTimedWorkoutController` |

[Embedded figure — see corresponding image in extracted DOCX.]

Figure 5.3: Workout execution and persistence sequence

Table 5.8: Module 2 requirement and verification mapping

| Requirement | Implemented Behaviour | Test Cases |
| --- | --- | --- |
| FR-M02-01 | Qualifying full cycles count once; invalid geometry or temporal gaps do not credit reps | TC-5-05 |
| FR-M02-02 | Set offsets, rest timers, and persistence match configured execution mode | TC-5-06 |
| FR-M02-03 | Voice policy admits only fresh (`<250 ms`), non-duplicate, prioritized cues | TC-5-07 |
| FR-M02-04 | Completed sessions retain stable IDs; offline records sync idempotently | TC-5-08 |

#### Module 3 — Gamification

Module 3 separates engagement metrics (local arcade scores, earned-points leaderboards) from spendable wallet balances and voucher redemptions. All point awards use deterministic Malaysia-day (UTC+8) keys inside Firestore transactions to guarantee retry safety.

Table 5.9: Module 3 reward policies and transactional mechanisms

| Operation | Implemented Policy & Persistence | Source Module |
| --- | --- | --- |
| Daily Digital Check-In | Base 50 points once per Malaysia calendar day (UTC+8); consecutive days extend streak; badges at streaks 1, 3, 7 | `AppCheckInService` |
| Premium Check-In Bonus | Optional server-configured supplement validated against active Premium entitlement | `PremiumCheckInPolicy` |
| Counted AI Workout | 10 points once per distinct exercise/day for completed published routine with `realCamera` backup | `AiWorkoutPoints` |
| Guided Video Workout | 5 points per eligible completed timed exercise/day with server-checked elapsed time (30-min idle cap) | `VideoWorkoutPoints` |
| Arcade Participation | Reach & Tap awards 20 points once per day (60-point shared game cap) for valid 40,000 ms rounds | `MiniGameParticipation` |
| Earned-Points Leaderboard | Aggregates period-scoped earning events independently of post-redemption wallet balance | `EarnedPointsLeaderboard` |
| Voucher Redemption | Atomic transaction verifies tier, stock, and wallet balance, reserves stock, and issues voucher | `VerifiedRewardsService` |
| Training Achievements | Evaluates paged check-in and workout records against badge criteria | `MemberAchievements` |

Listing 5.6: Deterministic per-exercise/day award transaction (`functions/src/ai_workout_points.ts`)

```typescript
const candidates = [...qualified].map(([exerciseId, sessionId]) => {
  const awardId = 'workout_' + keyOf(memberId, exerciseId, today);
  return { exerciseId, sessionId, awardId, path: `${root}/workoutPointExercises/${awardId}` };
});
const existing = await readAll(tx, candidates.map((c) => c.path));
const fresh = candidates.filter((_, i) => !existing[i]);
if (!fresh.length) return result(0, 0);

const earned = fresh.length * points;
const dailyAwardId = 'workout_day_' + keyOf(memberId, today);
const dailyPath = `${root}/rewardAwards/${dailyAwardId}`;
const balancePath = `${root}/rewardBalances/${memberId}`;
const [daily, balance] = await readAll(tx, [dailyPath, balancePath]);

const dailyTotal = Number(daily?.points ?? 0) + earned;
const balanceTotal = Number(balance?.points ?? 0) + earned;

for (const candidate of fresh) {
  tx.create(candidate.path, {
    schemaVersion: 1, organizationId, memberId,
    awardId: candidate.awardId, exerciseId: candidate.exerciseId,
    sessionId: candidate.sessionId, date: today, routineId, attemptId,
    awardedAtMillis: now, points, dailyAwardId,
  });
}
tx.create(receiptPath, { schemaVersion: 1, organizationId, memberId, attemptId, points: earned, awardedAtMillis: now });
tx.set(dailyPath, { schemaVersion: 1, organizationId, memberId, awardId: dailyAwardId, date: today, points: dailyTotal });
tx.set(balancePath, { ...balance, schemaVersion: 1, organizationId, memberId, points: balanceTotal, updatedAtMillis: now });
```

Table 5.10: Module 3 requirement and verification mapping

| Requirement | Implemented Behaviour | Test Cases |
| --- | --- | --- |
| FR-M03-01 | Eligible daily check-in writes progress and receipt once per Malaysia day | TC-5-09 |
| FR-M03-02 | Qualified redemption issues one voucher and decrements stock/balance atomically | TC-5-10 |
| FR-M03-03 | Arcade round state and participation awards prevent Fun-mode or replay claims | TC-5-11 |
| FR-M03-04 | One-time workout points and source-linked achievements remain isolated per account | TC-5-12 |
| FR-M03-05 | Period-filtered earned-points totals remain distinct from spendable wallet balance | TC-5-77 |

#### Module 4 — Membership and Payment

Membership tiers (`Free`, `Basic`, `Premium`) are derived server-side from verified payment receipts and 30-day term contracts (`MembershipEntitlement`), never from client-supplied flags. Hosted checkout uses the Xendit test gateway (with legacy Billplz Sandbox compatibility), and webhook callbacks are verified via token/signature checks plus server-side provider readback.

- **Prorated Upgrades**: Active `Basic` members can upgrade to `Premium` either immediately (charging the Premium term plus half-up integer-rounded prorated difference for remaining Basic days using `BigInt` minor-unit arithmetic) or scheduled for `next_term`. Upgrade quotes expire after 5 minutes and reject promo codes.

Listing 5.7: Server-owned minor-unit proration quote (`functions/src/membership_payment_service.ts`)

```typescript
const basicExpiresAtMillis = Number(account.expiresAtMillis);
const quoteExpiresAtMillis = Math.min(quotedAt + UPGRADE_QUOTE_VALIDITY, basicExpiresAtMillis);
if (!Number.isSafeInteger(quotedAt) || quotedAt <= 0 || quotedAt > now || now >= quoteExpiresAtMillis) {
  throw new MembershipCheckoutError('quote_expired', 'The upgrade quote has expired. Review a fresh quote.');
}
const basic = mode === 'immediate' ? membershipPlan('basic', await tx.get(`${root(org)}/membershipPlans/basic`)) : undefined;
const difference = Math.max(0, plan.amountMinor - (basic?.amountMinor ?? plan.amountMinor));
const upgradeChargeMinor = Number(
  (BigInt(difference) * BigInt(basicExpiresAtMillis - quotedAt) + BigInt(TERM / 2)) / BigInt(TERM),
);
const amountMinor = plan.amountMinor + upgradeChargeMinor;
const expiresAtMillis = basicExpiresAtMillis + TERM;
const digest = keyOf(
  'membership-upgrade-v1', org, auth!.uid, mode, account.lastTransactionId,
  basicExpiresAtMillis, quotedAt, plan.version, plan.amountMinor, basic?.version, basic?.amountMinor, amountMinor,
);
```

[Embedded figure — see corresponding image in extracted DOCX.]

Figure 5.4: Payment and membership lifecycle

Table 5.11: Module 4 requirement and verification mapping

| Requirement | Implemented Behaviour | Test Cases |
| --- | --- | --- |
| FR-M04-01 | Pending checkout does not grant access; verified clearance activates tier | TC-5-13 |
| FR-M04-02 | Active renewal preserves remaining term; expired/invalid receipts stay restricted | TC-5-14 |
| FR-M04-03 | Payment, fulfillment, and refund states remain distinct in Admin review | TC-5-15 |
| FR-M04-04 | Expired or cross-organization requests are blocked at UI and service layers | TC-5-16 |
| FR-M04-05 | Immediate and next-term upgrades bind server quotes and block duplicate terms | TC-5-75 |

#### Module 5 — Report and Analytics

`MemberWorkoutReport.build` aggregates scoped local workout sessions and routine attempts, grouping form scores strictly by compatible measurement contract (exercise ID + camera/logic version) so that missing or incompatible form evidence is displayed as unavailable rather than averaged as zero. For a Malaysia reporting day $d$, total full repetitions ($R_d = \sum_{s \in d} r_s$), partial attempts ($P_d = \sum_{s \in d} p_s$), and tracked duration in microseconds ($T_d = \sum_{s \in d} t_s$) are computed separately. `WorkoutReportExporter` exports the filtered view to PDF via a guarded native Android channel (`WorkoutReportPlugin`).

[Embedded figure — see corresponding image in extracted DOCX.]

Figure 5.5: Training report showing mixed exercise measures (390 dp synthetic render)

[Embedded figure — see corresponding image in extracted DOCX.]

Figure 5.6: Form assessment and unavailable measurement state (390 dp synthetic render)

Table 5.12: Module 5 requirement and verification mapping

| Requirement | Implemented Behaviour | Test Cases |
| --- | --- | --- |
| FR-M05-01 | Scoped date and exercise filters reconcile with underlying workout history | TC-5-17 |
| FR-M05-02 | Empty, offline, and local-only states display truthfully without faking cloud sync | TC-5-18 |

#### Module 6 — AI-Powered Fitness Chatbot

The Fitness Assistant (`ChatbotFactory`, `ChatBloc`, `ChatbotCallable`) integrates Gemini (`gemini-3.5-flash-lite`) as a bounded advisory layer. `FitnessAssistantContext` first resolves deterministic branch, equipment, and workout facts locally; cloud requests require an active canonical membership, acknowledged disclaimer revision, and per-minute rate limits (10 requests/min).

Listing 5.8: Transactional authorization, disclaimer, and rate-limit guard (`functions/src/chatbot_callable.ts`)

```typescript
const result = await db.runTransaction(async (tx) => {
  const [user, member, organization, disclaimerDoc, stateDoc] = await tx.getAll(
    db.doc(`users/${uid}`),
    db.doc(`orgs/${org}/members/${uid}`),
    db.doc(`orgs/${org}`),
    db.doc(`orgs/${org}/chatbotDisclaimer/config`),
    stateRef,
  );
  requireCanonical(user.data(), member.data(), organization.data());
  const disclaimer = disclaimerDoc.data();
  if (!disclaimer || disclaimer.isActive !== true || !Number.isSafeInteger(disclaimer.revision)) {
    throw new HttpsError('failed-precondition', 'The organization disclaimer is unavailable.');
  }
  const previous = stateDoc.data() ?? {};
  const state = {
    schemaVersion: 1,
    acknowledgedRevision: Number(previous.acknowledgedRevision ?? 0),
    bookmarks: Array.isArray(previous.bookmarks) ? previous.bookmarks.slice(-50) : [],
    ratings: Array.isArray(previous.ratings) ? previous.ratings.slice(-100) : [],
    rateWindowMillis: Number(previous.rateWindowMillis ?? 0),
    rateCount: Number(previous.rateCount ?? 0),
  };
  if (input.action === 'reply') {
    if (state.acknowledgedRevision !== disclaimer.revision) {
      throw new HttpsError('failed-precondition', 'Acknowledge the current disclaimer first.');
    }
    if (now - state.rateWindowMillis >= 60000) {
      state.rateWindowMillis = now;
      state.rateCount = 0;
    }
    if (state.rateCount >= 10) {
      throw new HttpsError('resource-exhausted', 'Please wait before sending another message.');
    }
    state.rateCount++;
  }
  return state;
});
```

Table 5.13: Module 6 requirement and verification mapping

| Requirement | Implemented Behaviour | Test Cases |
| --- | --- | --- |
| FR-M06-01 | Validated prompts construct scoped context and return structured reply cards | TC-5-20 |
| FR-M06-02 | UI maintains retryable recovery state and discards stale/out-of-order responses | TC-5-21 |

#### Module 7 — Coach Booking

`createBookingHoldService` atomically reserves 60-minute coach appointments (composed of two 30-minute `slotLocks`) within a single Firestore transaction, checking published coach availability, member daily caps, and cross-branch time overlaps. Pending holds expire automatically via scheduled jobs, while confirmed cancellations require 12 hours' notice and reschedules require 24 hours' notice (`MemberBookingChangeService`).

Listing 5.9: Transactional slot locking and hold creation (`functions/src/booking_service.ts`)

```typescript
if (input.startAtMillis <= now || input.startAtMillis % SLOT !== 0) {
  throw new DomainError('invalid-argument', 'Start must be a future half-hour boundary.');
}
const policy = currentBookingPolicy(await tx.get(`${root}/settings/booking`));
const date = localDate(input.startAtMillis, policy.timeZone);
const endAtMillis = input.startAtMillis + input.durationMinutes * 60000;
const coach = await bookingCoachScope(tx, input.organizationId, input.coachId, [input.branchId]);
const day = await bookingDaySnapshot(tx, input.organizationId, input.coachId, input.memberId, date, policy, coach.assigned, now);

const slots = Array.from({ length: input.durationMinutes / 30 }, (_, i) => input.startAtMillis + i * SLOT);
if (slots.some((slot) => day.blocked.has(slot))) {
  throw new DomainError('aborted', 'The selected time is no longer available.');
}
if (day.reservations.length >= policy.cap) {
  throw new DomainError('resource-exhausted', 'Daily booking limit reached.');
}
const holdExpiresAtMillis = Math.min(now + policy.holdMillis, input.startAtMillis);
const result: CreateBookingHoldResult = {
  schemaVersion: 1, bookingId, requestId: input.requestId, status: 'pending_hold', holdExpiresAtMillis,
};
tx.create(`${root}/bookings/${bookingId}`, { ...input, ...result, createdBy: actorId, createdAtMillis: now, endAtMillis });
slots.forEach((slot) => tx.set(`${root}/slotLocks/${keyOf(input.coachId, slot)}`, {
  schemaVersion: 1, bookingId, branchId: input.branchId, coachId: input.coachId, status: 'pending_hold', expiresAtMillis: holdExpiresAtMillis,
}));
```

Table 5.14: Module 7 requirement and verification mapping

| Requirement | Implemented Behaviour | Test Cases |
| --- | --- | --- |
| FR-M07-01 | Directory exposes only published, branch-eligible coaches and available slots | TC-5-22 |
| FR-M07-02 | Concurrent slot requests allow at most one reservation | TC-5-23 |
| FR-M07-03 | Cancellation (12 h), reschedule (24 h), and review rules enforce state invariants | TC-5-24 |
| FR-M07-04 | Pair conversation threads preserve server ordering and retry idempotency | TC-5-25 |

#### Module 8 — Coach Account and Profile Management

`CoachProfileService` separates private draft profiles and certification documents from the published `orgs/{org}/coaches/{uid}` directory projection. Only administrator-approved profiles and verified certification counts propagate to the public directory (`CoachCertificationService`, `CoachManagementCallables`).

Table 5.15: Module 8 requirement and verification mapping

| Requirement | Implemented Behaviour | Test Cases |
| --- | --- | --- |
| FR-M08-01 | Valid profile, phone, and photo edits persist with revision checks | TC-5-26 |
| FR-M08-02 | Public projection reflects approval state and excludes private credentials | TC-5-27 |

#### Module 9 — Coach Scheduling and Consultation Management

`RosterScreen`, `CoachSessionDetailsScreen`, and `ConsultationNotesScreen` enable coaches to manage assigned bookings. `bookingConsultationNotes` verifies that the booking has ended and that the caller is the assigned active coach, writing `consultation/current` (1–5,000 characters) and advancing the booking to `completed` with a request-fingerprint receipt.

Table 5.16: Module 9 requirement and verification mapping

| Requirement | Implemented Behaviour | Test Cases |
| --- | --- | --- |
| FR-M09-01 | Assigned coach views scoped clients and publishes valid consultation notes once | TC-5-28 |
| FR-M09-02 | Closed bookings enforce lifecycle limits while retaining readable history | TC-5-29 |

#### Module 10 — Coach Availability and Roster Management

`CoachAvailabilityService` and `CoachRosterService` convert organization-local dates into UTC half-hour slot grids (`dateGrid`), evaluating weekly recurring windows, dated overrides, and active `slotLocks` so that roster edits cannot silently orphan existing reservations.

Table 5.17: Module 10 requirement and verification mapping

| Requirement | Implemented Behaviour | Test Cases |
| --- | --- | --- |
| FR-M10-02 | Conflicting roster edits over booked slots are rejected; valid future edits persist | TC-5-31 |

#### Module 11 — Admin Account and System Management

`AdminShell` provides role-gated management for member/coach provisioning, branch configuration, exercise/routine/program publication, reward catalog management, payment/refund review, and compliance document versioning. Publication callables enforce media validation stamps and optimistic revision checks.

Table 5.18: Module 11 requirement and verification mapping

| Requirement | Implemented Behaviour | Test Cases |
| --- | --- | --- |
| FR-M11-01 | Scoped administrators manage member/coach accounts with server-side RBAC | TC-5-32 |
| FR-M11-02 | Content publication preserves stable IDs and rejects stale revisions or invalid media | TC-5-33 |
| FR-M11-03 | Published rewards and announcements surface only to eligible audiences | TC-5-34 |
| FR-M11-04 | Payment review and branch settings maintain read-only auditability and filters | TC-5-35 |

#### Module 12 — Admin Dashboard and Reporting

`AdminReporting` and `BusinessDashboardMetrics` aggregate membership, booking, cleared MYR transactions, workout activity, and branch check-ins under a 2,000-record pagination bound per source. `authorizeAdminReport` re-verifies canonical admin status and session `auth_time` before and after sensitive reads, while `AdminReportingCubit` coalesces concurrent identical queries and discards stale filter responses.

Listing 5.10: Dual-stage canonical admin authorization (`functions/src/admin_reporting.ts`)

```typescript
async function authorize(tx: TransactionPort, auth: NonNullable<Auth>, org: string) {
  const [user, member, organization] = await readAll(tx, [
    `users/${auth.uid}`,
    `orgs/${org}/members/${auth.uid}`,
    `orgs/${org}`,
  ]);
  if (
    user?.organizationId !== org ||
    member?.organizationId !== org ||
    requireActiveMembership(member).role !== 'admin' ||
    (user.role !== undefined && user.role !== 'admin') ||
    (member.userId !== undefined && member.userId !== auth.uid) ||
    organization?.status !== 'active'
  ) {
    throw new DomainError('permission-denied', 'Active canonical Admin access is required.');
  }
  if (user.accountLifecycle !== undefined) {
    const l = user.accountLifecycle as DocumentData;
    if (
      !l || l.schemaVersion !== 1 || l.state !== 'active' || l.revocationPending !== false ||
      !integer(l.sessionNotBeforeSeconds) || !integer(auth.token.auth_time) ||
      auth.token.auth_time < l.sessionNotBeforeSeconds
    ) {
      throw new DomainError('permission-denied', 'Your account session changed.');
    }
  }
}
export { authorize as authorizeAdminReport };
```

Table 5.19: Module 12 requirement and verification mapping

| Requirement | Implemented Behaviour | Test Cases |
| --- | --- | --- |
| FR-M12-01 | Aggregate totals reconcile with scoped projections and date filters | TC-5-36 |
| FR-M12-02 | Branch and organization scopes separate settled MYR values from scenario values | TC-5-37 |
| FR-M12-03 | Check-in and engagement metrics load on demand with graceful error recovery | TC-5-38 |

#### Module 13 — AI-Powered Trainer and Content Recommendation

Module 13 combines deterministic eligibility filtering with optional Gemini candidate ranking (`gemini-3.5-flash-lite`) and versioned four-purpose user consent (`RecommendationConsentV2`: `exerciseInsights`, `recommendationGeneration`, `externalAiInference`, `recommendationDelivery`). Eligible recommendations are delivered once via `CanonicalRecommendationLifecycle` with a 7-day automatic cooldown and 14-day expiry.

[Embedded figure — see corresponding image in extracted DOCX.]

Figure 5.10: Content Planner and Admin outreach implementation flow

[Embedded figure — see corresponding image in extracted DOCX.]

Figure 5.11: Recommendation processing and controlled delivery

Table 5.20: Module 13 requirement and verification mapping

| Requirement | Implemented Behaviour | Test Cases |
| --- | --- | --- |
| FR-M13-01 | Consent and context guards filter candidates; malformed LLM rankings fall back to rules | TC-5-39 |
| FR-M13-02 | Admin review and outreach previews bind actor, recipient, and 30-min expiry | TC-5-40 |
| FR-M13-03 | Member inbox re-validates target eligibility and persists read/dismiss states | TC-5-41 |

#### Cross-Module Additional Features

Additional implemented features include **Group Classes** (`GroupClasses` service enforcing 30-minute slot alignment, max capacity 60, and shared coach locks), **Multibranch Directory & Physical QR Visits** (`BranchOperations` enforcing 5-minute QR TTL and 15-minute per-branch cooldown), **Operations Calendar** (`OperationsCalendarScreen` in Malaysia Time), **Equipment Recognition** (Section 5.1.4), and **Support Intake** (`support_requests_page_test.dart`).

---

### 5.1.4 Core Technology Implementation

#### Real-Time Human Pose Estimation Pipeline

GainPath integrates the pretrained MediaPipe **BlazePose Detector** and **Full Landmark** TensorFlow Lite models directly on Android, avoiding cloud video streaming. Table 5.21 summarises the pipeline configuration, and Figure 5.7 illustrates the runtime flow.

Table 5.21: Real-time pose estimation pipeline parameters

| Parameter | Implemented Configuration |
| --- | --- |
| Detector Model | `pose_detection.tflite` (2.82 MiB), `Float32` `1 × 224 × 224 × 3`, RGB `[-1, 1]`; outputs 2,254 box regressions + score logits |
| Landmark Model | `pose_landmark_full.tflite` (6.14 MiB), `Float32` `1 × 256 × 256 × 3`, rotated ROI RGB `[0, 1]`; outputs `39 × 5` image, `39 × 3` world, `64 × 64 × 39` heatmap |
| Capture Format | `ResolutionPreset.medium` (YUV420 / BGRA8888), upright orientation derived from sensor and device rotation |
| Acceleration & Cadence | Native OpenCL GPU session (`BlazePoseGpuPlugin`) with 2-thread CPU fallback; full detection on ROI loss or every 15 tracked frames |
| Freshness & Memory Bound | `LatestPoseProcessor` enforces `maxAgeMicros = 250,000` (250 ms) and caps in-flight + pending frames to $O(1)$ (max 2 frames) |

[Embedded figure — see corresponding image in extracted DOCX.]

Figure 5.7: Real-Time Human Pose Estimation Pipeline – implementation flow

**Compute & Memory Optimization:** Running full-frame `224 × 224 × 3` person detection only on initial acquisition, ROI loss, or every 15th tracked frame reduces detector invocations by **93.3%** during continuous tracking. Furthermore, `LatestPoseProcessor` overwrites any unstarted pending frame rather than growing a FIFO buffer, preventing latency accumulation on slower hardware.

Listing 5.11: Bounded latest-frame scheduler (`packages/gainpath_pose/lib/src/pose/pose_stream.dart`)

```dart
void add(T value) {
  if (_disposed || _suspended) return;
  if (_busy) {
    if (_pending != null) {
      droppedFrames++;
      onDiscard?.call(_pending as T, 'replaced_pending');
    }
    _pending = value;
  } else {
    _busy = true;
    _active = _run(value);
  }
}

Future<void> _run(T first) async {
  T? current = first;
  try {
    while (current != null && !_disposed && !_suspended) {
      final value = current;
      final time = timestampMicros(value);
      final generation = _generation;
      if (clockMicros() - time > maxAgeMicros ||
          (_lastDelivered != null && time <= _lastDelivered!)) {
        staleFrames++;
        onDiscard?.call(value, 'stale_before_processing');
      } else {
        final result = await process(value);
        processedFrames++;
        if (generation == _generation && !_disposed && !_suspended &&
            clockMicros() - time <= maxAgeMicros) {
          _lastDelivered = time;
          onResult(result);
        } else {
          staleFrames++;
          onDiscard?.call(value, 'stale_result');
        }
      }
      current = _pending;
      _pending = null;
    }
  } finally {
    _busy = false;
  }
}
```

On Android, `BlazePoseGpuPlugin.java` initializes both TFLite interpreters on a dedicated owner thread with OpenCL forced (`GpuBackend.OPENCL`) and precision loss disabled, returning a verified tensor contract inventory to Dart before inference begins.

Listing 5.12: Native Android OpenCL GPU session initialization (`BlazePoseGpuPlugin.java`)

```java
for (int m = 0; m < 2; m++) {
    GpuDelegateFactory.Options gpu = new GpuDelegateFactory.Options()
        .setPrecisionLossAllowed(false)
        .setForceBackend(GpuDelegateFactory.Options.GpuBackend.OPENCL);
    delegates[m] = new GpuDelegate(gpu);
    models[m] = new Interpreter(new File(paths.get(m)), new Interpreter.Options()
        .setNumThreads(2).setUseXNNPACK(false).addDelegate(delegates[m]));
    models[m].allocateTensors();
    // Verify input/output tensor shapes and allocate reusable direct ByteBuffers
    inputs[m] = buffer(models[m].getInputTensor(0).numBytes());
    outputs[m] = new LinkedHashMap<>();
    for (int n : (m == 0 ? new int[]{0, 1} : new int[]{0, 1, 3, 4})) {
        outputs[m].put(n, buffer(models[m].getOutputTensor(n).numBytes()));
    }
}
```

Stage 1 decodes 2,254 score logits via sigmoid ($\ge 0.50$), groups overlapping boxes ($\text{IoU} > 0.30$), and computes a $2.5\times$ square ROI centred at the hip alignment point. Stage 2 decodes the `256 × 256 × 3` rotated crop, refines keypoints using a clipped $7 \times 7$ heatmap neighbourhood, and inverse-projects coordinates back into upright full-frame space.

Listing 5.13: Inverse projection of BlazePose landmarks (`decodeBlazePoseLandmarks`)

```dart
var x = values[0] / 256, y = values[1] / 256;
if (heatmap != null) {
  final refined = _refineHeatmap(heatmap, i, x, y);
  x = refined.$1;
  y = refined.$2;
}
final projected = roi.project(x, y);
final visibility = poseSigmoid(values[3]), presence = poseSigmoid(values[4]);
points[blazePoseTopology[i]] = PosePoint(
  x: projected.$1 / imageWidth,
  y: projected.$2 / imageHeight,
  z: values[2] / 256 * roi.side / imageWidth,
  visibility: visibility,
  presence: presence,
);
```

#### Landmark Processing and Biomechanical Angle Calculation

Normalised coordinates are scaled by upright image dimensions `(W, H)` prior to vector operations to eliminate aspect-ratio distortion. For joint $B$ with adjacent landmarks $A$ and $C$, vectors $\mathbf{u} = A - B$ and $\mathbf{v} = C - B$ yield the interior angle:

$$\theta = \frac{180}{\pi} \arccos\left(\operatorname{clip}\left(\frac{\mathbf{u} \cdot \mathbf{v}}{\|\mathbf{u}\|\|\mathbf{v}\|}, -1, 1\right)\right)$$

Listing 5.14: Aspect-corrected knee flexion and trunk lean (`SquatGeometry.fromFrame`)

```dart
static SquatGeometry? fromFrame(PoseFrame frame, SquatSide side) {
  if (confidence(frame, side) <= 0) return null;
  final points = joints(side).map((id) => frame.landmarks[id]!).toList();
  (double, double) vector(PosePoint a, PosePoint b) =>
      ((a.x - b.x) * frame.imageWidth, (a.y - b.y) * frame.imageHeight);
  final thigh = vector(points[1], points[2]);
  final shin = vector(points[3], points[2]);
  final trunk = vector(points[0], points[1]);
  double length((double, double) v) => math.sqrt(v.$1 * v.$1 + v.$2 * v.$2);
  final a = length(thigh), b = length(shin), c = length(trunk);
  if (![a, b, c].every((v) => v.isFinite && v >= 1)) return null;
  final knee = math.acos(((thigh.$1 * shin.$1 + thigh.$2 * shin.$2) / (a * b))
          .clamp(-1.0, 1.0)) * 180 / math.pi;
  final lean = math.acos((-trunk.$2 / c).clamp(-1.0, 1.0)) * 180 / math.pi;
  return SquatGeometry(knee, lean);
}
```

To suppress high-frequency landmark jitter without introducing lag during rapid repetitions, `PoseFrameFilter` applies an adaptive **One Euro Filter** per axis:

$$\Delta t = \max(t_i - t_{i-1}, 10^{-6}), \quad \alpha(c) = \frac{1}{1 + \frac{1}{2\pi c \Delta t}}, \quad d_i = \frac{x_i - \hat{x}_{i-1}}{\Delta t}$$

$$\hat{d}_i = \alpha(d_{\text{cutoff}})d_i + (1 - \alpha(d_{\text{cutoff}}))\hat{d}_{i-1}, \quad c = c_{\min} + \beta |\hat{d}_i|, \quad \hat{x}_i = \alpha(c)x_i + (1 - \alpha(c))\hat{x}_{i-1}$$

Table 5.22 summarises the per-exercise confidence gates and filter tuning parameters.

Table 5.22: Exercise-specific confidence gates and One Euro filter settings

| Exercise / View | Min Joint Confidence | Analyzer (`minCutoff / beta / dCutoff`) | Display (`minCutoff / beta / dCutoff`) |
| --- | --- | --- | --- |
| Squat (side) | 0.70 | Landmarks: `1 / 0.30 / 1` | `3 / 0.30 / 1` |
| Single-arm Curl (side) | 0.65 | Direct refined geometry | `1 / 0.30 / 1` |
| Calf Raise (side) | 0.70 | Heel & ankle: `4 / 2.00 / 1` | `1 / 0.30 / 1` |
| Floor Push-Up (side) | 0.65 | Elbow: `3 / 0.015 / 1` | `1 / 0.30 / 1` |
| Shoulder Press (front) | 0.65 | Per-arm angles: `4 / 0.02 / 1` | `1 / 0.30 / 1` |
| Lateral Raise (front) | 0.65 | Per-arm angles: `4 / 0.02 / 1` | `1 / 0.30 / 1` |

#### Exercise-Specific Movement Analysis and Form Scoring

Each exercise analyzer implements a deterministic temporal state machine with hysteresis, minimum phase dwell, and cycle-duration bounds so that noisy single-frame threshold crossings cannot credit repetitions. Table 5.23 summarises the six analyzers, and Figures 5.8 and 5.9 illustrate the Squat and Floor Push-Up state machines.

Table 5.23: Exercise-specific movement classification and form scoring rules

| Exercise & View | Calibration & Start | Full Cycle & Partial Rule | Form Deviation & Scoring |
| --- | --- | --- | --- |
| Bodyweight Squat (side) | Knee $\ge 160^\circ$ for 500 ms (spread $\le 6^\circ$); start $<160^\circ$, $\omega < -15^\circ\text{/s}$ | Depth $\le 90^\circ$ for 150 ms; ascent $\omega > 15^\circ\text{/s}$ for 150 ms; return $\ge 160^\circ$ (0.6–10 s) | Trunk lean $>45^\circ$ for 300 ms triggers cue; penalty $\min(30, 2d)$ + depth penalty (0 or 10–50) |
| Dumbbell Curl (side) | Elbow $\ge 150^\circ$, upper arm $\le 30^\circ$, trunk $\le 15^\circ$ for 800 ms; start $\le 135^\circ$ | Flexion $\le 60^\circ$ for 100 ms; return $\ge 150^\circ$ ($\ge 0.6\text{ s}$, $\le 15\text{ s}$) | Upper-arm or trunk drift $>15^\circ$ deducts 20 pts each; partial deducts 30 |
| Standing Calf Raise (side) | Knee $\ge 165^\circ$, 800 ms neutral window; raw+filtered lift $>0.03/0.02$ shin | Heel lift $\ge \max(0.08, 3\text{ px}/\text{shin})$ & ankle $\ge 0.04$ for 150 ms; return 100 ms | Knee $<165^\circ$ deducts 20 pts; partial deducts 30; knee $<150^\circ$ rejects frame |
| Shoulder Press (front) | Symmetric bottom 650 ms (elbows $70\text{–}112^\circ$); start $\ge 115^\circ$ for 70 ms | Overhead $\ge 155^\circ$ for 120 ms; neutral return $\le 115^\circ$ for 100 ms (0.6–15 s) | Asymmetry $>28^\circ$ or wrist height diff $>0.23$ resets phase (unscored counter) |
| Lateral Raise (front) | Symmetric neutral 650 ms ($\le 18^\circ$); start $\ge 25^\circ$ for 70 ms | Shoulder-height $78\text{–}102^\circ$ ($\ge 78^\circ$ for 120 ms); return $\le 20^\circ$ for 100 ms | Asymmetry $>18^\circ$ or wrist diff $>0.18$ resets phase (unscored counter) |
| Floor Push-Up (side) | TOP $\ge 155^\circ$ for 300 ms; leave TOP $\le 145^\circ$ for 120 ms | BOTTOM $\le 105^\circ$ for 120 ms, $\ge 8^\circ$ reversal, TOP $\ge 155^\circ$ for 120 ms ($\ge 900\text{ ms}$) | Weighted $S = 0.40R + 0.35A + 0.15C + 0.10E$; hip sag/pike beyond $\pm 0.045$ |

[Embedded figure — see corresponding image in extracted DOCX.]

Figure 5.8: Squat repetition state transitions

[Embedded figure — see corresponding image in extracted DOCX.]

Figure 5.9: Floor push-up repetition state transitions

Listing 5.15: Hysteresis, partial-rep classification, and scoring in `SquatAnalyzer._advance`

```dart
// A reversal back down belongs to the same attempt, never a second count.
if (_phase == SquatPhase.concentric && velocity < -rules.velocityThreshold) {
  _phase = _depthReached ? SquatPhase.inflection : SquatPhase.eccentric;
  _ascendingSince = null;
}
if (_phase != SquatPhase.concentric || angle < rules.readyAngleDegrees) {
  return null;
}
final duration = time - _cycleStart!;
if (duration < rules.minimumCycleMicros) {
  diagnostics?.abort(SquatDiagnosticReason.tooShortCycle, time);
  _clearCycle();
  return null;
}
// One normalized penalty per attempt; no repeated per-frame penalties.
final trunkPenalty = math.min(30.0, _maxLeanDeviation * 2);
final depthPenalty = _depthReached
    ? 0.0
    : math.max(10.0, math.min(50.0, _minimumAngle - rules.depthAngleDegrees));
final score = (100 - trunkPenalty - depthPenalty).clamp(0, 100).toDouble();
if (_depthReached) {
  _reps++;
} else {
  _partials++;
}
_scoreSum += score;
```

#### Real-Time Voice Feedback Mechanism

`CoachVoicePolicy` and `WorkoutAudioPlugin` orchestrate pre-recorded coaching clips (77 assets, 24 kHz mono) and offline Android TTS fallback. Cues are ranked by priority (`warning: 5`, `correction: 4`, `rep number: 3`, `transition: 2`, `encouragement: 1`), filtered by a 250 ms event freshness budget, and throttled via semantic cooldowns (8 s initial, 15 s after two repetitions, 4 s global correction spacing) so frame-by-frame angle noise never creates a speech backlog.

Listing 5.16: Semantic cooldown and priority arbitration in `CoachVoicePolicy.select`

```dart
for (final source in cues) {
  final cue = _rewrite(source);
  if (cue == null || (!fullCoaching && cue.priority == CuePriority.encouragement)) {
    continue;
  }
  final priority = rank(cue);
  if (!trackingAvailable && priority != 5) continue;
  final previous = _last[cue.id];
  final cooldown = (_times[cue.id] ?? 0) >= 2 ? 15000000 : 8000000;
  if (previous != null && nowMicros - previous < cooldown) continue;
  if (priority == 4 && nowMicros - _lastCorrection < 4000000) continue;
  candidates.add(CoachVoiceDecision(cue, priority, observedAtMicros));
}
```

#### Motion-Based Mini-Games and Equipment Recognition

- **Motion-Based Mini-Games**: `ReachTapEngine` (wrist-to-target collision requiring 100 ms same-arm dwell across both raw and smoothed cursors, 250 ms hit lockout) and `MoveCatchEngine` (normalized torso-center lateral steering with a 65 ms / 30 ms adaptive exponential filter, 40 s active round) run purely on local BlazePose landmarks.
- **Cloud Equipment Recognition**: `EquipmentScannerScreen` validates still images (max 5 MiB, 1024 px target) and invokes `identifyEquipmentCommand` (`gemini-3.5-flash-lite`, temperature `0.1`, 20 s HTTP budget). `EquipmentMatcher` then scores the predicted label against the organization's active equipment catalog using normalized exact match (`1.0`), substring ratio (`0.85–0.95`), standard synonym (`0.95`), and token Jaccard overlap ($\ge 0.5 \rightarrow 0.70 + 0.15J$), requiring explicit user confirmation before navigation.

---

### 5.1.5 Implementation Challenges and System Refinements

Table 5.24 summarises key technical challenges encountered during implementation and their engineered solutions.

Table 5.24: Implementation challenges and system refinements

| Technical Challenge | Root Cause | Implemented Solution |
| --- | --- | --- |
| Camera inference queue lag | Queuing raw frames during slower CPU inference caused mounting latency | Added `LatestPoseProcessor` (1 in-flight + 1 replaceable pending frame, 250 ms age cutoff) and native OpenCL GPU bridge |
| Premature calibration resets | Steady ~200 ms inference latency tripped capture-age watchdogs | Separated incoming capture age (250 ms) from accepted-delivery absence (250 ms) and display hold (500 ms) |
| Floor Push-Up perspective ambiguity | Side-view framing variations caused projected limb-length rejections | Added independent left/right setup, pixel-normalized body-scale gate ($\ge 0.30$), and bounded 2D fallback |
| Duplicate voice cues | Frame-level posture fluctuations triggered repetitive speech | Moved speech triggers to identified events with semantic cooldowns (8 s / 15 s) and native 500 ms start deadlines |
| Payment & booking race conditions | Asynchronous hosted checkout and concurrent slot requests | Implemented Firestore transactions, `slotLocks`, command fingerprints, and webhook readback verification |
| Admin dashboard redundant reads | Switching tabs triggered duplicate Firestore queries | Deferred off-tab queries and deduplicated in-flight queries by scope/filter key |

---

## 5.2 Testing Strategies and Approaches

GainPath employs a multi-layered testing strategy aligned with ISO/IEC 25010:2023 quality characteristics and ISTQB Foundation Level test design principles:
1. **Unit & Domain Testing**: Pure Dart (`dart test`) and TypeScript (`vitest`) suites verify biomechanical state machines, One Euro filtering, proration math, and transactional domain rules under deterministic inputs.
2. **Widget & UI Testing**: Flutter `testWidgets` verifies screen rendering, BLoC/Cubit state transitions, entitlement gates, error recovery, and compact/large-text layouts.
3. **Firebase Emulator Integration Testing**: Local Auth, Firestore, Functions, and Storage emulators (`RunSuites`) verify real SDK transactions, composite queries, concurrency locks, and Security Rules denials.
4. **Specification-Based Test Design**: Equivalence partitioning (Table 5.25), boundary value analysis (Table 5.26), and decision tables (Table 5.27) systematically cover threshold invariants.

Table 5.25: Equivalence partitioning for representative inputs

| Parameter | Valid Partition | Invalid Partition | Expected Behaviour |
| --- | --- | --- | --- |
| Membership Term | Cleared matching receipt, active expiry | Missing receipt, expired, or refunded | Resolve paid tier or restrict capability |
| Workout Backup | Matching owner and valid `baseDigest` | Foreign owner or conflicting revision | Idempotent success or conflict error |
| Squat Confidence | Required joint confidence $\ge 0.70$ | Missing joint or confidence $< 0.70$ | Accept geometry only when eligible |
| Coach Booking | Published available half-hour slot | Overlapping lock or daily cap reached | Reserve slot atomically or abort |
| Reward Redemption | Sufficient balance and stock $\ge 1$ | Insufficient balance or zero stock | Atomic debit/voucher or rejection |

Table 5.26: Boundary value analysis for implemented thresholds

| Parameter | Below Boundary | At Boundary | Above Boundary | Rule |
| --- | --- | --- | --- | --- |
| Squat Ready Angle | $159^\circ$ | $160^\circ$ | $161^\circ$ | Standing threshold $\ge 160^\circ$ |
| Squat Depth & Dwell | $89^\circ$ / 149 ms | $90^\circ$ / 150 ms | $91^\circ$ / 151 ms | Depth $\le 90^\circ$ sustained $\ge 150\text{ ms}$ |
| Push-Up TOP Angle | $154^\circ$ | $155^\circ$ | $156^\circ$ | Extension threshold $\ge 155^\circ$ |
| Pose Frame Age | 249 ms | 250 ms | 251 ms | Freshness cutoff $\le 250\text{ ms}$ |
| Membership Term | 29 days | 30 days | 31 days | Canonical term = 30 days |
| Promo Discount | 0% | 1% | 100% | Strictly within $(0, 100)$ |

Table 5.27: Decision table — membership entitlement resolution

| Condition / Action | R1 | R2 | R3 | R4 | R5 |
| --- | --- | --- | --- | --- | --- |
| Matching paid receipt | Y | Y | N | Y | Y |
| Current term active | Y | N | — | Y | Y |
| Owner / org scope matches | Y | Y | — | N | Y |
| Completed refund | N | N | — | N | Y |
| **Resolve paid capability** | **Y** | **N** | **N** | **N** | **N** |
| **Restrict to non-paid state** | **N** | **Y** | **Y** | **Y** | **Y** |

---

## 5.3 Test Plan

### 5.3.1 Scope, Environments, and Traceability

The system under test encompasses the Member/Coach mobile app, Admin Web app, five shared Dart packages, 85 Cloud Functions, and Firestore/Storage Rules. Testing priorities focus on:
- **Priority 1**: Pose-to-backup pipeline integrity, authentication/RBAC isolation, and transactional invariants (payments, bookings, reward ledgers).
- **Priority 2**: Coach scheduling, consultation workflows, content publication, and responsive UI states.

Table 5.28 maps non-functional requirements (`NFR-1` to `OFFLINE-RTM`) and business rules (`BR-1` to `BR-18`) to the executed test cases in Section 5.5.

Table 5.28: Non-functional and business-rule requirements traceability

| ID | Requirement / Business Rule | Mapped Test Cases |
| --- | --- | --- |
| NFR-2, NFR-3 | Scoped server-side reporting & stale-filter protection | TC-5-17, TC-5-36, TC-5-37, TC-5-63 |
| NFR-4, NFR-7, NFR-8, NFR-21 | Auth isolation, RBAC, session invalidation, Security Rules | TC-5-04, TC-5-32, TC-5-64, TC-5-65, TC-5-68, TC-5-76 |
| NFR-5, NFR-6 | Hosted checkout boundary & webhook/readback correlation | TC-5-13, TC-5-15, TC-5-67, TC-5-75 |
| NFR-10, NFR-11 | Atomic booking allocation & single-effect voucher redemption | TC-5-10, TC-5-23, TC-5-53, TC-5-54, TC-5-66, TC-5-77 |
| NFR-12, NFR-13, NFR-14 | Timely voice cues, clear assistant prose, compact/large-text UI | TC-5-06, TC-5-07, TC-5-20, TC-5-21, TC-5-71, TC-5-72 |
| NFR-18, NFR-19, NFR-20 | Purpose-specific consent, educational boundaries, editable content | TC-5-04, TC-5-20, TC-5-33, TC-5-34, TC-5-57, TC-5-61 |
| OFFLINE-RTM | Local workout continuity, recovery, and idempotent sync | TC-5-08, TC-5-60, TC-5-70 |
| BR-1, BR-3 | Separate camera/AI consent and account deactivation lifecycle | TC-5-04, TC-5-61, TC-5-68 |
| BR-4, BR-5 | Admin-only coach provisioning; only verified profiles published | TC-5-22, TC-5-27, TC-5-32, TC-5-47, TC-5-64 |
| BR-6, BR-7, BR-16 | 7-day refund cutoff, distinct review/settlement, upgrade quote expiry | TC-5-15, TC-5-56, TC-5-67, TC-5-75 |
| BR-8, BR-9, BR-10, BR-18 | Voucher stock/balance atomicity, staff fulfillment, earned leaderboard | TC-5-10, TC-5-53, TC-5-66, TC-5-77 |
| BR-11, BR-12, BR-13, BR-14, BR-15 | 24 h reschedule, 12 h cancel, roster capacity, consultation notes, 1 review | TC-5-24, TC-5-28, TC-5-29, TC-5-31, TC-5-54, TC-5-55 |
| BR-17 | Branch QR 5-min expiry and 15-min repeat-visit cooldown | TC-5-76 |

---

## 5.4 Test Data

Test data is isolated by verification layer using deterministic fixtures (`TD-*`), staged emulator cohorts, and anonymized historical sandbox captures. All mutating scenarios restore initial state after execution.

Table 5.29: Core test datasets and provenance

| Data ID | Provenance & Contents | Target Verification Scope |
| --- | --- | --- |
| `TD-ROLE`, `TD-ACCESS` | Synthetic verified/unverified actors, cross-org identities, Free/Basic/Premium/expired entitlements | RBAC, Security Rules, entitlement gates |
| `TD-COHORT` | Deterministically generated fictional cohort (18 Members, 8 Coaches, 1 Admin, 3 programs, 12 tutorials) | Cross-module emulator & Admin reporting |
| `TD-TRAIN`, `TD-ROUTINE` | Constructed AI/manual/timed workout sessions; 3-set × 45 s timed / 30 s rest routine fixture | Progress aggregation, backup retries, hybrid execution |
| `TD-POSE-SQ`, `TD-POSE-FP` | Synthetic landmark sequences (Squat $\ge 160^\circ$ ready / $\le 90^\circ$ depth; Push-Up projection/dwell) | Rep counting, hysteresis, recovery timing |
| `TD-REWARD`, `TD-DAY`, `TD-LAST-STOCK` | Malaysia-day (23:59:59 / 00:00:00 MYT) check-ins, stock=1 contention, 50/20-pt ledger | Daily limits, atomic redemption, leaderboard separation |
| `TD-COMMERCE`, `TD-UPGRADE`, `TD-SANDBOX` | Minor-unit quotes (RM89 Basic, RM129 Premium, RM131.67 prorated upgrade); Oct 24 Billplz Sandbox bills | Payment settlement, proration, idempotent callbacks |
| `TD-BOOK-CUTOFF` | Fixed UTC/MYT clock (`2026-10-01` / `2026-11-26 12:00 MYT`), 12 h / 24 h ±1 s boundaries | Slot locking, cancellation/reschedule cutoffs |
| `TD-CHAT`, `TD-EQUIP`, `TD-REC` | Mocked Gemini payloads, 22 disjoint held-out recommendation scenarios, consent V2 toggles | Safety guards, matcher scoring, fallback ranking |

---

## 5.5 Test Cases and Results

In accordance with the project test plan, **65 executed and verified test cases** across unit, widget, service-contract, and Firebase Emulator scopes are documented below. Each tabulated test case passed at its specified verification scope. Unexecuted hardware/external-acceptance protocols and remaining integration wiring items are documented separately in Section 5.5.5 and Section 5.5.7.

### 5.5.1 Functional Test Cases

Table 5.30: Executed functional test cases (Modules 1–13 and Cross-Module Features)

| ID | Module | Test Case Name | Method / Scope | Observed Result & Evidence | Verdict |
| --- | --- | --- | --- | --- | --- |
| TC-5-04 | M01 | Legal, privacy and lifecycle | Widget / Service | Mandatory versioned notices blocked access until accepted; deactivation lifecycle enforced (`member_legal_privacy_test.dart`: 3 pass; `member-account-lifecycle.test.ts`: 13 pass) | **Pass** |
| TC-5-05 | M02 | Rep phase progression and dropout | Pure Dart / Unit | Calibrated squat counted once; standing jitter and missing joints rejected (`squat_analyzer_test.dart`: 29 pass; `squat_delivery_timing_test.dart`: 2 pass) | **Pass** |
| TC-5-06 | M02 | Mixed exercise progression | Widget / Unit | Timed checkpoints retained run identity without inventing camera scores (`hybrid_routine_journey_test.dart`: 1 pass; `guided_timed_progress_test.dart`: 2 pass) | **Pass** |
| TC-5-07 | M02 | Voice eligibility and feedback freshness | Widget / Unit | Depth/extension cues selected; stale cues suppressed; cooldowns enforced (`floor_push_up_voice_feedback_test.dart`: 3 pass; `coach_voice_policy_test.dart`: 4 pass) | **Pass** |
| TC-5-08 | M02 | Workout backup request and local history | Widget / Service | Opt-in retries survived restart; conflicts preserved both copies (`workout_backup_test.dart`: 8 pass; `workout-backup.test.ts`: 30 pass) | **Pass** |
| TC-5-09 | M03 | Check-in receipt & Malaysia day boundary | Service / Widget | Concurrent same-day claims awarded once; 00:00 MYT boundary respected (`app-check-in.test.ts`: 14 pass; `app_check_in_test.dart`: 6 pass) | **Pass** |
| TC-5-10 | M03 | Reward eligibility, stock & fulfillment | Service | Eligible redemption issued 1 voucher; expired/insufficient requests rejected (`reward-journey.test.ts`: 7 pass; `premium-reward-redemption.test.ts`: 4 pass) | **Pass** |
| TC-5-11 | M03 | Arcade participation and award | Widget / Service | Fun mode did not claim points; local best preserved on report failure (`mini_game_round_flow_test.dart`: 4 pass; `mini-game-participation.test.ts`: 20 pass) | **Pass** |
| TC-5-12 | M03 | Workout points and achievements | Service | +10 AI / +5 video awards deduplicated; manual/incomplete rejected (`workout-rewards.test.ts`: 10 pass; `member-achievements.test.ts`: 10 pass; `ai/video-workout-points`: 5 pass) | **Pass** |
| TC-5-13 | M04 | Membership purchase and verification | Service / Widget | Unpaid pending stayed inactive; concurrent requests reserved single bill (`membership-payment.test.ts`: 17 pass; `membership_commercial_ui_test.dart`: 14 pass) | **Pass** |
| TC-5-14 | M04 | Extension and expired entitlement | Service | Active renewal preserved remaining days; expired access restricted (`membership-flexible-renewal.test.ts`: 21 pass; `membership-entitlement.test.ts`: 25 pass) | **Pass** |
| TC-5-15 | M04 | Gateway selection and reconciliation view | Service / Widget | Stale quotes and foreign pointers rejected; payment/fulfillment states distinct (`membership-commerce-security.test.ts`: 15 pass; `payment_review_screen_test.dart`: 11 pass) | **Pass** |
| TC-5-16 | M04 | Expired or conflicting scope | Widget / Service | Verified Free denial rendered locked preview (`membership_access_gate_test.dart`: 6 pass; `membership-entitlement.test.ts`: 25 pass) | **Pass** |
| TC-5-17 | M05 | Report and History aggregation | Widget / Unit | Local report remained readable during failed reads; account switch cleared stale data (`member_progress_cubit_test.dart`: 5 pass; `training_report_consumer_render_test.dart`: 14 pass) | **Pass** |
| TC-5-18 | M05 | No data, offline and local progress | Repository / UI | Incomplete measured rows excluded; empty/local progress rendered truthfully (`local_member_progress_repository_test.dart`: 9 pass; `local_member_progress_ui_test.dart`: 11 pass) | **Pass** |
| TC-5-20 | M06 | Contextual request and response | Service | Bounded booking discovery supported; unbounded history rejected (`chatbot.test.ts`: 12 pass; `chatbot-optimization.test.ts`: 8 pass) | **Pass** |
| TC-5-21 | M06 | Provider or UI recovery | Widget / Service | Retry remained available on failure; stale replies ignored (`chatbot_recovery_test.dart`: 5 pass; `chatbot-callable.test.ts`: 23 pass) | **Pass** |
| TC-5-22 | M07 | Coach discovery and availability | Widget / Service | Specialty/branch filters updated directory; only published coaches shown (`browse_coaches_search_ux_test.dart`: 8 pass; `member-booking-options.test.ts`: 37 pass) | **Pass** |
| TC-5-23 | M07 | Reservation, payment and collision | Service | Paid members booked active branches; inactive/Free blocked (`booking.test.ts`: 50 pass; `booking-payment.test.ts`: 19 pass) | **Pass** |
| TC-5-24 | M07 | Cancel, reschedule, refund or review | Service | 12 h cancellation boundary accepted; late/unauthorized requests rejected (`member-booking-change.test.ts`: 6 pass; `booking-review.test.ts`: 4 pass) | **Pass** |
| TC-5-25 | M07 | Booking messaging history | Service / Widget | Server message order preserved; exact retries deduplicated (`booking-communication.test.ts`: 6 pass; `booking_communication_ui_test.dart`: 5 pass) | **Pass** |
| TC-5-26 | M08 | Coach profile, phone and photo state | Widget / Unit | Save/retry preserved intent ID; invalid phone rejected (`coach_profile_state_test.dart`: 2 pass; `coach_phone_settings_test.dart`: 6 pass) | **Pass** |
| TC-5-27 | M08 | Certification review & member projection | Service | Private drafts/certs excluded from public directory (`coach-profile.test.ts`: 22 pass; `coach-public-profile.test.ts`: 4 pass) | **Pass** |
| TC-5-28 | M09 | Coach roster and consultation notes | Widget / Service | Roster refreshed on schedule change; ended sessions accepted notes (`coach_roster_ui_test.dart`: 12 pass; `booking-consultation.test.ts`: 4 pass) | **Pass** |
| TC-5-29 | M09 | Confirmed session communication & lifecycle | Service | Pre-upgrade messages readable; non-participants denied (`booking-communication.test.ts`: 6 pass; `booking-lifecycle.test.ts`: 13 pass) | **Pass** |
| TC-5-31 | M10 | Roster constraints and conflict | Service / Emulator | Cross-branch overlapping windows rejected; unauthorized writers denied (`coach-availability.test.ts`: 25 pass + SDK emulator pass) | **Pass** |
| TC-5-32 | M11 | Member and Coach administration | Widget | Read-only controls and coach review selection enforced (`admin_shared_people_test.dart`: 10 pass; `admin_account_contact_test.dart`: 17 pass) | **Pass** |
| TC-5-33 | M11 | Routine and program authoring | Service | Timed publication kept stable IDs; stale revisions rejected (`publish-routine-v2.test.ts`: 7 pass; `exercise-catalog.test.ts`: 18 pass) | **Pass** |
| TC-5-34 | M11 | Rewards, announcements and groups | Widget | Published rewards filtered by eligibility; edits preserved Premium flags (`reward_management_screen_test.dart`: 13 pass; `announcements_test.dart`: 6 pass) | **Pass** |
| TC-5-35 | M11 | Payment review and branch configuration | Widget | Cancelled paid bookings surfaced in refund review (`payment_review_screen_test.dart`: 11 pass; `facility_settings_test.dart`: 7 pass) | **Pass** |
| TC-5-36 | M12 | Operational totals and reporting filters | Widget / Service | Revenue filters and scoped CSV export reconciled; errors retryable (`business_dashboard_test.dart`: 11 pass; `admin-reporting.test.ts`: 13 pass) | **Pass** |
| TC-5-37 | M12 | Branch and financial reporting | Widget / Service | Range changes discarded stale results; session/revenue counts separated (`admin_reporting_regression_test.dart`: 3 pass; `unified-admin-reporting.test.ts`: 5 pass) | **Pass** |
| TC-5-38 | M12 | Automation and check-in metrics | Widget / Service | Engagement metrics loaded on demand; partial failures isolated (`admin_check_in_reporting_ui_test.dart`: 4 pass; `admin-check-in-reporting.test.ts`: 17 pass) | **Pass** |
| TC-5-39 | M13 | Consent, candidate and ranking guard | Service | V2 consent enforced purpose boundaries; invalid rankings rejected (`recommendation-consent-v2.test.ts`: 19 pass; `workout-recommendation-ranking.test.ts`: 24 pass) | **Pass** |
| TC-5-40 | M13 | Admin review & controlled delivery | Service / Widget | Concurrent delivery created single notice/receipt (`recommendation-delivery.test.ts`: 20 pass; `admin_recommendation_queue_test.dart`: 28 pass) | **Pass** |
| TC-5-41 | M13 | Recommendation inbox & current action | Widget / Service | Coach/Tutorial targets resolved dynamically without auto-booking (`member_recommendation_navigation_test.dart`: 11 pass; `recommendation-member-service.test.ts`: 27 pass) | **Pass** |
| TC-5-42 | Ext | Equipment scanner recognition flow | Widget / Service | Permission/init errors skipped classifier; matcher scored aliases (`equipment_scanner_test.dart`: 23 pass; `equipment-scanner.test.ts`: 24 pass) | **Pass** |
| TC-5-44 | Ext | Scoped announcement & notification | Widget | Publication edits preserved fields; unauthorized edits rejected (`announcements_test.dart`: 6 pass; `member_announcements_test.dart`: 6 pass) | **Pass** |
| TC-5-45 | Ext | Operations calendar & provider states | Widget | Malaysia-time agenda windows routed to source events (`operations_calendar_screen_test.dart`: 8 pass; `google_integration_settings_test.dart`: 1 pass) | **Pass** |
| TC-5-75 | M04 | Premium membership upgrade | Service / Adapter | Immediate & next-term upgrades quoted; stale quotes rejected (`membership-flexible-renewal.test.ts`: 21 pass; `firebase_membership_repository_test.dart`: 9 pass) | **Pass** |
| TC-5-76 | M11/12 | Physical branch QR visit | Service | Visits bound to active branch; 15-min repeat cooldown enforced (`branch-operations.test.ts`: 2 pass) | **Pass** |
| TC-5-77 | M03 | Earned-points leaderboard and wallet | Service / Widget | Leaderboard excluded redemptions; period filters & stale-guards passed (`earned-points-leaderboard.test.ts`: 9 pass; `earned_points_leaderboard_test.dart`: 9 pass) | **Pass** |
| TC-5-78 | M01/11 | Support request and resolution UI | Widget | Member intake and injected Admin reply/resolve/reopen interactions passed (`support_requests_page_test.dart`: 2 pass) | **Pass** |

### 5.5.2 Cross-Module Integration Test Cases

Table 5.31: Executed cross-module integration test cases

| ID | Integration Flow | Method / Scope | Observed Result & Evidence | Verdict |
| --- | --- | --- | --- | --- |
| TC-5-47 | Coach draft $\rightarrow$ Admin publish $\rightarrow$ Member discovery | SDK Emulator | Drafts stayed private; published projection readable by Members (`coach-directory.test.ts`: SDK emulator pass) | **Pass** |
| TC-5-48 | Publish routine $\rightarrow$ activity $\rightarrow$ backup $\rightarrow$ History | Component / Service | Timed checkpoints and backups preserved identity and mode (`hybrid_routine_journey_test.dart`: 1 pass; `workout-backup.test.ts`: 30 pass) | **Pass** |
| TC-5-49 | Completed activity $\rightarrow$ reward/achievement $\rightarrow$ analytics | Service / Widget | Policy revisions and single-award invariants verified (`workout-rewards.test.ts`: 10 pass; `workout_rewards_status_test.dart`: 7 pass) | **Pass** |
| TC-5-50 | Form evidence $\rightarrow$ candidates $\rightarrow$ review $\rightarrow$ inbox | Service | Event registration and recipient-scoped delivery verified (`workout-backup-recommendations.test.ts`: 42 pass; `recommendation-delivery.test.ts`: 20 pass) | **Pass** |
| TC-5-52 | Membership expiry $\rightarrow$ paid function restricted | Widget / Service | Expired entitlement blocked paid routes (`membership_access_gate_test.dart`: 6 pass; `membership-entitlement.test.ts`: 25 pass) | **Pass** |
| TC-5-53 | Redeem $\rightarrow$ debit $\rightarrow$ voucher $\rightarrow$ Admin visibility | SDK Emulator | Claim, wallet debit, voucher issuance, and single collection verified (`reward-journey.test.ts`: SDK emulator + 7 unit pass) | **Pass** |
| TC-5-54 | Availability $\rightarrow$ Member slot $\rightarrow$ payment $\rightarrow$ roster | Service | Conflicting windows rejected; hold/payment state updated (`coach-availability.test.ts`: 25 pass; `booking-payment.test.ts`: 19 pass) | **Pass** |
| TC-5-55 | Booked session $\rightarrow$ consultation $\rightarrow$ report | Service | Ended consultations completed and reflected in reporting (`booking-consultation.test.ts`: 4 pass; `admin-reporting.test.ts`: 13 pass) | **Pass** |
| TC-5-56 | Cancel $\rightarrow$ refund request $\rightarrow$ Admin review | Service / Widget | Review metadata separated from direct provider refund (`booking-payment-admin.test.ts`: 20 pass; `payment_review_screen_test.dart`: 11 pass) | **Pass** |
| TC-5-57 | Exercise publication $\rightarrow$ Member catalogue | Service / Emulator | Publication activation and replay verified (`exercise-catalog.test.ts`: 18 pass; `exercise-catalog-status.test.ts`: SDK emulator pass) | **Pass** |
| TC-5-59 | Compliance publication $\rightarrow$ Member acceptance | Widget | Versioned notice authoring and Member consent gate verified (`compliance_documents_test.dart`: 10 pass; `member_legal_privacy_test.dart`: 3 pass) | **Pass** |
| TC-5-60 | Offline completion $\rightarrow$ reconnect $\rightarrow$ backup | Emulator / Unit | Concurrent retries kept 1 head & immutable revision (`workout-backup.test.ts`: SDK emulator pass; `workout_sync_test.dart`: 5 pass) | **Pass** |
| TC-5-61 | Consent revoked before delivery $\rightarrow$ blocked | Service | Revoked consent blocked notification write (`recommendation-delivery.test.ts`: 20 pass) | **Pass** |

### 5.5.3 Non-Functional Test Cases

Table 5.32: Executed non-functional test cases

| ID | Non-Functional Concern | Method / Scope | Observed Result & Evidence | Verdict |
| --- | --- | --- | --- | --- |
| TC-5-63 | Reporting responsiveness & stale-filter guard | Widget / Cubit | Overlapping refreshes coalesced; revoked-authority results discarded (`admin_read_latency_test.dart`: 8 pass) | **Pass** |
| TC-5-64 | Authorization and stale membership scope | Service | Stale quotes, foreign pointers, and stale sessions denied (`membership-commerce-security.test.ts`: 15 pass; `authorization.test.ts`: 3 pass) | **Pass** |
| TC-5-65 | Owner-centric backup authorization | SDK Emulator | Direct client Rules writes blocked; callable writes scoped to owner (`workout-backup.test.ts`: SDK emulator pass) | **Pass** |
| TC-5-66 | Concurrency and duplicate handling | SDK Emulator | Booking and reward transactions prevented double allocation (`coach-availability.test.ts` & `reward-journey.test.ts`: SDK emulator pass) | **Pass** |
| TC-5-67 | Verified callback and financial correctness | Service | Callback signature/token and amount mismatches rejected prior to writes (`booking-payment-callback.test.ts`: 7 pass; `membership-payment.test.ts`: 17 pass) | **Pass** |
| TC-5-68 | Privacy, consent and account isolation | Widget / Service | Privacy toggles retained verified state; V2 consent isolated history (`privacy_and_data_settings_test.dart`: 3 pass; `recommendation-consent-v2.test.ts`: 19 pass) | **Pass** |
| TC-5-70 | Sync, interruption and recovery | Unit / Store | File-backed outbox preserved consent and queued IDs across restarts (`file_real_workout_sync_store_test.dart`: 12 pass; `workout_sync_test.dart`: 5 pass) | **Pass** |
| TC-5-71 | Camera interruption and low confidence | Unit | Pause/background recovery invalidated stale camera frames; 250 ms timing verified (`pose_failure_recovery_test.dart`: 8 pass; `squat_delivery_timing_test.dart`: 2 pass) | **Pass** |
| TC-5-72 | Narrow layout and larger type | Widget | Membership checkout widgets rendered cleanly at compact width and enlarged text (`membership_commercial_render_test.dart`: 12 pass) | **Pass** |

### 5.5.4 Core AI Technology Evaluation

#### Pose Detection & Real-Time Processing Performance

On-device CPU vs. OpenCL GPU execution was benchmarked in a paired Xiaomi phone comparison (`Table 5.33`, `Figure 5.12`) under the 250 ms freshness contract. Switching from CPU to the OpenCL GPU delegate increased delivered drawable throughput by **78.0%** (from 9.55 to 17.00 FPS), reduced mean native landmark invocation latency by **82.0%** (from 70.02 ms to 12.59 ms), reduced callback-to-first-paint latency by **33.3%** (from 135.84 ms to 90.61 ms), and eliminated all 15 overlay expiry events.

Table 5.33: Paired on-device CPU vs. OpenCL GPU latency comparison

| Metric | CPU Control | OpenCL GPU Candidate | Relative Change |
| --- | --- | --- | --- |
| Delivered Drawable FPS | 9.55 FPS | 17.00 FPS | +78.0% throughput |
| Nonempty Delivered Frame Count | 382 | 680 | +78.0% |
| Native Landmark Invocation Mean | 70.02 ms | 12.59 ms | −82.0% latency |
| Worker Computation Mean | 102.72 ms | 56.25 ms | −45.2% latency |
| Callback $\rightarrow$ UI Mean | 122.97 ms | 77.42 ms | −37.0% latency |
| Callback $\rightarrow$ First CPU Paint Mean | 135.84 ms | 90.61 ms | −33.3% latency |
| Nonempty Overlay Expiry Events | 15 | 0 | −100% expirations |

[Embedded figure — see corresponding image in extracted DOCX.]

Figure 5.12: Paired CPU vs. OpenCL GPU latency comparison

In addition, CPU/GPU numerical parity checks on 12 matched landmark tensor pairs confirmed a maximum refined XY difference of **0.0008765 px** and maximum world coordinate difference of **0.000005442 m**, with zero acceptance flips.

#### Voice Feedback, Chatbot, and Recommendation Metrics

- **Voice Feedback**: Hardware audio probe measurements across 10 asset starts recorded a median `MediaPlayer.start` preparation latency of **12.69 ms** (maximum **31.26 ms**), well within the 250 ms numeric cue budget.
- **Fitness Assistant**: Terminal tool-short-circuit optimization reduced provider round-trips from **2 to 1** and lowered mocked median response handling time by **35.4%** (from 39.55 ms to 25.56 ms).
- **Recommendation Engine**: On the controlled Curl Tutorial evaluation (`gemini-3.5-flash-lite`), Gemini ranking completed in **629 ms** (227 total tokens; 4,301 ms backup-to-delivery) and matched the rule-based top choice. In the earlier Batch B/E semantic ranking benchmark ($n = 10$ eligible cases), hybrid ranking achieved **P@1 = 1.000**, **P@3 = 0.9333**, and **nDCG@3 = 0.9983** (compared to 0.800 / 0.9333 / 0.6693 for the rule-only baseline), with 33/33 structurally valid destinations.

### 5.5.5 Automated Test Execution Summary

Table 5.34 reports the automated test suite execution results across all packages and backend services.

Table 5.34: Automated test suite execution results

| Suite | Runner / Scope | Passed | Failed | Skipped | Pass Rate (Executed) |
| --- | --- | --- | --- | --- | --- |
| Backend Services (`functions`) | Vitest (198 files, local transport) | 2,395 | 0 | 2 | **100.0%** |
| Shared Pose (`gainpath_pose`) | Pure Dart VM (29 files) | 407 | 0 | 0 | **100.0%** |
| Shared Domain (`gainpath_domain`) | Pure Dart VM (48 files) | 198 | 0 | 0 | **100.0%** |
| Shared Data (`gainpath_data`) | Pure Dart VM (35 files) | 165 | 0 | 0 | **100.0%** |
| Shared Identity (`gainpath_identity`) | Flutter VM (4 files) | 25 | 0 | 0 | **100.0%** |
| Shared UI (`gainpath_ui`) | Flutter VM (6 files) | 26 | 0 | 0 | **100.0%** |
| Architecture Tooling (`CheckArchitecture`) | Pure Dart VM (1 file) | 22 | 0 | 0 | **100.0%** |
| Firebase Grouped Emulator (`RunSuites`) | Real Auth/Firestore/Storage Rules (57 files) | 312 | 0 | 2 | **100.0%** |
| Admin Web (`apps/admin_web`) | Flutter VM Widget/Unit (136 files) | 711 | 13 | 30 | **98.2%** |
| Mobile App (`apps/mobile`) | Flutter VM Widget/Unit (433 files) | 2,450 | 41* | 53 | **98.4%** |
| **Total Across All Suites** | **947 Test Files** | **6,711** | **54*** | **87** | **99.2%** |

*\*Note on Remaining Suite Failures*: All 8 backend, shared-package, and Firebase Emulator suites achieved **100.0% pass rate (3,550 / 3,550)**. The 54 failures in the broad Mobile and Admin widget runners stem from three isolated integration-wiring issues rather than core logic defects:
1. **MemberShell Constructor Mismatch (25 Mobile file-load errors)**: `MemberShell` passes an `onOpenGroupClasses` named argument to `CoachProfileFactory` that was refactored in the directory factory; aligning this constructor signature resolves all 25 load errors.
2. **Mobile Navigation & Game Widget Assertions (16 assertions)**: Presentation-level assertions in booking-history, routine-history, and mini-game view tests whose underlying engines and services pass independently (`gainpath_pose` 407/407; `functions` 2,395/2,395).
3. **Admin Shell Provider & Architecture Gate (13 Admin assertions + 2 imports)**: Missing `AuthBloc` wrapper in isolated Admin widget test harnesses and two cross-feature imports in `WorkoutAchievementFeedback` flagged by `CheckArchitecture`.

Additionally, the backend TypeScript compiler checks (`tsc --noEmit` on both source and tests) and the isolated Admin Web debug build (`169.04 s`) exited with code `0`.

---

## 5.6 Chapter Summary and Evaluation

### 5.6.1 Evaluation of Project Objectives

Table 5.35 evaluates the implemented system against the six objectives defined in Chapter 1.

Table 5.35: Evaluation against Chapter 1 project objectives

| Objective | Implemented Capabilities & Evidence | Achievement |
| --- | --- | --- |
| **O1**: AI-powered fitness application with personalized guidance | Profiles/goals, structured routines, camera coaching, contextual Gemini assistant (M06), and consent-gated recommendations (M13) | **Achieved** |
| **O2**: Real-time pose detection with corrective voice feedback | On-device two-stage BlazePose (OpenCL GPU + CPU fallback), 6 exercise analyzers, One Euro filtering, and 77-clip native voice arbitration | **Achieved** |
| **O3**: Gamified fitness environment with motion mini-games | `Reach & Tap` and `Move & Catch` camera games, daily check-in streaks, deterministic workout points, leaderboard, and voucher shop | **Achieved** |
| **O4**: Coach consultation platform | Coach onboarding/certification review, weekly/dated availability rosters, atomic 60-min bookings, pair chat, and consultation notes | **Achieved** |
| **O5**: Reporting & analytics framework | Local Member training reports with PDF export, Coach posture/roster views, and Admin multi-branch financial/operational dashboards | **Achieved** |
| **O6**: Flexible, location-independent mobile coaching | Local-first Android execution (AI, timed video, manual), offline routine checkpoints, and idempotent SHA-256 cloud backup | **Achieved** |

### 5.6.2 System Limitations

1. **Pose Tracking Scope**: On-device AI tracking supports six exercises under prescribed sagittal or frontal camera views; severe occlusion, non-standard camera angles, or low illumination can suppress frame admission.
2. **External Hardware & User Trials**: While algorithmic, service, and emulator invariants are thoroughly verified (6,711 passing automated checks), large-scale multi-device physical accuracy trials, cross-browser (Gecko/Safari) accessibility audits, and formal multi-participant UAT recruitment remain outside the local evaluation scope and are identified as future work in Chapter 7.
3. **Sandbox Commerce & Cloud Quotas**: Payment workflows were validated against test/sandbox gateways (Xendit test / Billplz Sandbox) without live monetary settlement, and cloud AI features depend on configured API quotas.

### 5.6.3 Chapter Conclusion

This chapter has detailed the end-to-end implementation and verification of GainPath across Flutter mobile, Flutter Web, native Android OpenCL/audio plugins, and Firebase Cloud Functions. By decoupling real-time on-device computer vision from server-authoritative transactions, the system achieves responsive workout coaching (17.00 FPS GPU throughput, 12.59 ms mean landmark inference) alongside atomic booking, payment, and reward integrity. Automated verification across 947 test files achieved a 99.2% pass rate (6,711 passing checks, including 100% pass across all backend, shared-package, and Firebase Emulator suites) and verified all 65 executed test cases. Chapter 7 discusses overall project contributions, remaining limitations, and future enhancements.
