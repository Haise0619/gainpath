# Chapter 5 Academic Expansion Content (Ready-to-Insert British English Prose)

**Integration Note:** Organised strictly under the existing six-section TAR UMT Chapter 5 structure (`5.1` – `5.6`, without fourth-level numbered headings). Each block is tagged `[INSERT AFTER ...]` or `[REPLACE AUDIT-STYLE PARAGRAPH IN ...]` so the documentation editor can integrate it directly into `GainPath_Chapter_5_Extracted.docx` while preserving all original tables, figures, and code listings.

---

## 5.1 Implementation and Coding

### 5.1.1 System Development Environment — `[EXPAND EXISTING PROSE]`

GainPath was engineered and verified on a multi-tier development workstation running Windows 11 Home (Intel Core i7-14700HX, 23.7 GB usable RAM) with Flutter 3.38.9, Dart 3.10.8, Java 20.0.2, and Node.js v24.19.0. Across the monorepo, nine production source directories encompass **1,337 source files** and **284,867 physical lines** (**269,875 code-only lines**, 11.98 MB), paired with ten dedicated automated test directories comprising **1,125 test files** (**156,105 physical lines**, 149,023 code-only lines). Rather than coupling client applications directly to Firebase SDK calls inside presentation widgets, the workspace enforces a strict shared-package boundary (`gainpath_domain`, `gainpath_data`, `gainpath_identity`, `gainpath_pose`, and `gainpath_ui`) shared between the 125-screen Flutter Mobile application (`apps/mobile`) and the 20-screen Flutter Admin Web portal (`apps/admin_web`), backed by **88 exported Cloud Functions** (`functions/src/index.ts`), **14 Firestore composite indexes** (plus one field-path exemption), **2 TensorFlow Lite pose models** (9.40 MB combined), and **84 native workout audio assets** (1.59 MB combined).

### 5.1.2 System Architecture Implementation — `[EXPAND WITH ENGINEERING TRADE-OFFS]`

#### Hybrid Edge-Cloud Partitioning
Real-time biomechanical pose estimation cannot tolerate network round-trip latency or cloud-bandwidth costs, whereas financial settlement, membership proration, and concurrent appointment locking require central serialisability. Consequently, GainPath partitions execution across two trust and latency domains:

1. **On-Device Edge Domain (`apps/mobile` + `gainpath_pose` + Android Native Plugins):** Camera frame acquisition, 250 ms freshness gating, TensorFlow Lite BlazePose detection/landmark inference (`pose_detection.tflite` and `pose_landmark_full.tflite`), One Euro adaptive smoothing, exercise state machines, and native audio playback execute strictly on the handset. No raw camera frames leave the device.
2. **Authoritative Cloud Domain (`functions` + Firestore + Security Rules + App Check):** All state transitions with monetary, concurrency, or cross-user visibility consequences—including membership quotes, Xendit webhook reconciliation, coach slot locking, group-class capacity checks, reward stock debits, and recommendation delivery—are implemented as server-authoritative Cloud Functions protected by Firestore Security Rules and Firebase App Check.

*Engineering Trade-off:* Moving pose inference onto the client eliminates recurring GPU cloud-hosting expenditure and preserves offline workout continuity (`OFFLINE-RTM`), at the cost of device-dependent thermal and OpenCL delegate variance. This trade-off is mitigated through automatic CPU fallback inside `BlazePoseGpuPlugin` and bounded single-slot frame replacement in `LatestPoseProcessor`.

#### Session-Scoped State Isolation and Stale Response Prevention
In reactive BLoC/Cubit architectures, asynchronous requests initiated under one authenticated user or filter selection can resolve after logout, account switching, or rapid UI interaction, risking cross-account data leakage or stale dashboard metrics. GainPath addresses this across both clients:
- **`AuthBloc` (`gainpath_identity`):** Every authentication transition emits an immutable `AuthState` carrying an integer `sessionRevision` counter. Downstream feature BLoCs and local repositories key their state to `(uid, sessionRevision)`, automatically discarding cached projections whenever the revision increments.
- **`AdminReportingCubit` (`apps/admin_web`):** Concurrent dashboard refreshes coalesce identical in-flight range requests (`_inFlightKey`) while an incrementing `_generation` counter invalidates out-of-order responses before `emit()` is invoked.

### 5.1.3 Functional Module Implementation — `[EXPAND MODULES 1–13 TECHNICAL MECHANISMS]`

