import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:gainpath_domain/analytics.dart';
import '../domain/member_workout_report.dart';
import 'member_measurements_repository.dart';

/// Optional authorized reflection reads; workout evidence remains a frozen local snapshot.
class WorkoutCheckInReportLoader {
  const WorkoutCheckInReportLoader(
      {required this.repository,
      required this.isCurrent,
      this.readTimeout = const Duration(seconds: 6),
      this.totalTimeout = const Duration(seconds: 20)});
  final Future<MemberMeasurementsRepository> Function() repository;
  final bool Function() isCurrent;
  final Duration readTimeout;
  final Duration totalTimeout;
  Future<ReportPrintSection> load(MemberWorkoutReport report) async {
    void check() {
      if (!isCurrent()) throw StateError('Account changed during export');
    }

    check();
    final linked = {
      for (final r in report.routines)
        for (final e in r.entries) ...e.sessionIds
    };
    final targets = <({String key, String label})>[
      for (final r in report.routines)
        (
          key: 'routine:${r.attempt.id}',
          label: '${reportDate(r.activityAt)} - ${r.attempt.routine.title}'
        ),
      for (final s
          in report.sessions.where((s) => !linked.contains(s.sessionId)))
        (
          key: 'session:${s.sessionId}',
          label:
              '${reportDate(s.endedAt)} - ${report.exerciseName(s.exerciseId)}'
        )
    ];
    if (report.scope.datasetScope != null || targets.isEmpty) {
      return ReportPrintSection(
          title: 'Training check-ins',
          paragraphs: ['No check-in reads apply to this selected report.']);
    }
    if (targets.length > 100) {
      return ReportPrintSection(title: 'Training check-ins', paragraphs: [
        'Check-in details were not loaded for ${targets.length} workouts. Select a shorter date range (up to 100 workouts) to include saved reflections. Workout results above are not truncated.'
      ]);
    }
    final rows = List<List<String>?>.filled(targets.length, null);
    var unavailable = 0;
    final elapsed = Stopwatch()..start();
    try {
      final repo = await repository().timeout(readTimeout);
      check();
      for (var start = 0; start < targets.length; start += 4) {
        if (elapsed.elapsed >= totalTimeout) {
          unavailable += targets.length - start;
          break;
        }
        final end = (start + 4).clamp(0, targets.length);
        final remaining = totalTimeout - elapsed.elapsed;
        final timeout = remaining < readTimeout ? remaining : readTimeout;
        await Future.wait([
          for (var i = start; i < end; i++)
            () async {
              check();
              try {
                final saved = await repo
                    .checkIn(
                        sha256.convert(utf8.encode(targets[i].key)).toString())
                    .timeout(timeout);
                check();
                if (saved == null) return;
                final effort = saved['effort'], note = saved['note'];
                rows[i] = [
                  targets[i].label,
                  effort is int && effort >= 1 && effort <= 10
                      ? '$effort / 10'
                      : 'Not recorded',
                  note is String && note.trim().isNotEmpty
                      ? note
                      : 'No note recorded'
                ];
              } catch (_) {
                check();
                unavailable++;
              }
            }()
        ]);
        check();
      }
    } catch (_) {
      check();
      unavailable = targets.length;
    }
    return ReportPrintSection(
        title: 'Training check-ins',
        paragraphs: [
          'Difficulty and notes are self-reported and were read during export. Body-weight measurements are stored separately and are not included here.',
          if (unavailable > 0)
            'Check-in reads unavailable for $unavailable of ${targets.length} selected workouts; missing responses are not treated as no check-in.',
          if (rows.every((r) => r == null) && unavailable == 0)
            'No saved check-ins were found for these workouts.'
        ],
        columns: ['Workout / date', 'Difficulty', 'Training note'],
        weights: [1.3, .7, 2],
        rows: rows.whereType<List<String>>());
  }
}
