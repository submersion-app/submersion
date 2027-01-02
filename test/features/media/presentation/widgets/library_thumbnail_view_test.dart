import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:submersion/features/media/data/resolvers/media_store_resolver.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media/presentation/providers/media_provenance_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/widgets/library_thumbnail_view.dart';
import 'package:submersion/features/media/presentation/widgets/media_viewer_photo.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';
import 'package:submersion/features/media_store/presentation/providers/library_thumbnails_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/in_memory_media_object_store.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../media_store/support/fake_local_file_resolver.dart';

class _Gallery extends FakeLocalFileResolver {
  @override
  MediaSourceType get sourceType => MediaSourceType.platformGallery;

  VerifyResult verdict = VerifyResult.available;
  Object? verifyFailure;
  Duration? verifyDelay;
  int verified = 0;

  @override
  Future<VerifyResult> verify(MediaItem item) async {
    verified++;
    if (verifyDelay case final delay?) await Future<void>.delayed(delay);
    if (verifyFailure case final failure?) throw failure;
    return verdict;
  }
}

/// A store that holds a thumbnail, or whatever [answer] is.
class _Remote extends MediaStoreResolver {
  _Remote() : super.inMemory(store: InMemoryMediaObjectStore());

  MediaSourceData? answer = BytesData(
    bytes: Uint8List.fromList(
      img.encodePng(img.Image(width: 512, height: 384)),
    ),
    isPoster: true,
  );

  @override
  Future<MediaSourceData?> tryResolveRemote(
    MediaItem item, {
    required bool thumbnail,
  }) async => answer;

  @override
  Future<MediaSourceData?> tryResolveProbed(
    MediaItem item, {
    required bool thumbnail,
  }) async => null;
}

