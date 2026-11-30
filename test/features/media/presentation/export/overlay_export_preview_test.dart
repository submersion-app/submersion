import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/overlay_export/overlay_export_choices.dart';
import 'package:submersion/features/media/presentation/export/overlay_export_preview.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_color_track_provider.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// The export preview is the picture as it will be written (issue #5143).
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  testWidgets('a portrait photo previews portrait, whatever its stored size', (
    tester,
  ) async {
    // Stored as a landscape frame (the row's width and height), shown
    // upright as portrait: the preview follows the picture.
    final portrait = Uint8List.fromList(
      img.encodePng(img.Image(width: 60, height: 100)),
    );
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides.cast<Override>(),
          transcodeEngineProvider.overrideWithValue(null),
          resolvedFullResolutionProvider.overrideWith(
            (ref, item) async => ResolvedAssetResult(
              bytes: portrait,
              status: ResolutionStatus.resolved,
            ),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: 300,
              child: OverlayExportPreview(
                item: MediaItem(
                  id: 'p1',
                  mediaType: MediaType.photo,
                  sourceType: MediaSourceType.platformGallery,
                  takenAt: DateTime.utc(2026),
                  createdAt: DateTime.utc(2026),
                  updatedAt: DateTime.utc(2026),
                  width: 1600,
                  height: 900,
                ),
                sources: null,
                choices: const OverlayExportChoices(),
                positionMs: 0,
                onFaceMoved: (_) {},
                onProfileMoved: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
    final ratio = tester.widget<AspectRatio>(find.byType(AspectRatio));
    expect(ratio.aspectRatio, closeTo(0.6, 0.001));
  });
}
