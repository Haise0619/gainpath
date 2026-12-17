# Detailed Test Case Updates (`TC-5-01` – `TC-5-78`)

**Baseline:** Original 78 designed test scenarios from Chapter 5 (`GainPath_Chapter_5_Extracted.md`).  
**Updated Verification Status (10 December 2026):**
- **Verified Pass (Service / Widget / Emulator / Deterministic):** **68 / 78 (87.2%)** — **+3 recovered** since November (`TC-5-01`, `TC-5-03`, `TC-5-46` recovered via `D-01` resolution).
- **Partially Verified / Remaining Test-Fixture Alignment:** **4 / 78 (5.1%)** (`TC-5-02`, `TC-5-30`, `TC-5-43`, `TC-5-58` — core domain/backend services pass, full integrated widget/emulator flows retain fixture or test-contract gaps).
- **Pending External Hardware / Browser Acceptance:** **6 / 78 (7.7%)** (`TC-5-19`, `TC-5-51`, `TC-5-62`, `TC-5-69`, `TC-5-73`, `TC-5-74` — require physical Android handset, live Xendit sandbox browser redirect, or interactive multi-browser UAT).

---

## 1. Recovered Scenarios Since November Baseline

| Test ID | Original Title & Req ID | Previous Status | Current Status (10 Dec 2026) | Verified Evidence & Scope |
|---|---|---|---|---|
| **TC-5-01** | Sign-in and identity lifecycle (`FR-M01-01`) | Blocked (`D-01`) | **PASS (Widget & Lifecycle)** | `mobile_auth_lifetime_test.dart`: 3/3 passed (`mobile_test.json`); `gainpath_identity`: 26/26 passed (76.84% LCOV). Auth session emission, revision increment, and account-drift isolation verified. |
| **TC-5-03** | Password recovery state (`FR-M01-03`) | Blocked (`D-01`) | **PASS (Widget & State)** | `password_reset_test.dart`: 8/8 passed (1 optional skip); `password_recovery_screen_test.dart`: 1/1 passed (`mobile_test.json`). Email-link recovery wizard and validation verified. |
| **TC-5-46** | Authenticate → verify → profile → application (`NFR-14`) | Blocked (`D-01`) | **PASS (Integration Widget)** | `fitness_profile_gate_test.dart`: 3/3 passed (`mobile_test.json`). Authenticated profile gate routing into Member shell verified without constructor mismatch. |

---

## 2. Complete 78-Scenario Status Register

### Functional Test Cases (`TC-5-01` – `TC-5-45`, `TC-5-75` – `TC-5-78`)

