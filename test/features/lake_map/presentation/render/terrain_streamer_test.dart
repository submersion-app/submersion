import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_lod_selector.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_unavailable.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/render/terrain_streamer.dart';

void main() {
  test('each surface mode has its own shader imagery mode', () {
    // The values lake_terrain.fmat reads: 0 depth colours, 1 imagery
    // everywhere, 2 imagery on the shore only.
    expect(imageryModeOf(SeascapeSurfaceMode.depth), 0);
    expect(imageryModeOf(SeascapeSurfaceMode.imagery), 1);
    expect(imageryModeOf(SeascapeSurfaceMode.blend), 2);
  });

  group('terrainUnavailable', () {
    const a = TileId(10, 1, 1);
    const b = TileId(10, 2, 1);

    bool unavailable({
      Map<TileId, TileState> states = const {},
      Set<TileId> failed = const {},
      bool drawn = false,
    }) => terrainUnavailable(
      roots: const [a, b],
      stateOf: (id) => states[id] ?? TileState.absent,
      failed: failed.contains,
      drawn: drawn,
    );

    test('waits while a root is still loading or not asked for', () {
      expect(unavailable(), isFalse);
      expect(unavailable(failed: {a}), isFalse);
    });

    test('gives up once every root failed at its last try', () {
      expect(unavailable(failed: {a, b}), isTrue);
    });

    test('a root without data counts as settled', () {
      expect(unavailable(states: {a: TileState.empty}, failed: {b}), isTrue);
      expect(
        unavailable(states: {a: TileState.empty, b: TileState.empty}),
        isTrue,
      );
    });

    test('a sparse root keeps it waiting for its finer tiles', () {
      expect(unavailable(states: {a: TileState.sparse}, failed: {b}), isFalse);
    });

    test('a loaded root keeps it waiting for its first draw', () {
      expect(unavailable(states: {a: TileState.loaded}, failed: {b}), isFalse);
    });

    test('anything drawn is never unavailable', () {
      expect(unavailable(failed: {a, b}, drawn: true), isFalse);
    });
  });
}
