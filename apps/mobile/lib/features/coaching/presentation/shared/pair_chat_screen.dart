import 'pair_chat_photo_camera.dart';
import 'dart:io';
import 'pair_chat_media_preview.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_domain/gainpath_domain.dart' show BookingException;
import 'package:gainpath_ui/gainpath_ui.dart';
import 'member_coach_presentation.dart';
import 'pair_chat_attachment.dart';
import 'unread_chat_icon.dart';
import '../../application/pair_chat_media_upload.dart';

String _date(DateTime d) {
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
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

String _clock(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// A conversation belongs to the relationship; bookings only grant access and
/// provide session context. The server remains authoritative for sending.
class PairChatScreen extends StatefulWidget {
  const PairChatScreen(
      {super.key,
      required this.repository,
      required this.isCurrent,
      required this.ownRole,
      this.bookingId,
      this.peerId,
      this.initialName,
      this.onBookAgain,
      this.pickAttachment,
      this.capturePhoto});
  final Future<PairChatMediaSelection?> Function(bool video)? pickAttachment;
  final Future<PairChatMediaSelection?> Function()? capturePhoto;
  final PairConversationRepository repository;
  final bool Function() isCurrent;
  final String ownRole;
  final String? bookingId, peerId, initialName;
  final void Function(String peerId)? onBookAgain;
  @override
  State<PairChatScreen> createState() => _PairChatScreenState();
}

class _PairChatScreenState extends State<PairChatScreen>
    with WidgetsBindingObserver {
  final _text = TextEditingController(), _scroll = ScrollController();
  final _messages = <String, PairChatMessage>{};
  PairChatPage? _page;
  Timer? _timer;
  bool _loading = false,
      _sending = false,
      _older = false,
      _leaving = false,
      _newMessages = false;
  bool _foreground = true;
  String? _error, _before, _request, _pending;
  String? _mediaCaption;
  final _localPreviews = <String, String>{};
  final _cameraOwnedPaths = <String>{};
  void _clearCameraFiles() {
    for (final path in _cameraOwnedPaths) {
      unawaited(File(path).delete().catchError((_) => File(path)));
    }
    _cameraOwnedPaths.clear();
  }

  int _generation = 0, _accepted = 0;
  PairChatMediaCache? _mediaCache;
  PairChatMediaCache? get _sharedMediaCache {
    final repository = _mediaRepository;
    if (repository == null) return null;
    return _mediaCache ??=
        PairChatMediaCache(repository: repository, isCurrent: () => _current);
  }

  PairChatMediaSelection? _attachment;
  PairChatMediaUpload? _mediaUpload;
  double _mediaProgress = 0;
  String _mediaPhase = '';
  int _mediaOperation = 0;
  PairChatMediaRepository? get _mediaRepository =>
      widget.repository is PairChatMediaRepository
          ? widget.repository as PairChatMediaRepository
          : null;
  bool get _current => mounted && widget.isCurrent();
  bool get _nearBottom =>
      !_scroll.hasClients || _scroll.position.extentAfter < 100;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_foreground &&
          _current &&
          !_sending &&
          (ModalRoute.of(context)?.isCurrent ?? true)) {
        _load();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && _current) _load();
  }

  @override
  void didChangeMetrics() {
    if (_nearBottom) _jump();
  }

  void _accept(PairChatPage page, int generation, {bool older = false}) {
    final wasEmpty = _page == null, bottom = _nearBottom;
    final oldIds = _messages.keys.toSet();
    for (final message in page.messages) {
      _messages[message.id] = message;
    }
    if (generation >= _accepted) {
      _page = page;
      _accepted = generation;
    }
    // A latest-page poll must not reopen exhausted history. A completely
    // disjoint latest page can indicate a gap after returning from offline.
    if (older ||
        wasEmpty ||
        (page.nextBefore != null &&
            page.messages.isNotEmpty &&
            page.messages.every((m) => !oldIds.contains(m.id)))) {
      _before = page.nextBefore;
    }
    if (!older &&
        !wasEmpty &&
        !bottom &&
        page.messages.any((m) => !oldIds.contains(m.id))) {
      _newMessages = true;
    }
    if (!older && (wasEmpty || bottom)) _jump();
  }

  Future<void> _load({bool older = false}) async {
    if (!_current || _loading || _older) return;
    final generation = ++_generation;
    final extent = _scroll.hasClients ? _scroll.position.maxScrollExtent : 0.0;
    final offset = _scroll.hasClients ? _scroll.offset : 0.0;
    setState(() {
      if (older) {
        _older = true;
      } else {
        _loading = true;
      }
    });
    try {
      final markRead = !older && _nearBottom;
      final page = await widget.repository.loadConversation(
          bookingId: _page == null ? widget.bookingId : null,
          peerId: _page?.peerId ??
              (widget.bookingId == null ? widget.peerId : null),
          before: older ? _before : null,
          markRead: markRead);
      if (!_current) return;
      if (markRead) ChatUnreadUpdates.refresh();
      setState(() {
        _accept(page, generation, older: older);
        if (_request == null && _mediaUpload?.hasPending != true) _error = null;
      });
      if (older) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_current && _scroll.hasClients) {
            _scroll.jumpTo((offset + _scroll.position.maxScrollExtent - extent)
                .clamp(0, _scroll.position.maxScrollExtent));
          }
        });
      }
    } catch (error) {
      if (_current) {
        setState(() {
          if (error is BookingException && error.code == 'permission-denied') {
            _messages.clear();
            _page = null;
          }
          _error = _page == null
              ? 'Conversation unavailable. Confirm a session or refresh to retry.'
              : 'Could not refresh messages. Your conversation is retained.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          if (older) {
            _older = false;
          } else {
            _loading = false;
          }
        });
      }
    }
  }

  Future<void> _send() async {
    if (_attachment != null) {
      await _sendAttachment();
      return;
    }
    if (!_current ||
        _sending ||
        _page == null ||
        (_pending == null && !_page!.canSend)) {
      return;
    }
    final text = _pending ?? _text.text.trim();
    if (text.isEmpty || text.length > 500) return;
    final generation = ++_generation;
    _request ??= 'pair_${DateTime.now().microsecondsSinceEpoch}';
    _pending = text;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final page = await widget.repository.sendConversation(
          peerId: _page!.peerId, requestId: _request!, text: text);
      if (!_current) return;
      setState(() {
        _accept(page, generation);
        _text.clear();
        _request = null;
        _pending = null;
        _newMessages = false;
      });
      _jump();
    } catch (error) {
      if (!_current) return;
      final definite = error is BookingException &&
          [
            'failed-precondition',
            'permission-denied',
            'invalid-argument',
            'already-exists'
          ].contains(error.code);
      setState(() {
        _error = definite
            ? 'This message was not accepted. Your text is retained; refresh the conversation status.'
            : 'Send not confirmed. Retry safely sends the same message.';
        if (definite) {
          _request = null;
          _pending = null;
        }
        if (error is BookingException && error.code == 'permission-denied') {
          _messages.clear();
          _page = null;
        }
      });
      if (definite && _page != null) await _load();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _chooseAttachment() async {
    if (!_current ||
        _sending ||
        _request != null ||
        _mediaUpload?.hasPending == true ||
        _page?.canSend != true) {
      return;
    }
    final source = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (c) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                  leading: const Icon(Icons.camera_alt_outlined),
                  title: const Text('Camera'),
                  onTap: () => Navigator.pop(c, 'camera')),
              ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text('Gallery'),
                  subtitle: const Text('Photo · JPEG, PNG or WebP'),
                  onTap: () => Navigator.pop(c, 'gallery')),
              ListTile(
                  leading: const Icon(Icons.video_library_outlined),
                  title: const Text('Video'),
                  subtitle: const Text('MP4 · up to 60 seconds'),
                  onTap: () => Navigator.pop(c, 'video')),
            ])));
    if (source == null || !_current) return;
    try {
      var draftCaption = _text.text;
      while (_current) {
        final file = source == 'camera'
            ? await (widget.capturePhoto?.call() ??
                capturePairChatPhoto(context, isCurrent: () => _current))
            : await (widget.pickAttachment ??
                pickPairChatAttachment)(source == 'video');
        if (!_current || file == null) return;
        file.validate();
        if (source == 'camera' && widget.capturePhoto == null)
          _cameraOwnedPaths.add(file.path);
        final result = await Navigator.of(context).push<PairChatPreviewResult>(
            MaterialPageRoute(
                builder: (_) => PairChatMediaPreview(
                    file: file,
                    recipient: _page?.peerName ?? 'Coach',
                    caption: draftCaption,
                    isCurrent: () => _current)));
        if (!_current || result == null) {
          if (source == 'camera' && widget.capturePhoto == null) {
            await File(file.path).delete().catchError((_) => File(file.path));
          }
          return;
        }
        if (result.reselect) {
          draftCaption = result.caption;
          if (source == 'camera' && widget.capturePhoto == null) {
            await File(file.path).delete().catchError((_) => File(file.path));
          }
          continue;
        }
        _mediaCaption = result.caption;
        _text.clear();
        setState(() {
          _attachment = file;
          _error = null;
        });
        _jump();
        await _sendAttachment();
        return;
      }
    } catch (_) {
      if (_current)
        setState(() => _error =
            'This photo could not be opened. Choose another JPEG, PNG or WebP.');
    }
  }

  Future<void> _sendAttachment() async {
    final repository = _mediaRepository, file = _attachment, page = _page;
    if (!_current ||
        _sending ||
        repository == null ||
        file == null ||
        page == null ||
        !page.canSend && _mediaUpload?.hasPending != true) {
      return;
    }
    if (_text.text.trim().length > 500) {
      setState(() => _error = 'Use a caption of at most 500 characters.');
      return;
    }
    final operation = ++_mediaOperation, generation = ++_generation;
    _mediaUpload ??=
        PairChatMediaUpload(repository: repository, isCurrent: () => _current);
    setState(() {
      _sending = true;
      _error = null;
      _mediaProgress = 0;
      _mediaPhase = 'preparing';
    });
    try {
      final sent = await _mediaUpload!.send(
          conversationId: page.conversationId,
          peerId: page.peerId,
          file: file,
          caption: _mediaCaption ?? _text.text.trim(),
          onProgress: (progress, phase) {
            if (_current && operation == _mediaOperation) {
              setState(() {
                _mediaProgress = progress;
                _mediaPhase = phase;
              });
            }
          });
      if (!_current || operation != _mediaOperation) return;
      setState(() {
        _accept(sent, generation);
        final id = _mediaUpload?.completedAttachmentId;
        if (id != null && !file.isVideo) _localPreviews[id] = file.path;
        _attachment = null;
        _mediaCaption = null;
        _error = null;
      });
      _jump();
    } catch (error) {
      if (_current && operation == _mediaOperation) {
        setState(() => _error = error is BookingException &&
                error.code == 'resource-exhausted'
            ? 'Attachment limit reached. Wait a few minutes and retry.'
            : error is BookingException && error.code == 'invalid-argument'
                ? 'This file was not accepted. Remove it and choose a valid photo or short MP4.'
                : _mediaPhase == 'checking'
                    ? 'Send not confirmed. Tap Retry safely.'
                    : 'Upload failed. Tap Retry.');
        await _load();
      }
    } finally {
      if (mounted && operation == _mediaOperation) {
        setState(() => _sending = false);
      }
    }
  }

  Widget _pendingAttachmentBubble() {
    final file = _attachment!;
    return Align(
        alignment: Alignment.centerRight,
        child: Container(
            width: 270,
            margin: const EdgeInsets.only(top: 12, bottom: 8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(18)),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (!file.isVideo)
                ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(File(file.path),
                        height: 190,
                        width: 254,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox(
                            height: 100,
                            child: Center(
                                child: Icon(Icons.photo_outlined, size: 48)))))
              else
                const SizedBox(
                    height: 100,
                    child: Center(
                        child: Icon(Icons.video_library_outlined, size: 48))),
              if ((_mediaCaption ?? '').isNotEmpty)
                Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(_mediaCaption!)),
              if (_sending) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(
                    value: _mediaPhase == 'uploading' ? _mediaProgress : null),
                Text(_mediaPhase == 'checking'
                    ? 'Sending…'
                    : _mediaPhase == 'uploading'
                        ? 'Uploading…'
                        : 'Preparing…')
              ],
              if (_error != null)
                Text(_error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                if (!_sending)
                  TextButton.icon(
                      onPressed: _sendAttachment,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry')),
                TextButton(
                    onPressed: _sending && _mediaPhase == 'checking'
                        ? null
                        : _removeAttachment,
                    child: Text(_sending ? 'Cancel' : 'Remove'))
              ]),
            ])));
  }

  Future<void> _removeAttachment() async {
    ++_mediaOperation;
    final pending = _mediaUpload?.hasPending == true;
    await _mediaUpload?.cancel();
    if (!_current) return;
    setState(() {
      _attachment = null;
      _sending = false;
      _error = pending
          ? 'Upload stopped. A message already saved will still appear in the conversation.'
          : null;
    });
    if (pending) await _load();
  }

  void _jump() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_current && _scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
      }
    });
  }

  @override
  void dispose() {
    _clearCameraFiles();
    ChatUnreadUpdates.refresh();
    _mediaUpload?.dispose();
    _mediaCache?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _leave(bool didPop) async {
    if (didPop || _sending) return;
    final leave = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
                title: const Text('Leave conversation?'),
                content: Text(_request == null &&
                        _mediaUpload?.hasPending != true
                    ? 'Your unsent text will be discarded.'
                    : 'The send outcome is unconfirmed. Leaving does not undo a message already saved.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('Stay')),
                  TextButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Leave'))
                ]));
    if (leave == true && mounted) {
      setState(() => _leaving = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.pop(context);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isCurrent()) {
      _mediaCache?.dispose();
      _mediaCache = null;
      _clearCameraFiles();
      return const Scaffold(
          body: Center(child: Text('Messages unavailable for this session.')));
    }
    final page = _page;
    final rows = _messages.values.toList()
      ..sort((a, b) => a.sentAtMillis.compareTo(b.sentAtMillis) != 0
          ? a.sentAtMillis.compareTo(b.sentAtMillis)
          : (a.orderKey ?? a.id).compareTo(b.orderKey ?? b.id));
    final canType = page?.canSend == true;
    final peerName = page?.peerName ??
        widget.initialName ??
        (widget.ownRole == 'member' ? 'Coach' : 'Member');
    final initials = peerName
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .take(2)
        .map((word) => word.characters.first.toUpperCase())
        .join();
    return PopScope(
        canPop: _leaving ||
            (!_sending &&
                _text.text.trim().isEmpty &&
                _request == null &&
                _attachment == null),
        onPopInvokedWithResult: (didPop, _) => _leave(didPop),
        child: Scaffold(
          appBar: AppBar(
              titleSpacing: 0,
              title: Row(children: [
                CircleAvatar(
                    radius: 19,
                    backgroundColor:
                        Theme.of(context).colorScheme.primaryContainer,
                    foregroundColor:
                        Theme.of(context).colorScheme.onPrimaryContainer,
                    child: Text(initials.isEmpty ? '?' : initials)),
                const SizedBox(width: 10),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(peerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium),
                      Text(widget.ownRole == 'member' ? 'Coach' : 'Member',
                          style: Theme.of(context).textTheme.bodySmall),
                    ])),
              ]),
              actions: [
                IconButton(
                    tooltip: 'Refresh conversation',
                    onPressed: _loading ? null : _load,
                    icon: const Icon(Icons.refresh))
              ]),
          body: Column(children: [
            if (page?.context != null) PairSessionCard(session: page!.context!),
            if ((_loading && page == null) || _sending)
              const LinearProgressIndicator(),
            if (_error != null && _attachment == null)
              Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Column(children: [
                    Text(_error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                    if (_request != null || _mediaUpload?.hasPending == true)
                      TextButton(
                          onPressed: _sending ? null : _send,
                          child: const Text('Retry'))
                    else
                      TextButton(
                          onPressed: _loading ? null : _load,
                          child: const Text('Refresh'))
                  ])),
            if (_before != null)
              TextButton(
                  onPressed: _older ? null : () => _load(older: true),
                  child: Text(_older
                      ? 'Loading earlier messages…'
                      : 'Load earlier messages')),
            Expanded(
                child: rows.isEmpty && _attachment == null
                    ? Center(
                        child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                                _loading
                                    ? 'Loading conversation…'
                                    : page == null
                                        ? 'Your conversation is unavailable.'
                                        : 'No messages yet. Discuss your session here.',
                                textAlign: TextAlign.center)))
                    : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: rows.length + (_attachment == null ? 0 : 1),
                        itemBuilder: (context, i) {
                          if (i == rows.length) {
                            return _pendingAttachmentBubble();
                          }
                          final message = rows[i],
                              date = DateTime.fromMillisecondsSinceEpoch(
                                  rows[i].sentAtMillis);
                          final previous = i == 0
                              ? null
                              : DateTime.fromMillisecondsSinceEpoch(
                                  rows[i - 1].sentAtMillis);
                          final divider = previous == null ||
                              (previous.year != date.year ||
                                  previous.month != date.month ||
                                  previous.day != date.day);
                          final own = message.senderRole == widget.ownRole;
                          final grouped = !divider &&
                              i > 0 &&
                              rows[i - 1].senderRole == message.senderRole &&
                              message.senderRole != 'system' &&
                              message.sentAtMillis - rows[i - 1].sentAtMillis <
                                  300000;
                          return Column(
                              crossAxisAlignment: own
                                  ? CrossAxisAlignment.end
                                  : CrossAxisAlignment.start,
                              children: [
                                SizedBox(height: grouped ? 3 : 10),
                                if (divider)
                                  Padding(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 12),
                                      child: Center(
                                          child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .surfaceContainerLow,
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          12)),
                                              child: Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                          horizontal: 12,
                                                          vertical: 4),
                                                  child: Text(_date(date),
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .labelSmall))))),
                                if (message.sourceBookingId != null)
                                  Padding(
                                      padding: const EdgeInsets.only(bottom: 4),
                                      child: Text(
                                          message.sourceBookingLabel == null
                                              ? 'Earlier booking conversation'
                                              : 'Session · ${message.sourceBookingLabel}',
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall)),
                                if (message.senderRole == 'system')
                                  Center(
                                      child: Container(
                                          key: ValueKey('system-${message.id}'),
                                          constraints: const BoxConstraints(
                                              maxWidth: 520),
                                          margin: const EdgeInsets.symmetric(
                                              vertical: 4),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 14, vertical: 10),
                                          decoration: BoxDecoration(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .surfaceContainerLow,
                                              borderRadius:
                                                  BorderRadius.circular(12)),
                                          child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                SelectableText(message.text,
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .bodySmall,
                                                    textAlign:
                                                        TextAlign.center),
                                                const SizedBox(height: 4),
                                                Text(_clock(date),
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .labelSmall),
                                              ])))
                                else
                                  Container(
                                      constraints: BoxConstraints(
                                          maxWidth:
                                              MediaQuery.sizeOf(context).width *
                                                  .8),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 14, vertical: 10),
                                      decoration: BoxDecoration(
                                          color: own
                                              ? Theme.of(context)
                                                  .colorScheme
                                                  .primary
                                              : Theme.of(context)
                                                  .colorScheme
                                                  .surfaceContainerLow,
                                          border: own
                                              ? null
                                              : Border.all(
                                                  color: AppColors.hairline),
                                          borderRadius:
                                              BorderRadius.circular(16)),
                                      child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            if (message.attachment != null &&
                                                _mediaRepository != null)
                                              PairChatAttachmentBubble(
                                                  attachment:
                                                      message.attachment!,
                                                  previewPath: _localPreviews[
                                                      message.attachment!.id],
                                                  repository: _mediaRepository!,
                                                  mediaCache: _sharedMediaCache,
                                                  isCurrent: () => _current,
                                                  own: own),
                                            if (message.attachment == null ||
                                                !['[Photo]', '[Video]']
                                                    .contains(message.text))
                                              SelectableText(message.text,
                                                  style: memberCoachTypography(
                                                          context)
                                                      .bodyMedium
                                                      ?.copyWith(
                                                          color: own
                                                              ? Theme.of(
                                                                      context)
                                                                  .colorScheme
                                                                  .onPrimary
                                                              : null)),
                                          ])),
                                if (message.senderRole != 'system')
                                  Padding(
                                      padding: const EdgeInsets.only(
                                          top: 3, bottom: 2),
                                      child: Text(_clock(date),
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall)),
                              ]);
                        })),
            if (_newMessages)
              TextButton.icon(
                  onPressed: () {
                    setState(() => _newMessages = false);
                    _jump();
                  },
                  icon: const Icon(Icons.arrow_downward),
                  label: const Text('New messages')),
            if (page != null && !canType)
              SafeArea(
                  top: false,
                  child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(page.reason, textAlign: TextAlign.center),
                        if (widget.ownRole == 'member' &&
                            widget.onBookAgain != null)
                          Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: FilledButton(
                                  onPressed: () =>
                                      widget.onBookAgain!(page.peerId),
                                  child: const Text('Book another session')))
                      ]))),
            if (canType)
              SafeArea(
                  top: false,
                  child: Container(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                      decoration: const BoxDecoration(
                          color: AppColors.surface,
                          border: Border(
                              top: BorderSide(color: AppColors.hairline))),
                      child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            if (page?.mediaSupported == true &&
                                _mediaRepository != null)
                              IconButton(
                                  tooltip: 'Attach photo or video',
                                  onPressed: _sending ||
                                          _request != null ||
                                          _mediaUpload?.hasPending == true
                                      ? null
                                      : _chooseAttachment,
                                  icon: const Icon(
                                      Icons.add_photo_alternate_outlined)),
                            Expanded(
                                child: TextField(
                                    controller: _text,
                                    enabled: !_sending &&
                                        _request == null &&
                                        _mediaUpload?.hasPending != true,
                                    onChanged: (_) => setState(() {}),
                                    minLines: 1,
                                    maxLines: 4,
                                    maxLength: 500,
                                    textInputAction: TextInputAction.newline,
                                    decoration: InputDecoration(
                                        hintText: _attachment == null
                                            ? 'Message…'
                                            : 'Add caption (optional)…',
                                        counterText: '',
                                        filled: true,
                                        fillColor: Theme.of(context)
                                            .colorScheme
                                            .surfaceContainerLow,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                                horizontal: 16, vertical: 10),
                                        border: OutlineInputBorder(
                                            borderRadius:
                                                BorderRadius.circular(24),
                                            borderSide: BorderSide.none)),
                                    buildCounter: (_,
                                            {required currentLength,
                                            required isFocused,
                                            maxLength}) =>
                                        currentLength < 450
                                            ? null
                                            : Text('$currentLength / 500'))),
                            const SizedBox(width: 8),
                            IconButton.filled(
                                tooltip: 'Send message',
                                onPressed: _sending ||
                                        _request != null ||
                                        (_text.text.trim().isEmpty &&
                                            _attachment == null)
                                    ? null
                                    : _send,
                                icon: const Icon(Icons.arrow_upward_rounded))
                          ]))),
          ]),
        ));
  }
}

