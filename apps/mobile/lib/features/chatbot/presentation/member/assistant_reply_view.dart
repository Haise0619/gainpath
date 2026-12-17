import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_charts/charts.dart';
import 'package:gainpath_domain/chatbot.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import 'assistant_reply_view_model.dart';

/// Renders each authorized section rather than dropping all but the first attachment.
class AssistantMessageReplyView extends StatelessWidget {
  const AssistantMessageReplyView(
      {super.key,
      required this.message,
      this.onOpenFact,
      this.onReviewBooking,
      this.onRetry});
  final ChatMessage message;
  final ValueChanged<FitnessFactAction>? onOpenFact;
  final ValueChanged<BookingSuggestionAttachment>? onReviewBooking;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) {
    final cards = message.attachments
        .where((a) =>
            a is FitnessFactsAttachment ||
            a is CoachDirectoryAttachment ||
            a is CoachAvailabilityAttachment ||
            a is BookingSuggestionAttachment)
        .toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (cards.isEmpty)
        AssistantReplyView(
            reply: AssistantReplyViewModel.fromMessage(
                ChatMessage(message.text, false, sources: message.sources))),
      for (final card in cards)
        Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: AssistantReplyView(
                reply: AssistantReplyViewModel.fromMessage(ChatMessage(
                    message.text, false,
                    attachment: card, sources: message.sources)),
                onOpenFact: onOpenFact,
                onReviewBooking: onReviewBooking,
                onRetry: onRetry)),
      for (final trend
          in message.attachments.whereType<ComparableMetricTrendAttachment>())
        Padding(
            padding: const EdgeInsets.only(top: 12),
            child: ComparableMetricTrendCard(trend: trend)),
    ]);
  }
}

class ComparableMetricTrendCard extends StatelessWidget {
  const ComparableMetricTrendCard({super.key, required this.trend});
  final ComparableMetricTrendAttachment trend;
  String _date(DateTime value) =>
      value.toUtc().toIso8601String().substring(0, 16).replaceFirst('T', ' ');
  @override
  Widget build(BuildContext context) => Container(
      key: ValueKey('metric-trend-${trend.comparisonGroup}'),
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border.all(color: AppColors.hairline),
          borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(trend.title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        Text('${trend.metric} · ${trend.unit} · ${trend.comparisonGroup}',
            style: const TextStyle(color: AppColors.inkSoft)),
        Text('Source: ${trend.source.isEmpty ? 'Not recorded' : trend.source}'),
        Text('Record timezone: ${trend.timeZone} · chart times shown in UTC'),
        if (trend.points.isEmpty)
          const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('No comparable measurements available.'))
        else ...[
          Text(
              '${_date(trend.points.first.recordedAt)} – ${_date(trend.points.last.recordedAt)} UTC'),
          if (trend.points.length < 2)
            const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                    'One measurement available. A trend needs at least two comparable records.')),
          SizedBox(
              height: 180,
              child: SfCartesianChart(
                  primaryXAxis: const DateTimeAxis(),
                  primaryYAxis: NumericAxis(title: AxisTitle(text: trend.unit)),
                  tooltipBehavior:
                      TooltipBehavior(enable: true, header: trend.metric),
                  series: <CartesianSeries<MetricTrendPoint, DateTime>>[
                    LineSeries<MetricTrendPoint, DateTime>(
                        dataSource: trend.points,
                        xValueMapper: (point, _) => point.recordedAt.toUtc(),
                        yValueMapper: (point, _) => point.value,
                        color: AppColors.primary,
                        markerSettings: const MarkerSettings(isVisible: true))
                  ])),
          for (final point in trend.points)
            Text(
                '${_date(point.recordedAt)} UTC · ${point.value.toStringAsFixed(1)} ${trend.unit}',
                style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 6),
          const Text(
              'Observed measurements only; a change does not establish improvement.',
              style: TextStyle(fontSize: 12, color: AppColors.inkSoft)),
        ],
      ]));
}

/// Presentation only: all facts and targets have already been authorized.
class AssistantReplyView extends StatelessWidget {
  const AssistantReplyView(
      {super.key,
      required this.reply,
      this.onOpenFact,
      this.onReviewBooking,
      this.onRetry,
      this.onEdit});
  final AssistantReplyViewModel reply;
  final ValueChanged<FitnessFactAction>? onOpenFact;
  final ValueChanged<BookingSuggestionAttachment>? onReviewBooking;
  final VoidCallback? onRetry, onEdit;

