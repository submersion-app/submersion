import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/geocoding/sea_area_index.dart';
import 'package:submersion/core/services/geocoding/water_evidence.dart';

/// What a position says about its water (issue #6387).
void main() {
  group('a sea of the bundled table', () {
    late SeaAreaIndex seas;

    setUpAll(() {
      seas = SeaAreaIndex.fromJson(
        jsonDecode(File('assets/data/sea_areas.json').readAsStringSync())
            as Map<String, dynamic>,
      );
    });

    WaterEvidence at(double latitude, double longitude) => waterEvidenceOfSea(
      seas.areaAt(latitude, longitude)!,
      latitude,
      longitude,
    );

    test('every sea classified by name is in the table', () {
      expect({
        for (final area in seas.areas) area.name,
      }, containsAll(classifiedSeaNames));
    });

    test('the Red Sea is salt and holds the point', () {
      expect(
        at(24, 36),
        const WaterEvidence(type: WaterType.salt, isSea: true, contained: true),
      );
    });

    test('the Baltic and the Black Sea are brackish', () {
      expect(at(56, 18.5).type, WaterType.brackish);
      expect(at(43, 34).type, WaterType.brackish);
    });

    test('the Kattegat is a sea of no one kind', () {
      final water = at(56.8, 11.5);
      expect(water.type, isNull);
      expect(water.isSea, isTrue);
    });

    test('inland water inside a sea of the table is of no known kind', () {
      for (final (name, latitude, longitude) in [
        ('Lake Ladoga', 60.8, 31.5),
        ('Lake Onega', 61.7, 35.5),
        ('the St. Lawrence at Montreal', 45.5, -73.5),
        ('Lake Maracaibo', 9.8, -71.5),
        ('Gatun Lake', 9.2, -79.9),
        ('the IJsselmeer', 52.8, 5.4),
        ('the IJsselmeer off Makkum', 53.055, 5.38),
        ('the Markermeer at Hoorn', 52.62, 5.04),
        ('the IJmeer', 52.36, 5.02),
        ('the Hollands Diep', 51.70, 4.55),
        ('the Potomac at Washington', 38.85, -77.03),
        ('the Delaware at Philadelphia', 39.9, -75.13),
        ('Lake Pontchartrain', 30.2, -90.1),
      ]) {
        expect(at(latitude, longitude).type, isNull, reason: name);
      }
    });

    test('a sea is never certain before it is confirmed', () {
      expect(at(24, 36).isCertain, isFalse);
      expect(at(24, 36).canBeConfirmed, isTrue);
    });

    test('a sea of no known kind can still be asked about', () {
      // A tagged lake there says what the sea cannot.
      expect(at(56.8, 11.5).canBeConfirmed, isTrue);
      expect(at(52.8, 5.4).canBeConfirmed, isTrue);
    });

    test('no fresh-water site of the catalogue is taken for the sea', () {
      // What is left after the inland waters: a pool, which its site type
      // stops.
      final catalogue =
          jsonDecode(File('assets/data/site_catalogue.json').readAsStringSync())
              as Map<String, dynamic>;
      final sites = (catalogue['sites'] as List).cast<Map<String, dynamic>>();
      final wrong = [
        for (final site in sites)
          if (site['water_type'] == 'fresh' && site['lat'] != null)
            if (seas.areaAt(
                  (site['lat'] as num).toDouble(),
                  (site['lon'] as num).toDouble(),
                )
                case final hit? when hit.contained)
              if (waterEvidenceOfSea(
                    hit,
                    (site['lat'] as num).toDouble(),
                    (site['lon'] as num).toDouble(),
                  ).type !=
                  null)
                site['types'],
      ];
      expect(wrong, [
        ['pool'],
      ]);
    });

    test('a lake far inland is in no sea', () {
      expect(seas.areaAt(47.02, 8.40), isNull);
    });
  });

  group('confirming a sea', () {
    const sea = WaterEvidence(
      type: WaterType.salt,
      isSea: true,
      contained: true,
    );
    WaterEvidence confirm(Map<String, dynamic> json) =>
        confirmSea(sea, json, 47, 8);
    Map<String, dynamic> water(Object? outline, {String? salt}) => {
      'class': 'water',
      'type': 'lake',
      'geojson': outline,
      'extratags': {'salt': ?salt},
    };

    test('nothing there, land or a bay leave it certain', () {
      for (final json in <Map<String, dynamic>>[
        {'error': 'Unable to geocode'},
        {'class': 'natural', 'type': 'peak'},
        {'class': 'natural', 'type': 'bay', 'geojson': _around},
        water(_square(20, 20)),
      ]) {
        expect(confirm(json).isCertain, isTrue, reason: '$json');
        expect(confirm(json).type, WaterType.salt);
      }
    });

    test('a lake that holds the position is not the sea', () {
      expect(confirm(water(_around)).type, isNull);
      expect(confirm(water(_around)).isCertain, isFalse);
    });

    test('inland water that cannot be ruled out leaves it open', () {
      const line = {
        'type': 'LineString',
        'coordinates': [
          [7.0, 47.0],
          [9.0, 47.0],
        ],
      };
      for (final json in <Map<String, dynamic>>[
        {'class': 'waterway', 'type': 'river', 'geojson': line},
        {'class': 'waterway', 'type': 'river', 'geojson': _around},
        {'class': 'natural', 'type': 'water', 'geojson': _around},
        water(null),
        water(const {'type': 'Polygon', 'coordinates': 'none'}),
        water(const {'type': 'Polygon', 'coordinates': <Object?>[]}),
        water(const {
          'type': 'Polygon',
          'coordinates': [
            [
              [7.0, 46.0],
              ['x'],
            ],
          ],
        }),
      ]) {
        expect(confirm(json).isCertain, isFalse, reason: '$json');
        expect(confirm(json).type, isNull, reason: '$json');
      }
      expect(
        confirm({
          'class': 'waterway',
          'type': 'river',
          'geojson': _square(20, 20),
        }).isCertain,
        isTrue,
      );
    });

    test('a tagged lake that holds it speaks for itself', () {
      final lake = confirm(water(_around, salt: 'no'));
      expect(lake.type, WaterType.fresh);
      expect(lake.isCertain, isTrue);
    });

    test('it does so where the sea is only near or of no known kind', () {
      for (final found in const [
        WaterEvidence(type: WaterType.salt, isSea: true, contained: false),
        WaterEvidence(type: null, isSea: true, contained: true),
      ]) {
        final lake = confirmSea(found, water(_around, salt: 'no'), 47, 8);
        expect(lake.type, WaterType.fresh, reason: '$found');
        expect(lake.isCertain, isTrue, reason: '$found');
      }
    });

    test('a sea that is only near is never certain', () {
      const near = WaterEvidence(
        type: WaterType.salt,
        isSea: true,
        contained: false,
      );
      final asked = confirmSea(near, {'error': 'Unable to geocode'}, 47, 8);
      expect(asked.type, WaterType.salt);
      expect(asked.isCertain, isFalse);
      expect(asked.canBeConfirmed, isFalse, reason: 'it has been asked');
    });

    test('salt=yes does not turn a brackish sea into salt water', () {
      // The tag knows yes and no only, so brackish water carries yes.
      const brackish = WaterEvidence(
        type: WaterType.brackish,
        isSea: true,
        contained: true,
      );
      final lagoon = confirmSea(brackish, water(_around, salt: 'yes'), 47, 8);
      expect(lagoon.type, WaterType.brackish);
      expect(lagoon.isCertain, isFalse, reason: 'a lagoon may differ');

      final bay = confirmSea(
        brackish,
        {
          'class': 'natural',
          'type': 'bay',
          'geojson': _around,
          'extratags': {'salt': 'yes'},
        },
        47,
        8,
      );
      expect(bay.type, WaterType.brackish);
      expect(bay.isCertain, isTrue);

      expect(
        confirmSea(brackish, water(_around, salt: 'no'), 47, 8).type,
        WaterType.fresh,
      );
    });

    test('a position just outside a simplified outline is not ruled out', () {
      // The outline may cut a shore off by its tolerance, and a dive is
      // often recorded on the shore.
      for (final (edge, certain) in [
        (0.0005, false),
        (0.0015, false),
        (0.003, true),
      ]) {
        final beside = confirm(water(_square(8 + edge, 46)));
        expect(beside.isCertain, certain, reason: '$edge degrees away');
        expect(beside.type, certain ? WaterType.salt : null);
      }
    });

    test('an island in a lake is not the sea', () {
      final island = {
        'type': 'Polygon',
        'coordinates': [
          ...(_square(7, 46)['coordinates']! as List),
          ...(_square(7.5, 46.5, 1)['coordinates']! as List),
        ],
      };
      expect(confirm(water(island)).type, isNull);
      expect(confirm(water(island)).isCertain, isFalse);
    });

    test('the outline is asked for only where it decides', () {
      const bay = {'class': 'natural', 'type': 'bay'};
      expect(outlineDecides(water(null)), isTrue);
      expect(outlineDecides({'class': 'waterway', 'type': 'river'}), isTrue);
      expect(
        outlineDecides({
          ...bay,
          'extratags': {'salt': 'no'},
        }),
        isTrue,
      );
      expect(outlineDecides(bay), isFalse);
      expect(
        outlineDecides({
          ...bay,
          'extratags': {'salt': 'yes'},
        }),
        isFalse,
      );
      expect(outlineDecides({'class': 'natural', 'type': 'peak'}), isFalse);
      expect(outlineDecides({'error': 'Unable to geocode'}), isFalse);
    });
  });

  group('a feature on OpenStreetMap', () {
    Map<String, dynamic> lake({
      Object? salt = 'no',
      Object? outline = _around,
    }) => {
      'class': 'water',
      'type': 'lake',
      'name': 'A lake',
      'geojson': outline,
      'extratags': {'salt': ?salt},
    };

    WaterEvidence? of(Map<String, dynamic> json) =>
        waterEvidenceOfFeature(json, 47, 8);

    test('salt=no is fresh and salt=yes is salt', () {
      expect(
        of(lake()),
        const WaterEvidence(
          type: WaterType.fresh,
          isSea: false,
          contained: true,
        ),
      );
      expect(of(lake(salt: 'yes'))!.type, WaterType.salt);
    });

    test('no tag, another value or no tags at all say nothing', () {
      expect(of(lake(salt: null)), isNull);
      expect(of(lake(salt: 'sometimes')), isNull);
      expect(of({...lake(), 'extratags': null}), isNull);
      expect(of({'error': 'Unable to geocode'}), isNull);
    });

    test('a hill with a salt tag is no water', () {
      expect(of({...lake(), 'class': 'natural', 'type': 'hill'}), isNull);
    });

    test('a feature beside the point does not hold it', () {
      expect(of(lake(outline: _square(8.5, 48)))!.contained, isFalse);
    });

    test('the outline counts, not the box around it', () {
      // A lake along the diagonal: the point lies in its box, beside it.
      const diagonal = {
        'type': 'Polygon',
        'coordinates': [
          [
            [7, 46],
            [7.2, 46],
            [9, 48],
            [8.8, 48],
            [7, 46],
          ],
        ],
      };
      final json = lake(outline: diagonal);
      expect(waterEvidenceOfFeature(json, 47.8, 7.2)!.contained, isFalse);
      expect(waterEvidenceOfFeature(json, 47, 8)!.contained, isTrue);
    });

    test('an island in the lake is not the lake', () {
      final island = {
        'type': 'Polygon',
        'coordinates': [
          ...(_square(7, 46)['coordinates']! as List),
          ...(_square(7.5, 46.5, 1)['coordinates']! as List),
        ],
      };
      expect(of(lake(outline: island))!.contained, isFalse);
    });

    test('one part of a lake in several is enough', () {
      final parts = {
        'type': 'MultiPolygon',
        'coordinates': [
          _square(0, 0)['coordinates'],
          _square(7, 46)['coordinates'],
        ],
      };
      expect(of(lake(outline: parts))!.contained, isTrue);
    });

    test('an outline that cannot be read holds nothing', () {
      for (final outline in [
        null,
        'x',
        {'type': 'Polygon'},
        {'type': 'Polygon', 'coordinates': <Object>[]},
        {
          'type': 'Polygon',
          'coordinates': [
            ['a', 'b'],
          ],
        },
        {
          'type': 'LineString',
          'coordinates': [
            [7, 46],
            [9, 48],
          ],
        },
      ]) {
        expect(
          of(lake(outline: outline))!.contained,
          isFalse,
          reason: '$outline',
        );
      }
    });
  });
}

/// A square outline with its south-west corner at [lon], [lat].
Map<String, Object?> _square(num lon, num lat, [num size = 2]) => {
  'type': 'Polygon',
  'coordinates': [
    [
      [lon, lat],
      [lon + size, lat],
      [lon + size, lat + size],
      [lon, lat + size],
      [lon, lat],
    ],
  ],
};

/// Holds 47, 8.
const _around = {
  'type': 'Polygon',
  'coordinates': [
    [
      [7, 46],
      [9, 46],
      [9, 48],
      [7, 48],
      [7, 46],
    ],
  ],
};