class PairSessionCard extends StatelessWidget {
  const PairSessionCard({super.key, required this.session});
  final PairSessionContext session;
  @override
  Widget build(BuildContext context) {
    final title = switch (session.kind) {
      'current' => 'Current session',
      'next' => 'Next session',
      _ => 'Recent session · Follow-up'
    };
    final date = session.dateLabel ??
        '${MaterialLocalizations.of(context).formatMediumDate(DateTime.fromMillisecondsSinceEpoch(session.startAtMillis, isUtc: true))} · ${_clock(DateTime.fromMillisecondsSinceEpoch(session.startAtMillis, isUtc: true))} UTC';
    return Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
        child: Material(
            color: Theme.of(context).colorScheme.primary.withValues(alpha: .07),
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => showModalBottomSheet<void>(
                    context: context,
                    showDragHandle: true,
                    isScrollControlled: true,
                    builder: (c) => SafeArea(
                        child: SingleChildScrollView(
                            child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text('Session details',
                                          style: memberCoachTypography(c)
                                              .titleLarge),
                                      const SizedBox(height: 16),
                                      Text(date),
                                      const SizedBox(height: 8),
                                      Text(
                                          '1-on-1 Consultation · ${session.durationMinutes} min'),
                                      const SizedBox(height: 8),
                                      Text('Timezone: ${session.timeZone}'),
                                      if (session.followUpLabel != null)
                                        Padding(
                                            padding:
                                                const EdgeInsets.only(top: 8),
                                            child: Text(
                                                'Follow-up until ${session.followUpLabel}')),
                                      const SizedBox(height: 16),
                                      TextButton(
                                          onPressed: () => Navigator.pop(c),
                                          child: const Text(
                                              'Back to conversation'))
                                    ]))))),
                child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Row(children: [
                      Icon(
                          session.kind == 'follow_up'
                              ? Icons.chat_bubble_outline
                              : Icons.event_outlined,
                          color: Theme.of(context).colorScheme.primary),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(title,
                                style:
                                    memberCoachTypography(context).labelLarge),
                            Text(date,
                                style: memberCoachTypography(context)
                                    .bodySmall
                                    ?.copyWith(color: AppColors.inkSoft)),
                            if (session.followUpLabel != null)
                              Text('Until ${session.followUpLabel}',
                                  style: memberCoachTypography(context)
                                      .bodySmall
                                      ?.copyWith(color: AppColors.inkSoft))
                          ])),
                      const SizedBox(width: 8),
                      const Icon(Icons.chevron_right)
                    ])))));
  }
}

