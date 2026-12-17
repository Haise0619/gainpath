import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_mobile/features/gamification/domain/reach_tap.dart';
import 'support/reach_tap_fixture.dart';

ReachTapEngine countdown() {
  final e = ReachTapEngine();
  for (var t = 1000000; t <= 3400000; t += 50000) {
    e.update(reachTapSample(t), nowMicros: t);
  }
  expect(e.phase, ReachTapPhase.countdown);
  return e;
}

void main() {
  for (final interruption in ['missing hand', 'late result', 'torso outlier']) {
    test('countdown pauses through a brief $interruption without recalibrating',
        () {
      final e = countdown();
      final seconds = e.countdownSeconds;
      switch (interruption) {
        case 'missing hand':
          e.update(reachTapSample(3450000, missingLeftHand: true),
              nowMicros: 3450000);
        case 'late result':
          e.update(reachTapSample(3450000), nowMicros: 3650001);
        case 'torso outlier':
          e.update(reachTapSample(3450000, shift: .08), nowMicros: 3450000);
      }
      expect(e.phase, ReachTapPhase.countdown);
      expect(e.leftHand, isNull);
      expect(e.rightHand, isNull);
      expect(e.trackingReady, false);
      e.tick(3700000);
      expect(e.countdownSeconds, seconds);
      expect(e.activeMicros, 0);
      expect(e.hits, 0);
      e.update(reachTapSample(3750000), nowMicros: 3750000);
      expect(e.phase, ReachTapPhase.countdown);
      expect(e.trackingReady, true);
      expect(e.countdownSeconds, seconds);
      for (var t = 3800000; t <= 7000000; t += 50000) {
        e.update(reachTapSample(t), nowMicros: t);
      }
      expect(e.phase, ReachTapPhase.playing);
      expect(e.hits, 0);
    });
  }

  test('real dropout expires retained countdown and cannot start from ticks',
      () {
    final e = countdown();
    e.unavailable(3450000);
    expect(e.phase, ReachTapPhase.countdown);
    for (var t = 3500000; t <= 3850000; t += 50000) {
      e.tick(t);
    }
    expect(e.phase, ReachTapPhase.trackingLost);
    expect(e.activeMicros, 0);
    expect(e.hits, 0);
    e.update(reachTapSample(3900000), nowMicros: 3900000);
    expect(e.phase, ReachTapPhase.calibrating);
    expect(e.calibrationProgress, 0);
  });

  test('persistent torso movement cannot preserve a calibrated countdown', () {
    final e = countdown();
    for (var t = 3450000; t <= 4000000; t += 50000) {
      e.update(reachTapSample(t, shift: .08), nowMicros: t);
    }
    expect(e.phase, isNot(ReachTapPhase.countdown));
    expect(e.phase, isNot(ReachTapPhase.playing));
    expect(e.hits, 0);
  });

  test('stable return after the hold deadline cannot bypass recalibration', () {
    final e = countdown();
    for (var t = 3450000; t <= 3800000; t += 50000) {
      e.update(reachTapSample(t, shift: .08), nowMicros: t);
    }
    e.update(reachTapSample(3900001), nowMicros: 3900001);
    expect(e.phase, ReachTapPhase.trackingLost);
    expect(e.hits, 0);
  });

  test('camera geometry change during startup hold forces full alignment', () {
    final e = countdown();
    e.unavailable(3450000);
    e.update(reachTapSample(3500000, geometryKey: 'rotated'),
        nowMicros: 3500000);
    expect(e.phase, ReachTapPhase.trackingLost);
    expect(e.calibrationProgress, 0);
  });
}
