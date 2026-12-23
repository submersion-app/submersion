import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/lake_map/presentation/render/terrain_streamer.dart';

void main() {
  test('each surface mode has its own shader imagery mode', () {
    // The values lake_terrain.fmat reads: 0 depth colours, 1 imagery
    // everywhere, 2 imagery on the shore only.
    expect(imageryModeOf(SeascapeSurfaceMode.depth), 0);
    expect(imageryModeOf(SeascapeSurfaceMode.imagery), 1);
    expect(imageryModeOf(SeascapeSurfaceMode.blend), 2);
  });
}
