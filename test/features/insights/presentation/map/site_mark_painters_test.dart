import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/features/insights/domain/map/map_ring_records.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_arrow_painters.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_ring_painters.dart';

void main() {
  const band = (inner: 8.0, outer: 15.0);
  final july = List.filled(12, 0)..[6] = 5;

  MonthRingPart ring() => MonthRingPart(months: july, band: band);
  ArrowsPart arrows(
    SiteArrowStyle style,
    List<double> bearings, {
    int step = 0,
  }) => ArrowsPart(
    layerId: style == SiteArrowStyle.current ? kCurrentLayerId : kWindLayerId,
    style: style,
    color: MapDataColors.current,
    arrows: [for (final b in bearings) (bearing: b, step: step)],
    start: 26,
  );
  RoundMarkPart round([SiteArrowStyle style = SiteArrowStyle.current]) =>
      RoundMarkPart(
        layerId: style == SiteArrowStyle.current
            ? kCurrentLayerId
            : kWindLayerId,
        style: style,
        color: MapDataColors.current,
        start: 26,
      );

  test('a month ring is hit on its band and not inside or outside it', () {
    for (final rotation in [0.0, 1.0]) {
      for (final angle in [0.0, 1.0, 2.5, 4.0]) {
        Offset at(double r) => Offset.fromDirection(angle, r);
        expect(ring().hits(at(11), rotation), isTrue);
        expect(ring().hits(at(5), rotation), isFalse);
        expect(ring().hits(at(18), rotation), isFalse);
      }
    }
  });

  group('an arc of a few dives shows its color', () {
    /// How many pixels of [part]'s ink are exactly [color], at four times
    /// the size on screen.
    Future<int> pixelsOf(SiteMarkPart part, Color color) async {
      const scale = 4.0;
      const side = 320;
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder)..scale(scale);
      part.paint(canvas, const Offset(40, 40), 0, null);
      final picture = recorder.endRecording();
      final image = await picture.toImage(side, side);
      picture.dispose();
      final data = (await image.toByteData())!;
      image.dispose();
      final wanted = color.toARGB32();
      var count = 0;
      for (var i = 0; i < data.lengthInBytes; i += 4) {
        final rgba = data.getUint32(i);
        if (((rgba & 0xFF) << 24 | rgba >> 8) == wanted) count++;
      }
      return count;
    }

    // The ring at the smallest bubble and at the largest single one.
    for (final inner in [8.0, 30.0]) {
      final at = (inner: inner, outer: inner + kSiteRingThickness);

      test('with one buddy picked, ring at $inner', () async {
        final part = BuddyRingPart.share(
          share: 3 / 800,
          color: MapDataColors.categorical.first,
          band: at,
        );
        expect(
          await pixelsOf(part, MapDataColors.categorical.first),
          greaterThan(40),
        );
      });

      test('in the split ring, ring at $inner', () async {
        final part = BuddyRingPart.split(
          arcs: buddyArcs(
            const MapBuddySite(
              byBuddy: {'a': 700, 'b': 2, 'c': 1, 'd': 1},
              noBuddy: 96,
              dives: 800,
            ),
            ['a', 'b', 'c'],
          ),
          band: at,
        );
        for (final color in [
          ...MapDataColors.categorical.take(3),
          MapDataColors.other,
        ]) {
          expect(
            await pixelsOf(part, color),
            greaterThan(40),
            reason: '$color',
          );
        }
      });
    }
  });

  test('a tap on the ring under an arrow is the ring\'s', () {
    for (final on in [
      {kSeasonsLayerId, kCurrentLayerId},
      {...kSiteAnchoredLayerIds},
    ]) {
      final bands = siteBands(bubbleRadius: 6, on: on);
      final ring = (bands.buddies ?? bands.seasons)!;
      for (final style in SiteArrowStyle.values) {
        final part = ArrowsPart(
          layerId: kCurrentLayerId,
          style: style,
          color: MapDataColors.current,
          arrows: const [(bearing: 0, step: 2)],
          start: bands.arrowStart,
        );
        final lane = style == SiteArrowStyle.current
            ? -kSiteArrowLane
            : kSiteArrowLane;
        for (var d = ring.inner; d <= ring.outer; d += 0.5) {
          final onRing = Offset(lane, -math.sqrt(d * d - lane * lane));
          expect(part.hits(onRing, 0), isFalse, reason: '$on at $d');
        }
        // Its own tail still counts.
        expect(part.hits(Offset(lane, -bands.arrowStart), 0), isTrue);
      }
    }
  });

  test('an arrow is hit along its shaft and not beside it', () {
    final east = arrows(SiteArrowStyle.current, [90]);
    // East on the map, in the lane to the left of the way it points.
    expect(east.hits(const Offset(34, -kSiteArrowLane), 0), isTrue);
    expect(east.hits(const Offset(34, 20), 0), isFalse);
    expect(east.hits(const Offset(-34, 0), 0), isFalse);
    expect(east.hits(const Offset(10, -kSiteArrowLane), 0), isFalse);
  });

  test('current and wind on one bearing ride separate lanes', () {
    final current = arrows(SiteArrowStyle.current, [0], step: 2);
    final wind = arrows(SiteArrowStyle.wind, [0], step: 2);
    for (var along = 26.0; along <= 42; along += 2) {
      final currentLine = Offset(-kSiteArrowLane, -along);
      final windLine = Offset(kSiteArrowLane, -along);
      expect(current.hits(currentLine, 0), isTrue, reason: '$along');
      expect(wind.hits(windLine, 0), isTrue, reason: '$along');
      expect(current.hits(windLine, 0), isFalse, reason: '$along');
      expect(wind.hits(currentLine, 0), isFalse, reason: '$along');
    }
  });

  test('current and wind keep clear of each other at every pair of bearings, '
      'at the smallest bubble', () {
    final start = siteBands(
      bubbleRadius: 6,
      on: {kCurrentLayerId, kWindLayerId},
    ).arrowStart;
    ArrowsPart at(SiteArrowStyle style, double bearing) => ArrowsPart(
      layerId: style == SiteArrowStyle.current ? kCurrentLayerId : kWindLayerId,
      style: style,
      color: MapDataColors.current,
      arrows: [(bearing: bearing, step: 2)],
      start: start,
    );
    final current = at(SiteArrowStyle.current, 0);
    for (var bearing = 0.0; bearing < 360; bearing += 45) {
      final wind = at(SiteArrowStyle.wind, bearing);
      for (var along = start; along <= start + kSiteArrowLength; along++) {
        final point = Offset(-kSiteArrowLane, -along);
        expect(current.hits(point, 0), isTrue);
        expect(wind.hits(point, 0), isFalse, reason: '$bearing at $along');
      }
    }
  });

  test('the round mark stays at the top of the screen on a rotated map', () {
    const top = Offset(0, -34);
    // A marker turned a quarter clockwise with the map has the screen's top
    // on its left.
    const left = Offset(-34, 0);
    expect(round().hits(top, 0), isTrue);
    expect(round().hits(left, 0), isFalse);
    expect(round().hits(left, math.pi / 2), isTrue);
    expect(round().hits(top, math.pi / 2), isFalse);
  });

  test('the round marks of current and wind sit side by side', () {
    final current = round().centreFrom(0);
    final wind = round(SiteArrowStyle.wind).centreFrom(0);
    expect(current.dx, lessThan(0));
    expect(wind.dx, greaterThan(0));
    expect(round().hits(current, 0), isTrue);
    expect(round().hits(wind, 0), isFalse);
    expect(round(SiteArrowStyle.wind).hits(wind, 0), isTrue);
    expect(round(SiteArrowStyle.wind).hits(current, 0), isFalse);
  });

  test('a centre dot is hit at the centre', () {
    const dot = CentreDotPart(
      layerId: kSeasonsLayerId,
      color: MapDataColors.seasons,
    );
    expect(dot.hits(const Offset(3, 3), 0), isTrue);
    expect(dot.hits(const Offset(12, 0), 0), isFalse);
  });

  test('parts of the same data are equal, so a mark repaints only for new '
      'data', () {
    expect(ring(), ring());
    expect(
      ring(),
      isNot(MonthRingPart(months: List.filled(12, 1), band: band)),
    );
    expect(
      arrows(SiteArrowStyle.wind, [45]),
      arrows(SiteArrowStyle.wind, [45]),
    );
    expect(
      arrows(SiteArrowStyle.wind, [45]),
      isNot(arrows(SiteArrowStyle.wind, [90])),
    );
    expect(round(), round());
  });

  test('painting never throws', () {
    final parts = <SiteMarkPart>[
      MonthRingPart(months: List.filled(12, 0), band: band),
      ring(),
      const BuddyRingPart.split(
        arcs: [
          MapBuddyArc(
            kind: MapBuddyArcKind.noBuddy,
            count: 3,
            start: 0,
            sweep: 1,
          ),
        ],
        band: band,
      ),
      BuddyRingPart.split(
        arcs: buddyArcs(
          const MapBuddySite(byBuddy: {'a': 2, 'b': 1}, noBuddy: 1, dives: 3),
          ['a'],
        ),
        band: band,
      ),
      const BuddyRingPart.share(
        share: 0.25,
        color: MapDataColors.buddies,
        band: band,
      ),
      arrows(SiteArrowStyle.current, const []),
      for (final style in SiteArrowStyle.values)
        for (var step = 0; step < 3; step++)
          arrows(style, [45, 225], step: step),
      round(),
      const CentreDotPart(
        layerId: kSeasonsLayerId,
        color: MapDataColors.seasons,
      ),
    ];
    for (final part in parts) {
      for (final outline in [null, const Color(0xFF0000FF)]) {
        final recorder = PictureRecorder();
        part.paint(Canvas(recorder), const Offset(50, 50), 0.7, outline);
        recorder.endRecording().dispose();
      }
    }
  });
}
