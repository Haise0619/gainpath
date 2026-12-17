import 'dart:async';
import 'package:flutter/material.dart';
import 'package:gainpath_domain/workout.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import '../../application/workout_program_controller.dart';
import '../../domain/published_routine_view.dart';
import '../workout_presentation.dart';
import '../../domain/program_enrollment.dart';
import '../../domain/routine_attempt.dart';
import 'widgets/program_enrollment_cards.dart';

class WorkoutProgramScreen extends StatefulWidget {
  const WorkoutProgramScreen(
      {super.key,
      required this.controller,
      required this.loadPrograms,
      required this.onOpenRoutine,
      required this.today,
      this.onOpenSummary,
      this.clock});
  final WorkoutProgramController controller;
  final Future<List<WorkoutProgram>> Function() loadPrograms;
  final Future<void> Function(ProgramRoutineLaunch) onOpenRoutine;
  final ValueChanged<RoutineAttempt>? onOpenSummary;
  final DateTime today;

  /// Optional current instant. Calendar dates are always Malaysia civil dates.
  final DateTime Function()? clock;
  @override
  State<WorkoutProgramScreen> createState() => _WorkoutProgramScreenState();
}

class _WorkoutProgramScreenState extends State<WorkoutProgramScreen>
    with WidgetsBindingObserver {
  List<WorkoutProgram> _programs = [];
  WorkoutProgram? _choice;
  DateTime? _start;
  Set<int> _weekdays = {};
  bool _loading = true, _choosing = false;
  bool _acting = false;
  String? _catalogError, _actionError, _selectedKey;
  late DateTime _today;
  Timer? _dayTimer;
  final _scroll = ScrollController();
  WorkoutProgramController get c => widget.controller;

  static const _weekdayNames = kProgramWeekdayNames;

  @override
  void initState() {
    super.initState();
    _today = _civilNow();
    _start = _today;
    WidgetsBinding.instance.addObserver(this);
    _dayTimer =
        Timer.periodic(const Duration(minutes: 1), (_) => _refreshDay());
    _load();
  }

  DateTime _civilNow() {
    final instant = widget.clock?.call().toUtc().add(const Duration(hours: 8));
    final date = instant ?? widget.today;
    return DateTime.utc(date.year, date.month, date.day);
  }

  void _refreshDay() {
    final now = _civilNow();
    if (!mounted || now == _today) return;
    setState(() {
      _today = now;
      _selectedKey = null;
      if (_start!.isBefore(now)) _start = now;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshDay();
      if (c.authorized) unawaited(_act(c.open));
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _dayTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _catalogError = null;
    });
    try {
      final programs = await widget.loadPrograms();
      if (!mounted || !c.authorized) return;
      setState(() {
        _programs = programs;
        if (programs.isNotEmpty) _selectProgram(programs.first);
      });
    } catch (_) {
      if (mounted && c.authorized) {
        setState(() => _catalogError =
            'Published programs are unavailable. Your saved schedule is retained.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _selectProgram(WorkoutProgram program) {
    _choice = program;
    _weekdays = program.days
        .where((d) => d.week == 1 && d.kind == 'workout')
        .map((d) => d.weekday)
        .toSet();
  }

  Future<void> _act(Future<void> Function() action) async {
    if (_acting || c.busy) return;
    setState(() {
      _actionError = null;
      _acting = true;
    });
    try {
      await action();
    } catch (error) {
      if (mounted && c.authorized) {
        setState(() => _actionError = error is FormatException
            ? error.message.toString()
            : 'Could not update the program. Reload and retry; saved progress is retained.');
      }
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  String _date(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  Future<void> _pickStart() async {
    final chosen = await showDatePicker(
        context: context,
        initialDate: _start ?? _today,
        firstDate: _today,
        lastDate: _today.add(const Duration(days: 365)));
    if (chosen != null && mounted) {
      setState(
          () => _start = DateTime.utc(chosen.year, chosen.month, chosen.day));
    }
  }

  Future<void> _startDay(ScheduledProgramDay day) => _act(() async {
        final launch = await c.begin(day.key);
        if (!mounted || !c.authorized) return;
        await widget.onOpenRoutine(launch);
        if (!mounted || !c.authorized) return;
        await c.open();
      });

  Future<void> _skip(ScheduledProgramDay day) async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Skip this workout?'),
                content: const Text(
                    'It will remain skipped, without completion credit. You can resume it later.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Keep workout')),
                  TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Skip day'))
                ]));
    if (confirmed == true && mounted) await _act(() => c.skip(day.key));
  }

  Future<void> _reschedule(ScheduledProgramDay day) async {
    final chosen = await showDatePicker(
        context: context,
        initialDate: day.date.isBefore(_today) ? _today : day.date,
        firstDate: _today,
        lastDate: _today.add(const Duration(days: 365)));
    if (chosen != null && mounted) {
      await _act(() => c.reschedule(
          day.key, DateTime.utc(chosen.year, chosen.month, chosen.day)));
    }
  }

  Future<void> _enrollSelectedProgram() => _act(() async {
        final choice = _choice!;
        final start = _start!;
        final weekdays = Set<int>.of(_weekdays);
        final available = await widget.loadPrograms();
        if (!mounted || !c.authorized) return;
        final current = available
            .where((p) => p.id == choice.id && p.version == choice.version)
            .firstOrNull;
        if (current == null ||
            canonicalProgramJson(current.toJson()) !=
                canonicalProgramJson(choice.toJson())) {
          setState(() => _catalogError =
              'This program is no longer available for new enrollment. Reload programs to choose another. Your saved history is retained.');
          return;
        }
        await c.enroll(current, start, weekdays);
        if (mounted) {
          if (_scroll.hasClients) _scroll.jumpTo(0);
          setState(() {
            _choosing = false;
            _selectedKey = null;
          });
        }
      });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        if (!c.authorized) {
          return const Scaffold(
              body:
                  Center(child: Text('Sign in to view your workout program.')));
        }
        final e = c.enrollment;
        final today = _today;
        final selected =
            e?.schedule.where((d) => d.key == _selectedKey).firstOrNull ??
                e?.schedule.where((d) => d.date == today).firstOrNull ??
                c.nextWorkout();

        final isEnrolling = e == null || _choosing;
        final requiredCount = _choice == null
            ? 0
            : _choice!.days
                .where((d) => d.week == 1 && d.kind == 'workout')
                .length;
        final validationError = _choice == null
            ? null
            : validateProgramSchedule(
                program: _choice,
                startDate: _start,
                today: _today,
                weekdays: _weekdays,
              );
        final canSubmit =
            !c.busy && !_acting && validationError == null && _choice != null;

        final showStickyFooter = isEnrolling &&
            _choice != null &&
            _catalogError == null &&
            !_loading &&
            _programs.isNotEmpty;

        return Scaffold(
            appBar: AppBar(
                title: Text((!isEnrolling && selected != null)
                    ? _dayHeading(selected)
                    : 'Training plan'),
                actions: [
                  IconButton(
                      tooltip: 'Reload program and progress',
                      onPressed: c.busy
                          ? null
                          : () => _act(() async {
                                _refreshDay();
                                await c.open();
                                await _load();
                              }),
                      icon: const Icon(Icons.refresh))
                ]),
            bottomNavigationBar: showStickyFooter
                ? SingleChildScrollView(
                    physics: const NeverScrollableScrollPhysics(),
                    child: ProgramEnrollmentStickyFooter(
                      selectedCount: _weekdays.length,
                      requiredCount: requiredCount,
                      canSubmit: canSubmit,
                      acting: _acting || c.busy,
                      onStartProgram: _enrollSelectedProgram,
                    ),
                  )
                : null,
            body: ListView(
                controller: _scroll,
                cacheExtent: 5000,
                padding: EdgeInsets.fromLTRB(
                    16,
                    12,
                    16,
                    showStickyFooter
                        ? 140
                        : 16 + MediaQuery.paddingOf(context).bottom),
                children: [
                  if (c.busy || _loading) const LinearProgressIndicator(),
                  if (_catalogError != null) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceAlt,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.hairline),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _catalogError!,
                            style: const TextStyle(
                              color: AppColors.ink,
                              fontSize: 13.5,
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextButton(
                              onPressed: _load,
                              child: const Text('Retry programs'))
                        ],
                      ),
                    ),
                  ],
                  if (_actionError != null || c.error != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: AppColors.dangerTint,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0x4DDC2626)),
                      ),
                      child: Text(
                        _actionError ?? c.error!,
                        style: const TextStyle(
                          color: AppColors.danger,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  if (e != null && !_choosing) ...[
                    _buildPlanHeroCard(e),
                    if (selected != null)
                      _dayCard(selected)
                    else
                      Container(
                        padding: const EdgeInsets.all(20),
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.hairline),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.info_outline_rounded,
                                color: AppColors.primary, size: 24),
                            SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'No pending scheduled workouts. Your completed and skipped days remain below.',
                                style: TextStyle(
                                    fontSize: 13.5, color: AppColors.inkSoft),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 4),
                      child: Text('Weekly progress',
                          style: Theme.of(context)
                              .textTheme
                              .titleLarge
                              ?.copyWith(
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                                color: AppColors.ink,
                              )),
                    ),
                    for (var week = 1; week <= 4; week++) _week(e, week),
                    const SizedBox(height: 14),
                    _buildPlanActions(),
                  ],
                  if (isEnrolling) _buildOnboardingSection(e),
                ]));
      });

  Widget _buildPlanHeroCard(ProgramEnrollment e) {
    final workouts =
        e.schedule.where((d) => d.definition.kind == 'workout').toList();
    final total = workouts.length;
    final completed = workouts.where((d) => c.isComplete(d.key)).length;
    final percent = total > 0 ? (completed / total).clamp(0.0, 1.0) : 0.0;
    final workoutsPerWeek = e.program.days
        .where((d) => d.week == 1 && d.kind == 'workout')
        .length;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.primaryTint,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Text(
                  'CURRENT PLAN',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: AppColors.primary,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.hairline),
                ),
                child: Text(
                  'v${e.program.version}',
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.inkSoft,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            e.program.title,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: const Color(0xFF211A2E),
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                  letterSpacing: -0.4,
                ),
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _metaChip(Icons.fitness_center_rounded, e.program.level),
              _metaChip(Icons.calendar_month_rounded, '4 weeks'),
              _metaChip(
                Icons.repeat_rounded,
                '$workoutsPerWeek workouts/wk',
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Overall progress
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 2,
                children: [
                  const Text(
                    'Overall Plan Progress',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.inkSoft,
                    ),
                  ),
                  Text(
                    '$completed of $total completed (${(percent * 100).toInt()}%)',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: percent,
                  minHeight: 4,
                  backgroundColor: AppColors.primaryTint,
                  valueColor:
                      const AlwaysStoppedAnimation<Color>(AppColors.primary),
                ),
              ),
            ],
          ),
          if (c.journal!.enrollments.length > 1) ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              key: ValueKey(e.id),
              initialValue: e.id,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Resume a saved enrollment',
                labelStyle:
                    const TextStyle(fontSize: 12, color: AppColors.inkSoft),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: AppColors.hairline),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: AppColors.hairline),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide:
                      const BorderSide(color: AppColors.primary, width: 1.5),
                ),
                filled: true,
                fillColor: AppColors.surfaceAlt,
              ),
              items: c.journal!.enrollments
                  .map((item) => DropdownMenuItem(
                      value: item.id,
                      child: Text(
                          '${item.program.title} · ${_date(item.schedule.first.date)}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.ink,
                          ),
                          overflow: TextOverflow.ellipsis)))
                  .toList(),
              onChanged: c.busy
                  ? null
                  : (id) {
                      if (id != null) {
                        setState(() => _selectedKey = null);
                        _act(() => c.selectEnrollment(id));
                      }
                    },
            ),
          ],
        ],
      ),
    );
  }

  Widget _metaChip(IconData icon, String label) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 180),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: AppColors.primary),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppColors.ink,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlanActions() {
    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 16),
      child: Column(
        children: [
          OutlinedButton.icon(
            onPressed: c.busy
                ? null
                : () {
                    if (_scroll.hasClients) _scroll.jumpTo(0);
                    setState(() => _choosing = true);
                  },
            icon: const Icon(Icons.calendar_month_rounded, size: 18),
            label: const Text('Choose another program'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              textStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextButton.icon(
            onPressed: c.busy ? null : _confirmEndPlan,
            icon: const Icon(Icons.stop_circle_outlined,
                size: 18, color: AppColors.danger),
            label: const Text(
              'End current plan',
              style: TextStyle(
                color: AppColors.danger,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmEndPlan() async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('End current plan?'),
                content: const Text(
                    'This clears your active plan selection. Your saved enrollment, workout results and history stay on this device. You can choose a new program afterward.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Keep plan')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('End current plan'))
                ]));
    if (!mounted || confirmed != true || !c.authorized) {
      return;
    }
    await _act(() async {
      await c.endCurrentPlan();
      if (mounted) {
        setState(() {
          _selectedKey = null;
          _choosing = false;
        });
      }
    });
  }

  Widget _buildOnboardingSection(ProgramEnrollment? activeEnrollment) {
    if (!_loading && _programs.isEmpty) {
      return Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.hairline),
        ),
        child: const Text(
          'No programs are available yet. Check back later.',
          style: TextStyle(color: AppColors.inkSoft, fontSize: 13.5),
        ),
      );
    }
    if (_choice == null) return const SizedBox.shrink();

    final validationError = validateProgramSchedule(
      program: _choice,
      startDate: _start,
      today: _today,
      weekdays: _weekdays,
    );
    final previewData = computeSchedulePreview(
      program: _choice,
      startDate: _start,
      weekdays: _weekdays,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (activeEnrollment != null) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: OutlinedButton.icon(
              onPressed: () {
                if (_scroll.hasClients) _scroll.jumpTo(0);
                setState(() => _choosing = false);
              },
              icon: const Icon(Icons.arrow_back),
              label: const Text('Return to active plan'),
            ),
          ),
        ],
        ChooseProgramCard(
          selectedProgram: _choice!,
          availablePrograms: _programs,
          onSelectProgram: (p) => setState(() => _selectProgram(p)),
          disabled: c.busy || _acting,
        ),
        const SizedBox(height: 14),
        ProgramOverviewCard(
          program: _choice!,
        ),
        const SizedBox(height: 14),
        ScheduleSetupCard(
          program: _choice!,
          startDate: _start,
          weekdays: _weekdays,
          onPickStartDate: _pickStart,
          onToggleWeekday: (weekday) {
            setState(() {
              if (_weekdays.contains(weekday)) {
                _weekdays.remove(weekday);
              } else {
                _weekdays.add(weekday);
              }
            });
          },
          validationError: validationError,
          disabled: c.busy || _acting,
        ),
        const SizedBox(height: 14),
        SchedulePreviewCard(
          previewData: previewData,
          validationError: validationError,
        ),
      ],
    );
  }

  Widget _week(ProgramEnrollment e, int week) {
    final days = e.schedule.where((d) => d.definition.week == week).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    final targets = days.where((d) => d.definition.kind == 'workout').length;
    final completed = c.completedDays(week);
    final isCurrentWeek = days.any((d) => d.date == _today);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isCurrentWeek
              ? AppColors.primary.withValues(alpha: 0.35)
              : AppColors.hairline,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: ValueKey('program-week-$week'),
          tilePadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          leading: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: completed >= targets && targets > 0
                  ? AppColors.successTint
                  : isCurrentWeek
                      ? AppColors.primaryTint
                      : AppColors.surfaceAlt,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Text(
              'W$week',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: completed >= targets && targets > 0
                    ? AppColors.success
                    : isCurrentWeek
                        ? AppColors.primary
                        : AppColors.inkSoft,
              ),
            ),
          ),
          title: Text(
            'Week $week · $completed/$targets workouts completed',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          subtitle: targets > 0
              ? Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (completed / targets).clamp(0.0, 1.0),
                      minHeight: 5,
                      backgroundColor: AppColors.surfaceAlt,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        completed >= targets
                            ? AppColors.success
                            : AppColors.primary,
                      ),
                    ),
                  ),
                )
              : null,
          children: [
            for (final d in days) _buildWeekDayTile(d),
          ],
        ),
      ),
    );
  }

  Widget _buildWeekDayTile(ScheduledProgramDay d) {
    final isSelected = _selectedKey == d.key;
    final isComplete = c.isComplete(d.key);
    final status = c.status(d.key, _today);
    final isRest = d.definition.kind == 'rest';
    final isRecovery = d.definition.kind != 'workout' && !isRest;

    return Container(
      key: ValueKey('program-day-${d.key}'),
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        color: isSelected
            ? AppColors.primaryTint.withValues(alpha: 0.5)
            : AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isSelected
              ? AppColors.primary.withValues(alpha: 0.35)
              : AppColors.hairline.withValues(alpha: 0.6),
        ),
      ),
      child: ListTile(
        onTap: () => setState(() => _selectedKey = d.key),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        dense: true,
        leading: Icon(
          isComplete
              ? Icons.check_circle_rounded
              : isRest
                  ? Icons.nightlife_rounded
                  : isRecovery
                      ? Icons.spa_rounded
                      : Icons.fitness_center_rounded,
          color: isComplete
              ? AppColors.success
              : isSelected
                  ? AppColors.primary
                  : AppColors.inkSoft,
          size: 20,
        ),
        title: Text(
          '${_weekdayNames[d.date.weekday - 1]} ${_date(d.date)} · ${d.definition.category}',
          style: TextStyle(
            fontSize: 13,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
            color: AppColors.ink,
          ),
        ),
        subtitle: Text(
          status,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: isComplete
                ? AppColors.success
                : status.startsWith('Missed')
                    ? AppColors.danger
                    : AppColors.inkSoft,
          ),
        ),
        trailing: isSelected
            ? Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'Showing',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              )
            : const Icon(Icons.chevron_right_rounded,
                size: 18, color: AppColors.inkSoft),
      ),
    );
  }

  String _dayHeading(ScheduledProgramDay day) {
    if (day.definition.kind == 'rest') {
      return day.date == _today ? "Today's rest day" : 'Rest day';
    }
    if (day.definition.kind != 'workout') {
      return day.date == _today ? "Today's recovery" : 'Active recovery day';
    }
    if (day.date == _today) return "Today's workout";
    if (day.date.isAfter(_today)) return 'Upcoming workout';
    if (day.definition.kind == 'workout' &&
        !c.isComplete(day.key) &&
        c.status(day.key, _today).startsWith('Missed')) {
      return 'Missed workout';
    }
    return 'Scheduled day';
  }

  Widget _dayCard(ScheduledProgramDay day) {
    final d = day.definition, a = c.attempt(day.key);
    final exercises = d.routineSnapshot == null
        ? <PublishedRoutineExercise>[]
        : PublishedRoutine.fromDocument(
                d.routineId!, Map<String, dynamic>.from(d.routineSnapshot!))
            .exercises
            .where((e) => e.dayNumber == d.routineDay)
            .toList();
    final next = c.nextWorkout(afterKey: day.key);
    final isWorkout = d.kind == 'workout';
    final isComplete = c.isComplete(day.key);
    final statusText = c.status(day.key, _today);

    return Container(
      key: ValueKey('program-day-${d.key}'),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header Row: Date & Status Badge
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                'Week ${d.week} · ${_weekdayNames[day.date.weekday - 1]} ${_date(day.date)}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.inkSoft,
                ),
              ),
              _buildStatusBadge(day, statusText, isComplete),
            ],
          ),
          const SizedBox(height: 6),
          // Category headline + duration inline
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 2,
            children: [
              Text(
                d.category,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                  letterSpacing: -0.3,
                ),
              ),
              if (isWorkout)
                Text(
                  '${exercises.length} exercises · ~${d.routineSnapshot?['estimatedMinutes'] ?? 30} min',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: AppColors.inkSoft,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),

          // Rest / Recovery notification box if not a workout
          if (!isWorkout) ...[
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.hairline),
              ),
              child: Row(
                children: [
                  Icon(
                    d.kind == 'rest'
                        ? Icons.nightlife_rounded
                        : Icons.spa_rounded,
                    color: AppColors.primary,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      d.kind == 'rest'
                          ? 'Rest day. No workout is required.'
                          : 'Active recovery: keep activity gentle. No workout completion is required.',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.inkSoft,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
          ],

          // Exercises list
          if (exercises.isNotEmpty) ...[
            for (var i = 0; i < exercises.length; i++) ...[
              _buildExerciseItem(exercises[i], i),
            ],
            const SizedBox(height: 8),
          ],

          // Attempt summary
          if (a != null) ...[
            _buildAttemptSummary(a),
            const SizedBox(height: 8),
          ],

          // View workout summary button
          if (a?.isComplete == true && widget.onOpenSummary != null) ...[
            OutlinedButton.icon(
              onPressed: c.busy ? null : () => widget.onOpenSummary!(a!),
              icon: const Icon(Icons.analytics_outlined, size: 16),
              label: const Text('View workout summary'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 38),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 6),
          ],

          // Action buttons
          if (isWorkout && !isComplete) ...[
            FilledButton.icon(
              onPressed: c.busy ? null : () => _startDay(day),
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: Text(c.enrollment!.progress[day.key]?.skipped == true
                  ? 'Make up workout'
                  : c.enrollment!.progress[day.key]?.attemptId == null
                      ? 'Start scheduled routine'
                      : 'Resume scheduled routine'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 40),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                textStyle: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: c.busy ? null : () => _skip(day),
                  icon: const Icon(Icons.skip_next_rounded, size: 14),
                  label: const Text('Skip day'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(88, 32),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: c.busy ? null : () => _reschedule(day),
                  icon: const Icon(Icons.edit_calendar_rounded, size: 14),
                  label: const Text('Reschedule'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(98, 32),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                ),
              ],
            ),
            if (next != null) const SizedBox(height: 6),
          ],

          // Next scheduled workout
          if (next != null)
            InkWell(
              onTap: () => setState(() => _selectedKey = next.key),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.hairline),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.arrow_forward_rounded,
                        size: 13, color: AppColors.primary),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Next scheduled day · ${_date(next.date)}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.inkSoft,
                        ),
                        overflow: TextOverflow.ellipsis,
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

  Widget _buildStatusBadge(
      ScheduledProgramDay day, String statusText, bool isComplete) {
    Color bg = AppColors.primaryTint;
    Color fg = AppColors.primary;
    IconData icon = Icons.schedule_rounded;

    if (isComplete) {
      bg = AppColors.successTint;
      fg = AppColors.success;
      icon = Icons.check_circle_rounded;
    } else if (statusText.toLowerCase().contains('skipped')) {
      bg = AppColors.accentTint;
      fg = AppColors.accentDark;
      icon = Icons.skip_next_rounded;
    } else if (statusText.toLowerCase().contains('missed')) {
      bg = AppColors.dangerTint;
      fg = AppColors.danger;
      icon = Icons.error_outline_rounded;
    } else if (day.definition.kind == 'rest') {
      bg = AppColors.surfaceAlt;
      fg = AppColors.inkSoft;
      icon = Icons.nightlife_rounded;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 4),
          Text(
            statusText,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExerciseItem(PublishedRoutineExercise exercise, int index) {
    final presentation = ExercisePresentation.forExercise(
      exercise,
      organizationId: c.scope.organizationId,
    );
    final isAi = presentation.label == 'AI Tracked';

    return Container(
      margin: const EdgeInsets.only(top: 5),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.hairline.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: AppColors.primaryTint,
                  borderRadius: BorderRadius.circular(6),
                ),
                alignment: Alignment.center,
                child: Text(
                  '${index + 1}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  exercise.name,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: isAi ? AppColors.primaryTint : Colors.white,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: isAi
                        ? AppColors.primary.withValues(alpha: 0.25)
                        : AppColors.hairline,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isAi) ...[
                      const Icon(Icons.auto_awesome_rounded,
                          size: 9, color: AppColors.primary),
                      const SizedBox(width: 2),
                    ],
                    Text(
                      presentation.label,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: isAi ? AppColors.primary : AppColors.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Padding(
            padding: const EdgeInsets.only(left: 28),
            child: Text(
              presentation.targetsWithRest,
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.inkSoft,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAttemptSummary(RoutineAttempt a) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.successTint.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.success.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.emoji_events_rounded,
                  size: 16, color: AppColors.success),
              const SizedBox(width: 6),
              Text(
                'Summary · ${workoutAttemptLabel(a)}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.success,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${a.completedExercises}/${a.entries.length} exercises completed',
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 6),
          for (final result in a.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                '${a.routine.exercises[result.index].name}: '
                '${exerciseStatusLabel(result.status)} · '
                '${exerciseResultSummary(result)}',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.inkSoft,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
