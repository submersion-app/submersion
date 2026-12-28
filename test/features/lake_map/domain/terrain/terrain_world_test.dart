import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_world.dart';

void main() {
  TerrainWorld world({
    int rootZoom = 10,
    int maxZoom = 17,
    int fineLevels = 2,
  }) => TerrainWorld(
    id: 'lake-1',
    revision: 'r1',
    bounds: const LakeBbox(west: 8.4, south: 47.2, east: 8.9, north: 47.4),
    waterLevelM: 406,
    rootZoom: rootZoom,
    maxZoom: maxZoom,
    fineLevels: fineLevels,
    openTiles: () => throw UnimplementedError(),
  );

  test('it names its place apart from its data', () {
    expect(world().id, 'lake-1');
    expect(world().revision, 'r1');
  });

  test('it has no ceiling of its own unless it is given one', () {
    expect(world().ceilingM, isNull);
    final capped = TerrainWorld(
      id: 'sea',
      revision: 'r',
      bounds: const LakeBbox(west: 8.4, south: 47.2, east: 8.9, north: 47.4),
      waterLevelM: 0,
      rootZoom: 13,
      maxZoom: 18,
      ceilingM: 15000,
      openTiles: () => throw UnimplementedError(),
    );
    expect(capped.ceilingM, 15000);
  });

  test('a finest zoom below the root zoom is refused', () {
    expect(() => world(rootZoom: 12, maxZoom: 11), throwsArgumentError);
  });

  test('negative virtual levels are refused', () {
    expect(() => world(fineLevels: -1), throwsArgumentError);
  });
}
