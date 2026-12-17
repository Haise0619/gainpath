import 'dart:async';
import 'package:flutter/material.dart';
import 'package:gainpath_domain/content.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_domain/gainpath_domain.dart' show AuthSession;
import 'package:gainpath_ui/gainpath_ui.dart';
import '../di/booking_factory.dart';
import '../../features/coaching/presentation/member/widgets/booking_location.dart';
import '../../features/recommendation/application/member_recommendation_repository.dart';
import '../../features/recommendation/presentation/member/member_recommendation_sheet.dart';
import 'member_notification_badge.dart';

enum NotificationCategoryFilter {
  all,
  announcements,
  coaching,
  bookings,
  recommendations,
}

class UnifiedNotificationItem {
  const UnifiedNotificationItem({
    required this.id,
    required this.category,
    required this.title,
    required this.message,
    this.timestamp,
    this.isRead,
    this.noticeId,
    this.bookingId,
    this.groupClassId,
    this.announcement,
    this.recommendation,
  });

  final String id;
  final NotificationCategoryFilter category;
  final String title;
  final String message;
  final DateTime? timestamp;
  final bool? isRead;
  final String? noticeId;
  final String? bookingId, groupClassId;
  final Announcement? announcement;
  final RecommendationNotice? recommendation;
}

/// Full-screen Member Notification Center unifying gym announcements,
/// coach session notices, and booking updates.
class MemberNotificationsScreen extends StatefulWidget {
  const MemberNotificationsScreen({
    super.key,
    this.session,
    this.announcementReader,
    this.notificationBadge,
    this.module9Repository,
    this.bookingListFactory,
    required this.isCurrent,
    this.onOpenBookings,
    this.onOpenGroupClass,
    this.initialItems,
    this.recommendationRepository,
    this.onOpenRecommendationTarget,
    this.recommendationPhotoBuilder,
    this.onBrowseCoaches,
  });

  final AuthSession? session;
  final AnnouncementReader? announcementReader;
  final MemberNotificationBadge? notificationBadge;
  final Module9Repository? module9Repository;
  final BookingListFactory? bookingListFactory;
  final bool Function() isCurrent;
  final VoidCallback? onOpenBookings;
  final ValueChanged<String>? onOpenGroupClass;
  final List<UnifiedNotificationItem>? initialItems;
  final MemberRecommendationRepository? recommendationRepository;
  final MemberRecommendationOpener? onOpenRecommendationTarget;
  final MemberRecommendationPhotoBuilder? recommendationPhotoBuilder;
  final VoidCallback? onBrowseCoaches;

  @override
  State<MemberNotificationsScreen> createState() =>
      _MemberNotificationsScreenState();
}

