import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gainpath_domain/gainpath_domain.dart';
import 'package:gainpath_identity/gainpath_identity.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import '../../../analytics/application/member_measurements_repository.dart';
import '../../../../infrastructure/firebase/firebase_member_measurements.dart';

/// Personal reflection only. Render after durable workout save, never capture.
class WorkoutCheckInCard extends StatefulWidget {
  const WorkoutCheckInCard(
      {super.key,
      required this.repository,
      required this.isCurrent,
      this.workoutId,
      this.pendingOnly = false,
      this.onSaved});
  final Future<MemberMeasurementsRepository> repository;
  final bool Function() isCurrent;
  final String? workoutId;
  final bool pendingOnly;
  final VoidCallback? onSaved;
  static Widget connected(
      BuildContext context, SessionScope scope, String workoutId,
      {bool pendingOnly = false}) {
    AuthBloc auth;
    try {
      auth = context.read<AuthBloc>();
    } catch (_) {
      return const SizedBox.shrink();
    }
    return BlocBuilder<AuthBloc, AuthState>(
        bloc: auth,
        builder: (context, state) {
          final session = state.session;
          if (session == null ||
              session.scope != scope ||
              scope.datasetScope != null ||
              !AuthRolePolicy.canEnter(state,
                  allowed: const {AppRole.member})) {
            return const SizedBox.shrink();
          }
          bool current() =>
              identical(auth.state.session, session) &&
              AuthRolePolicy.canEnter(auth.state,
                  allowed: const {AppRole.member});
          final id = sha256.convert(utf8.encode(workoutId)).toString();
          return _ConnectedCheckIn(
              key: ValueKey((session, id)),
              scope: scope,
              current: current,
              pendingOnly: pendingOnly,
              workoutId: id);
        });
  }

  @override
  State<WorkoutCheckInCard> createState() => _WorkoutCheckInCardState();
}

class _ConnectedCheckIn extends StatefulWidget {
  const _ConnectedCheckIn(
      {super.key,
      required this.scope,
      required this.current,
      required this.pendingOnly,
      required this.workoutId});
  final SessionScope scope;
  final bool Function() current;
  final String workoutId;
  final bool pendingOnly;
  @override
  State<_ConnectedCheckIn> createState() => _ConnectedCheckInState();
}

class _ConnectedCheckInState extends State<_ConnectedCheckIn> {
  late final repository =
      createMemberMeasurements(widget.scope, widget.current);
  @override
  Widget build(BuildContext context) => WorkoutCheckInCard(
      repository: repository,
      isCurrent: widget.current,
      pendingOnly: widget.pendingOnly,
      workoutId: widget.workoutId);
}

class _WorkoutCheckInCardState extends State<WorkoutCheckInCard> {
  final _weight = TextEditingController(), _note = TextEditingController();
  MemberMeasurementsRepository? _repository;
  Map<String, dynamic>? _pending;
  Map<String, dynamic>? _savedDetails;
  String? _error;
  int? _effort;
  bool _loading = true, _busy = false, _saved = false, _skipped = false;
  bool _historyLookup = false;
  DateTime _measuredAt = DateTime.now().toUtc();
  String get _key => widget.workoutId ?? 'standalone-weight';
  bool get _current => mounted && widget.isCurrent();
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.repository;
      if (!_current) return;
      _repository = r;
      final pending = await r.pending(_key);
      if (!_current) return;
      if (widget.pendingOnly && pending == null) {
        setState(() {
          _skipped = true;
          _loading = false;
        });
        return;
      }
      final saved = pending == null && widget.workoutId != null
          ? await r.checkIn(widget.workoutId!)
          : null;
      if (!_current) return;
      setState(() {
        _pending = pending;
        _saved = saved != null;
        _savedDetails = saved;
        _skipped = widget.pendingOnly && pending == null && saved == null;
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (_current) {
        setState(() {
          _repository = null;
          _loading = false;
          _error = 'Measurement service unavailable. Retry when connected.';
        });
      }
    }
  }

