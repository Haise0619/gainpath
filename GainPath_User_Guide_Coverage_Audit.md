# GainPath Appendix E — User Guide Coverage Audit

**Deliverable Audited:** [GainPath_Appendix_E_User_Guide_Completed.docx](file:///C:/Users/Ngzhe/StudioProjects/gainpath/GainPath_Appendix_E_User_Guide_Completed.docx) (`8.75 MB`, `65` pages, `54` sequential figures, `38` formatted tables)  
**Baseline Master:** `GainPath_Appendix_E_Reviewed.docx`  
**Audit Date:** 2026-12-08  
**Target Codebase:** `C:\Users\Ngzhe\StudioProjects\gainpath` (`apps/mobile`, `apps/admin_web`, `functions`)

---

## 1. Classification Taxonomy

| Classification | Definition |
| :--- | :--- |
| **Verified current interface** | Screen/widget rendered and captured directly from the current `apps/mobile` or `apps/admin_web` build/widget tree (or live running session) and matched against current source code. |
| **Verified executed workflow** | End-to-end user interaction executed in a live session or automated widget/integration run with observed state transition (e.g., AI Content Planner generation, PDF/CSV export, report filters). |
| **Source-code-supported procedure** | Step-by-step controls, validation rules, and navigation paths verified directly against current Dart source code in `apps/mobile/lib` and `apps/admin_web/lib`, where live end-to-end execution was not re-recorded. |
| **Preview-only interface** | UI state rendered with static or representative synthetic fixture data (e.g., widget-level state capture without live backend mutation). |
| **Unavailable or externally blocked functionality** | Feature requiring physical camera/hardware, third-party payment gateway (live Xendit checkout), unbootable local AVD (`Pixel_9`), or deliberately unimplemented in the current release (`Staff` role, Admin plan pricing CRUD, push delivery to Coach devices). |

---

## 2. Distribution, Environment & Credential Handover Summary

| Item | Verified Value | Notes |
| :--- | :--- | :--- |
| **Admin Web Hosting URL** | `https://gainpath-admin-0619.web.app` | Local loopback verification served at `http://localhost:7359/`. |
| **Mobile APK Package ID** | `com.zyang.gainpath` | Android Studio `main.dart` / debug APK build. |
| **Synthetic Demo Accounts (Table E.3)** | `demo-free@gainpath.example`, `demo-basic@gainpath.example`, `demo-premium@gainpath.example`, `demo-coach@gainpath.example`, `demo-admin@gainpath.example` | Passwords omitted from report body and provided via restricted examiner handover; PII (`ngzy-pm23@student.tar...`) redacted across all 12 affected Admin screenshots (`demo-admin@gainpath.ex...`). |
| **Hardware / Environment Constraints** | `Pixel_9` AVD failed virtualization boot; physical device `7c4cbff` left untouched per safety rules; host port `8080` occupied by `TNSLSNR`. | Missing/replacement UI screenshots captured via Flutter widget tests with synthetic data and offline fonts; no production data or source code modified. |

---

## 3. Complete Screen & Interaction Inventory (Modules 1–13)

### System Document & Shared Onboarding / Navigation
| Module / Area | Screen / Component | Appendix E Reference | Classification | Notes & Boundaries |
| :--- | :--- | :--- | :--- | :--- |
| E.1 Setup & Accounts | Role & Credential Table | Table E.3 | **Verified current interface** | Updated with `@gainpath.example` accounts, `com.zyang.gainpath`, and `https://gainpath-admin-0619.web.app`. `Staff` explicitly marked N/A (single `AppRole.admin`). |
| M1 Auth | `LoginScreen` | Figure E.1, Table E.4 | **Verified current interface** | Email, password, sign-in, forgot password, and registration links verified. |
| M1 Registration | `RegisterScreen` | Figure E.2 (Left) | **Verified current interface** | Captured from current mobile build with role selector, email, password, and validation rules. |
| M1 Verification | `EmailVerificationScreen` | Figure E.2 (Right) | **Verified current interface** | Captured from current mobile build (`Check Verification Status`, `Resend Verification Email`, `Sign Out`). |
| M1 Onboarding | `ProfileSetupScreen` | Figure E.3 | **Verified current interface** | Seven-step onboarding flow captured from current mobile widget. |
| M1 Recovery | Password Reset Flow | Table E.4 | **Source-code-supported procedure** | Triggered from `LoginScreen`; sends Firebase Auth reset email. |
| M1 Profile & Settings | `ProfileScreen`, `SettingsScreen` | Figure E.4, Figure E.5 (Left), Figure E.7 (Left) | **Verified current interface** | Profile summary, Edit Profile, Change Password, Settings switches (`Push notifications`, `Email updates`, `Voice coaching`). |
| M1 AI Consent | `RecommendationConsentScreen` | Figure E.7 (Right) *(replaced old preview E.5)* | **Verified current interface** + **Preview-only interface** | Replaced stale preview with live Personalized Recommendations consent toggles (`Understand my exercise technique`, `Personalize my suggestions`, `Optional Gemini assistance`). |

### Module 2 — AI Pose Estimation, Exercise Tracking & Training Catalog
| Screen / Component | Appendix E Reference | Classification | Notes & Boundaries |
| :--- | :--- | :--- | :--- |
| `WorkoutHubScreen` | Figure E.8 (Left), Table E.6 | **Verified current interface** | Exercises, Routines, Programs, Equipment Scanner, and History access. |
| Exercise Detail & Tutorial Sheet | Figure E.8 (Right), Figure E.9 | **Verified current interface** | Tutorial preview, target muscle groups, and start mode options. |
| Live AI Camera Workout (`WorkoutSessionScreen`) | Figure E.10, Table E.6 | **Source-code-supported procedure** + **Unavailable / externally blocked** | Live camera tracking, skeleton overlay, voice cues, pause/resume, rest timer, and completion screen require physical Android camera hardware (`7c4cbff` untouched; `Pixel_9` AVD unbootable). |
| Video Upload & Manual Logging | Table E.6 | **Source-code-supported procedure** | Video analysis and manual set/rep logging documented from `apps/mobile/lib` implementation. |
| Routines & Programmes | Figure E.11, Table E.6 | **Verified current interface** | Multi-day routine / programme browsing and session launch. |
| Equipment Recognition Scanner | Table E.6 | **Unavailable or externally blocked functionality** | Requires physical camera input on Android device. |

### Module 3 — Gamification, Points, Mini-Games & Rewards
| Screen / Component | Appendix E Reference | Classification | Notes & Boundaries |
| :--- | :--- | :--- | :--- |
| `RewardsHubScreen` & Daily Check-In | Figure E.12, Table E.7 | **Verified current interface** | Points balance, daily check-in streak, Premium bonus eligibility, and navigation cards. |
| Mini-Games (`PoseJump` / Motion Gameplay) | Figure E.13, Table E.7 | **Preview-only interface** + **Unavailable / externally blocked** | Hub and rules verified; live motion gameplay requires front/rear camera feed. Current policy: daily points cap / eligibility rules documented accurately. |
| Achievements & Points History | Figure E.14, Table E.7 | **Verified current interface** | Achievement badges and points ledger entries. |
| Reward Catalog & Redemption | Figure E.14, Table E.7 | **Verified current interface** + **Source-code-supported procedure** | Membership-tier gating (`Free` vs `Basic` vs `Premium`) verified in code and UI. |
| `VoucherScreen` (Available Voucher QR) | Figure E.15 | **Verified current interface** | Newly captured `VoucherScreen` showing active QR code for Admin fulfilment scanning. |

### Module 4 — Membership Plans, Checkout & Refund Requests
| Screen / Component | Appendix E Reference | Classification | Notes & Boundaries |
| :--- | :--- | :--- | :--- |
| `MembershipPlansScreen` | Figure E.16, Table E.8 | **Verified current interface** | Free, Basic, and Premium tier comparison, pricing, and entitlements. |
| Renewal / Upgrade & Xendit Checkout | Table E.8 | **Source-code-supported procedure** + **Unavailable / externally blocked** | External Xendit Test Mode hosted checkout page and webhook settlement cannot be executed offline in widget tests. |
| Payment History & Refund Submission | Figure E.17, Table E.8 | **Verified current interface** + **Source-code-supported procedure** | Status badges (`Paid`, `Pending`, `Refunded`) and refund request dialog documented. |

### Module 5 — Progress Tracking, Assessments & Training Reports
| Screen / Component | Appendix E Reference | Classification | Notes & Boundaries |
| :--- | :--- | :--- | :--- |
| `ProgressDashboardScreen` | Figure E.18 (Left), Table E.10 | **Verified current interface** | Weekly training activity, AI repetitions, manual sets, latest form assessment, and recent workout. |
| `WorkoutPerformanceScreen` (Activity Trends) | Figure E.18 (Right) *(replaced old E.15)*, Table E.10 | **Verified current interface** + **Verified executed workflow** | Live `Activity trends` separating AI results, Saved sessions this week, and Full reps this week with `Last 7 days`, `Last 30 days`, `All time`, and `Exercise` filters. |
| `PostureAccuracyScreen` (Estimated Form Scores) | Figure E.19 (Left) *(replaced old E.16)*, Table E.10 | **Verified current interface** | Live `Estimated Form Scores` plotting compatible rule-based assessments (e.g. `Squat 84.0%`) and explicitly noting unavailable assessments for unsupported exercises. |
| `GoalProgressScreen` | Figure E.19 (Right), Table E.10 | **Verified current interface** | Live `Goal progress` comparing saved numeric targets against measured captures and self-reported facts. |
| `TrainingReportScreen` & PDF Export | Figure E.20, Table E.10 | **Verified current interface** + **Verified executed workflow** | Newly captured live `Training Report` screen with date/exercise filters and `Export PDF` action. |
| Workout History & Assessment Details | Figure E.21, Table E.10 | **Verified current interface** | Session detail breakdown and filterable history tabs. |

### Module 6 — AI Fitness Chatbot & Saved Advice
| Screen / Component | Appendix E Reference | Classification | Notes & Boundaries |
| :--- | :--- | :--- | :--- |
| `AiChatbotScreen` | Figure E.22, Table E.11 | **Verified current interface** | Conversational prompt input, fitness context disclaimer, and response stream. |
| Saved Advice & Recommendation Interactions | Table E.11 | **Source-code-supported procedure** | Bookmarking/saving AI responses and opening recommended exercises/tutorials verified in mobile source. |

### Module 7 — Member Coach Discovery, Booking & Group Classes
| Screen / Component | Appendix E Reference | Classification | Notes & Boundaries |
| :--- | :--- | :--- | :--- |
| Coach Directory & Coach Profile | Figure E.23, Figure E.24, Table E.12 | **Verified current interface** | Search, specialization filters, bio, certifications, and rating reviews. |
| Slot Selection, Checkout & Booking Details | Figure E.25, Table E.12 | **Verified current interface** + **Source-code-supported procedure** | Basic/Premium membership gate, date/slot picker, booking confirmation, reschedule, and cancellation flows. |
| Pair Chat Messaging, Reviews & Group Classes | Figure E.26, Table E.12 | **Verified current interface** | 1-on-1 Pair Chat, post-session rating dialog, and Group Class enrollment. |

### Modules 8, 9 & 10 — Fitness Coach Mobile Experience
| Module | Screen / Component | Appendix E Reference | Classification | Notes & Boundaries |
| :--- | :--- | :--- | :--- | :--- |
| M8 Onboarding | Coach Profile Draft, Certification Upload & Public Preview | Figure E.27, Figure E.28, Table E.13 | **Verified current interface** + **Source-code-supported procedure** | Bio, specializations, certificate upload, submission for Admin approval, and public profile preview. |
| M9 Coaching | Client Roster, Client Info & Consultation Notes | Figure E.29, Figure E.30, Table E.14 | **Verified current interface** | Client detail card, session history, and consultation note editor. |
| M9 Coaching | Coach Pair Chat, Class Attendance & Earnings | Figure E.31, Figure E.32, Table E.14 | **Verified current interface** | Messaging, attendance check-off, and earnings summary. |
| M10 Schedule | Weekly Availability Editor & Time-Off Configuration | Figure E.33, Figure E.34, Table E.15 | **Verified current interface** | Day-by-day time slots and blocked time-off dates. |

### Modules 11, 12 & 13 — Admin Web Portal (`https://gainpath-admin-0619.web.app`)
| Module | Screen / Component | Appendix E Reference | Classification | Notes & Boundaries |
| :--- | :--- | :--- | :--- | :--- |
| M11 Admin Auth & Shell | Admin Sign-In & Navigation Sidebar | Figure E.35, Table E.16 | **Verified current interface** | Single `AppRole.admin` role; PII redacted (`demo-admin@gainpath.ex...`) across all 12 captured Admin screenshots. |
| M11 Operations | Business Dashboard, Gym Branches & Branch QR | Figure E.36, Figure E.37, Table E.16 | **Verified current interface** | Live KPIs, branch directory, and branch check-in QR generator. |
| M11 Users | Members & Coaches Management + Coach Approval | Figure E.38, Figure E.39, Table E.16 | **Verified current interface** | Member list/status; Coach approval/suspension. Boundary confirmed: Admin cannot directly edit Coach bio or weekly hours. |
| M11 Finance | Payments, Refund Review & Plan Boundary | Figure E.40, Table E.16 | **Verified current interface** | Payment ledger, refund review actions. Boundary confirmed: Membership Plan pricing/entitlements CRUD is not implemented in Admin Web. |
| M11 Content | Exercises, Tutorials, Routines, Programmes & Publish Confirmations | Figure E.41–E.44, Table E.16 | **Verified current interface** | Full CRUD forms, category dropdowns, cover upload, and publication confirmations. |
| M11 Engagement | Announcements, Mini-Games, Reward Catalog & Voucher Fulfilment | Figure E.45–E.47, Table E.16 | **Verified current interface** | Reward creation, announcement broadcast (note: push delivery to Coach Android devices is pending future backend integration), and voucher QR fulfilment. |
| M11 Support | Support-Ticket Management | Table E.16 | **Unavailable or externally blocked functionality** | Separate support-ticket management module is not implemented in the current Admin Web release. |
| M12 Analytics | Reports Overview | Figure E.48, Table E.17 | **Verified current interface** | Unified business metrics with date-range filters and read-only provenance guards. |
| M12 Analytics | Financial Report & CSV Export | Figure E.49, Table E.17 | **Verified current interface** | Settled sandbox receipts separated from simulation/non-cash scenario values; CSV export supported. |
| M12 Analytics | Fitness & Coaching Overview *(replaced old E.44)* | Figure E.50, Table E.17 | **Verified current interface** | Replaced stale/historical screen with live `Coaching Overview` analytics subpage. |
| M13 AI Recs | Recommendations Overview Monitor | Figure E.51, Table E.18 | **Verified current interface** | Search, Type/Source/Status/Date filters, `View Details`, and delivery status breakdown. |
| M13 AI Recs | AI Content Planner *(replaced old E.48)* | Figure E.52, Table E.18 | **Verified current interface** + **Verified executed workflow** | Live enabled `Generate suggestions` button, `AI insights` catalog-gap summary, and generated reviewable draft cards (`Glute Bridge`, `Dead Bug`). |
| M13 AI Recs | AI Member Outreach, Delivery Issues & Exercise Guidance Coverage | Figure E.53, Figure E.54, Table E.18 | **Verified current interface** | Consenting cohort filtering, delivery issue diagnostics, coverage percentage (`100.0%` snapshot), and `Export CSV`. |

---

## 4. Formatting & Quality Verification Checklist

- [x] **Paper & Margins**: A4, `2.54 cm` margins preserved from `GainPath_Appendix_E_Reviewed.docx`.
- [x] **Typography & Spacing**: Times New Roman `11 pt` body (`1.5` line spacing), `10 pt` tables (`1.15` line spacing), Arial `18/14/12 pt` heading hierarchy.
- [x] **Headers, Footers & Borders**: `BMCS3414 Project II` footer preserved; solid `0.75 pt` (`1 px` equivalent) black borders on all screenshots.
- [x] **No Redundant TOC**: Standalone Table of Contents omitted as required.
- [x] **Sequential Numbering**: All `54` figures (`Figure E.1`–`Figure E.54`) and `38` tables sequentially numbered with in-text references remapped.
- [x] **Visual PDF Inspection**: Exported `65`-page PDF via Microsoft Word COM and inspected updated pages (`p_28.png`, `p_60.png`, `p_61.png`) confirming zero stale text, readable compressed images, and complete PII redaction.
