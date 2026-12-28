import 'package:flutter_test/flutter_test.dart';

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

  test('an unknown source is still named', () {
    final source = seaCreditOf({'future_source'}).single;
    expect(source.attribution, 'future_source');
    expect(source.name, 'future_source');
  });

  test('a lake pack grid is credited with the sources of its lake', () {
    final manifest = lakeManifest();
    LakePackCoverage.locator = lakeLocator(manifest);
    addTearDown(() => LakePackCoverage.locator = null);
    final credit = seaCreditOf({'lakepack:bathy:ch-test:abc', 'gmrt'});
    expect(credit.map((s) => s.attribution), ['GMRT', 'Survey A', 'Survey B']);
    // Before the coverage is known the grid is still named.
    LakePackCoverage.locator = null;
    expect(seaCreditOf({'lakepack:bathy:ch-test:abc'}), hasLength(1));
  });
}
