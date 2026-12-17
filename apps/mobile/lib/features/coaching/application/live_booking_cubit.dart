import 'dart:math';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gainpath_domain/gainpath_domain.dart';

class LiveBookingState {
  const LiveBookingState(
      {this.options,
      this.intent,
      this.hold,
      this.busy = false,
      this.uncertain = false,
      this.message});
  final BookingOptionsContext? options;
  final CreateBookingHoldRequest? intent;
  final BookingHold? hold;
  final bool busy, uncertain;
  final String? message;
}

class LiveBookingCubit extends Cubit<LiveBookingState> {
  LiveBookingCubit(
      {required this.options,
      required this.writer,
      required this.coachId,
      required this.isCurrent,
      String Function()? requestId})
      : _requestId = requestId ?? _newId,
        super(const LiveBookingState());
  final MemberBookingOptionsRepository options;
  final BookingRepository writer;
  final String coachId;
  final bool Function() isCurrent;
  final String Function() _requestId;
  int _generation = 0;
  static String _newId() {
    final random = Random.secure();
    return List.generate(
            24, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
  }

  bool _current(int generation) {
    if (isClosed) return false;
    if (!isCurrent()) {
      _generation++;
      emit(const LiveBookingState(
          message: 'Bookings unavailable for this session.'));
      return false;
    }
    return generation == _generation;
  }

  Future<void> refresh({String? localDate, int? durationMinutes}) async {
    if (state.busy || state.uncertain || !_current(_generation)) return;
    final generation = ++_generation;
    final duration = durationMinutes ?? state.options?.durationMinutes ?? 60;
    final date = localDate ?? state.options?.localDate;
    emit(const LiveBookingState(busy: true));
    try {
      final result = await options.load(
          coachId: coachId, localDate: date, durationMinutes: duration);
      if (_current(generation)) emit(LiveBookingState(options: result));
    } catch (error) {
      if (_current(generation)) emit(LiveBookingState(message: _safe(error)));
    }
  }

  void select(BookingOption option) {
    if (state.busy ||
        state.uncertain ||
        state.hold != null ||
        !_current(_generation)) {
      return;
    }
    final context = state.options;
    if (context == null || !context.options.contains(option)) return;
    if (state.intent?.startAt == option.startAt &&
        state.intent?.branchId.value == option.branchId &&
        state.intent?.durationMinutes == context.durationMinutes) {
      return;
    }
    final scope = options.scope;
    emit(LiveBookingState(
        options: context,
        intent: CreateBookingHoldRequest(
            requestId: _requestId(),
            organizationId: OrganizationId(scope.organizationId),
            memberId: UserId(scope.userId),
            coachId: UserId(coachId),
            branchId: BranchId(option.branchId),
            startAt: option.startAt,
            durationMinutes: context.durationMinutes)));
  }

  /// Reuse an account-guarded calendar read; creating a hold still revalidates it.
  void useAvailability(BookingOptionsContext context) {
    if (state.busy ||
        state.uncertain ||
        state.hold != null ||
        !_current(_generation) ||
        context.coachId != coachId ||
        context.durationMinutes != 60) {
      return;
    }
    _generation++;
    emit(LiveBookingState(options: context));
  }

  Future<void> submit() async {
    if (state.busy ||
        state.hold != null ||
        state.intent == null ||
        !_current(_generation)) {
      return;
    }
    final generation = ++_generation;
    final intent = state.intent!;
    final context = state.options;
    final wasUncertain = state.uncertain;
    emit(LiveBookingState(
        options: context,
        intent: intent,
        busy: true,
        uncertain: state.uncertain));
    try {
      final hold = await writer.createHold(intent);
      if (_current(generation)) {
        emit(LiveBookingState(options: context, intent: intent, hold: hold));
      }
    } catch (error) {
      if (!_current(generation)) return;
      final code = error is BookingException ? error.code : 'unknown';
      if (!wasUncertain && {'aborted', 'resource-exhausted'}.contains(code)) {
        emit(LiveBookingState(options: context, message: _safe(error)));
        await refresh();
        if (_current(_generation)) {
          emit(LiveBookingState(
              options: state.options,
              message: 'Availability changed. Select a time again.'));
        }
      } else {
        // Only explicit pre-write rejections are certain. Malformed replies and
        // transport failures may follow a committed write: preserve the intent.
        final uncertain = wasUncertain ||
            !{
              'permission-denied',
              'unauthenticated',
              'invalid-argument',
              'failed-precondition',
              'app-check-unavailable'
            }.contains(code);
        emit(LiveBookingState(
            options: context,
            intent: intent,
            uncertain: uncertain,
            message: _safe(error)));
      }
    }
  }

  /// Caller must first show the warning that the original hold may still exist.
  void discardUncertainIntent() {
    if (state.busy || !_current(_generation)) return;
    _generation++;
    emit(LiveBookingState(
        options: state.options,
        message:
            'Intent discarded here. Any existing hold remains unchanged. Refresh My bookings.'));
  }

  /// Caller has confirmed closure through the owned server cancellation command.
  /// Never use a local timer or a transport failure as closure evidence.
  void clearClosedHold() {
    if (state.busy || state.hold == null || !_current(_generation)) return;
    _generation++;
    emit(LiveBookingState(options: state.options));
  }

  static String _safe(Object error) => error is BookingException
      ? error.message
      : const BookingException('unknown').message;
}

class BookingListState {
  const BookingListState(
      {this.page,
      this.records = const [],
      this.busy = false,
      this.loadingMore = false,
      this.paginationError = false,
      this.message});
  final BookingPage? page;
  final List<PersistedBookingRecord> records;
  final bool busy, loadingMore, paginationError;
  final String? message;
}

class BookingListCubit extends Cubit<BookingListState> {
  BookingListCubit(
      {required this.repository,
      required this.isCurrent,
      this.coachId,
      this.loadMemberOverview = false})
      : super(const BookingListState());
  final BookingListRepository repository;
  final bool Function() isCurrent;
  final String? coachId;
  final bool loadMemberOverview;
  int _generation = 0;
  bool _current(int generation) {
    if (isClosed) return false;
    if (!isCurrent()) {
      _generation++;
      emit(const BookingListState(
          message: 'Bookings unavailable for this session.'));
      return false;
    }
    return generation == _generation;
  }

