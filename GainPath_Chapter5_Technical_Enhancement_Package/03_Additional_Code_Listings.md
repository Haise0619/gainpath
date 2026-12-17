# 03 — Additional Code Listings and Existing Listing Corrections

All code excerpts below are extracted verbatim from commit `f81fb2d5d48857c75cb5f1b8491086fc4bcceba6` (10 Dec 2026) and formatted in standard fenced code blocks for integration into Chapter 5.

---

## 1. New Full-Stack Code Listings (Recommended Additions)

### Proposed Listing 5.23 — Session-Revision Isolation in `AuthBloc`
- **Repository Path:** `packages/gainpath_identity/lib/src/auth_bloc.dart`
- **Symbol:** `AuthBloc._emitSession` (lines `201–221`)
- **Language:** Dart
- **Module / Requirement:** Module 1 (`FR-M01-01`, `NFR-8`)
- **Suggested Placement:** Section 5.1.2 (Clients and Backend)
- **Evidence:** `packages/gainpath_identity/test/auth_bloc_test.dart` (26/26 passed).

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
                : AuthStatus.signedIn));
  } on ArgumentError {
    emit(AuthState(role: state.role, message: 'Invalid account scope.'));
  }
}
```
**Technical Explanation:** Incrementing `_revision` and emitting `sessionRevision` forces downstream `BlocBuilder` and repository-scoped widgets to discard cached state whenever an account signs out, switches roles, or enters `pendingDeletion`, preventing cross-account data leakage.

---

### Proposed Listing 5.24 — Request Coalescing and Stale-Response Rejection in `AdminReportingCubit`
- **Repository Path:** `apps/admin_web/lib/features/analytics/application/admin_reporting_cubit.dart`
- **Symbol:** `AdminReportingCubit.load` & `_load` (lines `53–95`)
- **Language:** Dart
- **Module / Requirement:** Module 12 (`FR-M12-01`, `NFR-3`)
- **Suggested Placement:** Section 5.1.3 (Module 12 — Admin Dashboard and Reporting)
- **Evidence:** `apps/admin_web/test/admin_read_latency_test.dart` (8/8 passed).

```dart
Future<void> load([AdminReportQuery? targetQuery]) {
  if (isClosed) return Future<void>.value();
  final query = targetQuery ?? state.query;
  if (_pendingQuery == query && _pendingLoad != null) return _pendingLoad!;
  _pendingQuery = query;
  late final Future<void> request;
  request = _load(query).whenComplete(() {
    if (identical(_pendingLoad, request)) {
      _pendingLoad = null;
      _pendingQuery = null;
    }
  });
  _pendingLoad = request;
  return request;
}

