import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';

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
    expect(noSeasons.arrowStart, 17);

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

  test('sites merge sooner once two or more of the four are on', () {
    expect(siteClusterRadius({'sites'}), 36);
    expect(siteClusterRadius({'sites', 'density', 'trips'}), 36);
    for (final id in all) {
      expect(siteClusterRadius({'sites', id}), 36, reason: id);
    }
    expect(siteClusterRadius({kSeasonsLayerId, kWindLayerId}), 80);
    expect(siteClusterRadius({'sites', ...all}), 80);
  });

  test('layers of no band of their own change nothing', () {
    expect(
      siteBands(bubbleRadius: 6, on: {'sites', kSeasonsLayerId}),
      siteBands(bubbleRadius: 6, on: {kSeasonsLayerId}),
    );
  });
}