  Future<void> _save() async {
    if (_busy || !_current || _repository == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final grams = _weight.text.trim().isEmpty
          ? null
          : MemberMeasurementsRepository.parseWeight(_weight.text);
      final response = await _repository!.save(
          key: _key,
          workoutId: widget.workoutId,
          weightGrams: grams,
          measuredAt: grams == null ? null : _measuredAt,
          effort: _effort,
          note: _note.text);
      if (!_current) return;
      setState(() {
        _saved = true;
        _savedDetails = response['checkIn'] is Map
            ? Map<String, dynamic>.from(response['checkIn'] as Map)
            : null;
      });
      widget.onSaved?.call();
    } on FormatException catch (e) {
      if (_current) {
        try {
          _pending = await _repository!.pending(_key);
        } catch (_) {}
        if (_current) setState(() => _error = e.message);
      }
    } catch (_) {
      if (_current) {
        try {
          _pending = await _repository!.pending(_key);
        } catch (_) {}
        if (_current) {
          setState(() => _error =
              'Save not confirmed. Retry the saved entry; your workout is unaffected.');
        }
      }
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  Future<void> _viewSaved() async {
    if (!_current || _loading || widget.workoutId == null) return;
    setState(() {
      _historyLookup = true;
      _skipped = false;
      _loading = true;
      _error = null;
    });
    try {
      final r = await widget.repository;
      if (!_current) return;
      final details = await r.checkIn(widget.workoutId!);
      if (!_current) return;
      setState(() {
        _savedDetails = details;
        _saved = details != null;
      });
    } catch (_) {
      if (_current) {
        setState(
            () => _error = 'Saved check-in unavailable. Retry when connected.');
      }
    } finally {
      if (_current) setState(() => _loading = false);
    }
  }

  Future<void> _retry() async {
    if (_busy || !_current || _repository == null) return;
    setState(() => _busy = true);
    try {
      final response = await _repository!.retry(_key);
      if (!_current) return;
      setState(() {
        _saved = true;
        _savedDetails = response['checkIn'] is Map
            ? Map<String, dynamic>.from(response['checkIn'] as Map)
            : null;
        _pending = null;
        _error = null;
      });
      widget.onSaved?.call();
    } catch (_) {
      if (_current) {
        setState(() => _error =
            'Still unconfirmed. Your saved entry is retained for retry.');
      }
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  Future<void> _chooseDate() async {
    final now = DateTime.now().toUtc().add(const Duration(hours: 8));
    final value = _measuredAt.toUtc().add(const Duration(hours: 8));
    final date = await showDatePicker(
        context: context,
        initialDate: DateTime(value.year, value.month, value.day),
        firstDate: DateTime(2000),
        lastDate: DateTime(now.year, now.month, now.day));
    if (date == null || !_current) return;
    final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: value.hour, minute: value.minute));
    if (time == null || !_current) return;
    final selected =
        DateTime.utc(date.year, date.month, date.day, time.hour, time.minute)
            .subtract(const Duration(hours: 8));
    setState(() => _measuredAt = selected);
  }

  String get _dateLabel {
    final t = _measuredAt.toUtc().add(const Duration(hours: 8));
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.day}/${t.month}/${t.year} ${two(t.hour)}:${two(t.minute)} MYT';
  }

  @override
  void dispose() {
    _weight.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isCurrent()) return const SizedBox.shrink();
    if (_skipped) {
      return widget.pendingOnly
          ? TextButton.icon(
              onPressed: _viewSaved,
              icon: const Icon(Icons.notes),
              label: const Text('View saved check-in'))
          : const SizedBox.shrink();
    }
    return Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(
          _historyLookup
              ? 'Training check-in'
              : widget.workoutId == null
                  ? 'Record body weight'
                  : 'How did training feel?',
          style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      if (widget.workoutId != null && !_historyLookup)
        const Text('Optional check-in. Your workout result is already saved.'),
      if (_loading)
        const Padding(
            padding: EdgeInsets.all(12), child: LinearProgressIndicator())
      else if (_saved) ...[
        Text(widget.workoutId == null ? 'Weight recorded.' : 'Check-in saved.'),
        if (_savedDetails?['effort'] case final int effort)
          Text('Recorded difficulty: $effort / 10 · self-reported'),
        if (_savedDetails?['note'] case final String note)
          Text('Training note: $note'),
      ] else if (_historyLookup) ...[
        Text(_error ?? 'No saved check-in for this workout.'),
        if (_error != null)
          TextButton(onPressed: _viewSaved, child: const Text('Retry loading')),
      ] else if (_pending != null) ...[
        const Text(
            'A previous entry is saved on this device but not yet confirmed. Retry sends the same entry.'),
        if (_pending!['weightGrams'] case final int grams)
          Text('Weight: ${(grams / 1000).toStringAsFixed(1)} kg'),
        if (_pending!['effort'] case final int effort)
          Text('Difficulty: $effort / 10'),
        if (_error != null)
          Text(_error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
        FilledButton(
            onPressed: _busy ? null : _retry,
            child: Text(_busy ? 'Saving…' : 'Retry saved entry')),
      ] else if (_repository == null) ...[
        Text(_error ?? 'Check-in unavailable.'),
        TextButton(
            onPressed: _busy ? null : _load,
            child: const Text('Retry loading')),
      ] else ...[
        const SizedBox(height: 12),
        if (widget.workoutId != null) ...[
          DropdownButtonFormField<int>(
              initialValue: _effort,
              decoration: const InputDecoration(
                  labelText: 'Difficulty (optional)',
                  helperText: '1 = very easy · 10 = very hard'),
              items: [
                for (var n = 1; n <= 10; n++)
                  DropdownMenuItem(value: n, child: Text('$n / 10'))
              ],
              onChanged: _busy ? null : (v) => setState(() => _effort = v)),
          const SizedBox(height: 12),
        ],
        TextField(
            controller: _weight,
            enabled: !_busy,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
                labelText: 'Body weight (kg)',
                helperText: '35–160 kg · one decimal')),
        TextButton.icon(
            onPressed: _busy ? null : _chooseDate,
            icon: const Icon(Icons.schedule),
            label: Text('Measured $_dateLabel')),
        if (widget.workoutId != null)
          TextField(
              controller: _note,
              enabled: !_busy,
              maxLength: 500,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Training note')),
        if (_error != null)
          Text(_error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
        const SizedBox(height: 8),
        Wrap(spacing: 12, children: [
          FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy
                  ? 'Saving…'
                  : widget.workoutId == null
                      ? 'Record weight'
                      : 'Save check-in')),
          if (widget.workoutId != null)
            TextButton(
                onPressed: _busy ? null : () => setState(() => _skipped = true),
                child: const Text('Skip')),
        ]),
      ],
    ]));
  }
}
