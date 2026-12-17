import 'dart:async';
import '../../infrastructure/pose/workout_baseline.dart';
import 'dart:math';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gainpath_domain/gainpath_domain.dart'
    show AppRole, SessionScope;
import 'package:gainpath_identity/gainpath_identity.dart';
import '../../features/workout/application/real_squat_session_controller.dart';
import '../../features/workout/application/guided_workout_progress.dart';
import '../../features/workout/domain/routine_workout_context.dart';
import '../../features/workout/domain/workout_audio_port.dart';
import '../../features/workout/data/published_routine.dart';
import '../../features/workout/data/workout_session_repository.dart';
import '../../features/workout/domain/real_workout_contract.dart';
import '../../features/workout/data/real_workout_outbox_repository.dart';
import '../../infrastructure/firebase/firebase_real_workout_gateway.dart';
import '../di/real_workout_sync_store_factory.dart';
import 'squat_result_sync.dart';
import 'workout_cloud_save_status.dart';
import '../../features/workout/presentation/member/live_workout_screen.dart';
import '../../features/workout/presentation/member/workout_result_screen.dart';
import '../../infrastructure/audio/android_workout_audio.dart';
import '../../infrastructure/firebase/firebase_member_preferences_repository.dart';
import '../../infrastructure/pose/android_pose_camera.dart';
import '../../infrastructure/pose/blazepose_detector.dart';
import '../../infrastructure/pose/blazepose_contract.dart';
import '../../infrastructure/pose/real_squat_performance.dart';
import '../../infrastructure/local/workout_preferences_factory.dart';
import '../di/workout_store_factory.dart';
import 'pose_preview_route.dart';

/// Measured development squat. Server opt-in is optional and precedes capture.
class RealSquatRoute extends StatefulWidget {
  const RealSquatRoute(
      {super.key,
      required this.routineId,
      required this.exercise,
      required this.scope,
      required this.consented,
      this.consentCurrent,
      required this.setupConfirmed,
      this.requestServerUpload = false,
      this.sessionId,
      this.returnToRoutine = false,
      this.routineContext,
      this.storeFactory = createWorkoutStore});
  final RoutineWorkoutContext? routineContext;
  final String routineId;
  final PublishedRoutineExercise exercise;
  final SessionScope scope;
  final bool consented, setupConfirmed;
  final bool Function()? consentCurrent;
  final bool requestServerUpload;
  final String? sessionId;
  final bool returnToRoutine;
  final Future<WorkoutSessionStore> Function(SessionScope) storeFactory;
  @override
  State<RealSquatRoute> createState() => _RealSquatRouteState();
}

