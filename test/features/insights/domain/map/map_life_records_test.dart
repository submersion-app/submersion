import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/insights/domain/map/map_life_records.dart';
import 'package:submersion/features/media/domain/entities/media_map_placement.dart';

void main() {
  group('sightingMarkSize', () {
    test('runs from the smallest at the least to the largest at the '
        'most', () {
      expect(sightingMarkSize(1, 1, 101), kSightingMinSize);
      expect(sightingMarkSize(101, 1, 101), kSightingMaxSize);
    });

    test('follows the square root of the count between the limits', () {
      // A quarter of the way up in count is half way up in side.
      expect(
        sightingMarkSize(26, 1, 101),
        (kSightingMinSize + kSightingMaxSize) / 2,
      );
    });

    test('one site, or every site equal, takes the middle size', () {
      const middle = (kSightingMinSize + kSightingMaxSize) / 2;
      expect(sightingMarkSize(7, 7, 7), middle);
      expect(sightingMarkSize(1, 1, 1), middle);
    });

    test('a merged mark above the most takes the largest, never more', () {
      expect(sightingMarkSize(500, 1, 101), kSightingMaxSize);
      expect(sightingMarkSize(0, 1, 101), kSightingMinSize);
    });
  });

  group('buildMapPhotos', () {
    const pier = LatLng(12.08, -68.28);
    const reef = LatLng(12.2, -68.35);

    MediaMapPlacement photo(
      String id,
      LatLng at, {
      Set<String> dives = const {},
      DateTime? taken,
    }) => MediaMapPlacement(id: id, takenAt: taken, point: at, diveIds: dives);

    DateTime day(int d) => DateTime.utc(2025, 3, d);

    /// Every dive the fixtures name is in scope, with no filter on.
    const all = MapDiveScope({'d1', 'd2', 'd3', 'd4', 'in'}, filtered: false);

    test('with no filter every placement is kept, on a dive or not', () {
      final photos = buildMapPhotos(
        MediaMapPlacements([
          photo('a', pier, dives: {'d1'}),
          photo('b', reef),
        ], const []),
        all,
      );
      expect(photos.spots, hasLength(2));
      expect(photos.unplaced, 0);
    });

    test('with no filter a photo on a dive that is not in scope is kept, '
        'and that dive is not behind its spot', () {
      // A planned dive, or one excluded from statistics: the photo is the
      // diver's record, but View dives could not open that dive.
      final photos = buildMapPhotos(
        MediaMapPlacements([
          photo('a', pier, dives: {'excluded'}),
          photo('b', reef, dives: {'excluded', 'd1'}),
        ], const []),
        all,
      );
      expect(photos.spots, hasLength(2));
      final byCount = {for (final s in photos.spots) s.sampleIds.single: s};
      expect(byCount['a']!.diveIds, isEmpty);
      expect(byCount['b']!.diveIds, {'d1'});
    });

    test('with a filter, a placement is kept when any of its dives is in '
        'scope, and one with no dive is dropped', () {
      final photos = buildMapPhotos(
        MediaMapPlacements([
          photo('both', pier, dives: {'out', 'in'}),
          photo('out', pier, dives: {'out'}),
          photo('none', reef),
        ], const []),
        const MapDiveScope({'in'}, filtered: true),
      );
      expect(photos.spots.single.count, 1);
      expect(photos.spots.single.sampleIds, ['both']);
      // Only the dive in scope is behind the spot.
      expect(photos.spots.single.diveIds, {'in'});
    });

    test('placements at one position form one spot with its date range '
        'and dives', () {
      final photos = buildMapPhotos(
        MediaMapPlacements([
          photo('a', pier, dives: {'d1'}, taken: day(3)),
          photo('b', pier, dives: {'d2'}, taken: day(9)),
          photo('c', pier, dives: {'d1'}),
          // About ten centimetres away: the same spot.
          photo(
            'd',
            const LatLng(12.080001, -68.280001),
            dives: {'d3'},
            taken: day(5),
          ),
          photo('e', reef, dives: {'d4'}, taken: day(1)),
        ], const []),
        all,
      );
      expect(photos.spots, hasLength(2));
      final spot = photos.spots.first;
      expect(spot.count, 4);
      expect(spot.first, day(3));
      expect(spot.last, day(9));
      expect(spot.diveIds, {'d1', 'd2', 'd3'});
      // Newest first, undated last.
      expect(spot.sampleIds, ['b', 'd', 'a', 'c']);
      // The larger spot leads.
      expect(photos.spots.last.count, 1);
    });

    test('samples are the newest, capped', () {
      final photos = buildMapPhotos(
        MediaMapPlacements([
          for (var d = 1; d <= 9; d++) photo('p$d', pier, taken: day(d)),
        ], const []),
        all,
        samples: 3,
      );
      expect(photos.spots.single.count, 9);
      expect(photos.spots.single.sampleIds, ['p9', 'p8', 'p7']);
    });

    test('a spot with no dated item has no date range', () {
      final spot = buildMapPhotos(
        MediaMapPlacements([photo('a', pier)], const []),
        all,
      ).spots.single;
      expect(spot.first, isNull);
      expect(spot.last, isNull);
    });

    test('unplaced counts only rows the filter rule keeps', () {
      const placements = MediaMapPlacements([], [
        {'in'},
        {'out'},
        <String>{},
      ]);
      expect(buildMapPhotos(placements, all).unplaced, 3);
      expect(
        buildMapPhotos(
          placements,
          const MapDiveScope({'in'}, filtered: true),
        ).unplaced,
        1,
      );
    });

    test('a spot keeps its key when a photo joins it', () {
      final one = buildMapPhotos(
        MediaMapPlacements([photo('a', pier)], const []),
        all,
      );
      final two = buildMapPhotos(
        MediaMapPlacements([photo('a', pier), photo('b', pier)], const []),
        all,
      );
      expect(two.spots.single.key, one.spots.single.key);
    });
  });

  group('mergedMapPhotoSpot', () {
    MapPhotoSpot spot(
      double lon,
      int count, {
      DateTime? first,
      DateTime? last,
      Set<String> dives = const {},
      List<String> samples = const [],
    }) => MapPhotoSpot(
      position: LatLng(12.1, lon),
      count: count,
      first: first,
      last: last,
      diveIds: dives,
      sampleIds: samples,
    );
    final march = DateTime.utc(2025, 3, 1);
    final may = DateTime.utc(2025, 5, 1);
    final july = DateTime.utc(2025, 7, 1);

    test('no spot merges to nothing, and one spot is itself', () {
      expect(mergedMapPhotoSpot(const []), isNull);
      final one = spot(-68.3, 4, samples: const ['a']);
      expect(mergedMapPhotoSpot([one]), same(one));
    });

    test('several add their photos and dives and span all their dates', () {
      final merged = mergedMapPhotoSpot([
        spot(-68.3, 4, first: may, last: may, dives: const {'d1', 'd2'}),
        spot(-68.31, 6, first: march, last: july, dives: const {'d2', 'd3'}),
        spot(-68.32, 1),
      ])!;
      expect(merged.count, 11);
      expect(merged.first, march);
      expect(merged.last, july);
      expect(merged.diveIds, {'d1', 'd2', 'd3'});
    });

    test('samples come from the newest spots first, capped, with an '
        'undated spot last', () {
      final merged = mergedMapPhotoSpot([
        spot(-68.3, 2, samples: const ['none1', 'none2']),
        spot(-68.31, 2, last: march, samples: const ['old1', 'old2']),
        spot(-68.32, 2, last: july, samples: const ['new1', 'new2']),
      ], samples: 5)!;
      expect(merged.sampleIds, ['new1', 'new2', 'old1', 'old2', 'none1']);
    });

    test('the same spots in another order merge to the same samples', () {
      final a = spot(-68.3, 1, last: may, samples: const ['a']);
      final b = spot(-68.31, 1, last: may, samples: const ['b']);
      expect(
        mergedMapPhotoSpot([a, b])!.sampleIds,
        mergedMapPhotoSpot([b, a])!.sampleIds,
      );
    });

    test('a key of several spots names each of them', () {
      final a = spot(-68.3, 1), b = spot(-68.31, 1), c = spot(-68.32, 1);
      final key = mapPhotoSpotsKey([a.key, c.key]);
      expect(spotsForKey([a, b, c], key), [a, c]);
      expect(spotsForKey([a, b, c], b.key), [b]);
      expect(spotsForKey([a, b, c], 'nowhere'), isEmpty);
    });
  });
}
