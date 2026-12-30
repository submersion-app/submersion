import 'dart:async';
import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/data/services/local_files_diagnostics_service.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/data/services/gallery_disk_thumbnails.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/media/data/media_cache_settings.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';
import 'package:submersion/features/media_store/presentation/providers/library_thumbnails_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/settings/presentation/providers/media_cache_settings_provider.dart';

import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/test_database.dart';

/// Stub diagnostics service used to drive the FutureProvider tests in this
/// file. We override `localFilesDiagnosticsServiceProvider` so the providers
/// under test resolve to this stub instead of touching the real DB / platform
/// channel.
class _StubDiagnosticsService implements LocalFilesDiagnosticsService {
  _StubDiagnosticsService({this.uriUsage = 0, this.diagnosis});

  final int uriUsage;
  final LocalFilesDiagnostics? diagnosis;

  @override
  Future<int> androidUriUsage() async => uriUsage;

  @override
  Future<LocalFilesDiagnostics> diagnose() async {
    return diagnosis ??
        const LocalFilesDiagnostics(total: 0, available: 0, unavailable: 0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} should not be called');
}

/// Registers teardown disposal and hands back a dispose that runs at most once.
///
/// Both regression tests below have to dispose inside the body, because the
/// disposal IS the event under test. They still want the teardown safety net,
/// since a throw before that line would leak the container into whatever runs
/// next. Disposing twice is harmless in Riverpod today, which is why these
/// tests pass, but a regression test for a teardown bug should not be resting
/// on that.
void Function() _disposeOnce(ProviderContainer container) {
  var disposed = false;
  void dispose() {
    if (disposed) return;
    disposed = true;
    container.dispose();
  }

  addTearDown(dispose);
  return dispose;
}

class _StubPicker extends Fake implements PhotoPickerService {
  _StubPicker({required this.supportsGalleryBrowsing});

