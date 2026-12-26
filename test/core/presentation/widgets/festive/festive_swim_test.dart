import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/presentation/widgets/festive/festive_swim.dart';

void main() {
  SwimPose pose(int index, double time, {bool slow = false}) => swimPose(
    index: index,
    time: time,
    start: 0.5,
    seed: (index * 0.37 + 0.2) % 1.0,
    slow: slow,
  );

  /// How far it moves across in a tenth of a second from [time] on.
  double step(int index, double time, {bool slow = false}) {
    final by =
        pose(index, time + 0.01, slow: slow).across -
        pose(index, time, slow: slow).across;
    // Out at one end and in at the other.
    return by.abs() > 0.5 ? by - by.sign : by;
  }

  test('some cross one way, some the other, and some turn round', () {
    final ways = <String>{};
    for (var i = 0; i < 11; i++) {
      final seen = {
        for (var t = 0.0; t < 6; t += 0.01)
          if (pose(i, t).facing.abs() == 1) pose(i, t).facing,
      };
      ways.add(seen.length == 2 ? 'both' : '${seen.single}');
    }
    expect(ways, hasLength(3));
  });

  test('each swims at its own changing pace, the way it faces', () {
    final paces = <double>{};
    for (var i = 0; i < 11; i++) {
      final steps = <double>[];
      for (var t = 0.0; t < 6; t += 0.01) {
        final facing = pose(i, t).facing;
        final next = pose(i, t + 0.01).facing;
        final by = step(i, t);
        if (facing.abs() == 1 && next == facing) {
          expect(by * facing, greaterThan(0), reason: 'fish $i at $t');
        }
        expect(by.abs(), lessThan(0.02), reason: 'fish $i jumps at $t');
        steps.add(by.abs());
      }
      steps.sort();
      expect(steps.last, greaterThan(steps.first * 2));
      paces.add(double.parse(steps.last.toStringAsFixed(4)));
    }
    expect(paces.length, greaterThan(8));
  });

  test('a turtle is slower than any fish, and all stay in the water', () {
    for (var t = 0.0; t < 6; t += 0.05) {
      expect(step(0, t, slow: true).abs(), lessThan(0.003));
      for (var i = 0; i < 11; i++) {
        expect(pose(i, t).down, inInclusiveRange(0.05, 0.95));
      }
    }
  });

  test('a jellyfish rises as its bell closes and keeps to its place', () {
    var last = jellyfishPose(time: 0, start: 0.5, seed: 0.3);
    final squeezes = <double>[];
    for (var t = 0.002; t < 12; t += 0.002) {
      final now = jellyfishPose(time: t, start: 0.5, seed: 0.3);
      expect(now.across, closeTo(0.5, 0.04));
      expect(now.down, inInclusiveRange(0.15, 0.7));
      // No jump, also from one beat to the next.
      expect(now.squeeze, closeTo(last.squeeze, 0.05));
      if (now.squeeze - last.squeeze > 0.02) {
        expect(now.down, lessThan(last.down));
      }
      squeezes.add(now.squeeze);
      last = now;
    }
    squeezes.sort();
    expect(squeezes.first, lessThan(0.05));
    expect(squeezes.last, greaterThan(0.95));
  });
}
