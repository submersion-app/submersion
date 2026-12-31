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

  test('a grid of another archive names its water, and is credited only from '
      'the copy it was read from', () {
    final published = 'lakepack:bathy:ch-test:${'a' * 12}-400.0';
    final other = 'lakepack:bathy:ch-test:${'b' * 12}-399.0';
    expect(LakePackCoverage.waterOfOtherArchive(published), isNull);
    expect(LakePackCoverage.waterOfOtherArchive(other), 'ch-test');
    expect(LakePackCoverage.waterOfOtherArchive('gmrt'), isNull);
    expect(LakePackCoverage.waterOfOtherArchive('lakepack:bathy:x:1'), isNull);

    final current = lakeWater();
    final copy = lakeCopy(
      current.copyWith(asset: current.asset.copyWith(sha256: 'b' * 64)),
      attribution: 'Old survey',
    );
    expect(LakePackCoverage.sourcesOfCopyGrid(other, copy), [
      lakeSource('bathy', 'Old survey'),
    ]);
    expect(LakePackCoverage.sourcesOfCopyGrid(published, copy), isEmpty);
    expect(LakePackCoverage.sourcesOfCopyGrid('gmrt', copy), isEmpty);
  });

  test('other grids, unknown sources and no coverage give none', () {
    expect(LakePackCoverage.sourcesOfGrid('gmrt'), isEmpty);
    expect(LakePackCoverage.sourcesOfGrid('lakepack'), isEmpty);
    expect(LakePackCoverage.sourcesOfGrid('lakepack:nobody:xx-y:1'), isEmpty);
    LakePackCoverage.locator = null;
    expect(LakePackCoverage.sourcesOfGrid('lakepack:bathy:ch-test:1'), isEmpty);
  });
}
