import '../../features/analytics/presentation/member/goal_progress_screen.dart';
import 'package:gainpath_identity/gainpath_identity.dart'
    show FitnessProfileCubit;
import '../../features/identity/presentation/member/goals_screen.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'dart:math' as math;
import 'member_home_activity.dart';
import 'member_home_data.dart';
import '../../features/gamification/application/rewards_feature_host.dart';
import '../di/chatbot_factory.dart';
import '../../features/gamification/application/app_check_in_cubit.dart';
import '../../features/gamification/presentation/member/app_check_in_card.dart';
import '../../features/gamification/presentation/member/daily_check_in_claim_button.dart';
import 'package:gainpath_domain/analytics.dart';
import 'package:gainpath_domain/gainpath_domain.dart' as domain
    show BookingStatus;
import 'package:gainpath_domain/gainpath_domain.dart' show FitnessGoal;
import '../../features/workout/data/published_routine.dart';
import '../../features/workout/domain/routine_attempt.dart';
import 'package:flutter/material.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:gainpath_mobile/infrastructure/platform/branch_location.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../features/gamification/application/gamification_bloc.dart';
import 'package:gainpath_domain/gamification.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import '../routing/workout_prep_route.dart';
import '../../features/workout/presentation/member/equipment_scanner_screen.dart';
import '../../features/analytics/presentation/shared/progress_dashboard_screen.dart';
import '../../features/chatbot/presentation/member/chatbot_screen.dart';
import '../../features/chatbot/presentation/member/saved_advice_screen.dart';
import '../../features/gamification/presentation/member/gamification_dashboard_screen.dart';
import '../../features/gamification/presentation/member/leaderboard_screen.dart';
import '../../features/gamification/presentation/member/mini_games_screen.dart';
import '../../features/coaching/presentation/member/booking_schedule_screen.dart';
import '../../features/coaching/presentation/member/browse_coaches_screen.dart';
import '../../features/membership/presentation/shared/membership_dashboard_screen.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gainpath_domain/identity.dart';
import 'package:gainpath_domain/workout.dart';
import 'package:gainpath_domain/gainpath_domain.dart'
    show AuthSession, FitnessProfile, PersistedBookingRecord;

/// Member landing screen — the hub every other member flow is reachable
/// from. It carries the daily check-in prompt (AD-M3.2), the broadcast
/// banner (AD-M11.4), the primary entry into the tracked-workout flow
/// (AD-M2.2), and a quick-action grid so the high-frequency destinations
/// are one tap away rather than buried behind a tab.
///
/// The AI coach sits on a persistent floating action button here rather
/// than in the app bar, matching the design direction's note that
/// consulting it is usually prompted by something already on screen.
class MemberHomeScreen extends StatefulWidget {
  const MemberHomeScreen(
      {super.key,
      this.liveSession,
      this.appCheckIn,
      this.onAppClaim,
      this.onRefreshCheckIn,
      this.onOpenCoachingUpdates,
      this.liveProfile,
      this.publishedRoutine,
      this.routineStatusMessage,
      this.onStartWorkout,
      this.localProgress,
      this.routineProgress,
      this.onOpenRoutineHistory,
      this.onOpenRoutine,
      this.progressError,
      this.progressWarnings = const [],
      this.onRefreshProgress,
      this.onRefreshRoutines,
      this.upcomingClasses,
      this.onRefreshClasses,
      this.recommendations,
      this.onRefreshAnnouncements,
      this.onOpenRewards,
      this.onOpenProgress,
      this.onOpenHistory,
      this.onOpenEquipment,
      this.onOpenCoaches,
      this.onOpenBookings,
      this.onOpenNotifications,
      this.onScanGymEntry,
      this.unreadNotifications,
      this.onOpenWorkout,
      this.onOpenPlan,
      this.onLoadUpcomingCoaching});

  final AuthSession? liveSession;
  final AppCheckInState? appCheckIn;
  final Future<void> Function()? onAppClaim, onRefreshCheckIn;
  final VoidCallback? onOpenCoachingUpdates;
  final FitnessProfile? liveProfile;
  final PublishedRoutine? publishedRoutine;
  final String? routineStatusMessage;
  final VoidCallback? onStartWorkout;
  final MemberLocalProgress? localProgress;
  final RoutineProgress? routineProgress;
  final VoidCallback? onOpenRoutineHistory;
  final void Function(RoutineAttempt)? onOpenRoutine;
  final String? progressError;
  final List<String> progressWarnings;
  final Future<void> Function()? onRefreshProgress;
  final Future<void> Function()? onRefreshRoutines;
  final Widget? upcomingClasses;
  final Future<void> Function()? onRefreshClasses;
  final Widget? recommendations;
  final Future<void> Function()? onRefreshAnnouncements;
  final VoidCallback? onOpenProgress, onOpenHistory, onOpenRewards;
  final VoidCallback? onOpenPlan;
  final Future<PersistedBookingRecord?> Function()? onLoadUpcomingCoaching;
  final VoidCallback? onOpenNotifications;
  final VoidCallback? onScanGymEntry;
  final ValueListenable<int>? unreadNotifications;
  final VoidCallback? onOpenEquipment;
  final VoidCallback? onOpenCoaches, onOpenBookings;
  final void Function(LocalWorkoutProgressRecord)? onOpenWorkout;

