import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/presentation/render/frame_demand.dart';

void main() {
  /// Unchanged frames at 60 Hz until [demand] ends them, at most [limit].
  int framesUntilRest(FrameDemand demand, {int limit = 1000}) {
    for (var i = 1; i <= limit; i++) {
      if (!demand.frame(1 / 60, changed: false)) return i;
    }
    return limit;
  }

  test('an unchanged view stops after the settling time', () {
    final frames = framesUntilRest(FrameDemand());
    expect(frames, closeTo(120, 1));
  });

  test('a changing view never stops', () {
    final demand = FrameDemand();
    for (var i = 0; i < 1000; i++) {
      expect(demand.frame(1 / 60, changed: true), isTrue);
    }
  });

  test('a change, or being woken, starts the time over', () {
    final demand = FrameDemand();
    framesUntilRest(demand);
    demand.wake();
    expect(framesUntilRest(demand), closeTo(120, 1));
    demand.frame(1 / 60, changed: true);
    expect(framesUntilRest(demand), closeTo(120, 1));
  });

  test('a long pause between two frames is not time spent still', () {
    // The app was in the background: the view draws again before it rests.
    expect(FrameDemand().frame(600, changed: false), isTrue);
  });

  test('the first time still to come', () {
    final now = DateTime(2026, 12, 26, 12);
    DateTime at(int seconds) => now.add(Duration(seconds: seconds));
    expect(firstAfter(now, [at(8), null, at(-1), at(2), now]), at(2));
    expect(firstAfter(now, [at(-1), now, null]), isNull);
    expect(firstAfter(now, const []), isNull);
  });
}