  String? _firstLocalDate, _todayLocalDate;
  String? get todayLocalDate => _todayLocalDate;
  bool recentHistory = false;
  String _historyStart(String today) => DateTime.parse('${today}T00:00:00Z')
      .subtract(Duration(days: coachId == null ? 29 : 30))
      .toIso8601String()
      .substring(0, 10);
  Future<void> showRecentHistory(bool recent) async {
    if (recent == recentHistory) return;
    if (coachId != null && repository is CoachBookingHistoryRepository) {
      await _load(false, history: recent);
      return;
    }
    if (state.busy || _todayLocalDate == null) return;
    if (loadMemberOverview) {
      recentHistory = recent;
      emit(BookingListState(
          page: state.page, records: state.records, message: state.message));
      return;
    }
    await _load(false, history: recent);
  }

  Future<void> refresh() =>
      loadMemberOverview ? _refreshMemberOverview() : _load(false);

  Future<void> _refreshMemberOverview() async {
    if (state.busy || !_current(_generation)) return;
    final generation = ++_generation;
    final previous = state;
    emit(BookingListState(
        page: previous.page, records: previous.records, busy: true));
    try {
      final upcoming = await repository.load(dayCount: 30);
      if (!_current(generation)) return;
      final historyStart = _historyStart(upcoming.firstLocalDate);
      final records = <String, PersistedBookingRecord>{};
      var incomplete = false;

      Future<void> collect(BookingPage page, String first) async {
        while (_current(generation)) {
          incomplete = incomplete || page.omittedInvalidRecords > 0;
          for (final record in page.records) {
            records[record.bookingId] = record;
          }
          final cursor = page.nextCursor;
          if (cursor == null) return;
          final next = await repository.load(
              firstLocalDate: first, dayCount: 30, cursor: cursor);
          if (next.nextCursor case final nextCursor?
              when nextCursor.startAtMillis < cursor.startAtMillis ||
                  (nextCursor.startAtMillis == cursor.startAtMillis &&
                      nextCursor.bookingId.compareTo(cursor.bookingId) <= 0)) {
            throw const BookingException('failed-precondition');
          }
          page = next;
        }
      }

      // The ranges meet at today's date. The upcoming read wins when an ID
      // appears in both ranges.
      final history =
          await repository.load(firstLocalDate: historyStart, dayCount: 30);
      await collect(history, historyStart);
      await collect(upcoming, upcoming.firstLocalDate);
      if (!_current(generation)) return;
      _todayLocalDate = upcoming.firstLocalDate;
      final sorted = records.values.toList()
        ..sort((a, b) {
          final order = a.startAtMillis.compareTo(b.startAtMillis);
          return order == 0 ? a.bookingId.compareTo(b.bookingId) : order;
        });
      emit(BookingListState(
          page: BookingPage(
              serverNowMillis: history.serverNowMillis,
              timeZone: upcoming.timeZone,
              firstLocalDate: upcoming.firstLocalDate,
              throughLocalDate: upcoming.throughLocalDate,
              records: const []),
          records: List.unmodifiable(sorted),
          message: incomplete
              ? 'Some booking records could not be displayed.'
              : null));
    } catch (error) {
      if (!_current(generation)) return;
      emit(BookingListState(
          page: previous.page,
          records: previous.records,
          message: 'Could not refresh your bookings. Pull down to try again.'));
    }
  }