  @override
  State<MemberHomeScreen> createState() => _MemberHomeScreenState();
}

class _MemberHomeScreenState extends State<MemberHomeScreen>
    with SingleTickerProviderStateMixin {
  final _homeScroll = ScrollController();
  PersistedBookingRecord? _upcoming;
  int _coachingRequest = 0;
  List<Map<String, dynamic>> _branches = [];
  String? _selectedBranchId;
  String? _selectedBranchName;
  String? _homeBranchId;
  int _branchRequest = 0;

  Future<void> _loadBranches() async {
    final session = widget.liveSession;
    if (session == null) return;
    final request = ++_branchRequest;
    try {
      final result =
          await FirebaseFunctions.instanceFor(region: 'asia-southeast1')
              .httpsCallable('branchManagementCommand')
              .call({
        'action': 'list',
        'organizationId': session.scope.organizationId
      });
      if (!mounted || request != _branchRequest) return;
      final data = Map<String, dynamic>.from(result.data as Map);
      final records = (data['records'] as List?)
              ?.map((v) => Map<String, dynamic>.from(v as Map))
              .toList() ??
          [];
      final selectedId = data['selectedBranchId'] as String?;
      final homeId = data['homeBranchId'] as String?;
      final selectedBranch =
          records.where((b) => b['branchId'] == selectedId).firstOrNull ??
              records.where((b) => b['branchId'] == homeId).firstOrNull ??
              records.firstOrNull;
      setState(() {
        _branches = records;
        _selectedBranchId =
            selectedId ?? selectedBranch?['branchId'] as String?;
        _homeBranchId = homeId;
        _selectedBranchName = selectedBranch?['displayName'] as String?;
      });
    } catch (_) {
      // Graceful fallback
    }
  }

  void _openBranchDirectory({bool scanOnOpen = false}) {
    final session = widget.liveSession;
    _go(BranchDirectoryPage(
      scanOnOpen: scanOnOpen,
      scanVisit: (context) => Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const _GymVisitScanner()),
      ),
      locate: locateNearbyGyms,
      openDirections: (uri) =>
          launchUrl(uri, mode: LaunchMode.externalApplication),
      onSelected: (branchId) {
        final branch =
            _branches.where((b) => b['branchId'] == branchId).firstOrNull;
        if (mounted) {
          setState(() {
            _selectedBranchId = branchId;
            if (branch != null) {
              _selectedBranchName = branch['displayName'] as String?;
            }
          });
        }
      },
      request: (input) async {
        if (session != null) {
          final result = await FirebaseFunctions.instanceFor(
                  region: 'asia-southeast1')
              .httpsCallable('branchManagementCommand')
              .call({...input, 'organizationId': session.scope.organizationId});
          if (mounted &&
              (input['action'] == 'setSelected' ||
                  input['action'] == 'setHome')) {
            await widget.onRefreshAnnouncements?.call();
          }
          return Map<String, dynamic>.from(result.data as Map);
        }
        return {
          'records': _branches,
          'selectedBranchId': _selectedBranchId,
          'homeBranchId': _homeBranchId,
        };
      },
    ));
  }

  Future<void> _openBranchSwitcher() async {
    final session = widget.liveSession;
    if (_branches.isEmpty && session != null) {
      await _loadBranches();
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => GymBranchSwitcherSheet(
        branches: _branches,
        selectedBranchId: _selectedBranchId,
        homeBranchId: _homeBranchId,
        onSelectBranch: (branchId) async {
          Navigator.of(ctx).pop();
          if (session != null) {
            try {
              await FirebaseFunctions.instanceFor(region: 'asia-southeast1')
                  .httpsCallable('branchManagementCommand')
                  .call({
                'action': 'setSelected',
                'branchId': branchId,
                'organizationId': session.scope.organizationId,
              });
              final branch =
                  _branches.where((b) => b['branchId'] == branchId).firstOrNull;
              if (mounted) {
                setState(() {
                  _selectedBranchId = branchId;
                  if (branch != null) {
                    _selectedBranchName = branch['displayName'] as String?;
                  }
                });
                await widget.onRefreshAnnouncements?.call();
              }
            } catch (_) {}
          } else {
            final branch =
                _branches.where((b) => b['branchId'] == branchId).firstOrNull;
            setState(() {
              _selectedBranchId = branchId;
              if (branch != null) {
                _selectedBranchName = branch['displayName'] as String?;
              }
            });
          }
        },
        onExploreAll: () {
          Navigator.of(ctx).pop();
          _openBranchDirectory();
        },
      ),
    );
  }

  Future<void> _loadCoaching() async {
    final request = ++_coachingRequest;
    final scope = widget.liveSession?.scope;
    try {
      final value = await widget.onLoadUpcomingCoaching?.call();
      if (!mounted ||
          request != _coachingRequest ||
          widget.liveSession?.scope != scope) {
        return;
      }
      setState(() => _upcoming = value?.memberId == scope?.userId &&
              value?.organizationId == scope?.organizationId
          ? value
          : null);
    } catch (_) {
      if (mounted && request == _coachingRequest) {
        setState(() => _upcoming = null);
      }
    }
  }

  @override
  void didUpdateWidget(covariant MemberHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.liveSession?.scope != widget.liveSession?.scope) {
      _upcoming = null;
      _loadCoaching();
      _loadBranches();
    }
  }

  late final AnimationController _claimController;
  late final Animation<double> _claimScale;

  @override
  void initState() {
    super.initState();
    _loadCoaching();
    _loadBranches();
    _claimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    // Scale-and-settle: overshoot then relax, per the motion rule that
    // gamification moments are the one place expressive motion is allowed.
    _claimScale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.06), weight: 40),
      TweenSequenceItem(tween: Tween(begin: 1.06, end: 1.0), weight: 60),
    ]).animate(
        CurvedAnimation(parent: _claimController, curve: Curves.easeOut));
  }

  @override
  void dispose() {
    _homeScroll.dispose();
    _claimController.dispose();
    super.dispose();
  }

  void _claim() {
    context.read<GamificationBloc>().add(const DailyCheckInClaimed());
    _claimController.forward(from: 0);
    showToast(context,
        'Checked in. +${RewardPolicy.dailyCheckIn} points, streak extended.');
  }

  Future<void> _refresh() async {
    await Future.delayed(const Duration(milliseconds: 900));
    if (mounted) showToast(context, 'Up to date.');
  }

  Future<void> _refreshLive() async {
    await Future.wait<void>([
      _loadCoaching(),
      _loadBranches(),
      if (widget.onRefreshProgress != null) widget.onRefreshProgress!(),
      if (widget.onRefreshCheckIn != null) widget.onRefreshCheckIn!(),
      if (widget.onRefreshRoutines != null) widget.onRefreshRoutines!(),
      if (widget.onRefreshClasses != null) widget.onRefreshClasses!(),
      if (widget.onRefreshAnnouncements != null)
        widget.onRefreshAnnouncements!(),
    ]);
  }

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  /// The member's next confirmed coaching session, if any.
  Booking? get _nextBooking {
    final upcoming = context
        .read<BookingRepository>()
        .memberBookings
        .where((b) =>
            b.status == BookingStatus.confirmed &&
            b.start.isAfter(DateTime.now()))
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    return upcoming.isEmpty ? null : upcoming.first;
  }

  Future<void> _go(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    if (mounted && widget.liveSession != null) {
      await widget.onRefreshProgress?.call();
      await widget.onRefreshCheckIn?.call();
      await _loadCoaching();
    }
  }

  @override
  Widget build(BuildContext context) {
    final live = widget.liveSession != null;
    final gamification = live ? null : context.watch<GamificationBloc>().state;
    final firstName = live
        ? (widget.liveSession!.displayName?.trim().isNotEmpty == true
            ? widget.liveSession!.displayName!.trim().split(' ').first
            : widget.liveSession!.email.split('@').first)
        : context.read<MemberProfileRepository>().memberName.split(' ').first;
    final nextBooking = live ? null : _nextBooking;
    return Scaffold(
      floatingActionButton: SizedBox(
          width: 56,
          height: 56,
          child: FloatingActionButton(
              key: const ValueKey('home-ai-entry'),
              heroTag: 'ai_coach_fab',
              tooltip: 'AI Coach',
              onPressed: live
                  ? () => _go(buildMemberChatbot(widget.liveSession!))
                  : () => _go(const ChatbotScreen()),
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 2,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: Container(
                  decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2)),
                  child: ClipOval(
                      child: Image.asset('assets/images/ai_coach_mascot.png',
                          width: 56,
                          height: 56,
                          fit: BoxFit.cover,
                          excludeFromSemantics: true))))),
      body: RefreshIndicator(
        color: AppColors.primary,
        onRefresh: live ? _refreshLive : _refresh,
        child: CustomScrollView(
          key: const ValueKey('home-scroll'),
          controller: _homeScroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            _HeroHeader(
              greeting: _greeting,
              firstName: firstName,
              points: live
                  ? widget.appCheckIn?.snapshot?.balance
                  : gamification?.points,
              live: live,
              branchName:
                  _selectedBranchName ?? (live ? 'Select Gym' : 'Main Branch'),
              onSelectBranch: _openBranchSwitcher,
              onOpenNotifications: widget.onOpenNotifications,
              onScanGymEntry: widget.onScanGymEntry ??
                  () => _openBranchDirectory(scanOnOpen: true),
              unreadNotifications: widget.unreadNotifications,
              onOpenCoachingUpdates: widget.onOpenCoachingUpdates,
              avatarText: live
                  ? (firstName.isEmpty
                      ? '?'
                      : firstName.substring(0, 1).toUpperCase())
                  : 'ZY',
            ),
            SliverToBoxAdapter(
              child: DecoratedBox(
                decoration:
                    const BoxDecoration(gradient: AppColors.heroGradient),
                child: DecoratedBox(
                  key: const ValueKey('home-content-top'),
                  decoration: const BoxDecoration(
                    color: AppColors.bg,
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(24)),
                  ),
                  child: const SizedBox(height: 20),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
              sliver: SliverList.list(
                children: [
                  const _HomeSectionHeading('Daily check-in'),
                  if (live)
                    AppCheckInCard(
                        state: widget.appCheckIn ??
                            const AppCheckInState(
                                status: AppCheckInStatus.unavailable,
                                message:
                                    'Check-in unavailable. Pull down to refresh.'),
                        homeDense: true,
                        showDays: false,
                        onClaim: widget.onAppClaim ?? () async {},
                        onRefresh: widget.onRefreshCheckIn)
                  else
                    _StreakCard(
                      live: live,
                      claimed: gamification?.checkedInToday ?? false,
                      scale: _claimScale,
                      onClaim: live ? () => showUnavailable(context) : _claim,
                      reward: RewardPolicy.dailyCheckIn,
                    ),
                  const SizedBox(height: 26),
                  const _HomeSectionHeading("Today's workout"),
                  _TodayWorkoutCard(
                      live: live,
                      publishedRoutine: widget.publishedRoutine,
                      routineStatusMessage: widget.routineStatusMessage,
                      attempt: live
                          ? homeWorkoutAttempt(
                              widget.liveSession!.scope,
                              widget.publishedRoutine,
                              widget.routineProgress,
                              DateTime.now())
                          : null,
                      onOpenAttempt: widget.onOpenRoutine,
                      onStart: live
                          ? widget.onStartWorkout ??
                              () => _go(WorkoutPrepRoute(
                                  publishedRoutine: widget.publishedRoutine))
                          : () => _go(const WorkoutPrepRoute(live: false))),
                  const SizedBox(height: 26),
                  MemberSectionHeader(
                    title: 'Weekly progress',
                    padded: false,
                    actionText: (widget.onOpenProgress != null || !live)
                        ? 'Details'
                        : null,
                    showChevron: true,
                    onAction: (widget.onOpenProgress != null || !live)
                        ? (widget.onOpenProgress ??
                            () => _go(GoalProgressScreen(
                                live: live,
                                localProgress: widget.localProgress)))
                        : null,
                  ),
                  const SizedBox(height: 10),
                  HomeWeeklyActivity(
                    progress: widget.localProgress,
                    routines: widget.routineProgress,
                  ),
                  if (widget.progressError != null) ...[
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline_rounded,
                              size: 16, color: AppColors.danger),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              widget.progressError!,
                              style: const TextStyle(
                                  fontSize: 12, color: AppColors.danger),
                            ),
                          ),
                          if (widget.onRefreshProgress != null)
                            TextButton(
                              onPressed: widget.onRefreshProgress,
                              child: const Text('Retry',
                                  style: TextStyle(fontSize: 12)),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (nextBooking != null) ...[
                    const SizedBox(height: 26),
                    const _HomeSectionHeading('Next with a coach'),
                    _NextSessionCard(
                      booking: nextBooking,
                      onTap: live
                          ? widget.onOpenBookings ??
                              () => showUnavailable(context)
                          : () => _go(const BookingScheduleScreen()),
                    ),
                  ],
                  if (_upcoming != null &&
                      _upcoming!.status == domain.BookingStatus.confirmed &&
                      _upcoming!.startAtMillis >
                          DateTime.now().millisecondsSinceEpoch) ...[
                    const SizedBox(height: 26),
                    const _HomeSectionHeading('Upcoming coaching'),
                    Panel(
                        padding: const EdgeInsets.all(14),
                        onTap: widget.onOpenBookings,
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Coaching session',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15)),
                              const SizedBox(height: 4),
                              Text(
                                  '${_upcoming!.localDate} · ${_upcoming!.startLabel} · ${_upcoming!.durationMinutes} min',
                                  style: const TextStyle(
                                      color: AppColors.inkSoft, fontSize: 13)),
                            ])),
                  ],
                  const SizedBox(height: 26),
                  HomeRecentActivity(
                    live: live,
                    localProgress: widget.localProgress,
                    routines: widget.routineProgress,
                    selected: widget.publishedRoutine,
                    scope: widget.liveSession?.scope,
                    onOpenRoutine: widget.onOpenRoutine,
                    onOpenHistory: widget.onOpenHistory ??
                        widget.onOpenRoutineHistory ??
                        () => _go(const ProgressDashboardScreen()),
                    onOpenWorkout: widget.onOpenWorkout,
                  ),
                  const SizedBox(height: 26),
                  if (widget.recommendations != null) ...[
                    _RetainedHomeSection(
                      key: ValueKey(widget.liveSession?.scope),
                      child: widget.recommendations!,
                    ),
                    const SizedBox(height: 26),
                  ],
                  const _HomeSectionHeading('Quick access'),
                  _QuickActionsGrid(
                      onOpenRewards: widget.onOpenRewards,
                      onOpenPlan: widget.onOpenPlan,
                      onSelect: _go,
                      enabled: !live,
                      onOpenSavedAdvice: live
                          ? () => _go(buildMemberChatbot(widget.liveSession!,
                              openSavedAdvice: true))
                          : null,
                      onOpenEquipment: widget.onOpenEquipment,
                      onOpenCoaches: widget.onOpenCoaches,
                      onOpenBookings: widget.onOpenBookings,
                      onOpenProgress: widget.onOpenProgress),
                  if (widget.upcomingClasses case final classes?) ...[
                    const SizedBox(height: 26),
                    _RetainedHomeSection(
                      key: ValueKey(('classes', widget.liveSession?.scope)),
                      child: classes,
                    ),
                  ],
                  const SizedBox(height: 26),
                  _HomeGoals(
                    goals: widget.liveProfile?.goals ?? const {},
                    onOpen: () => _go(GoalsScreen(
                      liveProfile: widget.liveProfile,
                      liveCubit:
                          live ? context.read<FitnessProfileCubit>() : null,
                    )),
                  ),
                  if (!live) ...[
                    const SizedBox(height: 26),
                    _MembershipStrip(
                      live: false,
                      onTap: () => _go(const MembershipDashboardScreen()),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RetainedHomeSection extends StatefulWidget {
  const _RetainedHomeSection({super.key, required this.child});

  final Widget child;

  @override
  State<_RetainedHomeSection> createState() => _RetainedHomeSectionState();
}

class _RetainedHomeSectionState extends State<_RetainedHomeSection>
    with AutomaticKeepAliveClientMixin<_RetainedHomeSection> {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _HomeSectionHeading extends StatelessWidget {
  const _HomeSectionHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => MemberSectionHeader(title: text);
}

/// Collapsing gradient header. Expanded it carries the greeting and the
/// live points balance; collapsed it leaves just the wordmark so the
/// content below keeps the full viewport while scrolling.
class _HeroHeader extends StatelessWidget {
  final String greeting;
  final String firstName;
  final int? points;
  final bool live;
  final String avatarText;
  final String? branchName;
  final VoidCallback? onSelectBranch;
  final VoidCallback? onOpenCoachingUpdates;
  final VoidCallback? onOpenNotifications;
  final VoidCallback? onScanGymEntry;
  final ValueListenable<int>? unreadNotifications;

  const _HeroHeader({
    required this.greeting,
    required this.firstName,
    required this.points,
    required this.live,
    this.branchName,
    this.onSelectBranch,
    this.onOpenNotifications,
    this.onScanGymEntry,
    this.unreadNotifications,
    this.onOpenCoachingUpdates,
    this.avatarText = 'ZY',
  });

  @override
  Widget build(BuildContext context) {
    Widget notificationBell(int unread) {
      const bell = Icon(Icons.notifications_none_rounded);
      return IconButton(
        tooltip: unread > 0 ? 'Notifications, $unread unread' : 'Notifications',
        icon: unread > 0
            ? Badge(
                backgroundColor: AppColors.danger,
                textColor: Colors.white,
                label: Text(unread > 99 ? '99+' : '$unread'),
                child: bell,
              )
            : bell,
        onPressed: onOpenNotifications ??
            onOpenCoachingUpdates ??
            () => live
                ? showUnavailable(context)
                : showToast(context, 'No new notifications.'),
      );
    }

    return SliverAppBar(
      pinned: true,
      expandedHeight: 116 +
          48 * math.max(0.0, MediaQuery.textScalerOf(context).scale(1) - 1),
      backgroundColor: AppColors.primaryDark,
      foregroundColor: Colors.white,
      elevation: 0,
      titleTextStyle: Theme.of(context).textTheme.titleLarge?.copyWith(
          color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Flexible(
            flex: 2,
            child:
                Text('GainPath', maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          if (branchName != null || onSelectBranch != null) ...[
            const SizedBox(width: 8),
            Flexible(
              flex: 3,
              child: BranchSelectorPill(
                branchName: branchName ?? 'Find Gym',
                onTap: onSelectBranch,
              ),
            ),
          ],
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Scan gym entry QR',
          onPressed: onScanGymEntry,
          icon: const Icon(Icons.qr_code_scanner_rounded),
        ),
        if (unreadNotifications case final unread?)
          ValueListenableBuilder<int>(
            valueListenable: unread,
            builder: (_, count, __) => notificationBell(count),
          )
        else
          notificationBell(0),
        const SizedBox(width: 4),
      ],
      flexibleSpace: FlexibleSpaceBar(
        background: Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
                decoration: BoxDecoration(gradient: AppColors.heroGradient)),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: Colors.white.withValues(alpha: 0.3)),
                          ),
                          child: Center(
                            child: Text(
                              avatarText,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                greeting,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.0,
                                  color: Colors.white.withValues(alpha: 0.8),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                firstName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 16.5,
                                  height: 1.15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        _PointsPill(points: points),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class BranchSelectorPill extends StatelessWidget {
  final String branchName;
  final VoidCallback? onTap;

  const BranchSelectorPill({
    super.key,
    required this.branchName,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.32),
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.location_on_rounded,
                size: 13,
                color: Colors.white,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 110),
                  child: Text(
                    branchName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 14,
                color: Colors.white.withValues(alpha: 0.85),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Points balance. Animates between values so claiming the daily reward
/// visibly lands on the balance rather than silently jumping.
class _PointsPill extends StatelessWidget {
  final int? points;
  const _PointsPill({required this.points});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SvgPicture.asset(
            'assets/icons/reward_point.svg',
            width: 16,
            height: 16,
          ),
          const SizedBox(width: 5),
          if (points == null)
            const Text('—',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w800))
          else
            TweenAnimationBuilder<int>(
              tween: IntTween(begin: points!, end: points!),
              duration: const Duration(milliseconds: 600),
              builder: (context, value, _) => Text('$value',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w800)),
            ),
        ],
      ),
    );
  }
}

/// AD-M3.2 — daily attendance reward, plus the seven-day strip that gives
/// the streak number something concrete to refer to.
class _StreakCard extends StatelessWidget {
  final bool live;
  final bool claimed;
  final Animation<double> scale;
  final VoidCallback? onClaim;
  final int reward;

  const _StreakCard({
    this.live = false,
    required this.claimed,
    required this.scale,
    required this.onClaim,
    required this.reward,
  });

  @override
  Widget build(BuildContext context) {
    final streak = live ? 0 : context.watch<GamificationBloc>().state.streak;
    final isEnlargedText = MediaQuery.textScalerOf(context).scale(1.0) > 1.15;

    Widget claimButton() {
      return DailyCheckInClaimButton(
        claimed: claimed,
        points: reward,
        onClaim: onClaim != null ? () async => onClaim!() : null,
      );
    }

    return ScaleTransition(
      scale: scale,
      child: Panel(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        background: AppColors.surface,
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: claimed
                        ? const Color(0xFFFF8A00)
                        : const Color(0xFFFEF3F2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    claimed
                        ? Icons.check_rounded
                        : Icons.local_fire_department_rounded,
                    color: claimed ? Colors.white : const Color(0xFFF04438),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SvgPicture.asset(
                            'assets/icons/streak_fire.svg',
                            width: 17,
                            height: 17,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              live ? '- day streak' : '$streak-day streak',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                  ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Tooltip(
                            message:
                                'Check in daily to build your streak · Resets at midnight',
                            triggerMode: TooltipTriggerMode.tap,
                            child: Icon(Icons.info_outline_rounded,
                                size: 15, color: AppColors.inkSoft),
                          ),
                        ],
                      ),
                      const SizedBox(height: 1),
                      Text(
                        live
                            ? 'Check-in is not connected yet.'
                            : (claimed
                                ? 'Checked in today'
                                : '+$reward pts available today'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: claimed
                              ? const Color(0xFFEA580C)
                              : AppColors.inkSoft,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isEnlargedText) ...[
                  const SizedBox(width: 8),
                  claimButton(),
                ],
              ],
            ),
            if (isEnlargedText) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: claimButton(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The single most important action on this screen, so it gets the full
/// gradient treatment rather than sitting in a plain card.
class _TodayWorkoutCard extends StatelessWidget {
  const _TodayWorkoutCard(
      {required this.onStart,
      this.live = false,
      this.publishedRoutine,
      this.routineStatusMessage,
      this.attempt,
      this.onOpenAttempt});
  final VoidCallback? onStart;
  final bool live;
  final PublishedRoutine? publishedRoutine;
  final String? routineStatusMessage;
  final RoutineAttempt? attempt;
  final void Function(RoutineAttempt)? onOpenAttempt;
  @override
  Widget build(BuildContext context) {
    final exercises = live
        ? publishedRoutine?.exercises ?? <Exercise>[]
        : context.read<WorkoutRepository>().routine;
    final title = live
        ? publishedRoutine?.title ??
            routineStatusMessage ??
            'No published routine yet'
        : 'Lower Body Strength';
    final detail = live && publishedRoutine == null
        ? 'Choose an available workout to get started.'
        : '${exercises.length} exercises  ·  about ${live ? publishedRoutine!.estimatedMinutes : 45} min';
    final hasAttempt = attempt != null && onOpenAttempt != null;
    final label = hasAttempt
        ? (attempt!.finished ? 'View summary' : 'Continue workout')
        : 'Start workout';
    return Container(
        key: const ValueKey('home-today-workout'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: AppColors.primaryDark,
            borderRadius: BorderRadius.circular(16),
            image: const DecorationImage(
                image: AssetImage('assets/images/home_workout_gym.webp'),
                fit: BoxFit.cover,
                colorFilter:
                    ColorFilter.mode(Color(0x660B0615), BlendMode.darken))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(detail,
              style: const TextStyle(color: Colors.white, fontSize: 13)),
          const SizedBox(height: 14),
          SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: AppColors.primaryDark,
                      elevation: 0,
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(
                          vertical: 10, horizontal: 12)),
                  onPressed:
                      hasAttempt ? () => onOpenAttempt!(attempt!) : onStart,
                  icon: Icon(hasAttempt && attempt!.finished
                      ? Icons.receipt_long_outlined
                      : Icons.play_arrow_rounded),
                  label: Text(label))),
        ]));
  }
}

class _NextSessionCard extends StatelessWidget {
  final Booking? booking;
  final VoidCallback onTap;
  const _NextSessionCard({required this.booking, required this.onTap});

  String get _countdown {
    final diff = booking!.start.difference(DateTime.now());
    if (diff.inDays >= 1) {
      return 'in ${diff.inDays} day${diff.inDays == 1 ? '' : 's'}';
    }
    if (diff.inHours >= 1) return 'in ${diff.inHours} hours';
    return 'starting soon';
  }

  @override
  Widget build(BuildContext context) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec'
    ];
    final d = booking?.start;
    final time = d == null
        ? '-'
        : '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

    return Panel(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFF3EEFD), Color(0xFFEDE7FB)],
              ),
              borderRadius: BorderRadius.circular(12),
              border:
                  Border.all(color: AppColors.primary.withValues(alpha: 0.18)),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(d == null ? '-' : '${d.day}',
                    style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary)),
                Text(d == null ? '-' : months[d.month - 1].toUpperCase(),
                    style: const TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                        color: AppColors.primary)),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      booking == null ? 'with -' : 'with ${booking!.coachName}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.verified_rounded,
                        size: 14, color: AppColors.primary),
                  ],
                ),
                const SizedBox(height: 3),
                Text(booking == null ? '-  ·  -' : '$time  ·  $_countdown',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.inkSoft,
                    )),
              ],
            ),
          ),
          statusPill(booking?.status.label ?? '-'),
          const SizedBox(width: 6),
          const Icon(Icons.arrow_forward_ios_rounded,
              size: 13, color: AppColors.inkSoft),
        ],
      ),
    );
  }
}