  @override
  Widget build(BuildContext context) => switch (reply.kind) {
        AssistantReplyKind.normalText => _NormalReply(reply: reply),
        AssistantReplyKind.membership =>
          _MembershipReply(reply: reply, onOpenFact: onOpenFact),
        AssistantReplyKind.workoutSummary =>
          _WorkoutReply(reply: reply, onOpenFact: onOpenFact),
        AssistantReplyKind.trainingInsight =>
          _InsightReply(reply: reply, onOpenFact: onOpenFact),
        AssistantReplyKind.coachAction => _CoachReply(
            reply: reply,
            onRetry: onRetry,
            onOpenFact: onOpenFact,
            onReviewBooking: onReviewBooking),
        AssistantReplyKind.recommendation =>
          _RecommendationReply(reply: reply, onOpenFact: onOpenFact),
        AssistantReplyKind.errorRetry => _IssueReply(
            reply: reply,
            onRetry: onRetry,
            onEdit: onEdit,
            onOpenFact: onOpenFact),
      };
}

class _NormalReply extends StatelessWidget {
  const _NormalReply({required this.reply});
  final AssistantReplyViewModel reply;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: (MediaQuery.sizeOf(context).width * .9).clamp(0.0, 600.0),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(
              width: 28,
              height: 28,
              child: CircleAvatar(
                backgroundColor: AppColors.primaryTint,
                child: Padding(
                  padding: EdgeInsets.all(3),
                  child: Image(
                    image: ResizeImage(
                      AssetImage('assets/images/ai_coach_mascot.png'),
                      width: 96,
                    ),
                    excludeFromSemantics: true,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Container(
                key: const ValueKey('assistant-text-bubble'),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  border: Border.fromBorderSide(
                      BorderSide(color: AppColors.hairline)),
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(5),
                    topRight: Radius.circular(18),
                    bottomLeft: Radius.circular(18),
                    bottomRight: Radius.circular(18),
                  ),
                ),
                child: SelectableText(
                  reply.conclusion.replaceAllMapped(
                    RegExp(r'^([ \t]*)[-*] +', multiLine: true),
                    (match) => '${match[1]}• ',
                  ),
                  style: const TextStyle(
                    fontSize: 15.5,
                    height: 1.48,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
}

// Accent pairs are also used on category badges so their labels remain legible.
(Color, Color) _cardColors(AssistantReplyKind kind) => switch (kind) {
      AssistantReplyKind.membership => (
          const Color(0xFF7B390B),
          const Color(0xFFFFEAD1)
        ),
      AssistantReplyKind.workoutSummary => (
          const Color(0xFF116049),
          const Color(0xFFDDF5EA)
        ),
      AssistantReplyKind.trainingInsight => (
          const Color(0xFF234C88),
          const Color(0xFFE4EFFF)
        ),
      AssistantReplyKind.coachAction => (
          const Color(0xFF793044),
          const Color(0xFFFBE5EB)
        ),
      AssistantReplyKind.errorRetry => (
          const Color(0xFF962C24),
          const Color(0xFFFDE7E4)
        ),
      _ => (AppColors.primary, AppColors.primaryTint),
    };

class _ReplyFrame extends StatelessWidget {
  const _ReplyFrame(
      {required this.reply,
      required this.icon,
      required this.category,
      required this.children,
      this.primary});
  final AssistantReplyViewModel reply;
  final IconData icon;
  final String category;
  final List<Widget> children;
  final Widget? primary;
  @override
  Widget build(BuildContext context) {
    final (accent, tint) = _cardColors(reply.kind);
    return FilledButtonTheme(
      data: FilledButtonThemeData(
        style: FilledButton.styleFrom(
            backgroundColor: accent, foregroundColor: Colors.white),
      ),
      child: Container(
        key: ValueKey('assistant-card-${reply.kind.name}'),
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [tint.withValues(alpha: .55), AppColors.surface],
            stops: const [0, .67],
          ),
          borderRadius: BorderRadius.circular(20),
          border:
              Border.all(color: Color.lerp(AppColors.hairline, accent, .18)!),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            DecoratedBox(
              decoration: BoxDecoration(
                  color: tint, borderRadius: BorderRadius.circular(10)),
              child: Padding(
                padding: const EdgeInsets.all(7),
                child: Icon(icon, color: accent, size: 18),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(category,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  )),
            ),
          ]),
          const SizedBox(height: 10),
          Text(reply.title,
              style: const TextStyle(
                  fontSize: 20,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink)),
          if (reply.conclusion.isNotEmpty) ...[
            const SizedBox(height: 9),
            SelectableText(reply.conclusion,
                style: const TextStyle(
                    fontSize: 15.5, height: 1.5, color: AppColors.ink))
          ],
          if (reply.sources.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text('Source: ${reply.sources.join(' · ')}',
                    style: const TextStyle(
                        fontSize: 12, height: 1.4, color: AppColors.inkSoft))),
          ...children,
          if (primary != null) ...[
            const SizedBox(height: 14),
            SizedBox(width: double.infinity, child: primary)
          ],
          if (reply.details.isNotEmpty || reply.sources.isNotEmpty)
            _Details(reply: reply),
        ]),
      ),
    );
  }
}

