import 'package:flutter/material.dart';
import 'package:gainpath_domain/coaching.dart'
    show ClientPostureRepository, ClientPostureResult, ClientPostureSession;
import 'package:gainpath_domain/gainpath_domain.dart' show BookingException;
import 'package:gainpath_ui/gainpath_ui.dart';

import '../../../analytics/domain/member_workout_report.dart'
    show reportExerciseLabel;

class ClientPostureScreen extends StatefulWidget {
  const ClientPostureScreen({
    super.key,
    required this.name,
    this.memberId,
    this.bookingId,
    this.repository,
  });

  final String name;
  final String? memberId;
  final String? bookingId;
  final ClientPostureRepository? repository;

  @override
  State<ClientPostureScreen> createState() => _ClientPostureScreenState();
}

class _ClientPostureScreenState extends State<ClientPostureScreen> {
  Future<ClientPostureResult>? _history;

  @override
  void initState() {
    super.initState();
    _history = _load();
  }

  @override
  void didUpdateWidget(ClientPostureScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.memberId != widget.memberId ||
        oldWidget.bookingId != widget.bookingId ||
        oldWidget.repository != widget.repository) {
      _history = _load();
    }
  }

  Future<ClientPostureResult>? _load() {
    final repository = widget.repository;
    final memberId = widget.memberId;
    if (repository == null || memberId == null) return null;
    return Future.sync(() =>
        repository.loadPostureHistory(memberId, bookingId: widget.bookingId));
  }

  void _retry() {
    final history = _load();
    setState(() {
      _history = history;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.name)),
      body: FutureBuilder<ClientPostureResult>(
        future: _history,
        builder: (context, snapshot) {
          return PageBody(
            children: [
              const Eyebrow('Form history'),
              _body(context, snapshot),
            ],
          );
        },
      ),
    );
  }

  Widget _body(
      BuildContext context, AsyncSnapshot<ClientPostureResult> snapshot) {
    if (_history == null) {
      return const _HistoryStatus(
        icon: Icons.info_outline,
        title: 'Form history unavailable',
        detail:
            'Open this member’s confirmed or completed booking to view shared workouts.',
      );
    }
    if (snapshot.connectionState != ConnectionState.done) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(
          child:
              CircularProgressIndicator(semanticsLabel: 'Loading form history'),
        ),
      );
    }
    if (snapshot.hasError) {
      final error = snapshot.error;
      if (error is BookingException &&
          (error.code == 'permission-denied' ||
              error.code == 'unauthenticated')) {
        return _HistoryStatus(
          icon: Icons.lock_outline,
          title: 'Access Restricted',
          detail:
              'Check that you’re signed in as the assigned coach for this booking.',
          onRetry: _retry,
        );
      }
      return _HistoryStatus(
        icon: Icons.cloud_off_outlined,
        title: 'Couldn’t load form history',
        detail: 'Try loading the member’s history again.',
        onRetry: _retry,
      );
    }

    final result = snapshot.requireData;
    if (!result.authorized) {
      return _HistoryStatus(
        icon: Icons.lock_outline,
        title: 'Access Restricted',
        detail: result.message,
        onRetry: _retry,
      );
    }
    if (result.sessions.isEmpty) {
      final scanLimited = result.measurementsStatus == 'history_scan_limited';
      return _HistoryStatus(
        icon: Icons.history,
        title: scanLimited
            ? 'No recent scored workouts'
            : 'No scored workouts yet',
        detail: scanLimited
            ? result.message
            : 'The member has enabled sharing. Scored workouts will appear after they are backed up or accepted in the cloud.',
        onRetry: _retry,
      );
    }

    final sessions = [...result.sessions]
      ..sort((a, b) => b.completedAtMillis.compareTo(a.completedAtMillis));
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Recent workouts',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(result.message, style: Theme.of(context).textTheme.bodyMedium),
          for (final session in sessions) ...[
            const Divider(height: 24),
            _WorkoutScoreRow(session: session),
          ],
        ],
      ),
    );
  }
}

class _WorkoutScoreRow extends StatelessWidget {
  const _WorkoutScoreRow({required this.session});

  final ClientPostureSession session;

  @override
  Widget build(BuildContext context) {
    final date = DateTime.fromMillisecondsSinceEpoch(session.completedAtMillis);
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(reportExerciseLabel(session.exerciseId),
                  style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(MaterialLocalizations.of(context).formatFullDate(date),
                  style: theme.textTheme.bodySmall),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Text(
          '${session.overallScore}%',
          semanticsLabel: '${session.overallScore} percent estimated form',
          style: theme.textTheme.titleSmall?.copyWith(color: AppColors.primary),
        ),
      ],
    );
  }
}

class _HistoryStatus extends StatelessWidget {
  const _HistoryStatus({
    required this.icon,
    required this.title,
    required this.detail,
    this.onRetry,
  });

  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: AppColors.primary),
              const SizedBox(width: 10),
              Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
            ],
          ),
          const SizedBox(height: 10),
          Text(detail, style: theme.textTheme.bodyMedium),
          if (onRetry != null) ...[
            const SizedBox(height: 8),
            TextButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ],
      ),
    );
  }
}
