import 'dart:async';
import 'package:flutter/material.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import '../../payment_review_repository.dart';
import '../../transaction_workspace_data.dart';
import 'payments_navigation_tabs.dart';

/// Redesigned Transaction Workspace implementing the GainPath Admin Console
/// visual standard referenced from the Refund Requests interface.
class TransactionWorkspace extends StatefulWidget {
  const TransactionWorkspace({
    super.key,
    required this.repository,
    required this.isCurrent,
    required this.onOpen,
    required this.onMode,
    this.reconciliation = false,
    this.revision = 0,
    this.error,
    this.opening = false,
    this.exportRows,
  });

  final PaymentReviewRepository repository;
  final bool Function() isCurrent;
  final ValueChanged<PaymentReviewRecord> onOpen;
  final ValueChanged<String> onMode;
  final bool reconciliation;
  final int revision;
  final String? error;
  final bool opening;
  final void Function(List<List<Object?>>)? exportRows;

  @override
  State<TransactionWorkspace> createState() => _TransactionWorkspaceState();
}

class _TransactionWorkspaceState extends State<TransactionWorkspace> {
  final _search = TextEditingController();
  TransactionDatePreset _preset = TransactionDatePreset.last30Days;
  late TransactionQuery _query = _newQuery();
  List<PaymentReviewRecord>? _records;
  String? _error;
  bool _loading = false;
  int _loaded = 0, _page = 0, _generation = 0;
  int _dateRevision = 0;
  static const _pageSize = 20;
  DateTime? _readAt;
  bool _showAdvancedFilters = false;

  TransactionQuery _newQuery() => TransactionQuery(
        range: TransactionDateRange.preset(_preset, DateTime.now()),
      );

  bool get _current => mounted && widget.isCurrent();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(TransactionWorkspace old) {
    super.didUpdateWidget(old);
    if (old.revision != widget.revision ||
        old.repository != widget.repository) {
      _load();
    }
    if (old.reconciliation != widget.reconciliation) _page = 0;
  }

