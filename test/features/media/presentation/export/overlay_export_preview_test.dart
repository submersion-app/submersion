import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:submersion_transcoder/submersion_transcoder.dart';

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

/// Records which clip each frame is read from.
class _FakeEngine implements TranscodeEngine {
  final sources = <String>[];

  @override
  Future<List<Uint8List?>> extractFrames({
    required File source,
    required List<Duration> times,
    int maxDimension = 160,
    bool exact = false,
  }) async {
    sources.add(source.path);
    return [
      for (final _ in times)
        Uint8List.fromList(img.encodePng(img.Image(width: 16, height: 9))),
    ];
  }

  @override
  Future<bool> isAvailable() async => true;
  @override
  Future<VideoProbe?> probe(File source) async => null;
  @override
  Future<void> transcode({
    required File source,
    required File output,
    required TranscodeTarget target,
    VideoProbe? probe,
    void Function(double fraction)? onProgress,
  }) async {}
}

MediaItem _video(String id) => MediaItem(
  id: id,
  mediaType: MediaType.video,
  sourceType: MediaSourceType.localFile,
  localPath: '/v/$id.mp4',
  takenAt: DateTime.utc(2026),
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  width: 1920,
  height: 1080,
);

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

  testWidgets('handed another video at the same moment, it shows that one', (
    tester,
  ) async {
    final engine = _FakeEngine();
    final item = ValueNotifier(_video('a'));
    addTearDown(item.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides.cast<Override>(),
          transcodeEngineProvider.overrideWithValue(engine),
          resolvedFilePathProvider.overrideWith(
            (ref, item) async => item.localPath,
          ),
          videoFileAccessProvider.overrideWithValue(
            <R>({path, bookmarkRef, required read}) async =>
                path == null ? null : read(path),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: 300,
              child: ValueListenableBuilder<MediaItem>(
                valueListenable: item,
                builder: (context, shown, _) => OverlayExportPreview(
                  item: shown,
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
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
    }

    await settle();
    expect(engine.sources, ['/v/a.mp4']);

    item.value = _video('b');
    await settle();

    expect(engine.sources, ['/v/a.mp4', '/v/b.mp4']);
  });
}
