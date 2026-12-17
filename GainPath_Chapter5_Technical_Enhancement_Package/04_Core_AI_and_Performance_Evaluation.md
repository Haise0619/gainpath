# 04 — Core AI and Performance Evaluation

This document consolidates the verified mathematical foundations, computational complexity analyses, host scalar-analysis benchmarks (executed 10 Dec 2026), and retained physical device / cloud AI evaluations.

---

## 1. Real-Time Pose Estimation Performance

### Historical Paired Physical Phone Comparison (Retained Baseline — 6 October 2026)
Recorded on a physical Xiaomi handset under the 250 ms freshness contract (`Table 5.145` / `Figure 5.13` in original Chapter 5):

| Metric | CPU Control | OpenCL GPU Candidate | Relative Change |
| --- | ---: | ---: | --- |
| Delivered Drawable FPS | 9.55 FPS | 17.00 FPS | **+78.0%** throughput |
| Nonempty Delivered Frame Count | 382 | 680 | +78.0% |
| Native Landmark Invocation Mean | 70.02 ms | 12.59 ms | **−82.0%** latency |
| Worker Computation Mean | 102.72 ms | 56.25 ms | −45.2% latency |
| Callback $\rightarrow$ UI Mean | 122.97 ms | 77.42 ms | −37.0% latency |
| Callback $\rightarrow$ First CPU Paint Mean | 135.84 ms | 90.61 ms | −33.3% latency |
| Nonempty Overlay Expiry Events | 15 | 0 | **−100%** expirations |

Numerical parity across 12 matched landmark tensor pairs confirmed a maximum refined XY difference of **0.0008765 px** and a maximum world-coordinate difference of **0.000005442 m**, with zero acceptance flips.

### Current-Build Host Scalar-Analysis Benchmark (Executed 10 December 2026)
To isolate the computational cost of the biomechanical analyzers (`gainpath_pose`) from camera/TFLite inference, the three workspace benchmark harnesses (`tool/benchmark_*.dart`) were executed on the current build (`f81fb2d5`) after 50 warm-up cycles (`benchmark_results/*.json`):

| Analyzer Benchmark | Sampled Frames | Validated Reps | Median Cost ($\mu\text{s}$/frame) | p95 Cost ($\mu\text{s}$/frame) | Scope |
| --- | ---: | ---: | ---: | ---: | --- |
| `CalfRaiseAnalyzer` | 42,000 | 250 | **0.7 $\mu\text{s}$** | **0.8 $\mu\text{s}$** | Synthetic host CPU replay |
| `ShoulderPressAnalyzer` | 40,800 | 250 | **1.2 $\mu\text{s}$** | **2.3 $\mu\text{s}$** | Synthetic host CPU replay |
| `LateralRaiseAnalyzer` | 43,200 | 250 | **1.3 $\mu\text{s}$** | **2.6 $\mu\text{s}$** | Synthetic host CPU replay |

**Engineering Interpretation:** The pure-Dart geometric and temporal state machines consume approximately **1 $\mu\text{s}$ per frame** (0.001 ms), confirming that >99.9% of end-to-end frame latency resides in camera capture, TFLite inference, and UI rasterization rather than movement classification logic.

---

## 2. Algorithm Efficiency and Computational Complexity

| Mechanism | Time Complexity | Space Complexity | Engineering Impact |
| --- | --- | --- | --- |
| **Detector Refresh Cadence** (1 per 15 ROI frames) | $O(1)$ per frame | $O(1)$ ROI state | Reduces full-frame `224×224×3` detector invocations by **93.3%** ($14/15$) during steady tracking. Does not reduce total pipeline memory or Stage-2 landmark cost. |
| **`LatestPoseProcessor` Scheduler** | $O(1)$ enqueue/drop | $O(1)$ queue (max 2 frames) | Bounds pending queue to 1 active + 1 replaceable frame; prevents unbounded memory growth and latency drift. (Distinct from total camera/TFLite buffer memory.) |
| **Joint-Angle & One Euro Filter** | $O(J)$ where $J \le 33$ | $O(J)$ filter state | Constant-time per-frame vector dot products and exponential smoothing ($\sim 1\ \mu\text{s}$ measured on host). |
| **Equipment Matcher (`EquipmentMatcher`)** | $O(N \cdot T)$ | $O(T)$ token sets | Normalizes query and $N$ active catalog items with Jaccard token overlap ($T$ tokens/name). |
| **Transactional Booking & Rewards** | $O(S)$ where $S = 2$ slots | $O(S)$ lock docs | Bounded atomic Firestore transaction over 2 half-hour `slotLocks` and 1 member day-reservation document. |

---

## 3. Repetition Counting, Form Correction, and Voice Feedback

- **Deterministic Fixture & Unit Verification (10 Dec 2026):** All **407 / 407** tests in `packages/gainpath_pose` passed (`0` failed, `0` skipped), covering phase transitions, hysteresis, dwell thresholds, One Euro smoothing, 250 ms delivery timing, and interruption recovery across all 6 supported exercises (Squat, Curl, Calf Raise, Floor Push-Up, Shoulder Press, Lateral Raise) and both motion mini-games (`ReachTapEngine`, `MoveCatchEngine`).
- **Voice Feedback Assets & Timing:** Verified `apps/mobile/assets/audio/` contains **84 audio files** (`.ogg` + `.wav`, 1,594,133 bytes), including the 77-clip 24 kHz mono V1 coaching pack. Retained 15 Nov hardware probe measured `MediaPlayer.start` prepare latency at **12.69 ms median** (**31.26 ms max**, $n = 10$).
- **Physical Ground-Truth Trial Status:** Physical camera repetition MAE, RMSE, and human-labelled form Precision/Recall/F1 require a connected Android device and annotated video trials; exact step-by-step protocols are provided in `10_Manual_Physical_Testing_Checklist.md`.

---

## 4. Cloud AI Evaluation (Chatbot, Equipment Scanner, Recommendation Engine)

- **Fitness Assistant (Chatbot):** Retained optimization benchmark reduced provider round-trips from **2 to 1** and lowered mocked median response handling time from **39.55 ms to 25.56 ms** (**−35.4%**). Current-build `chatbot.test.ts` and `chatbot-callable.test.ts` passed (`65+` tests); 2 legacy booking-tool test files (`assistant-booking-callable.test.ts`, `assistant-booking-tools.test.ts`) failed because recent membership-capability enforcement (`requireMembershipCapability`) requires an active Basic/Premium membership in the test fixture.
- **Equipment Recognition:** `equipment-scanner.test.ts` and `equipment_scanner_test.dart` passed; physical photo top-1 accuracy requires the 20+10 photo protocol in `10_Manual_Physical_Testing_Checklist.md`.
- **Recommendation Engine (Module 13):**
  - Controlled Curl Tutorial live Gemini run (`gemini-3.5-flash-lite`): **629 ms** provider latency, **227 tokens**, **4,301 ms** backup-to-delivery, matching rule-based top choice.
  - Controlled Calf Raise fallback test: invalid Gemini permutation (`7,505 ms`) cleanly rejected and recovered via `rule_fallback` (`13,225 ms` delivery).
  - Historical Batch B/E ($n = 10$ eligible cases): Hybrid ranking achieved **P@1 = 1.000**, **P@3 = 0.9333**, **nDCG@3 = 0.9983** vs. rule baseline **0.800 / 0.9333 / 0.6693** (`33/33` valid targets).
