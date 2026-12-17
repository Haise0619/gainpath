part of 'member_workout_report.dart';

ReportPrintDocument buildWorkoutPrintLayout(MemberWorkoutReport r,
        {ReportPrintSection? checkIns, DateTime? generatedAt}) =>
    ReportPrintDocument(
        title: 'Training report',
        subject: r.scope.datasetScope == null
            ? 'Personal workout history'
            : 'Fictional training observations',
        generatedAt: (generatedAt ?? r.asOf)
            .toUtc()
            .add(workoutReportOffset)
            .toIso8601String()
            .substring(0, 19)
            .replaceFirst('T', ' '),
        timeZone: 'Asia/Kuala_Lumpur (UTC+08:00)',
        scope: [
          ReportPrintFact('Date range', r.filter.dateLabel),
          ReportPrintFact(
              'Routine',
              r.filter.routineId == null
                  ? 'All routines'
                  : r.routineNames[r.filter.routineId] ?? r.filter.routineId!),
          ReportPrintFact(
              'Exercise',
              r.filter.exerciseId == null
                  ? 'All exercises'
                  : r.exerciseName(r.filter.exerciseId!)),
          ReportPrintFact(
              'Source',
              r.scope.datasetScope == null
                  ? 'Account-local saved history, including restored backups'
                  : 'Read-only fictional dataset; not physical camera captures')
        ],
        metrics: [
          ReportPrintFact('Completed routine days',
              r.completedRoutineDays?.toString() ?? 'Unavailable'),
          ReportPrintFact('Saved AI results', '${r.sessions.length}'),
          ReportPrintFact(
              'Full / partial reps', '${r.fullReps} / ${r.partialReps}'),
          ReportPrintFact(
              'Camera-tracked time', reportDuration(r.trackedMicros)),
          ReportPrintFact(
              'Completed timed sets', r.timedSets?.toString() ?? 'Unavailable'),
          ReportPrintFact(
              'Self-reported sets', r.manualSets?.toString() ?? 'Unavailable')
        ],
        sections: [
          ReportPrintSection(title: 'Workout results', paragraphs: [
            if (!r.routineHistoryAvailable)
              'Routine history is unavailable.'
            else if (r.routines.isEmpty)
              'No routine results match the selected filters.'
            else
              'Targets come from saved routine snapshots. Measured, timed and self-reported results remain separate.'
          ], columns: [
            'Workout / exercise',
            'Prescribed target',
            'Recorded result',
            'Status'
          ], weights: [
            1.4,
            1,
            1.7,
            .9
          ], rows: [
            for (final workout in r.routines)
              for (final e in workout.entries)
                [
                  '${reportDate(workout.activityAt)} - ${routineDayTitle(workout.attempt.routine, workout.attempt.day)}\n${workout.attempt.routine.exercises[e.index].name}',
                  TrainingSummaryBuilder.exercise(workout.attempt, e).target,
                  TrainingSummaryBuilder.exercise(workout.attempt, e).actual,
                  _printExerciseStatus(e.status)
                ]
          ]),
          ReportPrintSection(title: 'Measured activity by date', paragraphs: [
            r.days.isEmpty
                ? 'No saved camera sessions match the selected filters.'
                : 'Full and partial repetitions are separate. Bars show relative counts; all values are printed.'
          ], columns: [
            'Date (MYT)',
            'Full reps',
            'Partial reps',
            'Tracked time'
          ], barColumns: [
            1,
            2
          ], rows: [
            for (final d in r.days)
              [
                d.date,
                '${d.fullReps}',
                '${d.partialReps}',
                reportDuration(d.trackedMicros)
              ]
          ]),
          ReportPrintSection(
              title: 'Form assessments',
              paragraphs: [
                r.formGroups.isEmpty
                    ? 'Unavailable - no compatible form assessment history.'
                    : 'Estimates are grouped only by compatible exercise, rules, detector and view. Missing scores are unavailable, never 0%.'
              ],
              columns: [
                'Exercise / assessment group',
                'Assessed / unassessed attempts',
                'Estimated form'
              ],
              weights: [2, 1.2, 1],
              barColumns: [2],
              barMaximum: 100,
              rows: [
                for (var i = 0; i < r.formGroups.length; i++)
                  [
                    r.formGroupLabel(i),
                    '${r.formGroups[i].scoredAttempts} / ${r.formGroups[i].unassessedAttempts}',
                    r.formGroups[i].meanScore == null
                        ? 'Unavailable'
                        : '${r.formGroups[i].meanScore!.toStringAsFixed(1)}%'
                  ]
              ]),
          ReportPrintSection(title: 'Saved camera results', paragraphs: [
            if (r.sessions.isEmpty)
              'No saved camera results match these filters.'
          ], columns: [
            'Date / exercise',
            'Full / partial reps',
            'Tracked time',
            'Assessment'
          ], weights: [
            1.8,
            1,
            1,
            1.2
          ], rows: [
            for (final s in r.sessions)
              [
                '${reportDate(s.endedAt)}\n${r.exerciseName(s.exerciseId)}',
                '${s.repetitions} / ${s.partialRepetitions}',
                reportDuration(s.trackedDurationMicros),
                s.formScorePercent == null
                    ? 'Unavailable'
                    : '${s.formScorePercent!.toStringAsFixed(1)}% estimated form'
              ]
          ]),
          checkIns ??
              ReportPrintSection(title: 'Training check-ins', paragraphs: [
                'Saved check-in details are unavailable in this local snapshot.'
              ]),
          ReportPrintSection(title: 'Notes and limitations', paragraphs: [
            'Whole routine completion is independent of an exercise filter. Unknown historical completion dates are not invented.',
            'Timed active duration: ${r.guidedMicros == null ? 'Unavailable' : reportDuration(r.guidedMicros!)}. Timer records do not assess repetitions or form.',
            'Self-reported sets do not contribute measured repetitions or form scores. No calories, training load or clinical improvement is inferred.',
            'These results are provisional. Workout acceptance is separate from Cloud Backup and rewards.',
            ...r.warnings.map((w) => 'Data warning: $w')
          ]),
          ReportPrintSection(title: 'Technical reference', columns: [
            'Capture',
            'Acceptance / assessment method'
          ], weights: [
            1,
            2
          ], rows: [
            for (final s in r.sessions)
              [
                s.sessionId,
                '${workoutAcceptanceLabel(s)}\n${s.scoringVersion} / ${s.detectorId} ${s.detectorVersion} / ${s.cameraView}'
              ]
          ]),
        ]);

String _printExerciseStatus(RoutineExerciseStatus status) => switch (status) {
      RoutineExerciseStatus.completed => 'Completed',
      RoutineExerciseStatus.selfReportedCompleted =>
        'Completed (self-reported)',
      RoutineExerciseStatus.timerCompleted => 'Completed (timer)',
      RoutineExerciseStatus.skipped => 'Skipped',
      RoutineExerciseStatus.notStarted => 'Not started',
      RoutineExerciseStatus.instructionsReviewed => 'Instructions reviewed',
      _ => 'Partially completed',
    };
