import 'dart:io';
import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:gainpath_domain/coaching.dart';

Future<PairChatMediaSelection?> capturePairChatPhoto(BuildContext context,
        {required bool Function() isCurrent}) =>
    Navigator.of(context).push<PairChatMediaSelection>(MaterialPageRoute(
        builder: (_) => PairChatPhotoCamera(isCurrent: isCurrent)));

class PairChatPhotoCamera extends StatefulWidget {
  const PairChatPhotoCamera(
      {super.key,
      required this.isCurrent,
      this.loadCameras = availableCameras,
      this.createController});
  final bool Function() isCurrent;
  final Future<List<CameraDescription>> Function() loadCameras;
  final CameraController Function(CameraDescription)? createController;
  @override
  State<PairChatPhotoCamera> createState() => _PairChatPhotoCameraState();
}

class _PairChatPhotoCameraState extends State<PairChatPhotoCamera>
    with WidgetsBindingObserver {
  CameraController? _camera;
  Timer? _sessionTimer;
  String? _error;
  bool _opening = false, _capturing = false, _foreground = true;
  int _generation = 0;
  bool get _current => mounted && widget.isCurrent();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sessionTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted && !widget.isCurrent()) {
        _release();
        final route = ModalRoute.of(context);
        if (route != null && route.isActive)
          Navigator.of(context).removeRoute(route);
      }
    });
    _open();
  }

  Future<void> _release() async {
    ++_generation;
    final camera = _camera;
    _camera = null;
    await camera?.dispose();
  }

  Future<void> _open() async {
    if (!_current || !_foreground || _opening || _camera != null) return;
    _opening = true;
    final generation = ++_generation;
    CameraController? camera;
    if (mounted) setState(() => _error = null);
    try {
      final cameras = await widget.loadCameras();
      if (!_current || !_foreground || generation != _generation) return;
      if (cameras.isEmpty) throw StateError('No camera');
      final selected = cameras.firstWhere(
          (c) => c.lensDirection == CameraLensDirection.back,
          orElse: () => cameras.first);
      camera = widget.createController?.call(selected) ??
          CameraController(selected, ResolutionPreset.medium,
              enableAudio: false);
      await camera.initialize();
      if (!_current || !_foreground || generation != _generation) {
        await camera.dispose();
        return;
      }
      setState(() => _camera = camera);
    } catch (_) {
      await camera?.dispose();
      if (_current && generation == _generation) {
        setState(() => _error =
            'Camera unavailable. Check camera permission or choose a photo from Gallery.');
      }
    } finally {
      _opening = false;
      if (mounted &&
          _current &&
          _foreground &&
          _camera == null &&
          generation != _generation) unawaited(_open());
    }
  }

  Future<void> _capture() async {
    final camera = _camera;
    if (!_current || _capturing || camera == null) return;
    final generation = _generation;
    setState(() => _capturing = true);
    try {
      final photo = await camera.takePicture();
      if (!_current || generation != _generation) {
        await File(photo.path).delete().catchError((_) => File(photo.path));
        return;
      }
      final selection = PairChatMediaSelection(
          path: photo.path,
          name: photo.name,
          mimeType: 'image/jpeg',
          byteLength: await photo.length());
      selection.validate();
      if (!_current || generation != _generation) return;
      Navigator.of(context).pop(selection);
    } catch (_) {
      if (_current)
        setState(() =>
            _error = 'Photo could not be taken. Retry or choose Gallery.');
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      unawaited(_open());
    } else {
      unawaited(_release());
    }
  }

  @override
  void dispose() {
    _sessionTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_release());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
            title: const Text('Take a photo'),
            backgroundColor: Colors.black,
            foregroundColor: Colors.white),
        body: SafeArea(
            child: Column(children: [
          Expanded(
              child: Center(
                  child: _error != null
                      ? Padding(
                          padding: const EdgeInsets.all(24),
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                            Text(_error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white)),
                            const SizedBox(height: 12),
                            FilledButton(
                                onPressed: () async {
                                  await _release();
                                  await _open();
                                },
                                child: const Text('Retry camera')),
                            TextButton(
                                onPressed: () => Navigator.maybePop(context),
                                child: const Text('Back to attachments')),
                          ]))
                      : _camera == null
                          ? const CircularProgressIndicator()
                          : CameraPreview(_camera!))),
          Padding(
              padding: const EdgeInsets.all(24),
              child: IconButton.filled(
                  tooltip: 'Take photo',
                  onPressed: _camera == null || _capturing ? null : _capture,
                  iconSize: 36,
                  padding: const EdgeInsets.all(18),
                  icon: _capturing
                      ? const SizedBox(
                          width: 36,
                          height: 36,
                          child: CircularProgressIndicator())
                      : const Icon(Icons.camera_alt_outlined))),
        ])),
      );
}
