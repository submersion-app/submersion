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
    MapLandmark at(String id, double lat, double lon) => MapLandmark(
      id: id,
      siteId: 's',
      siteName: 'Site',
      typeName: 'wreck',
      position: LatLng(lat, lon),
    );

    test('landmarks at one position share it, each with its own slot', () {
      final slots = landmarkSlots([
        at('b', 12.1, -68.2),
        at('a', 12.1, -68.2),
        at('c', 12.1, -68.2),
      ]);
      // In id order, whatever order they were read in.
      expect(slots, {
        'a': (slot: 0, of: 3),
        'b': (slot: 1, of: 3),
        'c': (slot: 2, of: 3),
      });
    });

    test('a few metres apart counts as one position; a few steps apart '
        'does not', () {
      // 0.00003 degrees of latitude is about 3 m, 0.0005 about 55 m.
      final slots = landmarkSlots([
        at('a', 12.1, -68.2),
        at('near', 12.10003, -68.2),
        at('far', 12.1005, -68.2),
      ]);
      expect(slots.keys, unorderedEquals(['a', 'near']));
    });

    test('a landmark alone, or no landmark, has no slot', () {
      expect(landmarkSlots(const []), isEmpty);
      expect(landmarkSlots([at('a', 12.1, -68.2)]), isEmpty);
    });

    test('either side of the date line is still one position', () {
      final slots = landmarkSlots([
        at('east', -17.0, 179.99999),
        at('west', -17.0, -179.99999),
      ]);
      expect(slots, hasLength(2));
    });
  });
}
