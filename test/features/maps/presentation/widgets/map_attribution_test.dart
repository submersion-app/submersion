import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/features/maps/presentation/providers/map_tile_providers.dart';
import 'package:submersion/features/maps/presentation/widgets/submersion_map_layers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';

void main() {
  List<String> credits(AppSettings settings, MapOverlayScope scope) {
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier(settings)),
      ],
    );
    addTearDown(container.dispose);
    return container.read(mapAttributionsProvider(scope));
  }

  final everythingOn = const AppSettings().copyWith(
    mapStyle: MapStyle.nautical,
    mapSeamarks: true,
    mapNoaaCharts: true,
  );

  test('a map with the layers menu credits every overlay that is on', () {
    expect(credits(everythingOn, MapOverlayScope.all), [
      'Esri, Garmin, GEBCO, NOAA NGDC, and other contributors',
      'NOAA Office of Coast Survey. Not for navigation.',
      '© OpenSeaMap contributors',
    ]);
  });

  test('a thumbnail credits its basemap only', () {
    expect(credits(everythingOn, MapOverlayScope.none), [
      'Esri, Garmin, GEBCO, NOAA NGDC, and other contributors',
    ]);
    expect(credits(everythingOn, MapOverlayScope.depthOnly), hasLength(1));
  });

  test('overlays that are off add no credit', () {
    expect(credits(const AppSettings(), MapOverlayScope.all), [
      '© OpenStreetMap contributors',
    ]);
  });
}