String _sourceLabel(List<String> sources, AssistantReplyKind kind) {
  final text = sources.join(' ').toLowerCase();
  if (text.contains('fixture')) {
    return 'Preview data · not a real Member account';
  }
  if (text.contains('fyp') || text.contains('fictional')) {
    return kind == AssistantReplyKind.workoutSummary ||
            kind == AssistantReplyKind.trainingInsight
        ? 'Recorded sample history · not physical camera evidence'
        : 'FYP sample account records';
  }
  if (text.contains('device') || text.contains('synced')) {
    return 'Saved workout records · estimates where available';
  }
  if (text.contains('membership')) {
    return 'From your GainPath membership details';
  }
  if (text.contains('published')) {
    return 'Current published GainPath content';
  }
  return 'From authorized GainPath records';
}

class _Stats extends StatelessWidget {
  const _Stats(this.stats, {required this.kind});
  final List<AssistantReplyStat> stats;
  final AssistantReplyKind kind;
  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) {
        final (accent, tint) = _cardColors(kind);
        final columns = constraints.maxWidth >= 260 &&
                MediaQuery.textScalerOf(context).scale(14) <= 21
            ? 2
            : 1;
        final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
        return Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: stats
                    .take(4)
                    .map((stat) => Container(
                        width: width,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                            color: Color.lerp(AppColors.surface, tint, .6),
                            borderRadius: BorderRadius.circular(13)),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(stat.label,
                                  style: TextStyle(
                                      fontSize: 12,
                                      height: 1.4,
                                      color: accent)),
                              const SizedBox(height: 6),
                              SelectableText(stat.value.replaceAll('→', ' to '),
                                  style: const TextStyle(
                                      fontSize: 17,
                                      height: 1.35,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.ink))
                            ])))
                    .toList()));
      });
}

Widget? _primary(
    AssistantReplyViewModel reply, ValueChanged<FitnessFactAction>? callback) {
  if (reply.actions.isEmpty) return null;
  final action = reply.actions.first;
  return FilledButton(
      onPressed: callback == null ? null : () => callback(action),
      child: Text(action.label, textAlign: TextAlign.center));
}

class _MembershipReply extends StatelessWidget {
  const _MembershipReply({required this.reply, this.onOpenFact});
  final AssistantReplyViewModel reply;
  final ValueChanged<FitnessFactAction>? onOpenFact;
  @override
  Widget build(BuildContext context) => _ReplyFrame(
          reply: reply,
          icon: Icons.workspace_premium_outlined,
          category: 'YOUR MEMBERSHIP',
          primary: _primary(reply, onOpenFact),
          children: [
            if (reply.stats.isNotEmpty) _Stats(reply.stats, kind: reply.kind),
            if (reply.highlights.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text(reply.benefitsLabel ?? 'Core benefits',
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink)),
              const SizedBox(height: 8),
              ...reply.highlights.take(3).map((benefit) =>
                  _Highlight(benefit, icon: Icons.check_circle_outline_rounded))
            ],
            if (reply.moreBenefits.isNotEmpty)
              ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('View all benefits',
                      style: TextStyle(fontSize: 13, color: AppColors.primary)),
                  children: reply.moreBenefits
                      .map((benefit) => _Highlight(benefit,
                          icon: Icons.check_circle_outline_rounded))
                      .toList()),
          ]);
}

