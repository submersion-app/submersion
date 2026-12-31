import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/terrain/tile_budget.dart';

/// Feeds one second of frames at [ms] each.
bool second(
  TileBudget b,
  double ms, {
  int rss = 100000000,
  bool limiting = true,
  bool moved = false,
  int? available,
}) {
  var changed = false;
  for (var t = 0.0; t < 1000; t += ms) {
    changed |= b.frame(
      ms,
      rssBytes: rss,
      limiting: limiting,
      moved: moved,
      availableBytes: available,
    );
  }
  return changed;
}

/// A budget past its start-up windows.
TileBudget warm(TileBudget b) {
  second(b, 50); // ignored: start-up
  second(b, 50);
  return b;
}

void main() {
  test('grows while fast, used and with free memory', () {
    final b = warm(TileBudget(start: 500, min: 250, max: 1500)..vsyncMs = 8.3);
    second(b, 8.3);
    expect(b.value, 550);
    second(b, 8.3);
    expect(b.value, 605); // a tenth of 550
  });

  group('memory the system still allows (iOS)', () {
    // An iPhone has no memory ceiling from /proc, and its frames stay fast:
    // what iOS still lets the app use is the only brake before it ends it.
    const mib = 1024 * 1024;

    test('shrinks when little is left', () {
      final b = warm(
        TileBudget(start: 1000, min: 250, max: 2500)..vsyncMs = 8.3,
      );
      expect(second(b, 8.3, available: 200 * mib), isTrue);
      expect(b.value, 850);
      expect(b.reason, TileBudgetReason.memory);
    });

    test('a shrink is given time to show, unless memory still grows', () {
      TileBudget shrunk() {
        final b = warm(
          TileBudget(start: 1000, min: 250, max: 2500)..vsyncMs = 8.3,
        );
        second(b, 8.3, rss: 1000, available: 200 * mib);
        expect(b.value, 850);
        return b;
      }

      final steady = shrunk();
      second(steady, 8.3, rss: 1000, available: 200 * mib);
      expect(steady.value, 850);

      final growing = shrunk();
      second(growing, 8.3, rss: 1100, available: 100 * mib);
      expect(growing.value, 723);
    });

    test('does not grow without room to grow into', () {
      final b = warm(
        TileBudget(start: 500, min: 250, max: 2500)..vsyncMs = 8.3,
      );
      second(b, 8.3, available: 600 * mib);
      expect(b.value, 500);
      expect(b.reason, TileBudgetReason.hold);
    });

    test('grows with plenty left', () {
      final b = warm(
        TileBudget(start: 500, min: 250, max: 2500)..vsyncMs = 8.3,
      );
      second(b, 8.3, available: 2000 * mib);
      expect(b.value, 550);
    });
  });

  test('does not grow while the budget is not limiting', () {
    final b = warm(TileBudget(start: 500, min: 250, max: 1500));
    second(b, 8.3, limiting: false);
    expect(b.value, 500);
  });

  test('slow start-up frames are ignored', () {
    final b = TileBudget(start: 500, min: 250, max: 1500);
    second(b, 60);
    second(b, 60);
    expect(b.value, 500);
  });

  test('shrinks on slow frames', () {
    final b = warm(TileBudget(start: 500, min: 250, max: 1500));
    second(b, 30);
    expect(b.value, 425);
  });

  test('a pause is no slow frame', () {
    // The ticker stands still while another page or app is in front, and the
    // first frame after it reports the whole time away.
    final b = warm(TileBudget(start: 500, min: 250, max: 1500));
    expect(b.frame(30000, rssBytes: 1, limiting: true, moved: false), isFalse);
    second(b, 16, limiting: false);
    expect(b.value, 500);
  });

  test('shrinks above the memory ceiling, holds just below it', () {
    final b = warm(
      TileBudget(start: 800, min: 250, max: 1500, memoryCeilingBytes: 1000),
    );
    second(b, 8.3, rss: 1100);
    expect(b.value, 680);
    second(b, 8.3, rss: 900); // within 15 % of the ceiling: no growth
    expect(b.value, 680);
  });

  test('a memory shrink is given time to show before the next', () {
    // Freed tiles rarely lower the resident size at once: shrinking every
    // second while it lagged took the budget to its minimum.
    final b = warm(
      TileBudget(start: 800, min: 250, max: 1500, memoryCeilingBytes: 1000),
    );
    second(b, 8.3, rss: 1100);
    expect(b.value, 680);
    for (var i = 0; i < TileBudget.memorySettleWindows; i++) {
      second(b, 8.3, rss: 1100);
      expect(b.value, 680, reason: 'settling window $i');
    }
    second(b, 8.3, rss: 1100); // still above the ceiling: shrink again
    expect(b.value, 578);
  });

  test('a small rise in memory while settling does not end the settle', () {
    // Ordinary allocation moves the resident size a little either way; a
    // settle that ended on any rise shrank the budget every second.
    final b = warm(
      TileBudget(start: 800, min: 250, max: 1500, memoryCeilingBytes: 1000),
    );
    second(b, 8.3, rss: 1100);
    second(b, 8.3, rss: 1101);
    expect(b.value, 680);
  });

  test('memory still growing after a shrink shrinks again at once', () {
    final b = warm(
      TileBudget(start: 800, min: 250, max: 1500, memoryCeilingBytes: 1000),
    );
    second(b, 8.3, rss: 1100);
    second(b, 8.3, rss: 1200);
    expect(b.value, 578);
  });

  test('a memory warning shrinks it at once and for good', () {
    // iOS gives no ceiling to compare with, only the warning.
    final b = warm(TileBudget(start: 1000, min: 250, max: 2500));
    expect(b.memoryWarning(), isTrue);
    final after = b.value;
    expect(after, 700);
    expect(b.reason, TileBudgetReason.memory);
    for (var i = 0; i < 10; i++) {
      second(b, 8.3);
    }
    expect(b.value, after, reason: 'no growth past the warning');
    // Frames may still shrink it, and it may grow back to that point.
    second(b, 40);
    expect(b.value, lessThan(after));
    for (var i = 0; i < 10; i++) {
      second(b, 8.3);
    }
    expect(b.value, after);
  });

  test('memory warnings stop at the minimum', () {
    final b = TileBudget(start: 300, min: 250, max: 2500);
    expect(b.memoryWarning(), isTrue);
    expect(b.value, 250);
    expect(b.memoryWarning(), isFalse);
    expect(b.value, 250);
  });

  group('a camera standing still', () {
    test('does not grow back to a level that was slow', () {
      // Where a frame that misses its refresh waits for the next one, one
      // step too many halves the frame rate. Growing, shrinking and growing
      // again for ever kept a still view drawing.
      final b = warm(TileBudget(start: 500, min: 250, max: 1500));
      second(b, 16.7);
      expect(b.value, 550);
      second(b, 33.4); // one step too many
      expect(b.value, 468);
      second(b, 16.7);
      expect(b.value, 518, reason: 'below the slow level it may grow');
      expect(second(b, 16.7), isFalse);
      expect(b.value, 518);
      expect(b.reason, TileBudgetReason.hold);
    });

    test('tries again once the camera moved', () {
      final b = warm(TileBudget(start: 500, min: 250, max: 1500));
      second(b, 16.7);
      second(b, 33.4);
      second(b, 16.7);
      second(b, 16.7, moved: true); // another view may be cheaper
      expect(b.value, 569);
    });

    test('recovers from slow frames it did not cause by growing', () {
      // The first view still loading, say: that says nothing about the level.
      final b = warm(TileBudget(start: 500, min: 250, max: 1500));
      second(b, 30);
      second(b, 30);
      expect(b.value, 361);
      for (var i = 0; i < 5; i++) {
        second(b, 16.7);
      }
      expect(b.value, greaterThan(500));
    });
  });

  test('has judged nothing before its first second past the start-up', () {
    final b = TileBudget(start: 500, min: 250, max: 1500);
    expect(b.judged, isFalse);
    second(b, 16.7);
    second(b, 16.7);
    expect(b.judged, isFalse);
    second(b, 16.7, limiting: false);
    expect(b.judged, isTrue);
    expect(b.value, 500);
  });

  test('stays within min and max', () {
    final low = warm(TileBudget(start: 260, min: 250, max: 1500));
    second(low, 40);
    expect(low.value, 250);
    final high = warm(TileBudget(start: 1490, min: 250, max: 1500));
    second(high, 8.3);
    expect(high.value, 1500);
  });

  test('a 60 Hz phone grows at its own refresh rate', () {
    final b = warm(TileBudget(start: 500, min: 250, max: 1500));
    second(b, 16.7);
    expect(b.value, 550);
  });

  test('uneven phone frames at 120 Hz do not count as slow', () {
    // Frames alternate 4 ms and 12.6 ms (8.3 ms on average), as phones
    // deliver them; the budget must grow, not drop to its minimum.
    final b = TileBudget(start: 500, min: 250, max: 1500)
      ..vsyncMs = TileBudget.periodFor(120);
    warm(b);
    for (var i = 0; i < 130; i++) {
      b.frame(i.isEven ? 4 : 12.6, rssBytes: 1, limiting: true, moved: false);
    }
    expect(b.value, 550);
  });

  test('a 120 Hz phone at 60 fps holds, below 50 fps it shrinks', () {
    final b = warm(TileBudget(start: 500, min: 250, max: 1500)..vsyncMs = 8.3);
    second(b, 16.7);
    expect(b.value, 500);
    second(b, 22);
    expect(b.value, 425);
  });

  test('refresh period stays within 60 to 144 Hz', () {
    expect(TileBudget.periodFor(120), closeTo(8.33, 0.01));
    expect(TileBudget.periodFor(30), closeTo(16.67, 0.01));
    expect(TileBudget.periodFor(240), closeTo(6.94, 0.01));
    expect(TileBudget.periodFor(0), closeTo(16.67, 0.01));
  });

  test('a uniformly slow device holds instead of growing', () {
    final b = warm(TileBudget(start: 500, min: 250, max: 1500));
    second(b, 24);
    expect(b.value, 500);
  });
}
