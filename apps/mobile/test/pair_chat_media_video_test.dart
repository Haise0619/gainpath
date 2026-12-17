import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_mobile/features/coaching/presentation/shared/pair_chat_attachment.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'pair_chat_media_upload_test.dart' show MediaRepo;
import 'video_tutorial_player_test.dart' show FixturePlatform;

class PortraitPlatform extends FixturePlatform {
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    scheduleMicrotask(() => events.add(VideoEvent(
        eventType: VideoEventType.initialized,
        duration: const Duration(seconds: 20),
        size: const Size(360, 640))));
    return events.stream;
  }
}

class DownloadRepo extends MediaRepo {
  int downloads = 0, cleanups = 0;
  @override
  PairChatMediaTransfer<PairChatLocalMedia> downloadMedia(
      PairChatAttachment attachment, void Function(double) progress) {
    downloads++;
    return PairChatMediaTransfer(
        done: Future.value(PairChatLocalMedia(
            path: '/private/clip.mp4',
            dispose: () async {
              cleanups++;
            })),
        cancel: () async {});
  }
}

void main() {
  testWidgets(
      'portrait private video fits, pauses in background and clears on account change',
      (tester) async {
    final original = VideoPlayerPlatform.instance,
        platform = PortraitPlatform(),
        repo = DownloadRepo();
    VideoPlayerPlatform.instance = platform;
    addTearDown(() async {
      VideoPlayerPlatform.instance = original;
      await platform.events.close();
    });
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var current = true;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                            builder: (_) => PairChatAttachmentView(
                                attachment: const PairChatAttachment(
                                    id: 'clip',
                                    kind: 'video',
                                    storagePath: 'private',
                                    mimeType: 'video/mp4',
                                    byteLength: 100,
                                    width: 360,
                                    height: 640,
                                    durationMillis: 20000),
                                repository: repo,
                                isCurrent: () => current))),
                    child: const Text('Open'))))));
    expect(repo.downloads, 0);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Native fixture view'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Play video'));
    await tester.pump();
    expect(platform.plays, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(platform.pauses, greaterThan(0));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    current = false;
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(find.text('Private video'), findsNothing);
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    expect(platform.releases, 1);
    expect(repo.cleanups, 1);
    await tester.pumpWidget(const SizedBox());
  });
}
