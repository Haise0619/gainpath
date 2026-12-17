import 'dart:math';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:gainpath_ui/gainpath_ui.dart';

typedef AdminAccountAccessRequest = Future<Map<String, dynamic>> Function(
    Map<String, Object?> input);

Future<bool> showAdminAccountAccess(BuildContext context,
    {required String targetId,
    required String targetRole,
    required String name,
    required AdminAccountAccessRequest request}) async {
  var changed = false;
  await showDialog<void>(
    context: context,
    builder: (_) => AdminAccountAccessDialog(
        targetId: targetId,
        targetRole: targetRole,
        name: name,
        request: request,
        onChanged: () => changed = true),
  );
  return changed;
}

class AdminAccountAccessDialog extends StatefulWidget {
  const AdminAccountAccessDialog({
    super.key,
    required this.targetId,
    required this.targetRole,
    required this.name,
    required this.request,
    this.onChanged,
  });

  final String targetId, targetRole, name;
  final AdminAccountAccessRequest request;
  final VoidCallback? onChanged;

  @override
  State<AdminAccountAccessDialog> createState() =>
      _AdminAccountAccessDialogState();
}

enum _Action {
  suspend('Suspend account', 'Confirm suspension',
      'This blocks sign-in and new bookings. Existing bookings and payments stay available for follow-up.'),
  restore('Restore account', 'Confirm restoration',
      'This allows the account holder to sign in again.'),
  requestDeletion('Request deletion', 'Submit request',
      'This records a request for Admin review. The account and its records stay available.'),
  approve('Approve request', 'Confirm approval',
      'This approves the request for privacy processing. It does not erase account records.'),
  reject('Reject request', 'Confirm rejection',
      'This records why the deletion request was rejected. Account access stays as it is.');

  const _Action(this.label, this.confirmLabel, this.description);
  final String label, confirmLabel, description;
  bool get destructive => this == suspend || this == approve;
}

class _AccountOverview {
  _AccountOverview(Map<String, dynamic> data)
      : status = data['status'] as String,
        revision = data['revision'] as int,
        pending = data['pendingAccess'] as String?,
        deletion = data['deletionStatus'] as String?,
        deletionReason = data['deletionRequestReason'] as String?,
        managed = data['managedSuspension'] == true,
        canReview = data['canReviewDeletion'] == true,
        openBookings = data['openBookings'] as int,
        upcomingBookings = data['upcomingBookings'] as int,
        paymentsToReview = data['paymentsToReview'] as int,
        limited = data['historyLimitReached'] == true {
    if (data['schemaVersion'] != 1 ||
        [revision, openBookings, upcomingBookings, paymentsToReview]
            .any((value) => value < 0) ||
        !const [null, 'suspend', 'restore'].contains(pending) ||
        !const [null, 'requested', 'approved', 'rejected'].contains(deletion)) {
      throw const FormatException('Account status could not be confirmed.');
    }
  }

  final String status;
  final int revision, openBookings, upcomingBookings, paymentsToReview;
  final String? pending, deletion, deletionReason;
  final bool managed, canReview, limited;

  String get label => switch (pending) {
        'suspend' => 'Suspension pending',
        'restore' => 'Restoration pending',
        _ => switch (status) {
            'active' => 'Active',
            'suspended' => 'Suspended',
            'inactive' => 'Inactive',
            'disabled' => 'Disabled',
            _ => 'Needs review',
          },
      };

  _Action? get accessAction => switch (pending) {
        'suspend' => _Action.suspend,
        'restore' => _Action.restore,
        _ => switch (status) {
            'active' => _Action.suspend,
            'suspended' when managed && deletion != 'approved' =>
              _Action.restore,
            _ => null,
          },
      };

  String get deletionLabel => switch (deletion) {
        'requested' => 'Deletion requested',
        'approved' => 'Approved for privacy processing',
        'rejected' => 'Deletion request rejected',
        _ => 'No deletion request',
      };

  String? get approvalBlocker {
    if (status != 'suspended' || !managed || pending != null) {
      return 'Suspend the account and confirm the suspension before approving deletion.';
    }
    if (openBookings > 0 || paymentsToReview > 0 || limited) {
      return 'Resolve open bookings and payments needing review before approving deletion.';
    }
    return null;
  }
}

class _AdminAccountAccessDialogState extends State<AdminAccountAccessDialog> {
  final _reason = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  _AccountOverview? _overview;
  _Action? _action;
  String? _error;
  bool _busy = false;
  Map<String, Object?>? _retry;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Map<String, Object?> get _base => {
        'schemaVersion': 1,
        'targetId': widget.targetId,
        'targetRole': widget.targetRole,
      };

  Future<void> _load() =>
      _send({..._base, 'action': 'accountAccessOverview'}, mutation: false);

  String _message(Object error) {
    if (error is FirebaseFunctionsException) {
      final serverText = error.message?.trim();
      if (serverText != null &&
          serverText.isNotEmpty &&
          const {
            'permission-denied',
            'unauthenticated',
            'not-found',
            'aborted',
            'failed-precondition',
            'deadline-exceeded',
            'unavailable',
            'resource-exhausted',
            'invalid-argument',
            'already-exists'
          }.contains(error.code)) {
        return serverText;
      }
    }
    return 'The account operation could not be confirmed. Refresh and try again.';
  }

