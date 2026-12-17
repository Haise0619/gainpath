import 'weight_tracking_sections.dart';
import '../../domain/weight_history_report.dart';
import 'package:flutter/material.dart';
import 'package:gainpath_domain/gainpath_domain.dart';
import 'package:gainpath_identity/gainpath_identity.dart';
import '../../../../infrastructure/firebase/member_profile_repositories.dart';
import 'package:syncfusion_flutter_gauges/gauges.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gainpath_domain/analytics.dart';
import 'package:gainpath_domain/workout.dart';
import '../../application/member_measurements_repository.dart';
import '../../../../infrastructure/firebase/firebase_member_measurements.dart';
import '../../../workout/presentation/member/workout_check_in_card.dart';

/// New Progress sub-report on body composition: a weight trend line (the
/// natural chart shape for "one number over time") and a BMI range
/// gauge, whose coloured clinical bands are a shape none of the other
/// reports need.
class BodyMetricsScreen extends StatelessWidget {
  const BodyMetricsScreen(
      {super.key,
      this.live = false,
      this.weightKg,
      this.heightCm,
      this.historyEntries = const [],
      this.historyUnavailable = false,
      this.historyMore = false,
      this.loadingHistory = false,
      this.onLoadMore,
      this.onLoadAll,
      this.onRetryHistory,
      this.measurementEntry,
      this.weightTargets = const []});
  final bool live;
  final double? weightKg;
  final double? heightCm;
  final List<MemberMeasurement> historyEntries;
  final bool historyUnavailable, historyMore, loadingHistory;
  final VoidCallback? onLoadMore, onRetryHistory;
  final Future<void> Function()? onLoadAll;
  final Widget? measurementEntry;
  final List<NumericFitnessGoal> weightTargets;

  static Widget connected(BuildContext context) =>
      BlocBuilder<AuthBloc, AuthState>(builder: (context, state) {
        final session = state.session;
        if (session == null ||
            !AuthRolePolicy.canEnter(state, allowed: const {AppRole.member})) {
          return const Scaffold(
              body: Center(child: Text('Sign in to view body metrics.')));
        }
        final auth = context.read<AuthBloc>();
        bool current() => identical(auth.state.session, session);
        return ProfileBodyMetricsScreen(
            key: ObjectKey(session),
            repository:
                createReportFitnessProfileRepository(session.scope, current),
            measurements: session.scope.datasetScope == null
                ? createMemberMeasurements(session.scope, current)
                : null,
            goals: createNumericFitnessGoalRepository(session.scope, current),
            current: current);
      });

