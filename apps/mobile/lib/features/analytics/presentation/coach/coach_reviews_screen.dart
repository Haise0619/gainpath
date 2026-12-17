part of 'coach_earnings_routes.dart';

class CoachReviewsScreen extends StatefulWidget {
  const CoachReviewsScreen({
    super.key,
    required this.repository,
    required this.isCurrent,
    required this.onOpenSession,
  });

  final CoachEarningsRepository repository;
  final bool Function() isCurrent;
  final void Function(String bookingId) onOpenSession;

  @override
  State<CoachReviewsScreen> createState() => _CoachReviewsScreenState();
}

class _CoachReviewsScreenState extends State<CoachReviewsScreen> {
  int _stars = 0;

  @override
  Widget build(BuildContext context) =>
      _CoachReportLoadScreen<CoachReviewReport>(
        key: ValueKey(widget.repository),
        title: 'Coach reviews',
        loadingLabel: 'Loading coach reviews',
        errorMessage: 'Couldn’t load coach reviews.',
        isCurrent: widget.isCurrent,
        load: widget.repository.loadCoachReviews,
        content: (context, report) {
          if (report.reviewCount == 0) {
            return const [
              _ReportNotice(
                icon: Icons.star_border_rounded,
                message: 'No reviews yet.',
              ),
            ];
          }
          final reviews = report.records
              .where((review) => _stars == 0 || review.stars == _stars)
              .toList()
            ..sort((a, b) => b.reviewedAtMillis.compareTo(a.reviewedAtMillis));
          return [
            _ReviewsOverview(report: report),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final stars in const [0, 5, 4, 3, 2, 1])
                    ChoiceChip(
                      label: Text(stars == 0
                          ? 'All ratings'
                          : '$stars ${stars == 1 ? 'star' : 'stars'}'),
                      selected: _stars == stars,
                      onSelected: (_) => setState(() => _stars = stars),
                    ),
                ],
              ),
            ),
            if (reviews.isEmpty)
              const _ReportNotice(
                icon: Icons.star_border_rounded,
                message: 'No reviews match this rating.',
              ),
            for (final review in reviews)
              _ReviewCard(
                review: review,
                onOpenSession: () {
                  if (widget.isCurrent()) {
                    widget.onOpenSession(review.bookingId);
                  }
                },
              ),
          ];
        },
      );
}

class _ReviewsOverview extends StatelessWidget {
  const _ReviewsOverview({required this.report});
  final CoachReviewReport report;

  @override
  Widget build(BuildContext context) => _ReportCard(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Overall rating',
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Icon(Icons.star_rounded, color: AppColors.accentDark),
                  Text(
                    report.averageRating?.toStringAsFixed(1) ?? 'Unavailable',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  Text(
                      '${report.reviewCount} ${report.reviewCount == 1 ? 'review' : 'reviews'}'),
                ],
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < report.distribution.length; i++)
                _RatingBar(
                  stars: 5 - i,
                  count: report.distribution[i],
                  total: report.reviewCount,
                ),
            ],
          ),
        ),
      );
}

class _RatingBar extends StatelessWidget {
  const _RatingBar({
    required this.stars,
    required this.count,
    required this.total,
  });

  final int stars, count, total;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Semantics(
          label:
              '$stars ${stars == 1 ? 'star' : 'stars'}, $count ${count == 1 ? 'review' : 'reviews'}',
          excludeSemantics: true,
          child: Row(
            children: [
              Text('$stars'),
              const SizedBox(width: 3),
              const Icon(Icons.star_rounded,
                  size: 14, color: AppColors.accentDark),
              const SizedBox(width: 10),
              Expanded(
                child: LinearProgressIndicator(
                  value: (count / total).clamp(0.0, 1.0),
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(8),
                  color: AppColors.primary,
                  backgroundColor: AppColors.surfaceAlt,
                ),
              ),
              const SizedBox(width: 10),
              Text('$count'),
            ],
          ),
        ),
      );
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({required this.review, required this.onOpenSession});
  final CoachSessionReview review;
  final VoidCallback onOpenSession;

  @override
  Widget build(BuildContext context) => _ReportCard(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(review.memberName,
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                      '${review.stars} ${review.stars == 1 ? 'star' : 'stars'}',
                      style: const TextStyle(
                          color: AppColors.accentDark,
                          fontWeight: FontWeight.w600)),
                  Text(_day(review.reviewedAtMillis)),
                ],
              ),
              if (review.comment case final comment?)
                if (comment.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(comment),
                  ),
              const SizedBox(height: 10),
              Text('Session on ${_day(review.sessionStartAtMillis)}'),
              TextButton(
                onPressed: onOpenSession,
                child: const Text('View session details'),
              ),
            ],
          ),
        ),
      );
}