class _WorkoutReply extends StatelessWidget {
  const _WorkoutReply({required this.reply, this.onOpenFact});
  final AssistantReplyViewModel reply;
  final ValueChanged<FitnessFactAction>? onOpenFact;
  @override
  Widget build(BuildContext context) => _ReplyFrame(
          reply: reply,
          icon: Icons.fitness_center_rounded,
          category: 'WORKOUT SUMMARY',
          primary: _primary(reply, onOpenFact),
          children: [
            if (reply.caption != null)
              Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                      'Completed ${reply.caption!.replaceFirst(' (UTC+08:00)', '')}',
                      style: const TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: AppColors.inkSoft))),
            if (reply.statusLabel != null)
              Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                          color: AppColors.primaryTint,
                          borderRadius: BorderRadius.circular(20)),
                      child: Text(reply.statusLabel!,
                          style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary)))),
            if (reply.stats.isNotEmpty) _Stats(reply.stats, kind: reply.kind),
            if (reply.highlights.isNotEmpty) ...[
              const SizedBox(height: 14),
              ...reply.highlights.take(2).map((line) => Text(line,
                  style: const TextStyle(
                      fontSize: 12, height: 1.4, color: AppColors.inkSoft)))
            ],
          ]);
}

class _InsightReply extends StatelessWidget {
  const _InsightReply({required this.reply, this.onOpenFact});
  final AssistantReplyViewModel reply;
  final ValueChanged<FitnessFactAction>? onOpenFact;
  @override
  Widget build(BuildContext context) => _ReplyFrame(
          reply: reply,
          icon: Icons.insights_rounded,
          category: 'TRAINING INSIGHT',
          primary: _primary(reply, onOpenFact),
          children: [
            if (reply.stats.isNotEmpty) _Stats(reply.stats, kind: reply.kind),
            if (reply.highlights.isNotEmpty) ...[
              const SizedBox(height: 14),
              const Text('Estimated form · same measurement group',
                  style: TextStyle(
                      fontSize: 12, color: AppColors.inkSoft, height: 1.4))
            ],
          ]);
}

class _CoachReply extends StatelessWidget {
  const _CoachReply(
      {required this.reply,
      this.onOpenFact,
      this.onReviewBooking,
      this.onRetry});
  final AssistantReplyViewModel reply;
  final ValueChanged<FitnessFactAction>? onOpenFact;
  final ValueChanged<BookingSuggestionAttachment>? onReviewBooking;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) {
    final booking = reply.booking;
    Widget tile(AssistantCoachOption coach) =>
        _CoachOptionTile(coach: coach, onOpenFact: onOpenFact);
    return _ReplyFrame(
        reply: reply,
        icon: Icons.sports_rounded,
        category: 'COACHING',
        primary: booking == null
            ? null
            : FilledButton(
                onPressed: booking.expired || onReviewBooking == null
                    ? null
                    : () => onReviewBooking!(booking),
                child: Text(
                    booking.expired ? 'Suggestion expired' : 'Book session')),
        children: [
          if (reply.availability case final availability?) ...[
            ...availability.items.take(3).map((slot) => _AvailableSlotTile(
                availability: availability,
                slot: slot,
                onReviewBooking: onReviewBooking,
                onExpired: onRetry)),
            if (availability.items.length > 3)
              ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text('More times (${availability.items.length - 3})'),
                  children: availability.items
                      .skip(3)
                      .map((slot) => _AvailableSlotTile(
                          availability: availability,
                          slot: slot,
                          onReviewBooking: onReviewBooking,
                          onExpired: onRetry))
                      .toList()),
            if (availability.truncated)
              const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text(
                      'More times may be available. Ask for a specific coach or date.',
                      style: TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: AppColors.inkSoft))),
            if (availability.expired || availability.items.isEmpty)
              Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: OutlinedButton(
                      onPressed: onRetry, child: const Text('Refresh times'))),
          ],
          if (reply.stats.isNotEmpty) _Stats(reply.stats, kind: reply.kind),
          ...reply.coaches.take(3).map(tile),
          if (reply.coaches.length > 3)
            ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('More coaches (${reply.coaches.length - 3})',
                    style: const TextStyle(
                        fontSize: 13, color: AppColors.primary)),
                children: reply.coaches.skip(3).map(tile).toList()),
          if (booking != null) ...[
            const SizedBox(height: 12),
            ...reply.highlights.map((text) => _Highlight(text)),
            const Text(
                'Not reserved or paid. Review the current price and availability before continuing.',
                style: TextStyle(
                    fontSize: 12, height: 1.5, color: AppColors.inkSoft))
          ],
        ]);
  }
}

