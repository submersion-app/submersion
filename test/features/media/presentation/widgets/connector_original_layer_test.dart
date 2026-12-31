import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/domain/color/color_adjustment.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/providers/color_correction_providers.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_bytes_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/widgets/connector_original_layer.dart';
import 'package:submersion/features/species_id/presentation/widgets/photo_identification_layer.dart';

/// A 1 x 1 PNG.
final _png = Uint8List.fromList(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
  ),
);

MediaItem _item({
  String id = 'm1',
  MediaType type = MediaType.photo,
  String account = 'immich1',
}) => MediaItem(
  id: id,
  mediaType: type,
  sourceType: MediaSourceType.serviceConnector,
  connectorAccountId: account,
  remoteAssetId: 'asset1',
  originalFilename: 'IMG_1.HEIC',
  takenAt: DateTime.utc(2026, 7, 1),
  createdAt: DateTime.utc(2026, 7, 1),
  updatedAt: DateTime.utc(2026, 7, 1),
);

void main() {
  late ValueNotifier<PhotoZoom> zoom;
  late List<String> fetched;

  /// What the original-only provider answers; null is no original to be had.
  Uint8List? original;

  setUp(() {
    zoom = ValueNotifier((scale: 1.0, position: Offset.zero));
    fetched = [];
    original = _png;
  });

  tearDown(() => zoom.dispose());

  /// The row the layer is handed can change, as the viewer's live row does.
  Future<ValueNotifier<MediaItem>> pump(
    WidgetTester tester,
    MediaItem item,
  ) async {
    final shown = ValueNotifier(item);
    addTearDown(shown.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          immichSignedInIdsProvider.overrideWith((ref) async => {'immich1'}),
          mediaOriginalOnlyBytesProvider.overrideWith((ref, item) async {
            fetched.add(item.id);
            final bytes = original;
            return bytes == null
                ? const ResolvedAssetResult(
                    status: ResolutionStatus.unavailable,
                  )
                : ResolvedAssetResult(
                    bytes: bytes,
                    status: ResolutionStatus.resolved,
                  );
          }),
          diverAutoColorCorrectionProvider.overrideWithValue(false),
          colorEnrichmentProvider.overrideWith((ref, id) async => null),
        ],
        child: MaterialApp(
          home: SizedBox(
            width: 200,
            height: 200,
            child: ValueListenableBuilder(
              valueListenable: shown,
              builder: (_, item, _) =>
                  ConnectorOriginalLayer(item: item, zoom: zoom),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    return shown;
  }

  Future<void> zoomTo(WidgetTester tester, double scale) async {
    zoom.value = (scale: scale, position: Offset.zero);
    await settle(tester);
  }

  testWidgets('fetches nothing until the diver zooms in', (tester) async {
    await pump(tester, _item());

    expect(fetched, isEmpty);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('zoomed in, draws the original and keeps it when zoomed out', (
    tester,
  ) async {
    await pump(tester, _item());
    await zoomTo(tester, 2);

    expect(fetched, ['m1']);
    expect(find.byType(Image), findsOneWidget);

    await zoomTo(tester, 1);
    expect(find.byType(Image), findsOneWidget);
    expect(fetched, ['m1']);
  });

  testWidgets('a change to the live row keeps the original, fetched once', (
    tester,
  ) async {
    final shown = await pump(tester, _item());
    await zoomTo(tester, 2);

    // A colour saved while zoomed in: the same photo, a new row.
    shown.value = _item().copyWith(
      colorAdjustment: const ColorAdjustment(warmth: 0.5),
    );
    await settle(tester);

    expect(fetched, ['m1']);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('another photo is another original', (tester) async {
    final shown = await pump(tester, _item());
    await zoomTo(tester, 2);

    shown.value = _item(id: 'm2');
    await settle(tester);

    expect(fetched, ['m1', 'm2']);
  });

  testWidgets('with no original to be had, draws nothing over the preview', (
    tester,
  ) async {
    // A key without asset.download, or offline: the preview must not be
    // decoded a second time and drawn over itself.
    original = null;
    await pump(tester, _item());
    await zoomTo(tester, 2);

    expect(fetched, ['m1']);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('a video never fetches its original', (tester) async {
    await pump(tester, _item(type: MediaType.video));
    await zoomTo(tester, 2);

    expect(fetched, isEmpty);
  });

  testWidgets('without the account key here, the preview stays alone', (
    tester,
  ) async {
    await pump(tester, _item(account: 'elsewhere'));
    await zoomTo(tester, 2);

    expect(fetched, isEmpty);
    expect(find.byType(Image), findsNothing);
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
}