class _RealSquatRouteState extends State<RealSquatRoute>
    with WidgetsBindingObserver {
  final _clock = Stopwatch()..start();
  late final _baseline = createWorkoutBaseline(
      WorkoutBaselineExercise.squat, () => _clock.elapsedMicroseconds);
  late final _baselineTrace =
      baselineAudioTrace(_baseline, () => _clock.elapsedMicroseconds);
  WorkoutBaselineBinding? _baselineBinding;
  RealSquatSessionController? _session;
  AndroidPoseCamera? _camera;
  WorkoutSessionRepository? _repository;
  WorkoutVoicePreferences? _voicePreferences;
  RealWorkoutOutboxRepository? _outbox;
  WorkoutConsentAcknowledgement? _acknowledgement;
  String? _uploadNotice;
  StreamSubscription<AuthState>? _authSubscription;
  bool _opening = false;
  bool _foreground = true;
  String? _error;
  RealSquatPerformance? _performance;
  Timer? _metrics;
  @override
  void initState() {
    super.initState();
    _baseline?.report(force: true);
    if (realSquatPerformanceEnabled) {
      _performance =
          RealSquatPerformance(clockMicros: () => _clock.elapsedMicroseconds);
    }
    _foreground = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_opening && _session == null && _error == null) unawaited(_open());
  }

  Future<void> _open() async {
    _opening = true;
    final auth = context.read<AuthBloc>();
    bool authorized() =>
        (widget.consentCurrent?.call() ?? true) &&
        auth.state.session?.scope == widget.scope &&
        AuthRolePolicy.canEnter(auth.state, allowed: const {AppRole.member});
    try {
      final binding = DevelopmentSquatBinding.resolve(
          organizationId: widget.scope.organizationId,
          exerciseId: widget.exercise.exerciseId,
          sets: widget.exercise.sets,
          reps: widget.exercise.repetitionTarget.repetitions);
      if (!authorized() ||
          !widget.consented ||
          !widget.setupConfirmed ||
          binding == null) {
        throw StateError(
            'This session requires a supported squat, active member account and camera setup consent.');
      }
      final store = await widget.storeFactory(widget.scope);
      if (!mounted || !authorized()) return;
      try {
        _voicePreferences = await createWorkoutVoicePreferences(widget.scope);
      } catch (_) {
        /* Session audio still works without local preference storage. */
      }
      if (!mounted || !authorized()) return;
      if (widget.requestServerUpload) {
        try {
          final syncStore = await createRealWorkoutSyncStore(widget.scope);
          if (!mounted || !authorized()) return;
          _outbox = RealWorkoutOutboxRepository(
              scope: widget.scope,
              activeScope: () => authorized() ? widget.scope : null,
              store: syncStore,
              gateway: FirebaseRealWorkoutGateway(scope: widget.scope),
              newRequestId: newWorkoutRequestId);
          _acknowledgement = await _outbox!.acknowledgeConsent();
        } catch (_) {/* No server grant: still permitted local capture. */}
        if (!mounted || !authorized()) return;
        _uploadNotice = _acknowledgement == null
            ? 'Upload consent could not be confirmed. This session will stay local.'
            : 'Upload consent is recorded. Model acceptance remains disabled pending physical validation.';
      }
      _repository = WorkoutSessionRepository(
          scope: widget.scope,
          store: store,
          uploadGateway: UnavailableWorkoutUploadGateway(),
          activeScope: () => authorized() ? widget.scope : null);
      _camera = AndroidPoseCamera(
          clockMicros: () => _clock.elapsedMicroseconds, baseline: _baseline);
      final random = Random.secure();
      final id = widget.sessionId ??
          List.generate(16,
                  (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
              .join();
      if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(id)) {
        throw StateError('Invalid capture identity');
      }
      if (_acknowledgement != null) {
        try {
          if (!await _outbox!.prepareCapture(id, _acknowledgement!)) {
            _acknowledgement = null;
          }
        } catch (_) {
          _acknowledgement = null;
        }
        if (_acknowledgement == null) {
          _uploadNotice =
              'Upload opt-in could not be saved. This session will stay local.';
        }
        if (!mounted || !authorized()) return;
      }
      final c = RealSquatSessionController(
          scope: widget.scope,
          activeScope: () => authorized() ? widget.scope : null,
          camera: _camera!,
          detectorFactory: () => BlazePoseDetector.create(baseline: _baseline),
          audioPort:
              AndroidWorkoutAudio(trace: _baselineTrace, baseline: _baseline),
          repository: _repository!,
          clockMicros: () => _clock.elapsedMicroseconds,
          sessionId: id,
          exerciseId: widget.exercise.exerciseId,
          publishedRoutineId: widget.routineId,
          detectorId: 'blazepose-tflite',
          detectorVersion: BlazePoseModelContract.version,
          performance: _performance,
          guidance: GuidedWorkoutProgress(
              sets: widget.exercise.sets,
              repetitions: widget.exercise.repetitionTarget.repetitions,
              restSeconds: widget.exercise.restSeconds),
          saveVoiceMode: (mode) async {
            final preferences = _voicePreferences;
            if (preferences == null) {
              throw StateError('Local preferences unavailable');
            }
            await preferences.write(mode);
          },
          onSaved: _outbox == null
              ? null
              : (summary) async {
                  await _outbox!.enqueueFromIntent(summary);
                });
      _session = c;
      if (_baseline != null && _baselineTrace != null) {
        _baselineBinding = WorkoutBaselineBinding(
            session: c,
            baseline: _baseline,
            audio: c.processing.audio,
            trace: _baselineTrace);
      }
      if (_performance != null) {
        _metrics ??= Timer.periodic(const Duration(seconds: 5), (_) {
          final current = _session;
          if (current != null &&
              !current.processing.isClosed &&
              current.preview.phase.name == 'tracking') {
            debugPrint(
                'REAL_SQUAT_PERFORMANCE ${jsonEncode(_performance!.snapshot(current.preview.diagnostics))}');
          }
        });
      }
      _authSubscription = auth.stream.listen((_) => c.accountChanged());
      setState(() {});
      await c.start(
          consented: true, setupConfirmed: true, foreground: _foreground);
      unawaited(_preferences(c));
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Could not open the local squat session. Check your account and retry.');
      }
    } finally {
      _opening = false;
    }
  }

  Future<void> _preferences(RealSquatSessionController c) async {
    try {
      final localMode = await _voicePreferences?.read();
      if (localMode != null) {
        c.applySavedVoiceMode(localMode);
        return;
      }
      final preferences =
          await FirebaseMemberPreferencesRepository(scope: widget.scope).load();
      c.applyPreferences(preferences);
    } catch (_) {
      /* Voice remains off unless explicitly enabled for this session. */
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    unawaited(_session?.setForeground(_foreground));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _metrics?.cancel();
    _performance?.pause();
    unawaited(_authSubscription?.cancel());
    _baselineBinding?.dispose();
    _session?.dispose();
    _repository?.dispose();
    _outbox?.dispose();
    _clock.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Scaffold(
          appBar: AppBar(title: const Text('Squat session')),
          body: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_error!),
            FilledButton(
                onPressed: () {
                  setState(() => _error = null);
                  unawaited(_open());
                },
                child: const Text('Retry'))
          ])));
    }
    if (_session == null) {
      return Scaffold(
          appBar: AppBar(title: const Text('Opening squat session')),
          body: const Center(child: CircularProgressIndicator()));
    }
    final auth = context.read<AuthBloc>();
    return LiveWorkoutScreen(
        realSession: _session,
        exerciseName: widget.exercise.name,
        targetRepetitions: widget.exercise.repetitionTarget.repetitions,
        routineContext: widget.routineContext,
        resultBuilder: (summary) => ScopedSquatResult(
            summary: summary,
            offerCheckIn: true,
            returnToRoutine: widget.returnToRoutine,
            auth: auth,
            syncEnabled: true,
            acknowledgement: _acknowledgement),
        uploadNotice: _performance == null
            ? _uploadNotice
            : '${realSquatRefinedPreviewEnabled ? 'Direct skeleton test (may shake). ' : ''}Timing measurement build. ${_uploadNotice ?? 'Results stay local unless upload is explicitly enabled.'}',
        cameraViewport:
            PoseCameraViewport(camera: _camera!, session: _session!.preview));
  }
}

