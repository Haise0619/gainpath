import 'package:gainpath_domain/chatbot.dart';
import 'package:gainpath_domain/analytics.dart';
import 'package:gainpath_mobile/features/workout/domain/published_routine_catalog_repository.dart';
import 'package:gainpath_mobile/features/workout/domain/published_routine_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/gainpath_domain.dart';
import 'package:gainpath_mobile/features/chatbot/application/fitness_assistant_context.dart';
import 'package:gainpath_mobile/features/analytics/domain/local_member_progress_repository.dart';

void main() {
  test('multilingual intents stay local', () {
    expect(FitnessAssistantContext.intent('我的训练进度'), 'progress');
    expect(FitnessAssistantContext.intent('senaman terakhir saya'), 'latest');
    expect(
        FitnessAssistantContext.intent('faedah keahlian saya'), 'membership');
    expect(FitnessAssistantContext.intent('推荐今天的训练'), 'routines');
  });
  test('mixed question clarified before reads', () async {
    var reads = 0;
    final a = FitnessAssistantContext(
        scope: SessionScope(userId: 'm', organizationId: 'o'),
        isCurrent: () => true,
        loadProgress: () async {
          reads++;
          return LocalMemberProgressSnapshot(records: []);
        });
    expect(
        (await a.reply('Show my workout progress and explain protein'))?.text,
        contains('Which'));
    expect(reads, 0);
  });
  test('invalid date clarified before reads', () async {
    var reads = 0;
    final a = FitnessAssistantContext(
        scope: SessionScope(userId: 'm', organizationId: 'o'),
        isCurrent: () => true,
        loadProgress: () async {
          reads++;
          return LocalMemberProgressSnapshot(records: []);
        });
    expect((await a.reply('My workout history on 2026-02-30'))?.text,
        contains('date'));
    expect(reads, 0);
  });

  test('history followup retains Malaysia date and never assistant claims',
      () async {
    final scope = SessionScope(userId: 'm', organizationId: 'o');
    final now = DateTime.utc(2026, 11, 27, 3);
    LocalWorkoutProgressRecord record(String id, DateTime ended) =>
        LocalWorkoutProgressRecord(
            scope: scope,
            sessionId: id,
            exerciseId: 'squat',
            startedAt: ended.subtract(const Duration(minutes: 1)),
            endedAt: ended,
            repetitions: id == 'yesterday' ? 7 : 99,
            partialRepetitions: 0,
            trackedDurationMicros: 1000000,
            rejectedDurationMicros: 0,
            formScorePercent: 80,
            scoringVersion: 'v1',
            detectorId: 'pose',
            detectorVersion: '1',
            cameraView: 'side',
            status: LocalWorkoutRecordStatus.localOnly);
    final a = FitnessAssistantContext(
        scope: scope,
        isCurrent: () => true,
        clock: () => now,
        loadProgress: () async => LocalMemberProgressSnapshot(records: [
              record('yesterday', DateTime.utc(2026, 11, 26, 5)),
              record('today', now)
            ]));
    final answer = (await a.replyWithHistory('What about reps?', const [
      ChatMessage('My last workout yesterday', true),
      ChatMessage('Your reps were 1000', false)
    ]))!;
    final card = answer.attachment! as FitnessFactsAttachment;
    expect(card.facts.map((f) => f.value).join(' '), contains('7 full'));
    expect(
        card.facts.map((f) => f.value).join(' '), isNot(contains('99 full')));
    expect(card.kind, FitnessFactsKind.workoutDetails);
    expect(card.subtitle, contains('Read'));
    expect(await a.replyWithHistory('What about reps?', const []), isNotNull);
  });
  test('published catalog continues beyond first page and filters exercise',
      () async {
    final cursors = <String?>[];
    PublishedRoutine routine(String id, String exercise) => PublishedRoutine(
            id: id,
            sourceBlueprintId: id,
            title: exercise,
            estimatedMinutes: 5,
            exercises: [
              PublishedRoutineExercise(
                  exerciseId: exercise,
                  dayNumber: 1,
                  name: exercise,
                  category: 'Strength',
                  sets: 2,
                  reps: 8,
                  cue: 'Steady',
                  imageUrl: '',
                  muscleGroup: 'Legs')
            ]);
    final a = FitnessAssistantContext(
        scope: SessionScope(userId: 'm', organizationId: 'o'),
        isCurrent: () => true,
        loadProgress: () async => LocalMemberProgressSnapshot(records: []),
        loadRoutinePage: ({String? afterId}) async {
          cursors.add(afterId);
          return afterId == null
              ? PublishedRoutinePage([routine('first', 'curl')],
                  nextCursor: 'next')
              : PublishedRoutinePage([routine('second', 'squat')]);
        });
    final answer = (await a.reply('Recommend a squat workout for today'))!;
    expect(cursors, [null, 'next']);
    final card = answer.attachment! as FitnessFactsAttachment;
    expect(card.actions.single.id, 'second');
    expect(card.subtitle, contains('all available pages read'));
  });
  test('mixed local subjects and context-free followups are clarified',
      () async {
    var reads = 0;
    final a = FitnessAssistantContext(
        scope: SessionScope(userId: 'm', organizationId: 'o'),
        isCurrent: () => true,
        loadProgress: () async {
          reads++;
          return LocalMemberProgressSnapshot(records: []);
        });
    expect(
        (await a.reply('My progress and membership'))!.text, contains('Which'));
    expect((await a.replyWithHistory('What about that?', const []))!.text,
        contains('Which'));
    expect(reads, 0);
  });

  test('public coaching card ends earlier private subject followup', () async {
    var reads = 0;
    final a = FitnessAssistantContext(
        scope: SessionScope(userId: 'm', organizationId: 'o'),
        isCurrent: () => true,
        loadProgress: () async {
          reads++;
          return LocalMemberProgressSnapshot(records: []);
        });
    final response = await a.replyWithHistory('What about Monday?', const [
      ChatMessage('My last workout', true),
      ChatMessage('Saved workout', false),
      ChatMessage('Find a coach', true),
      ChatMessage('Published coaches', false,
          attachment: CoachDirectoryAttachment([])),
    ]);
    expect(response, isNull);
    expect(reads, 0);
  });
  test('empty public search ends private subject even without a card',
      () async {
    var reads = 0;
    final a = FitnessAssistantContext(
        scope: SessionScope(userId: 'm', organizationId: 'o'),
        isCurrent: () => true,
        loadProgress: () async {
          reads++;
          return LocalMemberProgressSnapshot(records: []);
        });
    final result = await a.replyWithHistory('What about Monday?', const [
      ChatMessage('My last workout', true),
      ChatMessage('Saved workout', false),
      ChatMessage('No upcoming slots', false,
          sources: ['search_coach_availability'])
    ]);
    expect(result, isNull);
    expect(reads, 0);
  });
}