class PairChatInboxScreen extends StatefulWidget {
  const PairChatInboxScreen(
      {super.key,
      required this.repository,
      required this.isCurrent,
      required this.ownRole,
      this.onBookAgain});
  final PairConversationRepository repository;
  final bool Function() isCurrent;
  final String ownRole;
  final void Function(String)? onBookAgain;
  @override
  State<PairChatInboxScreen> createState() => _PairChatInboxScreenState();
}

class _PairChatInboxScreenState extends State<PairChatInboxScreen> {
  final _rows = <String, PairChatSummary>{};
  bool _busy = false;
  String? _cursor, _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool more = false}) async {
    if (_busy || !widget.isCurrent()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final page =
          await widget.repository.loadInbox(cursor: more ? _cursor : null);
      if (!mounted || !widget.isCurrent()) return;
      setState(() {
        if (!more) _rows.clear();
        for (final row in page.conversations) {
          _rows[row.peerId] = row;
        }
        _cursor = page.nextCursor;
      });
    } catch (_) {
      if (mounted && widget.isCurrent()) {
        setState(
            () => _error = 'Could not load conversations. Refresh to retry.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isCurrent()) {
      return const Scaffold(
          body: Center(child: Text('Messages unavailable for this session.')));
    }
    final rows = _rows.values.toList()
      ..sort(
          (a, b) => (b.updatedAtMillis ?? 0).compareTo(a.updatedAtMillis ?? 0));
    return Scaffold(
        appBar: AppBar(title: const Text('Messages'), actions: [
          IconButton(
              tooltip: 'Refresh conversations',
              onPressed: _busy ? null : _load,
              icon: const Icon(Icons.refresh))
        ]),
        body: Column(children: [
          if (_busy) const LinearProgressIndicator(),
          Expanded(
              child: ListView(padding: const EdgeInsets.all(16), children: [
            Text('One conversation for all your sessions',
                style: memberCoachTypography(context)
                    .bodySmall
                    ?.copyWith(color: AppColors.inkSoft)),
            const SizedBox(height: 16),
            if (_error != null) Text(_error!),
            if (!_busy && rows.isEmpty && _error == null)
              const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                      'No conversations yet. A confirmed session opens a conversation.',
                      textAlign: TextAlign.center)),
            for (final row in rows)
              Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Panel(
                      onTap: () async {
                        await Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                                builder: (_) => PairChatScreen(
                                    repository: widget.repository,
                                    isCurrent: widget.isCurrent,
                                    ownRole: widget.ownRole,
                                    peerId: row.peerId,
                                    initialName: row.name,
                                    onBookAgain: widget.onBookAgain)));
                        if (mounted) _load();
                      },
                      child: Row(children: [
                        CircleAvatar(
                            child: Text(row.name.isEmpty
                                ? '?'
                                : row.name.characters.first)),
                        const SizedBox(width: 12),
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              Text(row.name,
                                  style: memberCoachTypography(context)
                                      .titleMedium),
                              const SizedBox(height: 4),
                              Text(
                                  row.preview ??
                                      'View your session conversation',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis)
                            ])),
                        if (row.unreadCount > 0)
                          Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: Semantics(
                                  label: '${row.unreadCount} unread messages',
                                  child:
                                      Badge(label: Text('${row.unreadCount}'))))
                        else
                          const Icon(Icons.chevron_right)
                      ]))),
            if (_cursor != null)
              TextButton(
                  onPressed: _busy ? null : () => _load(more: true),
                  child: const Text('Load more conversations'))
          ]))
        ]));
  }
}
