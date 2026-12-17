import 'legacy_fyp_admin_integration.dart';
import 'package:flutter/widgets.dart';
import '../../infrastructure/firebase/firebase_google_integration.dart';
import '../../infrastructure/firebase/firebase_unified_admin.dart';
import '../../infrastructure/firebase/unified_admin_directories.dart';
import '../../infrastructure/firebase/unified_admin_content.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gainpath_domain/analytics.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_domain/content.dart';
import 'package:gainpath_domain/gamification.dart';
import 'package:gainpath_domain/identity.dart';
import 'package:gainpath_domain/membership.dart';
import 'package:gainpath_domain/recommendation.dart';
import 'package:gainpath_domain/workout.dart';
import 'package:gainpath_domain/gainpath_domain.dart'
    show AuthSession, SessionScope, BookingListRepository;
import '../../infrastructure/firebase/firebase_booking_list_repository.dart';
import '../../infrastructure/firebase/firebase_exercise_catalog_repository.dart';
import '../../infrastructure/firebase/firebase_routine_template_repository.dart';
import '../../infrastructure/firebase/firebase_coach_profile_admin_repository.dart';
import '../../infrastructure/firebase/firebase_coach_availability_repository.dart';
import 'package:gainpath_identity/gainpath_identity.dart';
import 'catalog_edit_session_guard.dart';
import '../../infrastructure/firebase/firebase_announcement_repository.dart';
import '../../infrastructure/firebase/firebase_chatbot_disclaimer_repository.dart';
import '../../infrastructure/firebase/firebase_compliance_document_repository.dart';
import '../../infrastructure/firebase/firebase_admin_account_contact_repository.dart';
import '../../infrastructure/firebase/firebase_equipment_repository.dart';
import '../../infrastructure/local/equipment_image_picker.dart';
import '../../infrastructure/local/equipment_video_picker.dart';
import '../../infrastructure/local/account_photo_picker.dart';
import '../../infrastructure/firebase/firebase_admin_member_directory_repository.dart';
import '../../infrastructure/firebase/firebase_reward_catalog_repository.dart';
import '../../infrastructure/firebase/firebase_mini_game_content_repository.dart';
import '../../infrastructure/firebase/firebase_mini_game_reward_configuration_repository.dart';
import '../../infrastructure/firebase/firebase_facility_settings_repository.dart';
import 'admin_presentation_dependencies.dart';
import '../../features/analytics/application/admin_reporting_gateway.dart';
import '../../features/workout/domain/admin_workout_program_repository.dart';
import '../../infrastructure/firebase/firebase_admin_workout_program_repository.dart';

/// Session-scoped Firebase data access with neutral unavailable capabilities.
class AppRepositories extends StatefulWidget {
  const AppRepositories({
    Key? key,
    required Widget child,
    AuthSession? session,
  }) : this.injected(key: key, child: child, session: session);

  /// Explicit test/development composition may deliberately supply fakes.
  const AppRepositories.injected({
    super.key,
    required this.child,
    this.session,
    this.tutorialRepositoryFactory,
    this.routineRepositoryFactory,
    this.coachRepositoryFactory,
    this.coachAvailabilityFactory,
    this.bookingListFactory,
    this.accountContactFactory,
    this.memberDirectoryFactory,
    this.rewardCatalogFactory,
    this.miniGameContentFactory,
    this.facilitySettingsFactory,
    this.reportingGatewayFactory,
    this.workoutProgramFactory,
  });
  final Widget child;
  final AuthSession? session;
  final ReportingGatewayFactory? reportingGatewayFactory;
  final AdminWorkoutProgramRepository Function(SessionScope, bool Function())?
      workoutProgramFactory;
  final TutorialRepository Function(SessionScope)? tutorialRepositoryFactory;
  final RoutineTemplateRepository Function(SessionScope, TutorialRepository)?
      routineRepositoryFactory;
  final CoachProfileAdminRepository Function(SessionScope, bool Function())?
      coachRepositoryFactory;
  final CoachAvailabilityRepository Function(SessionScope, bool Function())?
      coachAvailabilityFactory;
  final BookingListRepository Function(SessionScope, bool Function())?
      bookingListFactory;
  final AdminAccountContactRepository Function(SessionScope, bool Function())?
      accountContactFactory;
  final AdminMemberDirectoryRepository Function(SessionScope, bool Function())?
      memberDirectoryFactory;
  final RewardCatalogRepository Function(SessionScope, bool Function())?
      rewardCatalogFactory;
  final MiniGameContentRepository Function(SessionScope, bool Function())?
      miniGameContentFactory;
  final FacilitySettingsRepository Function(SessionScope, bool Function())?
      facilitySettingsFactory;

