import 'dart:async';
import 'package:flutter/material.dart';
import 'package:gainpath_domain/coaching.dart';

/// Refresh signal carries no account or conversation data.
class ChatUnreadUpdates {
  static final _events = StreamController<void>.broadcast();
  static void refresh() => _events.add(null);
}

class UnreadChatIcon extends StatefulWidget {
  const UnreadChatIcon(
      {super.key,
      required this.repository,
      required this.isCurrent,
      this.peerId,
      this.size = 24});
  final PairConversationRepository repository;
  final bool Function() isCurrent;
  final String? peerId;
  final double size;
  @override
  State<UnreadChatIcon> createState() => _UnreadChatIconState();
}

class _UnreadChatIconState extends State<UnreadChatIcon>
    with WidgetsBindingObserver {
  Timer? _timer;
  StreamSubscription<void>? _updates;
  int _count = 0, _generation = 0;
  bool _loading = false, _queued = false;
  bool get _current => mounted && widget.isCurrent();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _updates =
        ChatUnreadUpdates._events.stream.listen((_) => _refresh(force: true));
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => _refresh());
    _refresh(force: true);
  }

  @override
  void didUpdateWidget(UnreadChatIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository ||
        oldWidget.peerId != widget.peerId) {
      _generation++;
      _loading = false;
      _count = 0;
      _refresh(force: true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh(force: true);
  }

  Future<void> _refresh({bool force = false}) async {
    if (!_current) {
      if (mounted && _count != 0) setState(() => _count = 0);
      return;
    }
    if (_loading) {
      if (force) _queued = true;
      return;
    }
    if ((WidgetsBinding.instance.lifecycleState != null &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed))
      return;
    if (!force && ModalRoute.of(context)?.isCurrent == false) return;
    final generation = ++_generation;
    _loading = true;
    try {
      String? cursor;
      final seen = <String>{}, counts = <String, int>{};
      do {
        final page = await widget.repository.loadInbox(cursor: cursor);
        if (!_current || generation != _generation) return;
        for (final row in page.conversations) {
          if (widget.peerId == null || row.peerId == widget.peerId)
            counts[row.peerId] = row.unreadCount.clamp(0, 100);
        }
        cursor = page.nextCursor;
        if (cursor != null && !seen.add(cursor))
          throw StateError('Inbox cursor did not advance');
        if (widget.peerId != null && counts.containsKey(widget.peerId)) break;
        if (widget.peerId == null &&
            counts.values.fold(0, (a, b) => a + b) > 99) break;
      } while (cursor != null);
      final count = counts.values.fold(0, (a, b) => a + b);
      if (_current && generation == _generation) setState(() => _count = count);
    } catch (_) {
      // A failed refresh must not claim that previously unread messages were read.
    } finally {
      if (generation == _generation) {
        _loading = false;
        if (_queued) {
          _queued = false;
          scheduleMicrotask(() => _refresh(force: true));
        }
      }
    }
  }

  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    _updates?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.isCurrent() ? _count : 0;
    return Semantics(
        label: count > 0 ? '$count unread messages' : 'No unread messages',
        child: Badge(
            isLabelVisible: count > 0,
            backgroundColor: const Color(0xFFD92D20),
            textColor: Colors.white,
            label: Text(count > 99 ? '99+' : '$count'),
            child: Icon(Icons.chat_bubble_outline_rounded, size: widget.size)));
  }
}