Future<void> _load(AdminReportQuery query) async {
  if (isClosed) return;
  final currentGen = ++_generation;
  final retained = query == state.query &&
          (gateway is! AdminReportingSessionGuard ||
              (gateway as AdminReportingSessionGuard).canRetainSnapshot)
      ? state.snapshot
      : null;
  emit(AdminReportingState(query: query, snapshot: retained, isLoading: true));
  try {
    final result = await gateway.load(query);
    if (isClosed || _generation != currentGen) return;
    if (gateway is AdminReportingSessionGuard &&
        !(gateway as AdminReportingSessionGuard).canRetainSnapshot) {
      throw StateError('Reporting account changed');
    }
    if (result.query != query) {
      throw const FormatException('Reporting query mismatch');
    }
    emit(AdminReportingState(query: query, snapshot: result));
  } catch (error) {
    if (isClosed || _generation != currentGen) return;
    // Error handling omitted for brevity; clears snapshot on session/format error.
  }
}
```
**Technical Explanation:** Identical concurrent queries share `_pendingLoad` to eliminate duplicate Firestore reads, while `_generation` discards out-of-order responses when the administrator rapidly changes date or branch filters.

---

### Proposed Listing 5.25 — Native Android OpenCL GPU Session Initialisation (`BlazePoseGpuPlugin`)
- **Repository Path:** `apps/mobile/android/app/src/main/java/com/zyang/gainpath/BlazePoseGpuPlugin.java`
- **Symbol:** `BlazePoseGpuPlugin.Session.create` (lines `91–120`)
- **Language:** Java
- **Module / Requirement:** Core AI (`FR-M02-01`, `NFR-1`, `NFR-15`)
- **Suggested Placement:** Section 5.1.4 (Real-Time Human Pose Estimation Pipeline)
- **Evidence:** `packages/gainpath_pose/test/blazepose_gpu_test.dart`, paired Xiaomi OpenCL benchmark (`Table 5.145`).

```java
Object create(List<String> paths) {
    if (paths == null || paths.size() != 2) throw new IllegalArgumentException("Two verified model paths required");
    thread = android.os.Process.myTid();
    long start = SystemClock.elapsedRealtimeNanos();
    List<Object> inventory = new ArrayList<>();
    for (int m = 0; m < 2; m++) {
        GpuDelegateFactory.Options gpu = new GpuDelegateFactory.Options()
            .setPrecisionLossAllowed(false)
            .setForceBackend(GpuDelegateFactory.Options.GpuBackend.OPENCL);
        delegates[m] = new GpuDelegate(gpu);
        models[m] = new Interpreter(new File(paths.get(m)), new Interpreter.Options()
            .setNumThreads(2).setUseXNNPACK(false).addDelegate(delegates[m]));
        models[m].allocateTensors();
        List<Object> in = new ArrayList<>(), out = new ArrayList<>();
        for (int n = 0; n < models[m].getInputTensorCount(); n++) in.add(spec(models[m].getInputTensor(n)));
        for (int n = 0; n < models[m].getOutputTensorCount(); n++) out.add(spec(models[m].getOutputTensor(n)));
        Map<String,Object> contract = new HashMap<>(); contract.put("inputs", in); contract.put("outputs", out);
        inventory.add(contract);
        inputs[m] = buffer(models[m].getInputTensor(0).numBytes());
        outputs[m] = new LinkedHashMap<>();
        for (int n : (m == 0 ? new int[]{0,1} : new int[]{0,1,3,4}))
            outputs[m].put(n, buffer(models[m].getOutputTensor(n).numBytes()));
    }
    Map<String,Object> info = new HashMap<>();
    info.put("models", inventory); info.put("ownerThread", thread);
    info.put("backend", "opencl_required");
    info.put("initializationMicros", (SystemClock.elapsedRealtimeNanos()-start)/1000);
    return info;
}
```
**Technical Explanation:** Enforces `GpuBackend.OPENCL` with FP32 precision (`setPrecisionLossAllowed(false)`), binds both interpreters to a single native owner thread, pre-allocates direct `ByteBuffer`s, and exports tensor contracts to Dart for verification before inference starts.

---

### Proposed Listing 5.26 — Bounded Latest-Frame Scheduler (`LatestPoseProcessor`)
- **Repository Path:** `packages/gainpath_pose/lib/src/pose/pose_stream.dart`
- **Symbol:** `LatestPoseProcessor.add` & `_run` (lines `110–162`)
- **Language:** Dart
- **Module / Requirement:** Core AI (`FR-M02-01`, `NFR-1`, `NFR-12`)
- **Suggested Placement:** Section 5.1.4 (Real-Time Human Pose Estimation Pipeline)
- **Evidence:** `packages/gainpath_pose/test/pose_failure_recovery_test.dart` (8/8 passed).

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
        try {
          final result = await process(value);
          processedFrames++;
          if (generation == _generation && !_disposed && !_suspended) {
            if (clockMicros() - time <= maxAgeMicros) {
              _lastDelivered = time;
              onResult(result);
            } else {
              staleFrames++;
              onDiscard?.call(value, 'stale_result');
            }
          } else {
            onDiscard?.call(value, 'generation_invalidated_result');
          }
        } catch (error, stack) {
          if (generation == _generation && !_disposed && !_suspended) {
            onError(error, stack);
          }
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
**Technical Explanation:** Caps queued frames to $O(1)$ (1 active + 1 replaceable pending), rejecting frames older than `maxAgeMicros` (`250,000 µs`) both before and after asynchronous inference, and invalidating stale callbacks on `suspend()` via `_generation`.

---

### Proposed Listing 5.27 — Native Android Audio Start Deadlines & TTS Fallback (`WorkoutAudioPlugin`)
- **Repository Path:** `apps/mobile/android/app/src/main/java/com/zyang/gainpath/WorkoutAudioPlugin.java`
- **Symbol:** `SpeechSession.playAsset` (lines `375–400`)
- **Language:** Java
- **Module / Requirement:** Module 2 (`FR-M02-03`, `NFR-12`)
- **Suggested Placement:** Section 5.1.4 (Real-Time Voice Feedback Mechanism)
- **Evidence:** `apps/mobile/test/floor_push_up_voice_feedback_test.dart`, Nov 15 hardware probe (12.69 ms median prepare-to-start).

```java
void playAsset(String asset, String fallback, String utteranceId) {
    try (AssetFileDescriptor file = context.getAssets().openFd(
            flutterAssets.getAssetFilePathByName(asset))) {
        final MediaPlayer media = new MediaPlayer();
        player = media;
        media.setAudioAttributes(attributes);
        media.setDataSource(file.getFileDescriptor(), file.getStartOffset(), file.getLength());
        media.setOnPreparedListener(value -> {
            if (!epoch.isActive(utteranceId) || player != value) return;
            long at = SystemClock.elapsedRealtimeNanos() / 1000;
            if (!foreground || !startDeadline.start(at)) { stop(epoch.generation()); return; }
            if (startTimeout != null) main.removeCallbacks(startTimeout);
            try { value.start(); trace("playback_start", at); }
            catch (RuntimeException error) { completePlayback(utteranceId, "unavailable"); }
        });
        media.setOnCompletionListener(value -> completePlayback(utteranceId, "completed"));
        media.setOnErrorListener((value, what, extra) -> {
            if (epoch.isActive(utteranceId) && player == value) {
                releasePlayer();
                if (startDeadline.canFallback(SystemClock.elapsedRealtimeNanos() / 1000)) {
                    playTts(fallback, utteranceId);
                } else { completePlayback(utteranceId, "unavailable"); }
            }
            return true;
        });
        trace("native_asset_request", SystemClock.elapsedRealtimeNanos() / 1000);
        media.prepareAsync();
    } catch (IOException | RuntimeException error) {
        releasePlayer();
        if (startDeadline.canFallback(SystemClock.elapsedRealtimeNanos() / 1000)) {
            playTts(fallback, utteranceId);
        } else { completePlayback(utteranceId, "unavailable"); }
    }
}
```
**Technical Explanation:** Enforces `AudioStartDeadline` inside `onPrepared` so expired cues are aborted rather than spoken late, and falls back to offline `TextToSpeech` only when the remaining deadline budget permits.

---

### Proposed Listing 5.28 — Native Android SAF PDF Export Guard (`WorkoutReportPlugin`)
- **Repository Path:** `apps/mobile/android/app/src/main/kotlin/com/zyang/gainpath/WorkoutReportPlugin.kt`
- **Symbol:** `WorkoutReportPlugin.onMethodCall` (`save` branch, lines `43–64`)
- **Language:** Kotlin
- **Module / Requirement:** Module 5 (`FR-M05-03`)
- **Suggested Placement:** Section 5.1.3 (Module 5 — Report and Analytics)

```kotlin
"save" -> {
    val data = call.arguments as? Map<*, *>
    val lines = data?.get("lines") as? List<*>
    val reps = data?.get("repTrend") as? List<*>
    val forms = data?.get("formTrends") as? List<*>
    if (activity == null || pending != null || lines == null || reps == null || forms == null ||
        lines.isEmpty() || lines.size > 100000 || lines.any { it !is String || it.length > 2000 } ||
        reps.size > 30000 || forms.size > 10000) {
        result.error("invalid-report", "Report cannot be saved right now.", null)
    } else {
        savedUri = null; pending = result; payload = data
        try {
            val requestCode = guard.begin().requestCode
            activity!!.startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE); type = "application/pdf"
                val layout = data?.get("layout") as? Map<*, *>
                val kind = if (layout?.get("title") == "Coach earnings statement") "coach-statement" else "workout-report"
                putExtra(Intent.EXTRA_TITLE, "GainPath-$kind-${System.currentTimeMillis()}.pdf")
            }, requestCode)
        } catch (_: Exception) { fail("Unable to open the save dialog.") }
    }
}
```
**Technical Explanation:** Validates line/series bounds before launching Android's Storage Access Framework (`ACTION_CREATE_DOCUMENT`) and binds the request to `WorkoutReportExportGuard` so an account switch cannot apply an old picker URI to a new session.

---

### Proposed Listing 5.29 — Group Class Transactional Authorization & Schedule Filtering (`groupClasses`)
- **Repository Path:** `functions/src/modules/group-classes/group-classes.ts`
- **Symbol:** `groupClassesCommand` handler excerpt (lines `149–171`)
- **Language:** TypeScript
- **Module / Requirement:** Cross-module Group Classes (`FR-EXT-02`)
- **Suggested Placement:** Section 5.1.3 (Additional Functionality Across Modules)

```typescript
const id = requiredIdentifier(input.id, 'classId'), path = classPath(id);
const prior = await tx.get(path);
if (!prior && action !== 'save') throw new DomainError('not-found', 'Class unavailable.');
if (!admin && prior?.state === 'Draft') throw denied();
if (coach && prior?.coachId !== uid) throw denied();
const participantsPath = path + '/participants';
if (action === 'detail') {
  const registration = (admin || coach) ? null : await tx.get(participantsPath + '/' + uid);
  const participants = (admin || coach) ? await tx.list(participantsPath) : [];
  const eligible = (admin || coach) || await canJoinClass(tx, auth, org, prior!);
  return { item: { ...projection(id, prior!, now), registration, eligible },
    participants: participants.map(item => ({ memberId: item.id, ...item.data })), serverNowMillis: now };
}