  @override
  Widget build(BuildContext context) {
    final report = WeightHistoryReport(historyEntries);
    final recordedEntries = report.entries;
    final history = live
        ? recordedEntries.reversed
            .map((e) => WeightEntry(
                DateTime.fromMillisecondsSinceEpoch(e.measuredAtMillis,
                    isUtc: true),
                e.weightKg))
            .toList()
        : context.read<AnalyticsRepository>().weightHistory;
    final current = live
        ? (historyEntries.isEmpty ? weightKg : recordedEntries.first.weightKg)
        : (history.isEmpty ? null : history.last.weightKg);
    final heightM = live
        ? (heightCm ?? 0) / 100
        : context.read<WorkoutRepository>().heightCm / 100;
    final bmi = current == null || current <= 0 || heightM <= 0
        ? null
        : current / (heightM * heightM);

    return Scaffold(
      appBar: AppBar(title: const Text('Weight & BMI')),
      body: PageBody(
        children: [
          Row(
            children: [
              Expanded(
                  child: StatTile(
                      current == null
                          ? '-'
                          : '${current.toStringAsFixed(1)} kg',
                      'Current weight')),
              const SizedBox(width: 10),
              Expanded(child: StatTile(bmi?.toStringAsFixed(1) ?? '-', 'BMI')),
            ],
          ),
          const SizedBox(height: 20),
          if (live &&
              historyEntries.isEmpty &&
              !historyUnavailable &&
              !loadingHistory)
            const Text(
                'Current Module 1 profile · self-reported · measurement date unknown. No dated weight history is available.'),
          if (live && historyEntries.isNotEmpty)
            Text(
                'Latest recorded measurement: ${_measurementDate(recordedEntries.first.measuredAtMillis)} · self-reported'),
          if (live && loadingHistory) const LinearProgressIndicator(),
          if (live && current != null)
            for (final goal in weightTargets
                .where((g) => g.category == NumericGoalCategory.bodyWeight))
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                      'Your target: ${goal.targetValue.toStringAsFixed(1)} kg · current weight is ${(current - goal.targetValue).abs().toStringAsFixed(1)} kg ${current >= goal.targetValue ? 'above' : 'below'} target.')),
          if (measurementEntry != null) ...[
            const SizedBox(height: 16),
            measurementEntry!
          ],
          if (historyUnavailable) ...[
            const Text(
                'Dated weight history could not be loaded. Profile weight is shown only when no history has loaded.'),
            TextButton(
                onPressed: onRetryHistory, child: const Text('Retry history')),
          ],
          WeightTrackingSections(
            entries: live
                ? historyEntries
                : [
                    for (var i = 0; i < history.length; i++)
                      MemberMeasurement(
                          id: 'analytics-$i',
                          weightGrams: (history[i].weightKg * 1000).round(),
                          measuredAtMillis:
                              history[i].date.millisecondsSinceEpoch,
                          recordedAtMillis:
                              history[i].date.millisecondsSinceEpoch),
                  ],
            historyMore: historyMore,
            loading: loadingHistory,
            unavailable: historyUnavailable,
            onLoadMore: onLoadMore,
            onLoadAll: onLoadAll,
          ),
          const SizedBox(height: 20),
          const Eyebrow('BMI range'),
          Panel(
            child: Column(
              children: [
                SizedBox(
                  height: 90,
                  child: SfLinearGauge(
                    minimum: 15,
                    maximum: 35,
                    showLabels: true,
                    showTicks: false,
                    axisTrackStyle: const LinearAxisTrackStyle(thickness: 14),
                    ranges: const [
                      LinearGaugeRange(
                          startValue: 15,
                          endValue: 18.5,
                          color: AppColors.info,
                          startWidth: 14,
                          endWidth: 14),
                      LinearGaugeRange(
                          startValue: 18.5,
                          endValue: 25,
                          color: AppColors.success,
                          startWidth: 14,
                          endWidth: 14),
                      LinearGaugeRange(
                          startValue: 25,
                          endValue: 30,
                          color: AppColors.warning,
                          startWidth: 14,
                          endWidth: 14),
                      LinearGaugeRange(
                          startValue: 30,
                          endValue: 35,
                          color: AppColors.danger,
                          startWidth: 14,
                          endWidth: 14),
                    ],
                    markerPointers: [
                      if (bmi != null)
                        LinearShapePointer(
                          // `num.clamp()` returns `num`, not `double` â€” Dart
                          // won't implicitly downcast that into a `double`
                          // parameter.
                          value: bmi.clamp(15, 35).toDouble(),
                          shapeType: LinearShapePointerType.invertedTriangle,
                          color: AppColors.ink,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  bmi == null
                      ? '-'
                      : '${bmi.toStringAsFixed(1)} falls in the ${_bmiLabel(bmi)} range.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _bmiLabel(double bmi) {
    if (bmi < 18.5) return 'underweight';
    if (bmi < 25) return 'normal';
    if (bmi < 30) return 'overweight';
    return 'obese';
  }
}

String _measurementDate(int millis) {
  final d = DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true)
      .add(const Duration(hours: 8));
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.day}/${d.month}/${d.year} ${two(d.hour)}:${two(d.minute)} MYT';
}

class ProfileBodyMetricsScreen extends StatefulWidget {
  const ProfileBodyMetricsScreen(
      {super.key,
      required this.repository,
      required this.current,
      this.measurements,
      this.goals});
  final FitnessProfileRepository repository;
  final bool Function() current;
  final Future<MemberMeasurementsRepository>? measurements;
  final NumericFitnessGoalRepository? goals;
  @override
  State<ProfileBodyMetricsScreen> createState() =>
      ProfileBodyMetricsScreenState();
}

class ProfileBodyMetricsScreenState extends State<ProfileBodyMetricsScreen> {
  late final Future<FitnessProfile?> _profile = widget.repository.load();
  @override
  Widget build(BuildContext context) => FutureBuilder<FitnessProfile?>(
      future: _profile,
      builder: (context, snapshot) {
        if (!widget.current()) {
          return const Scaffold(
              body: Center(child: Text('Sign in to view body metrics.')));
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
              body: Center(child: CircularProgressIndicator()));
        }
        if (snapshot.hasError) {
          return const Scaffold(
              body: Center(
                  child: Text(
                      'Profile measurements unavailable. Reopen to retry.')));
        }
        if (widget.measurements != null) {
          return _RecordedBodyMetrics(
              key: ObjectKey(widget.repository),
              profile: snapshot.data,
              current: widget.current,
              repository: widget.measurements!,
              goals: widget.goals);
        }
        return BodyMetricsScreen(
            live: true,
            weightKg: snapshot.data?.weightKg.toDouble(),
            heightCm: snapshot.data?.heightCm.toDouble());
      });
}

class _RecordedBodyMetrics extends StatefulWidget {
  const _RecordedBodyMetrics(
      {super.key,
      required this.profile,
      required this.current,
      required this.repository,
      this.goals});
  final FitnessProfile? profile;
  final bool Function() current;
  final Future<MemberMeasurementsRepository> repository;
  final NumericFitnessGoalRepository? goals;
  @override
  State<_RecordedBodyMetrics> createState() => _RecordedBodyMetricsState();
}

class _RecordedBodyMetricsState extends State<_RecordedBodyMetrics> {
  List<MemberMeasurement> _entries = [];
  Map<String, dynamic>? _before;
  bool _loading = false, _error = false;
  bool _reloadRequested = false;
  bool _loadingRemaining = false;
  int _entryRevision = 0;
  int _generation = 0;
  List<NumericFitnessGoal> _goals = [];
  @override
  void initState() {
    super.initState();
    _load(reset: true);
    _loadGoals();
  }

  Future<void> _loadGoals() async {
    try {
      final goals = await widget.goals?.loadActive();
      if (mounted && widget.current()) setState(() => _goals = goals ?? []);
    } catch (_) {
      /* Unavailable goals must not fabricate targets or block history. */
    }
  }

  Future<void> _load({bool reset = false}) async {
    if (!widget.current()) return;
    if (_loading) {
      if (reset) _reloadRequested = true;
      return;
    }
    final generation = ++_generation;
    setState(() => _loading = true);
    try {
      final r = await widget.repository;
      if (!mounted || !widget.current()) return;
      final p = await r.page(before: reset ? null : _before);
      if (!mounted || !widget.current() || generation != _generation) return;
      setState(() {
        final byId = {
          for (final e in reset ? <MemberMeasurement>[] : _entries) e.id: e,
          for (final e in p.entries) e.id: e
        };
        _entries = byId.values.toList()
          ..sort((a, b) {
            final cmp = b.measuredAtMillis.compareTo(a.measuredAtMillis);
            return cmp != 0 ? cmp : b.id.compareTo(a.id);
          });
        _before = p.before;
        _error = false;
      });
    } catch (_) {
      if (mounted && widget.current()) setState(() => _error = true);
    } finally {
      if (mounted && widget.current()) {
        setState(() => _loading = false);
        if (_reloadRequested) {
          _reloadRequested = false;
          _load(reset: true);
        }
      }
    }
  }

  Future<void> _loadAllHistory() async {
    if (_loading || _loadingRemaining || !widget.current()) return;
    setState(() => _loadingRemaining = true);
    try {
      while (mounted && widget.current() && _before != null) {
        final previousCursor = _before.toString();
        await _load();
        if (_error || _before.toString() == previousCursor) break;
      }
    } finally {
      if (mounted && widget.current()) {
        setState(() => _loadingRemaining = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.current()) {
      return const Scaffold(
          body: Center(child: Text('Sign in to view body metrics.')));
    }
    return BodyMetricsScreen(
        live: true,
        weightKg: widget.profile?.weightKg.toDouble(),
        heightCm: widget.profile?.heightCm.toDouble(),
        historyEntries: _entries,
        historyUnavailable: _error,
        historyMore: _before != null,
        loadingHistory: _loading || _loadingRemaining,
        weightTargets: _goals,
        onLoadMore: () => _load(),
        onLoadAll: _loadAllHistory,
        onRetryHistory: () => _load(reset: true),
        measurementEntry: WorkoutCheckInCard(
            key: ValueKey(_entryRevision),
            repository: widget.repository,
            isCurrent: widget.current,
            onSaved: () {
              setState(() => _entryRevision++);
              ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Weight recorded.')));
              _load(reset: true);
            }));
  }
}