  @override
  State<AppRepositories> createState() => _AppRepositoriesState();
}

class _AppRepositoriesState extends State<AppRepositories> {
  CatalogEditSessionGuard? _catalogGuard;
  CatalogEditSessionGuard? _routineGuard;
  CatalogEditSessionGuard? _coachGuard;
  CatalogEditSessionGuard? _availabilityGuard;
  CatalogEditSessionGuard? _bookingGuard;
  CatalogEditSessionGuard? _announcementGuard;
  CatalogEditSessionGuard? _disclaimerGuard;
  CatalogEditSessionGuard? _complianceGuard;
  CatalogEditSessionGuard? _accountContactGuard;
  CatalogEditSessionGuard? _memberDirectoryGuard;
  CatalogEditSessionGuard? _rewardGuard;
  CatalogEditSessionGuard? _miniGameGuard;
  CatalogEditSessionGuard? _miniGameRewardGuard;
  CatalogEditSessionGuard? _facilityGuard;
  CatalogEditSessionGuard? _programGuard;
  AdminWorkoutProgramRepository _createPrograms(SessionScope scope) {
    _programGuard = _buildSessionGuard();
    return widget.workoutProgramFactory
            ?.call(scope, _programGuard!.isCurrent) ??
        ((!legacyFypAdminIntegration || scope.datasetScope != null) ? FirebaseAdminWorkoutProgramRepository(scope:scope,isCurrent:_programGuard!.isCurrent) :
          UnifiedAdminPrograms(UnifiedAdminTransport(scope:scope,isCurrent:_programGuard!.isCurrent),FirebaseAdminWorkoutProgramRepository(scope:scope,isCurrent:_programGuard!.isCurrent)));
  }

  CatalogEditSessionGuard _buildSessionGuard() {
    AuthBloc? auth;
    try {
      auth = context.read<AuthBloc?>();
    } catch (_) {
      auth = null;
    }
    return CatalogEditSessionGuard(
      expected: widget.session!,
      current: () =>
          auth?.state ?? const AuthState(status: AuthStatus.signedOut),
      changes: auth?.stream ?? const Stream.empty(),
    );
  }

  FacilitySettingsRepository _createFacilitySettings(SessionScope scope) {
    _facilityGuard = _buildSessionGuard();
    return widget.facilitySettingsFactory
            ?.call(scope, _facilityGuard!.isCurrent) ??
        FirebaseFacilitySettingsRepository(
            scope: scope, isCurrent: _facilityGuard!.isCurrent);
  }

  RewardCatalogRepository _createRewardCatalog(SessionScope scope) {
    _rewardGuard = _buildSessionGuard();
    return widget.rewardCatalogFactory?.call(scope, _rewardGuard!.isCurrent) ??
        FirebaseRewardCatalogRepository(
            scope: scope, isCurrent: _rewardGuard!.isCurrent);
  }

  MiniGameContentRepository _createMiniGameContent(SessionScope scope) {
    _miniGameGuard = _buildSessionGuard();
    return widget.miniGameContentFactory
            ?.call(scope, _miniGameGuard!.isCurrent) ??
        FirebaseMiniGameContentRepository(
            scope: scope, isCurrent: _miniGameGuard!.isCurrent);
  }

  MiniGameRewardConfigurationRepository _createMiniGameRewards(
      SessionScope scope) {
    _miniGameRewardGuard = _buildSessionGuard();
    return FirebaseMiniGameRewardConfigurationRepository(
        scope: scope, isCurrent: _miniGameRewardGuard!.isCurrent);
  }

  AdminMemberDirectoryRepository _createMemberDirectory(SessionScope scope) {
    _memberDirectoryGuard = _buildSessionGuard();
    return widget.memberDirectoryFactory
            ?.call(scope, _memberDirectoryGuard!.isCurrent) ??
        ((!legacyFypAdminIntegration || scope.datasetScope != null) ? FirebaseAdminMemberDirectoryRepository(scope:scope,isCurrent:_memberDirectoryGuard!.isCurrent) :
          UnifiedAdminMemberDirectory(UnifiedAdminTransport(scope:scope,isCurrent:_memberDirectoryGuard!.isCurrent),FirebaseAdminMemberDirectoryRepository(scope:scope,isCurrent:_memberDirectoryGuard!.isCurrent)));
  }