  @override
  final bool supportsGalleryBrowsing;
}

void main() {
  test(
    'androidUriUsageProvider delegates to service.androidUriUsage',
    () async {
      final container = ProviderContainer(
        overrides: [
          localFilesDiagnosticsServiceProvider.overrideWithValue(
            _StubDiagnosticsService(uriUsage: 7),
          ),
        ],
      );
      addTearDown(container.dispose);

      final result = await container.read(androidUriUsageProvider.future);
      expect(result, 7);
    },
  );

  test('localFilesDiagnosticsProvider delegates to service.diagnose', () async {
    const expected = LocalFilesDiagnostics(
      total: 5,
      available: 3,
      unavailable: 2,
    );
    final container = ProviderContainer(
      overrides: [
        localFilesDiagnosticsServiceProvider.overrideWithValue(
          _StubDiagnosticsService(diagnosis: expected),
        ),
      ],
    );
    addTearDown(container.dispose);

    final result = await container.read(localFilesDiagnosticsProvider.future);
    expect(result, expected);
  });

  /// The resolver's fetch gate arms a slot budget and a caller budget per
  /// resolution, and both outlive the fetch they bound. A container that goes
  /// away mid-resolution, which is every widget test that mounts a media
  /// tile, must not leave them armed: the binding fails teardown on any
  /// timer the tree left behind, and that is a flake nothing in the test can
  /// see or prevent.
  test(
    'disposing the container stops the local file resolver fetching',
    () async {
      final container = ProviderContainer();
      final disposeContainer = _disposeOnce(container);
      final resolver = container.read(localFileResolverProvider);

      disposeContainer();

      final data = await resolver.resolve(
        MediaItem(
          id: 'm1',
          mediaType: MediaType.photo,
          sourceType: MediaSourceType.localFile,
          localPath: '/nonexistent/m1.jpg',
          takenAt: DateTime(2026),
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );

      // Answered from the disposed gate without touching the filesystem: no
      // fetch was started, so no budget timer was armed to bound it.
      expect(
        data,
        isA<UnavailableData>().having(
          (d) => d.kind,
          'kind',
          UnavailableKind.stillFetching,
        ),
      );
    },
  );

  /// The one that bit us. A tile whose resolution has not landed by the time
  /// the tree comes down is normal, since the fetch cannot be cancelled, but
  /// the gate's budget timers were surviving the container that owned them,
  /// and the test binding fails teardown on any timer left pending. On a fast
  /// machine the resolution finished first and nothing showed; under CI load
  /// it did not, and an unrelated media widget test failed with two pending
  /// timers it had no way to see.
  ///
  /// Deliberately uses a localPath item and never pumps before disposing.
  /// Both details keep the test honest across platforms:
  ///
  ///   * localPath takes the desktop branch of `_resolveInner`, which every
  ///     platform runs. Keying off a bookmarkRef instead would stall only on
  ///     iOS and macOS, since `_usesSecurityScopedBookmarks` defaults to those
  ///     two, and would pass vacuously on the Linux shards that actually run
  ///     this suite.
  ///   * `run` arms the caller budget synchronously, before `_withSlot` has
  ///     reached its first await, so disposing in the same turn is guaranteed
  ///     to catch that one live. It is the only one: the slot budget is armed
  ///     a microtask later, once `_acquire` resumes, which a same-turn dispose
  ///     beats. That is enough, since one stray timer fails teardown, and
  ///     without the disposal guard the slot timer is then armed on an
  ///     already-disposed gate, which is the second timer the original CI
  ///     failure reported. Pumping first would let the resolution settle and
  ///     disarm the caller budget, which is the same vacuous pass by a
  ///     different route.
  testWidgets('a resolution still in flight at teardown leaves no timer', (
    tester,
  ) async {
    final container = ProviderContainer();
    final disposeContainer = _disposeOnce(container);

    unawaited(
      container
          .read(localFileResolverProvider)
          .resolve(
            MediaItem(
              id: 'm1',
              mediaType: MediaType.photo,
              sourceType: MediaSourceType.localFile,
              localPath: '/nonexistent/m1.jpg',
              takenAt: DateTime(2026),
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
            ),
          ),
    );

    // What unmounting a ProviderScope does, and what the binding does for
    // every widget test before it checks for stray timers.
    disposeContainer();
  });

  // The resolver's only production construction site. Windows and Linux have
  // no photo library, and a resolver that thinks otherwise reports a synced
  // gallery photo as notFound, which orphans the row on every device. The
  // device is pinned: left to the host, the library is there on macOS and
  // missing on the Linux runners, so the same test passed here and failed
  // in CI (#4182).
  // Photos thumbnails were held in a fixed 32 MB, about what the grid keeps
  // built at its smallest size, so scrolling back a few screens fetched them
  // from the photo library again (issue #5332).
  group('galleryThumbnailCacheProvider byte budget', () {
    test('is a quarter of the in-memory cache size', () {
      final container = ProviderContainer(
        overrides: [
          mediaCacheSettingsProvider.overrideWith(
            (ref) => MediaCacheSettingsNotifier.unstored(
              settings: const MediaCacheSettings(memoryCacheMb: 256),
              applyMemoryCap: (_) {},
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      expect(
        container.read(galleryThumbnailCacheProvider).maxBytes,
        64 * 1024 * 1024,
      );
    });

    test('never falls below the 32 MB it always had', () {
      final container = ProviderContainer(
        overrides: [
          mediaCacheSettingsProvider.overrideWith(
            (ref) => MediaCacheSettingsNotifier.unstored(
              settings: const MediaCacheSettings(memoryCacheMb: 64),
              applyMemoryCap: (_) {},
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      expect(
        container.read(galleryThumbnailCacheProvider).maxBytes,
        32 * 1024 * 1024,
      );
    });

    test('follows a change of the setting without a new cache', () async {
      final container = ProviderContainer(
        overrides: [
          mediaCacheSettingsProvider.overrideWith(
            (ref) =>
                MediaCacheSettingsNotifier.unstored(applyMemoryCap: (_) {}),
          ),
        ],
      );
      addTearDown(container.dispose);
      final cache = container.read(galleryThumbnailCacheProvider);

      await container
          .read(mediaCacheSettingsProvider.notifier)
          .setMemoryCacheMb(512);

      expect(
        identical(container.read(galleryThumbnailCacheProvider), cache),
        isTrue,
      );
      expect(cache.maxBytes, 128 * 1024 * 1024);
    });
  });

  // The disk copies are what keeps a Photos library smooth to scroll (issue
  // #5332); dropping them from the provider would pass every resolver test.
  test('platformGalleryResolverProvider serves tiles from the disk '
      'copies', () async {
    final dir = Directory.systemTemp.createTempSync('provider_copies');
    addTearDown(() => dir.deleteSync(recursive: true));
    final copy = File(p.join(dir.path, 'copy.jpg'))..writeAsBytesSync([1]);
    final container = ProviderContainer(
      overrides: [
        deviceCapabilitiesProvider.overrideWithValue(
          DeviceCapabilities.web.copyWith(devicePhotoLibrary: true),
        ),
        photoPickerServiceProvider.overrideWithValue(
          _StubPicker(supportsGalleryBrowsing: true),
        ),
        galleryDiskThumbnailsProvider.overrideWithValue(_OneCopy(copy)),
        // The check behind the copy answers here and now, so it does not
        // reach the process-wide cache database after the test.
        assetResolutionServiceProvider.overrideWithValue(_DeniedResolution()),
      ],
    );
    addTearDown(container.dispose);
    final resolver = container.read(platformGalleryResolverProvider);

    final data = await resolver.resolveTileThumbnail(
      MediaItem(
        id: 'g1',
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.platformGallery,
        platformAssetId: 'A',
        takenAt: DateTime(2026),
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
      target: const Size(400, 400),
    );

    expect(data, isA<FileData>());
    expect((data as FileData).file.path, copy.path);
    await resolver.originChecks;
  });

  // The check behind a disk copy can find the photo gone. A view-only browser
  // cannot write that down, and trying would only be refused (issue #4165).
  for (final viewOnly in [false, true]) {
    test('a missing photo found behind its copy is written down, view only: '
        '$viewOnly', () async {
      await setUpTestDatabase();
      addTearDown(tearDownTestDatabase);
      final here = await SyncRepository().getDeviceId();
      ViewOnlyMode.instance.debugActive = viewOnly;
      addTearDown(applyGlobalTestDefaults);
      final dir = Directory.systemTemp.createTempSync('origin_check');
      addTearDown(() => dir.deleteSync(recursive: true));
      final copy = File(p.join(dir.path, 'copy.jpg'))..writeAsBytesSync([1]);
      final repository = _VerdictRepository();
      final container = ProviderContainer(
        overrides: [
          deviceCapabilitiesProvider.overrideWithValue(
            DeviceCapabilities.web.copyWith(devicePhotoLibrary: true),
          ),
          photoPickerServiceProvider.overrideWithValue(
            _StubPicker(supportsGalleryBrowsing: true),
          ),
          galleryDiskThumbnailsProvider.overrideWithValue(_OneCopy(copy)),
          assetResolutionServiceProvider.overrideWithValue(_GoneResolution()),
          mediaRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
      final resolver = container.read(platformGalleryResolverProvider);

      await resolver.resolveTileThumbnail(
        MediaItem(
          id: 'g1',
          mediaType: MediaType.photo,
          sourceType: MediaSourceType.platformGallery,
          platformAssetId: 'A',
          originDeviceId: here,
          takenAt: DateTime(2026),
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
        target: const Size(400, 400),
      );
      await resolver.originChecks;

      expect(repository.verdicts, viewOnly ? isEmpty : [true]);
    });
  }

  // Issue #5815: Google Photos freeing up space must not mark a library
  // missing, and only while the switch says a thumbnail is all to keep.
  test('a freed photo is excused by the switch, asked at each miss', () async {
    SharedPreferences.setMockInitialValues({});
    await setUpTestDatabase();
    addTearDown(tearDownTestDatabase);
    final container = ProviderContainer(
      overrides: [
        deviceCapabilitiesProvider.overrideWithValue(
          DeviceCapabilities.web.copyWith(devicePhotoLibrary: true),
        ),
        photoPickerServiceProvider.overrideWithValue(
          _StubPicker(supportsGalleryBrowsing: true),
        ),
        photoLibraryKindProvider.overrideWithValue(PhotoLibraryKind.android),
        assetResolutionServiceProvider.overrideWithValue(_GoneResolution()),
      ],
    );
    addTearDown(container.dispose);
    final resolver = container.read(platformGalleryResolverProvider);
    final freed = MediaItem(
      id: 'g1',
      mediaType: MediaType.photo,
      sourceType: MediaSourceType.platformGallery,
      platformAssetId: 'A',
      originDeviceId: await SyncRepository().getDeviceId(),
      remoteThumbUploadedAt: DateTime(2026),
      takenAt: DateTime(2026),
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    expect(await resolver.verify(freed), VerifyResult.notFound);
    await container
        .read(libraryThumbnailsPolicyProvider)
        .set(PhotoLibraryKind.android, true);
    expect(await resolver.verify(freed), VerifyResult.keptAsThumbnail);

    await container
        .read(mediaStoreAttachStateProvider)
        .setAttached('new', providerType: CloudProviderType.s3);
    container.invalidate(mediaAttachedStoreIdProvider);
    expect(
      await resolver.verify(freed.copyWith(remoteStoreId: 'old')),
      VerifyResult.notFound,
      reason: 'its thumbnail is in a store no longer in use',
    );
  });

  group('platformGalleryResolverProvider photo library wiring', () {
    for (final (deviceLibrary, browses) in [
      (true, true),
      (true, false),
      (false, true),
      (false, false),
    ]) {
      final hasLibrary = deviceLibrary && browses;
      test('devicePhotoLibrary=$deviceLibrary, '
          'supportsGalleryBrowsing=$browses', () {
        final container = ProviderContainer(
          overrides: [
            deviceCapabilitiesProvider.overrideWithValue(
              DeviceCapabilities.web.copyWith(
                devicePhotoLibrary: deviceLibrary,
              ),
            ),
            photoPickerServiceProvider.overrideWithValue(
              _StubPicker(supportsGalleryBrowsing: browses),
            ),
          ],
        );
        addTearDown(container.dispose);

        final resolver = container.read(platformGalleryResolverProvider);

        expect(
          resolver.canResolveOnThisDevice(
            MediaItem(
              id: 'g1',
              mediaType: MediaType.photo,
              sourceType: MediaSourceType.platformGallery,
              platformAssetId: 'A',
              takenAt: DateTime(2026),
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
            ),
          ),
          hasLibrary,
        );
      });
    }
  });
}

/// Disk copies holding [copy] for every request, writing nothing.
class _OneCopy extends GalleryDiskThumbnails {
  _OneCopy(this.copy)
    : super(store: () async => throw StateError('no cache database'));

  final File copy;

  @override
  Future<File?> cached(MediaItem item, int width, int height) async => copy;
}

/// Asset resolution that answers every row with access denied, touching
/// no database.
class _DeniedResolution extends Fake implements AssetResolutionService {
  @override
  Future<ResolutionResult> resolveAssetId(MediaItem item) async =>
      const ResolutionResult(status: ResolutionStatus.accessDenied);
}

/// Asset resolution that finds no photo for any row.
class _GoneResolution extends Fake implements AssetResolutionService {
  @override
  Future<ResolutionResult> resolveAssetId(MediaItem item) async =>
      const ResolutionResult(status: ResolutionStatus.unavailable);
}

/// Keeps each missing flag it is asked to write.
class _VerdictRepository extends Fake implements MediaRepository {
  final verdicts = <bool>[];

  @override
  Future<void> markVerifiedWhileLinkedTo(
    String id, {
    required String platformAssetId,
    required bool isOrphaned,
    required DateTime verifiedAt,
  }) async {
    verdicts.add(isOrphaned);
  }
}
