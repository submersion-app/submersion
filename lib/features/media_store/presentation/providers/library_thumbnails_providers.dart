import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/media_store/library_thumbnails_policy.dart';
import 'package:submersion/features/media/data/services/cloud_identifier_source.dart';
import 'package:submersion/features/media/data/services/gallery_asset_reader.dart';
import 'package:submersion/features/media/data/services/library_photo_check.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media_store/data/library_full_copies_repository.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart'
    show mediaTransferQueueRepositoryProvider;
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart'
    show appSettingsRepositoryProvider;
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart'
    show syncRepositoryProvider;

/// This device's own photo library, or null where it has none.
final photoLibraryKindProvider = Provider<PhotoLibraryKind?>((ref) {
  if (!ref.watch(deviceCapabilitiesProvider).devicePhotoLibrary) return null;
  if (HostPlatform.isApple) return PhotoLibraryKind.apple;
  if (HostPlatform.isAndroid) return PhotoLibraryKind.android;
  return null;
});

final libraryThumbnailsPolicyProvider = Provider<LibraryThumbnailsPolicy>(
  (ref) => LibraryThumbnailsPolicy(
    settings: ref.watch(appSettingsRepositoryProvider),
    deviceId: () => ref.read(syncRepositoryProvider).getDeviceId(),
    library: ref.watch(photoLibraryKindProvider),
  ),
);

/// Which photo library items keep only a thumbnail (issue #5815), kept up
/// to date as either switch changes here or by sync.
final libraryThumbnailRuleProvider = FutureProvider<LibraryThumbnailRule>((
  ref,
) {
  ref.invalidateSelfWhen(
    ref.watch(appSettingsRepositoryProvider).watchSettingsChanges(),
  );
  return ref.watch(libraryThumbnailsPolicyProvider).rule();
});

final libraryFullCopiesRepositoryProvider =
    Provider<LibraryFullCopiesRepository>(
      (ref) => LibraryFullCopiesRepository(),
    );

/// Whether this device's photo library holds one exact photo.
final libraryPhotoCheckProvider = Provider<LibraryPhotoCheck>(
  (ref) => LibraryPhotoCheck(
    resolution: ref.watch(assetResolutionServiceProvider),
    reader: const PhotoManagerAssetReader(),
    identifiers: const PhotoManagerCloudIdentifierSource(),
    permission: ref.watch(photoPickerServiceProvider).currentPermission,
    fileName: galleryFileName,
  ),
);

/// Queues the removal of a full copy the storage check found in store
/// `storeId`, under `keys`, with no item recording it, when only thumbnails are to be kept
/// and this device can look for the photo.
final leftoverCopyQueueProvider =
    Provider<
      Future<void> Function(
        String storeId,
        String contentHash,
        List<String> keys,
      )
    >(
      (ref) => (storeId, contentHash, keys) async {
        final mediaId = await ref
            .read(libraryFullCopiesRepositoryProvider)
            .leftoverOwner(
              contentHash,
              storeId: storeId,
              rule: await ref.read(libraryThumbnailsPolicyProvider).rule(),
            );
        if (mediaId == null) return;
        await ref
            .read(mediaTransferQueueRepositoryProvider)
            .enqueueRemovals(
              [(mediaId: mediaId, contentHash: contentHash)],
              strayKeys: {mediaId: keys},
            );
      },
    );