  Future<void> loadMore() => _load(true);
  Future<void> _load(bool more, {bool? history}) async {
    final reader = repository;
    final newestFirst =
        coachId != null && reader is CoachBookingHistoryRepository;
    final changingCoachRange = newestFirst && history != null;
    if ((state.busy && !changingCoachRange) ||
        !_current(_generation) ||
        (more && state.page?.nextCursor == null)) {
      return;
    }
    final generation = ++_generation;
    final previous = changingCoachRange ? const BookingListState() : state;
    final requestedHistory = history ?? recentHistory;
    final coachHistory = newestFirst && requestedHistory;
    if (changingCoachRange) recentHistory = requestedHistory;
    var requestedToday = _todayLocalDate;
    var requestedFirst = newestFirst
        ? null
        : history == null
            ? _firstLocalDate
            : requestedHistory
                ? _historyStart(_todayLocalDate!)
                : null;
    emit(BookingListState(
        page: previous.page,
        records: previous.records,
        busy: true,
        loadingMore: more && coachHistory));
    try {
      if (requestedHistory && coachId == null && !more) {
        // Obtain today's organization-local date from the server. Manual
        // historical refresh must advance correctly across midnight/DST and
        // must not depend on the phone's timezone or a stale initial page.
        final anchor = await repository.load(dayCount: 1);
        if (!_current(generation)) return;
        requestedToday = anchor.firstLocalDate;
        requestedFirst = _historyStart(requestedToday);
      }
      final cursor = more ? previous.page!.nextCursor : null;
      final page = coachHistory
          ? await (reader as CoachBookingHistoryRepository).loadCoachHistory(
              coachId: coachId!,
              firstLocalDate: more ? previous.page!.firstLocalDate : null,
              cursor: cursor)
          : await reader.load(
              coachId: coachId,
              dayCount: coachId == null ? 30 : null,
              firstLocalDate:
                  more ? previous.page!.firstLocalDate : requestedFirst,
              cursor: cursor);
      if (_current(generation)) {
        if (coachHistory && cursor != null) {
          final first = page.records.firstOrNull;
          if (page.throughLocalDate != previous.page!.throughLocalDate ||
              page.timeZone != previous.page!.timeZone ||
              (first != null &&
                  (first.startAtMillis > cursor.startAtMillis ||
                      (first.startAtMillis == cursor.startAtMillis &&
                          first.bookingId.compareTo(cursor.bookingId) >= 0)))) {
            throw const BookingException('failed-precondition');
          }
        }
        if (!more) {
          recentHistory = requestedHistory;
          _firstLocalDate = requestedFirst;
          _todayLocalDate = coachHistory
              ? page.throughLocalDate
              : requestedHistory
                  ? requestedToday
                  : page.firstLocalDate;
        }
        final records = {
          if (more)
            for (final record in previous.records) record.bookingId: record,
          for (final record in page.records) record.bookingId: record,
        };
        emit(BookingListState(
            page: page, records: List.unmodifiable(records.values)));
      }
    } catch (error) {
      if (_current(generation)) {
        emit(BookingListState(
            page: previous.page,
            records: previous.records,
            paginationError: more && coachHistory,
            message: more && coachHistory
                ? null
                : error is BookingException
                    ? error.message
                    : const BookingException('unknown').message));
      }
    }
  }
}

String bookingStatusLabel(PersistedBookingRecord record, int serverNowMillis) =>
    record.status == BookingStatus.pendingHold
        ? serverNowMillis >= record.holdExpiresAtMillis
            ? 'Pending hold — time elapsed; awaiting server expiry.'
            : 'Pending hold — not a paid reservation.'
        : record.rawStatus;
