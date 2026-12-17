import 'package:flutter/material.dart';

import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:flutter_test/flutter_test.dart';

import 'package:gainpath_admin_web/features/workout/domain/admin_workout_program_repository.dart';

import 'package:gainpath_admin_web/features/workout/presentation/admin/workout_programs_screen.dart';

import 'package:gainpath_admin_web/infrastructure/firebase/firebase_admin_workout_program_repository.dart';

import 'package:gainpath_domain/gainpath_domain.dart' show SessionScope;

import 'package:gainpath_domain/workout.dart';

import 'package:google_fonts/google_fonts.dart';



void main() {
  testWidgets('same program appears once with publication status and draft edit in actions',(tester) async {
    GoogleFonts.config.allowRuntimeFetching=false;
    tester.view.physicalSize=const Size(1300,1500);tester.view.devicePixelRatio=1;addTearDown(tester.view.reset);
    final repository=_UnpublishRepository();
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:WorkoutProgramsScreen(repository:repository))));
    await tester.pumpAndSettle();
    expect(find.text(repository.template.title),findsOneWidget);
    expect(find.text('Rev 2'),findsNothing);
    expect(find.text('v1'),findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Program actions'));
    await tester.tap(find.byTooltip('Program actions'));await tester.pumpAndSettle();
    expect(find.text('Edit draft'),findsOneWidget);
    await tester.tap(find.text('Edit draft'));await tester.pumpAndSettle();
    expect(find.text('Program title'),findsWidgets);
    expect(find.text('Publish version'),findsOneWidget);
  });


  testWidgets('publish returns to refreshed Published tab and shows the actual version',(tester) async {

    GoogleFonts.config.allowRuntimeFetching=false;

    tester.view.physicalSize=const Size(1300,1700);tester.view.devicePixelRatio=1;addTearDown(tester.view.reset);

    final repository=_PublishRepository();

    await tester.pumpWidget(MaterialApp(home:Scaffold(body:WorkoutProgramsScreen(repository:repository))));

    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Edit draft'));await tester.tap(find.text('Edit draft'));await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Publish version'));await tester.tap(find.text('Publish version'));await tester.pumpAndSettle();

    expect(repository.publishCalls,1);expect(find.text('Publish version'),findsNothing);

    expect(find.textContaining('Published successfully:'),findsOneWidget);

    expect(find.text('v1'),findsOneWidget);expect(find.text('Edit draft'),findsNothing);

    final details=find.text('View published');expect(details,findsOneWidget);

    expect(tester.widget<Text>(details).maxLines,1);

    expect(tester.takeException(),isNull);

  });



  testWidgets('published program unpublish requires confirmation and refreshes catalog',(tester) async {

    GoogleFonts.config.allowRuntimeFetching=false;

    tester.view.physicalSize=const Size(1300,1500);tester.view.devicePixelRatio=1;addTearDown(tester.view.reset);

    final repository=_UnpublishRepository();

    await tester.pumpWidget(MaterialApp(home:Scaffold(body:WorkoutProgramsScreen(repository:repository))));

    await tester.pumpAndSettle();

    final menu=find.byTooltip('Program actions');await tester.ensureVisible(menu);await tester.tap(menu);await tester.pumpAndSettle();

    await tester.tap(find.text('Unpublish'));await tester.pumpAndSettle();

    expect(repository.unpublished,false);

    expect(find.textContaining('Existing members keep their current plan'),findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton,'Unpublish'));await tester.pumpAndSettle();

    expect(repository.unpublished,true);expect(find.text('View published'),findsNothing);

    expect(find.text('Edit draft'),findsOneWidget);

  });

  test('unpublish repository sends revision and validates confirmation',() async {

    Map<String,dynamic>? sent;

    final repository=FirebaseAdminWorkoutProgramRepository(scope:SessionScope(userId:'admin',organizationId:'gainpath'),

      isCurrent:()=>true,verifiedSession:()=>true,ensureReady:()async=>true,

      call:(input)async{sent=input;return {'programId':'program','revision':3,'published':false};},loadRoutines:()async=>[]);

    expect(await repository.unpublish('program',expectedRevision:2,requestId:'unpublish-1'),3);

    expect(sent!['action'],'unpublish');expect(sent!['expectedRevision'],2);

  });



  testWidgets('routine creation return retains the unsaved Program draft',

      (tester) async {

    GoogleFonts.config.allowRuntimeFetching = false;

    tester.view.physicalSize = const Size(1200, 1100);

    tester.view.devicePixelRatio = 1;

    addTearDown(tester.view.reset);

    final repository = _Repository();

    await tester.pumpWidget(MultiRepositoryProvider(

        providers: [

          RepositoryProvider<TutorialRepository>.value(value: _Tutorials()),

          RepositoryProvider<RoutineTemplateRepository>.value(

              value: _Routines()),

        ],

        child: MaterialApp(

            home: Scaffold(

                body: WorkoutProgramsScreen(repository: repository)))));

    await tester.pumpAndSettle();

    await tester.tap(find.text('Beginner · 3 days/week'));

    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'Program title'),

        'Keep this unsaved title');

    await tester.tap(find.text('Routine Builder'));

    await tester.pumpAndSettle();

    expect(find.text('New template'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));

    await tester.pumpAndSettle();

    expect(find.text('Keep this unsaved title'), findsOneWidget);

    expect(repository.saveCalls, 0);

    expect(repository.publishCalls, 0);

  });

  test('upgraded Program commands explicitly negotiate schema two', () async {

    final requests = <Map<String, dynamic>>[];

    final repository = FirebaseAdminWorkoutProgramRepository(

        scope: SessionScope(userId: 'admin', organizationId: 'gainpath'),

        isCurrent: () => true,

        verifiedSession: () => true,

        ensureReady: () async => true,

        call: (input) async {

          requests.add(input);

          return {'programs': [], 'drafts': []};

        },

        loadRoutines: () async => []);

    await repository.load();

    expect(requests.single['schemaVersion'], 2);

  });

  final scope = SessionScope(userId: 'admin', organizationId: 'gainpath');

  test('App Check readiness failure is retried before loading Programs',

      () async {

    var checks = 0, calls = 0;

    final repository = FirebaseAdminWorkoutProgramRepository(

      scope: scope,

      isCurrent: () => true,

      verifiedSession: () => true,

      ensureReady: () async => ++checks > 1,

      call: (_) async {

        calls++;

        return {'programs': [], 'drafts': []};

      },

      loadRoutines: () async => [],

    );

    await expectLater(repository.load(), throwsStateError);

    expect(calls, 0);

    expect((await repository.load()).programs, isEmpty);

    expect(checks, 2);

    expect(calls, 1);

  });

  test('account change while waiting for App Check prevents sending', () async {

    var current = true, calls = 0;

    final repository = FirebaseAdminWorkoutProgramRepository(

      scope: scope,

      isCurrent: () => current,

      verifiedSession: () => true,

      ensureReady: () async {

        current = false;

        return true;

      },

      call: (_) async {

        calls++;

        return {'programs': [], 'drafts': []};

      },

      loadRoutines: () async => [],

    );

    await expectLater(repository.load(), throwsStateError);

    expect(calls, 0);

  });

  test('scope change after remote response rejects stale catalog', () async {

    var current = true;

    final repository = FirebaseAdminWorkoutProgramRepository(

      scope: scope,

      isCurrent: () => current,

      verifiedSession: () => true,

      ensureReady: () async => true,

      call: (input) async {

        current = false;

        return {'programs': [], 'drafts': []};

      },

      loadRoutines: () async => [],

    );

    await expectLater(repository.load(), throwsStateError);

  });

  test('draft retries retain request ID and optimistic revision', () async {

    final requests = <Map<String, dynamic>>[];

    final repository = FirebaseAdminWorkoutProgramRepository(

      scope: scope,

      isCurrent: () => true,

      verifiedSession: () => true,

      ensureReady: () async => true,

      call: (input) async {

        requests.add(input);

        return {'revision': 4};

      },

      loadRoutines: () async => [],

    );

    final program = WorkoutProgram.templates().first;

    expect(

        await repository.saveDraft(program,

            expectedRevision: 3, requestId: 'retry-id'),

        4);

    expect(requests.single['expectedRevision'], 3);

    expect(requests.single['requestId'], 'retry-id');

    expect(requests.single['action'], 'saveDraft');

    expect(requests.single['organizationId'], 'gainpath');

    expect((requests.single['program'] as Map)['version'], 0);

  });

  test('publish rejects missing revision advance', () async {

    final data = WorkoutProgram.templates().first.toJson();

    data['version'] = 1;

    for (final day in data['days'] as List) {

      if (day['kind'] == 'workout') {

        day['routineId'] = 'routine_one';

        day['routineSnapshot'] = {

          'schemaVersion': 1,

          'kind': 'routine',

          'status': 'published',

          'exercises': [

            {'dayNumber': 1}

          ]

        };

      }

    }

    final repository = FirebaseAdminWorkoutProgramRepository(

      scope: scope,

      isCurrent: () => true,

      verifiedSession: () => true,

      ensureReady: () async => true,

      call: (_) async => {'program': data, 'revision': 2},

      loadRoutines: () async => [],

    );

    await expectLater(

        repository.publish(data['id'] as String,

            expectedRevision: 2, requestId: 'publish-id'),

        throwsFormatException);

  });

  test('unverified session cannot send program mutations', () async {

    var calls = 0;

    final repository = FirebaseAdminWorkoutProgramRepository(

      scope: scope,

      isCurrent: () => true,

      verifiedSession: () => false,

      ensureReady: () async => true,

      call: (_) async {

        calls++;

        return {'revision': 1};

      },

      loadRoutines: () async => [],

    );

    await expectLater(

        repository.saveDraft(WorkoutProgram.templates().first,

            expectedRevision: 0, requestId: 'save-id'),

        throwsStateError);

    expect(calls, 0);

  });

  testWidgets('three starter levels open editable four-week schedule',

      (tester) async {

    GoogleFonts.config.allowRuntimeFetching = false;

    tester.view.physicalSize = const Size(1000, 1100);

    tester.view.devicePixelRatio = 1;

    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(

        home:

            Scaffold(body: WorkoutProgramsScreen(repository: _Repository()))));

    await tester.pumpAndSettle();

    expect(find.text('Beginner · 3 days/week'), findsOneWidget);

    expect(find.text('Intermediate · 4 days/week'), findsOneWidget);

    expect(find.text('Advanced · 5 days/week'), findsOneWidget);

    await tester.tap(find.text('Beginner · 3 days/week'));

    await tester.pumpAndSettle();

    await tester.tap(find.text('Schedule'));

    await tester.pumpAndSettle();

    expect(find.text('Week 1'), findsOneWidget);

    expect(find.textContaining('Routine Builder'), findsWidgets);

    await tester.scrollUntilVisible(find.text('Save draft'), 300,

        scrollable: find

            .descendant(

                of: find.byType(ListView).first,

                matching: find.byType(Scrollable))

            .first);

    expect(find.text('Save draft'), findsOneWidget);

  });

  testWidgets('unavailable catalog offers retry without sample published data',

      (tester) async {

    GoogleFonts.config.allowRuntimeFetching = false;

    await tester.pumpWidget(MaterialApp(

        home: Scaffold(

            body: WorkoutProgramsScreen(repository: _Repository(fail: true)))));

    await tester.pumpAndSettle();

    expect(find.text('Retry'), findsOneWidget);

    expect(find.text('Beginner · 3 days/week'), findsNothing);

  });

  testWidgets('draft save is confirmed and publish refuses missing assignments',

      (tester) async {

    GoogleFonts.config.allowRuntimeFetching = false;

    tester.view.physicalSize = const Size(1000, 1800);

    tester.view.devicePixelRatio = 1;

    addTearDown(tester.view.reset);

    final repository = _Repository();

    await tester.pumpWidget(MaterialApp(

        home: Scaffold(body: WorkoutProgramsScreen(repository: repository))));

    await tester.pumpAndSettle();

    await tester.tap(find.text('Beginner · 3 days/week'));

    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Save draft'));

    await tester.tap(find.text('Save draft'));

    await tester.pumpAndSettle();

    expect(repository.saveCalls, 1);

    expect(find.textContaining('Draft saved.'), findsOneWidget);

    await tester.ensureVisible(find.text('Publish version'));

    await tester.tap(find.text('Publish version'));

    await tester.pumpAndSettle();

    expect(repository.publishCalls, 0);

    expect(find.textContaining('Assign a published Routine'), findsOneWidget);

  });

}



