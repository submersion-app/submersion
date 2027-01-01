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

    WaterEvidence at(double latitude, double longitude) =>
        waterEvidenceOfSea(seas.areaAt(latitude, longitude)!);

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

    test('a lake far inland is in no sea', () {
      expect(seas.areaAt(47.02, 8.40), isNull);
    });
  });

  group('a feature on OpenStreetMap', () {
    Map<String, dynamic> lake({Object? salt = 'no', Object? box = _around}) => {
      'class': 'water',
      'type': 'lake',
      'name': 'A lake',
      'boundingbox': box,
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
      expect(of(lake(box: ['48', '49', '7', '9']))!.contained, isFalse);
    });

    test('a box that cannot be read holds nothing', () {
      for (final box in [
        null,
        'x',
        ['46', '48'],
        ['a', 'b', 'c', 'd'],
      ]) {
        expect(of(lake(box: box))!.contained, isFalse, reason: '$box');
      }
    });
  });
}

const _around = ['46', '48', '7', '9'];
