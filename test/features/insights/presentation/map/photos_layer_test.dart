import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/insights/domain/map/map_life_records.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/clustered_marks_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/heat_legend_strip.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/layers/photo_density_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/photos_layer.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_life_providers.dart';
import 'package:submersion/features/maps/presentation/widgets/heat_map_layer.dart';
import 'package:submersion/features/media/data/services/media_serving_recorder.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/providers/media_provenance_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_serving_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';

import '../../../../helpers/test_database.dart';
import 'map_layer_harness.dart';

void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const saltPier = LatLng(12.08, -68.28);
  const karpata = LatLng(12.22, -68.35);
  final taken = DateTime.utc(2025, 3, 10);

  MapPhotoSpot spot(
    LatLng at,
    int count, {
    Set<String> dives = const {'d1'},
    List<String> samples = const ['m1', 'm2'],
  }) => MapPhotoSpot(
    position: at,
    count: count,
    first: taken,
    last: taken.add(const Duration(days: 4)),
    diveIds: dives,
    sampleIds: samples,
  );

  MediaItem item(String id) => MediaItem(
    id: id,
    mediaType: MediaType.photo,
    sourceType: MediaSourceType.platformGallery,
    platformAssetId: 'asset-$id',
    takenAt: taken,
    createdAt: taken,
    updatedAt: taken,
  );

  var reads = 0;
  setUp(() => reads = 0);

  List<Object> data(List<MapPhotoSpot> spots, {int unplaced = 0}) => [
    mapPhotosProvider.overrideWith((ref) async {
      reads++;
      return MapPhotos(spots, unplaced);
    }),
    mapPhotoSpotItemsProvider.overrideWith((ref, key) async {
      final match = mergedMapPhotoSpot(spotsForKey(spots, key));
      return [for (final id in match?.sampleIds ?? const <String>[]) item(id)];
    }),
    // What a thumbnail tile reads, as the photo strip's own test stubs it.
    mediaStoreAttachedProvider.overrideWith((ref) async => true),
    mediaQueueFactsProvider.overrideWith((ref, id) => Stream.value(null)),
    mediaStoreIdentityProvider.overrideWith((ref) async => null),
    currentDeviceIdProvider.overrideWith((ref) async => 'dev-a'),
    mediaServingRecorderProvider.overrideWithValue(MediaServingRecorder()),
  ];

  Finder mark(MapPhotoSpot s) => find.byKey(ValueKey('photo_mark_${s.key}'));

  testWidgets('a square shows the spot\'s count', (tester) async {
    final pier = spot(saltPier, 48);
    await pumpMapLayer(
      tester,
      const PhotosLayer(),
      overrides: data([pier]),
      center: saltPier,
      zoom: 11,
    );
    final drawn = tester.widget<MapMark>(mark(pier));
    expect(drawn.shape, MapMarkShape.square);
    expect(drawn.label, '48');
    expect(find.text('48'), findsOneWidget);
  });

  testWidgets('two near spots merge and add', (tester) async {
    final a = spot(saltPier, 48);
    final b = spot(const LatLng(12.0801, -68.2801), 6);
    await pumpMapLayer(
      tester,
      const PhotosLayer(),
      overrides: data([a, b]),
      center: saltPier,
      zoom: 8,
    );
    expect(mark(a), findsNothing);
    expect(mark(b), findsNothing);
    expect(find.text('54'), findsOneWidget);
  });

  testWidgets('the card shows thumbnails, and a tap opens the viewer on '
      'that photo', (tester) async {
    final pier = spot(saltPier, 48);
    String? opened;
    List<MediaItem>? openedIn;
    final container = await pumpMapLayer(
      tester,
      PhotosLayer(
        openViewer: (context, items, id) {
          opened = id;
          openedIn = items;
        },
      ),
      overrides: data([pier]),
      center: saltPier,
      zoom: 11,
    );
    await tester.tap(mark(pier));
    await settleMap(tester);

    expect(
      container.read(selectedMapItemProvider),
      InsightsMapSelection(kPhotosLayerId, pier.key),
    );
    final card = find.byType(MapRecordCard);
    expect(card, findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.text('48 photos')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('photo_spot_tile_m1')), findsOneWidget);
    expect(find.byKey(const ValueKey('photo_spot_tile_m2')), findsOneWidget);
    expect(find.text('View dives'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('photo_spot_tile_m2')));
    expect(opened, 'm2');
    expect([for (final i in openedIn!) i.id], ['m1', 'm2']);
  });

  testWidgets('View dives is hidden for a spot of photos on no dive', (
    tester,
  ) async {
    final siteOnly = spot(saltPier, 3, dives: const {});
    final container = await pumpMapLayer(
      tester,
      const PhotosLayer(),
      overrides: data([siteOnly]),
      center: saltPier,
      zoom: 11,
    );
    container.read(selectedMapItemProvider.notifier).state =
        InsightsMapSelection(kPhotosLayerId, siteOnly.key);
    await settleMap(tester);
    expect(find.byType(MapRecordCard), findsOneWidget);
    expect(find.text('View dives'), findsNothing);
  });

  testWidgets('photo density draws a heat map from the same read', (
    tester,
  ) async {
    final a = spot(saltPier, 48), b = spot(karpata, 6);
    await pumpMapLayer(
      tester,
      const PhotoDensityLayer(),
      alsoDrawn: const [PhotosLayer()],
      overrides: data([a, b]),
      center: const LatLng(12.15, -68.3),
      zoom: 10,
    );
    final heat = tester.widget<HeatMapLayer>(find.byType(HeatMapLayer));
    expect(
      [for (final p in heat.points) (p.location, p.weight)],
      [(saltPier, 48.0), (karpata, 6.0)],
    );
    expect(find.text('Photo density'), findsOneWidget);
    expect(find.text('Fewer photos'), findsOneWidget);
    expect(find.text('More photos'), findsOneWidget);
    expect(reads, 1);
  });

  testWidgets('the legend counts photos with no position only above '
      'zero', (tester) async {
    await pumpMapLayer(
      tester,
      const PhotosLayer(),
      overrides: data([spot(saltPier, 48)]),
    );
    expect(find.text('Photos'), findsOneWidget);
    expect(find.text('Photos taken here'), findsOneWidget);
    expect(find.textContaining('no position'), findsNothing);

    await pumpMapLayer(
      tester,
      const PhotosLayer(),
      overrides: data([spot(saltPier, 48)], unplaced: 41),
    );
    expect(find.text('41 photos have no position'), findsOneWidget);
  });

  testWidgets('with only unplaced photos the legend still says so', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      const PhotosLayer(),
      overrides: data(const [], unplaced: 2),
    );
    expect(find.text('2 photos have no position'), findsOneWidget);
    expect(find.text('None in this view'), findsNothing);
  });

  testWidgets('with no photos the legend says none', (tester) async {
    await pumpMapLayer(tester, const PhotosLayer(), overrides: data(const []));
    expect(find.text('None in this view'), findsOneWidget);
  });

  testWidgets('photo density frames the photo spots, as Photos does', (
    tester,
  ) async {
    final spots = [spot(saltPier, 48), spot(karpata, 6)];
    expect(
      await readFramePoints(
        tester,
        const PhotoDensityLayer(),
        overrides: data(spots),
      ),
      [saltPier, karpata],
    );
    expect(
      await readFramePoints(
        tester,
        const PhotosLayer(),
        overrides: data(spots),
      ),
      [saltPier, karpata],
    );
  });

  testWidgets('photo density says so when there is no photo to draw, and '
      'shows its strip when there is', (tester) async {
    await pumpMapLayer(
      tester,
      const PhotoDensityLayer(),
      overrides: data(const []),
    );
    expect(find.text('Photo density'), findsOneWidget);
    expect(find.text('None in this view'), findsOneWidget);
    expect(find.byType(HeatLegendStrip), findsNothing);

    await pumpMapLayer(
      tester,
      const PhotoDensityLayer(),
      overrides: data([spot(saltPier, 48)]),
    );
    expect(find.byType(HeatLegendStrip), findsOneWidget);
    expect(find.text('None in this view'), findsNothing);
    expect(find.textContaining('no position'), findsNothing);
  });

  testWidgets('photo density counts the photos with no position under its '
      'strip', (tester) async {
    await pumpMapLayer(
      tester,
      const PhotoDensityLayer(),
      overrides: data([spot(saltPier, 48)], unplaced: 41),
    );
    expect(find.byType(HeatLegendStrip), findsOneWidget);
    expect(find.text('41 photos have no position'), findsOneWidget);
  });

  testWidgets('a spot of thousands of photos shows a short count', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      const PhotosLayer(),
      overrides: data([spot(saltPier, 12400)]),
      center: saltPier,
      zoom: 12,
    );
    final big = spot(saltPier, 12400);
    final mark = tester.widget<MapMark>(
      find.byKey(ValueKey('photo_mark_${big.key}')),
    );
    expect(mark.label, '12K');
    // A screen reader still hears the whole number.
    expect(mark.semanticsLabel, contains('12400'));
  });

  group('spots a few metres apart, which no zoom separates', () {
    // Each a metre or so further east, each a day newer than the last, two
    // photos apiece.
    List<MapPhotoSpot> walk(int count) => [
      for (var i = 0; i < count; i++)
        MapPhotoSpot(
          position: LatLng(saltPier.latitude, saltPier.longitude + i * 0.00001),
          count: 2,
          first: taken.add(Duration(days: i)),
          last: taken.add(Duration(days: i)),
          diveIds: {'d$i'},
          sampleIds: ['m${i}a', 'm${i}b'],
        ),
    ];
    final merged = find.byWidgetPredicate(
      (w) => w is MapMark && w.label == '${(kMapFanOutLimit + 1) * 2}',
    );

    testWidgets('more than the limit open one card of all their photos', (
      tester,
    ) async {
      final spots = walk(kMapFanOutLimit + 1);
      String? opened;
      List<MediaItem>? openedIn;
      final container = await pumpMapLayer(
        tester,
        PhotosLayer(
          openViewer: (context, items, id) {
            opened = id;
            openedIn = items;
          },
        ),
        overrides: data(spots),
        center: saltPier,
        zoom: kInsightsClusterMaxZoom,
      );
      await tester.tap(merged);
      await settleMap(tester);

      expect(
        container.read(selectedMapItemProvider),
        InsightsMapSelection.group(kPhotosLayerId, [
          for (final s in spots) s.key,
        ]),
      );
      expect(mark(spots.first), findsNothing);
      expect(tester.widget<MapMark>(merged).selected, isTrue);

      final card = find.byType(MapRecordCard);
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text('18 photos')),
        findsOneWidget,
      );
      expect(find.text('View dives'), findsOneWidget);
      // The newest spot's photos lead the strip.
      final newest = find.byKey(const ValueKey('photo_spot_tile_m8a'));
      expect(newest, findsOneWidget);
      await tester.tap(newest);
      expect(opened, 'm8a');
      expect(openedIn!.take(4).map((i) => i.id), ['m8a', 'm8b', 'm7a', 'm7b']);
      expect(openedIn, hasLength(kMapPhotoSamples));
    });

    testWidgets('up to the limit they spread, each with its own card', (
      tester,
    ) async {
      final spots = walk(kMapFanOutLimit);
      final container = await pumpMapLayer(
        tester,
        const PhotosLayer(),
        overrides: data(spots),
        center: saltPier,
        zoom: kInsightsClusterMaxZoom,
      );
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is MapMark && w.label == '${kMapFanOutLimit * 2}',
        ),
      );
      await settleMap(tester);

      expect(container.read(selectedMapItemProvider), isNull);
      expect(mark(spots.first), findsOneWidget);
      expect(mark(spots.last), findsOneWidget);
    });

    testWidgets('a group whose spots left the data closes', (tester) async {
      final container = await pumpMapLayer(
        tester,
        const PhotosLayer(),
        overrides: data(walk(2)),
        center: saltPier,
        zoom: kInsightsClusterMaxZoom,
      );
      container
          .read(selectedMapItemProvider.notifier)
          .state = InsightsMapSelection.group(kPhotosLayerId, const [
        '0.00000,0.00000',
        '1.00000,1.00000',
      ]);
      await settleMap(tester);
      expect(container.read(selectedMapItemProvider), isNull);
      expect(find.byType(MapRecordCard), findsNothing);
    });
  });
}
