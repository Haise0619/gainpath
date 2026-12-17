import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/gainpath_domain.dart'
    show AuthSession, AppRole, SessionScope;
import 'package:gainpath_mobile/app/home/member_home_screen.dart';
import 'package:gainpath_mobile/app/home/member_home_activity.dart';
import 'support/module13_demo_render.dart' show loadDemoRenderFonts;
import 'package:gainpath_mobile/app/member_typography_theme.dart';
import 'package:gainpath_mobile/features/gamification/application/app_check_in_cubit.dart';
import 'package:gainpath_mobile/features/gamification/domain/app_check_in.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUpAll(loadDemoRenderFonts);

  const testSession = AuthSession(
    userId: 'm1',
    organizationId: 'gym1',
    email: 'zy@gainpath.test',
    role: AppRole.member,
    branchIds: ['main'],
  );

  Widget createWidgetUnderTest({
    VoidCallback? onOpenNotifications,
    VoidCallback? onScanGymEntry,
    ValueListenable<int>? unreadNotifications,
    AppCheckInState? appCheckIn,
    Future<void> Function()? onAppClaim,
  }) {
    return MaterialApp(
      theme: buildMemberTypographyTheme(),
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(textScaler: memberTextScaler(media.textScaler)),
          child: child!,
        );
      },
      home: MemberHomeScreen(
        liveSession: testSession,
        onOpenNotifications: onOpenNotifications,
        onScanGymEntry: onScanGymEntry,
        unreadNotifications: unreadNotifications,
        appCheckIn: appCheckIn,
        onAppClaim: onAppClaim,
      ),
    );
  }

  testWidgets('home content starts with rounded corners and breathing room',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(createWidgetUnderTest());
    await tester.pumpAndSettle();

    final cap = find.byKey(const ValueKey('home-content-top'));
    expect(cap, findsOneWidget);
    final decoration =
        tester.widget<DecoratedBox>(cap).decoration as BoxDecoration;
    expect(decoration.borderRadius,
        const BorderRadius.vertical(top: Radius.circular(24)));
    expect(
        tester.getTopLeft(find.text('Daily check-in')).dy -
            tester.getTopLeft(cap).dy,
        greaterThanOrEqualTo(24));
  });

  testWidgets('AI Coach entry reserves space and uses a compact mascot',
      (tester) async {
    await tester.pumpWidget(createWidgetUnderTest());
    await tester.pumpAndSettle();

    final button = find.byKey(const ValueKey('home-ai-entry'));
    expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    final image = tester.widget<Image>(
        find.descendant(of: button, matching: find.byType(Image)));
    expect(image.width, 56);
    expect(tester.widget<FloatingActionButton>(button).tooltip, 'AI Coach');
    expect(find.descendant(of: button, matching: find.byType(Image)),
        findsOneWidget);
  });

  testWidgets(
      'gym entry scan shortcut is beside notifications and opens its action',
      (tester) async {
    var scans = 0;
    await tester
        .pumpWidget(createWidgetUnderTest(onScanGymEntry: () => scans++));
    await tester.pumpAndSettle();
    final scan = find.byTooltip('Scan gym entry QR');
    final bell = find.byTooltip('Notifications');
    expect(scan.hitTestable(), findsOneWidget);
    expect(tester.getCenter(scan).dx, lessThan(tester.getCenter(bell).dx));
    await tester.tap(scan);
    expect(scans, 1);
  });
  testWidgets('home section headings have consistent content spacing',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(createWidgetUnderTest());
    await tester.pumpAndSettle();

    final weeklyTitle = find.text('Weekly progress');
    final recentTitle = find.text('Recent activity');
    final quickTitle = find.text('Quick access');
    final weeklyCard = find.byType(HomeWeeklyActivity);
    final recentCard = find
        .ancestor(
            of: find.text('Loading saved activity…'),
            matching: find.byType(Panel))
        .first;
    final grid = find.byType(GridView);
    double gap(Finder title, Finder content) =>
        tester.getTopLeft(content).dy - tester.getBottomLeft(title).dy;
    expect(gap(weeklyTitle, weeklyCard), moreOrLessEquals(10, epsilon: 0.01));
    expect(gap(recentTitle, recentCard), inInclusiveRange(8, 32));
    expect(gap(quickTitle, grid), moreOrLessEquals(10, epsilon: 0.01));
    final title = tester.widget<Text>(quickTitle);
    expect(title.style!.fontSize, greaterThanOrEqualTo(16));
    expect(title.style!.fontWeight, anyOf(FontWeight.w600, FontWeight.w700));
    expect(title.style!.fontFamily, 'BarlowCondensed');
  });

  testWidgets(
      'Member Home header contains exactly ONE notification bell icon that opens notifications',
      (tester) async {
    var notificationsOpened = false;

    await tester.pumpWidget(createWidgetUnderTest(
      onOpenNotifications: () => notificationsOpened = true,
    ));
    await tester.pumpAndSettle();

    final bellFinder = find.byIcon(Icons.notifications_none_rounded);
    expect(bellFinder, findsOneWidget);
    expect(find.byIcon(Icons.notifications_active_outlined), findsNothing);

    await tester.tap(bellFinder);
    await tester.pumpAndSettle();
    expect(notificationsOpened, isTrue);
  });

  testWidgets(
      'the bell shows the unread count and caps the visual label at 99+',
      (tester) async {
    final unread = ValueNotifier(0);
    addTearDown(unread.dispose);
    var taps = 0;
    await tester.pumpWidget(createWidgetUnderTest(
      onOpenNotifications: () => taps++,
      unreadNotifications: unread,
    ));
    expect(find.byTooltip('Notifications'), findsOneWidget);
    expect(find.byType(Badge), findsNothing);

    unread.value = 4;
    await tester.pump();
    expect(find.byTooltip('Notifications, 4 unread'), findsOneWidget);
    expect(find.widgetWithText(Badge, '4'), findsOneWidget);
    expect(find.byType(Badge), findsOneWidget);
    expect(find.byIcon(Icons.notifications_none_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.notifications_none_rounded));
    expect(taps, 1);

    unread.value = 104;
    await tester.pump();
    expect(find.byTooltip('Notifications, 104 unread'), findsOneWidget);
    expect(find.widgetWithText(Badge, '99+'), findsOneWidget);

    unread.value = 0;
    await tester.pump();
    expect(find.byType(Badge), findsNothing);
  });

  testWidgets(
      'Narrow screen (360x640) with 1.5x font scale renders Daily Check-in claim action cleanly without overlap',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var claimTriggered = false;
    final now = DateTime.now().millisecondsSinceEpoch;
    final checkInState = AppCheckInState(
      status: AppCheckInStatus.ready,
      snapshot: AppCheckInSnapshot(
        scope: SessionScope(userId: 'm1', organizationId: 'gym1'),
        policyVersion: '1.0',
        timezone: 'Asia/Kuala_Lumpur',
        balance: 300,
        currentStreak: 5,
        longestStreak: 10,
        claimedToday: false,
        pointsPerClaim: 10,
        today: '2026-10-31',
        totalClaims: 15,
        serverNowMillis: now,
        nextResetMillis: now + 86400000,
        days: const [
          AppCheckInDay('2026-10-26', true),
          AppCheckInDay('2026-10-27', true),
          AppCheckInDay('2026-10-28', true),
          AppCheckInDay('2026-10-29', true),
          AppCheckInDay('2026-10-30', true),
          AppCheckInDay('2026-10-31', false),
          AppCheckInDay('2026-11-01', false),
        ],
        recentClaims: const [],
        badges: const [],
      ),
    );

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(360, 640),
          textScaler: TextScaler.linear(1.5),
        ),
        child: createWidgetUnderTest(
          appCheckIn: checkInState,
          onAppClaim: () async {
            claimTriggered = true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(FloatingActionButton), findsOneWidget);
    expect(find.byKey(const ValueKey('home-ai-entry')), findsOneWidget);

    final claimTextFinder = find.text('Claim +10');
    await tester.ensureVisible(claimTextFinder);
    await tester.pumpAndSettle();

    expect(claimTextFinder, findsOneWidget);

    await tester.tap(claimTextFinder);
    await tester.pumpAndSettle();
    expect(claimTriggered, isTrue);
  });
}
