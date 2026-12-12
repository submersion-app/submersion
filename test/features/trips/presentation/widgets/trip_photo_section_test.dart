import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip_media_preview.dart';
import 'package:submersion/features/trips/presentation/providers/trip_media_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_photo_section.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/learned_aspect.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/providers/media_learned_aspect_provider.dart';
import 'package:submersion/features/media/presentation/widgets/media_grid.dart';
import 'package:submersion/features/media/presentation/widgets/media_more_overlay.dart';

import '../../../media/presentation/support/media_widget_harness.dart';

TripMediaPreview _preview(List<MediaItem> media, {int? total}) {
  return TripMediaPreview(
    byDiveId: {
      'dive-1': DiveMediaPreview(
        items: media,
        mediaCount: total ?? media.length,
        photoCount: total ?? media.length,
      ),
    },
  );
}

void main() {
  group('TripPhotoSection', () {
    testWidgets('shows empty state when no photos', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mediaCountForTripProvider('empty-trip').overrideWith((ref) {
              return Future.value(0);
            }),
            tripMediaPreviewProvider('empty-trip').overrideWith((ref) {
              return Future.value(TripMediaPreview.empty);
            }),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: TripPhotoSection(tripId: 'empty-trip')),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('No photos yet'), findsOneWidget);
    });

    testWidgets('shows photo count in header', (tester) async {
      final testMedia = [
        _createTestMedia('1'),
        _createTestMedia('2'),
        _createTestMedia('3'),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mediaCountForTripProvider('test-trip').overrideWith((ref) {
              return Future.value(3);
            }),
            tripMediaPreviewProvider('test-trip').overrideWith((ref) {
              return Future.value(_preview(testMedia));
            }),
            // Mock thumbnail provider to return placeholder bytes
            assetThumbnailProvider('asset-1').overrideWith((ref) {
              return Future.value(_createPlaceholderImage());
            }),
            assetThumbnailProvider('asset-2').overrideWith((ref) {
              return Future.value(_createPlaceholderImage());
            }),
            assetThumbnailProvider('asset-3').overrideWith((ref) {
              return Future.value(_createPlaceholderImage());
            }),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: TripPhotoSection(tripId: 'test-trip')),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Should show Photos header with count badge
      expect(find.text('Photos'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('shows scan button in empty state', (tester) async {
      bool scanPressed = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mediaCountForTripProvider('empty-trip').overrideWith((ref) {
              return Future.value(0);
            }),
            tripMediaPreviewProvider('empty-trip').overrideWith((ref) {
              return Future.value(TripMediaPreview.empty);
            }),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: TripPhotoSection(
                tripId: 'empty-trip',
                onScanPressed: () => scanPressed = true,
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Find and tap the scan button
      final scanButton = find.text('Scan device gallery');
      expect(scanButton, findsOneWidget);

      await tester.tap(scanButton);
      expect(scanPressed, isTrue);
    });

    testWidgets('an empty trip offers Add photos (issue #1746)', (
      tester,
    ) async {
      var addPressed = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mediaCountForTripProvider('empty-trip').overrideWith((ref) {
              return Future.value(0);
            }),
            tripMediaPreviewProvider('empty-trip').overrideWith((ref) {
              return Future.value(TripMediaPreview.empty);
            }),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: TripPhotoSection(
                tripId: 'empty-trip',
                onScanPressed: () {},
                onAddPressed: () => addPressed = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add photos'));
      expect(addPressed, isTrue);
    });

    testWidgets('the Photos card shows Add photos and calls it', (
      tester,
    ) async {
      var addPressed = false;
      final testMedia = [_createTestMedia('1')];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mediaCountForTripProvider('test-trip').overrideWith((ref) {
              return Future.value(1);
            }),
            tripMediaPreviewProvider('test-trip').overrideWith((ref) {
              return Future.value(_preview(testMedia));
            }),
            assetThumbnailProvider('asset-1').overrideWith((ref) {
              return Future.value(_createPlaceholderImage());
            }),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: TripPhotoSection(
                tripId: 'test-trip',
                onAddPressed: () => addPressed = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Alone in the add control, it is a plain button with its own icon.
      expect(find.byTooltip('Add photos'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.add_photo_alternate_outlined));
      expect(addPressed, isTrue);
    });

    testWidgets('shows camera icon button in header when photos exist', (
      tester,
    ) async {
      final testMedia = [_createTestMedia('1')];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mediaCountForTripProvider('test-trip').overrideWith((ref) {
              return Future.value(1);
            }),
            tripMediaPreviewProvider('test-trip').overrideWith((ref) {
              return Future.value(_preview(testMedia));
            }),
            assetThumbnailProvider('asset-1').overrideWith((ref) {
              return Future.value(_createPlaceholderImage());
            }),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: TripPhotoSection(tripId: 'test-trip')),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Should show photo library section icon in header
      expect(find.byIcon(Icons.photo_library), findsOneWidget);
    });

    testWidgets('shows View All button when photos exist', (tester) async {
      final testMedia = [_createTestMedia('1')];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mediaCountForTripProvider('test-trip').overrideWith((ref) {
              return Future.value(1);
            }),
            tripMediaPreviewProvider('test-trip').overrideWith((ref) {
              return Future.value(_preview(testMedia));
            }),
            assetThumbnailProvider('asset-1').overrideWith((ref) {
              return Future.value(_createPlaceholderImage());
            }),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: TripPhotoSection(tripId: 'test-trip')),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('View All'), findsOneWidget);
    });

    testWidgets('shows loading indicator while fetching', (tester) async {
      // Use Completers that never complete to keep the providers in loading state
      final countCompleter = Completer<int>();
      final listCompleter = Completer<TripMediaPreview>();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mediaCountForTripProvider('test-trip').overrideWith((ref) {
              return countCompleter.future;
            }),
            tripMediaPreviewProvider('test-trip').overrideWith((ref) {
              return listCompleter.future;
            }),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: TripPhotoSection(tripId: 'test-trip')),
          ),
        ),
      );

      // Don't settle - check immediately for loading state
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      // As tall as the strip it gives way to, so the card does not jump.
      expect(
        tester
            .getSize(
              find
                  .ancestor(
                    of: find.byType(CircularProgressIndicator),
                    matching: find.byType(SizedBox),
                  )
                  .first,
            )
            .height,
        kTripPhotoStripRowHeight,
      );
    });

    group('the strip in one justified row (issue #5331)', () {
      MediaItem stored(int i) => MediaItem(
        id: 'm$i',
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.localFile,
        localPath: p.join(Directory.systemTemp.path, 'm$i.jpg'),
        width: 400,
        height: 300,
        takenAt: DateTime(2026, 5, 3, 9, i),
        createdAt: DateTime(2026, 5, 3),
        updatedAt: DateTime(2026, 5, 3),
      );

      Future<void> pumpStrip(
        WidgetTester tester, {
        required int previewed,
        required int total,
        required double width,
        void Function(BuildContext)? onOpenGallery,
        FakeAspectCacheRepository? shapes,
        bool settle = true,
      }) async {
        tester.view.physicalSize = Size(width, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final items = [for (var i = 0; i < previewed; i++) stored(i)];
        await tester.pumpWidget(
          await mediaTestApp(
            resolverData: const UnavailableData(kind: UnavailableKind.notFound),
            overrides: [
              mediaAspectCacheRepositoryProvider.overrideWithValue(
                shapes ?? FakeAspectCacheRepository(),
              ),
              mediaCountForTripProvider('t').overrideWith((ref) async => total),
              tripMediaPreviewProvider(
                't',
              ).overrideWith((ref) async => _preview(items, total: total)),
            ],
            home: Scaffold(
              body: TripPhotoSection(tripId: 't', onOpenGallery: onOpenGallery),
            ),
          ),
        );
        if (settle) await tester.pumpAndSettle();
      }

      testWidgets('one row of photos at their shapes', (tester) async {
        await pumpStrip(tester, previewed: 6, total: 6, width: 900);

        final tiles = find.byType(MediaThumbnailTile).evaluate().toList();
        expect(tiles, isNotEmpty);
        final tops = {
          for (final e in tiles) tester.getTopLeft(find.byWidget(e.widget)).dy,
        };
        expect(tops, hasLength(1));
        // Every tile but the one that closes the row keeps 4:3 exactly.
        for (final e in tiles.take(tiles.length - 1)) {
          final size = tester.getSize(find.byWidget(e.widget));
          expect(size.width / size.height, closeTo(4 / 3, 0.03));
        }
      });

      testWidgets('+N counts the trip past the tiles shown', (tester) async {
        await pumpStrip(tester, previewed: 6, total: 40, width: 320);

        final shown = find.byType(MediaThumbnailTile).evaluate().length;
        expect(shown, lessThan(6));
        expect(find.text('+${40 - shown}'), findsOneWidget);
        expect(find.byType(MediaMoreOverlay), findsOneWidget);
      });

      testWidgets('no +N when the row shows the whole trip', (tester) async {
        await pumpStrip(tester, previewed: 3, total: 3, width: 900);

        expect(find.byType(MediaThumbnailTile), findsNWidgets(3));
        expect(find.byType(MediaMoreOverlay), findsNothing);
      });

      testWidgets('holds the row height while the learned shapes load', (
        tester,
      ) async {
        final load = Completer<Map<String, LearnedAspect>>();
        await pumpStrip(
          tester,
          previewed: 3,
          total: 3,
          width: 900,
          shapes: FakeAspectCacheRepository.held(load.future),
          settle: false,
        );
        await tester.pump();
        expect(find.byType(MediaThumbnailTile), findsNothing);
        expect(find.text('View All'), findsOneWidget);

        load.complete(const {});
        await tester.pumpAndSettle();
        expect(find.byType(MediaThumbnailTile), findsNWidgets(3));
      });

      testWidgets('a decoded thumbnail teaches its shape to the strip', (
        tester,
      ) async {
        final shapes = FakeAspectCacheRepository();
        await pumpStrip(
          tester,
          previewed: 1,
          total: 1,
          width: 900,
          shapes: shapes,
        );

        tester
            .widget<MediaThumbnailTile>(find.byType(MediaThumbnailTile))
            .onImageSize!(const Size(300, 400));
        await tester.pumpAndSettle();

        final size = tester.getSize(find.byType(MediaThumbnailTile));
        expect(size.width / size.height, closeTo(3 / 4, 0.02));
        expect(shapes.written, contains('m0'));
      });

      testWidgets('a screen reader reaches the +N, not the photo under it', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await pumpStrip(tester, previewed: 6, total: 40, width: 320);
        final shown = find.byType(MediaThumbnailTile).evaluate().length;
        final more = 40 - shown;

        expect(find.bySemanticsLabel('$more more photos'), findsOneWidget);
        // Every tile but the covered one is reachable on its own.
        expect(
          find.bySemanticsLabel(
            RegExp(RegExp.escape('Photo thumbnail. Tap to open gallery')),
          ),
          findsNWidgets(shown - 1),
        );
        semantics.dispose();
      });

      testWidgets('a tile and the +N open the gallery', (tester) async {
        var opened = 0;
        await pumpStrip(
          tester,
          previewed: 6,
          total: 40,
          width: 320,
          onOpenGallery: (_) => opened++,
        );

        await tester.tap(find.byType(MediaThumbnailTile).first);
        await tester.tap(find.byType(MediaMoreOverlay));
        expect(opened, 2);
      });
    });
  });
}

