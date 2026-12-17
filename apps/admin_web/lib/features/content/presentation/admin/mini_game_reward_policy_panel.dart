import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:gainpath_domain/gamification.dart';
import 'package:gainpath_domain/gainpath_domain.dart' show SessionScope;
import 'package:gainpath_ui/gainpath_ui.dart';

class MiniGameRewardPolicyPanel extends StatefulWidget {
  const MiniGameRewardPolicyPanel({
    super.key,
    required this.repository,
    this.initiallyExpanded = false,
  });

  final MiniGameRewardConfigurationRepository repository;
  final bool initiallyExpanded;

  @override
  State<MiniGameRewardPolicyPanel> createState() =>
      _MiniGameRewardPolicyPanelState();
}

class _MiniGameRewardPolicyPanelState extends State<MiniGameRewardPolicyPanel> {
  final _form = GlobalKey<FormState>();
  final _points = TextEditingController();
  final _limit = TextEditingController();
  final _cap = TextEditingController();
  final _reachPoints = TextEditingController();
  final _reachLimit = TextEditingController();
  late SessionScope _scope;
  MiniGameRewardPolicy? _policy;
  bool _expanded = false, _loading = false, _saving = false;
  bool _conflict = false, _invalidated = false;
  int _generation = 0;
  String? _savedValues;
  String get _values => [_cap, _points, _limit, _reachPoints, _reachLimit]
      .map((c) => c.text.trim())
      .join('|');
  bool get _dirty => _savedValues != null && _values != _savedValues;
  String? _error, _success, _request, _signature;

  @override
  void initState() {
    super.initState();
    _scope = widget.repository.scope;
    _expanded = widget.initiallyExpanded;
    if (_expanded) {
      _load();
    }
  }

