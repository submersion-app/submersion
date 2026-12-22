import 'package:flutter_map/flutter_map.dart' show LatLngBounds;
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/bathymetry/application/bathymetry_providers.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/presentation/bathymetry_overlay_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/mock_providers.dart';

BathymetryGrid grid() => BathymetryGrid(
  originLat: 10,
  originLon: 20,
  cellSizeLatDeg: 0.001,
  cellSizeLonDeg: 0.001,
  rows: 3,
  cols: 3,
  depthsMeters: const [5, 5, 5, 25, 25, 25, 45, 45, 45],
  sourceId: 'test',
  resolutionMeters: 100,
  fetchedAt: DateTime.utc(2026, 8, 15),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const cell = (lat: 10.0, lon: 20.0);
  final square = MapDepthSquare(
    cell: cell,
    clip: LatLngBounds(const LatLng(10.0, 20.0), const LatLng(10.002, 20.002)),
  );

  ProviderContainer container({BathymetryGrid? g}) {
    final c = ProviderContainer(
      overrides: [
        mapBathymetryGridProvider.overrideWith((ref, cell) async => g),
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
      ],
    );
    addTearDown(c.dispose);
    // Squares are auto-disposed; a listener keeps each one alive across the
    // reads a test makes, as the map layer's watch does.
    c.listen(mapDepthSquareProvider(square), (_, _) {});
    return c;
  }

  test('renders and caches the identical bytes instance per cell', () async {
    final c = container(g: grid());
    final first = await c.read(mapDepthSquareProvider(square).future);
    final second = await c.read(mapDepthSquareProvider(square).future);
    expect(first, isNotNull);
    // Reference identity is load-bearing: MemoryImage keys the ImageCache
    // by Uint8List identity, so a fresh allocation per read never caches.
    expect(identical(first!.pngBytes, second!.pngBytes), isTrue);
  });

  test('null grid yields null overlay', () async {
    final c = container(g: null);
    expect(await c.read(mapDepthSquareProvider(square).future), isNull);
  });

  test('irrelevant appearance changes do not re-render the overlay', () async {
    final c = container(g: grid());
    final before = await c.read(mapDepthSquareProvider(square).future);
    // The toggle itself and the wall threshold do not affect the image.
    await c
        .read(settingsProvider.notifier)
        .setSeascapeAppearance(
          const SeascapeAppearance(mapDepthOverlay: true, wallAngleDeg: 60),
        );
    final after = await c.read(mapDepthSquareProvider(square).future);
    expect(identical(before!.pngBytes, after!.pngBytes), isTrue);
  });

  test('surface mode changes do not re-render the 2D overlay', () async {
    final c = container(g: grid());
    final before = await c.read(mapDepthSquareProvider(square).future);
    await c
        .read(settingsProvider.notifier)
        .setSeascapeAppearance(
          const SeascapeAppearance(surfaceMode: SeascapeSurfaceMode.imagery),
        );
    final after = await c.read(mapDepthSquareProvider(square).future);
    expect(identical(before!.pngBytes, after!.pngBytes), isTrue);
  });

  test('ramp changes DO re-render the overlay', () async {
    final c = container(g: grid());
    final before = await c.read(mapDepthSquareProvider(square).future);
    await c
        .read(settingsProvider.notifier)
        .setSeascapeAppearance(const SeascapeAppearance(rampBanded: true));
    final after = await c.read(mapDepthSquareProvider(square).future);
    expect(identical(before!.pngBytes, after!.pngBytes), isFalse);
  });

  test('a map square is cut to its tile and cached per square', () async {
    final c = container(g: grid());
    MapDepthSquare square() => MapDepthSquare(
      cell: cell,
      clip: LatLngBounds(
        const LatLng(10.0, 20.0),
        const LatLng(10.001, 20.001),
      ),
    );
    c.listen(mapDepthSquareProvider(square()), (_, _) {});
    final first = await c.read(mapDepthSquareProvider(square()).future);
    final second = await c.read(mapDepthSquareProvider(square()).future);
    expect(first!.bounds, square().clip);
    expect(identical(first.pngBytes, second!.pngBytes), isTrue);
  });

  test('a square nobody reads any more is freed', () async {
    final c = ProviderContainer(
      overrides: [
        mapBathymetryGridProvider.overrideWith((ref, cell) async => grid()),
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
      ],
    );
    addTearDown(c.dispose);
    final other = MapDepthSquare(
      cell: (lat: 11.0, lon: 21.0),
      clip: LatLngBounds(
        const LatLng(11.0, 21.0),
        const LatLng(11.002, 21.002),
      ),
    );
    final sub = c.listen(mapDepthSquareProvider(other), (_, _) {});
    await c.read(mapDepthSquareProvider(other).future);
    expect(c.exists(mapDepthSquareProvider(other)), isTrue);

    sub.close();
    await Future<void>.delayed(Duration.zero);
    expect(c.exists(mapDepthSquareProvider(other)), isFalse);
  });
}
