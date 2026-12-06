import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/maps/presentation/widgets/tile_load_retrier.dart';

/// Serves every tile from one in-memory image, failing each tile's first
/// [failures] requests. Its images compare equal per tile, as FMTC's do, so
/// a failed tile's error sits in the ImageCache under the key a retry asks
/// for again.
class _FlakyTileProvider extends TileProvider {
  _FlakyTileProvider({required this.image, required this.failures});

  final ui.Image image;
  final int failures;
  final requests = <TileCoordinates, int>{};

  int get totalRequests => requests.values.fold(0, (a, b) => a + b);

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      _FlakyTile(coordinates, this);
}

class _FlakyTile extends ImageProvider<_FlakyTile> {
  _FlakyTile(this.coordinates, this.provider);

  final TileCoordinates coordinates;
  final _FlakyTileProvider provider;

  @override
  Future<_FlakyTile> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_FlakyTile key, ImageDecoderCallback _) {
    final n = provider.requests[coordinates] =
        (provider.requests[coordinates] ?? 0) + 1;
    return OneFrameImageStreamCompleter(
      n <= provider.failures
          ? Future.error(StateError('tile $coordinates failed'))
          : Future.value(ImageInfo(image: provider.image.clone())),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _FlakyTile && other.coordinates == coordinates;

  @override
  int get hashCode => coordinates.hashCode;
}

void main() {
  late ui.Image image;

  setUpAll(() async {
    image = await createTestImage(width: 4, height: 4);
  });

  tearDownAll(() => image.dispose());

  tearDown(() {
    // The flaky tiles share keys across tests; start each with none cached.
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  const delays = [Duration(seconds: 1), Duration(seconds: 3)];

  // Tiles drawn with an image; a failed tile's RawImage holds none.
  int drawn(WidgetTester tester) => tester
      .widgetList<RawImage>(find.byType(RawImage))
      .where((w) => w.image != null)
      .length;

  Future<void> pumpMap(
    WidgetTester tester,
    _FlakyTileProvider tiles,
    TileLoadRetrier retrier,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 200,
            height: 200,
            child: FlutterMap(
              options: const MapOptions(
                initialCenter: LatLng(46.8, 8.2),
                initialZoom: 10,
                interactionOptions: InteractionOptions(
                  flags: InteractiveFlag.none,
                ),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tiles.test/{z}/{x}/{y}.png',
                  tileProvider: tiles,
                  tileDisplay: const TileDisplay.instantaneous(),
                  panBuffer: 0,
                  errorTileCallback: retrier.onTileError,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a tile that failed is requested again and then shows', (
    tester,
  ) async {
    final tiles = _FlakyTileProvider(image: image, failures: 1);
    final retrier = TileLoadRetrier(delays: delays);
    addTearDown(retrier.dispose);
    await pumpMap(tester, tiles, retrier);

    final shown = tiles.requests.keys.toSet();
    expect(shown, isNotEmpty);
    expect(tiles.requests.values, everyElement(1));
    expect(drawn(tester), 0);

    await tester.pump(delays.first);
    await tester.pump();

    // Every tile asked once more, and drawn; no further round follows.
    expect(tiles.requests.keys.toSet(), shown);
    expect(tiles.requests.values, everyElement(2));
    expect(drawn(tester), shown.length);

    await tester.pump(const Duration(minutes: 1));
    expect(tiles.requests.values, everyElement(2));
  });

  testWidgets('a tile that keeps failing is retried only so often', (
    tester,
  ) async {
    final tiles = _FlakyTileProvider(image: image, failures: 1000);
    final retrier = TileLoadRetrier(delays: delays);
    addTearDown(retrier.dispose);
    await pumpMap(tester, tiles, retrier);

    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(seconds: 5));
    }

    expect(tiles.requests.values, everyElement(1 + delays.length));
  });

  testWidgets('a map gone before the retry asks for nothing more', (
    tester,
  ) async {
    final tiles = _FlakyTileProvider(image: image, failures: 1);
    final retrier = TileLoadRetrier(delays: delays);
    await pumpMap(tester, tiles, retrier);
    final before = tiles.totalRequests;

    await tester.pumpWidget(const SizedBox());
    retrier.dispose();
    await tester.pump(const Duration(minutes: 1));

    expect(tiles.totalRequests, before);
  });

  testWidgets('a tile the layer dropped is not loaded again', (tester) async {
    final tiles = _FlakyTileProvider(image: image, failures: 1);
    final retrier = TileLoadRetrier(delays: delays);
    addTearDown(retrier.dispose);
    await pumpMap(tester, tiles, retrier);
    final before = tiles.totalRequests;

    // The layer goes, its tiles with it; the retrier outlives them.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));

    expect(tiles.totalRequests, before);
  });
}