- **Module 1 (Authentication, Identity & Fitness Profile):** `AuthBloc` binds Firebase Auth token claims to role-scoped routes (`MemberShell`, `CoachShell`, `AdminShell`). Password recovery uses Firebase email-link workflows, and `FitnessProfileCubit` gates initial onboarding completion before unlocking personalised workout targets.
- **Module 2 (AI Virtual Coach & Voice Feedback):** Combines `LatestPoseProcessor` (one active + one replaceable pending frame, 250 ms age cutoff) with `BlazePoseGpuPlugin` (dedicated OpenCL owner thread with CPU fallback), six biomechanical exercise analysers (`gainpath_pose`), and `WorkoutAudioPlugin` (native `MediaPlayer` with `AudioStartDeadline`, 6 s semantic cooldown, and TTS fallback).
- **Module 3 (Motion-Based Gamification & Rewards):** `ReachTapEngine` and `MoveCatchEngine` translate wrist-to-target collision dwell and torso-centre steering into deterministic round scores. Daily check-ins and reward redemptions compute calendar boundaries in Malaysia Time (`UTC+8`) and execute atomic Firestore wallet/stock transactions.
- **Module 4 (Transactional Membership & Payment):** Membership checkout and upgrades (`FR-M04-05`) compute proration strictly in integer minor units (sen) to prevent IEEE-754 floating-point rounding drift. Webhook handlers verify cryptographic signatures and perform provider readback before mutating entitlements, rejecting expired quotes and duplicate future Premium terms (`BR-16`).
- **Module 5 (Progress Analytics & Export):** Local workout attempts persist immediately to device storage (`gainpath_data`) with deterministic backup digests (`sha256`), enabling offline resilience and idempotent cloud reconciliation. On Android, `WorkoutReportPlugin.kt` writes filtered session reports via the Storage Access Framework (`ACTION_CREATE_DOCUMENT`), while Admin Web exports concise, chart-backed Overview Analytics PDFs.
- **Module 6 (AI Fitness Assistant):** The Cloud Function assistant validates user queries, enforces active membership capability (`requireMembershipCapability`), executes deterministic availability/directory tool calls in a single consolidated round trip (reducing mocked handling latency by 35.4% from 39.55 ms to 25.56 ms), and enforces educational non-diagnostic guardrails (`BR-2`).
- **Module 7 (Concurrent Coach Booking):** `createBookingHold` binds a deterministic slot-lock document inside a Firestore transaction alongside coach availability and booking state, guaranteeing mutual exclusion under competing concurrent requests (`NFR-10`) and enforcing 24-hour reschedule (`BR-11`) and 12-hour cancellation (`BR-12`) cutoffs.
- **Module 8 & Module 9 (Coach Profile & Client Roster):** Separates private credential/draft fields from published public coach directories (`emulator/coach-direct-reads.test.ts`), while restricting consultation completion notes to the assigned coach (`BR-14`).
- **Module 10 (Coach Availability & Group Classes):** Reconciles recurring weekly templates with dated exceptions (`emulator/coach-availability.test.ts`), while group-class registration enforces atomic capacity counters and membership-tier eligibility.
- **Module 11 (Administrative Content & Facility Management):** Enforces role-based draft/publish lifecycles for exercises, routines, rewards, and announcements, preserving immutable registered metadata via targeted Firestore Security Rules allowlists.
- **Module 12 (Administrative Reporting):** Projects indexed Firestore records into Malaysia Time operational buckets (`emulator/operations-calendar.test.ts`), explicitly separating settled sandbox receipts from illustrative simulation metrics.
- **Module 13 (AI Recommendation & Content Generation):** Applies server-side consent and eligibility filters prior to Gemini ranking, validates structured JSON responses against approved catalogue identifiers, and falls back deterministically to rule-based ranking whenever model output violates schema or freshness constraints.

### 5.1.4 Core Technology Implementation — `[EXPAND MATHEMATICAL & COMPLEXITY FOUNDATIONS]`

#### Aspect-Ratio-Corrected Joint Angle Geometry
Normalised camera coordinates $(x, y) \in [0, 1]^2$ distort angles when the sensor aspect ratio $W \neq H$. GainPath scales each landmark vector by frame dimensions $(W, H)$ prior to computing joint angles:
$$\mathbf{u} = \bigl((x_A - x_B)W,\; (y_A - y_B)H\bigr), \qquad \mathbf{v} = \bigl((x_C - x_B)W,\; (y_C - y_B)H\bigr)$$
$$\theta = \arccos\!\left(\mathrm{clamp}\!\left(\frac{\mathbf{u} \cdot \mathbf{v}}{\|\mathbf{u}\|_2 \|\mathbf{v}\|_2},\; -1,\; 1\right)\right) \cdot \frac{180}{\pi}$$
This correction ensures consistent angular thresholds across portrait and landscape sensor orientations.