  AdminAccountContactRepository _createAccountContact(SessionScope scope) {
    _accountContactGuard = _buildSessionGuard();
    if (widget.accountContactFactory != null) {
      return widget.accountContactFactory!(
          scope, _accountContactGuard!.isCurrent);
    }
    return FirebaseAdminAccountContactRepository(
        scope: scope, isCurrent: _accountContactGuard!.isCurrent);
  }

  ComplianceDocumentRepository _createCompliance(SessionScope scope) {
    _complianceGuard = _buildSessionGuard();
    return FirebaseComplianceDocumentRepository(
        scope: scope, isCurrent: _complianceGuard!.isCurrent);
  }

  ChatbotDisclaimerRepository _createDisclaimer(SessionScope scope) {
    _disclaimerGuard = _buildSessionGuard();
    return FirebaseChatbotDisclaimerRepository(
        scope: scope, isCurrent: _disclaimerGuard!.isCurrent);
  }

  CatalogEditSessionGuard? _equipmentGuard;
  EquipmentRepository _createEquipment(SessionScope scope) {
    _equipmentGuard = _buildSessionGuard();
    return FirebaseEquipmentRepository(
        scope: scope, isCurrent: _equipmentGuard!.isCurrent);
  }

  ContentRepository _createAnnouncements(SessionScope scope) {
    _announcementGuard = _buildSessionGuard();
    return FirebaseAnnouncementRepository(
        scope: scope, isCurrent: _announcementGuard!.isCurrent);
  }

  BookingListRepository _createBookingList(SessionScope scope) {
    _bookingGuard = _buildSessionGuard();
    return widget.bookingListFactory?.call(scope, _bookingGuard!.isCurrent) ??
        FirebaseBookingListRepository(
            scope: scope, isCurrent: _bookingGuard!.isCurrent,unifiedReads: legacyFypAdminIntegration && scope.datasetScope == null);
  }

  CoachAvailabilityRepository _createAvailability(SessionScope scope) {
    _availabilityGuard = _buildSessionGuard();
    return widget.coachAvailabilityFactory
            ?.call(scope, _availabilityGuard!.isCurrent) ??
        FirebaseCoachAvailabilityRepository(
            scope: scope, isCurrent: _availabilityGuard!.isCurrent,unifiedReads: legacyFypAdminIntegration && scope.datasetScope == null);
  }

  CoachProfileAdminRepository _createCoachDirectory(SessionScope scope) {
    _coachGuard = _buildSessionGuard();
    return widget.coachRepositoryFactory?.call(scope, _coachGuard!.isCurrent) ??
        ((!legacyFypAdminIntegration || scope.datasetScope != null) ? FirebaseCoachProfileAdminRepository(scope:scope,isCurrent:_coachGuard!.isCurrent) :
          UnifiedAdminCoachDirectory(UnifiedAdminTransport(scope:scope,isCurrent:_coachGuard!.isCurrent),FirebaseCoachProfileAdminRepository(scope:scope,isCurrent:_coachGuard!.isCurrent)));
  }

  TutorialRepository _createCatalog(SessionScope scope) {
    final factory = widget.tutorialRepositoryFactory;
    if (factory != null) return factory(scope);
    _catalogGuard = _buildSessionGuard();
    return FirebaseExerciseCatalogRepository(
        scope: scope, isSessionCurrent: _catalogGuard!.isCurrent);
  }

  RoutineTemplateRepository _createRoutines(
      SessionScope scope, TutorialRepository catalog) {
    final factory = widget.routineRepositoryFactory;
    if (factory != null) return factory(scope, catalog);
    _routineGuard = _buildSessionGuard();
    final canonical=FirebaseRoutineTemplateRepository(
        scope: scope,
        exerciseCatalog: catalog,
        isSessionCurrent: _routineGuard!.isCurrent);
    return !legacyFypAdminIntegration || scope.datasetScope != null ? canonical : UnifiedAdminRoutines(UnifiedAdminTransport(scope:scope,isCurrent:_routineGuard!.isCurrent),canonical,catalog);
  }

