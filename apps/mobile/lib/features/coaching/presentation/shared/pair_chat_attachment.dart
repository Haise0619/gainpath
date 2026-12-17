import 'dart:async';
import 'dart:io';
import 'pair_chat_media_cache.dart';
export 'pair_chat_media_cache.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:video_player/video_player.dart';

String chatMediaSize(int bytes) => bytes < 1024 * 1024
    ? '${(bytes / 1024).ceil()} KB'
    : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
Future<PairChatMediaSelection?> pickPairChatAttachment(bool video) async {
  final selected = await openFile(acceptedTypeGroups: [
    XTypeGroup(
        label: video ? 'MP4 video' : 'Photo',
        extensions: video ? ['mp4'] : ['jpg', 'jpeg', 'png', 'webp'],
        mimeTypes:
            video ? ['video/mp4'] : ['image/jpeg', 'image/png', 'image/webp'])
  ]);
  if (selected == null) return null;
  final ext = selected.name.split('.').last.toLowerCase();
  final mime = video
      ? 'video/mp4'
      : switch (ext) {
          'jpg' || 'jpeg' => 'image/jpeg',
          'png' => 'image/png',
          'webp' => 'image/webp',
          _ => selected.mimeType ?? ''
        };
  final file = PairChatMediaSelection(
      path: selected.path,
      name: selected.name,
      mimeType: mime,
      byteLength: await selected.length());
  file.validate();
  return file;
}

class PairChatAttachmentBubble extends StatelessWidget {
  const PairChatAttachmentBubble(
      {super.key,
      required this.attachment,
      required this.repository,
      required this.isCurrent,
      required this.own,
      this.previewPath,
      this.mediaCache});
  final PairChatAttachment attachment;
  final PairChatMediaRepository repository;
  final bool Function() isCurrent;
  final bool own;
  final String? previewPath;
  final PairChatMediaCache? mediaCache;
  @override
  Widget build(BuildContext context) {
    final a = attachment,
        video = a.kind == 'video',
        color = own
            ? Theme.of(context).colorScheme.onPrimary
            : Theme.of(context).colorScheme.primary;
    if (!video) {
      return _InlinePhoto(
          attachment: a,
          repository: repository,
          isCurrent: isCurrent,
          mediaCache: mediaCache,
          previewPath: previewPath);
    }
    return Semantics(
        label:
            '${video ? 'Video' : 'Photo'} attachment, ${chatMediaSize(a.byteLength)}',
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!video && previewPath != null)
                ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(File(previewPath!),
                        width: 240,
                        height: 180,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            const Icon(Icons.photo_outlined)))
              else
                Icon(
                    video ? Icons.video_library_outlined : Icons.photo_outlined,
                    color: color,
                    size: 32),
              const SizedBox(height: 6),
              Text(
                  '${video ? 'Video' : 'Photo'} · ${chatMediaSize(a.byteLength)}${video ? ' · ${((a.durationMillis ?? 0) / 1000).ceil()}s' : ''}',
                  style: TextStyle(color: color)),
              TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: color),
                  icon: Icon(video
                      ? Icons.play_arrow_rounded
                      : Icons.open_in_full_rounded),
                  label: Text(video ? 'Play video' : 'View photo'),
                  onPressed: () {
                    if (isCurrent()) {
                      Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => PairChatAttachmentView(
                              attachment: a,
                              repository: repository,
                              isCurrent: isCurrent)));
                    }
                  }),
            ]));
  }
}

class PairChatAttachmentView extends StatefulWidget {
  const PairChatAttachmentView(
      {super.key,
      required this.attachment,
      required this.repository,
      required this.isCurrent,
      this.mediaCache});
  final PairChatAttachment attachment;
  final PairChatMediaRepository repository;
  final bool Function() isCurrent;
  final PairChatMediaCache? mediaCache;
  @override
  State<PairChatAttachmentView> createState() => _PairChatAttachmentViewState();
}