/// The full-size viewer says why a library photo is soft, and where the
/// full one is (issue #5815).
void main() {
  late _Gallery gallery;
  late _Remote remote;

  setUp(() {
    gallery = _Gallery();
    remote = _Remote();
  });
  tearDown(() {
    remote.dispose();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  MediaItem item({MediaType type = MediaType.photo, DateTime? original}) =>
      MediaItem(
        id: 'm1',
        mediaType: type,
        sourceType: MediaSourceType.platformGallery,
        platformAssetId: 'A',
        originDeviceId: 'phone',
        contentHash: 'abc',
        remoteThumbUploadedAt: DateTime(2026),
        remoteUploadedAt: original,
        takenAt: DateTime(2026),
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

  Future<void> show(
    WidgetTester tester,
    Widget child, {
    required UnavailableKind library,
    PhotoLibraryKind? kind = PhotoLibraryKind.apple,
    String? device = 'Dive phone',
    double width = 400,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    gallery.data = UnavailableData(kind: library);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await getBaseOverrides(),
          mediaSourceResolverRegistryProvider.overrideWithValue(
            MediaSourceResolverRegistry({
              MediaSourceType.platformGallery: gallery,
            }),
          ),
          mediaStoreProbeResolverProvider.overrideWith((ref) async => remote),
          mediaStoreRuntimeProvider.overrideWith(
            (ref) async => MediaStoreRuntime(
              storeId: 's1',
              store: InMemoryMediaObjectStore(),
              resolver: remote,
            ),
          ),
          photoLibraryKindProvider.overrideWithValue(kind),
          originDeviceLabelProvider.overrideWith((ref, id) => device),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: child),
        ),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
  }

  final label = find.textContaining('Thumbnail only.');

  for (final (library, kind, device, text) in [
    (
      UnavailableKind.fromOtherDevice,
      PhotoLibraryKind.apple,
      'Dive phone',
      'Thumbnail only. The full photo is in the photo library on Dive phone.',
    ),
    (
      UnavailableKind.fromOtherDevice,
      null,
      null,
      'Thumbnail only. The full photo is in the photo library it was added '
          'from.',
    ),
    (
      UnavailableKind.accessDenied,
      PhotoLibraryKind.apple,
      'Dive phone',
      'No photo library access',
    ),
    (
      UnavailableKind.notFound,
      PhotoLibraryKind.apple,
      'Dive phone',
      'Thumbnail only. The full photo is no longer in your Photos library.',
    ),
    (
      UnavailableKind.notFound,
      PhotoLibraryKind.android,
      null,
      "Thumbnail only. The full photo isn't on this phone. Look for it in "
          'Google Photos.',
    ),
    (
      UnavailableKind.keptAsThumbnail,
      PhotoLibraryKind.android,
      null,
      "Thumbnail only. The full photo isn't on this phone. Look for it in "
          'Google Photos.',
    ),
  ]) {
    testWidgets('a photo: ${library.name} on ${kind?.name}', (tester) async {
      await show(
        tester,
        MediaViewerPhoto(item: item()),
        library: library,
        kind: kind,
        device: device,
      );
      expect(find.text(text), findsOneWidget);
    });
  }

  testWidgets('a photo with its full copy has no label', (tester) async {
    await show(
      tester,
      MediaViewerPhoto(item: item(original: DateTime(2026))),
      library: UnavailableKind.fromOtherDevice,
    );
    expect(label, findsNothing);
  });

  testWidgets('the label goes when the full copy arrives', (tester) async {
    await show(
      tester,
      MediaViewerPhoto(item: item()),
      library: UnavailableKind.fromOtherDevice,
    );
    expect(label, findsOneWidget);
    await show(
      tester,
      MediaViewerPhoto(item: item(original: DateTime(2026))),
      library: UnavailableKind.fromOtherDevice,
    );
    expect(label, findsNothing);
  });

  testWidgets('a photo whose thumbnail cannot be had has no label', (
    tester,
  ) async {
    remote.answer = null;
    await show(
      tester,
      MediaViewerPhoto(item: item()),
      library: UnavailableKind.fromOtherDevice,
    );
    expect(label, findsNothing);
  });

  group('a video', () {
    const missing = Text('Video file not found');

    testWidgets('shows its still and says video', (tester) async {
      await show(
        tester,
        LibraryThumbnailView(
          item: item(type: MediaType.video),
          unavailable: missing,
        ),
        library: UnavailableKind.fromOtherDevice,
      );
      expect(
        find.text(
          'Thumbnail only. The full video is in the photo library on Dive '
          'phone.',
        ),
        findsOneWidget,
      );
      expect(find.byType(RawImage), findsOneWidget);
      expect(find.byWidget(missing), findsNothing);
    });

    testWidgets('without its still says what it did before', (tester) async {
      remote.answer = null;
      await show(
        tester,
        LibraryThumbnailView(
          item: item(type: MediaType.video),
          unavailable: missing,
        ),
        library: UnavailableKind.fromOtherDevice,
      );
      expect(find.byWidget(missing), findsOneWidget);
      expect(label, findsNothing);
    });

    testWidgets('nor does a late answer bring back a still that is not there', (
      tester,
    ) async {
      remote.answer = null;
      gallery
        ..verdict = VerifyResult.keptAsThumbnail
        ..verifyDelay = const Duration(milliseconds: 60);
      await show(
        tester,
        LibraryThumbnailView(
          item: item(type: MediaType.video),
          unavailable: missing,
        ),
        library: UnavailableKind.keptAsThumbnail,
        kind: PhotoLibraryKind.android,
      );
      // Past the fake clock's share of the delay as well.
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(find.byWidget(missing), findsOneWidget);
      expect(gallery.verified, 1);
    });

    // The phone keeps the still it drew for its tile after Google Photos
    // freed up the video's space.
    group('whose still is this device\'s own', () {
      Future<void> showOwn(WidgetTester tester, {PhotoLibraryKind? kind}) {
        gallery.thumbnailData = BytesData(
          bytes: Uint8List.fromList(
            img.encodePng(img.Image(width: 512, height: 384)),
          ),
        );
        return show(
          tester,
          LibraryThumbnailView(
            item: item(type: MediaType.video),
            unavailable: missing,
          ),
          library: UnavailableKind.keptAsThumbnail,
          kind: kind ?? PhotoLibraryKind.android,
        );
      }

      for (final (verdict, kind, text) in [
        (
          VerifyResult.keptAsThumbnail,
          PhotoLibraryKind.android,
          "Thumbnail only. The full video isn't on this phone. Look for it "
              'in Google Photos.',
        ),
        (
          VerifyResult.notFound,
          PhotoLibraryKind.apple,
          'Thumbnail only. The full video is no longer in your Photos '
              'library.',
        ),
        (
          VerifyResult.fromOtherDevice,
          PhotoLibraryKind.apple,
          'Thumbnail only. The full video is in the photo library on Dive '
              'phone.',
        ),
        (
          VerifyResult.accessDenied,
          PhotoLibraryKind.android,
          'No photo library access',
        ),
      ]) {
        testWidgets('shows it and says why: ${verdict.name}', (tester) async {
          gallery.verdict = verdict;
          await showOwn(tester, kind: kind);
          expect(find.text(text), findsOneWidget);
          expect(find.byType(RawImage), findsOneWidget);
          expect(find.byWidget(missing), findsNothing);
        });
      }

      testWidgets('says what it did before when the video is there', (
        tester,
      ) async {
        await showOwn(tester);
        expect(find.byWidget(missing), findsOneWidget);
        expect(label, findsNothing);
      });

      testWidgets('and when the library cannot be asked', (tester) async {
        gallery.verifyFailure = StateError('no answer');
        await showOwn(tester);
        expect(find.byWidget(missing), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    });
  });

  testWidgets('a long device name wraps inside a 320 px page', (tester) async {
    await show(
      tester,
      MediaViewerPhoto(item: item()),
      library: UnavailableKind.fromOtherDevice,
      device: "The whole family's shared underwater photography tablet",
      width: 320,
    );
    expect(tester.takeException(), isNull);
    final box = tester.getRect(label);
    expect(box.left, greaterThanOrEqualTo(0));
    expect(box.right, lessThanOrEqualTo(320));
  });
}
