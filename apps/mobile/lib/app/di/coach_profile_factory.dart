import '../../infrastructure/firebase/firebase_function_transport.dart';
import '../../navigation/session_host.dart';
import '../../infrastructure/firebase/firebase_module9_repository.dart';
import '../../infrastructure/firebase/firebase_google_integration.dart';
import '../../infrastructure/android_coach_statement_exporter.dart';
import 'package:flutter/material.dart';
import '../../features/coaching/presentation/shared/unread_chat_icon.dart';
import 'package:cloud_functions/cloud_functions.dart';
import '../../infrastructure/firebase/firebase_consultation_notes_repository.dart';
import '../../infrastructure/firebase/firebase_coach_booking_cancellation_repository.dart';
import '../../infrastructure/firebase/firebase_client_posture_repository.dart';
import '../../features/analytics/presentation/coach/live_coach_earnings_view.dart';
import '../../features/coaching/presentation/coach/client_posture_screen.dart';
import '../../features/coaching/presentation/coach/coach_session_details_screen.dart';
import '../../features/coaching/presentation/coach/consultation_notes_screen.dart';
import '../../features/coaching/presentation/shared/persisted_booking_presentation.dart';
import 'package:gainpath_domain/gainpath_domain.dart'
    show AuthSession, PersistedBookingRecord, SessionScope;
import 'package:gainpath_domain/identity.dart';
import 'package:gainpath_domain/coaching.dart';
import '../../infrastructure/firebase/firebase_coach_profile_repository.dart';
import '../../infrastructure/firebase/firebase_coach_directory_repository.dart';
import '../../infrastructure/firebase/firebase_coach_availability_repository.dart';
import '../../features/coaching/presentation/coach/availability_screens.dart';
import '../../features/coaching/presentation/shared/live_coach_schedule_view.dart';
import '../shells/coach_shell.dart';
import '../../features/coaching/presentation/member/browse_coaches_screen.dart';
import '../../features/coaching/presentation/shared/live_coach_directory_views.dart';
import '../../features/coaching/presentation/shared/pair_chat_screen.dart';
import 'coach_module8_dependencies.dart';
import '../../features/coaching/presentation/shared/live_booking_list_view.dart';
import 'booking_factory.dart';
import '../../infrastructure/firebase/firebase_coach_account_repository.dart';
import '../../infrastructure/firebase/firebase_booking_communication_repository.dart';
import '../../features/identity/application/coach_account_gateway.dart';

typedef CoachProfileFactory = CoachProfileRepository Function(
    SessionScope, bool Function());
typedef CoachAccountFactory = CoachAccountGateway Function(
    SessionScope, bool Function());
typedef CoachDirectoryFactory = CoachDirectoryRepository Function(
    SessionScope, bool Function());
typedef CoachAvailabilityFactory = CoachAvailabilityRepository Function(
    SessionScope, bool Function());

