import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/terrain/tile_budget.dart';
import 'package:submersion/features/lake_map/presentation/render/frame_demand.dart';

/// The tile budget and the frame demand together, as LakeTerrainView joins
/// them: each budget change is a change of the view, which then goes on
/// drawing. Alone, each of the two is right; joined, they kept a still view
/// drawing for ever, or let it rest before the budget had said anything.
void main() {
  /// A lake nobody touches on a display of [hz] whose tiles cost
  /// [millisPerTile] each. Its tiles arrive four per frame. Returns when the
  /// view rests, in seconds (null when it does not within ten minutes), and
  /// the budget and frame time it ends with.
  ({double? restedAt, int budget, double frameMs}) watch({
    required double hz,
    required double millisPerTile,
    required bool missedRefreshWaits,
  }) {
    final refresh = 1000 / hz;
    final budget = TileBudget(start: 500, min: 250, max: 2500)
      ..vsyncMs = TileBudget.periodFor(hz);
    final demand = FrameDemand();
    var tiles = 0;
    var kept = 0; // tiles dropped lately come back at once
    var seconds = 0.0;
    var ms = refresh;
    while (seconds < 600) {
      final wanted = (budget.value * 0.8).round();
      var busy = false;
      if (tiles < wanted) {
        busy = tiles >= kept;
        tiles = math.min(wanted, busy ? tiles + 4 : kept);
      } else if (tiles > wanted) {
        kept = math.min(tiles, wanted + 60);
        tiles = wanted;
      }
      final cost = tiles * millisPerTile;
      ms = missedRefreshWaits
          ? math.max(1, (cost / refresh).ceil()) * refresh
          : math.max(refresh, cost);
      seconds += ms / 1000;
      final changed = budget.frame(
        ms,
        rssBytes: 0,
        limiting: true,
        moved: false,
      );
      final goOn = demand.frame(
        ms / 1000,
        changed: busy || changed || !budget.judged,
      );
      if (!goOn) {
        return (restedAt: seconds, budget: budget.value, frameMs: ms);
      }
    }
    return (restedAt: null, budget: budget.value, frameMs: ms);
  }

  for (final hz in [60.0, 90.0, 120.0]) {
    for (final missedRefreshWaits in [true, false]) {
      test(
        'a still view comes to rest at ${hz.round()} Hz '
        '${missedRefreshWaits ? 'where a missed refresh waits' : 'with frames as long as they take'}',
        () {
          for (final cost in [0.005, 0.01, 0.015, 0.02, 0.025, 0.03, 0.04]) {
            final view = watch(
              hz: hz,
              millisPerTile: cost,
              missedRefreshWaits: missedRefreshWaits,
            );
            expect(view.restedAt, isNotNull, reason: '$cost ms per tile');
            expect(view.restedAt, lessThan(60), reason: '$cost ms per tile');
            expect(
              view.frameMs,
              lessThanOrEqualTo(math.max(1.6 * 1000 / hz, 20)),
              reason: '$cost ms per tile: the level it rests at is not slow',
            );
          }
        },
      );
    }
  }

  test('a view that loaded quickly gets its detail before it rests', () {
    // A lake kept on the device, at 120 Hz: all of the first tiles are there
    // within a second, long before the budget judges its first one.
    final view = watch(hz: 120, millisPerTile: 0.002, missedRefreshWaits: true);
    expect(view.budget, 2500);
  });
}