class _Repository implements AdminWorkoutProgramRepository {

  _Repository({this.fail = false});

  final bool fail;

  int saveCalls = 0, publishCalls = 0;

  @override

  bool get current => true;

  @override

  Future<AdminProgramCatalog> load() async {

    if (fail) throw StateError('offline');

    return const AdminProgramCatalog(programs: [], drafts: [], routines: []);

  }



  @override

  Future<int> saveDraft(WorkoutProgram program,

      {required int expectedRevision, required String requestId}) async {

    saveCalls++;

    return expectedRevision + 1;

  }



  @override

  Future<AdminProgramDraft> publish(String programId,

      {required int expectedRevision, required String requestId}) async {

    publishCalls++;

    throw UnimplementedError();

  }

}



class _Tutorials implements TutorialRepository {

  @override

  List<TutorialVideo> get tutorials => [];

  @override

  bool get requiresCatalogSelection => true;

  @override

  Future<List<TutorialVideo>> load() async => [];

  @override

  Future<TutorialVideo> save(TutorialVideo value) async => value;

}



class _Routines implements RoutineTemplateRepository {

  @override

  List<RoutineBlueprint> get routineTemplates => [];

  @override

  Future<List<RoutineBlueprint>> load() async => [];

  @override

  Future<RoutineBlueprint> save(RoutineBlueprint value) async => value;