Widget buildFirebaseCoachShell(AuthSession session,
        {CoachProfileFactory? factory,
        CoachAccountFactory? accountFactory,
        CoachAvailabilityFactory? availabilityFactory,
        BookingListFactory? bookingListFactory}) =>
    CoachSessionHost(
        key: ObjectKey(session),
        session: session,
        builder: (context, isCurrent) {
          final account = accountFactory?.call(session.scope, isCurrent) ??
              FirebaseCoachAccountRepository(
                  scope: session.scope, isCurrent: isCurrent);
          return CoachShell(
              module8: CoachModule8Dependencies(
                  account: account,
                  profile: factory?.call(session.scope, isCurrent) ??
                      FirebaseCoachProfileRepository(
                          scope: session.scope, isCurrent: isCurrent)),
              initialIndex: 0,
              restrictUnsupportedWorkflows: true,
              liveRosterBuilder: (_) => LiveBookingListView(
                  loadGroupClasses: () async {
                    if (!isCurrent()) throw StateError('Coach session changed');
                    final result = await firebaseCallable('groupClassesCommand').call({
                      'schemaVersion': 1, 'action': 'coachList',
                      'organizationId': session.organizationId,
                    });
                    if (!isCurrent()) throw StateError('Coach session changed');
                    return Map<String, dynamic>.from(result.data as Map);
                  },
                  loadGroupClassDetail: (classId) async {
                    if (!isCurrent()) throw StateError('Coach session changed');
                    final result = await firebaseCallable('groupClassesCommand').call({
                      'schemaVersion': 1, 'action': 'detail', 'id': classId,
                      'organizationId': session.organizationId,
                    });
                    if (!isCurrent()) throw StateError('Coach session changed');
                    return Map<String, dynamic>.from(result.data as Map);
                  },
                  markGroupClassAttendance: (classId, memberId, status, requestId) async {
                    if (!isCurrent()) throw StateError('Coach session changed');
                    await firebaseCallable('groupClassesCommand').call({
                      'schemaVersion': 1, 'action': 'attendance', 'id': classId,
                      'memberId': memberId, 'status': status, 'requestId': requestId,
                      'organizationId': session.organizationId,
                    });
                  },
                  notes: FirebaseConsultationNotesRepository(
                      scope: session.scope, isCurrent: isCurrent),
                  coachCancellation: FirebaseCoachBookingCancellationRepository(
                      scope: session.scope, isCurrent: isCurrent),
                  posture: FirebaseClientPostureRepository(
                      scope: session.scope, isCurrent: isCurrent),
                  communication: FirebaseBookingCommunicationRepository(
                      scope: session.scope, isCurrent: isCurrent),
                  title: 'Roster',
                  coachId: session.userId,
                  repository:
                      createBookingList(session, isCurrent, bookingListFactory),
                  isCurrent: isCurrent),
              liveAvailabilityBuilder: (_) => AvailabilityScreen(
                  loadBranchNames: account is CoachAccountMetricsSource
                      ? () async =>
                          (await (account as CoachAccountMetricsSource).loadMetrics())
                              .branchNames
                      : null,
                  googleIntegration:
                      firebaseGoogleIntegration(session.scope, isCurrent),
                  liveRepository:
                      availabilityFactory?.call(session.scope, isCurrent) ??
                          FirebaseCoachAvailabilityRepository(
                              scope: session.scope, isCurrent: isCurrent),
                  coachId: session.userId,
                  isCurrent: isCurrent),
              liveEarningsBuilder: (_) => LiveCoachEarningsView(
                  performance: FirebaseModule9Repository(
                      scope: session.scope, isCurrent: isCurrent),
                  exportReportPdf: (report) async {
                    if (!isCurrent()) return false;
                    return const AndroidCoachStatementExporter()
                        .saveReport(report);
                  },
                  cancelExport: const AndroidCoachStatementExporter().cancel,
                  scope: session.scope,
                  isCurrent: isCurrent,
                  coachId: session.userId,
                  bookingListRepo: createBookingList(session, isCurrent, bookingListFactory),
                  sessionDetailsBuilder: (context, record) => _performanceSessionDetails(context, session.scope, isCurrent, record),
                  bookingMapper: persistedBookingPresentation));
        });

Widget _performanceSessionDetails(BuildContext context, SessionScope scope,
    bool Function() isCurrent, PersistedBookingRecord record) {
  if (!isCurrent()) return const SizedBox.shrink();
  final booking = persistedBookingPresentation(record);
  void open(Widget page) {
    if (context.mounted && isCurrent()) {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    }
  }

  return CoachSessionDetailsScreen(
    messageIcon: UnreadChatIcon(
        repository: FirebaseBookingCommunicationRepository(
            scope: scope, isCurrent: isCurrent),
        isCurrent: isCurrent,
        peerId: record.memberId),
    booking: booking,
    record: record,
    live: true,
    onNotes: () => open(ConsultationNotesScreen(
        isCoach: true,
        booking: booking,
        repository: FirebaseConsultationNotesRepository(
            scope: scope, isCurrent: isCurrent),
        isCurrent: isCurrent)),
    onPosture: () => open(ClientPostureScreen(
        name: booking.memberName,
        memberId: record.memberId,
        bookingId: record.bookingId,
        repository: FirebaseClientPostureRepository(
            scope: scope, isCurrent: isCurrent))),
    onMessage: () => open(PairChatScreen(
        repository: FirebaseBookingCommunicationRepository(
            scope: scope, isCurrent: isCurrent),
        isCurrent: isCurrent,
        ownRole: 'coach',
        bookingId: booking.id)),
  );
}