const requestId = requiredIdentifier(input.requestId, 'requestId');
const receipt = root + '/groupClassCommands/' + keyOf(uid, requestId);
const fingerprint = keyOf(input);
const seen = await tx.get(receipt);
if (seen) {
  if (seen.fingerprint !== fingerprint) throw invalid('This request ID already belongs to another action.');
  return { saved: true, id };
}
```
**Technical Explanation:** Enforces draft visibility, coach assignment, membership eligibility (`canJoinClass`), and request-fingerprint idempotency within a single Firestore transaction.

---

### Proposed Listing 5.30 — Firestore Composite Index Definitions (`firestore.indexes.json`)
- **Repository Path:** `firebase/firestore.indexes.json`
- **Symbol:** `indexes[0..1]` (lines `1–34`)
- **Language:** JSON
- **Module / Requirement:** System Architecture & Database (`NFR-2`, `NFR-10`)
- **Suggested Placement:** Section 5.1.2 (Storage and Integration)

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

---

## 2. Sanitized API Request / Response Contracts (Synthetic Examples Conforming to Schema)

### Contract 1: `createBookingHold`
```json
// Request (synthetic)
{
  "organizationId": "org_example_01",
  "branchId": "branch_kl_01",
  "coachId": "coach_01",
  "memberId": "member_01",
  "startAtMillis": 1790906400000,
  "durationMinutes": 60,
  "requestId": "req_hold_20261210_001"
}
// Response (synthetic)
{
  "schemaVersion": 1,
  "bookingId": "bkg_example_001",
  "requestId": "req_hold_20261210_001",
  "status": "pending_hold",
  "holdExpiresAtMillis": 1790905500000
}
```

### Contract 2: `identifyEquipmentCommand`
```json
// Request (synthetic)
{
  "organizationId": "org_example_01",
  "mimeType": "image/jpeg",
  "imageBase64": "<base64-encoded-jpeg-bytes>"
}
// Response (synthetic)
{
  "isGymEquipment": true,
  "name": "Power Rack",
  "aliases": ["Squat Rack", "Squat Cage"],
  "category": "Strength",
  "confidence": 0.85
}
```