MediaItem _createTestMedia(String id) {
  return MediaItem(
    id: 'media-$id',
    platformAssetId: 'asset-$id',
    mediaType: MediaType.photo,
    takenAt: DateTime(2024, 1, 15, 10, 0),
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );
}

Uint8List _createPlaceholderImage() {
  // Minimal valid 1x1 PNG image
  return Uint8List.fromList([
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A, // PNG signature
    0x00,
    0x00,
    0x00,
    0x0D, // IHDR chunk length
    0x49,
    0x48,
    0x44,
    0x52, // IHDR
    0x00,
    0x00,
    0x00,
    0x01, // width: 1
    0x00,
    0x00,
    0x00,
    0x01, // height: 1
    0x08,
    0x02, // bit depth: 8, color type: 2 (RGB)
    0x00,
    0x00,
    0x00, // compression, filter, interlace
    0x90,
    0x77,
    0x53,
    0xDE, // CRC
    0x00,
    0x00,
    0x00,
    0x0C, // IDAT chunk length
    0x49,
    0x44,
    0x41,
    0x54, // IDAT
    0x08,
    0xD7,
    0x63,
    0xF8,
    0xCF,
    0xC0,
    0x00,
    0x00, // compressed data
    0x00,
    0x03,
    0x00,
    0x01, // compressed data
    0x00,
    0x18,
    0xDD,
    0x8D,
    0xB4, // CRC
    0x00,
    0x00,
    0x00,
    0x00, // IEND chunk length
    0x49,
    0x45,
    0x4E,
    0x44, // IEND
    0xAE,
    0x42,
    0x60,
    0x82, // CRC
  ]);
}
