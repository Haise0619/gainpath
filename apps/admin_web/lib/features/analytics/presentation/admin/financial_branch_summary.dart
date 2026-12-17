import 'package:flutter/material.dart';
import 'package:gainpath_ui/gainpath_ui.dart';

/// Uses the authorized branch report, never the legacy local directory or fees.
class FinancialBranchSummary extends StatefulWidget {
  const FinancialBranchSummary(
      {super.key,
      required this.request,
      required this.range,
      this.refreshToken = 0});
  final BranchRequest request;
  final DateTimeRange range;
  final int refreshToken;
  @override
  State<FinancialBranchSummary> createState() => _FinancialBranchSummaryState();
}

class _FinancialBranchSummaryState extends State<FinancialBranchSummary> {
  Map<String, dynamic>? _report;
  bool _loading = true;
  String? _error;
  String _branch = 'all';
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(FinancialBranchSummary old) {
    super.didUpdateWidget(old);
    if (old.range != widget.range ||
        old.refreshToken != widget.refreshToken ||
        old.request != widget.request) {
      _load();
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _report = null;
      _error = null;
    });
    try {
      final result = await widget.request({
        'action': 'branchReport',
        'scope': 'all',
        'startAtMillis': widget.range.start.toUtc().millisecondsSinceEpoch,
        'endAtMillis': widget.range.end.toUtc().millisecondsSinceEpoch,
      });
      if (!mounted || generation != _generation) return;
      if (result['branches'] is! List) {
        throw const FormatException('Missing branch report');
      }
      setState(() {
        _report = result;
        if (!(result['branches'] as List)
            .any((row) => row['branchId'] == _branch)) {
          _branch = 'all';
        }
      });
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _error = 'Branch reporting could not be loaded.');
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  String _number(Map row, String key) => row[key] is num ? '${row[key]}' : '—';
  String _money(Map row, String key) =>
      row[key] is num ? 'RM ${(row[key] / 100).toStringAsFixed(2)}' : '—';
  @override
  Widget build(BuildContext context) {
    final branches = (_report?['branches'] as List? ?? []).cast<Map>();
    final row = _branch == 'all'
        ? _report
        : branches.where((row) => row['branchId'] == _branch).firstOrNull;
    return Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Branch financial summary',
          style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 12),
      if (_loading) const LinearProgressIndicator(),
      if (_error != null) ...[
        Text(_error!),
        TextButton(onPressed: _load, child: const Text('Retry')),
      ],
      if (_report != null) ...[
        DropdownButtonFormField<String>(
            key: ValueKey(_branch),
            initialValue: _branch,
            isExpanded: true,
            decoration:
                const InputDecoration(labelText: 'Branch', isDense: true),
            items: [
              const DropdownMenuItem(value: 'all', child: Text('All branches')),
              for (final branch in branches)
                DropdownMenuItem(
                    value: branch['branchId'] as String,
                    child: Text(branch['branchName'] as String? ??
                        branch['branchId'] as String))
            ],
            onChanged: (value) => setState(() => _branch = value ?? 'all')),
        const SizedBox(height: 12),
        if (row != null) ...[
          _metric(
              'Assigned coaches · current', _number(row, 'assignedCoaches')),
          _metric('Completed sessions · selected period',
              _number(row, 'completedSessions')),
          _metric('Recorded coaching payments',
              _money(row, 'coachingMinor')),
          _metric(
              'Actual coaching revenue', _money(row, 'actualCoachingMinor')),
        ],
        const SizedBox(height: 8),
        const Text(
            'Sessions use appointment dates; receipts use payment verification dates. Membership is organization-wide. Recorded payments do not establish settled revenue.',
            style: TextStyle(fontSize: 12, color: AppColors.inkSoft)),
      ],
    ]));
  }

  Widget _metric(String title, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        Expanded(
            child:
                Text(title, style: const TextStyle(color: AppColors.inkSoft))),
        const SizedBox(width: 12),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w700))
      ]));
}
