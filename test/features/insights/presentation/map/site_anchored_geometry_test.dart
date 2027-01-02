import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_arrow_painters.dart';

void main() {
  const all = {kSeasonsLayerId, kBuddiesLayerId, kCurrentLayerId, kWindLayerId};

  test('bands close up', () {
    final full = siteBands(bubbleRadius: 6, on: all);
    expect(full.seasons, (inner: 8.0, outer: 15.0));
    expect(full.buddies, (inner: 17.0, outer: 24.0));
    expect(full.arrowStart, 26);
    expect(full.outer, 42);
    expect(full.extent, 92);

    final noSeasons = siteBands(
      bubbleRadius: 6,
      on: all.difference({kSeasonsLayerId}),
    );
    expect(noSeasons.seasons, isNull);
    expect(noSeasons.buddies, (inner: 8.0, outer: 15.0));
    // Current and Wind are both on, so their arrows start no nearer than
    // where their lanes stop meeting.
    expect(noSeasons.arrowStart, 22);

    final currentOnly = siteBands(bubbleRadius: 6, on: {kCurrentLayerId});
    expect(currentOnly.arrowStart, 8);
    expect(currentOnly.outer, 24);

    final seasonsOnly = siteBands(bubbleRadius: 6, on: {kSeasonsLayerId});
    expect(seasonsOnly.outer, 15);
  });

  test('a large bubble pushes every band out', () {
    final bands = siteBands(bubbleRadius: 28, on: all);
    expect(bands.outer, 64);
    expect(bands.extent, 136);
  });

  int distance(Set<String> on, {double? largest = kSiteBubbleMaxRadius}) =>
      siteClusterRadius(on, largestBubble: largest);

  test('sites merge sooner once two or more of the four are on', () {
    expect(distance({'sites'}), 36);
    expect(distance({'sites', 'density', 'trips'}), 36);
    for (final id in [kSeasonsLayerId, kBuddiesLayerId]) {
      expect(distance({'sites', id}), 36, reason: id);
    }
    expect(distance({'sites', kSeasonsLayerId, kBuddiesLayerId}), 80);
  });

  test('one arrow layer beside bubbles is enough to merge sites sooner, so no '
      'bubble covers the arrow of the next', () {
    for (final id in [kCurrentLayerId, kWindLayerId]) {
      expect(distance({'sites', id}), 100, reason: id);
      expect(distance({'sites', id}, largest: 10), 64, reason: id);
      // No bubbles to be covered by.
      expect(distance({id}, largest: null), 36, reason: id);
    }
    expect(distance({...all}, largest: null), 92);
  });

  test('with arrows among them, sites merge once the marks of two of the '
      'largest would meet', () {
    expect(distance({'sites', ...all}), 136);
    expect(distance({'sites', ...all}, largest: 10), 100);
    expect(distance({'sites', kCurrentLayerId, kWindLayerId}), 100);
    expect(distance({'sites', kSeasonsLayerId, kWindLayerId}), 118);
    // Never nearer than without arrows.
    expect(distance({kSeasonsLayerId, kWindLayerId}, largest: 6), 80);
  });

  test("no arrow of a site that stays apart reaches another's", () {
    ArrowsPart arrows(SiteArrowStyle style, double start) => ArrowsPart(
      layerId: style.name,
      style: style,
      color: const Color(0xFF000000),
      arrows: [
        for (var bearing = 0; bearing < 360; bearing += 45)
          (bearing: bearing.toDouble(), step: 2),
      ],
      start: start,
    );
    for (final on in [
      all,
      {kCurrentLayerId, kWindLayerId},
      {kSeasonsLayerId, kCurrentLayerId},
      {kCurrentLayerId},
    ]) {
      for (final radius in [6.0, 10.0, 28.0]) {
        final bands = siteBands(bubbleRadius: radius, on: on);
        final parts = [
          for (final style in SiteArrowStyle.values)
            arrows(style, bands.arrowStart),
        ];
        final apart = distance(on, largest: radius).toDouble();
        for (var way = 0; way < 360; way += 3) {
          final other = Offset.fromDirection(way * math.pi / 180, apart);
          for (var tap = 0; tap < 360; tap++) {
            for (final reach in [bands.arrowStart + 8, bands.outer]) {
              final at = Offset.fromDirection(tap * math.pi / 180, reach);
              if (!parts.any((p) => p.hits(at, 0))) continue;
              expect(
                parts.any((p) => p.hits(at - other, 0)),
                isFalse,
                reason: '$on, bubble $radius, the other site at $way, tap $tap',
              );
            }
          }
        }
      }
    }
  });

  test('the closest zoom parts at least the sites it parts at the usual '
      'distance', () {
    double closest(Set<String> on) => siteClosestZoom(distance(on));
    expect(closest({'sites', kSeasonsLayerId}), 14);
    expect(closest({'sites', kCurrentLayerId}), 16);
    expect(closest({...all}), 16);
    // Pixels double with each zoom step.
    double metresToMerge(Set<String> on) =>
        distance(on) / math.pow(2, closest(on));
    for (final on in [
      all,
      {kCurrentLayerId},
    ]) {
      expect(metresToMerge(on), lessThanOrEqualTo(metresToMerge({'sites'})));
    }
  });

  test('layers of no band of their own change nothing', () {
    expect(
      siteBands(bubbleRadius: 6, on: {'sites', kSeasonsLayerId}),
      siteBands(bubbleRadius: 6, on: {kSeasonsLayerId}),
    );
  });
}
