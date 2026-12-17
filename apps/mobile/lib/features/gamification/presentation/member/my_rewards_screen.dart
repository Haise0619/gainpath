import 'package:flutter/material.dart';
import 'package:gainpath_domain/gamification.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import '../../application/rewards_feature_host.dart';
import 'voucher_screen.dart';

class MyRewardsScreen extends StatelessWidget {
  const MyRewardsScreen({super.key, this.repository});
  final VerifiedRewardsRepository? repository;
  @override
  Widget build(BuildContext context) => repository == null
      ? RewardsFeatureHost(builder: (repo) => _MyRewardsView(repository: repo))
      : RewardsRepositoryGuard(
          repository: repository!,
          child: _MyRewardsView(repository: repository!));
}

class _MyRewardsView extends StatefulWidget {
  const _MyRewardsView({required this.repository});
  final VerifiedRewardsRepository repository;
  @override
  State<_MyRewardsView> createState() => _MyRewardsViewState();
}

class _MyRewardsViewState extends State<_MyRewardsView>
    with WidgetsBindingObserver {
  final _rows = <VerifiedRewardRedemption>[];
  String _filter = 'Available';
  String? _cursor, _error;
  bool _loading = true;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.repository.current) {
      _load();
    }
  }

  Future<void> _load({bool more = false}) async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
      if (!more) {
        _rows.clear();
        _cursor = null;
      }
    });
    if (!widget.repository.current) {
      setState(() => _loading = false);
      return;
    }
    try {
      final page =
          await widget.repository.history(afterId: more ? _cursor : null);
      if (!mounted || generation != _generation || !widget.repository.current) {
        return;
      }
      setState(() {
        _rows.addAll(page.redemptions);
        _cursor = page.nextCursor;
      });
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _error =
            'Your rewards could not load. Refresh to check current status.');
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _open(VerifiedRewardRedemption row) async {
    if (!widget.repository.current) return;
    await Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (_) =>
                VoucherScreen(redemption: row, repository: widget.repository)));
    if (mounted && widget.repository.current) await _load();
  }

  @override
  void dispose() {
    ++_generation;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  DateTime _myTime(int millis) =>
      DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true)
          .add(const Duration(hours: 8));

  String _formatDayMonthYear(DateTime d) {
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
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  String _formatTimeMYT(DateTime d) {
    final hour = d.hour == 0 ? 12 : (d.hour > 12 ? d.hour - 12 : d.hour);
    final ampm = d.hour >= 12 ? 'PM' : 'AM';
    final minute = d.minute.toString().padLeft(2, '0');
    return '$hour:$minute $ampm MYT';
  }

  String _dateTitle(VerifiedRewardRedemption row) {
    if (row.statusLabel == 'Used') {
      if (row.fulfilledAtMillis != null) {
        return 'Collected ${_formatDayMonthYear(_myTime(row.fulfilledAtMillis!))}';
      }
      if (row.expiresAtMillis != null) {
        return 'Expires ${_formatDayMonthYear(_myTime(row.expiresAtMillis!))}';
      }
      return 'Collected';
    }
    if (row.statusLabel == 'Expired') {
      if (row.expiresAtMillis != null) {
        return 'Expired ${_formatDayMonthYear(_myTime(row.expiresAtMillis!))}';
      }
      return 'Expired';
    }
    if (row.expiresAtMillis != null) {
      return 'Expires ${_formatDayMonthYear(_myTime(row.expiresAtMillis!))}';
    }
    return 'Expiry not recorded';
  }

  String _dateSubtitle(VerifiedRewardRedemption row) {
    if (row.statusLabel == 'Used') {
      if (row.fulfilledAtMillis != null) {
        return _formatTimeMYT(_myTime(row.fulfilledAtMillis!));
      }
      if (row.expiresAtMillis != null) {
        return _formatTimeMYT(_myTime(row.expiresAtMillis!));
      }
      return '';
    }
    if (row.expiresAtMillis != null) {
      return _formatTimeMYT(_myTime(row.expiresAtMillis!));
    }
    return 'Check with reception';
  }

  Widget _buildSegmentedFilter() {
    const tabs = ['Available', 'Used', 'Expired'];
    return Container(
      height: 44,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFF0EDF6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.hairline.withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          for (final label in tabs)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _filter = label),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _filter == label ? Colors.white : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                    boxShadow: _filter == label
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.05),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            )
                          ]
                        : null,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: _filter == label
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: _filter == label
                            ? AppColors.primary
                            : AppColors.inkSoft,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildProductThumbnail(String imageUrl, String statusLabel) {
    final uri = Uri.tryParse(imageUrl);
    final hasValidUrl =
        uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
    final isMuted = statusLabel == 'Used' || statusLabel == 'Expired';

    final placeholder = Container(
      color: AppColors.surfaceAlt,
      alignment: Alignment.center,
      child: Icon(
        Icons.confirmation_number_outlined,
        size: 32,
        color: isMuted
            ? AppColors.inkSoft.withValues(alpha: 0.5)
            : AppColors.primary.withValues(alpha: 0.7),
      ),
    );

    return Container(
      width: 80,
      height: 80,
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: hasValidUrl
          ? Opacity(
              opacity: isMuted ? 0.65 : 1.0,
              child: Image.network(
                imageUrl,
                fit: BoxFit.contain,
                excludeFromSemantics: true,
                errorBuilder: (_, __, ___) => placeholder,
              ),
            )
          : placeholder,
    );
  }

  Widget _buildStatusBadge(String statusLabel) {
    final Color bg;
    final Color fg;
    final IconData icon;

    switch (statusLabel) {
      case 'Used':
        bg = const Color(0xFFF1F0F5);
        fg = const Color(0xFF6E677C);
        icon = Icons.check_circle_outline_rounded;
        break;
      case 'Expired':
        bg = const Color(0xFFFDECEE);
        fg = const Color(0xFFC53030);
        icon = Icons.error_outline_rounded;
        break;
      case 'Available':
      default:
        bg = const Color(0xFFE8F5E9);
        fg = const Color(0xFF2E7D32);
        icon = Icons.check_rounded;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: fg),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              statusLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVoucherCard(VerifiedRewardRedemption row) {
    final isMuted = row.statusLabel == 'Used' || row.statusLabel == 'Expired';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _open(row),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.hairline),
            ),
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildProductThumbnail(row.imageUrl, row.statusLabel),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            row.title,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: isMuted
                                  ? AppColors.ink.withValues(alpha: 0.7)
                                  : AppColors.ink,
                              height: 1.25,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 5),
                          Text(
                            '${row.points} points spent',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: AppColors.inkSoft,
                            ),
                          ),
                          const SizedBox(height: 8),
                          _buildStatusBadge(row.statusLabel),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(height: 1, color: AppColors.hairline),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final textScaler = MediaQuery.textScalerOf(context);
                    final isVeryNarrow = constraints.maxWidth < 280 ||
                        textScaler.scale(12) > 16;
                    if (isVeryNarrow) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: Icon(Icons.schedule_rounded,
                                    size: 14, color: AppColors.inkSoft),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _dateTitle(row),
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.ink,
                                      ),
                                    ),
                                    if (_dateSubtitle(row).isNotEmpty)
                                      Text(
                                        _dateSubtitle(row),
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: AppColors.inkSoft,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Text.rich(
                              TextSpan(
                                text: 'View voucher ',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: isMuted
                                      ? AppColors.inkSoft
                                      : AppColors.primary,
                                ),
                                children: [
                                  WidgetSpan(
                                    alignment: PlaceholderAlignment.middle,
                                    child: Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 14,
                                      color: isMuted
                                          ? AppColors.inkSoft
                                          : AppColors.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        const Icon(Icons.schedule_rounded,
                            size: 14, color: AppColors.inkSoft),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _dateTitle(row),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.ink,
                                  height: 1.25,
                                ),
                              ),
                              if (_dateSubtitle(row).isNotEmpty)
                                Text(
                                  _dateSubtitle(row),
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.inkSoft,
                                    height: 1.25,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text.rich(
                          TextSpan(
                            text: 'View voucher ',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: isMuted
                                  ? AppColors.inkSoft
                                  : AppColors.primary,
                            ),
                            children: [
                              WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 14,
                                  color: isMuted
                                      ? AppColors.inkSoft
                                      : AppColors.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    final String title;
    final String description;

    switch (_filter) {
      case 'Used':
        title = 'No used vouchers';
        description =
            'Vouchers you redeem and collect at reception will be recorded here.';
        break;
      case 'Expired':
        title = 'No expired vouchers';
        description =
            'Vouchers that passed their expiry date will appear here.';
        break;
      case 'Available':
      default:
        title = 'No available vouchers';
        description =
            'Redeem rewards from the Reward Shop to view and use your vouchers here.';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
      ),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.surfaceAlt,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.hairline),
            ),
            child: const Icon(
              Icons.confirmation_number_outlined,
              size: 26,
              color: AppColors.inkSoft,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            description,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12.5,
              color: AppColors.inkSoft,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState() {
    return Container(
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFDECEE),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFF5C6CB)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded,
              size: 20, color: Color(0xFFC53030)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _error!,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFFC53030),
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 6),
                GestureDetector(
                  onTap: () => _load(more: _rows.isNotEmpty),
                  child: const Text(
                    'Retry',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFC53030),
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.surfaceAlt,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          title: const Text(
            'My Rewards',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          actions: [
            IconButton(
              tooltip: 'Refresh my rewards',
              onPressed: () => _load(),
              icon: const Icon(Icons.refresh_rounded, color: AppColors.ink),
            ),
          ],
        ),
        body: !widget.repository.current
            ? const Center(child: Text('Rewards unavailable for this session.'))
            : SafeArea(
                child: RefreshIndicator(
                  onRefresh: () => _load(),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                    children: [
                      _buildSegmentedFilter(),
                      const SizedBox(height: 16),
                      if (_loading && _rows.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 48),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                      if (_error != null) _buildErrorState(),
                      if (!_loading &&
                          _error == null &&
                          !_rows.any((r) => r.statusLabel == _filter))
                        _buildEmptyState(),
                      for (final row
                          in _rows.where((r) => r.statusLabel == _filter))
                        _buildVoucherCard(row),
                      if (_cursor != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                side:
                                    const BorderSide(color: AppColors.hairline),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(999)),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 24, vertical: 12),
                                foregroundColor: AppColors.primary,
                              ),
                              onPressed:
                                  _loading ? null : () => _load(more: true),
                              child: Text(
                                _loading ? 'Loading…' : 'Load more',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
      );
}
