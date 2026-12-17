import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_mobile/features/gamification/domain/reach_tap.dart';
import 'support/reach_tap_fixture.dart';

void main() {
  for (final latency in [150000, 200000]) {
    test('continuous ${latency}us delivery starts and plays with timer ticks',
        () {
      final engine = ReachTapEngine(random: Random(4));
      for (var capture = 1000000; capture <= 8000000; capture += 100000) {
        engine.update(reachTapSample(capture), nowMicros: capture + latency);
        for (var gap = 33000; gap < 100000; gap += 33000) {
          engine.tick(capture + latency + gap);
        }
      }
      expect(engine.phase, ReachTapPhase.playing);
      expect(engine.activeMicros, greaterThan(0));
      expect(engine.hits, 0);
      final target = engine.target!;
      for (var capture = 8100000; capture <= 8400000; capture += 100000) {
        engine.update(reachTapSample(capture, leftHand: target),
            nowMicros: capture + latency);
        engine.tick(capture + latency + 33000);
        engine.tick(capture + latency + 66000);
        engine.tick(capture + latency + 99000);
      }
      expect(engine.phase, ReachTapPhase.playing);
      expect(engine.hits, 1);
      // A real delivery dropout still freezes play; timer ticks cannot score.
      engine.tick(8400000 + latency + 200001);
      expect(engine.phase, ReachTapPhase.recovering);
      final frozen = engine.activeMicros;
      engine.tick(8400000 + latency + 250000);
      expect(engine.activeMicros, frozen);
      // Capture freshness is unchanged even while delivery watchdog is healthy.
      engine.update(reachTapSample(8400000, leftHand: target),
          nowMicros: 8400000 + latency + 250001);
      expect(engine.phase, ReachTapPhase.recovering);
      expect(engine.hits, 1);
    });
  }

  test('visible hand movement during countdown does not restart alignment', () {
    final engine = ReachTapEngine();
    for (var t = 1000000; t <= 3400000; t += 50000) {
      engine.update(reachTapSample(t), nowMicros: t);
    }
    expect(engine.phase, ReachTapPhase.countdown);
    for (var t = 3450000; t <= 6500000; t += 50000) {
      engine.update(
          reachTapSample(t,
              leftHand: Point((t ~/ 50000).isEven ? .20 : .32, .52)),
          nowMicros: t);
    }
    expect(engine.phase, ReachTapPhase.playing);
    expect(engine.hits, 0);
  });

  test('sustained torso movement during countdown requires alignment', () {
    final engine = ReachTapEngine();
    for (var t = 1000000; t <= 3400000; t += 50000) {
      engine.update(reachTapSample(t), nowMicros: t);
    }
    expect(engine.phase, ReachTapPhase.countdown);
    for (var t = 3450000; t <= 4000000; t += 50000) {
      engine.update(reachTapSample(t, shift: .08), nowMicros: t);
    }
    expect(engine.phase, ReachTapPhase.calibrating);
    expect(engine.calibrationProgress, lessThan(1));
    expect(engine.target, isNull);
  });
}