/// Result routes remain guarded after the camera route has been disposed.
class ScopedSquatResult extends StatelessWidget {
  const ScopedSquatResult(
      {super.key,
      required this.summary,
      required this.auth,
      this.syncEnabled = false,
      this.offerCheckIn = false,
      this.returnToRoutine = false,
      this.acknowledgement});
  final WorkoutSessionSummary summary;
  final AuthBloc auth;
  final bool syncEnabled;
  final bool offerCheckIn;
  final bool returnToRoutine;
  final WorkoutConsentAcknowledgement? acknowledgement;
  @override
  Widget build(BuildContext context) => BlocBuilder<AuthBloc, AuthState>(
      bloc: auth,
      builder: (context, state) => state.session?.scope == summary.scope &&
              AuthRolePolicy.canEnter(state, allowed: const {AppRole.member})
          ? syncEnabled
              ? SquatResultSync(
                  summary: summary,
                  offerCheckIn: offerCheckIn,
                  auth: auth,
                  returnToRoutine: returnToRoutine,
                  acknowledgement: acknowledgement)
              : WorkoutResultScreen.measured(
                  summary: summary,
                  offerCheckIn: offerCheckIn && !returnToRoutine,
                  saveStatus: WorkoutCloudSaveStatus.session(summary),
                  onContinue:
                      returnToRoutine ? () => Navigator.pop(context) : null,
                  continueLabel:
                      returnToRoutine ? 'Continue routine' : 'Back to home')
          : const Scaffold(
              body: Center(
                  child: Text('Sign in to view this account’s result.'))));
}
