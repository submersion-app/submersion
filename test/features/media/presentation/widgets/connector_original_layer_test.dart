import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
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
  MediaType type = MediaType.photo,
  String account = 'immich1',
}) => MediaItem(
  id: 'm1',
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

  setUp(() {
    zoom = ValueNotifier((scale: 1.0, position: Offset.zero));
    fetched = [];
  });

  tearDown(() => zoom.dispose());

  Future<void> pump(WidgetTester tester, MediaItem item) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          immichSignedInIdsProvider.overrideWith((ref) async => {'immich1'}),
          mediaOriginalBytesProvider.overrideWith((ref, item) async {
            fetched.add(item.id);
            return ResolvedAssetResult(
              bytes: _png,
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
            child: ConnectorOriginalLayer(item: item, zoom: zoom),
          ),
        ),
      ),
    );
    await settle(tester);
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