  @override
  void didUpdateWidget(MiniGameRewardPolicyPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.repository, widget.repository)) {
      _generation++;
      _scope = widget.repository.scope;
      _invalidated = false;
      _policy = null;
      _expanded = _loading = _saving = _conflict = false;
      _error = _success = _request = _signature = null;
      _points.clear();
      _limit.clear();
      _cap.clear();
      _reachPoints.clear();
      _reachLimit.clear();
    }
  }

  @override
  void dispose() {
    _generation++;
    _points.dispose();
    _limit.dispose();
    _cap.dispose();
    _reachPoints.dispose();
    _reachLimit.dispose();
    super.dispose();
  }

  bool get _current {
    if (!widget.repository.current || widget.repository.scope != _scope) {
      _invalidated = true;
    }
    return !_invalidated;
  }

  bool _accept(
          int generation, MiniGameRewardConfigurationRepository repository) =>
      mounted &&
      generation == _generation &&
      identical(repository, widget.repository) &&
      _current;

  void _apply(MiniGameRewardPolicy policy) {
    policy.toFields();
    final game = policy.games
        .singleWhere((game) => game.gameId == MiniGameContent.supportedId);
    _policy = policy;
    _points.text = '${game.points}';
    _limit.text = '${game.dailyClaimLimit}';
    _cap.text = '${policy.dailyPointsCap}';
    final reach = policy.games
            .where((g) => g.gameId == MiniGameContent.reachTapId)
            .firstOrNull ??
        const MiniGameRewardGame(gameId: MiniGameContent.reachTapId);
    _reachPoints.text = '${reach.points}';
    _reachLimit.text = '${reach.dailyClaimLimit}';
    _savedValues = _values;
    _request = _signature = null;
    _conflict = false;
  }

  Future<void> _load() async {
    if (_loading || _saving || !_current) return;
    final generation = ++_generation;
    final repository = widget.repository;
    setState(() {
      _loading = true;
      _policy = null;
      _error = _success = null;
    });
    try {
      final policy = await repository.loadPolicy();
      if (!_accept(generation, repository)) return;
      setState(() => _apply(policy));
    } on MiniGameRewardSessionChanged {
      if (mounted && generation == _generation) {
        setState(() => _invalidated = true);
      }
    } catch (_) {
      if (_accept(generation, repository)) {
        setState(() => _error =
            'Mini-game reward policy is unavailable. Check Admin access and reload.');
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _save() async {
    if (_saving ||
        _loading ||
        _conflict ||
        _policy == null ||
        !_current ||
        !(_form.currentState?.validate() ?? false)) {
      return;
    }
    final baseline = _policy!;
    final policy =
        baseline.copyWith(dailyPointsCap: int.parse(_cap.text.trim()), games: [
      MiniGameRewardGame(
          points: int.parse(_points.text.trim()),
          dailyClaimLimit: int.parse(_limit.text.trim())),
      MiniGameRewardGame(
          gameId: MiniGameContent.reachTapId,
          points: int.parse(_reachPoints.text.trim()),
          dailyClaimLimit: int.parse(_reachLimit.text.trim())),
    ]);
    final signature = jsonEncode({
      'baseRevision': baseline.revision,
      ...policy.toFields(),
    });
    if (signature != _signature) {
      _signature = signature;
      final random = Random.secure();
      _request = List.generate(
              16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
          .join();
    }
    final repository = widget.repository;
    final generation = _generation;
    setState(() {
      _saving = true;
      _error = _success = null;
    });
    try {
      final saved = await repository.savePolicy(
          requestId: _request!,
          baseRevision: baseline.revision,
          policy: policy);
      if (!_accept(generation, repository)) return;
      final readback = await repository.loadPolicy();
      if (!_accept(generation, repository)) return;
      if (readback.revision != saved.revision ||
          readback.revision <= baseline.revision ||
          jsonEncode(readback.toFields()) != jsonEncode(policy.toFields())) {
        throw const MiniGameRewardConflict();
      }
      setState(() {
        _apply(readback);
        _success = 'Settings saved.';
      });
    } on MiniGameRewardConflict {
      if (_accept(generation, repository)) {
        setState(() {
          _conflict = true;
          _error =
              'The policy changed. Reload policy to review the current values before saving again.';
        });
      }
    } on MiniGameRewardSessionChanged {
      if (mounted && generation == _generation) {
        setState(() => _invalidated = true);
      }
    } catch (_) {
      if (_accept(generation, repository)) {
        setState(() => _error =
            'Save not confirmed. Retry unchanged values, or reload the current policy.');
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _saving = false);
      }
    }
  }

  Widget _number({
    required String keyName,
    required String label,
    required String helper,
    required TextEditingController controller,
    required int maximum,
    String? invalid,
  }) =>
      Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Semantics(
                label: label,
                child: TextFormField(
                    key: Key(keyName),
                    controller: controller,
                    onChanged: (_) => setState(() => _success = null),
                    enabled: !_saving && !_conflict,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                        border: const OutlineInputBorder(),
                        helperText: helper,
                        helperMaxLines: 6,
                        errorMaxLines: 6),
                    validator: (value) {
                      final number = int.tryParse(value?.trim() ?? '');
                      return number == null || number < 0 || number > maximum
                          ? invalid ??
                              'Enter a whole number from 0 to $maximum.'
                          : null;
                    })),
          ]));

  Widget _gameSettings(String title, String prefix,
          TextEditingController points, TextEditingController limit) =>
      Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
              color: AppColors.surface,
              border: Border.all(color: AppColors.hairline),
              borderRadius: BorderRadius.circular(12)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            const Text('Reward for a completed eligible round',
                style: TextStyle(color: AppColors.inkSoft, fontSize: 13)),
            const SizedBox(height: 20),
            _number(
                keyName: '$prefix-points',
                label: 'Points per eligible round',
                helper:
                    'Fixed points per completed round, independent of score.',
                controller: points,
                maximum: 1000),
            _number(
                keyName: '$prefix-limit',
                label: 'Rewarded rounds per game type',
                helper:
                    'Per day: 1 allows rewards; 0 disables rewards for this game.',
                controller: limit,
                maximum: 1,
                invalid:
                    'Enter 0 or 1. Each game type can reward once per day.'),
          ]));

  @override
  Widget build(BuildContext context) {
    if (!_current) {
      return const Panel(
          child: Text(
              'This Admin session has ended. Reopen the policy with your current account.'));
    }
    return Panel(
        child: ExpansionTile(
      key: ObjectKey(widget.repository),
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(top: 20),
      initiallyExpanded: _expanded,
      title: const Text('Mini-game reward policy',
          style: TextStyle(fontWeight: FontWeight.w700)),
      subtitle: const Text('Points and daily limits',
          style: TextStyle(color: AppColors.inkSoft)),
      onExpansionChanged: (expanded) {
        setState(() => _expanded = expanded);
        if (expanded && _policy == null && !_loading) _load();
      },
      children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(_error!,
                    style: const TextStyle(color: AppColors.danger))),
          if (_success != null)
            Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(_success!,
                    style: const TextStyle(color: AppColors.success))),
          if (_policy != null) ...[
            Form(
                key: _form,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                              color: AppColors.surfaceAlt,
                              borderRadius: BorderRadius.circular(12)),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Shared daily limit',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium),
                                const SizedBox(height: 4),
                                const Text(
                                    'One points cap across both games. Resets each day at midnight, Malaysia time.',
                                    style: TextStyle(
                                        color: AppColors.inkSoft,
                                        fontSize: 13)),
                                const SizedBox(height: 16),
                                ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 440),
                                    child: _number(
                                        keyName: 'mini-game-cap',
                                        label: 'Shared daily point cap',
                                        helper:
                                            '0 disables mini-game rewards. Check-in and workout limits are separate.',
                                        controller: _cap,
                                        maximum: 10000)),
                              ])),
                      const SizedBox(height: 20),
                      LayoutBuilder(builder: (context, box) {
                        final width = box.maxWidth >= 900
                            ? (box.maxWidth - 16) / 2
                            : box.maxWidth;
                        return Wrap(spacing: 16, runSpacing: 16, children: [
                          SizedBox(
                              width: width,
                              child: _gameSettings('Move & Catch', 'mini-game',
                                  _points, _limit)),
                          SizedBox(
                              width: width,
                              child: _gameSettings(
                                  'Reach & Tap',
                                  'mini-game-reach',
                                  _reachPoints,
                                  _reachLimit)),
                        ]);
                      }),
                      const SizedBox(height: 20),
                      const Divider(height: 1, color: AppColors.hairline),
                      const SizedBox(height: 16),
                      Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 16,
                          runSpacing: 12,
                          children: [
                            Text(
                                _dirty
                                    ? 'Unsaved changes'
                                    : _policy!.revision == 0
                                        ? 'Default settings'
                                        : 'Saved settings',
                                style: const TextStyle(
                                    color: AppColors.inkSoft, fontSize: 13)),
                            Wrap(spacing: 12, runSpacing: 12, children: [
                              OutlinedButton.icon(
                                  onPressed: _saving || _loading ? null : _load,
                                  icon: const Icon(Icons.refresh_rounded),
                                  label: const Text('Reload policy')),
                              FilledButton.icon(
                                  onPressed: _saving || _loading || _conflict
                                      ? null
                                      : _save,
                                  icon: const Icon(Icons.save_outlined),
                                  label: const Text('Save settings')),
                            ]),
                          ]),
                    ])),
          ] else if (!_loading)
            Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Reload policy'))),
          if (_saving)
            const Padding(
                padding: EdgeInsets.only(top: 12),
                child:
                    LinearProgressIndicator(semanticsLabel: 'Saving settings')),
        ])
      ],
    ));
  }
}
