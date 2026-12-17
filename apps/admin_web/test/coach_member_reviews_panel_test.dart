import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_admin_web/features/identity/presentation/admin/coach_member_reviews_panel.dart';

void main() {
  testWidgets('admin reads coach feedback with summary and no editing actions',
      (tester) async {
    Map<String, Object?>? sent;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: CoachMemberReviewsPanel(
                    coachId: 'coach',
                    canRead: () async => true,
                    load: (input) async {
                      sent = input;
                      return {
                        'reviewCount': 1,
                        'averageRating': 4.0,
                        'reviews': [
                          {
                            'stars': 4,
                            'text': 'Helpful coaching',
                            'authorLabel': 'Verified member',
                            'reviewedAtMillis': 1000
                          }
                        ]
                      };
                    })))));
    await tester.pumpAndSettle();
    expect(sent, {'action': 'coachMemberReviews', 'coachId': 'coach'});
    expect(find.text('4.0 / 5'), findsOneWidget);
    expect(find.text('Helpful coaching'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Latest 1 of 1 reviews · newest first'), findsOneWidget);
  });
  testWidgets('empty reviews and retry stay distinct from access failure',
      (tester) async {
    var denied = true;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: CoachMemberReviewsPanel(
                coachId: 'coach',
                canRead: () async => !denied,
                load: (_) async => {
                      'reviewCount': 0,
                      'averageRating': null,
                      'reviews': []
                    }))));
    await tester.pumpAndSettle();
    expect(find.text('Could not load member reviews. Refresh to retry.'),
        findsOneWidget);
    denied = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(
        find.text('No member reviews have been submitted for this coach yet.'),
        findsOneWidget);
  });
}
