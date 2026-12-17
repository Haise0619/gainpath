# Manual Physical Testing and Measurement Checklist (Android Device)

**Purpose:** Step-by-step execution protocol for the remaining hardware-dependent experiments (`TC-5-19`, `TC-5-51`, `TC-5-62`, `TC-5-69`, `TC-5-74`, and current-build pose/counting/voice/equipment evaluations) on your physical Xiaomi Android handset.  
**Safety Policy:** Use **test/sandbox accounts only**. Never run uncontrolled production writes or real-money Xendit transactions.

---

## Pre-Flight Device Setup (Run Once)

1. Enable **Developer Options** and **USB Debugging** on the Xiaomi handset and connect via USB.
2. Verify ADB connection from `C:\Users\Ngzhe\StudioProjects\gainpath`:
   ```powershell
   $adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
   & $adb devices -l
   & $adb shell getprop ro.product.manufacturer
   & $adb shell getprop ro.product.model
   & $adb shell getprop ro.build.version.release
   & $adb shell getprop ro.board.platform
   & $adb shell cat /proc/meminfo | Select-Object -First 3
   ```
3. Record the exact model, Android version, SoC, and RAM in **Table M-0** below.
4. Install the diagnostic/debug APK if not already installed:
   ```powershell
   & $adb install -r build\app\outputs\flutter-apk\app-debug.apk
   ```
5. Start bounded logcat capture before each test block:
   ```powershell
   & $adb logcat -c
   & $adb logcat -v time flutter:V BlazePoseGpuPlugin:V WorkoutAudioPlugin:V *:S > GainPath_Chapter5_Technical_Enhancement_Package\raw_test_logs\device_run_logcat.txt
   ```

### Table M-0 — Device Hardware Specification Record
| Field | Recorded Value (`adb shell getprop`) |
|---|---|
| Manufacturer & Model | |
| Android Version & API Level | |
| SoC / Board Platform | |
| CPU ABI (`ro.product.cpu.abi`) | |
| Total RAM | |
| Installed APK Build & Signer | |

---

## Experiment 1 — Current-Build Pose Estimation Latency & CPU/GPU Throughput (`TC-5-62`, `TC-5-74`)
- **Navigation:** `Member Login` → `Workouts` → `AI Virtual Coach` → `Bodyweight Squat` (Right/Front View).
- **Preparation:** Place phone on a stable tripod 2.0–2.5 m away, full body visible, ambient indoor lighting (~300–500 lux). Perform 3 warm-up squats (discarded), then record 60 seconds of continuous tracking.
- **Metrics to Capture (from logcat / debug overlay):**
  - Inference backend (`OpenCL GPU` vs `CPU fallback`)
  - Camera resolution, captured FPS, processed FPS, delivered drawable FPS
  - Detector & landmark latencies (mean, p50, p95, max), callback-to-UI, callback-to-first-paint
  - Replaced pending frames, stale frames (>250 ms), overlay expiry events
- **Evidence:** Screenshot of active tracking + saved `logcat` file (`device_pose_benchmark.txt`).

---

## Experiment 2 — Six-Exercise Repetition Counting & Form Correction Pilot (`TC-5-62`)
Perform **2 independent runs of 10–15 repetitions** per exercise (include 10 clean reps + 3–5 deliberate partial/form-deviation reps per run). Manually count ground truth from a concurrent screen recording or second camera.

| Exercise | View Orientation | Intended Clean Reps | Intended Partial / Form Deviations | System Count (Full / Partial) | Detected Corrective Cues | MAE | Notes |
|---|---|---|---|---|---|---|---|
| 1. Bodyweight Squat | Front / 45° | 10 | 3 shallow + 2 trunk lean | / | | | |
| 2. Single-arm Dumbbell Curl | Side | 10 | 3 partial + 2 upper-arm drift | / | | | |
| 3. Standing Calf Raise | Side | 10 | 3 partial + 2 knee bend | / | | | |
| 4. Standard Floor Push-Up | Left & Right Side | 10 | 3 shallow + 2 hip sag | / | | | |
| 5. Dumbbell Shoulder Press | Front | 10 | 3 partial + 2 asymmetry | / | | | |
| 6. Standing Lateral Raise | Front | 10 | 3 partial + 2 asymmetry | / | | | |

---

## Experiment 3 — Voice Feedback Timing & Stale Cancellation (`TC-5-62`)
- **Navigation:** During `Bodyweight Squat` and `Standard Floor Push-Up`, trigger 10 corrective cues (e.g., shallow depth / trunk lean) and immediately exit the pose or reset to `READY`.
- **Expected:** `WorkoutAudioPlugin` logs `SpeechSession` start latency (ms), 6 s semantic cooldown suppression, and stale-cue cancellation without post-exit audio bleed.
- **Evidence:** Extract `WorkoutAudioPlugin` lines from `device_run_logcat.txt`.

---

## Experiment 4 — Physical PDF Export (`TC-5-19`)
- **Navigation:** `Workouts` → `History` → Select any completed session → Tap `Export PDF` (`WorkoutReportPlugin` Android Storage Access Framework).
- **Expected:** System SAF picker opens (`ACTION_CREATE_DOCUMENT`), writes non-empty valid PDF (`%PDF-1.x`), and opens cleanly in Android PDF viewer with session reps, form score, and timestamp.
- **Evidence:** Screenshot of exported PDF + file size in bytes.

---

## Experiment 5 — Camera Privacy & Lifecycle (`TC-5-69`)
- **Procedure:** Deny camera permission on first prompt → verify graceful denial banner without crash → grant permission → start workout → press Android Home button / lock screen → return to app.
- **Expected:** Camera stream stops on background (`onPause`), no frames uploaded to cloud, clean re-attachment on resume.

---

## Experiment 6 — Xendit Test Mode Checkout & Entitlement (`TC-5-51`)
- **Navigation:** `Member Profile` → `Membership` → Select upgrade tier → `Proceed to Payment` (Test Mode only).
- **Procedure:** Complete Xendit sandbox test payment (`PAID` simulated status) → return to app → verify updated membership tier & entitlement badge.
- **Evidence:** Screenshot of Xendit test receipt + updated Membership screen.

---

## Experiment 7 — Live Camera Equipment Recognition (`FR-M10-01`)
- **Procedure:** Capture or test 15–20 gym equipment items (dumbbells, barbell, kettlebell, bench, resistance band, yoga mat, pull-up bar, etc.) via `Home` → `Equipment Scanner`.
- **Template:** Record `Image ID | Expected Item | Gemini Prediction | EquipmentMatcher Catalog Match | Top-1 Correct (Y/N) | Catalog Correct (Y/N) | Latency (ms)`.
