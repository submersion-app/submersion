import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/media_store/library_thumbnails_policy.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';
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