  Future<void> _send(Map<String, Object?> input,
      {required bool mutation}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = _AccountOverview(await widget.request(input));
      if (!mounted) return;
      final previous = _overview;
      setState(() {
        _overview = result;
        _action = null;
        _retry = null;
        _reason.clear();
      });
      if (mutation ||
          (previous != null && previous.revision != result.revision)) {
        widget.onChanged?.call();
      }
    } catch (error) {
      if (!mounted) return;
      final code = error is FirebaseFunctionsException ? error.code : null;
      final sessionChanged =
          code == 'permission-denied' || code == 'unauthenticated';
      setState(() {
        _error = _message(error);
        _retry = mutation &&
                (code == null ||
                    const {'internal', 'unavailable', 'deadline-exceeded'}
                        .contains(code))
            ? input
            : null;
        if (!mutation ||
            sessionChanged ||
            code == 'aborted' ||
            code == 'not-found') {
          _overview = null;
          _action = null;
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _select(_Action? action) {
    setState(() {
      _action = action;
      _error = null;
      _retry = null;
      _reason.clear();
    });
  }

  Future<void> _confirm(_Action action, _AccountOverview overview) async {
    if (!_formKey.currentState!.validate()) return;
    if (_retry case final retry?) {
      await _send(retry, mutation: true);
      return;
    }
    await _send({
      ..._base,
      'action': switch (action) {
        _Action.suspend || _Action.restore => 'updateAccountAccess',
        _Action.requestDeletion => 'requestAccountDeletion',
        _Action.approve || _Action.reject => 'reviewAccountDeletion',
      },
      'expectedRevision': overview.revision,
      'reason': _reason.text.trim(),
      'requestId':
          '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(0x7fffffff)}',
      if (action == _Action.suspend || action == _Action.restore)
        'enabled': action == _Action.restore,
      if (action == _Action.approve || action == _Action.reject)
        'decision': action == _Action.approve ? 'approve' : 'reject',
    }, mutation: true);
  }

  Widget _impact(_AccountOverview overview) {
    return Wrap(spacing: 20, runSpacing: 12, children: [
      for (final (label, count) in [
        ('Open bookings', overview.openBookings),
        ('Upcoming bookings', overview.upcomingBookings),
        ('Payments needing review', overview.paymentsToReview),
      ])
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${overview.limited ? 'At least ' : ''}$count',
              style: Theme.of(context).textTheme.titleMedium),
          Text(label),
        ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final overview = _overview;
    final action = _action;
    final access = overview?.accessAction;
    return PopScope(
      canPop: !_busy,
      child: AdminDialog(
        width: 575,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Account management',
                  style: Theme.of(context).textTheme.titleLarge),
              Text(widget.name, style: Theme.of(context).textTheme.titleMedium),
              if (_busy) const LinearProgressIndicator(),
              if (overview != null) ...[
                const SizedBox(height: 14),
                Text(overview.label,
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                _impact(overview),
                if (overview.pending != null)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                        'The access change is pending. Refresh status or resume the same action.'),
                  ),
                const Divider(height: 28),
                Text(overview.deletionLabel,
                    style: Theme.of(context).textTheme.titleMedium),
                if (overview.deletionReason case final reason?)
                  Text('Request reason: $reason'),
                if ((overview.canReview ? overview.approvalBlocker : null)
                    case final String blocker)
                  Text(blocker),
              ],
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Semantics(
                      liveRegion: true,
                      child: Text(error,
                          style: const TextStyle(color: AppColors.danger))),
                ),
              if (overview != null && action != null) ...[
                const SizedBox(height: 12),
                Text(action.description),
                if (action == _Action.restore && widget.targetRole == 'coach')
                  const Text(
                      'Review and publish the Coach profile separately before accepting new bookings.'),
                const SizedBox(height: 8),
                Form(
                  key: _formKey,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  child: TextFormField(
                    controller: _reason,
                    enabled: !_busy && _retry == null,
                    maxLength: 300,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Reason'),
                    validator: (value) => (value?.trim().length ?? 0) < 5
                        ? 'Enter a reason of at least 5 characters.'
                        : null,
                  ),
                ),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  TextButton(
                      onPressed: _busy ? null : () => _select(null),
                      child: const Text('Cancel')),
                  FilledButton(
                    onPressed: _busy ? null : () => _confirm(action, overview),
                    style: action.destructive
                        ? FilledButton.styleFrom(
                            backgroundColor: AppColors.danger)
                        : null,
                    child: Text(_retry == null
                        ? action.confirmLabel
                        : 'Retry confirmation'),
                  ),
                ]),
              ] else if (overview != null) ...[
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  if (access != null)
                    OutlinedButton(
                      onPressed: _busy ? null : () => _select(access),
                      child: Text(overview.pending == null
                          ? access.label
                          : 'Resume ${overview.pending == 'suspend' ? 'suspension' : 'restoration'}'),
                    ),
                  if (overview.pending == null &&
                      (overview.deletion == null ||
                          overview.deletion == 'rejected'))
                    OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => _select(_Action.requestDeletion),
                        child: Text(_Action.requestDeletion.label)),
                  if (overview.pending == null && overview.canReview) ...[
                    OutlinedButton(
                        onPressed: _busy || overview.approvalBlocker != null
                            ? null
                            : () => _select(_Action.approve),
                        child: Text(_Action.approve.label)),
                    OutlinedButton(
                        onPressed: _busy ? null : () => _select(_Action.reject),
                        child: Text(_Action.reject.label)),
                  ],
                ]),
              ],
              const SizedBox(height: 12),
              Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton(
                        onPressed: _busy ? null : _load,
                        child: Text(overview == null && _error != null
                            ? 'Retry'
                            : 'Refresh status')),
                    TextButton(
                        onPressed: _busy ? null : () => Navigator.pop(context),
                        child: const Text('Close')),
                  ]),
            ],
          ),
        ),
      ),
    );
  }
}
