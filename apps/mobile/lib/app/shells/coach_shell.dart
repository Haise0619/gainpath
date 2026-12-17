import '../../features/coaching/presentation/coach/availability_navigation_scope.dart';
import 'package:flutter/material.dart';
import '../../features/coaching/presentation/coach/roster_screen.dart';
import '../../features/coaching/presentation/coach/availability_screens.dart';
import '../../features/analytics/presentation/coach/earnings_screen.dart';
import '../../features/identity/presentation/coach/coach_account_screen.dart';
import '../di/coach_module8_dependencies.dart';

/// One Module 8 route tree; composition supplies Mock or Firebase data contracts.
class CoachShell extends StatefulWidget {
  const CoachShell(
      {super.key,
      this.module8,
      this.liveAvailabilityBuilder,
      this.liveRosterBuilder,
      this.liveEarningsBuilder,
      this.restrictUnsupportedWorkflows = false,
      this.initialIndex = 0});
  final CoachModule8Dependencies? module8;
  final WidgetBuilder? liveAvailabilityBuilder,
      liveRosterBuilder,
      liveEarningsBuilder;
  final bool restrictUnsupportedWorkflows;
  final int initialIndex;
  @override
  State<CoachShell> createState() => _CoachShellState();
}

class _CoachShellState extends State<CoachShell> {
  late int _index = widget.initialIndex;
  final _availabilityNavigation = AvailabilityNavigationController();
  bool _selectingTab = false;
  Future<void> _selectTab(int i) async {
    if (i == _index || _selectingTab) return;
    _selectingTab = true;
    try {
      if (_index == 1 &&
          _availabilityNavigation.beforeLeave != null &&
          !await _availabilityNavigation.beforeLeave!()) {
        return;
      }
      if (!mounted) return;
      setState(() {
        _index = i;
        if (i == 1) _availabilityVisited = true;
        if (i == 0) _rosterVisited = true;
        if (i == 2) _earningsVisited = true;
      });
    } finally {
      _selectingTab = false;
    }
  }

  CoachModule8Dependencies? _module8;
  late bool _availabilityVisited = widget.initialIndex == 1;
  late bool _rosterVisited = widget.initialIndex == 0;
  late bool _earningsVisited = widget.initialIndex == 2;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _module8 ??= widget.module8 ?? composeMockCoachModule8(context);
  }

  Widget unavailable(String title) => Scaffold(
      appBar: AppBar(title: Text(title)),
      body: const Center(
          child: Text(
              'Unavailable: this workflow is not connected to Firebase yet.')));
  @override
  Widget build(BuildContext context) {
    final dependencies = _module8!;
    return Scaffold(
        body: AvailabilityNavigationScope(
            controller: _availabilityNavigation,
            child: IndexedStack(index: _index, children: [
              widget.liveRosterBuilder != null
                  ? (_rosterVisited
                      ? widget.liveRosterBuilder!(context)
                      : const SizedBox.shrink())
                  : widget.restrictUnsupportedWorkflows
                      ? unavailable('Roster')
                      : const CoachRosterScreen(),
              widget.liveAvailabilityBuilder != null
                  ? (_availabilityVisited
                      ? widget.liveAvailabilityBuilder!(context)
                      : const SizedBox.shrink())
                  : widget.restrictUnsupportedWorkflows
                      ? unavailable('Availability')
                      : const AvailabilityScreen(),
              widget.liveEarningsBuilder != null
                  ? (_earningsVisited
                      ? widget.liveEarningsBuilder!(context)
                      : const SizedBox.shrink())
                  : EarningsScreen(
                      connected: widget.restrictUnsupportedWorkflows),
              CoachAccountScreen(
                  profileRepository: dependencies.profile,
                  accountRepository: dependencies.account),
            ])),
        bottomNavigationBar: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: _selectTab,
            destinations: const [
              NavigationDestination(
                  icon: Icon(Icons.event_note_outlined),
                  selectedIcon: Icon(Icons.event_note_rounded),
                  label: 'Roster'),
              NavigationDestination(
                  icon: Icon(Icons.calendar_month_outlined),
                  selectedIcon: Icon(Icons.calendar_month_rounded),
                  label: 'Availability'),
              NavigationDestination(
                  icon: Icon(Icons.payments_outlined),
                  selectedIcon: Icon(Icons.payments_rounded),
                  label: 'Earnings'),
              NavigationDestination(
                  icon: Icon(Icons.person_outline_rounded),
                  selectedIcon: Icon(Icons.person_rounded),
                  label: 'Profile'),
            ]));
  }
}