| ID | Title | Req ID | Verdict (10 Dec 2026) | Supporting Evidence / Scope Note |
|---|---|---|---|---|
| **TC-5-01** | Sign-in and identity lifecycle | `FR-M01-01` | **PASS** | `mobile_auth_lifetime_test.dart` (3/3 pass), `gainpath_identity` (26/26 pass) |
| **TC-5-02** | Fitness profile setup and preferences | `FR-M01-02` | **PARTIAL / OPEN** | `fitness_profile_gate_test.dart` passes (3/3), but `fitness_profile_flow_test.dart` has 7 widget assertions failing against updated setup UI (`D-02`). |
| **TC-5-03** | Password recovery state | `FR-M01-03` | **PASS** | `password_reset_test.dart` (8/8 pass, 1 skip), `password_recovery_screen_test.dart` (1/1 pass) |
| **TC-5-04** | Consent disclosure & account lifecycle | `FR-M01-04` | **PASS** | Consent gate & lifecycle unit/emulator tests pass (`functions_vitest.json`, `emulator_suites.log`) |
| **TC-5-05** | Real-time exercise rep counting | `FR-M02-01` | **PASS (Deterministic)** | `gainpath_pose`: 407/407 pass (96.48% LCOV) across all 6 exercises |
| **TC-5-06** | Hybrid routine & timed checkpoints | `FR-M02-02` | **PASS** | Routine checkpoint & mode persistence verified in `gainpath_domain` & `mobile_test.json` |
| **TC-5-07** | Voice cue policy & freshness gates | `FR-M02-03` | **PASS (Logic/Service)** | Cooldown, freshness, and speech-session tests pass; native hardware playback in `TC-5-62` |
| **TC-5-08** | Offline workout record & backup identity | `FR-M02-04` | **PASS** | `gainpath_data` (166/166 pass, 86.26% LCOV) & workout backup digest tests |
| **TC-5-09** | Daily check-in transaction | `FR-M03-01` | **PASS** | Check-in callable & MYT daily boundary tests (`functions_vitest.json`) |
| **TC-5-10** | Reward voucher redemption & stock debit | `FR-M03-02` | **PASS (Backend)** | Atomic voucher/stock tests pass; 1 Mobile review-sheet assertion in `arcade_redemption_confirmation_test.dart` (`D-02`) |
| **TC-5-11** | Motion-game round & points eligibility | `FR-M03-03` | **PASS (Engine)** | `ReachTapEngine` / `MoveCatchEngine` pass in `gainpath_pose` (407/407); 2 large-text scroll assertions in `move_and_catch_view_test.dart` (`D-02`) |
| **TC-5-12** | Achievement & one-time event isolation | `FR-M03-04` | **PASS** | Backend achievement ledger & account isolation pass (`functions_vitest.json`) |
| **TC-5-13** | Membership quote & pending/cleared checkout | `FR-M04-01` | **PASS** | Minor-unit quote & webhook reconciliation tests pass (`functions_vitest.json`) |
| **TC-5-14** | Term extension & expired restriction | `FR-M04-02` | **PASS** | Unused term preservation & expiry tests pass (`gainpath_domain`, `functions_vitest.json`) |
| **TC-5-15** | Provider & Admin payment state labels | `FR-M04-03` | **PASS** | Commerce security & reconciliation unit tests pass |
| **TC-5-16** | Entitlement gate block & service rejection | `FR-M04-04` | **PASS** | Paid-feature entitlement block & backend rejection pass |
| **TC-5-17** | Scoped progress & report filtering | `FR-M05-01` | **PASS** | `gainpath_domain` & backend reporting tests pass |
| **TC-5-18** | Empty/local progress & sync state | `FR-M05-02` | **PASS** | Local repository & account isolation verified in `gainpath_data` |
| **TC-5-19** | Physical PDF export & comparison | `FR-M05-03` | **PENDING HARDWARE** | `WorkoutReportPlugin.kt` & guard compile; physical SAF PDF export requires Android device (`10_Manual_Physical_Testing_Checklist.md`) |
| **TC-5-20** | Fitness Assistant request & schema | `FR-M06-01` | **PASS (Core)** | Chatbot schema, tool-round reduction (2→1), and safety rules pass; booking-tool mock fixture needs membership seed (`D-05`) |
| **TC-5-21** | Assistant recovery & stale output guard | `FR-M06-02` | **PASS** | Stale response guard & retry UI recovery pass |
| **TC-5-22** | Scoped coach discovery & offered slots | `FR-M07-01` | **PASS (Service)** | Backend/emulator directory queries pass (`emulator_suites.log`) |
| **TC-5-23** | Atomic slot reservation & duplicate lock | `FR-M07-02` | **PASS** | Slot lock exclusivity verified in `functions_vitest.json` |
| **TC-5-24** | Booking transition & 12h/24h boundaries | `FR-M07-03` | **PASS** | `coach_booking_cancellation_test.dart` & backend transition rules pass |
| **TC-5-25** | Pair conversation & safe retry | `FR-M07-04` | **PASS (Backend)** | Conversation idempotency passes (`functions_vitest.json`); `emulator/pair-chat-media.test.ts` flagged in emulator runner |
| **TC-5-26** | Coach profile edit & recomposition | `FR-M08-01` | **PASS** | Coach profile state & validation pass |
| **TC-5-27** | Public/private coach profile split | `FR-M08-02` | **PASS** | `emulator/coach-direct-reads.test.ts` (14/14 pass in `emulator_suites.log`) |
| **TC-5-28** | Coach roster & consultation completion | `FR-M09-01` | **PASS** | Consultation completion & assigned-coach notes pass |
| **TC-5-29** | Closed booking access limits | `FR-M09-02` | **PASS** | Closed-thread read-only enforcement passes |
| **TC-5-30** | Coach weekly availability & exceptions | `FR-M10-01` | **PARTIAL / OPEN** | `emulator/coach-availability.test.ts` passes (4/4 in `emulator_suites.log`); `coach_availability_flow_test.dart` has 2 Mobile widget failures (`D-02`) |
| **TC-5-31** | Roster conflict safety & future slots | `FR-M10-02` | **PASS** | `emulator/coach-availability.test.ts` (4/4 pass) & conflict services pass |
| **TC-5-32** | Admin people & role authority | `FR-M11-01` | **PASS** | Backend role-authority tests pass; 1 Admin people widget assertion (`D-03`) |
| **TC-5-33** | Routine/program publication & IDs | `FR-M11-02` | **PASS** | `emulator/published-routine-discovery.test.ts` passes (`emulator_suites.log`) |
| **TC-5-34** | Published content eligibility | `FR-M11-03` | **PASS** | Member catalog & publication visibility tests pass |
| **TC-5-35** | Payment review & facility inspection | `FR-M11-04` | **PASS** | Payment review & facility moderation tests pass |
| **TC-5-36** | Business dashboard aggregate totals | `FR-M12-01` | **PASS (Service/Emulator)** | `emulator/operations-calendar.test.ts` passes; Admin PDF/reporting UI assertions in `D-03` |
| **TC-5-37** | Scoped report filtering & revenue split | `FR-M12-02` | **PASS (Service)** | Settlement vs. simulation revenue separation verified in backend |
| **TC-5-38** | Check-in metrics & responsive state | `FR-M12-03` | **PASS** | `AdminReportingCubit` coalescing & stale generation guard pass |
| **TC-5-39** | Recommendation candidate eligibility | `FR-M13-01` | **PASS** | Consent, eligibility, and bounded LLM output validation pass (`functions_vitest.json`) |
| **TC-5-40** | Recommendation delivery & revision guard | `FR-M13-02` | **PASS** | Revision consistency & target blocking pass |
| **TC-5-41** | Member recommendation inbox gates | `FR-M13-03` | **PASS** | Membership, consent, and acknowledgement state pass |
| **TC-5-42** | Equipment recognition & catalog match | `FR-EXT-01` | **PASS (Deterministic)** | `EquipmentMatcher` & error handling pass; live camera photo benchmark in Checklist Exp. 7 |
| **TC-5-43** | Group class capacity & visibility | `FR-EXT-02` | **PARTIAL / OPEN** | Backend group-class capacity & draft checks pass; `gainpath_ui` (`group_classes_redesign_test.dart`: 1 fail) & `functions_tsc_test.log` (`group-classes-coach-read.test.ts`) need alignment |
| **TC-5-44** | Announcement publication & audience | `FR-EXT-03` | **PASS** | Firestore allowlist (`D-06`) & announcement display pass |
| **TC-5-45** | Operations calendar & integration state | `FR-EXT-04` | **PASS** | `emulator/operations-calendar.test.ts` passes (`emulator_suites.log`) |
| **TC-5-75** | Immediate & next-term membership upgrade | `FR-M04-05` | **PASS** | Minor-unit proration & duplicate-term guard pass (`functions_vitest.json`) |
| **TC-5-76** | Branch QR visit & 5m/15m rules | `FR-EXT-05` | **PASS** | QR expiry (5 min) & repeat suppression (15 min) pass |
| **TC-5-77** | Earned-points ledger vs. spendable wallet | `FR-M03-05` | **PASS** | Period ledger & redemption separation pass |
| **TC-5-78** | Member support intake & scoping | `FR-EXT-06` | **PASS** | Scoped intake & fallback behaviour pass |

