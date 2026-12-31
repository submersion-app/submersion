import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/planner/presentation/chart/stop_tag_layouter.dart';

void main() {
  const bounds = Rect.fromLTWH(0, 0, 400, 300);
  const tag = Size(44, 16);

  test('single tag sits just right and below its anchor', () {
    final rects = StopTagLayouter.layout(
      anchors: const [Offset(100, 100)],
      sizes: const [tag],
      bounds: bounds,
    );
    expect(rects.single.left, 106);
    expect(rects.single.top, 104);
  });

  test('dense stops never overlap and stay in bounds (15-stop trimix)', () {
    // 15 stops on a shallow staircase - anchors 12 px apart vertically,
    // tags 16 px tall: naive placement must collide.
    final anchors = [
      for (var i = 0; i < 15; i++) Offset(200 + i * 8.0, 60 + i * 12.0),
    ];
    final rects = StopTagLayouter.layout(
      anchors: anchors,
      sizes: List.filled(15, tag),
      bounds: bounds,
    );
    expect(rects.length, 15);
    for (var i = 0; i < rects.length; i++) {
      expect(rects[i].left, greaterThanOrEqualTo(bounds.left));
      expect(rects[i].right, lessThanOrEqualTo(bounds.right));
      expect(rects[i].top, greaterThanOrEqualTo(bounds.top));
      expect(rects[i].bottom, lessThanOrEqualTo(bounds.bottom));
      for (var j = i + 1; j < rects.length; j++) {
        expect(
          rects[i].overlaps(rects[j]),
          isFalse,
          reason: 'tag $i overlaps tag $j',
        );
      }
    }
  });

  test('tag near the right edge is pulled inside the bounds', () {
    final rects = StopTagLayouter.layout(
      anchors: const [Offset(395, 50)],
      sizes: const [tag],
      bounds: bounds,
    );
    expect(rects.single.right, lessThanOrEqualTo(bounds.right));
  });

  test('tags stay within vertical bounds even when forced to flip above', () {
    // Overcrowd a single column anchored near the top: the ladder fills the
    // column, the row along the bottom fills, and the rest take the free
    // spots left anywhere in the plot. None may paint past an edge.
    final anchors = [for (var i = 0; i < 40; i++) const Offset(200, 8)];
    final rects = StopTagLayouter.layout(
      anchors: anchors,
      sizes: List.filled(40, tag),
      bounds: bounds,
    );
    for (final r in rects) {
      expect(r.top, greaterThanOrEqualTo(bounds.top));
      expect(r.bottom, lessThanOrEqualTo(bounds.bottom));
    }
  });

  group('crowded stops ladder in depth order (#5292)', () {
    // The 14 stops of a 100 m trimix plan on a 1000 px chart, deepest
    // first, as the chart anchors them: where each stop ends.
    const plot = Rect.fromLTRB(44, 12, 788, 436);
    const anchors = [
      Offset(183, 185),
      Offset(192, 162),
      Offset(207, 151),
      Offset(221, 139),
      Offset(240, 128),
      Offset(269, 116),
      Offset(298, 105),
      Offset(322, 93),
      Offset(341, 81),
      Offset(374, 70),
      Offset(422, 58),
      Offset(489, 47),
      Offset(580, 35),
      Offset(738, 24),
    ];
    final sizes = List.filled(anchors.length, const Size(45, 17));
    List<Rect> lay() =>
        StopTagLayouter.layout(anchors: anchors, sizes: sizes, bounds: plot);

    test('no tag overlaps another and every tag stays in the plot', () {
      final rects = lay();
      for (var i = 0; i < rects.length; i++) {
        expect(plot.contains(rects[i].topLeft), isTrue);
        expect(rects[i].bottom, lessThanOrEqualTo(plot.bottom));
        for (var j = i + 1; j < rects.length; j++) {
          expect(rects[i].overlaps(rects[j]), isFalse, reason: '$i and $j');
        }
      }
    });

    test('each tag keeps its own stop\'s column', () {
      final rects = lay();
      for (var i = 0; i < rects.length; i++) {
        final home = StopTagLayouter.naturalRect(
          anchor: anchors[i],
          size: sizes[i],
          bounds: plot,
        );
        expect(rects[i].left, home.left, reason: 'tag $i');
      }
    });

    test('a deeper tag is never above a shallower one it shares room with', () {
      final rects = lay();
      for (var i = 0; i < rects.length; i++) {
        for (var j = i + 1; j < rects.length; j++) {
          final shareColumns =
              rects[i].left < rects[j].right && rects[j].left < rects[i].right;
          if (!shareColumns) continue;
          expect(
            rects[i].top,
            greaterThanOrEqualTo(rects[j].bottom),
            reason: 'tag $i (deeper) sits above tag $j',
          );
        }
      }
    });

    test('a tag with room keeps its spot beside its stop', () {
      final rects = lay();
      // The shallow stops are far apart: nothing moves them.
      for (var i = 10; i < anchors.length - 1; i++) {
        expect(rects[i].topLeft, anchors[i] + const Offset(6, 4));
      }
    });

    test('only a tag moved off its spot needs a leader to its stop', () {
      final rects = lay();
      final leaders = [
        for (var i = 0; i < rects.length; i++)
          StopTagLayouter.needsLeader(
            anchor: anchors[i],
            rect: rects[i],
            bounds: plot,
          ),
      ];
      // The deep, crowded stops step down; the roomy shallow ones do not,
      // and neither does the last, pulled in from the right edge.
      expect(leaders.first, isTrue);
      expect(leaders.sublist(10), everyElement(isFalse));
    });
  });

  test(
    'on a phone-width chart the same plan\'s tags stay apart and in order',
    () {
      // The plan above on a 390 px full-screen chart: the stops are a few
      // pixels apart, so most tags have to step down.
      const plot = Rect.fromLTRB(44, 12, 378, 276);
      const anchors = [
        Offset(106, 120),
        Offset(111, 106),
        Offset(117, 98),
        Offset(124, 91),
        Offset(132, 84),
        Offset(145, 77),
        Offset(158, 70),
        Offset(169, 62),
        Offset(177, 55),
        Offset(192, 48),
        Offset(214, 41),
        Offset(244, 34),
        Offset(285, 26),
        Offset(356, 19),
      ];
      final rects = StopTagLayouter.layout(
        anchors: anchors,
        sizes: List.filled(anchors.length, const Size(45, 17)),
        bounds: plot,
      );
      for (var i = 0; i < rects.length; i++) {
        expect(rects[i].top, greaterThanOrEqualTo(plot.top));
        expect(rects[i].bottom, lessThanOrEqualTo(plot.bottom));
        expect(rects[i].right, lessThanOrEqualTo(plot.right));
        for (var j = i + 1; j < rects.length; j++) {
          expect(rects[i].overlaps(rects[j]), isFalse, reason: '$i and $j');
          final shareColumns =
              rects[i].left < rects[j].right && rects[j].left < rects[i].right;
          if (shareColumns) {
            expect(rects[i].top, greaterThanOrEqualTo(rects[j].bottom));
          }
        }
      }
    },
  );

  test('of two stops at one depth, the later one\'s tag goes higher', () {
    // 40 stops, past the length where List.sort is insertion sort, with a
    // gas-switch stop and the deco stop after it sharing each depth.
    final anchors = [
      for (var i = 0; i < 40; i++) Offset(60 + i * 8.0, 280 - (i ~/ 2) * 12.0),
    ];
    final rects = StopTagLayouter.layout(
      anchors: anchors,
      sizes: List.filled(anchors.length, const Size(20, 8)),
      bounds: const Rect.fromLTWH(0, 0, 1000, 1000),
    );
    for (var i = 0; i < anchors.length; i += 2) {
      expect(
        rects[i].top,
        greaterThanOrEqualTo(rects[i + 1].bottom),
        reason: 'stops $i and ${i + 1}',
      );
    }
  });

  test('a plan whose tags fit lays them out as before', () {
    const anchors = [Offset(100, 200), Offset(200, 150), Offset(300, 100)];
    final rects = StopTagLayouter.layout(
      anchors: anchors,
      sizes: List.filled(3, tag),
      bounds: bounds,
    );
    expect(rects, [
      for (final a in anchors) Rect.fromLTWH(a.dx + 6, a.dy + 4, 44, 16),
    ]);
  });

  test('a ladder that reaches the bottom carries on along it', () {
    // 7 stops crowded just above the bottom edge: four tags step down to
    // it, and the three deepest carry on along it beside the column.
    final anchors = [
      for (var i = 0; i < 7; i++) Offset(120 + i * 2.0, 250 - i * 3.0),
    ];
    final rects = StopTagLayouter.layout(
      anchors: anchors,
      sizes: List.filled(7, tag),
      bounds: bounds,
    );
    for (final r in rects.take(3)) {
      expect(r.bottom, bounds.bottom);
    }
    // Deeper tags further along the row, all right of the ladder.
    final ladderRight = rects.skip(3).map((r) => r.right).reduce(math.max);
    expect(rects[2].left, greaterThan(ladderRight));
    expect(rects[1].left, greaterThan(rects[2].right));
    expect(rects[0].left, greaterThan(rects[1].right));
  });

  test('a plot with no room left still never overlaps two tags', () {
    // 12 stops crowded just above the bottom edge of a narrow plot: the
    // ladder and the row along the bottom both run out of room, and the
    // last tags take the nearest free spot anywhere in the plot.
    final anchors = [
      for (var i = 0; i < 12; i++) Offset(120 + i * 2.0, 250 - i * 3.0),
    ];
    final rects = StopTagLayouter.layout(
      anchors: anchors,
      sizes: List.filled(12, tag),
      bounds: bounds,
    );
    for (var i = 0; i < rects.length; i++) {
      expect(rects[i].bottom, lessThanOrEqualTo(bounds.bottom));
      expect(rects[i].right, lessThanOrEqualTo(bounds.right));
      for (var j = i + 1; j < rects.length; j++) {
        expect(rects[i].overlaps(rects[j]), isFalse, reason: '$i and $j');
      }
    }
  });

  test('a crowded plot with room somewhere still finds it', () {
    // Four tags anchored together at the left of a small plot: the column
    // and the bottom row fill, and the last tag must find the free room on
    // the right rather than keep a spot that covers another tag.
    const plot = Rect.fromLTWH(0, 0, 100, 60);
    const anchors = [
      Offset(0, 20),
      Offset(0, 18),
      Offset(0, 16),
      Offset(5, 14),
    ];
    final rects = StopTagLayouter.layout(
      anchors: anchors,
      sizes: List.filled(anchors.length, const Size(30, 15)),
      bounds: plot,
    );
    for (var i = 0; i < rects.length; i++) {
      expect(rects[i].left, greaterThanOrEqualTo(plot.left));
      expect(rects[i].right, lessThanOrEqualTo(plot.right));
      expect(rects[i].top, greaterThanOrEqualTo(plot.top));
      expect(rects[i].bottom, lessThanOrEqualTo(plot.bottom));
      for (var j = i + 1; j < rects.length; j++) {
        expect(rects[i].overlaps(rects[j]), isFalse, reason: '$i and $j');
      }
    }
  });

  test('free room off the half-tag grid is still found', () {
    // A narrow tag on the left and a wide one on the right leave room for
    // the last tag only with its left edge between 5 and 8, which no grid of
    // half a tag from the plot's edge reaches.
    const plot = Rect.fromLTWH(0, 0, 100, 15);
    final rects = StopTagLayouter.layout(
      anchors: const [Offset(-6, 0), Offset(34, 1), Offset(44, 2)],
      sizes: const [Size(3, 15), Size(60, 15), Size(30, 15)],
      bounds: plot,
    );
    expect(rects[2].left, closeTo(8, 0.01));
    for (var i = 0; i < rects.length; i++) {
      for (var j = i + 1; j < rects.length; j++) {
        expect(rects[i].overlaps(rects[j]), isFalse, reason: '$i and $j');
      }
    }
  });

  test('the last-resort search keeps clear of the rects it must avoid', () {
    // The same crowding on a taller plot, with a gas-switch pill across the
    // top of the free room: the tag takes the free room below the pill.
    const plot = Rect.fromLTWH(0, 0, 100, 32);
    const gasPill = Rect.fromLTWH(0, 0, 40, 12);
    final rects = StopTagLayouter.layout(
      anchors: const [Offset(-6, 0), Offset(34, 1), Offset(44, 2)],
      sizes: const [Size(3, 32), Size(60, 32), Size(30, 15)],
      bounds: plot,
      avoid: const [gasPill],
    );
    expect(rects[2].overlaps(gasPill), isFalse);
    expect(rects[2].overlaps(rects[1]), isFalse);
    expect(rects[2].bottom, lessThanOrEqualTo(plot.bottom));
  });

  test('a leader meets its tag at the point nearest the stop', () {
    const rect = Rect.fromLTWH(100, 100, 40, 16);
    Offset end(Offset anchor) =>
        StopTagLayouter.leaderEnd(anchor: anchor, rect: rect);
    // Beside the tag, above and left of it, and under it.
    expect(end(const Offset(90, 108)), const Offset(100, 108));
    expect(end(const Offset(90, 80)), const Offset(100, 100));
    expect(end(const Offset(120, 108)), const Offset(120, 108));
  });

  test('a full plot covers as little of another tag as it can', () {
    // One more tag than the crowded case above: once four are placed no
    // free spot is left, so the last tag must not land on top of another.
    const plot = Rect.fromLTWH(0, 0, 100, 60);
    final rects = StopTagLayouter.layout(
      anchors: const [
        Offset(0, 20),
        Offset(0, 18),
        Offset(0, 16),
        Offset(10, 14),
        Offset(5, 12),
      ],
      sizes: List.filled(5, const Size(30, 15)),
      bounds: plot,
    );
    for (var i = 0; i < rects.length; i++) {
      expect(rects[i].right, lessThanOrEqualTo(plot.right + 0.01));
      expect(rects[i].bottom, lessThanOrEqualTo(plot.bottom + 0.01));
      for (var j = i + 1; j < rects.length; j++) {
        final shared = rects[i].intersect(rects[j]);
        final covered = shared.width > 0 && shared.height > 0
            ? shared.width * shared.height
            : 0.0;
        // Well under half a 30x15 tag.
        expect(covered, lessThan(30 * 15 / 2), reason: '$i and $j');
      }
    }
  });
}