  @override

  Future<void> publish(String id) async {}

}



class _UnpublishRepository extends _Repository implements AdminWorkoutProgramUnpublisher {

 bool unpublished=false;

 final template=WorkoutProgram.templates().first;

 @override Future<AdminProgramCatalog> load() async => AdminProgramCatalog(

  programs:unpublished?[]:[WorkoutProgram(id:template.id,version:1,title:template.title,level:template.level,days:template.days)],

  drafts:[AdminProgramDraft(template,unpublished?3:2)],routines:[]);

 @override Future<int> unpublish(String programId,{required int expectedRevision,required String requestId})async {

  expect(expectedRevision,2);expect(programId,template.id);unpublished=true;return 3;

 }

}



class _PublishRepository extends _Repository {

 bool published=false;

 final template=WorkoutProgram.templates().first;

 late final draft=WorkoutProgram(id:template.id,version:0,title:template.title,level:template.level,days:[

   for(final day in template.days) ProgramDay.fromJson({...day.toJson(),if(day.kind=='workout') 'routineId':'routine_one'})]);

 @override Future<AdminProgramCatalog> load() async=>AdminProgramCatalog(programs:published?[_publication]:[],drafts:[AdminProgramDraft(draft,published?2:1)],routines:[]);

 WorkoutProgram get _publication=>WorkoutProgram(id:draft.id,version:1,title:draft.title,level:draft.level,days:draft.days);

 @override Future<AdminProgramDraft> publish(String id,{required int expectedRevision,required String requestId})async{

  publishCalls++;expect(expectedRevision,1);published=true;return AdminProgramDraft(_publication,2);

 }

}