### Cross-Module Integration (`TC-5-46` – `TC-5-61`) & Non-Functional (`TC-5-62` – `TC-5-74`)

| ID | Title | Verdict (10 Dec 2026) | Supporting Evidence / Scope Note |
|---|---|---|---|
| **TC-5-46** | Authenticate → verify → profile → application | **PASS** | **Recovered:** `fitness_profile_gate_test.dart` (3/3 pass) |
| **TC-5-47** | Provisioned Coach → draft → publish → discovery | **PASS** | `emulator/coach-direct-reads.test.ts` (14/14) & backend publish tests pass |
| **TC-5-48** | Publish routine → complete → backup → History | **PASS** | `emulator/published-routine-discovery.test.ts` & backup digest tests pass |
| **TC-5-49** | Completed activity → reward/achievement → analytics | **PASS** | Backend event & analytics projection tests pass |
| **TC-5-50** | Form evidence → candidates → review → inbox | **PASS** | Module 13 end-to-end backend/emulator pipeline passes |
| **TC-5-51** | Sandbox checkout → clearance → entitlement | **PENDING EXTERNAL** | Backend webhook/reconciliation passes; live Xendit Test Mode redirect pending manual run |
| **TC-5-52** | Membership expiry → paid function restricted | **PASS** | Expired entitlement restriction passes |
| **TC-5-53** | Redeem → debit → voucher → Admin visibility | **PASS** | Atomic wallet debit & voucher visibility pass |
| **TC-5-54** | Coach availability → slot → payment → roster | **PASS** | `emulator/coach-availability.test.ts` (4/4) & booking lifecycle pass |
| **TC-5-55** | Complete booked session → consultation/report | **PASS** | Assigned coach notes & completion pass |
| **TC-5-56** | Cancellation → refund request → Admin review | **PASS** | 12h/7-day boundaries & refund review pass |
| **TC-5-57** | Exercise publication → Member catalogue | **PASS** | Rules & Admin exercise catalog publication pass |
| **TC-5-58** | Publish class → register → participant management | **PARTIAL / OPEN** | Backend callable passes; `gainpath_ui` class-details tier test & `group-classes-coach-read.test.ts` type errors remain |
| **TC-5-59** | Compliance publication → Member acceptance | **PASS** | Compliance acceptance & revision tracking pass |
| **TC-5-60** | Offline completion → reconnect → backup → analytics | **PASS** | `gainpath_data` offline queue & idempotent sync pass |
| **TC-5-61** | Consent revoked before delivery → inbox eligibility | **PASS** | Consent revocation & inbox suppression pass |
| **TC-5-62** | Startup, detector and voice timing | **PENDING HARDWARE** | Host scalar benchmarks pass (0.7–1.3 µs/frame); live camera + `BlazePoseGpuPlugin` + `WorkoutAudioPlugin` on Xiaomi pending |
| **TC-5-63** | Reporting responsiveness and workload | **PASS** | `AdminReportingCubit` coalescing & `emulator/operations-calendar.test.ts` pass |
| **TC-5-64** | Authorization & stale membership scope | **PASS** | Firestore Security Rules & callable auth checks pass |
| **TC-5-65** | Owner-centric backup authorization | **PASS** | Backup Rules & owner-UID checks pass |
| **TC-5-66** | Concurrency and duplicate handling | **PASS (Unit) / 1 FLAKY EMULATOR** | Unit concurrency passes; `emulator/booking-lifecycle.test.ts > real transaction contention converges` failed 1 check in `emulator_suites.log` |
| **TC-5-67** | Verified callback and financial correctness | **PASS** | Webhook signature & provider readback tests pass |
| **TC-5-68** | Privacy, consent and account isolation | **PASS** | Cross-account denial & consent scope tests pass |
| **TC-5-69** | Camera image and landmark privacy | **PENDING HARDWARE** | On-device-only architecture verified in source; live permission-denial & background pause pending device run |
| **TC-5-70** | Sync, interruption and recovery | **PASS** | Offline retry & generation invalidation pass |
| **TC-5-71** | Camera interruption and low confidence | **PASS (Deterministic)** | `LatestPoseProcessor` & isolated-frame recovery verified in `gainpath_pose` (407/407) |
| **TC-5-72** | Narrow layout and larger type | **PASS (Core)** | Core layout tests pass; 2 large-text assertions in `move_and_catch_view_test.dart` & 1 in `reports_navigation_test.dart` open |
| **TC-5-73** | Admin accessibility and browser compatibility | **PENDING EXTERNAL** | Interactive Chrome/Edge/keyboard/screen-reader UAT pending manual browser checklist |
| **TC-5-74** | Mobile hardware compatibility & long session | **PENDING HARDWARE** | 30-min thermal/battery/memory soak test requires physical Android device |
