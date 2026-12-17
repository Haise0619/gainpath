part of 'coach_earnings_routes.dart';

class CoachEarningDetailScreen extends StatelessWidget {
  const CoachEarningDetailScreen({
    super.key,
    required this.repository,
    required this.isCurrent,
    required this.bookingId,
    required this.onOpenSession,
  });

  final CoachEarningsRepository repository;
  final bool Function() isCurrent;
  final String bookingId;
  final void Function(PersistedBookingRecord) onOpenSession;

  @override
  Widget build(BuildContext context) =>
      _CoachReportLoadScreen<CoachEarningDetail>(
        key: ValueKey((repository, bookingId)),
        title: 'Earnings detail',
        loadingLabel: 'Loading earnings detail',
        errorMessage: 'Couldn’t load earnings detail.',
        isCurrent: isCurrent,
        load: () => repository.loadEarningDetail(bookingId),
        content: (context, detail) {
          final session = detail.session;
          final record = detail.bookingRecord;
          final confirmed = session.earningState == CoachEarningState.confirmed;
          return [
            _ReportCard(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _EarningsStatus(session.earningState),
                    const SizedBox(height: 14),
                    Text(session.booking.memberName,
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(session.serviceName),
                    Text(_sessionDate(record.startAtMillis)),
                    const SizedBox(height: 8),
                    Text('${record.durationMinutes} min · Malaysia time'),
                    const SizedBox(height: 8),
                    _DetailValue('Booking reference', record.bookingId),
                  ],
                ),
              ),
            ),
            _ReportCard(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Payment and earnings',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 12),
                    _DetailValue(
                        'Booking status', _statusLabel(record.rawStatus)),
                    if (session.sessionAmountMinor case final amount?)
                      _DetailValue('Gross session amount', _money(amount)),
                    if (detail.paymentStatus case final status?)
                      _DetailValue('Payment status', _statusLabel(status)),
                    if (detail.refundStatus case final status?)
                      if (status != 'none')
                        _DetailValue('Refund status', _statusLabel(status)),
                    if (detail.collectedMinor case final collected?)
                      _DetailValue('Original payment', _money(collected)),
                    if (confirmed) ...[
                      _DetailValue('Eligible session revenue',
                          _money(session.grossMinor)),
                      _DetailValue(
                          'Platform share', _money(session.platformMinor)),
                      const _DetailValue('Coach share', '80%'),
                      _DetailValue('Confirmed coach earnings',
                          _money(session.coachMinor)),
                    ],
                    if (session.reversedMinor > 0)
                      _DetailValue(
                          'Reversed earnings', _money(session.reversedMinor)),
                  ],
                ),
              ),
            ),
            OutlinedButton.icon(
              onPressed: () {
                if (isCurrent()) onOpenSession(record);
              },
              icon: const Icon(Icons.event_note_outlined),
              label: const Text('View session details'),
            ),
          ];
        },
      );
}

String _statusLabel(String status) {
  final readable = status.replaceAll('_', ' ').trim();
  return readable.isEmpty
      ? 'Unavailable'
      : '${readable[0].toUpperCase()}${readable.substring(1)}';
}

class _DetailValue extends StatelessWidget {
  const _DetailValue(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(label)),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
}

class _CoachReportLoadScreen<T extends Object> extends StatefulWidget {
  const _CoachReportLoadScreen({
    super.key,
    required this.title,
    required this.loadingLabel,
    required this.errorMessage,
    required this.isCurrent,
    required this.load,
    required this.content,
  });

  final String title, loadingLabel, errorMessage;
  final bool Function() isCurrent;
  final Future<T> Function() load;
  final List<Widget> Function(BuildContext, T) content;

  @override
  State<_CoachReportLoadScreen<T>> createState() =>
      _CoachReportLoadScreenState<T>();
}

class _CoachReportLoadScreenState<T extends Object>
    extends State<_CoachReportLoadScreen<T>> {
  T? _data;
  bool _loading = true;
  bool _failed = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted || !widget.isCurrent()) return;
    final request = ++_request;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final data = await widget.load();
      if (!mounted || !widget.isCurrent() || request != _request) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || !widget.isCurrent() || request != _request) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: !widget.isCurrent()
          ? const SizedBox.shrink()
          : _ReportList(
              onRefresh: _load,
              children: [
                if (_loading && data == null)
                  _ReportLoading(label: widget.loadingLabel),
                if (_failed)
                  _ReportNotice(
                    icon: Icons.cloud_off_outlined,
                    message: widget.errorMessage,
                    onRetry: _load,
                  ),
                if (data != null) ...widget.content(context, data),
              ],
            ),
    );
  }
}
