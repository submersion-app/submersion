import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/services/lake_pack_captions.dart';

import '../presentation/lake_map_fixtures.dart';

void main() {
  // The maps are process-wide; put back what each test adds.
  setUp(() {
    final captions = Map.of(lakePackSourceCaptions);
    final sources = Map.of(lakePackSources);
    final waters = Map.of(lakePackWaterSourceIds);
    addTearDown(() {
      lakePackSourceCaptions
        ..clear()
        ..addAll(captions);
      lakePackSources
        ..clear()
        ..addAll(sources);
      lakePackWaterSourceIds
        ..clear()
        ..addAll(waters);
    });
  });

  test('a manifest read records each source and the sources of each '
      'water', () {
    rememberLakePackCaptions(lakeManifest());
    expect(lakePackSourceCaptions['bathy'], 'bathy (Survey A)');
    expect(lakePackSources['shore'], lakeSource('shore', 'Survey B'));
    expect(lakePackWaterSourceIds['ch-test'], ['bathy', 'shore']);
    expect(lakePackWaterSourceIds['ch-alpha'], ['bathy']);
  });

  test('a grid lists the survey and the shore survey of its water', () {
    rememberLakePackCaptions(lakeManifest());
    expect(lakePackSourcesOfGrid('lakepack:bathy:ch-test:1'), [
      lakeSource('bathy', 'Survey A'),
      lakeSource('shore', 'Survey B'),
    ]);
    expect(lakePackSourcesOfGrid('lakepack:bathy:ch-alpha:1'), [
      lakeSource('bathy', 'Survey A'),
    ]);
  });

  test('a grid keeps its origin source first when the manifest now builds '
      'the water from another survey', () {
    rememberLakePackCaptions(
      lakeManifest(waters: [lakeWater(shoreSourceId: 'shore')]),
    );
    expect(lakePackSourcesOfGrid('lakepack:other:ch-test:1'), [
      lakeSource('other', 'Survey C'),
    ]);
  });

  test('a grid of a water no manifest named falls back to its origin '
      'source', () {
    rememberLakePackCaptions(lakeManifest());
    expect(lakePackSourcesOfGrid('lakepack:other:xx-unknown:1'), [
      lakeSource('other', 'Survey C'),
    ]);
  });

  test('other grids and unknown sources give none', () {
    rememberLakePackCaptions(lakeManifest());
    expect(lakePackSourcesOfGrid('gmrt'), isEmpty);
    expect(lakePackSourcesOfGrid('lakepack'), isEmpty);
    expect(lakePackSourcesOfGrid('lakepack:nobody:xx-y:1'), isEmpty);
  });
}
