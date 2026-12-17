import 'package:flutter/material.dart';
import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gainpath_domain/workout.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/gamification.dart';
import 'package:gainpath_admin_web/features/gamification/presentation/admin/reward_management_screen.dart';
import 'package:gainpath_admin_web/features/gamification/presentation/admin/reward_catalog_screen.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import '../../../test_support/fyp_render_support.dart';
import 'support/module13_demo_render.dart' show loadDemoRenderFonts;

const _deletionCandidate = PublishedReward(
    itemId: 'voucher-item',
    title: 'Training towel voucher',
    pointCost: 50,
    stock: 3,
    revision: 1,
    active: true,
    validityDays: 7,
    conditions: 'Terms',
    collectionInstructions: 'Reception');

class _Repo
    implements
        RewardManagementRepository,
        RewardMediaRepository,
        RewardDeletionRepository {
  @override
  bool current = true;
  int allocations = 0;
  final saves = <Map<String, Object>>[];
  bool fail = true;
  bool readFails = false;
  Future<RewardShopAdministration> Function()? read;
  List<PublishedReward> items = [];
  int removals = 0;
  int deletions = 0;
  bool deletionBlocked = false;
  int uploads = 0;
  bool uploadFails = false;
  @override
  Future<String> uploadRewardCover(EquipmentImage image) async {
    uploads++;
    if (uploadFails) throw const RewardMediaUploadFailed();
    return 'https://example.test/upload.png';
  }

  @override
  String newItemId() {
    allocations++;
    return 'stable-item';
  }

  @override
  Future<RewardShopAdministration> shopOverview() async {
    if (read != null) return read!();
    if (readFails) throw StateError('Read failed');
    return RewardShopAdministration(items: items);
  }

  @override
  Future<void> saveReward(
      {required String requestId,
      required String itemId,
      required int baseItemRevision,
      required String title,
      required String description,
      required String category,
      required String imageUrl,
      required int pointCost,
      required int stockToAdd,
      required int validityDays,
      required String conditions,
      required String collectionInstructions,
      bool? premiumOnly}) async {
    saves.add({
      'requestId': requestId,
      'itemId': itemId,
      'stockToAdd': stockToAdd,
      'baseItemRevision': baseItemRevision,
      'imageUrl': imageUrl,
      if (premiumOnly != null) 'premiumOnly': premiumOnly,
    });
    if (fail) throw StateError('uncertain');
  }

  @override
  Future<void> configureShop(
      {required String requestId,
      required int pointsPerUnit,
      required int unitValueMinor,
      required bool enabled}) async {}
  @override
  Future<void> retireReward(
      {required String itemId,
      required String requestId,
      required int baseItemRevision}) async {
    removals++;
  }

  @override
  Future<void> deleteReward(
      {required String itemId,
      required String requestId,
      required int baseItemRevision}) async {
    deletions++;
    if (deletionBlocked) {
      throw const RewardDeleteFailure(
          'This reward has redemption records. Archive it to preserve vouchers.',
          hasRedemptions: true);
    }
    items = items.where((item) => item.itemId != itemId).toList();
  }

  @override
  Future<void> publishReward(
          {required RewardCatalogDraft draft,
          required String requestId,
          required int pointCost,
          required int valueMinor,
          required int stockToAdd,
          required int validityDays,
          required String conditions,
          required String collectionInstructions,
          int baseItemRevision = 0}) async =>
      throw StateError('Must not publish');
}