class _PairChatAttachmentViewState extends State<PairChatAttachmentView>
    with WidgetsBindingObserver {
  PairChatMediaTransfer<PairChatLocalMedia>? _transfer;
  PairChatLocalMedia? _local;
  VideoPlayerController? _video;
  Timer? _timer;
  int _attempt = 0;
  double _progress = 0;
  bool _loading = true, _failed = false;
  bool get _current => mounted && widget.isCurrent();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted && !widget.isCurrent()) {
        final route = ModalRoute.of(context);
        if (route != null && route.isActive) {
          Navigator.of(context).removeRoute(route);
        }
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(_video?.pause());
  }

  Future<void> _load() async {
    final attempt = ++_attempt;
    if (!_current) return;
    setState(() {
      _loading = true;
      _failed = false;
      _progress = 0;
    });
    final oldVideo = _video, oldLocal = _local;
    _video = null;
    _local = null;
    await oldVideo?.dispose();
    await _transfer?.cancel().catchError((_) {});
    if (oldLocal != null) {
      if (widget.mediaCache == null) {
        await FileImage(File(oldLocal.path)).evict();
      }
      await oldLocal.dispose();
    }
    if (!_current || attempt != _attempt) return;
    PairChatLocalMedia? local;
    VideoPlayerController? video;
    try {
      void progress(double value) {
        if (_current && attempt == _attempt) {
          setState(() => _progress = value.clamp(0, 1));
        }
      }

      if (widget.mediaCache != null && widget.attachment.kind != 'video') {
        local = await widget.mediaCache!
            .acquire(widget.attachment, onProgress: progress);
      } else {
        _transfer =
            widget.repository.downloadMedia(widget.attachment, progress);
        local = await _transfer!.done;
      }
      if (!_current || attempt != _attempt) {
        await local.dispose();
        return;
      }
      if (widget.attachment.kind == 'video') {
        video = VideoPlayerController.file(File(local.path));
        await video.initialize();
        if (!_current || attempt != _attempt) {
          await video.dispose();
          await local.dispose();
          return;
        }
        video.addListener(() {
          if (_current &&
              attempt == _attempt &&
              _video?.value.hasError == true &&
              !_failed) {
            setState(() => _failed = true);
          }
        });
      }
      setState(() {
        _local = local;
        _video = video;
        _loading = false;
      });
    } catch (_) {
      await video?.dispose();
      await local?.dispose();
      if (_current && attempt == _attempt) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  @override
  void dispose() {
    ++_attempt;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_transfer?.cancel().catchError((_) {}));
    final local = _local, video = _video;
    unawaited(() async {
      await video?.dispose();
      if (local != null) {
        if (widget.mediaCache == null) {
          await FileImage(File(local.path)).evict();
        }
        await local.dispose();
      }
    }()
        .catchError((_) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(
          title: Text(widget.attachment.kind == 'video'
              ? 'Private video'
              : 'Private photo')),
      body: !widget.isCurrent()
          ? const SizedBox()
          : _loading
              ? Center(
                  child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        LinearProgressIndicator(
                            value: _progress > 0 ? _progress : null),
                        const SizedBox(height: 16),
                        Text(
                            'Downloading privately · ${(_progress * 100).round()}%'),
                      ])))
              : _failed
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                              'Attachment unavailable. Check your connection and conversation access.',
                              textAlign: TextAlign.center)),
                      FilledButton(
                          onPressed: _load,
                          child: const Text('Retry download')),
                    ]))
                  : _video != null
                      ? Column(children: [
                          Expanded(
                              child: Center(
                                  child: AspectRatio(
                                      aspectRatio: _video!.value.aspectRatio,
                                      child: VideoPlayer(_video!)))),
                          VideoProgressIndicator(_video!,
                              allowScrubbing: true,
                              padding: const EdgeInsets.all(16)),
                          IconButton.filled(
                              tooltip: _video!.value.isPlaying
                                  ? 'Pause video'
                                  : 'Play video',
                              icon: Icon(_video!.value.isPlaying
                                  ? Icons.pause
                                  : Icons.play_arrow),
                              onPressed: () async {
                                if (!widget.isCurrent()) return;
                                _video!.value.isPlaying
                                    ? await _video!.pause()
                                    : await _video!.play();
                                if (mounted) setState(() {});
                              }),
                        ])
                      : Center(
                          child: InteractiveViewer(
                              minScale: 1,
                              maxScale: 4,
                              child: Image.file(File(_local!.path),
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, __, ___) => const Padding(
                                      padding: EdgeInsets.all(24),
                                      child: Text(
                                          'This photo could not be displayed.'))))));
}

