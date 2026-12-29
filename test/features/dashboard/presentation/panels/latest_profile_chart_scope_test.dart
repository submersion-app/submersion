import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dashboard/presentation/panels/latest_profile_chart_scope.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

class _StubSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _StubSettingsNotifier(super.settings);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Issue #5401: the Home "Latest profile" panel draws a fixed set of curves,
/// scoped to the panel, so the dive page keeps the diver's own toggles.
void main() {
  ProviderContainer container({
    bool scoped = true,
    AppSettings settings = const AppSettings(),
  }) {
    final c = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => _StubSettingsNotifier(settings)),
        if (scoped) ...latestProfileChartOverrides,
      ],
    );
    addTearDown(c.dispose);
    final sub = c.listen(profileLegendProvider, (_, _) {});
    addTearDown(sub.close);
    return c;
  }

  // Issue #5504: Home's fixed set is never replaced by a chart preset.
  test('Home loads no chart preset, the dive page does', () {
    expect(
      container().read(chartPresetSurfaceProvider),
      ChartPresetSurface.none,
    );
    expect(
      container(scoped: false).read(chartPresetSurfaceProvider),
      ChartPresetSurface.full,
    );
  });

  test('Home draws depth, NDL, stops, ceiling, events, switches, photos', () {
    final c = container();
    final legend = c.read(profileLegendProvider);

    expect(legend.rightAxisMetric, ProfileRightAxisMetric.ndl);
    expect(legend.showNdl, isTrue);
    expect(legend.showDecoStops, isTrue);
    expect(legend.showCeiling, isTrue);
    expect(legend.showEvents, isTrue);
    expect(legend.showGasSwitchMarkers, isTrue);
    expect(legend.showPhotoMarkers, isTrue);

    expect(legend.showTemperature, isFalse);
    expect(legend.showPressure, isFalse);
    expect(legend.showTankPressure, isEmpty);
    expect(legend.showAnnotations, isFalse);
    expect(legend.showPlannedProfile, isFalse);
    expect(legend.showSac, isFalse);
    expect(legend.showMaxDepthMarker, isFalse);
    expect(legend.showBuoyancy, isFalse);
    expect(legend.showDecoZone, isFalse);
    expect(legend.showPressureMarkers, isFalse);
  });

  // A diver who turned NDL off for the dive page still sees it on Home, and
  // the dive page, outside the scope, still follows their choice.
  test("Home's set and the dive page's legend stay apart", () {
    const noNdl = AppSettings(showNdlOnProfile: false);

    expect(
      container(settings: noNdl).read(profileLegendProvider).showNdl,
      isTrue,
    );
    final page = container(scoped: false, settings: noNdl);
    final legend = page.read(profileLegendProvider);
    expect(legend.showNdl, isFalse);
    expect(legend.showTemperature, isTrue);
    expect(legend.showPressure, isTrue);
    expect(legend.showMaxDepthMarker, isTrue);
  });
}