  @override
  void dispose() {
    _catalogGuard?.dispose();
    _routineGuard?.dispose();
    _coachGuard?.dispose();
    _availabilityGuard?.dispose();
    _bookingGuard?.dispose();
    _announcementGuard?.dispose();
    _disclaimerGuard?.dispose();
    _complianceGuard?.dispose();
    _accountContactGuard?.dispose();
    _memberDirectoryGuard?.dispose();
    _rewardGuard?.dispose();
    _miniGameGuard?.dispose();
    _miniGameRewardGuard?.dispose();
    _facilityGuard?.dispose();
    _equipmentGuard?.dispose();
    _programGuard?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.session == null) return widget.child;
    final scope = widget.session!.scope;
    AuthBloc? auth;
    try {
      auth = context.read<AuthBloc?>();
    } catch (_) {
      auth = null;
    }
    bool isCurrent() => auth != null && auth.state.session == widget.session;
    final deps = AdminPresentationDependencies.fromScope(
      scope: scope,
      isCurrent: isCurrent,
      session: widget.session,
      reportingFactory: widget.reportingGatewayFactory,
    );
    return MultiRepositoryProvider(providers: [
      RepositoryProvider<AdminPresentationDependencies>.value(value: deps),
      RepositoryProvider<AdminReportingGateway>.value(
          value: deps.reportingGateway),
      RepositoryProvider<AnalyticsRepository>.value(value: deps.analytics),
      RepositoryProvider<RecommendationRepository>.value(
          value: deps.recommendation),
      RepositoryProvider<MembershipRepository>.value(value: deps.membership),
      RepositoryProvider<BookingRepository>.value(value: deps.booking),
      RepositoryProvider<AvailabilityRepository>.value(
          value: deps.availability),
      RepositoryProvider<CoachRepository>.value(value: deps.coach),
      RepositoryProvider<UserAccountRepository>.value(value: deps.userAccount),
      RepositoryProvider<GoogleIntegrationRepository>(
          create: (_) => firebaseGoogleIntegration(scope, isCurrent)),
      RepositoryProvider<FacilitySettingsRepository>(
          create: (_) => _createFacilitySettings(scope)),
      RepositoryProvider<RewardCatalogRepository>(
          create: (_) => _createRewardCatalog(scope)),
      RepositoryProvider<MiniGameContentRepository>(
          create: (_) => _createMiniGameContent(scope)),
      RepositoryProvider<MiniGameRewardConfigurationRepository>(
          create: (_) => _createMiniGameRewards(scope)),
      RepositoryProvider<AdminWorkoutProgramRepository>(
          create: (_) => _createPrograms(scope)),
      RepositoryProvider<AdminMemberDirectoryRepository>(
          create: (_) => _createMemberDirectory(scope)),
      RepositoryProvider<AccountPhotoPicker>(
          create: (_) => LocalAccountPhotoPicker()),
      RepositoryProvider<AdminAccountContactRepository>(
          create: (_) => _createAccountContact(scope)),
      RepositoryProvider<ComplianceDocumentRepository>(
          create: (_) => _createCompliance(scope)),
      RepositoryProvider<ChatbotDisclaimerRepository>(
          create: (_) => _createDisclaimer(scope)),
      RepositoryProvider<EquipmentVideoPicker>(
          create: (_) => LocalEquipmentVideoPicker()),
      RepositoryProvider<EquipmentImagePicker>(
          create: (_) => LocalEquipmentImagePicker()),
      RepositoryProvider<EquipmentRepository>(
          create: (_) => _createEquipment(scope)),
      RepositoryProvider<ContentRepository>(
          create: (_) => _createAnnouncements(scope)),
      RepositoryProvider<BookingListRepository>(
          create: (_) => _createBookingList(scope)),
      RepositoryProvider<CoachAvailabilityRepository>(
          create: (_) => _createAvailability(scope)),
      RepositoryProvider<CoachProfileAdminRepository>(
          create: (_) => _createCoachDirectory(scope)),
      RepositoryProvider<TutorialRepository>(
          create: (_) => _createCatalog(scope)),
      RepositoryProvider<RoutineTemplateRepository>(
          create: (context) =>
              _createRoutines(scope, context.read<TutorialRepository>())),
    ], child: widget.child);
  }
}