class _Picker implements EquipmentImagePicker {
  @override
  Future<EquipmentImage?> pick() async => EquipmentImage(base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aDs8AAAAASUVORK5CYII='));
}

class _FullRepo extends _Repo implements RewardCatalogRepository {
  @override
  RewardCatalogDraft beginCreate() =>
      throw StateError('Direct flow must not create a draft');
  @override
  Future<RewardCatalogPage> loadPage({String? afterId}) async =>
      throw StateError('Direct flow must not read drafts');
  @override
  Future<RewardCatalogDraft> save(RewardCatalogDraft draft) async =>
      throw StateError('Direct flow must not save drafts');
}

class _UnavailableWorkoutRepo extends _FullRepo
    implements WorkoutRewardConfigurationRepository {
  int draftReads = 0;
  @override
  Future<WorkoutRewardDraft> loadWorkoutRewardDraft() async {
    draftReads++;
    throw StateError('Endpoint unavailable');
  }

  @override
  Future<void> saveWorkoutRewardDraft(
      {required String requestId,
      required int baseRevision,
      required WorkoutRewardDraft draft}) async {}
}

void main() {
  const regular = PublishedReward(
      itemId: 'regular',
      title: 'Training Towel',
      pointCost: 120,
      stock: 7,
      revision: 2,
      active: true,
      validityDays: 30,
      conditions: 'Bring the voucher',
      collectionInstructions: 'Collect at reception');
  const exclusive = PublishedReward(
      itemId: 'exclusive',
      title: 'Performance Bottle',
      pointCost: 350,
      stock: 3,
      revision: 4,
      active: true,
      premiumOnly: true,
      validityDays: 30,
      conditions: 'Bring the voucher',
      collectionInstructions: 'Collect at reception');

  if (const bool.fromEnvironment('GAINPATH_ADMIN_REWARD_RENDERS')) {
    setUpAll(() async {
      await loadDemoRenderFonts();
      await (FontLoader('Roboto')
            ..addFont(Future.value(ByteData.sublistView(
                await File('C:/Windows/Fonts/arial.ttf').readAsBytes()))))
          .load();
    });
    for (final width in [768.0, 1024.0, 1280.0, 1440.0]) {
      testWidgets('Admin eligibility visual QA at ${width.toInt()}px',
          (tester) async {
        addTearDown(await installFypOfflineFonts());
        tester.view.physicalSize = Size(width, 1060);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final repo = _Repo()..items = [regular, exclusive];
        const key = ValueKey('admin-reward-render');
        await tester.pumpWidget(RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.build().copyWith(
                  textTheme: ThemeData(fontFamily: 'CReview')
                      .textTheme
                      .merge(AppTheme.build().textTheme)
                      .apply(
                          fontFamily: 'CReview',
                          bodyColor: AppColors.ink,
                          displayColor: AppColors.ink)),
              builder: (context, child) => MediaQuery(
                  data:
                      MediaQuery.of(context).copyWith(disableAnimations: true),
                  child: child!),
              home: ColoredBox(
                  color: AppColors.bg,
                  child: RewardManagementScreen(
                      repository: repo, onVerify: () {})),
            )));
        await tester.pumpAndSettle();
        Future<void> capture(String state) async {
          expect(tester.takeException(), isNull);
          final boundary =
              tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
          await tester.runAsync(() async {
            final image = await boundary.toImage();
            final bytes =
                await image.toByteData(format: ui.ImageByteFormat.png);
            final file = File(
                '../../build/membership-renewal-premium-rewards-demo/admin/${width.toInt()}-$state.png');
            await file.parent.create(recursive: true);
            await file.writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }

        await capture('mixed-catalog');
        await tester
            .tap(find.byKey(const ValueKey('reward-eligibility-filter')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Premium Exclusive').last);
        await tester.pumpAndSettle();
        await capture('premium-filter');
        final edit = find.text('Edit reward');
        await tester.ensureVisible(edit);
        await tester.pumpAndSettle();
        await tester.tap(edit);
        await tester.pumpAndSettle();
        await capture('edit-exclusive');
        await tester.tap(find.text('Reward Catalog'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add reward'));
        await tester.pumpAndSettle();
        await capture('create-reward');
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  testWidgets('filters published and retired rewards by member eligibility',
      (tester) async {
    final repo = _Repo()..items = [regular, exclusive];
    await tester.pumpWidget(
        MaterialApp(home: RewardManagementScreen(repository: repo)));
    await tester.pumpAndSettle();
    expect(find.text(regular.title), findsOneWidget);
    expect(find.text(exclusive.title), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reward-eligibility-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Premium Exclusive').last);
    await tester.pumpAndSettle();
    expect(find.text(regular.title), findsNothing);
    expect(find.text(exclusive.title), findsOneWidget);
  });

  testWidgets(
      'editing preserves Premium eligibility and explains a published eligibility change',
      (tester) async {
    final repo = _Repo()..fail = false;
    await tester.pumpWidget(MaterialApp(
        home: RewardEditorPage(
      repository: repo,
      itemId: exclusive.itemId,
      existing: exclusive,
      onDone: () {},
    )));
    await tester.pumpAndSettle();
    expect(find.text('Premium Exclusive'), findsOneWidget);
    final save = find.text('Save changes');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repo.saves.single['premiumOnly'], true);
    expect(repo.saves.single['baseItemRevision'], 4);
    final eligibility = find.byKey(const ValueKey('reward-member-eligibility'));
    await tester.ensureVisible(eligibility);
    await tester.tap(eligibility);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Basic & Premium').last);
    await tester.pumpAndSettle();
    expect(
        find.textContaining('applies to future redemptions'), findsOneWidget);
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repo.saves.last['premiumOnly'], false);
    expect(repo.saves.first['requestId'], isNot(repo.saves.last['requestId']));
  });

  testWidgets('reward catalog hides the inactive workout policy tab',
      (tester) async {
    final repo = _UnavailableWorkoutRepo();
    await tester.pumpWidget(
        MaterialApp(home: RewardManagementScreen(repository: repo)));
    await tester.pumpAndSettle();
    expect(repo.draftReads, 0);
    expect(find.text('Reward policies'), findsNothing);
    expect(find.text('Reward shop'), findsOneWidget);
    expect(find.text('Voucher collection'), findsOneWidget);
    await tester.ensureVisible(find.text('Add reward'));
    await tester.tap(find.text('Add reward'));
    await tester.pumpAndSettle();
    expect(find.text('Create reward'), findsOneWidget);
  });
  testWidgets(
      'saved covers use browser-native rendering in cards and the editor',
      (tester) async {
    const url = 'https://media.example.test/reward.jpg';
    final repo = _Repo()
      ..items = [
        const PublishedReward(
            itemId: 'cover',
            title: 'Reward with cover',
            pointCost: 500,
            stock: 9,
            revision: 2,
            active: true,
            validityDays: 10,
            conditions: 'Terms',
            collectionInstructions: 'Reception',
            imageUrl: url)
      ];
    await tester.pumpWidget(
        MaterialApp(home: RewardManagementScreen(repository: repo)));
    await tester.pumpAndSettle();
    void checkCover() {
      final image = tester.widget<Image>(find.byType(Image).first);
      final provider = image.image as NetworkImage;
      expect(provider.url, url);
      expect(provider.webHtmlElementStrategy, WebHtmlElementStrategy.prefer);
      expect(image.fit, BoxFit.contain);
    }

    checkCover();
    await tester.ensureVisible(find.text('Edit reward'));
    await tester.tap(find.text('Edit reward'));
    await tester.pumpAndSettle();
    checkCover();
  });
  testWidgets('old catalog read cannot replace a new session catalog',
      (tester) async {
    final pending = Completer<RewardShopAdministration>();
    final old = _Repo()..read = () => pending.future;
    final next = _Repo();
    await tester
        .pumpWidget(MaterialApp(home: RewardManagementScreen(repository: old)));
    await tester.pump();
    await tester.pumpWidget(
        MaterialApp(home: RewardManagementScreen(repository: next)));
    await tester.pumpAndSettle();
    pending.complete(RewardShopAdministration(items: [
      const PublishedReward(
          itemId: 'old',
          title: 'Private old session item',
          pointCost: 50,
          stock: 1,
          revision: 1,
          active: true,
          validityDays: 30,
          conditions: 'Terms',
          collectionInstructions: 'Reception')
    ]));
    await tester.pumpAndSettle();
    expect(find.text('Private old session item'), findsNothing);
    expect(find.text('No rewards yet'), findsOneWidget);
  });
  testWidgets('failed points catalog read disables Add until retry succeeds',
      (tester) async {
    final repo = _Repo()..readFails = true;
    await tester.pumpWidget(
        MaterialApp(home: RewardManagementScreen(repository: repo)));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<FilledButton>(
                find.byWidgetPredicate((widget) => widget is FilledButton))
            .onPressed,
        null);
    expect(find.text('Retry rewards'), findsOneWidget);
    repo.readFails = false;
    await tester.tap(find.text('Retry rewards'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<FilledButton>(
                find.byWidgetPredicate((widget) => widget is FilledButton))
            .onPressed,
        isNotNull);
    expect(find.text('Shop policy'), findsNothing);
  });
  testWidgets(
      'points catalog needs no policy and shows centered reward empty state',
      (tester) async {
    final repo = _Repo();
    await tester.pumpWidget(
        MaterialApp(home: RewardManagementScreen(repository: repo)));
    await tester.pumpAndSettle();
    expect(find.text('Save settings'), findsNothing);
    expect(find.text('Shop policy'), findsNothing);
    expect(find.textContaining('RM'), findsNothing);
    expect(find.text('Rewards'), findsOneWidget);
    expect(find.text('Manage items in your Member shop.'), findsOneWidget);
    expect(find.text('No rewards yet'), findsOneWidget);
    expect(find.byIcon(Icons.redeem_outlined), findsOneWidget);
  });
  testWidgets('reward grid and header actions adapt to large desktop text',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _Repo()
      ..items = [
        const PublishedReward(
            itemId: 'existing',
            title: 'Existing Member reward with longer title',
            pointCost: 50,
            valueMinor: 100,
            stock: 7,
            revision: 4,
            active: true,
            validityDays: 30,
            conditions: 'Conditions',
            collectionInstructions: 'Reception')
      ];
    await tester.pumpWidget(MaterialApp(
        builder: (_, child) => MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: child!),
        home: RewardManagementScreen(repository: repo, onVerify: () {})));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Edit reward'));
    expect(find.textContaining('RM'), findsNothing);
    expect(find.text('Shop policy'), findsNothing);
    expect(tester.takeException(), null);
  });
  testWidgets(
      'normal catalog capability opens direct editor without metadata draft reads',
      (tester) async {
    final repo = _FullRepo();
    await tester.pumpWidget(RepositoryProvider<RewardCatalogRepository>.value(
        value: repo,
        child: const MaterialApp(home: RewardCatalogScreen(live: true))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add reward'));
    await tester.pumpAndSettle();
    expect(find.text('Create reward'), findsOneWidget);
    expect(find.text('Save draft'), findsNothing);
    expect(tester.takeException(), null);
  });
  testWidgets('failed cover upload never saves reward fields', (tester) async {
    final repo = _Repo()
      ..fail = false
      ..uploadFails = true;
    const item = PublishedReward(
        itemId: 'existing',
        title: 'Towel',
        pointCost: 50,
        valueMinor: 100,
        stock: 7,
        revision: 4,
        active: true,
        validityDays: 30,
        conditions: 'Conditions',
        collectionInstructions: 'Reception');
    await tester.pumpWidget(RepositoryProvider<EquipmentImagePicker>.value(
        value: _Picker(),
        child: MaterialApp(
            home: RewardEditorPage(
                repository: repo,
                itemId: item.itemId,
                existing: item,
                onDone: () {}))));
    await tester.ensureVisible(find.text('Choose cover image'));
    await tester.tap(find.text('Choose cover image'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save changes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(repo.uploads, 1);
    expect(repo.saves, isEmpty);
    expect(find.textContaining('Could not upload the reward image'),
        findsOneWidget);
    expect(find.textContaining('Save not confirmed'), findsNothing);
  });
  testWidgets('removed reward edits directly with zero additional stock',
      (tester) async {
    final repo = _Repo()
      ..fail = false
      ..items = [
        const PublishedReward(
            itemId: 'removed',
            title: 'Existing towel',
            pointCost: 50,
            valueMinor: 100,
            stock: 7,
            revision: 4,
            active: false,
            validityDays: 30,
            conditions: 'Conditions',
            collectionInstructions: 'Reception')
      ];
    await tester.pumpWidget(RepositoryProvider<EquipmentImagePicker>.value(
        value: _Picker(),
        child: MaterialApp(home: RewardManagementScreen(repository: repo))));
    await tester.pumpAndSettle();
    expect(find.text('Archived'), findsOneWidget);
    expect(find.text('Archive'), findsNothing);
    await tester.ensureVisible(find.text('Edit reward'));
    await tester.tap(find.text('Edit reward'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<TextFormField>(
                find.widgetWithText(TextFormField, 'Additional stock'))
            .controller!
            .text,
        '0');
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(repo.saves.single['stockToAdd'], 0);
    expect(repo.saves.single['baseItemRevision'], 4);
    expect(repo.allocations, 0);
  });
  testWidgets('Reward Delete confirms and removes an unredeemed catalog entry',
      (tester) async {
    final repo = _Repo()..items = [_deletionCandidate];
    await tester.pumpWidget(
        MaterialApp(home: RewardManagementScreen(repository: repo)));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Delete reward'));
    await tester.tap(find.byTooltip('Delete reward'));
    await tester.pumpAndSettle();
    expect(repo.deletions, 0);
    await tester.tap(find.text('Delete permanently'));
    await tester.pumpAndSettle();
    expect(repo.deletions, 1);
    expect(find.text(_deletionCandidate.title), findsNothing);
  });
  testWidgets('Reward Delete shows the redemption reason and offers Archive',
      (tester) async {
    final repo = _Repo()
      ..deletionBlocked = true
      ..items = [_deletionCandidate];
    await tester.pumpWidget(
        MaterialApp(home: RewardManagementScreen(repository: repo)));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Delete reward'));
    await tester.tap(find.byTooltip('Delete reward'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete permanently'));
    await tester.pumpAndSettle();
    expect(find.textContaining('This reward has redemption records.'),
        findsWidgets);
    expect(repo.removals, 0);
    await tester.tap(find.descendant(
        of: find.byType(AdminDialog), matching: find.text('Archive')));
    await tester.pumpAndSettle();
    expect(repo.removals, 1);
  });
  testWidgets(
      'all information is created in one action with stable retry identity',
      (tester) async {
    final repo = _Repo();
    await tester.pumpWidget(RepositoryProvider<EquipmentImagePicker>.value(
        value: _Picker(),
        child: MaterialApp(home: RewardManagementScreen(repository: repo))));
    await tester.pumpAndSettle();
    expect(find.textContaining('Published rewards'), findsNothing);
    await tester.tap(find.text('Add reward'));
    await tester.pumpAndSettle();
    expect(find.text('Save draft'), findsNothing);
    expect(find.text('Publish reward'), findsNothing);
    Future<void> enter(String label, String value) async {
      final f = find.widgetWithText(TextFormField, label);
      await tester.ensureVisible(f);
      await tester.enterText(f, value);
    }

    await enter('Title', 'Real towel');
    await enter('Description', 'Cotton');
    final eligibility = find.byKey(const ValueKey('reward-member-eligibility'));
    await tester.ensureVisible(eligibility);
    await tester.tap(eligibility);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Premium Exclusive').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('URL'), findsNothing);
    await tester.ensureVisible(find.text('Choose cover image'));
    await tester.tap(find.text('Choose cover image'));
    await tester.pumpAndSettle();
    expect(find.text('Change cover'), findsOneWidget);
    await enter('Points cost', '50');
    expect(find.textContaining('RM'), findsNothing);
    await enter('Initial stock', '2');
    await enter('Validity after redemption (days)', '30');
    await enter('Conditions', 'Collect in person');
    await enter('Collection instructions', 'Reception');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Create reward'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create reward'));
    await tester.pumpAndSettle();
    expect(repo.saves.length, 1);
    repo.fail = false;
    await tester.ensureVisible(find.text('Create reward'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create reward'));
    await tester.pumpAndSettle();
    expect(repo.allocations, 1);
    expect(repo.saves.length, 2);
    expect(repo.saves[0], repo.saves[1]);
    expect(repo.saves[0].containsKey('valueMinor'), false);
    expect(repo.saves[0]['premiumOnly'], true);
    expect(repo.uploads, 1);
    expect(repo.saves[0]['imageUrl'], 'https://example.test/upload.png');
  });
  testWidgets('small screen large text editor scrolls and session hides fields',
      (tester) async {
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _Repo();
    Widget app() => MaterialApp(
        builder: (_, child) => MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: child!),
        home: RewardManagementScreen(repository: repo));
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add reward'));
    await tester.tap(find.text('Add reward'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Create reward'));
    expect(tester.takeException(), null);
    repo.current = false;
    await tester.pumpWidget(app());
    await tester.pump();
    expect(find.text('Create reward'), findsNothing);
  });
}
