import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:gainpath_domain/coaching.dart';

class PairChatPreviewResult {
  const PairChatPreviewResult.send(this.caption) : reselect = false;
  const PairChatPreviewResult.reselect([this.caption = '']) : reselect = true;
  final String caption;
  final bool reselect;
}

class PairChatMediaPreview extends StatefulWidget {
  const PairChatMediaPreview(
      {super.key,
      required this.file,
      required this.recipient,
      this.caption = '',
      this.isCurrent});
  final PairChatMediaSelection file;
  final String recipient, caption;
  final bool Function()? isCurrent;
  @override
  State<PairChatMediaPreview> createState() => _PairChatMediaPreviewState();
}

class _PairChatMediaPreviewState extends State<PairChatMediaPreview> {
  late final text = TextEditingController(text: widget.caption);
  Timer? timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted && widget.isCurrent?.call() == false) {
        final route = ModalRoute.of(context);
        if (route != null && route.isActive)
          Navigator.of(context).removeRoute(route);
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text('Send to ${widget.recipient}')),
      bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextButton.icon(
                  onPressed: () => Navigator.pop(
                      context, PairChatPreviewResult.reselect(text.text)),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Choose another photo')))),
      body: SafeArea(
          child: Column(children: [
        Expanded(
            child: Center(
                child: widget.file.isVideo
                    ? const Icon(Icons.video_library_outlined,
                        color: Colors.white, size: 96)
                    : InteractiveViewer(
                        child: Image.file(File(widget.file.path),
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => const Icon(
                                Icons.broken_image_outlined,
                                color: Colors.white,
                                size: 64))))),
        Padding(
            padding: const EdgeInsets.all(16),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                  child: TextField(
                      controller: text,
                      maxLength: 500,
                      minLines: 1,
                      maxLines: 4,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                          hintText: 'Add a caption…',
                          hintStyle: const TextStyle(color: Colors.white70),
                          counterText: '',
                          filled: true,
                          fillColor: Colors.white12,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24))))),
              const SizedBox(width: 12),
              IconButton.filled(
                  tooltip: 'Send attachment',
                  onPressed: () => Navigator.pop(
                      context, PairChatPreviewResult.send(text.text.trim())),
                  icon: const Icon(Icons.send))
            ]))
      ])));
}