class _AvailableSlotTile extends StatelessWidget {
  const _AvailableSlotTile(
      {required this.availability,
      required this.slot,
      this.onReviewBooking,
      this.onExpired});
  final VoidCallback? onExpired;
  final CoachAvailabilityAttachment availability;
  final AssistantCoachSlot slot;
  final ValueChanged<BookingSuggestionAttachment>? onReviewBooking;
  @override
  Widget build(BuildContext context) => Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: AppColors.bg, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(slot.name,
            style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.ink)),
        const SizedBox(height: 4),
        Text(slot.branchName,
            style: const TextStyle(fontSize: 13, color: AppColors.inkSoft)),
        const SizedBox(height: 10),
        Wrap(spacing: 10, runSpacing: 6, children: [
          Text('${slot.startLabel} – ${slot.endLabel}',
              style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.ink)),
          Text('RM ${(slot.amountMinor / 100).toStringAsFixed(2)} · 60 min',
              style: const TextStyle(fontSize: 14, color: AppColors.primary))
        ]),
        const SizedBox(height: 12),
        SizedBox(
            width: double.infinity,
            child: FilledButton(
                onPressed: availability.expired || onReviewBooking == null
                    ? null
                    : () {
                        if (availability.expired) {
                          onExpired?.call();
                          return;
                        }
                        BookingSuggestionAttachment suggestion;
                        try {
                          suggestion = availability.suggestionFor(slot);
                        } on FormatException {
                          onExpired?.call();
                          return;
                        }
                        if (suggestion.expired) {
                          onExpired?.call();
                          return;
                        }
                        onReviewBooking!(suggestion);
                      },
                child: Text(availability.expired
                    ? 'Times expired'
                    : 'Review session'))),
      ]));
}

class _CoachOptionTile extends StatelessWidget {
  const _CoachOptionTile({required this.coach, this.onOpenFact});
  final AssistantCoachOption coach;
  final ValueChanged<FitnessFactAction>? onOpenFact;
  @override
  Widget build(BuildContext context) => Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: AppColors.bg, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(coach.name,
            style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppColors.ink)),
        const SizedBox(height: 5),
        Text(coach.branchName,
            style: const TextStyle(fontSize: 14, color: AppColors.inkSoft)),
        const SizedBox(height: 12),
        Wrap(spacing: 12, runSpacing: 8, children: [
          Text('RM ${(coach.amountMinor / 100).toStringAsFixed(2)}',
              style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary)),
          Text('${coach.durationMinutes} min',
              style: const TextStyle(color: AppColors.inkSoft))
        ]),
        const SizedBox(height: 12),
        SizedBox(
            width: double.infinity,
            child: FilledButton(
                onPressed: onOpenFact == null
                    ? null
                    : () => onOpenFact!(FitnessFactAction(
                        'Book session', FitnessFactTarget.coaches,
                        id: coach.coachId)),
                child: const Text('Book session'))),
      ]));
}

class _RecommendationReply extends StatelessWidget {
  const _RecommendationReply({required this.reply, this.onOpenFact});
  final AssistantReplyViewModel reply;
  final ValueChanged<FitnessFactAction>? onOpenFact;
  @override
  Widget build(BuildContext context) => _ReplyFrame(
          reply: reply,
          icon: Icons.auto_awesome_outlined,
          category: 'FOR YOUR TRAINING',
          primary: _primary(reply, onOpenFact),
          children: [
            if (reply.contentPreviews.isNotEmpty)
              _PublishedPreview(
                  preview: reply.contentPreviews.first, onOpenFact: onOpenFact),
            if (reply.highlights.isNotEmpty) ...[
              const SizedBox(height: 16),
              _Highlight(reply.highlights.first,
                  icon: Icons.arrow_forward_rounded)
            ],
            if (reply.stats.isNotEmpty) _Stats(reply.stats, kind: reply.kind),
            if (reply.actions.length > 1 || reply.highlights.length > 1)
              ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('More options',
                      style: TextStyle(fontSize: 13, color: AppColors.primary)),
                  children: [
                    ...reply.highlights.skip(1).map((line) =>
                        _Highlight(line, icon: Icons.arrow_forward_rounded)),
                    ...reply.actions.skip(1).map((action) => Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                            onPressed: onOpenFact == null
                                ? null
                                : () => onOpenFact!(action),
                            child: Text(action.label))))
                  ]),
          ]);
}

