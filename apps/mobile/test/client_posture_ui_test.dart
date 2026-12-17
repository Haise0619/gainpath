import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_domain/gainpath_domain.dart' show BookingException;
import 'package:gainpath_mobile/features/coaching/presentation/coach/client_posture_screen.dart';
import 'package:google_fonts/google_fonts.dart';

class FakeClientPostureRepository implements ClientPostureRepository {
  FakeClientPostureRepository(this.result);
  final ClientPostureResult result;
  int calls = 0;
  bool failFirst = false;
  Object? error;

  @override
  Future<ClientPostureResult> loadPostureHistory(String memberId,
      {String? bookingId}) async {
    calls++;
    if (error case final error?) throw error;
    if (failFirst && calls == 1) throw StateError('internal test error');
    return result;
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('maps a callable permission denial to restricted access',
      (tester) async {
    final repo = FakeClientPostureRepository(
      const ClientPostureResult(
        memberId: 'member-1',
        authorized: false,
        sharingStatus: 'unauthorized_relationship',
        measurementsStatus: 'measurements_pending_validation',
        message: '',
        sessions: [],
      ),
    )..error = const BookingException('permission-denied');

    await tester.pumpWidget(MaterialApp(
      home: ClientPostureScreen(
          name: 'Bob Tan', memberId: 'member-1', repository: repo),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Access Restricted'), findsOneWidget);
    expect(find.textContaining('permission-denied'), findsNothing);
  });

  testWidgets('displays honest Access Restricted when consent is not granted',
      (tester) async {
    final repo = FakeClientPostureRepository(
      const ClientPostureResult(
        memberId: 'member-1',
        authorized: false,
        sharingStatus: 'consent_not_granted',
        measurementsStatus: 'measurements_pending_validation',
        message: 'Member has not granted cloud workout sharing consent.',
        sessions: [],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ClientPostureScreen(
          name: 'Bob Tan',
          memberId: 'member-1',
          repository: repo,
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Bob Tan'), findsOneWidget);
    expect(find.text('Access Restricted'), findsOneWidget);
    expect(find.text('Member has not granted cloud workout sharing consent.'),
        findsOneWidget);
    expect(
        find.textContaining('measurements_pending_validation'), findsNothing);
  });

  testWidgets('explains empty history when the member has enabled sharing',
      (tester) async {
    final repo = FakeClientPostureRepository(
      const ClientPostureResult(
        memberId: 'member-1',
        authorized: true,
        sharingStatus: 'granted',
        measurementsStatus: 'measurements_pending_validation',
        message: 'Cloud measurements pending physical model validation gate.',
        sessions: [],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ClientPostureScreen(
          name: 'Bob Tan',
          memberId: 'member-1',
          repository: repo,
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Bob Tan'), findsOneWidget);
    expect(find.text('No scored workouts yet'), findsOneWidget);
    expect(
        find.text(
            'The member has enabled sharing. Scored workouts will appear after they are backed up or accepted in the cloud.'),
        findsOneWidget);
  });

  testWidgets(
      'retries safely and shows real, dated scores in newest-first order',
      (tester) async {
    final repo = FakeClientPostureRepository(
      ClientPostureResult(
        memberId: 'member-1',
        authorized: true,
        sharingStatus: 'granted',
        measurementsStatus: 'available',
        message:
            'Includes estimated form scores from the member’s cloud backups.',
        sessions: [
          ClientPostureSession(
            sessionId: 'older',
            exerciseId: 'standing-single-arm-curl-side-v1',
            completedAtMillis:
                DateTime(2026, 11, 10, 12).millisecondsSinceEpoch,
            overallScore: 45,
          ),
          ClientPostureSession(
            sessionId: 'newer',
            exerciseId: 'standard-floor-push-up-side-v1',
            completedAtMillis:
                DateTime(2026, 11, 12, 12).millisecondsSinceEpoch,
            overallScore: 86,
          ),
        ],
      ),
    )..failFirst = true;

    await tester.pumpWidget(MaterialApp(
      home: ClientPostureScreen(
          name: 'Bob Tan', memberId: 'member-1', repository: repo),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('internal test error'), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(repo.calls, 2);
    expect(find.text('86%'), findsOneWidget);
    expect(find.text('45%'), findsOneWidget);
    expect(find.text('Thursday, November 12, 2026'), findsOneWidget);
    final latest = tester.getTopLeft(find.text('Floor Push-up'));
    final earlier = tester.getTopLeft(find.text('Biceps Curl'));
    expect(latest.dy, lessThan(earlier.dy));
    expect(find.text('By movement'), findsNothing);
    expect(find.textContaining('cloud backups'), findsOneWidget);
  });
}
