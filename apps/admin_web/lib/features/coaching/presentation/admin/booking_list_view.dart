import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gainpath_domain/gainpath_domain.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import '../../application/booking_list_cubit.dart';

typedef AdminBookingFocus = ({
  PersistedBookingRecord booking,
  String? branchName,
  String? coachName
});

class AdminBookingListView extends StatefulWidget {
  const AdminBookingListView(
      {super.key,
      required this.repository,
      required this.isCurrent,
      this.onReturn,
      this.coachId,
      this.branchId,
      this.loadFocusedBooking,
      this.title = 'Coach bookings'});
  final VoidCallback? onReturn;
  final BookingListRepository repository;
  final bool Function() isCurrent;
  final String? coachId;
  final String? branchId;
  final String title;
  final Future<AdminBookingFocus> Function()? loadFocusedBooking;
  @override
  State<AdminBookingListView> createState() => _AdminBookingListViewState();
}

class _AdminBookingListViewState extends State<AdminBookingListView> {
  late final controller = BookingListCubit(
      repository: widget.repository,
      isCurrent: widget.isCurrent,
      branchId: widget.branchId,
      coachId: widget.coachId)
    ..refresh();
  late Future<AdminBookingFocus> _focused = widget.loadFocusedBooking!();

  @override
  void dispose() {
    if (widget.loadFocusedBooking == null) controller.close();
    super.dispose();
  }

