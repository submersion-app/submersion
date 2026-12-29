import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/dive_3d/application/terrain_drag_provider.dart';
import 'package:submersion/features/dive_3d/domain/viewport_drag.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

void main() {
  Future<ProviderContainer> containerWith(Map<String, Object> stored) async {
    SharedPreferences.setMockInitialValues(stored);
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('untouched switches leave the seascapes as they always were', () async {
    final container = await containerWith({});
    expect(container.read(terrainDragProvider), const ViewportDrag());
  });

  test('each switch turns its own direction the other way', () async {
    final container = await containerWith({});
    final notifier = container.read(lakeMapControlsNotifierProvider.notifier);
    for (final (controls, drag) in const [
      (LakeMapControls(invertX: false), ViewportDrag(reverseX: true)),
      (LakeMapControls(invertY: false), ViewportDrag(reverseY: true)),
      (LakeMapControls(invertGrab: true), ViewportDrag(reversePan: true)),
    ]) {
      await notifier.update(controls);
      expect(container.read(terrainDragProvider), drag);
    }
  });

  test('a choice stored by the lake map applies too', () async {
    final container = await containerWith({'lake_map_invert_x': false});
    expect(
      container.read(terrainDragProvider),
      const ViewportDrag(reverseX: true),
    );
  });
}
