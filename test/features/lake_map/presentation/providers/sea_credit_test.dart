import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/features/bathymetry/presentation/bathymetry_labels.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';
import 'package:submersion/features/lake_map/domain/services/lake_source_licence.dart';
import 'package:submersion/features/lake_map/presentation/providers/sea_credit.dart';

import '../lake_map_fixtures.dart';

void main() {
  test('every bathymetry source has an entry with a licence and a link', () {
    for (final id in [
      'gmrt',
      'emodnet',
      'etopo2022',
      'noaa_dem',
      'swissbathy3d',
    ]) {
      final source = seaCreditOf({id}).single;
      expect(source.id, id);
      expect(source.attribution, bathymetrySourceDisplayName(id));
      expect(source.name, isNot(id), reason: 'a name a diver can read');
      expect(source.name, contains(','), reason: 'the dataset and its holder');
      expect(LakeSourceLicence.parse(source.license).name, isNotEmpty);
      expect(source.url.scheme, 'https', reason: id);
      expect(source.url.host, isNotEmpty);
    }
  });

  test('the two CC BY sources link their licence text', () {
    for (final id in ['gmrt', 'emodnet']) {
      final licence = LakeSourceLicence.parse(seaCreditOf({id}).single.license);
      expect(licence.name, 'CC BY 4.0');
      expect(licence.url?.host, 'creativecommons.org');
    }
  });

  test('the credit is one entry a source, in a fixed order', () {
    expect(seaCreditOf(['noaa_dem', 'gmrt', 'gmrt']).map((s) => s.id), [
      'gmrt',
      'noaa_dem',
    ]);
    expect(seaCreditOf(const <String>[]), isEmpty);
  });

  test('each names who holds it, as the licence page does', () {
    String name(String id) => seaCreditOf({id}).single.name;
    expect(name('gmrt'), contains('Lamont-Doherty Earth Observatory'));
    expect(name('emodnet'), contains('European Marine Observation'));
    expect(name('etopo2022'), contains('National Centers for Environmental'));
    expect(name('noaa_dem'), contains('National Centers for Environmental'));
    expect(name('swissbathy3d'), contains('Federal Office of Topography'));
  });

  test('every bathymetry source in the app has an entry of its own', () {
    // A source added later must not be drawn with a bare id for a credit.
    final declared = RegExp(r"static const String sourceId = '([^']+)'");
    final sources = Directory(
      p.join('lib', 'features', 'bathymetry', 'data', 'sources'),
    );
    final ids = {
      for (final file in sources.listSync().whereType<File>())
        for (final match in declared.allMatches(file.readAsStringSync()))
          match.group(1)!,
    };
    expect(ids, containsAll(['gmrt', 'emodnet', 'noaa_dem']));
    for (final id in ids) {
      expect(seaCreditOf({id}).single.url.hasScheme, isTrue, reason: id);
    }
  });

  test('an unknown source is still named, once', () {
    final source = seaCreditOf({'future_source'}).single;
    expect(source.attribution, 'future_source');
    expect(source.name, 'future_source');
    expect(source.url.hasScheme, isFalse, reason: 'no link to offer');
    // Two grids of one survey the coverage does not name are one credit.
    expect(
      seaCreditOf({
        'lakepack:survey-x:lake-a:r1',
        'lakepack:survey-x:lake-b:r2',
      }),
      hasLength(1),
    );
  });

  test('two sources that share a name are both credited', () {
    final previous = LakePackCoverage.locator;
    addTearDown(() => LakePackCoverage.locator = previous);
    LakePackCoverage.locator = lakeLocator(
      lakeManifest().copyWith(
        sources: [
          lakeSource('bathy', 'Survey A').copyWith(name: 'Terrain model'),
          lakeSource('other', 'Survey C').copyWith(name: 'Terrain model'),
        ],
      ),
    );
    final credit = seaCreditOf({
      'lakepack:bathy:ch-alpha:1',
      'lakepack:other:xx-unknown:1',
    });
    expect(credit.map((s) => s.id), ['bathy', 'other']);
    expect(credit.map((s) => s.attribution), ['Survey A', 'Survey C']);
  });

  test('a lake pack grid is credited with the sources of its lake', () {
    final manifest = lakeManifest();
    final previous = LakePackCoverage.locator;
    LakePackCoverage.locator = lakeLocator(manifest);
    addTearDown(() => LakePackCoverage.locator = previous);
    final credit = seaCreditOf({'lakepack:bathy:ch-test:abc', 'gmrt'});
    expect(credit.map((s) => s.attribution), ['GMRT', 'Survey A', 'Survey B']);
    // Before the coverage is known the grid is still named.
    LakePackCoverage.locator = null;
    expect(seaCreditOf({'lakepack:bathy:ch-test:abc'}), hasLength(1));
  });
}