Widget buildFirebaseCoachDirectory(AuthSession session,
        {CoachDirectoryFactory? factory,
        CoachAvailabilityFactory? availabilityFactory,
        BookingServicesFactory? bookingFactory,
        BookingListFactory? bookingListFactory,
        VoidCallback? onOpenGroupClasses}) =>
    CoachSessionHost(
        key: ObjectKey(session),
        session: session,
        builder: (context, isCurrent) {
          final repository = factory?.call(session.scope, isCurrent) ??
              FirebaseCoachDirectoryRepository(
                  scope: session.scope, isCurrent: isCurrent);
          return BrowseCoachesScreen(
              messagesIcon: UnreadChatIcon(
                  repository: FirebaseBookingCommunicationRepository(
                      scope: session.scope, isCurrent: isCurrent),
                  isCurrent: isCurrent),
              onOpenGroupClasses: onOpenGroupClasses,
              loadBranches: factory == null
                  ? () async {
                      final names = <String, String>{};
                      final seen = <String>{};
                      String? cursor;
                      do {
                        if (!isCurrent()) return <String, String>{};
                        final result = await FirebaseFunctions.instanceFor(
                                region: 'asia-southeast1')
                            .httpsCallable('branchManagementCommand')
                            .call({
                          'action': 'list',
                          'organizationId': session.scope.organizationId,
                          if (cursor != null) 'afterId': cursor
                        });
                        final data = result.data as Map;
                        for (final row in data['records'] as List) {
                          if (row['status'] == 'active') {
                            names[row['branchId'] as String] =
                                row['displayName'] as String;
                          }
                        }
                        cursor = data['nextAfterId'] as String?;
                        if (cursor != null && !seen.add(cursor))
                          throw StateError('Branch page did not advance');
                      } while (cursor != null);
                      return names;
                    }
                  : null,
              loadSelectedBranch: factory == null
                  ? () async {
                      if (!isCurrent()) return null;
                      final result = await FirebaseFunctions.instanceFor(
                              region: 'asia-southeast1')
                          .httpsCallable('branchManagementCommand')
                          .call({
                        'action': 'list',
                        'organizationId': session.scope.organizationId
                      });
                      if (!isCurrent() || result.data is! Map) return null;
                      return (result.data as Map)['selectedBranchId']
                          as String?;
                    }
                  : null,
              enforceMembership: factory == null,
              onMessages: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                      builder: (_) => PairChatInboxScreen(
                          repository: FirebaseBookingCommunicationRepository(
                              scope: session.scope, isCurrent: isCurrent),
                          isCurrent: isCurrent,
                          ownRole: 'member',
                          onBookAgain: (coachId) =>
                              openMemberBooking(context, session, coachId)))),
              live: true,
              liveRepository: repository,
              isCurrent: isCurrent,
              bookingsBuilder: (tabContext) => buildBookingListContent(
                  tabContext, session, isCurrent,
                  factory: bookingListFactory, embedded: true),
              onOpenPublished: (id) => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => CoachSessionHost(
                          session: session,
                          builder: (_, current) => LiveCoachDetailView(coachId: id, repository: repository, onOpenBooking: () => openMemberBooking(context, session, id, factory: bookingFactory, listFactory: bookingListFactory), onOpenSchedule: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CoachSessionHost(session: session, builder: (_, scheduleCurrent) => LiveCoachScheduleView(coachId: id, onOpenBooking: () => openMemberBooking(context, session, id, factory: bookingFactory, listFactory: bookingListFactory), repository: availabilityFactory?.call(session.scope, scheduleCurrent) ?? FirebaseCoachAvailabilityRepository(scope: session.scope, isCurrent: scheduleCurrent), isCurrent: scheduleCurrent)))), isCurrent: () => current() && isCurrent())))));
        });
