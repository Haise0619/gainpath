import 'package:flutter/material.dart';
import 'package:gainpath_ui/gainpath_ui.dart';

class CoachMemberReviewsPanel extends StatefulWidget {
  const CoachMemberReviewsPanel(
      {super.key,
      required this.coachId,
      required this.load,
      required this.canRead});
  final String coachId;
  final Future<Map<String, dynamic>> Function(Map<String, Object?>) load;
  final Future<bool> Function() canRead;
  @override
  State<CoachMemberReviewsPanel> createState() =>
      _CoachMemberReviewsPanelState();
}

class _CoachMemberReviewsPanelState extends State<CoachMemberReviewsPanel> {
  late Future<Map<String, dynamic>> _future = _load();
  Future<Map<String, dynamic>> _load() async {
    if (!await widget.canRead()) throw StateError('Access denied');
    final data = await widget
        .load({'action': 'coachMemberReviews', 'coachId': widget.coachId});
    if (!await widget.canRead()) throw StateError('Access changed');
    return data;
  }

  @override
  Widget build(BuildContext context) => Panel(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Member reviews',
                  style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink)),
              IconButton(
                  tooltip: 'Refresh member reviews',
                  onPressed: () => setState(() {
                        _future = _load();
                      }),
                  icon: const Icon(Icons.refresh)),
            ]),
        const Text('Read-only feedback from verified coaching sessions.',
            style: TextStyle(color: AppColors.inkSoft)),
        const SizedBox(height: 20),
        FutureBuilder<Map<String, dynamic>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done)
                return const Center(child: CircularProgressIndicator());
              if (snapshot.hasError || snapshot.data == null)
                return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                          'Could not load member reviews. Refresh to retry.'),
                      TextButton(
                          onPressed: () => setState(() {
                                _future = _load();
                              }),
                          child: const Text('Retry'))
                    ]);
              final data = snapshot.data!, count = data['reviewCount'] as int;
              final reviews = (data['reviews'] as List).cast<Map>();
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                        spacing: 24,
                        runSpacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.star_rounded,
                                color: Color(0xFFB77900), size: 28),
                            const SizedBox(width: 8),
                            Text(
                                count == 0
                                    ? 'No rating yet'
                                    : '${(data['averageRating'] as num).toStringAsFixed(1)} / 5',
                                style: const TextStyle(
                                    fontSize: 24, fontWeight: FontWeight.w700))
                          ]),
                          Text('$count ${count == 1 ? 'review' : 'reviews'}',
                              style: const TextStyle(color: AppColors.inkSoft)),
                        ]),
                    const SizedBox(height: 20),
                    if (count == 0)
                      const Text(
                          'No member reviews have been submitted for this coach yet.')
                    else
                      Text(
                          'Latest ${reviews.length} of $count reviews · newest first',
                          style: const TextStyle(color: AppColors.inkSoft)),
                    for (final review in reviews) ...[
                      const Divider(height: 32),
                      Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 16,
                          runSpacing: 8,
                          children: [
                            Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('${review['authorLabel']}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 4),
                                  Semantics(
                                      label:
                                          '${review['stars']} out of 5 stars',
                                      child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: List.generate(
                                              5,
                                              (i) => Icon(
                                                  i < (review['stars'] as int)
                                                      ? Icons.star_rounded
                                                      : Icons
                                                          .star_outline_rounded,
                                                  size: 18,
                                                  color: const Color(
                                                      0xFFB77900))))),
                                ]),
                            Text(_date(review['reviewedAtMillis'] as int),
                                style:
                                    const TextStyle(color: AppColors.inkSoft)),
                          ]),
                      const SizedBox(height: 12),
                      Text(
                          (review['text'] as String).isEmpty
                              ? 'Rating only · no written comment'
                              : review['text'] as String,
                          style: const TextStyle(
                              fontSize: 14, height: 1.6, color: AppColors.ink)),
                    ],
                  ]);
            }),
      ]));
  String _date(int millis) {
    final d = DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true)
        .add(const Duration(hours: 8));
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
    return '${d.day} ${months[d.month - 1]} ${d.year} · MYT';
  }
}
