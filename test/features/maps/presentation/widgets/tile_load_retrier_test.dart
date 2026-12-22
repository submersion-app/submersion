import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_tile_caching/flutter_map_tile_caching.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/maps/presentation/widgets/tile_load_retrier.dart';

// FMTCBrowsingError's constructor is internal to FMTC; the tests build the
// errors its tile provider would throw.
// ignore_for_file: invalid_use_of_internal_member

/// Serves every tile from one in-memory image, failing each tile's first
/// [failures] requests. Its images compare equal per tile and style, as
/// FMTC's do, so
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
      _FlakyTile(coordinates, options.urlTemplate, this);
}

class _FlakyTile extends ImageProvider<_FlakyTile> {
  _FlakyTile(this.coordinates, this.source, this.provider);

  final TileCoordinates coordinates;
  // Part of the key, as each map style's own client is in FMTC's.
  final String? source;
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
      other is _FlakyTile &&
      other.coordinates == coordinates &&
      other.source == source;

  @override
  int get hashCode => Object.hash(coordinates, source);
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
    TileLoadRetrier retrier, {
    String urlTemplate = 'https://tiles.test/{z}/{x}/{y}.png',
  }) async {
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
                  urlTemplate: urlTemplate,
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

  testWidgets('a new map style gives a failed tile its retries again', (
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

    // The layer reloads the same tiles through new image providers.
    await pumpMap(
      tester,
      tiles,
      retrier,
      urlTemplate: 'https://other.test/{z}/{x}/{y}.png',
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(seconds: 5));
    }

    expect(tiles.requests.values, everyElement(2 * (1 + delays.length)));
  });

  group('shouldRetry', () {
    FMTCBrowsingError refused(int status) => FMTCBrowsingError(
      type: FMTCBrowsingErrorType.negativeFetchResponse,
      networkUrl: 'https://tiles.test/1/2/3.png',
      storageSuitableUID: 'uid',
      response: http.Response('', status),
    );

    test('a fault on the way is retried', () {
      expect(TileLoadRetrier.shouldRetry(StateError('socket')), isTrue);
      expect(
        TileLoadRetrier.shouldRetry(
          FMTCBrowsingError(
            type: FMTCBrowsingErrorType.noConnectionDuringFetch,
            networkUrl: 'https://tiles.test/1/2/3.png',
            storageSuitableUID: 'uid',
          ),
        ),
        isTrue,
      );
      expect(TileLoadRetrier.shouldRetry(refused(503)), isTrue);
      expect(TileLoadRetrier.shouldRetry(refused(408)), isTrue);
    });

    test('a server that refused or limits the client is left alone', () {
      expect(TileLoadRetrier.shouldRetry(refused(404)), isFalse);
      expect(TileLoadRetrier.shouldRetry(refused(403)), isFalse);
      expect(TileLoadRetrier.shouldRetry(refused(429)), isFalse);
    });

    test('refusals through the network provider count too (the web)', () {
      NetworkImageLoadException overNetwork(int status) =>
          NetworkImageLoadException(statusCode: status, uri: Uri());

      expect(TileLoadRetrier.shouldRetry(overNetwork(404)), isFalse);
      expect(TileLoadRetrier.shouldRetry(overNetwork(429)), isFalse);
      expect(TileLoadRetrier.shouldRetry(overNetwork(503)), isTrue);
    });
  });
}