class _InlinePhoto extends StatefulWidget {
  const _InlinePhoto(
      {required this.attachment,
      required this.repository,
      required this.isCurrent,
      this.mediaCache,
      this.previewPath});
  final PairChatAttachment attachment;
  final PairChatMediaRepository repository;
  final bool Function() isCurrent;
  final PairChatMediaCache? mediaCache;
  final String? previewPath;
  @override
  State<_InlinePhoto> createState() => _InlinePhotoState();
}

class _InlinePhotoState extends State<_InlinePhoto> {
  late PairChatMediaCache _cache;
  PairChatLocalMedia? _local;
  bool _failed = false;
  int _attempt = 0;
  @override
  void initState() {
    super.initState();
    _cache = widget.mediaCache ??
        PairChatMediaCache(
            repository: widget.repository, isCurrent: widget.isCurrent);
    _load();
  }

  @override
  void didUpdateWidget(covariant _InlinePhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.attachment.storagePath != widget.attachment.storagePath ||
        oldWidget.mediaCache != widget.mediaCache ||
        oldWidget.repository != widget.repository) {
      ++_attempt;
      unawaited(_local?.dispose());
      if (oldWidget.mediaCache == null) unawaited(_cache.dispose());
      _local = null;
      _cache = widget.mediaCache ??
          PairChatMediaCache(
              repository: widget.repository, isCurrent: widget.isCurrent);
      _load();
    }
  }

  Future<void> _load() async {
    final attempt = ++_attempt;
    if (!widget.isCurrent()) return;
    setState(() => _failed = false);
    try {
      final local = await _cache.acquire(widget.attachment);
      if (!mounted || attempt != _attempt || !widget.isCurrent()) {
        await local.dispose();
        return;
      }
      setState(() => _local = local);
    } catch (_) {
      if (mounted && attempt == _attempt && widget.isCurrent()) {
        setState(() => _failed = true);
      }
    }
  }

  Future<void> _retry() async {
    final local = _local;
    setState(() {
      _local = null;
      _failed = false;
    });
    await local?.dispose();
    await _cache.evict(widget.attachment);
    if (mounted) await _load();
  }

  @override
  void dispose() {
    ++_attempt;
    unawaited(_local?.dispose());
    if (widget.mediaCache == null) unawaited(_cache.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isCurrent()) return const SizedBox.shrink();
    final a = widget.attachment;
    final ratio = a.width > 0 && a.height > 0 ? a.width / a.height : 1.0;
    final width = ratio >= 240 / 280 ? 240.0 : 280.0 * ratio;
    final height = width / ratio;
    final path = _local?.path ?? widget.previewPath;
    Widget failure() => Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.broken_image_outlined),
          const Text('Photo unavailable'),
          TextButton(onPressed: _retry, child: const Text('Retry photo')),
        ]));
    return Semantics(
        label: 'Photo attachment',
        button: path != null,
        child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
                width: width,
                height: height,
                child: Material(
                    color:
                        Theme.of(context).colorScheme.surfaceContainerHighest,
                    child: path != null
                        ? InkWell(
                            onTap: () {
                              if (!widget.isCurrent()) return;
                              Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                      builder: (_) => PairChatAttachmentView(
                                          attachment: a,
                                          repository: widget.repository,
                                          isCurrent: widget.isCurrent,
                                          mediaCache: _cache)));
                            },
                            child: Image.file(File(path),
                                fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => failure()))
                        : _failed
                            ? failure()
                            : const Center(
                                child: SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2)))))));
  }
}
