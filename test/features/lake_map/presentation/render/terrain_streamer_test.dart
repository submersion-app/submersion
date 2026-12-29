import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_material.dart';
import 'package:submersion/features/lake_map/presentation/render/terrain_streamer.dart';

void main() {
  test('each surface mode has its own shader imagery mode', () {
    // The values lake_terrain.fmat reads: 0 depth colours, 1 imagery
    // everywhere, 2 imagery on the shore only.
    expect(imageryModeOf(SeascapeSurfaceMode.depth), 0);
    expect(imageryModeOf(SeascapeSurfaceMode.imagery), 1);
    expect(imageryModeOf(SeascapeSurfaceMode.blend), 2);
  });

  test('map tiles keep the view busy only while the surface shows them', () {
    bool busy({
      bool terrain = false,
      bool imagery = false,
      bool wantsImagery = true,
    }) => streamerBusy(
      terrain: terrain,
      imagery: imagery,
      wantsImagery: wantsImagery,
    );
    expect(busy(), isFalse);
    expect(busy(imagery: true), isTrue);
    expect(
      busy(imagery: true, wantsImagery: false),
      isFalse,
      reason: 'switched to depth colours with a map tile on its way',
    );
    expect(busy(terrain: true, wantsImagery: false), isTrue);
  });
}