#### Adaptive Smoothing via the One Euro Filter
To suppress high-frequency landmark jitter during stationary holds without introducing sluggish phase lag during rapid concentric/eccentric transitions, GainPath applies a One Euro low-pass filter with velocity-adaptive cutoff frequency:
$$f_c(t) = f_{c,\min} + \beta \left|\hat{\dot{x}}(t)\right|, \qquad \alpha(t) = \frac{1}{1 + \frac{\tau}{T_s}}, \quad \tau = \frac{1}{2\pi f_c(t)}$$
where $f_{c,\min}$ establishes baseline stability (e.g., $3.0\text{ Hz}$ for Squat display smoothing with $\beta = 0.3$) while $\beta$ scales responsiveness proportionally to filtered angular velocity $\hat{\dot{x}}(t)$. Critically, raw unsmoothed angles remain available for strict dwell verification (such as the 120 ms observed-TOP check in Standard Floor Push-Up) so filter lag never masks brief valid positions.

#### Algorithmic Complexity and Bounded Queue Analysis
- **Detector Refresh Cadence:** Under stable Region-of-Interest (ROI) tracking, full BlazePose detection executes once every 15 frames rather than on every frame, reducing detector-stage invocations by approximately **93.3%** ($14/15$). Because landmark regression still executes per admitted frame, total pipeline compute decreases sub-linearly rather than by 93.3%.
- **`LatestPoseProcessor` Scheduling:** Retaining at most **1 active frame** and **1 replaceable pending slot** enforces strict $O(1)$ queue-space complexity independent of camera frame rate, preventing unbounded memory growth and discarding any frame older than **250 ms** prior to inference.

### 5.1.5 Implementation Challenges and System Refinements — `[CASE STUDIES]`

1. **Inference Backlog and Premature Calibration Resets:** Early camera pipelines queued incoming frames faster than CPU inference could drain them, causing >250 ms lag and repeated calibration resets. Introducing `LatestPoseProcessor` with single-slot replacement and separating accepted-delivery absence (250 ms) from capture-age thresholds (500 ms display expiry) eliminated queue growth and stabilised calibration.
2. **Floor Push-Up Perspective and Smoothing Dwell Loss:** Side-view recordings revealed that smoothing compressed a 198.764 ms raw TOP dwell down to 118.703 ms (just below the 120 ms gate), while occasional single-frame limb-projection drops reset valid bottom credit. Adding an unscored 3-sample observed-TOP path and bounded single-frame recovery resolved false resets without relaxing the `155°` TOP / `105°` BOTTOM biomechanical thresholds.
3. **Mobile Constructor Contract Drift (`D-01`):** A named-parameter mismatch (`onOpenGroupClasses`) between `MemberShell`, `CoachProfileFactory`, and 25 legacy test files previously blocked suite loading. Aligning constructor signatures across the shell and test fixtures eliminated all 25 load failures and restored 2,747 passing Mobile checks.
4. **Cloud AI Round-Trip Latency and Schema Resilience:** Consolidating Fitness Assistant availability lookups reduced mocked response handling from 39.55 ms to 25.56 ms (35.4% reduction), while strict JSON validation with deterministic fallback in Module 13 ensures invalid model outputs never reach Member inboxes.

---

## 5.2 – 5.6 Testing Strategies, Execution, and Final Evaluation — `[REPLACE AUDIT-STYLE DISCLAIMERS]`

GainPath verification combines five complementary test tiers: (1) deterministic biomechanical unit suites (`gainpath_pose`: 407/407 pass, **96.48%** LCOV line coverage; host scalar replay benchmarks measuring **0.7–1.3 µs** per frame across 40,800–43,200 frames), (2) shared domain/data/identity suites (`gainpath_domain`, `gainpath_data`, `gainpath_identity`: 391/391 pass), (3) Flutter widget suites (`apps/mobile`: 2,747 pass with 0 load failures; `apps/admin_web`: 803 pass), (4) Cloud Functions unit tests (2,539 pass, 0 production TypeScript errors), and (5) live Firebase Auth/Firestore/Storage/Functions Emulator integration suites (230/239 pass across 46 suites).

Across the 78 designed system scenarios (`TC-5-01` – `TC-5-78`), **68 scenarios (87.2%)** achieve verified Pass status—including the recovery of `TC-5-01`, `TC-5-03`, and `TC-5-46`—demonstrating robust transactional concurrency, role-scoped security, and real-time pose state-machine correctness. The remaining 4 widget-alignment scenarios (`TC-5-02`, `TC-5-30`, `TC-5-43`, `TC-5-58`) and 6 hardware/external-acceptance scenarios (`TC-5-19`, `TC-5-51`, `TC-5-62`, `TC-5-69`, `TC-5-73`, `TC-5-74`) are cleanly bounded and documented with executable field protocols in Chapter 5's manual checklist and Chapter 7's future-work scope, providing a clear engineering transition to Chapter 6 (System Deployment).