class _MemberNotificationsScreenState extends State<MemberNotificationsScreen> {
  NotificationCategoryFilter _selectedFilter = NotificationCategoryFilter.all;
  final List<UnifiedNotificationItem> _items = [];
  bool _loading = false;
  bool _loadingMore = false;
  String? _nextInboxCursor;
  String? _nextAnnouncementCursor;
  int _generation = 0;
  String? _error;
  StreamSubscription<void>? _inboxUpdates;
  Timer? _signalDebounce;
  bool _refreshing = false, _refreshPending = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialItems != null) {
      _items.addAll(widget.initialItems!);
    } else {
      _load();
    }
    if (widget.module9Repository != null) {
      _inboxUpdates = widget.module9Repository!.watchInbox().listen((_) {
        _signalDebounce?.cancel();
        _signalDebounce = Timer(const Duration(milliseconds: 250), () {
          if (!_current) return;
          if (_refreshing) {
            _refreshPending = true;
            return;
          }
          _load(silent: true);
        });
      }, onError: (_) {/* Manual and pull-to-refresh remain available */});
    }
  }

  @override
  void dispose() {
    _generation++;
    unawaited(_inboxUpdates?.cancel());
    _signalDebounce?.cancel();
    super.dispose();
  }

  bool get _current => mounted && widget.isCurrent();

  bool get _includesAnnouncements =>
      _selectedFilter == NotificationCategoryFilter.all ||
      _selectedFilter == NotificationCategoryFilter.announcements;

  bool get _includesInbox =>
      _selectedFilter != NotificationCategoryFilter.announcements;

  Future<AnnouncementPage> _loadAnnouncementPage(String? cursor) async {
    final reader = widget.announcementReader!;
    final visited = <String>{};
    while (_current) {
      if (cursor != null && !visited.add(cursor)) {
        throw const FormatException('Invalid announcement cursor');
      }
      final page = await reader.loadAnnouncements(afterId: cursor);
      final now = DateTime.now();
      final active = page.items.where((item) =>
          item.displayStatusAt(now) == AnnouncementDisplayStatus.active);
      if (page.nextCursor != null && visited.contains(page.nextCursor)) {
        throw const FormatException('Invalid announcement cursor');
      }
      if (active.isNotEmpty || page.nextCursor == null) {
        return AnnouncementPage(active, nextCursor: page.nextCursor);
      }
      cursor = page.nextCursor;
    }
    return AnnouncementPage([]);
  }

  UnifiedNotificationItem _announcementItem(Announcement entry) =>
      UnifiedNotificationItem(
        id: 'announcement_${entry.id}',
        category: NotificationCategoryFilter.announcements,
        title: entry.title,
        message: entry.body,
        timestamp: entry.validFrom,
        isRead: widget.notificationBadge?.isAnnouncementRead(entry),
        announcement: entry,
      );

  UnifiedNotificationItem _noticeItem(MemberNotice notice) =>
      UnifiedNotificationItem(
        id: 'notice_${notice.id}',
        category: notice.recommendation != null
            ? NotificationCategoryFilter.recommendations
            : notice.bookingId != null
                ? NotificationCategoryFilter.bookings
                : NotificationCategoryFilter.coaching,
        title: notice.title,
        message: notice.message,
        timestamp: notice.createdAt,
        isRead: notice.read,
        noticeId: notice.id,
        bookingId: notice.bookingId,
        groupClassId: notice.groupClassId,
        recommendation: notice.recommendation,
      );

  void _sortItems(List<UnifiedNotificationItem> items) {
    final first = DateTime.fromMillisecondsSinceEpoch(0);
    items
        .sort((a, b) => (b.timestamp ?? first).compareTo(a.timestamp ?? first));
  }

  Future<void> _load({bool silent = false}) async {
    if (!_current) return;
    _refreshing = true;
    final generation = ++_generation;
    String? nextInboxCursor;
    String? nextAnnouncementCursor;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    final newItems = <UnifiedNotificationItem>[];
    String? loadError;

    // 1. Gym announcements
    if (widget.announcementReader != null) {
      try {
        await widget.notificationBadge?.prepareAnnouncements();
        final page = await _loadAnnouncementPage(null);
        nextAnnouncementCursor = page.nextCursor;
        newItems.addAll(page.items.map(_announcementItem));
      } catch (_) {
        loadError = 'Could not load gym announcements.';
      }
    }

    // 2. Coaching & booking notices from Module 9
    if (widget.module9Repository != null) {
      try {
        final noticePage = await widget.module9Repository!.loadInbox();
        nextInboxCursor = noticePage.nextAfterId;
        newItems.addAll(noticePage.records.map(_noticeItem));
      } catch (_) {
        loadError = loadError == null
            ? 'Could not load coaching notices.'
            : 'Could not load notifications.';
      }
    }

    if (widget.module9Repository == null && widget.announcementReader == null) {
      loadError = 'Notifications are currently unavailable.';
    }

    _sortItems(newItems);

    if (!_current || generation != _generation) return;
    setState(() {
      _nextInboxCursor = nextInboxCursor;
      _nextAnnouncementCursor = nextAnnouncementCursor;
      _loadingMore = false;
      _items.clear();
      _items.addAll(newItems);
      _loading = false;
      _error = loadError;
    });
    _refreshing = false;
    if (_refreshPending) {
      _refreshPending = false;
      _load(silent: true);
    }
  }

  Future<void> _loadMore() async {
    if (!_current || _loading || _loadingMore) return;
    final generation = _generation;
    var nextInboxCursor = _nextInboxCursor;
    var nextAnnouncementCursor = _nextAnnouncementCursor;
    final loadAnnouncements = _includesAnnouncements;
    final loadInbox = _includesInbox;
    final newItems = <UnifiedNotificationItem>[];
    var failed = false;
    setState(() => _loadingMore = true);
    if (loadAnnouncements && nextAnnouncementCursor != null) {
      try {
        final page = await _loadAnnouncementPage(nextAnnouncementCursor);
        newItems.addAll(page.items.map(_announcementItem));
        nextAnnouncementCursor = page.nextCursor;
      } catch (_) {
        failed = true;
      }
    }
    if (!_current || generation != _generation) return;
    if (loadInbox && nextInboxCursor != null) {
      try {
        final page =
            await widget.module9Repository!.loadInbox(afterId: nextInboxCursor);
        if (page.nextAfterId == nextInboxCursor) {
          throw const FormatException('Invalid inbox cursor');
        }
        newItems.addAll(page.records.map(_noticeItem));
        nextInboxCursor = page.nextAfterId;
      } catch (_) {
        failed = true;
      }
    }
    if (!_current || generation != _generation) return;
    setState(() {
      final known = _items.map((item) => item.id).toSet();
      _items.addAll(newItems.where((item) => known.add(item.id)));
      _sortItems(_items);
      _nextInboxCursor = nextInboxCursor;
      _nextAnnouncementCursor = nextAnnouncementCursor;
      _loadingMore = false;
      _error =
          failed ? 'Could not load older notifications. Please retry.' : null;
    });
  }

  void _markItemRead(UnifiedNotificationItem item) {
    final index = _items.indexWhere((entry) =>
        entry.id == item.id &&
        entry.announcement?.revision == item.announcement?.revision);
    if (index < 0 || _items[index].isRead == true) return;
    final old = _items[index];
    setState(() {
      _items[index] = UnifiedNotificationItem(
        id: old.id,
        category: old.category,
        title: old.title,
        message: old.message,
        timestamp: old.timestamp,
        isRead: true,
        noticeId: old.noticeId,
        bookingId: old.bookingId,
        groupClassId: old.groupClassId,
        announcement: old.announcement,
        recommendation: old.recommendation,
      );
    });
  }

  Future<void> _handleItemTap(UnifiedNotificationItem item) async {
    if (!_current) return;
    if (item.recommendation != null) {
      final repository = widget.recommendationRepository;
      if (repository == null ||
          !repository.enabled ||
          !repository.isCurrent ||
          (widget.session != null &&
              repository.scope != widget.session!.scope)) {
        showToast(context, 'Recommendations are currently unavailable.');
        return;
      }
      await showMemberRecommendationDetail(context,
          recommendationId: item.recommendation!.recommendationId,
          repository: repository,
          isCurrent: () => _current,
          onOpenTarget: widget.onOpenRecommendationTarget,
          scopedPhotoBuilder: widget.recommendationPhotoBuilder,
          onBrowseCoaches: widget.onBrowseCoaches,
          onChanged: () {
            unawaited(widget.notificationBadge?.refreshInbox());
            unawaited(_load(silent: true));
          });
      return;
    }
    // 1. If it has a noticeId, mark it as read in the repository
    if (item.noticeId != null && widget.module9Repository != null) {
      try {
        await widget.module9Repository!.markRead(item.noticeId!);
        if (!_current) return;
        _markItemRead(item);
        unawaited(widget.notificationBadge?.refreshInbox());
      } catch (_) {
        // Continue navigation or view even if markRead fails
      }
    }

    if (!_current) return;

    // 2. Destination routing
    if (item.groupClassId case final classId?) {
      if (widget.onOpenGroupClass != null) {
        widget.onOpenGroupClass!(classId);
        return;
      }
    }
    final bookingId = item.bookingId;
    if (bookingId != null) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(item.title),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(item.message),
                BookingLocation(bookingId: bookingId, showName: true),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
            if (widget.onOpenBookings != null)
              FilledButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  if (_current) widget.onOpenBookings!();
                },
                child: const Text('View My Bookings'),
              ),
          ],
        ),
      );
      return;
    }

    // 3. Announcement or Coach Notice detail dialog
    if (item.announcement case final announcement?) {
      final badge = widget.notificationBadge;
      if (badge != null) {
        _markItemRead(item);
        unawaited(badge.markAnnouncementRead(announcement));
      }
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(item.title),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (item.timestamp != null) ...[
                Text(
                  _formatDate(item.timestamp!),
                  style: Theme.of(ctx)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: AppColors.inkSoft),
                ),
                const SizedBox(height: 12),
              ],
              Text(item.message, style: Theme.of(ctx).textTheme.bodyMedium),
              if (item.announcement != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.hairline),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.event_available_rounded,
                          size: 16, color: AppColors.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Valid until ${_formatDate(item.announcement!.validTo)}',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    final difference = now.difference(local);

    if (difference.inMinutes < 60 && difference.inMinutes >= 0) {
      final mins = difference.inMinutes;
      return mins <= 1 ? 'Just now' : '$mins mins ago';
    } else if (difference.inHours < 24 && difference.inHours >= 0) {
      final hours = difference.inHours;
      return hours == 1 ? '1 hour ago' : '$hours hours ago';
    } else if (difference.inDays < 7 && difference.inDays >= 0) {
      final days = difference.inDays;
      return days == 1 ? 'Yesterday' : '$days days ago';
    }

    return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
  }

  List<UnifiedNotificationItem> get _filteredItems {
    if (_selectedFilter == NotificationCategoryFilter.all) return _items;
    return _items.where((i) => i.category == _selectedFilter).toList();
  }

  int _unreadCountFor(NotificationCategoryFilter filter) {
    final list = filter == NotificationCategoryFilter.all
        ? _items
        : _items.where((i) => i.category == filter);
    return list.where((i) => i.isRead == false).length;
  }

  Widget _buildCategoryChip(String label, NotificationCategoryFilter filter) {
    final selected = _selectedFilter == filter;
    final unread = _unreadCountFor(filter);
    final icon = _iconForCategory(filter);

    return ChoiceChip(
      avatar: Icon(
        icon,
        size: 15,
        color: selected ? AppColors.primary : AppColors.inkSoft,
      ),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label),
          if (unread > 0) ...[
            const SizedBox(width: 6),
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1.5),
              decoration: BoxDecoration(
                color: selected ? AppColors.primary : const Color(0xFFEDE7FB),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$unread',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : AppColors.primary,
                  height: 1.1,
                ),
              ),
            ),
          ],
        ],
      ),
      selected: selected,
      showCheckmark: false,
      backgroundColor: Colors.white,
      selectedColor: const Color(0xFFF0E9FA),
      side: BorderSide(
        color: selected ? AppColors.primary : const Color(0xFFE2D6F6),
        width: selected ? 1.2 : 1.0,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      labelStyle: TextStyle(
        fontSize: 12.5,
        color: selected ? AppColors.primary : AppColors.ink,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      ),
      onSelected: (val) {
        if (val) setState(() => _selectedFilter = filter);
      },
    );
  }

  IconData _iconForCategory(NotificationCategoryFilter category) =>
      switch (category) {
        NotificationCategoryFilter.announcements => Icons.campaign_rounded,
        NotificationCategoryFilter.coaching => Icons.sports_rounded,
        NotificationCategoryFilter.bookings => Icons.event_rounded,
        NotificationCategoryFilter.recommendations =>
          Icons.auto_awesome_rounded,
        _ => Icons.notifications_rounded,
      };

  Color _colorForCategory(NotificationCategoryFilter category) =>
      switch (category) {
        NotificationCategoryFilter.announcements => AppColors.warning,
        NotificationCategoryFilter.coaching => AppColors.primary,
        NotificationCategoryFilter.bookings => AppColors.accent,
        _ => AppColors.primaryDark,
      };

  String _labelForCategory(NotificationCategoryFilter category) =>
      switch (category) {
        NotificationCategoryFilter.announcements => 'Announcement',
        NotificationCategoryFilter.coaching => 'Coaching',
        NotificationCategoryFilter.bookings => 'Booking',
        NotificationCategoryFilter.recommendations => 'Recommendation',
        _ => 'Notification',
      };

  String get _emptyMessage => switch (_selectedFilter) {
        NotificationCategoryFilter.announcements =>
          'No gym announcements at this time.',
        NotificationCategoryFilter.coaching => 'No coaching notices yet.',
        NotificationCategoryFilter.bookings => 'No booking updates yet.',
        NotificationCategoryFilter.recommendations => 'No recommendations yet.',
        _ => 'No notifications at this time.',
      };

  @override
  Widget build(BuildContext context) {
    if (!widget.isCurrent()) {
      return const Scaffold(
        body: Center(child: Text('Session changed. Return to sign in.')),
      );
    }

    final filtered = _filteredItems;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : () => _load(),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(),
        color: AppColors.primary,
        child: Column(
          children: [
            if (_loading) const LinearProgressIndicator(),
            if (widget.initialItems != null ||
                widget.recommendationRepository?.fixtureOnly == true)
              const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('Synthetic local preview',
                      style: TextStyle(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700))),
            Container(
              color: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    _buildCategoryChip('All', NotificationCategoryFilter.all),
                    const SizedBox(width: 8),
                    _buildCategoryChip('Announcements',
                        NotificationCategoryFilter.announcements),
                    const SizedBox(width: 8),
                    _buildCategoryChip(
                        'Coaching', NotificationCategoryFilter.coaching),
                    const SizedBox(width: 8),
                    _buildCategoryChip(
                        'Bookings', NotificationCategoryFilter.bookings),
                    const SizedBox(width: 8),
                    _buildCategoryChip('Recommendations',
                        NotificationCategoryFilter.recommendations),
                  ],
                ),
              ),
            ),
            const Divider(height: 1, thickness: 1, color: AppColors.hairline),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Panel(
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline_rounded,
                          color: AppColors.danger),
                      const SizedBox(width: 12),
                      Expanded(child: Text(_error!)),
                      TextButton(
                        onPressed: () => _load(),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: filtered.isEmpty && !_loading
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        const SizedBox(height: 80),
                        Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _iconForCategory(_selectedFilter),
                                size: 48,
                                color: AppColors.inkSoft.withValues(alpha: 0.5),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                _emptyMessage,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyLarge
                                    ?.copyWith(color: AppColors.inkSoft),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final item = filtered[index];
                        final unread = item.isRead == false;
                        final color = _colorForCategory(item.category);

                        return Panel(
                          padding: EdgeInsets.zero,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () => _handleItemTap(item),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      color: color.withValues(alpha: 0.12),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      _iconForCategory(item.category),
                                      color: color,
                                      size: 20,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 4,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: color.withValues(
                                                    alpha: 0.12),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                _labelForCategory(
                                                    item.category),
                                                style: TextStyle(
                                                  color: color,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                            if (item.timestamp != null)
                                              Text(
                                                _formatDate(item.timestamp!),
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodySmall
                                                    ?.copyWith(
                                                      color: AppColors.inkSoft,
                                                      fontSize: 11.5,
                                                    ),
                                              ),
                                            if (unread)
                                              const Text('Unread',
                                                  style: TextStyle(
                                                      color: AppColors.primary,
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w700)),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          item.title,
                                          style: TextStyle(
                                            fontWeight: unread
                                                ? FontWeight.w700
                                                : FontWeight.w600,
                                            fontSize: 15,
                                            color: AppColors.ink,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          item.message,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodyMedium
                                              ?.copyWith(
                                                color: AppColors.inkSoft,
                                                fontSize: 13.5,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if ((_includesInbox && _nextInboxCursor != null) ||
                (_includesAnnouncements && _nextAnnouncementCursor != null))
              SafeArea(
                  top: false,
                  child: TextButton(
                      onPressed: _loadingMore ? null : _loadMore,
                      child: Text(_loadingMore
                          ? 'Loading older notifications…'
                          : 'Load older notifications'))),
          ],
        ),
      ),
    );
  }
}
