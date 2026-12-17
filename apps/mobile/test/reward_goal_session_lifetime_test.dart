import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gainpath_data/gainpath_data.dart';
import 'package:gainpath_identity/gainpath_identity.dart';
import 'package:gainpath_domain/gamification.dart';
import 'package:gainpath_mobile/features/gamification/application/rewards_feature_host.dart';
import 'package:gainpath_mobile/features/gamification/presentation/member/reward_goal_card.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'reward_journey_test.dart' show JourneyRewards;
import 'reward_goal_card_test.dart' show Goals;

class ScopedRewards extends JourneyRewards {
  ScopedRewards(this.guard);
  final bool Function() guard;
  @override
  bool get connected => true;
  @override
  bool get current => guard();
}

void main() {
  testWidgets('goal wallet refresh cannot invalidate a confirmed voucher route',
      (t) async {
    late AuthBloc auth;
    await t.runAsync(() async {
      auth = AuthBloc(repository: InMemoryAuthRepository());
      await Future<void>.delayed(Duration.zero);
      auth.add(const LoginSubmitted(
          email: 'member@example.com', password: 'password123'));
      await auth.stream.firstWhere((s) => s.status == AuthStatus.signedIn);
    });
    final repositories = <ScopedRewards>[];
    final scope = auth.state.session!.scope;
    var revision = 0;
    await t.pumpWidget(BlocProvider.value(
        value: auth,
        child: RepositoryProvider<RewardsRepositoryFactory>.value(
            value: (scope, guard) {
              final repo = ScopedRewards(guard);
              repositories.add(repo);
              return repo;
            },
            child: MaterialApp(
                home: StatefulBuilder(
                    builder: (context, update) => Scaffold(
                        body: SingleChildScrollView(
                            child: RewardsFeatureHost(
                                key: ValueKey(revision),
                                builder: (repo) => RewardGoalCard(
                                    repository: repo,
                                    scope: scope,
                                    store: Goals()..selected = 'item',
                                    onShop: () {},
                                    onBalanceChanged: () async {
                                      update(() => revision++);
                                    })))))))));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('View reward'));
    await t.tap(find.text('View reward'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Confirm redemption'), 300);
    await t.ensureVisible(find.text('Confirm redemption'));
    await t.pumpAndSettle();
    await t.tap(find.text('Confirm redemption'));
    await t.pumpAndSettle();
    expect(repositories.fold<int>(0, (sum, repo) => sum + repo.redemptions), 1);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('Rewards unavailable for this session.'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.runAsync(auth.close);
  });
}