  Widget _returnButton() => Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: widget.onReturn ?? () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back, size: 18),
          label: Text(widget.onReturn != null
              ? 'Back to Coach Profile Review'
              : 'Return'),
        ),
      );

  Widget _bookingCard(
    BuildContext context,
    PersistedBookingRecord record,
    int serverNowMillis,
    String timeZone, {
    String? branchName,
    String? coachName,
    String? localDate,
    bool showPaymentMethod = true,
  }) {
    final status = bookingStatusLabel(record, serverNowMillis);
    final color = switch (record.rawStatus) {
      'completed' => const Color(0xFF167C48),
      'cancelled' => const Color(0xFF9A3742),
      'confirmed' => AppColors.primary,
      _ => const Color(0xFF8A5C00),
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.hairline)),
      child: Padding(
          padding: const EdgeInsets.all(20),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 16,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(record.memberDisplayName ?? 'Coaching session',
                      style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink)),
                  Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                          color: color.withValues(alpha: .08),
                          borderRadius: BorderRadius.circular(20)),
                      child: Text(
                          status.isEmpty
                              ? 'Unknown status'
                              : '${status[0].toUpperCase()}${status.substring(1)}',
                          style: TextStyle(
                              color: color, fontWeight: FontWeight.w600))),
                ]),
            const SizedBox(height: 16),
            Wrap(spacing: 24, runSpacing: 12, children: [
              _sessionFact(
                  Icons.calendar_today_outlined, localDate ?? record.localDate),
              _sessionFact(
                  Icons.schedule, '${record.startLabel} – ${record.endLabel}'),
              _sessionFact(
                  Icons.timelapse, '${record.durationMinutes} minutes'),
              _sessionFact(
                  Icons.location_on_outlined, branchName ?? record.branchId),
            ]),
            if (coachName != null) ...[
              const SizedBox(height: 12),
              Text('Coach: $coachName'),
            ],
            if (record.timeZone != timeZone) ...[
              const SizedBox(height: 12),
              const Text(
                  'Timezone differs from current policy; review original times.'),
            ],
            if (record.resolution != null) ...[
              const SizedBox(height: 12),
              Text(record.resolution == 'hold_expired'
                  ? 'Closed because the reservation hold expired.'
                  : 'Cancelled by the member.'),
            ],
            if (showPaymentMethod) ...[
              const Divider(height: 32),
              PaymentMethodSummary(
                  label: record.selectedPaymentMethod == null
                      ? 'Not recorded'
                      : '${record.selectedPaymentMethod!.choice.categoryLabel} · ${record.selectedPaymentMethod!.choice.name}',
                  category:
                      'Preferred payment method · payment status is separate',
                  iconKey: record.selectedPaymentMethod?.choice.iconKey ??
                      'unknown'),
            ],
            const SizedBox(height: 8),
            ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 12),
                title: const Text('Booking reference',
                    style: TextStyle(fontSize: 13, color: AppColors.inkSoft)),
                children: [
                  for (final line in [
                    'Booking ID: ${record.bookingId}',
                    'Coach ID: ${record.coachId}',
                    'Member ID: ${record.memberId}',
                    'Branch ID: ${record.branchId}',
                    'Timezone: ${record.timeZone}',
                    'Reservation hold expiry: ${record.expiryLabel}',
                  ])
                    Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: SelectableText(line))),
                ]),
          ])),
    );
  }

  Widget _sessionFact(IconData icon, String text) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 17, color: AppColors.primary),
        const SizedBox(width: 8),
        Flexible(
            child: Text(text,
                style: const TextStyle(color: AppColors.ink, fontSize: 14))),
      ]);

  Widget _focusedView() => Scaffold(
        appBar: AppBar(
            leading: widget.onReturn != null || Navigator.of(context).canPop()
                ? BackButton(onPressed: widget.onReturn)
                : null,
            title: const Text('Booking details'),
            actions: [
              IconButton(
                tooltip: 'Refresh booking',
                onPressed: () =>
                    setState(() => _focused = widget.loadFocusedBooking!()),
                icon: const Icon(Icons.refresh),
              ),
            ]),
        body: FutureBuilder<AdminBookingFocus>(
          future: _focused,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final focus = snapshot.data;
            if (focus == null || !widget.isCurrent()) {
              return const Center(
                  child: Text('This booking is no longer available.'));
            }
            final date = focus.booking.startAt
                .add(const Duration(hours: 8))
                .toIso8601String()
                .substring(0, 10);
            return ListView(padding: const EdgeInsets.all(24), children: [
              _bookingCard(context, focus.booking,
                  DateTime.now().millisecondsSinceEpoch, 'Asia/Kuala_Lumpur',
                  branchName: focus.branchName ?? 'Unavailable branch',
                  coachName: focus.coachName,
                  localDate: date,
                  showPaymentMethod: false),
            ]);
          },
        ),
      );

  @override
  Widget build(BuildContext context) => widget.loadFocusedBooking != null
      ? _focusedView()
      : Scaffold(
          appBar: AppBar(title: Text(widget.title), actions: [
            IconButton(
                tooltip: 'Refresh bookings',
                onPressed: controller.refresh,
                icon: const Icon(Icons.refresh))
          ]),
          body: BlocBuilder<BookingListCubit, BookingListState>(
              bloc: controller,
              builder: (context, state) {
                if (!widget.isCurrent()) {
                  return const Center(
                      child: Text('Bookings unavailable for this session.'));
                }
                final records = state.records.where((record) =>
                    widget.branchId == null ||
                    record.branchId == widget.branchId);
                return ListView(padding: const EdgeInsets.all(24), children: [
                  _returnButton(),
                  const SizedBox(height: 12),
                  if (widget.branchId != null)
                    Text('Branch: ${widget.branchId}'),
                  const Text(
                      'Review sessions in the date range below. Reservation holds do not confirm payment.'),
                  if (state.busy) const LinearProgressIndicator(),
                  if (state.message != null) Text(state.message!),
                  if (state.page != null)
                    Text(
                        '${state.page!.firstLocalDate} – ${state.page!.throughLocalDate} · ${state.page!.timeZone}'),
                  const SizedBox(height: 20),
                  if (!state.busy && state.page != null && records.isEmpty)
                    Text(state.page?.nextCursor != null
                        ? 'No matching bookings in the loaded results. Load more to continue.'
                        : 'No bookings in this upcoming range.'),
                  for (final record in records)
                    _bookingCard(context, record, state.page!.serverNowMillis,
                        state.page!.timeZone),
                  if (state.page?.nextCursor != null)
                    TextButton(
                        onPressed: state.busy ? null : controller.loadMore,
                        child: const Text('Load more bookings')),
                ]);
              }));
}
