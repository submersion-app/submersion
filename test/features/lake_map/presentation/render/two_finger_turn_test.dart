import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/lake_map/presentation/render/two_finger_turn.dart';

const deg = math.pi / 180;

void main() {
  test('wobble below the threshold turns nothing', () {
    final t = TwoFingerTurn();
    var applied = 0.0;
    for (final a in [0, 5, -4, 8, 3, -6, 10, 0]) {
      applied += t.update(a * deg);
    }
    expect(applied, 0);
    expect(t.snapped, isFalse);
  });

  test('past the threshold it follows without a jump', () {
    final t = TwoFingerTurn();
    var applied = 0.0;
    for (var a = 0; a <= 30; a += 2) {
      applied += t.update(a * deg);
    }
    // Snapped at 16 degrees; from there 14 degrees more were applied.
    expect(t.snapped, isTrue);
    expect(applied, closeTo(14 * deg, 1e-9));
  });

  test('turns across the -180/180 seam stay small', () {
    final t = TwoFingerTurn(snapAngle: 0);
    t.update(179 * deg);
    t.update(-179 * deg); // snaps (2 degrees past 0)
    expect(t.update(-177 * deg), closeTo(2 * deg, 1e-9));
  });

  test('reset starts a new gesture below the threshold', () {
    final t = TwoFingerTurn();
    for (var a = 0; a <= 30; a += 2) {
      t.update(a * deg);
    }
    t.reset();
    expect(t.snapped, isFalse);
    expect(t.update(0), 0);
    expect(t.update(10 * deg), 0);
  });
}