class _PublishedPreview extends StatelessWidget {
  const _PublishedPreview({required this.preview, this.onOpenFact});
  final FitnessContentPreview preview;
  final ValueChanged<FitnessFactAction>? onOpenFact;
  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(preview.imageUrl);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(preview.imageUrl,
                  width: 68,
                  height: 68,
                  cacheWidth: 204,
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  errorBuilder: (_, __, ___) => const SizedBox(
                      width: 68,
                      height: 68,
                      child: Icon(Icons.ondemand_video_outlined,
                          color: AppColors.primary)))),
          const SizedBox(width: 12),
          Expanded(
              child: Text(preview.title,
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      height: 1.4,
                      color: AppColors.ink))),
        ]));
  }
}

class _Highlight extends StatelessWidget {
  const _Highlight(this.text, {this.icon = Icons.info_outline_rounded});
  final String text;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 17, color: AppColors.primary),
        const SizedBox(width: 9),
        Expanded(
            child: SelectableText(text,
                style: const TextStyle(
                    fontSize: 14, height: 1.5, color: AppColors.ink)))
      ]));
}

class _Details extends StatelessWidget {
  const _Details({required this.reply});
  final AssistantReplyViewModel reply;
  @override
  Widget build(BuildContext context) => Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
          key: ValueKey('reply-details-${reply.kind.name}'),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(top: 4),
          title: Text(
              reply.kind == AssistantReplyKind.trainingInsight
                  ? 'How this was assessed'
                  : 'Details and source',
              style: const TextStyle(fontSize: 12, color: AppColors.inkSoft)),
          children: [
            if (reply.kind == AssistantReplyKind.trainingInsight)
              ...reply.highlights.map((line) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: SelectableText(line,
                      style: const TextStyle(
                          fontSize: 13,
                          height: 1.5,
                          color: AppColors.inkSoft)))),
            ...reply.details.map((fact) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Align(
                    alignment: Alignment.centerLeft,
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(fact.label,
                              style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.inkSoft)),
                          const SizedBox(height: 3),
                          SelectableText(fact.value,
                              style: const TextStyle(
                                  fontSize: 13,
                                  height: 1.5,
                                  color: AppColors.inkSoft))
                        ])))),
            if (reply.sources.isNotEmpty) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: Text(_sourceLabel(reply.sources, reply.kind),
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.inkSoft)),
              ),
              const SizedBox(height: 4),
              Align(
                  alignment: Alignment.centerLeft,
                  child: SelectableText(reply.sources.join('\n'),
                      style: const TextStyle(
                          fontSize: 12,
                          height: 1.5,
                          color: AppColors.inkSoft))),
            ],
          ]));
}

class _IssueReply extends StatelessWidget {
  const _IssueReply(
      {required this.reply, this.onRetry, this.onEdit, this.onOpenFact});
  final ValueChanged<FitnessFactAction>? onOpenFact;
  final AssistantReplyViewModel reply;
  final VoidCallback? onRetry, onEdit;
  @override
  Widget build(BuildContext context) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: const Color(0xFFFFF6F5),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _cardColors(reply.kind).$2)),
      key: ValueKey('assistant-card-${reply.kind.name}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.cloud_off_rounded,
              color: _cardColors(reply.kind).$1, size: 20),
          const SizedBox(width: 9),
          Expanded(
              child: Text(reply.title,
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink)))
        ]),
        const SizedBox(height: 8),
        SelectableText(reply.conclusion,
            style: const TextStyle(
                fontSize: 14, height: 1.5, color: AppColors.inkSoft)),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (reply.actions.isNotEmpty)
            TextButton(
                onPressed: onOpenFact == null
                    ? null
                    : () => onOpenFact!(reply.actions.first),
                child: Text(reply.actions.first.label)),
          if (onRetry != null)
            FilledButton(
                onPressed: onRetry,
                style: FilledButton.styleFrom(
                    backgroundColor: _cardColors(reply.kind).$1,
                    foregroundColor: Colors.white),
                child: Text(reply.retryLabel ?? 'Try again')),
          if (onEdit != null)
            TextButton(onPressed: onEdit, child: const Text('Edit question'))
        ]),
        if (reply.sources.isNotEmpty || reply.details.isNotEmpty)
          _Details(reply: reply),
      ]));
}
