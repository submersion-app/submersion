import 'package:submersion/core/platform/app_directories.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/media_store/library_thumbnails_policy.dart';
import 'package:submersion/features/media/data/services/cloud_identifier_source.dart';
import 'package:submersion/features/media/data/services/gallery_asset_reader.dart';
import 'package:submersion/features/media/data/services/gallery_original_hash.dart';
import 'package:submersion/features/media/data/services/library_photo_check.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media_store/data/library_full_copies_repository.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/features/media_store/data/media_verify_service.dart';
import 'package:submersion/features/media_store/data/removal_consent.dart';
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
    contentHash: (assetId) => galleryOriginalHash(
      const PhotoManagerAssetReader(),
      assetId,
      cacheDirectory: AppDirectories.temp,
    ),
  ),
);

/// The user's agreement, on this device, to remove full copies.
final removalConsentProvider = Provider<RemovalConsent>(
  (ref) => RemovalConsent(),
);

/// When the user agreed to remove the full copies in a store, or null when
/// they did not or the switch was changed since, on any device.
final removalAgreementProvider =
    Provider<Future<DateTime?> Function(String storeId)>((ref) {
      final consent = ref.watch(removalConsentProvider);
      final policy = ref.watch(libraryThumbnailsPolicyProvider);
      return (storeId) async =>
          consent.grantedAt(storeId, switchedAt: await policy.ownChangedAt());
    });

/// Queues the removal of a full copy the storage check found in store
/// `storeId` with no item recording it, when only thumbnails are to be kept,
/// this device can look for the photo, and the user agreed to remove the full
/// copies while it was already there.
final leftoverCopyQueueProvider =
    Provider<Future<void> Function(String storeId, LeftoverCopy copy)>(
      (ref) => (storeId, copy) async {
        final agreed = await ref.read(removalAgreementProvider)(storeId);
        if (agreed == null || copy.modified.isAfter(agreed)) return;
        final mediaId = await ref
            .read(libraryFullCopiesRepositoryProvider)
            .leftoverOwner(
              copy.contentHash,
              storeId: storeId,
              rule: await ref.read(libraryThumbnailsPolicyProvider).rule(),
            );
        if (mediaId == null) return;
        await ref
            .read(mediaTransferQueueRepositoryProvider)
            .enqueueRemovals(
              [(mediaId: mediaId, contentHash: copy.contentHash)],
              strayKeys: {mediaId: copy.keys},
            );
      },
    );
