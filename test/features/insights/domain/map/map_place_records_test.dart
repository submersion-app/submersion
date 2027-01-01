import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/insights/domain/map/map_place_records.dart';

void main() {
  group('fillMixOf', () {
    test('reads the mix ordered', () {
      expect(fillMixOf(o2: 21), MapFillMix.air);
      expect(fillMixOf(o2: 20, he: 0), MapFillMix.air);
      // Air is 20 to 22 and nitrox above 22, as the trip's gas ledger names
      // the same fill (GasMix).
      expect(fillMixOf(o2: 21.5, he: 0), MapFillMix.air);
      expect(fillMixOf(o2: 22, he: 0), MapFillMix.air);
      expect(fillMixOf(o2: 22.1, he: 0), MapFillMix.nitrox);
      expect(fillMixOf(o2: 32, he: 0), MapFillMix.nitrox);
      expect(fillMixOf(o2: 99, he: 0), MapFillMix.oxygen);
      expect(fillMixOf(o2: 100, he: 0), MapFillMix.oxygen);
      expect(fillMixOf(o2: 18, he: 45), MapFillMix.trimix);
      expect(fillMixOf(o2: 20, he: 80), MapFillMix.heliox);
      expect(fillMixOf(he: 30), MapFillMix.trimix);
    });

    test('falls back to the analysed mix only when none was ordered', () {
      expect(fillMixOf(analyzedO2: 32, analyzedHe: 0), MapFillMix.nitrox);
      // An analyser rarely reads air as exactly 21.
      expect(fillMixOf(analyzedO2: 21.3), MapFillMix.air);
      expect(fillMixOf(o2: 21, analyzedO2: 32), MapFillMix.air);
      expect(fillMixOf(he: 35, analyzedO2: 32), MapFillMix.trimix);
    });

    test('a mix that says nothing, or nothing usable, is unknown', () {
      expect(fillMixOf(), MapFillMix.unknown);
      expect(fillMixOf(o2: 0, he: 0), MapFillMix.unknown);
      expect(fillMixOf(o2: 120, he: 0), MapFillMix.unknown);
      expect(fillMixOf(o2: 15, he: 0), MapFillMix.unknown);
      expect(fillMixOf(o2: -3), MapFillMix.unknown);
      expect(fillMixOf(o2: double.nan), MapFillMix.unknown);
    });
  });

  test('a centre is sized by what the diver picked', () {
    const centre = MapDiveCentre(
      id: 'c',
      name: 'Centre',
      position: LatLng(1, 2),
      dives: 12,
      fills: 5,
      fillsByMix: {MapFillMix.nitrox: 5},
    );
    expect(centre.sizeValue(MapCentreSizeBy.dives), 12);
    expect(centre.sizeValue(MapCentreSizeBy.fills), 5);
    expect(centre.sizeValue(MapCentreSizeBy.same), 0);
  });

  test('the mixes of a centre are listed most first', () {
    const centre = MapDiveCentre(
      id: 'c',
      name: 'Centre',
      position: LatLng(1, 2),
      dives: 0,
      fills: 9,
      fillsByMix: {
        MapFillMix.air: 2,
        MapFillMix.nitrox: 6,
        MapFillMix.unknown: 1,
      },
    );
    expect(centre.mixesMostFirst, [
      (MapFillMix.nitrox, 6),
      (MapFillMix.air, 2),
      (MapFillMix.unknown, 1),
    ]);
  });

  group('landmarkSlots', () {
    MapLandmark at(
      String id,
      double lat,
      double lon, {
      String siteId = 's',
      LatLng? site,
    }) => MapLandmark(
      id: id,
      siteId: siteId,
      siteName: 'Site',
      typeName: 'wreck',
      position: LatLng(lat, lon),
      sitePosition: site,
    );

    // A 40 px mark at zoom 18, where a pixel is about 0.58 m at 12 N, and
    // a site whose own mark reaches 10 px from its position.
    Map<String, LandmarkSlot> slots(List<MapLandmark> landmarks) =>
        landmarkSlots(landmarks, closestZoom: 18, footprint: 40, siteReach: 10);

    test('landmarks at one position share it, each with its own slot', () {
      final placed = slots([
        at('b', 12.1, -68.2),
        at('a', 12.1, -68.2),
        at('c', 12.1, -68.2),
      ]);
      // In id order, whatever order they were read in.
      expect(placed.keys, unorderedEquals(['a', 'b', 'c']));
      expect(
        [
          for (final id in ['a', 'b', 'c']) placed[id]!.slot,
        ],
        [0, 1, 2],
      );
      expect(placed.values.map((s) => s.of).toSet(), {3});
      for (final place in placed.values) {
        expect(place.anchor.latitude, closeTo(12.1, 1e-7));
        expect(place.anchor.longitude, closeTo(-68.2, 1e-7));
      }
    });

    test('marks that would overlap at the closest zoom are set around one '
        'point between them; marks that would not keep their places', () {
      // 0.0001 degrees of latitude is about 11 m: 19 px at zoom 18, so one
      // 40 px mark would cover the other's centre. 0.0005 is about 55 m.
      final placed = slots([
        at('a', 12.1, -68.2),
        at('near', 12.1001, -68.2),
        at('far', 12.1006, -68.2),
      ]);
      expect(placed.keys, unorderedEquals(['a', 'near']));
      expect(placed['a']!.anchor, placed['near']!.anchor);
      expect(placed['a']!.anchor.latitude, closeTo(12.10005, 1e-6));
    });

    test('a chain of overlapping marks is one group', () {
      // Each about 17 m (29 px) from the next; the ends are 58 px apart.
      final placed = slots([
        at('a', 12.1, -68.2),
        at('b', 12.10015, -68.2),
        at('c', 12.1003, -68.2),
      ]);
      expect(placed.values.map((s) => s.of).toSet(), {3});
    });

    test('a mark that a group\'s ring would cover joins the group', () {
      // Clear of both marks of the pair (52 px from the nearer), but a
      // pair is set 20 px either side of its middle.
      final placed = slots([
        at('a', 12.1, -68.2),
        at('b', 12.1, -68.2),
        at('c', 12.1, -68.19972),
      ]);
      expect(placed.values.map((s) => s.of).toSet(), {3});
    });

    test('the closest zoom decides: the same marks part when the map can '
        'zoom further in', () {
      final pair = [at('a', 12.1, -68.2), at('near', 12.1001, -68.2)];
      Map<String, LandmarkSlot> atZoom(double zoom) =>
          landmarkSlots(pair, closestZoom: zoom, footprint: 40, siteReach: 10);
      expect(atZoom(18), hasLength(2));
      expect(atZoom(20), isEmpty);
    });

    test('a landmark alone, or no landmark, has no slot', () {
      expect(slots(const []), isEmpty);
      expect(slots([at('a', 12.1, -68.2)]), isEmpty);
    });

    group('a landmark and its own site', () {
      const site = LatLng(12.1, -68.2);

      test('a landmark marked on its site\'s position is set beside it, so '
          'the site keeps its centre', () {
        final placed = slots([at('a', 12.1, -68.2, site: site)]);
        final place = placed['a']!;
        expect((place.slot, place.of), (0, 1));
        expect(place.anchor.latitude, closeTo(12.1, 1e-7));
        expect(place.anchor.longitude, closeTo(-68.2, 1e-7));
        // The site's 10 px and half the mark's 40.
        expect(place.radius, 30);
      });

      test('two landmarks on their site sit either side of it, further out '
          'than they would sit from each other', () {
        final placed = slots([
          at('a', 12.1, -68.2, site: site),
          at('b', 12.1, -68.2, site: site),
        ]);
        expect(placed.values.map((s) => s.of).toSet(), {2});
        expect(placed.values.map((s) => s.radius).toSet(), {30});
        expect(landmarkRingRadius(2, 40), lessThan(30));
      });

      test('a ring already wide enough for its marks is wide enough for the '
          'site', () {
        final placed = slots([
          for (final id in ['a', 'b', 'c', 'd', 'e', 'f'])
            at(id, 12.1, -68.2, site: site),
        ]);
        expect(placed.values.map((s) => s.radius).toSet(), {
          landmarkRingRadius(6, 40),
        });
        expect(landmarkRingRadius(6, 40), greaterThan(30));
      });

      test('a landmark whose mark would reach its site is set around the '
          'site, which does not move', () {
        // About 11 m north: 19 px at this zoom.
        final placed = slots([at('a', 12.1001, -68.2, site: site)]);
        expect(placed['a']!.anchor.latitude, closeTo(12.1, 1e-7));
      });

      test('a landmark that zooming parts from its site keeps its place', () {
        // About 55 m north: 95 px.
        expect(slots([at('a', 12.1005, -68.2, site: site)]), isEmpty);
      });

      test('landmarks with no site position are set as before', () {
        final placed = slots([at('a', 12.1, -68.2), at('b', 12.1, -68.2)]);
        expect(placed.values.map((s) => s.radius).toSet(), {
          landmarkRingRadius(2, 40),
        });
      });

      test('each site keeps its own landmarks', () {
        const other = LatLng(13.5, -68.2);
        final placed = slots([
          at('a', 12.1, -68.2, site: site),
          at('b', 13.5, -68.2, siteId: 't', site: other),
        ]);
        expect(placed['a']!.anchor.latitude, closeTo(12.1, 1e-7));
        expect(placed['b']!.anchor.latitude, closeTo(13.5, 1e-7));
        expect(placed.values.map((s) => s.of).toSet(), {1});
      });
    });

    test('either side of the date line is still one position', () {
      final placed = slots([
        at('east', -17.0, 179.99999),
        at('west', -17.0, -179.99999),
      ]);
      expect(placed, hasLength(2));
    });
  });
}