  @override
  void dispose() {
    _generation++;
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _records = null;
      _error = null;
      _loaded = 0;
      _page = 0;
    });
    bool valid() => _current && generation == _generation;
    try {
      final rows = await loadAllTransactions(
        widget.repository,
        isCurrent: valid,
        onProgress: (count) {
          if (valid()) setState(() => _loaded = count);
        },
      );
      if (valid()) {
        setState(() {
          _records = rows;
          if (_query.branch != 'All' &&
              !rows.any((r) => transactionBranch(r) == _query.branch)) {
            _query.branch = 'All';
          }
          _readAt = DateTime.now();
        });
      }
    } catch (_) {
      if (valid()) {
        setState(() => _error =
            'Could not read the complete authorized transaction history. Totals and export are unavailable. Refresh to retry.');
      }
    } finally {
      if (valid()) setState(() => _loading = false);
    }
  }

  void _change(VoidCallback change) {
    setState(() {
      change();
      _page = 0;
    });
  }

  Widget _select(
    String label,
    String value,
    List<String> options,
    ValueChanged<String> change, {
    double? width,
  }) =>
      SizedBox(
        width: width ??
            (label == 'Branch'
                ? 210
                : (label == 'Sort by'
                    ? 210
                    : (label == 'Date range' ? 180 : 160))),
        child: DropdownButtonFormField<String>(
          key: ValueKey(label == 'Date range'
              ? '$label:$value:$_dateRevision'
              : '$label:$value'),
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: label,
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
          items: options
              .map((s) => DropdownMenuItem(
                    value: s,
                    child: Text(
                      label == 'Sort by' ? _sortLabel(s) : s,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ))
              .toList(),
          onChanged: _loading
              ? null
              : (v) {
                  if (v != null) _change(() => change(v));
                },
        ),
      );

  String _sortLabel(String value) {
    final parts = value.split(':');
    final label = switch (parts[0]) {
      'created' => 'Created date',
      'paid' => 'Paid date',
      'amount' => 'Amount',
      'member' => 'Member',
      'branch' => 'Branch',
      _ => 'Payment status',
    };
    final order = parts[0] == 'created' || parts[0] == 'paid'
        ? (parts[1] == 'asc' ? 'oldest first' : 'newest first')
        : parts[0] == 'amount'
            ? (parts[1] == 'asc' ? 'low to high' : 'high to low')
            : (parts[1] == 'asc' ? 'A–Z' : 'Z–A');
    return '$label · $order';
  }

  Future<void> _date(String value) async {
    final preset = TransactionDatePreset.values
        .firstWhere((p) => _presetLabel(p) == value);
    if (preset == TransactionDatePreset.custom) {
      final now = DateTime.now().toUtc().add(const Duration(hours: 8));
      final selected = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: DateTime(now.year + 1, 12, 31),
        currentDate: DateTime(now.year, now.month, now.day),
        helpText: 'Select dates (Malaysia time)',
      );
      if (!_current) return;
      if (selected == null) {
        setState(() => _dateRevision++);
        return;
      }
      _change(() {
        _preset = preset;
        _query.range =
            TransactionDateRange.calendar(selected.start, selected.end);
      });
    } else {
      _change(() {
        _preset = preset;
        _query.range = TransactionDateRange.preset(preset, DateTime.now());
      });
    }
  }

  String _presetLabel(TransactionDatePreset p) => switch (p) {
        TransactionDatePreset.today => 'Today',
        TransactionDatePreset.last7Days => 'Last 7 Days',
        TransactionDatePreset.last30Days => 'Last 30 Days',
        TransactionDatePreset.thisMonth => 'This Month',
        TransactionDatePreset.allDates => 'All Dates',
        TransactionDatePreset.custom => 'Custom Date Range',
      };

  String _money(int amount) => 'RM ${(amount / 100).toStringAsFixed(2)}';

  Widget _statusBadge(String text, {bool alert = false}) {
    Color textColor;
    Color bgColor;
    if (alert) {
      textColor = const Color(0xFFE65100);
      bgColor = const Color(0xFFFFF3E0);
    } else {
      switch (text) {
        case 'Paid & Verified':
        case 'cleared':
        case 'Active':
          textColor = const Color(0xFF2E7D32);
          bgColor = const Color(0xFFE8F5E9);
          break;
        case 'Pending':
        case 'Pending payment':
          textColor = const Color(0xFF1565C0);
          bgColor = const Color(0xFFE3F2FD);
          break;
        case 'Failed':
        case 'Expired':
          textColor = const Color(0xFFC62828);
          bgColor = const Color(0xFFFFEBEE);
          break;
        case 'Refunded':
          textColor = const Color(0xFF7B1FA2);
          bgColor = const Color(0xFFF3E5F5);
          break;
        default:
          textColor = AppColors.ink;
          bgColor = const Color(0xFFF1EDF9);
      }
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: textColor,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  int get _activeAdvancedFilterCount {
    var count = 0;
    if (_query.dateBasis != TransactionDateBasis.created) count++;
    if (_preset != TransactionDatePreset.last30Days) count++;
    if (_query.branch != 'All') count++;
    if (_query.type != 'All') count++;
    if (_query.status != 'All') count++;
    if (_query.provider != 'All') count++;
    if (_query.attentionOnly) count++;
    return count;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isCurrent()) {
      return const Center(child: Text('Current Admin access required.'));
    }

    final branchOptions = [
      'All',
      ...{
        for (final r in _records ?? <PaymentReviewRecord>[])
          transactionBranch(r)
      }.toList()
        ..sort()
    ];

    final candidates = (_records ?? <PaymentReviewRecord>[])
        .where((r) => !widget.reconciliation || transactionNeedsAttention(r));
    final rows = _query.apply(candidates);
    final totals = TransactionTotals(rows);
    final start = (_page * _pageSize).clamp(0, rows.length);
    final visible = rows.skip(start).take(_pageSize).toList();
    final error = _error ?? widget.error;

    return LayoutBuilder(
      builder: (context, constraints) {
        final mainContent = SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(context, rows),
              const SizedBox(height: 14),
              PaymentsNavigationTabs(
                selectedMode:
                    widget.reconciliation ? 'Reconciliation' : 'Transactions',
                onSelectMode: (mode) => widget.onMode(mode),
                reconciliationCount: totals.attentionCount,
              ),
              if (error != null) ...[
                const SizedBox(height: 12),
                Panel(
                  background: AppColors.dangerTint,
                  child: Text(error,
                      style: const TextStyle(color: AppColors.danger)),
                ),
              ],
              if (widget.opening) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(),
              ],
              const SizedBox(height: 14),
              _buildMetricsStrip(context, totals, constraints),
              const SizedBox(height: 6),
              Text(
                'Operational queue metrics reflect the authorized transactions for the selected range (${rows.length} records). Amounts in MYR (Malaysia Time).',
                style:
                    const TextStyle(color: AppColors.inkSoft, fontSize: 11.5),
              ),
              const SizedBox(height: 16),
              _buildPrimaryFilterBar(branchOptions),
              const SizedBox(height: 10),
              _buildQuickStatusChips(),
              const SizedBox(height: 12),
              _buildActiveFiltersSummary(rows),
              const SizedBox(height: 14),
              if (_loading) ...[
                const LinearProgressIndicator(),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Reading authorized history… $_loaded transactions. Totals appear when complete.',
                    style: const TextStyle(color: AppColors.inkSoft),
                  ),
                ),
              ] else if (_records != null) ...[
                if (rows.isEmpty)
                  const Panel(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: Text('No transactions match these filters.'),
                      ),
                    ),
                  )
                else if (constraints.maxWidth >= 768)
                  _buildDesktopTable(context, visible)
                else
                  _buildResponsiveCards(context, visible),
                const SizedBox(height: 14),
                _buildPagination(rows.length, start, visible.length),
                const SizedBox(height: 14),
                Text(
                  'All authorized server pages read at ${PaymentReviewRecord.formatMalaysiaTimestamp(_readAt?.millisecondsSinceEpoch)} MYT. '
                  'Filters, sorting and result pages are calculated locally. Live reads are not an atomic settlement report.',
                  style:
                      const TextStyle(fontSize: 11, color: AppColors.inkSoft),
                ),
              ],
            ],
          ),
        );

        if (_showAdvancedFilters) {
          return Stack(
            children: [
              mainContent,
              Positioned.fill(
                child: GestureDetector(
                  onTap: () => setState(() => _showAdvancedFilters = false),
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.35),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                width: constraints.maxWidth < 600 ? constraints.maxWidth : 440,
                child: _buildAdvancedFilterDrawer(
                    context, constraints, branchOptions),
              ),
            ],
          );
        }

        return mainContent;
      },
    );
  }

  Widget _buildHeader(BuildContext context, List<PaymentReviewRecord> rows) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.reconciliation ? 'Reconciliation' : 'Transactions',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.reconciliation
                    ? 'Investigate uncertain bills and resolve payment exceptions safely.'
                    : 'Track membership and coaching payments.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.inkSoft,
                    ),
              ),
            ],
          ),
        ),
        OutlinedButton(
          onPressed: _loading ? null : _load,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 38),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.refresh_rounded, size: 16),
              SizedBox(width: 6),
              Text('Refresh'),
            ],
          ),
        ),
        const SizedBox(width: 10),
        FilledButton(
          onPressed: _records == null || rows.isEmpty
              ? null
              : () {
                  if (!widget.isCurrent()) return;
                  final csv = transactionCsv(rows);
                  if (widget.exportRows != null) {
                    widget.exportRows!(csv);
                  } else {
                    downloadCsv('gainpath-transactions.csv', csv);
                  }
                },
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            minimumSize: const Size(0, 38),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.download_rounded, size: 16),
              SizedBox(width: 6),
              Text('Export CSV'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMetricsStrip(BuildContext context, TransactionTotals totals,
      BoxConstraints constraints) {
    // Subtract horizontal padding (24 * 2 = 48) so all 4 tiles fit on a single row on desktop
    final availableWidth = constraints.maxWidth - 48;
    final isNarrow = availableWidth < 740;
    final tileWidth = isNarrow
        ? (availableWidth < 420 ? availableWidth : (availableWidth - 10) / 2)
        : (availableWidth - 30) / 4;

    void status(String value) => _change(() {
          _query.status = value;
          _query.attentionOnly = false;
        });

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        SizedBox(
          width: tileWidth,
          child: _kpiCard(
            title: 'Verified Payment Amount',
            value: _records == null ? '—' : _money(totals.verifiedAmount),
            note:
                '${totals.verifiedCount} payments · completed refunds excluded',
            valueColor: AppColors.primary,
            onTap: () => status('Paid & Verified'),
          ),
        ),
        SizedBox(
          width: tileWidth,
          child: _kpiCard(
            title: 'Pending Payment Amount',
            value: _records == null ? '—' : _money(totals.pendingAmount),
            note:
                '${totals.pendingCount} active pending payments · not revenue',
            valueColor: const Color(0xFF1565C0),
            onTap: () => status('Pending'),
          ),
        ),
        SizedBox(
          width: tileWidth,
          child: _kpiCard(
            title: 'Successfully Refunded Amount',
            value: _records == null ? '—' : _money(totals.refundedAmount),
            note: '${totals.refundedCount} provider-confirmed full refunds',
            valueColor: const Color(0xFF7B1FA2),
            onTap: () => status('Refunded'),
          ),
        ),
        SizedBox(
          width: tileWidth,
          child: _kpiCard(
            title: 'Transactions Requiring Attention',
            value: _records == null ? '—' : '${totals.attentionCount}',
            note: '${_money(totals.attentionAmount)} associated payment value',
            valueColor:
                totals.attentionCount > 0 ? const Color(0xFFE65100) : null,
            onTap: () => _change(() {
              _query.status = 'All';
              _query.attentionOnly = true;
            }),
          ),
        ),
      ],
    );
  }

  Widget _kpiCard({
    required String title,
    required String value,
    required String note,
    Color? valueColor,
    required VoidCallback onTap,
  }) {
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: AppColors.hairline),
      ),
      child: InkWell(
        onTap: _records == null ? null : onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: valueColor ?? AppColors.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppColors.inkSoft,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Text(
                note,
                style: const TextStyle(fontSize: 11, color: AppColors.inkSoft),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPrimaryFilterBar(List<String> branchOptions) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 320,
          child: TextField(
            controller: _search,
            decoration: InputDecoration(
              labelText: 'Search transactions',
              hintText: 'Member, transaction, booking or bill reference',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onChanged: (value) => _change(() => _query.search = value),
          ),
        ),
        _select(
          'Date range',
          _presetLabel(_preset),
          TransactionDatePreset.values.map(_presetLabel).toList(),
          (v) => unawaited(_date(v)),
        ),
        _select(
          'Branch',
          branchOptions.contains(_query.branch) ? _query.branch : 'All',
          branchOptions,
          (v) => _query.branch = v,
        ),
        OutlinedButton.icon(
          onPressed: () => setState(() => _showAdvancedFilters = true),
          icon: const Icon(Icons.tune_rounded, size: 16),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Filters'),
              if (_activeAdvancedFilterCount > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$_activeAdvancedFilterCount',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ],
          ),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 40),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
      ],
    );
  }

  Widget _buildQuickStatusChips() {
    const statuses = [
      'All',
      'Paid & Verified',
      'Pending',
      'Failed',
      'Expired',
      'Refunded'
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final st in statuses)
          ChoiceChip(
            side: const BorderSide(color: AppColors.hairline, width: 1),
            backgroundColor: AppColors.surface,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            checkmarkColor: Colors.white,
            labelStyle: WidgetStateTextStyle.resolveWith((states) => TextStyle(
                fontWeight: FontWeight.w500,
                color: states.contains(WidgetState.selected)
                    ? Colors.white
                    : AppColors.ink)),
            label: Text(st),
            selected: (st == 'All' &&
                    _query.status == 'All' &&
                    !_query.attentionOnly) ||
                (st != 'All' && _query.status == st && !_query.attentionOnly),
            selectedColor: AppColors.primary,
            onSelected: (_) => _change(() {
              _query.status = st;
              _query.attentionOnly = false;
            }),
          ),
      ],
    );
  }

  Widget _buildActiveFiltersSummary(List<PaymentReviewRecord> rows) {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          '${rows.length} matching transactions · ${_query.dateBasis == TransactionDateBasis.created ? 'Created' : 'Paid'} · ${_presetLabel(_preset)} · MYT',
          style: const TextStyle(fontSize: 12, color: AppColors.inkSoft),
        ),
        if (_preset == TransactionDatePreset.custom &&
            _query.range.start != null &&
            _query.range.end != null)
          Chip(
            label: Text(
              '${_query.range.start!.add(const Duration(hours: 8)).toIso8601String().substring(0, 10)} – ${_query.range.end!.subtract(const Duration(hours: 16)).toIso8601String().substring(0, 10)}',
              style: const TextStyle(fontSize: 11),
            ),
          ),
        if (_query.branch != 'All')
          InputChip(
            label: Text('Branch: ${_query.branch}',
                style: const TextStyle(fontSize: 11)),
            onDeleted: () => _change(() => _query.branch = 'All'),
          ),
        if (_query.type != 'All')
          InputChip(
            label: Text('Type: ${_query.type}',
                style: const TextStyle(fontSize: 11)),
            onDeleted: () => _change(() => _query.type = 'All'),
          ),
        if (_query.provider != 'All')
          InputChip(
            label: Text('Provider: ${_query.provider}',
                style: const TextStyle(fontSize: 11)),
            onDeleted: () => _change(() => _query.provider = 'All'),
          ),
        if (_query.search.trim().isNotEmpty)
          InputChip(
            label: Text('Search: ${_query.search.trim()}',
                style: const TextStyle(fontSize: 11)),
            onDeleted: () => _change(() {
              _search.clear();
              _query.search = '';
            }),
          ),
        if (_query.attentionOnly)
          InputChip(
            label: const Text('Requiring attention',
                style: TextStyle(fontSize: 11)),
            onDeleted: () => _change(() => _query.attentionOnly = false),
          ),
        TextButton(
          onPressed: () => _change(() {
            _search.clear();
            _preset = TransactionDatePreset.allDates;
            _query = _newQuery();
          }),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            minimumSize: const Size(0, 30),
          ),
          child: const Text('Clear Filters',
              style: TextStyle(fontSize: 12, color: AppColors.primary)),
        ),
      ],
    );
  }

  Widget _buildAdvancedFilterDrawer(BuildContext context,
      BoxConstraints constraints, List<String> branchOptions) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 16,
            offset: const Offset(-4, 0),
          ),
        ],
        border: const Border(left: BorderSide(color: AppColors.hairline)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.hairline)),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Filter Transactions',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  tooltip: 'Close filters',
                  onPressed: () => setState(() => _showAdvancedFilters = false),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _select(
                    'Date basis',
                    _query.dateBasis == TransactionDateBasis.created
                        ? 'Created Date'
                        : 'Paid Date',
                    ['Created Date', 'Paid Date'],
                    (v) => _query.dateBasis = v == 'Created Date'
                        ? TransactionDateBasis.created
                        : TransactionDateBasis.paid,
                    width: double.infinity,
                  ),
                  const SizedBox(height: 14),
                  _select(
                    'Date range',
                    _presetLabel(_preset),
                    TransactionDatePreset.values.map(_presetLabel).toList(),
                    (v) => unawaited(_date(v)),
                    width: double.infinity,
                  ),
                  const SizedBox(height: 14),
                  _select(
                    'Branch',
                    branchOptions.contains(_query.branch)
                        ? _query.branch
                        : 'All',
                    branchOptions,
                    (v) => _query.branch = v,
                    width: double.infinity,
                  ),
                  const SizedBox(height: 14),
                  _select(
                    'Transaction type',
                    _query.type,
                    ['All', 'Membership', 'Coaching'],
                    (v) => _query.type = v,
                    width: double.infinity,
                  ),
                  const SizedBox(height: 14),
                  _select(
                    'Payment status',
                    _query.status,
                    [
                      'All',
                      'Paid & Verified',
                      'Pending',
                      'Failed',
                      'Expired',
                      'Refunded'
                    ],
                    (v) => _query.status = v,
                    width: double.infinity,
                  ),
                  const SizedBox(height: 14),
                  _select(
                    'Provider',
                    _query.provider,
                    ['All', 'Xendit', 'Billplz'],
                    (v) => _query.provider = v,
                    width: double.infinity,
                  ),
                  const SizedBox(height: 14),
                  _select(
                    'Sort by',
                    '${_query.sort}:${_query.ascending ? 'asc' : 'desc'}',
                    [
                      'created:desc',
                      'created:asc',
                      'paid:desc',
                      'paid:asc',
                      'amount:desc',
                      'amount:asc',
                      'member:asc',
                      'member:desc',
                      'branch:asc',
                      'branch:desc',
                      'status:asc',
                      'status:desc'
                    ],
                    (v) {
                      _query.sort = v.split(':')[0];
                      _query.ascending = v.endsWith(':asc');
                    },
                    width: double.infinity,
                  ),
                  const SizedBox(height: 14),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Only transactions requiring attention',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                    ),
                    value: _query.attentionOnly,
                    activeColor: AppColors.primary,
                    onChanged: (val) =>
                        _change(() => _query.attentionOnly = val ?? false),
                  ),
                ],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.hairline)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _change(() {
                      _search.clear();
                      _preset = TransactionDatePreset.allDates;
                      _query = _newQuery();
                    }),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 40),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    child: const Text('Reset All'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () =>
                        setState(() => _showAdvancedFilters = false),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      minimumSize: const Size(0, 40),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    child: const Text('Apply Filters'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopTable(
      BuildContext context, List<PaymentReviewRecord> visible) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            color: AppColors.surfaceAlt,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  flex: 4,
                  child: Text(
                    'Type / Reference',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.inkSoft,
                        ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    'Member',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.inkSoft,
                        ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Branch',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.inkSoft,
                        ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Amount',
                    textAlign: TextAlign.right,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.inkSoft,
                        ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  flex: 3,
                  child: Text(
                    'Payment Status',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.inkSoft,
                        ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    widget.reconciliation
                        ? 'Exception / Review'
                        : 'Booking / Fulfilment',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.inkSoft,
                        ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    'Payment Date',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.inkSoft,
                        ),
                  ),
                ),
                SizedBox(
                  width: 130,
                  child: Text(
                    'Action',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.inkSoft,
                        ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.hairline),
          for (var i = 0; i < visible.length; i++) ...[
            _tableRow(context, visible[i]),
            if (i < visible.length - 1)
              const Divider(height: 1, color: AppColors.hairline),
          ],
        ],
      ),
    );
  }

  Widget _tableRow(BuildContext context, PaymentReviewRecord r) {
    return InkWell(
      onTap: () {
        if (widget.isCurrent()) widget.onOpen(r);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              flex: 4,
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: r.isMembership
                          ? const Color(0xFFF3E5F5)
                          : const Color(0xFFE3F2FD),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      r.isMembership
                          ? Icons.badge_outlined
                          : Icons.fitness_center_rounded,
                      color: r.isMembership
                          ? const Color(0xFF7B1FA2)
                          : const Color(0xFF1976D2),
                      size: 17,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.isMembership ? 'Membership' : 'Coaching',
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 13),
                        ),
                        Tooltip(
                          message: r.id,
                          child: Text(
                            r.shortId,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11.5, color: AppColors.inkSoft),
                          ),
                        ),
                        if (widget.reconciliation &&
                            r.text('billId').isNotEmpty)
                          Text(
                            r.text('billId'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, color: AppColors.inkSoft),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 3,
              child: Text(
                r.memberDisplay,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
              ),
            ),
            Expanded(
              flex: 2,
              child: Text(
                transactionBranch(r),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
            Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    r.amount,
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  if (r.hasPremiumVoucher)
                    const Text(
                      'Voucher applied',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: AppColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              flex: 3,
              child: Align(
                alignment: Alignment.centerLeft,
                child: _statusBadge(
                  transactionStatus(r),
                  alert: transactionNeedsAttention(r),
                ),
              ),
            ),
            Expanded(
              flex: 3,
              child: widget.reconciliation
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          transactionException(r),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                        Text(
                          r.refundLifecycleLabel ??
                              'Awaiting authorized review',
                          style: const TextStyle(
                              fontSize: 11, color: AppColors.inkSoft),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    )
                  : Text(
                      [
                        r.fulfillmentLifecycleLabel,
                        if (r.text('bookingStatus').isNotEmpty)
                          r.text('bookingStatus')
                      ].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12),
                    ),
            ),
            Expanded(
              flex: 3,
              child: Tooltip(
                message: 'Created: ${r.formattedDate} MYT',
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.data['paymentConfirmedAtMillis'] is int
                          ? PaymentReviewRecord.formatMalaysiaTimestamp(
                              r.data['paymentConfirmedAtMillis'])
                          : 'Not recorded',
                      style: const TextStyle(fontSize: 12),
                    ),
                    Text(
                      'Created ${r.formattedDate}',
                      style: const TextStyle(
                          fontSize: 10.5, color: AppColors.inkSoft),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: 130,
              child: Center(
                child: OutlinedButton(
                  onPressed: () {
                    if (widget.isCurrent()) widget.onOpen(r);
                  },
                  style: OutlinedButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: const Size(0, 28),
                  ),
                  child: const Text('View details',
                      style: TextStyle(fontSize: 11.5)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResponsiveCards(
      BuildContext context, List<PaymentReviewRecord> visible) {
    return Column(
      children: [
        for (final record in visible)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Panel(
              onTap: () {
                if (widget.isCurrent()) widget.onOpen(record);
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: record.isMembership
                              ? const Color(0xFFF3E5F5)
                              : const Color(0xFFE3F2FD),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          record.isMembership
                              ? Icons.badge_outlined
                              : Icons.fitness_center_rounded,
                          color: record.isMembership
                              ? const Color(0xFF7B1FA2)
                              : const Color(0xFF1976D2),
                          size: 19,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  record.businessTitle,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                      color: AppColors.surfaceAlt,
                                      borderRadius: BorderRadius.circular(4)),
                                  child: Text(
                                    record.isMembership
                                        ? 'Membership'
                                        : 'Coaching',
                                    style: const TextStyle(
                                        fontSize: 10.5,
                                        color: AppColors.inkSoft,
                                        fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              record.memberDisplay,
                              style: const TextStyle(
                                  fontSize: 12, color: AppColors.inkSoft),
                            ),
                            Text(
                              '${transactionBranch(record)} · Created ${record.formattedDate} MYT',
                              style: const TextStyle(
                                  fontSize: 11.5, color: AppColors.ink),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            record.amount,
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 15),
                          ),
                          if (record.hasPremiumVoucher)
                            const Text(
                              'Voucher applied',
                              style: TextStyle(
                                  fontSize: 10,
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.w600),
                            ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _statusBadge(
                        transactionStatus(record),
                        alert: transactionNeedsAttention(record),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      OutlinedButton(
                        onPressed: () {
                          if (widget.isCurrent()) widget.onOpen(record);
                        },
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          minimumSize: const Size(0, 30),
                        ),
                        child: const Text('View details',
                            style: TextStyle(fontSize: 11.5)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPagination(int totalRows, int start, int visibleCount) {
    return Row(
      children: [
        Text(
          totalRows == 0
              ? '0 results'
              : '${start + 1}–${start + visibleCount} of $totalRows',
          style: const TextStyle(fontSize: 12, color: AppColors.inkSoft),
        ),
        const Spacer(),
        Tooltip(
          message: 'Previous page',
          child: OutlinedButton(
            onPressed: _page == 0 ? null : () => setState(() => _page--),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              minimumSize: const Size(0, 32),
            ),
            child: const Text('Previous'),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          'Page ${_page + 1}',
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        const SizedBox(width: 8),
        Tooltip(
          message: 'Next page',
          child: OutlinedButton(
            onPressed: start + _pageSize >= totalRows
                ? null
                : () => setState(() => _page++),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              minimumSize: const Size(0, 32),
            ),
            child: const Text('Next'),
          ),
        ),
      ],
    );
  }
}
