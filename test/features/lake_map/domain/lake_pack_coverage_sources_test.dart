import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';

import '../presentation/lake_map_fixtures.dart';

void main() {
  // The coverage is process-wide; put back what each test sets.
  setUp(() {
    final previous = LakePackCoverage.locator;
    addTearDown(() => LakePackCoverage.locator = previous);
    LakePackCoverage.locator = lakeLocator(lakeManifest());
  });

  test('a grid lists the survey and the shore survey of its water', () {
    expect(LakePackCoverage.sourcesOfGrid('lakepack:bathy:ch-test:1'), [
      lakeSource('bathy', 'Survey A'),
      lakeSource('shore', 'Survey B'),
    ]);
    expect(LakePackCoverage.sourcesOfGrid('lakepack:bathy:ch-alpha:1'), [
      lakeSource('bathy', 'Survey A'),
    ]);
  });

  test('a grid keeps its origin source first when the coverage now builds '
      'the water from another survey', () {
    LakePackCoverage.locator = lakeLocator(
      lakeManifest(waters: [lakeWater(shoreSourceId: 'shore')]),
    );
    expect(LakePackCoverage.sourcesOfGrid('lakepack:other:ch-test:1'), [
      lakeSource('other', 'Survey C'),
    ]);
  });

  test('a grid of a water the coverage does not name falls back to its '
      'origin source', () {
    expect(LakePackCoverage.sourcesOfGrid('lakepack:other:xx-unknown:1'), [
      lakeSource('other', 'Survey C'),
    ]);
  });

  test('other grids, unknown sources and no coverage give none', () {
    expect(LakePackCoverage.sourcesOfGrid('gmrt'), isEmpty);
    expect(LakePackCoverage.sourcesOfGrid('lakepack'), isEmpty);
    expect(LakePackCoverage.sourcesOfGrid('lakepack:nobody:xx-y:1'), isEmpty);
    LakePackCoverage.locator = null;
    expect(LakePackCoverage.sourcesOfGrid('lakepack:bathy:ch-test:1'), isEmpty);
  });
}
