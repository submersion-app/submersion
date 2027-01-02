import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';
import 'package:submersion/features/maps/presentation/widgets/chart_overlay_switches.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

void main() {
  testWidgets('depth contours changes only its own part of the appearance', (
    tester,
  ) async {
    final settings = MockSettingsNotifier();
    await tester.pumpWidget(
      testApp(
        overrides: [settingsProvider.overrideWith((ref) => settings)],
        child: const ChartOverlaySwitches(),
      ),
    );
    final before = settings.state.seascapeAppearance.mapDepthOverlay;

    // The diver's own settings arrive after the switches were built, and the
    // tap lands before the next frame.
    final stored = const SeascapeAppearance(
      rampBanded: true,
      wallAngleDeg: 30,
    ).withOverlay(SceneOverlay.steepWalls, on: true);
    await settings.setSeascapeAppearance(stored);
    await tester.tap(find.byKey(const ValueKey('map_overlay_depth')));
    await tester.pump();

    expect(
      settings.state.seascapeAppearance,
      stored.copyWith(mapDepthOverlay: !before),
    );
  });
}
