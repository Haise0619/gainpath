import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gainpath_domain/gainpath_domain.dart';
import 'package:gainpath_domain/identity.dart';
import 'package:gainpath_identity/gainpath_identity.dart';
import '../../features/membership/payment_review_repository.dart';
import '../../features/membership/presentation/admin/refunds_screen.dart';
import 'catalog_edit_session_guard.dart';
import 'booking_factory.dart';
import '../../features/identity/presentation/admin/member_details_dialog.dart';

class AdminPaymentReviewRoute extends StatefulWidget {
  const AdminPaymentReviewRoute({
    super.key,
    required this.session,
    this.mode = PaymentsMode.transactions,
    this.onNavigateMode,
    this.initialBookingId,
  });
  final AuthSession session;
  final PaymentsMode mode;
  final String? initialBookingId;
  final ValueChanged<PaymentsMode>? onNavigateMode;

  @override
  State<AdminPaymentReviewRoute> createState() =>
      _AdminPaymentReviewRouteState();
}

class _AdminPaymentReviewRouteState extends State<AdminPaymentReviewRoute> {
  CatalogEditSessionGuard? _guard;
  PaymentReviewRepository? _repository;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_guard != null) return;
    final auth = context.read<AuthBloc>();
    final guard = CatalogEditSessionGuard(
        expected: widget.session,
        current: () => auth.state,
        changes: auth.stream);
    _guard = guard;
    _repository = FirebasePaymentReviewRepository(
        session: widget.session, isCurrent: guard.isCurrent);
  }

  @override
  void dispose() {
    _guard?.dispose();
    super.dispose();
  }

  void _openRelated(PaymentReviewRecord record) {
    if (!_guard!.isCurrent()) return;
    final auth = context.read<AuthBloc>();
    if (record.isMembership) {
      final directory = context.read<AdminMemberDirectoryRepository>();
      showDialog<void>(
          context: context,
          builder: (_) => BlocBuilder<AuthBloc, AuthState>(
              bloc: auth,
              builder: (_, state) => _guard!.isCurrent()
                  ? MemberDetailsDialog(
                      memberId: record.text('memberId'), repository: directory)
                  : const AlertDialog(
                      content: Text('Current Admin access required.'))));
    } else {
      final bookings = context.read<BookingListRepository>();
      Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => BlocProvider<AuthBloc>.value(
              value: auth,
              child: AdminBookingListRoute(
                  session: widget.session,
                  repository: bookings,
                  bookingId: record.id))));
    }
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<AuthBloc, AuthState>(
      builder: (_, state) => _guard!.isCurrent()
          ? PaymentsScreen(
              key: ValueKey(widget.mode),
              live: true,
              businessTransactions: true,
              onOpenRelated: _openRelated,
              repository: _repository!,
              isCurrent: _guard!.isCurrent,
              mode: widget.mode,
              initialBookingId: widget.initialBookingId,
              onNavigateMode: widget.onNavigateMode)
          : const Center(
              child: Text('Payment review unavailable for this session.')));
}
