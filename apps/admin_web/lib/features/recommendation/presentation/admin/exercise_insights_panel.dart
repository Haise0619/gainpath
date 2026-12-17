import 'package:gainpath_admin_web/shared/presentation/admin_page_heading.dart';
import 'exercise_guidance_coverage_list.dart';
import 'package:flutter/material.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import '../../application/exercise_insights.dart';
import '../../application/exercise_insights_repository.dart';
import 'recommendation_monitor.dart';

/// Current catalog/publication coverage. Performance evidence remains protected.
class ExerciseInsightsPanel extends StatefulWidget {
  const ExerciseInsightsPanel(
      {super.key,
      this.repository,
      this.clock,
      this.onExport,
      this.onOpenCatalog});
  final ExerciseInsightsRepository? repository;
  final DateTime Function()? clock;
  final void Function(String, List<List<Object?>>)? onExport;
  final VoidCallback? onOpenCatalog;
  @override
  State<ExerciseInsightsPanel> createState() => _ExerciseInsightsPanelState();
}

class _ExerciseInsightsPanelState extends State<ExerciseInsightsPanel> {
  ExerciseInsightsRepository get _repo =>
      widget.repository ?? const UnavailableExerciseInsightsRepository();
  final _search = TextEditingController();
  ExerciseInsightsSnapshot? _snapshot;
  String? _error, _category;
  String _availability = 'all';
  bool _loading = false, _active = true;
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ExerciseInsightsPanel old) {
    super.didUpdateWidget(old);
    if (!identical(old.repository, widget.repository)) {
      _category = null;
      _load();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = RecommendationMonitorActivity.of(context);
    final returning = !_active && active;
    _active = active;
    if (returning) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _active) _load();
      });
    }
  }

  @override
  void dispose() {
    _generation++;
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation, repo = _repo;
    setState(() {
      _snapshot = null;
      _error = null;
      _loading = repo.enabled && repo.isCurrent;
    });
    if (!repo.isCurrent || !repo.enabled) return;
    // The existing transport requires a bounded range; publication coverage itself
    // is a current snapshot and is not filtered by this range.
    final query = ExerciseInsightsQuery.recent(
        repo.organizationId, (widget.clock ?? DateTime.now)().toUtc(), 30);
    try {
      final raw = await repo.load(query);
      if (!mounted || generation != _generation) return;
      if (!repo.isCurrent) throw const ExerciseInsightsUnavailable();
      final snapshot = ExerciseInsightsSnapshot.parse(raw, query);
      setState(() {
        _snapshot = snapshot;
        _loading = false;
        if (!snapshot.content.any((row) => row.category == _category)) {
          _category = null;
        }
      });
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() {
          _snapshot = null;
          _loading = false;
          _error = repo.isCurrent
              ? 'Coverage could not be loaded. Refresh to retry.'
              : 'Your Admin session changed. Reopen Exercise Guidance Coverage.';
        });
      }
    }
  }

  void _export(List<ContentCoverage> rows) {
    if (!_repo.isCurrent || _snapshot == null || _loading) return;
    final csv = <List<Object?>>[
      [
        'Exercise Guidance Coverage',
        _repo.fixtureOnly ? 'Fixture data' : 'Current catalog snapshot'
      ],
      [
        'Publication records checked; media playback and link reachability are not verified.'
      ],
      [
        'Exercise',
        'Category',
        'Published tutorial availability',
        'Content status',
        'Published instruction records'
      ],
      for (final row in rows)
        [
          row.name,
          row.category,
          row.publishedTutorials > 0 ? 'Available' : 'Missing',
          row.coverageLabel,
          row.publishedTutorials
        ],
    ];
    if (widget.onExport != null) {
      widget.onExport!('exercise-guidance-coverage.csv', csv);
    } else {
      downloadCsv('exercise-guidance-coverage.csv', csv);
    }
  }

  String _time(DateTime time) => time
      .toUtc()
      .add(const Duration(hours: 8))
      .toIso8601String()
      .substring(0, 16)
      .replaceFirst('T', ' ');
  Widget _kpi(String title, String value, IconData icon,
          {bool warning = false}) =>
      Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.hairline)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(icon,
                  size: 18,
                  color: warning ? AppColors.warning : AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(title,
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.inkSoft)))
            ]),
            const SizedBox(height: 12),
            Text(value,
                style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: warning ? AppColors.warning : AppColors.ink)),
          ]));
  @override
  Widget build(BuildContext context) {
    final current = _repo.isCurrent, data = current ? _snapshot : null;
    final available =
        data?.content.where((row) => row.publishedTutorials > 0).length;
    final total = data?.content.length;
    final categories =
        data?.content.map((row) => row.category).toSet().toList() ?? <String>[];
    categories.sort();
    final query = _search.text.trim().toLowerCase();
    final rows = data?.content
            .where((row) =>
                (query.isEmpty ||
                    '${row.name} ${row.category}'
                        .toLowerCase()
                        .contains(query)) &&
                (_category == null || row.category == _category) &&
                (_availability == 'all' ||
                    (_availability == 'available') ==
                        (row.publishedTutorials > 0)))
            .toList() ??
        <ContentCoverage>[];
    final unavailable = !current || !_repo.enabled || _error != null;
    final analyticsState = data == null
        ? 'Unavailable'
        : data.privacyState == 'review_required' ||
                data.mode != 'approved_group_attention'
            ? 'Not Configured'
            : 'Available separately';
    return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              runSpacing: 8,
              children: [
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Exercise Guidance Coverage',
                      style: AdminPageHeadingStyle.title(context)),
                  const SizedBox(height: 4),
                  Text(
                      'Monitor published exercise tutorials and identify missing guidance.',
                      style: TextStyle(color: AppColors.inkSoft)),
                ]),
                OutlinedButton.icon(
                    onPressed:
                        _loading || !current || !_repo.enabled ? null : _load,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: Text('Refresh')),
              ]),
          const SizedBox(height: 16),
          if (_loading) const LinearProgressIndicator(),
          if (unavailable)
            Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Panel(
                    child: Text(!current
                        ? 'Your Admin session changed. Reopen Exercise Guidance Coverage.'
                        : _error ??
                            'Catalog coverage is unavailable for this session. No counts are shown.'))),
          LayoutBuilder(builder: (context, c) {
            final columns = c.maxWidth >= 1000
                ? 4
                : c.maxWidth >= 560
                    ? 2
                    : 1;
            final width = (c.maxWidth - 12 * (columns - 1)) / columns;
            final cards = [
              _kpi('Total Catalog Exercises', total?.toString() ?? '—',
                  Icons.fitness_center_outlined),
              _kpi('Exercises with Published Tutorials',
                  available?.toString() ?? '—', Icons.check_circle_outline),
              _kpi(
                  'Exercises Missing Published Tutorials',
                  data == null ? '—' : '${total! - available!}',
                  Icons.description_outlined,
                  warning: true),
              _kpi(
                  'Tutorial Coverage Percentage',
                  data == null || total == 0
                      ? '—'
                      : '${(available! / total! * 100).toStringAsFixed(1)}%',
                  Icons.pie_chart_outline),
            ];
            return Wrap(spacing: 12, runSpacing: 12, children: [
              for (final card in cards) SizedBox(width: width, child: card)
            ]);
          }),
          const SizedBox(height: 12),
          Text(
              data == null
                  ? 'Counts will appear after a successful authorized load.'
                  : '${_repo.fixtureOnly ? 'Fixture snapshot' : 'Current snapshot'} · ${_time(data.capturedAt)} MYT · Active, non-archived catalog exercises only.',
              style: const TextStyle(fontSize: 12, color: AppColors.inkSoft)),
          const SizedBox(height: 20),
          Panel(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      Text('Exercise coverage',
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink)),
                      OutlinedButton.icon(
                          key: const ValueKey('export-content-coverage'),
                          onPressed: data == null || _loading
                              ? null
                              : () => _export(rows),
                          icon: const Icon(Icons.download_outlined, size: 18),
                          label: Text('Export CSV')),
                    ]),
                const SizedBox(height: 12),
                LayoutBuilder(
                    builder: (context, c) =>
                        Wrap(spacing: 12, runSpacing: 12, children: [
                          SizedBox(
                              width: c.maxWidth >= 700 ? 300 : c.maxWidth,
                              child: TextField(
                                  key: const ValueKey('coverage-search'),
                                  controller: _search,
                                  onChanged: (_) => setState(() {}),
                                  decoration: const InputDecoration(
                                      labelText: 'Search exercises',
                                      prefixIcon: Icon(Icons.search),
                                      isDense: true))),
                          SizedBox(
                              width: c.maxWidth >= 700 ? 200 : c.maxWidth,
                              child: DropdownButtonFormField<String>(
                                  key: ValueKey(
                                      ('coverage-category', _category)),
                                  initialValue: _category,
                                  isExpanded: true,
                                  hint: Text('All categories'),
                                  decoration: const InputDecoration(
                                      labelText: 'Category', isDense: true),
                                  items: [
                                    const DropdownMenuItem<String>(
                                        value: null,
                                        child: Text('All categories')),
                                    for (final category in categories)
                                      DropdownMenuItem(
                                          value: category,
                                          child: Text(category,
                                              overflow: TextOverflow.ellipsis))
                                  ],
                                  onChanged: (value) =>
                                      setState(() => _category = value))),
                          SizedBox(
                              width: c.maxWidth >= 700 ? 200 : c.maxWidth,
                              child: DropdownButtonFormField<String>(
                                  key: ValueKey(
                                      ('coverage-availability', _availability)),
                                  initialValue: _availability,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                      labelText: 'Tutorial availability',
                                      isDense: true),
                                  items: const [
                                    DropdownMenuItem(
                                        value: 'all',
                                        child: Text('All exercises')),
                                    DropdownMenuItem(
                                        value: 'available',
                                        child: Text('Available')),
                                    DropdownMenuItem(
                                        value: 'missing',
                                        child: Text('Missing'))
                                  ],
                                  onChanged: (value) => setState(
                                      () => _availability = value ?? 'all'))),
                          if (query.isNotEmpty ||
                              _category != null ||
                              _availability != 'all')
                            TextButton(
                                onPressed: () => setState(() {
                                      _search.clear();
                                      _category = null;
                                      _availability = 'all';
                                    }),
                                child: Text('Clear filters')),
                        ])),
                const SizedBox(height: 12),
                Text(
                    '${rows.length} shown${total == null ? '' : ' · $total catalog exercises'} · KPIs describe the full snapshot',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.inkSoft)),
                const SizedBox(height: 8),
                if (data != null && rows.isEmpty)
                  Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(total == 0
                          ? 'No active catalog exercises found.'
                          : 'No exercises match these filters.')),
                if(rows.isNotEmpty) ExerciseGuidanceCoverageList(entries:rows,framed:false,onOpenCatalog:current?widget.onOpenCatalog:null),
                const SizedBox(height: 12),
                Text(
                    'Availability means a published routine contains a video reference or instructional steps for the exercise. Media playback and link reachability are not verified.',
                    style: TextStyle(
                        fontSize: 12, color: AppColors.inkSoft, height: 1.5)),
                if (widget.onOpenCatalog != null)
                  Text(
                      'Open catalog takes you to Exercise Catalog to find the exercise and manage its guidance.',
                      style: TextStyle(
                          fontSize: 12, color: AppColors.inkSoft, height: 1.5)),
              ])),
          const SizedBox(height: 16),
          Panel(
              child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text('Form-score analytics',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(analyticsState),
                  children: [
                Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(data == null
                            ? 'Performance analytics are unavailable. No member scores or counts are displayed.'
                            : data.privacyState == 'review_required'
                                ? 'Disclosure policy is not configured. Member form scores, tracking coverage and observed counts are withheld.'
                                : 'Performance evaluation is separate from catalog coverage. No form scores or member counts are displayed here.'))),
                const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                            'This page does not evaluate member performance or detect injury risk.',
                            style: TextStyle(
                                color: AppColors.inkSoft, fontSize: 12)))),
              ])),
        ]));
  }
}