/// The frequency-of-access answer: everything the member reaches for
/// regularly, one tap from the landing screen instead of two or three.
class _QuickActionsGrid extends StatelessWidget {
  final void Function(Widget) onSelect;
  final bool enabled;
  final VoidCallback? onOpenProgress, onOpenRewards, onOpenPlan;
  final VoidCallback? onOpenEquipment;
  final VoidCallback? onOpenSavedAdvice;
  final VoidCallback? onOpenCoaches, onOpenBookings;
  const _QuickActionsGrid(
      {required this.onSelect,
      this.enabled = true,
      this.onOpenProgress,
      this.onOpenPlan,
      this.onOpenRewards,
      this.onOpenCoaches,
      this.onOpenBookings,
      this.onOpenSavedAdvice,
      this.onOpenEquipment});

  Future<void> _showMoreShortcuts(BuildContext context) async {
    final moreActions = <_QuickAction>[
      _QuickAction(
        Icons.people_alt_rounded,
        'Coaches',
        AppColors.primary,
        onOpenCoaches ?? () => onSelect(const BrowseCoachesScreen()),
        svgAsset: 'assets/icons/quick_coaches.svg',
      ),
      _QuickAction(
        Icons.emoji_events_rounded,
        'Rewards',
        AppColors.primary,
        onOpenRewards ??
            () => onSelect(GamificationDashboardScreen(live: !enabled)),
        svgAsset: 'assets/icons/quick_rewards.svg',
      ),
      _QuickAction(
        Icons.leaderboard_rounded,
        'Ranking',
        AppColors.primary,
        () => onSelect(enabled
            ? const LeaderboardScreen()
            : RewardsFeatureHost(
                builder: (repo) =>
                    LeaderboardScreen(connected: true, repository: repo))),
        svgAsset: 'assets/icons/quick_ranking.svg',
      ),
      _QuickAction(
        Icons.sports_esports_rounded,
        'Mini-games',
        AppColors.primary,
        () => onSelect(MiniGamesScreen(connected: !enabled)),
        svgAsset: 'assets/icons/quick_minigames.svg',
      ),
      _QuickAction(
        Icons.card_membership_rounded,
        'Membership',
        AppColors.primary,
        () => onSelect(MembershipDashboardScreen(connected: !enabled)),
        svgAsset: 'assets/icons/quick_membership.svg',
      ),
      _QuickAction(
        Icons.bookmark_rounded,
        'Saved tips',
        AppColors.primary,
        onOpenSavedAdvice ?? () => onSelect(const SavedAdviceScreen()),
        svgAsset: 'assets/icons/quick_saved_tips.svg',
      ),
    ];

    final selected = await showModalBottomSheet<VoidCallback>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
            child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'More shortcuts',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              GridView.count(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount:
                    MediaQuery.textScalerOf(ctx).scale(1) > 1.3 ? 2 : 3,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio:
                    MediaQuery.textScalerOf(ctx).scale(1) > 1.3 ? .9 : 1.05,
                children: moreActions
                    .map((a) => _QuickActionTile(
                          action: _QuickAction(a.icon, a.label, a.color,
                              () => Navigator.of(ctx).pop(a.onTap),
                              svgAsset: a.svgAsset),
                          enabled: enabled ||
                              a.label == 'Rewards' ||
                              (a.label == 'Coaches' && onOpenCoaches != null) ||
                              a.label == 'Ranking' ||
                              a.label == 'Membership' ||
                              a.label == 'Mini-games' ||
                              (a.label == 'Saved tips' &&
                                  onOpenSavedAdvice != null),
                        ))
                    .toList(),
              ),
            ],
          ),
        )),
      ),
    );
    if (context.mounted) selected?.call();
  }

  @override
  Widget build(BuildContext context) {
    final actions = <_QuickAction>[
      _QuickAction(
        Icons.insights_rounded,
        'Progress',
        AppColors.primary,
        onOpenProgress ?? () => onSelect(const ProgressDashboardScreen()),
        svgAsset: 'assets/icons/quick_progress.svg',
      ),
      _QuickAction(
        Icons.event_note_rounded,
        'Bookings',
        AppColors.primary,
        onOpenBookings ?? () => onSelect(const BookingScheduleScreen()),
        svgAsset: 'assets/icons/quick_bookings.svg',
      ),
      _QuickAction(
        Icons.calendar_month_outlined,
        'My Plan',
        AppColors.primary,
        onOpenPlan ?? () => onSelect(const WorkoutPrepRoute(live: false)),
        svgAsset: 'assets/icons/quick_plan.svg',
      ),
      _QuickAction(
        Icons.qr_code_scanner_rounded,
        onOpenEquipment != null ? 'Equipment' : 'Scan gear',
        AppColors.primary,
        onOpenEquipment ?? () => onSelect(const EquipmentScannerScreen()),
        svgAsset: 'assets/icons/quick_equipment.svg',
      ),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(11) / 11;
          final columns = constraints.maxWidth < 280 || textScale > 1.3 ? 2 : 4;
          final tileWidth =
              (constraints.maxWidth - 8 * (columns - 1)) / columns;
          return GridView.count(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: columns,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            childAspectRatio:
                tileWidth / math.max(tileWidth * 1.02, 60 + 20 * textScale),
            children: actions
                .map((a) => _QuickActionTile(
                    action: a,
                    enabled: enabled ||
                        (a.label == 'Progress' && onOpenProgress != null) ||
                        (a.label == 'My Plan' && onOpenPlan != null) ||
                        (a.label == 'Bookings' && onOpenBookings != null) ||
                        (a.label == 'Equipment' && onOpenEquipment != null) ||
                        (a.label == 'Scan gear' && onOpenEquipment != null)))
                .toList(),
          );
        }),
        const SizedBox(height: 6),
        Center(
          child: TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primary,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () => _showMoreShortcuts(context),
            icon: const Icon(Icons.grid_view_rounded, size: 14),
            label: const Text(
              'More shortcuts',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _QuickAction {
  final IconData? icon;
  final String? svgAsset;
  final String label;
  final Color color;
  final VoidCallback onTap;
  const _QuickAction(this.icon, this.label, this.color, this.onTap,
      {this.svgAsset});
}

class _QuickActionTile extends StatelessWidget {
  final _QuickAction action;
  final bool enabled;
  const _QuickActionTile({required this.action, this.enabled = true});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: enabled ? action.onTap : () => showUnavailable(context),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border:
                Border.all(color: AppColors.hairline.withValues(alpha: 0.8)),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x06190F2E), blurRadius: 6, offset: Offset(0, 2))
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (action.svgAsset != null)
                SvgPicture.asset(
                  action.svgAsset!,
                  width: 54,
                  height: 54,
                )
              else
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: action.color.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                    border:
                        Border.all(color: action.color.withValues(alpha: 0.18)),
                  ),
                  child: Icon(action.icon, size: 22, color: action.color),
                ),
              const SizedBox(height: 2),
              Flexible(
                child: Text(
                  action.label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HomeGoals extends StatelessWidget {
  const _HomeGoals({required this.goals, required this.onOpen});

  final Set<FitnessGoal> goals;
  final VoidCallback onOpen;

  IconData _icon(FitnessGoal goal) => switch (goal) {
        FitnessGoal.loseWeight => Icons.trending_down,
        FitnessGoal.buildMuscle => Icons.fitness_center,
        FitnessGoal.improveEndurance => Icons.directions_run,
        FitnessGoal.increaseFlexibility => Icons.self_improvement,
        FitnessGoal.generalFitness => Icons.favorite_border,
        FitnessGoal.reduceStress => Icons.spa_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Expanded(child: _HomeSectionHeading('Your goals')),
          if (goals.isNotEmpty)
            TextButton(
              onPressed: onOpen,
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Text('See all'),
                Icon(Icons.chevron_right, size: 18),
              ]),
            ),
        ]),
        if (goals.isEmpty)
          TextButton(
              onPressed: onOpen, child: const Text('Set your fitness goals'))
        else ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final goal in goals.take(2))
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.hairline),
                  ),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(_icon(goal), size: 18, color: colors.primary),
                        const SizedBox(width: 8),
                        Flexible(
                            child: Text(goal.label,
                                style: theme.textTheme.bodyMedium)),
                      ],
                    ),
                  ),
                ),
              if (goals.length > 2)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Text('+${goals.length - 2} more',
                      style: theme.textTheme.bodyMedium),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _MembershipStrip extends StatelessWidget {
  final VoidCallback? onTap;
  final bool live;
  const _MembershipStrip({required this.onTap, this.live = false});

  @override
  Widget build(BuildContext context) {
    return Panel(
      onTap: onTap,
      background: AppColors.surfaceAlt,
      child: Row(
        children: [
          const Icon(Icons.workspace_premium_rounded,
              size: 22, color: AppColors.warning),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    live
                        ? '- membership'
                        : '${context.read<MemberProfileRepository>().memberTier} membership',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontSize: 14)),
                Text(
                    live
                        ? 'Renews -  ·  - days left'
                        : 'Renews 12 Oct  ·  28 days left',
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(fontSize: 12.5)),
              ],
            ),
          ),
          const Icon(Icons.arrow_forward_ios_rounded,
              size: 14, color: AppColors.inkSoft),
        ],
      ),
    );
  }
}

class _GymVisitScanner extends StatefulWidget {
  const _GymVisitScanner();
  @override
  State<_GymVisitScanner> createState() => _GymVisitScannerState();
}

class _GymVisitScannerState extends State<_GymVisitScanner> {
  bool _done = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          elevation: 0,
          title: const Text('Scan gym check-in'),
        ),
        body: Stack(
          children: [
            MobileScanner(
              errorBuilder: (context, error) => const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Camera is unavailable. Check the app camera permission.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70),
                  ),
                ),
              ),
              onDetect: (capture) {
                if (_done) return;
                final value = capture.barcodes
                    .map((barcode) => barcode.rawValue)
                    .whereType<String>()
                    .firstOrNull;
                if (value == null) return;
                _done = true;
                Navigator.pop(context, value);
              },
            ),
            Center(
              child: Container(
                width: 250,
                height: 250,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.primary, width: 2.5),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.25),
                      blurRadius: 16,
                      spreadRadius: 2,
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 24,
              right: 24,
              bottom: 48,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white24),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.qr_code_scanner_rounded,
                        color: Colors.white, size: 20),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Align the gym check-in QR code within the frame',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
}
