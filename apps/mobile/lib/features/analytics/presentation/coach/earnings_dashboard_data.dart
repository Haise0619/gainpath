part of 'earnings_screen.dart';

const _monthNames = <String>[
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
  'Dec',
];

const _day = Duration(days: 1);

String _shortDate(DateTime date) =>
    '${date.day} ${_monthNames[date.month - 1]}';

String _dateRange(DateTime first, DateTime last) {
  if (first == last) return _shortDate(first);
  if (first.year != last.year) {
    return '${_shortDate(first)} ${first.year} – ${_shortDate(last)} ${last.year}';
  }
  if (first.month == last.month) {
    return '${first.day}–${last.day} ${_monthNames[last.month - 1]}';
  }
  return '${_shortDate(first)} – ${_shortDate(last)}';
}

String _isoDate(DateTime date) => date.toIso8601String().split('T').first;

DateTime _sessionDay(Booking booking) {
  final local = coachMalaysiaTime(booking.start.millisecondsSinceEpoch);
  return DateTime.utc(local.year, local.month, local.day);
}

String _money(num minor) => 'RM ${(minor / 100).toStringAsFixed(2)}';

String _count(int count, String singular, [String? plural]) =>
    '$count ${count == 1 ? singular : plural ?? '${singular}s'}';

String _memberName(Booking booking) {
  final name = booking.memberName.trim();
  return name.isEmpty ? 'Member' : name;
}

enum _PeriodGrouping {
  week('Week'),
  month('Month');

  const _PeriodGrouping(this.label);
  final String label;
}

class _EarningsPeriod {
  _EarningsPeriod(this.first, this.last);

  final DateTime first;
  final DateTime last;
  int totalMinor = 0;
  int eligibleCount = 0;

  String get id => _isoDate(first);
  String get throughDate => _isoDate(last);
  String get label => _dateRange(first, last);
  String axisLabel(_PeriodGrouping grouping) => grouping == _PeriodGrouping.week
      ? _shortDate(first)
      : _monthNames[first.month - 1];
}

List<_EarningsPeriod> _periods(
  DateTime first,
  DateTime last,
  List<CoachReportSession> eligible,
  _PeriodGrouping grouping,
) {
  DateTime periodStart(DateTime date) => switch (grouping) {
        _PeriodGrouping.week =>
          date.subtract(Duration(days: date.weekday - DateTime.monday)),
        _PeriodGrouping.month => DateTime.utc(date.year, date.month),
      };

  DateTime nextPeriod(DateTime start) => switch (grouping) {
        _PeriodGrouping.week => start.add(const Duration(days: 7)),
        _PeriodGrouping.month => DateTime.utc(start.year, start.month + 1),
      };

  final periods = <DateTime, _EarningsPeriod>{};
  for (var start = periodStart(first);
      !start.isAfter(last);
      start = nextPeriod(start)) {
    final end = nextPeriod(start).subtract(_day);
    periods[start] = _EarningsPeriod(
      start.isBefore(first) ? first : start,
      end.isAfter(last) ? last : end,
    );
  }
  for (final session in eligible) {
    final period = periods[periodStart(_sessionDay(session.booking))]!;
    period.totalMinor += session.coachMinor;
    period.eligibleCount++;
  }
  return periods.values.toList();
}

class _BookingRetention {
  _BookingRetention(List<CoachReportSession> records)
      : total = records.length,
        counts = <String, int>{} {
    for (final session in records) {
      final status = session.rawStatus ?? session.booking.status.name;
      counts.update(status, (count) => count + 1, ifAbsent: () => 1);
    }
  }

  final int total;
  final Map<String, int> counts;

  int get confirmed => counts['confirmed'] ?? 0;
  int get completed => counts['completed'] ?? 0;
  int get retained => confirmed + completed;
  int get pending => (counts['pending_hold'] ?? 0) + (counts['pending'] ?? 0);
  int get cancelled => counts['cancelled'] ?? 0;
  int get expired => counts['expired'] ?? 0;
  int get refunded => counts['refunded'] ?? 0;
  int get other => total - retained - pending - cancelled - expired - refunded;
  int? get percentage => total == 0 ? null : (retained * 100 / total).round();
}

class _ClientEarnings {
  _ClientEarnings({required this.id, required this.name});

  final String id;
  final String name;
  int earnedMinor = 0;
  int completedCount = 0;
}

List<_ClientEarnings> _topClients(List<CoachReportSession> completed) {
  final clients = <String, _ClientEarnings>{};
  for (final session in completed) {
    final memberId = session.memberId;
    if (memberId == null || memberId.isEmpty) continue;
    final client = clients.putIfAbsent(
      memberId,
      () => _ClientEarnings(id: memberId, name: _memberName(session.booking)),
    );
    if (session.eligible) client.earnedMinor += session.coachMinor;
    client.completedCount++;
  }
  return clients.values.toList()
    ..sort((a, b) {
      final amount = b.earnedMinor.compareTo(a.earnedMinor);
      return amount == 0 ? a.id.compareTo(b.id) : amount;
    });
}
