import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueNotifier;

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/cloud_identifier_source.dart';
import 'package:submersion/features/media/data/services/enrichment_service.dart';
import 'package:submersion/features/media/data/services/local_file_handle_factory.dart';
import 'package:submersion/features/media/data/services/local_file_link_service.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/data/services/photo_picker_service_desktop.dart';
import 'package:submersion/features/media/data/services/photo_picker_service_mobile.dart';
import 'package:submersion/features/media/presentation/providers/media_byte_retention.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_enqueue_provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/media/data/services/existing_media_matcher.dart';

/// Provider for the platform-appropriate PhotoPickerService.
///
/// Returns PhotoPickerServiceMobile on iOS, Android, and macOS.
/// Returns PhotoPickerServiceDesktop on Windows and Linux.
final photoPickerServiceProvider = Provider<PhotoPickerService>((ref) {
  if (HostPlatform.isWindows || HostPlatform.isLinux) {
    return PhotoPickerServiceDesktop();
  }
  return PhotoPickerServiceMobile();
});

/// How many photo pickers are open right now.
///
/// A desktop drop lands on the window's one drop target even while a picker
/// covers the screen, and a second picker opened on top would clear the
/// first one's staged files: the Files tab's notifier is shared and not
/// autoDispose. The drop target reads this to turn such a drop away.
///
/// A [ValueNotifier] rather than provider state because the picker changes
/// it from initState and dispose, where Riverpod forbids provider writes.
final openPhotoPickerSessionsProvider = Provider<ValueNotifier<int>>((ref) {
  final sessions = ValueNotifier(0);
  ref.onDispose(sessions.dispose);
  return sessions;
});

/// Parameters for photo picker date range query.
class PhotoPickerParams {
  final DateTime startTime;
  final DateTime endTime;

  const PhotoPickerParams({required this.startTime, required this.endTime});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PhotoPickerParams &&
          startTime == other.startTime &&
          endTime == other.endTime;

  @override
  int get hashCode => Object.hash(startTime, endTime);
}

/// Provider for fetching assets in a date range.
///
/// Pass [PhotoPickerParams] with the dive's time window (with buffer).
final assetsInDateRangeProvider =
    FutureProvider.family<List<AssetInfo>, PhotoPickerParams>((
      ref,
      params,
    ) async {
      final service = ref.watch(photoPickerServiceProvider);
      return service.getAssetsInDateRange(params.startTime, params.endTime);
    });

/// Provider for photo library permission status.
final photoPermissionProvider = FutureProvider<PhotoPermissionStatus>((
  ref,
) async {
  final service = ref.watch(photoPickerServiceProvider);
  return service.checkPermission();
});

/// Provider for getting a thumbnail for a specific asset.
///
/// Auto-disposing with a retention window. Riverpod 3 keeps a family entry
/// forever by default, so scrolling a large picker used to leave one thumbnail
/// buffer per asset on the heap for the process lifetime (#1175).
final assetThumbnailProvider = FutureProvider.family<Uint8List?, String>((
  ref,
  assetId,
) async {
  retainFor(ref, thumbnailRetention);
  final service = ref.watch(photoPickerServiceProvider);
  return service.getThumbnail(assetId);
}, isAutoDispose: true);

/// The longest edge, in pixels, the Select Photos grid asks the gallery for
/// and decodes its thumbnails at: a 120 pt row on a 3x screen (issue #5178).
const int kPhotoPickerGridThumbnailEdge = 360;

/// [assetThumbnailProvider] at [kPhotoPickerGridThumbnailEdge], for the
/// Select Photos grid, whose justified rows are taller than the 200 px
/// default thumbnail on a high-density screen (issue #5178). Auto-disposing
/// with the same retention window.
final assetGridThumbnailProvider = FutureProvider.family<Uint8List?, String>((
  ref,
  assetId,
) async {
  retainFor(ref, thumbnailRetention);
  final service = ref.watch(photoPickerServiceProvider);
  return service.getThumbnail(assetId, size: kPhotoPickerGridThumbnailEdge);
}, isAutoDispose: true);

/// Provider for getting full-resolution image bytes for a specific asset.
///
/// Use this for displaying photos in the full-screen viewer.
///
/// Cached to avoid repeated fetches during swipe navigation, but only for
/// [fullResolutionRetention] after the last watcher leaves. These are
/// megabyte-scale buffers and the cache used to be permanent, so a long
/// browsing session accumulated every photo it had shown (#1175).
final assetFullResolutionProvider = FutureProvider.family<Uint8List?, String>((
  ref,
  assetId,
) async {
  retainFor(ref, fullResolutionRetention);
  final service = ref.watch(photoPickerServiceProvider);
  return service.getFileBytes(assetId);
}, isAutoDispose: true);

/// Provider for getting a video file path for playback.
///
/// Use this for video playback, which requires a file path rather than raw bytes.
/// Results are cached by Riverpod to avoid repeated fetches during swipe navigation.
final assetFilePathProvider = FutureProvider.family<String?, String>((
  ref,
  assetId,
) async {
  final service = ref.watch(photoPickerServiceProvider);
  return service.getFilePath(assetId);
});

/// State for the photo picker selection.
class PhotoPickerState {
  /// Currently selected asset IDs.
  final Set<String> selectedIds;

  /// Asset IDs already linked to this dive (shown dimmed, non-selectable).
  final Set<String> alreadyLinkedIds;

  /// Whether permission has been requested.
  final bool permissionRequested;

  /// Current permission status.
  final PhotoPermissionStatus? permissionStatus;

  /// Whether assets are currently loading.
  final bool isLoading;

  /// Error message if loading failed.
  final String? error;

  const PhotoPickerState({
    this.selectedIds = const {},
    this.alreadyLinkedIds = const {},
    this.permissionRequested = false,
    this.permissionStatus,
    this.isLoading = false,
    this.error,
  });

  PhotoPickerState copyWith({
    Set<String>? selectedIds,
    Set<String>? alreadyLinkedIds,
    bool? permissionRequested,
    PhotoPermissionStatus? permissionStatus,
    bool? isLoading,
    String? error,
  }) {
    return PhotoPickerState(
      selectedIds: selectedIds ?? this.selectedIds,
      alreadyLinkedIds: alreadyLinkedIds ?? this.alreadyLinkedIds,
      permissionRequested: permissionRequested ?? this.permissionRequested,
      permissionStatus: permissionStatus ?? this.permissionStatus,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }

  /// Whether permission is granted (authorized or limited).
  bool get hasPermission =>
      permissionStatus == PhotoPermissionStatus.authorized ||
      permissionStatus == PhotoPermissionStatus.limited;

  /// Number of selected assets.
  int get selectionCount => selectedIds.length;
}

/// Notifier for managing photo picker selection state.
class PhotoPickerNotifier extends StateNotifier<PhotoPickerState> {
  final PhotoPickerService _service;

  PhotoPickerNotifier(this._service) : super(const PhotoPickerState());

  /// Request photo library permission.
  Future<void> requestPermission() async {
    state = state.copyWith(isLoading: true);

    try {
      final status = await _service.requestPermission();
      if (!mounted) return;
      state = state.copyWith(
        permissionRequested: true,
        permissionStatus: status,
        isLoading: false,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        error: 'Failed to request permission: $e',
      );
    }
  }

  /// Check current permission status without prompting.
  Future<void> checkPermission() async {
    try {
      final status = await _service.checkPermission();
      if (!mounted) return;
      state = state.copyWith(permissionStatus: status);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(error: 'Failed to check permission: $e');
    }
  }

  /// Set already-linked asset IDs (shown dimmed, non-selectable).
  void setAlreadyLinkedIds(Set<String> ids) {
    state = state.copyWith(alreadyLinkedIds: ids);
  }

  /// Toggle selection of an asset.
  void toggleSelection(String assetId) {
    if (state.alreadyLinkedIds.contains(assetId)) return;

    final newSelection = Set<String>.from(state.selectedIds);
    if (newSelection.contains(assetId)) {
      newSelection.remove(assetId);
    } else {
      newSelection.add(assetId);
    }
    state = state.copyWith(selectedIds: newSelection);
  }

  /// Select all provided assets, excluding any already-linked IDs.
  void selectAll(List<String> assetIds) {
    final filtered = assetIds
        .where((id) => !state.alreadyLinkedIds.contains(id))
        .toSet();
    state = state.copyWith(selectedIds: filtered);
  }

  /// Clear all selections.
  void clearSelection() {
    state = state.copyWith(selectedIds: {});
  }

  /// Check if an asset is selected.
  bool isSelected(String assetId) => state.selectedIds.contains(assetId);

  /// Clear any error state.
  void clearError() {
    state = state.copyWith(error: null);
  }
}

/// StateNotifierProvider for photo picker state management.
///
/// autoDispose scopes the selection to one picker session. The picker is
/// opened from a dive or a dive site, and a global selection carried the
/// photos picked for one owner into the next session as preselected
/// (issue #1996). [PhotoPickerPage] watches this for its whole lifetime, so
/// the state still survives switching between its tabs.
final photoPickerNotifierProvider =
    StateNotifierProvider.autoDispose<PhotoPickerNotifier, PhotoPickerState>((
      ref,
    ) {
      final service = ref.watch(photoPickerServiceProvider);
      return PhotoPickerNotifier(service);
    });

/// Provider for the enrichment service (singleton).
final enrichmentServiceProvider = Provider<EnrichmentService>((ref) {
  return const EnrichmentService();
});

/// Provider for the media import service.
// no-tick: a service rather than a cached query result. The dive repository
// is read inside a closure each time a pick is imported.
final mediaImportServiceProvider = Provider<MediaImportService>((ref) {
  return MediaImportService(
    mediaRepository: MediaRepository(),
    enrichmentService: ref.watch(enrichmentServiceProvider),
    onMediaCreated: ref.watch(mediaStoreEnqueueProvider),
    linkedGalleryAssets: ref.watch(linkedGalleryAssetsProvider),
    cloudIdentifiers: const PhotoManagerCloudIdentifierSource(),
    // Read when a pick is imported, not when the service is built, so a
    // screen that only holds the service needs no dive repository.
    primarySourceEntry: (diveId) =>
        ref.read(diveRepositoryProvider).getPrimarySourceEntry(diveId),
    // A pick the diver already has is linked, not copied (issue #5272).
    linkExisting: (item) => ExistingMediaLinker(
      DatabaseService.instance.database,
    ).linkExisting(item),
  );
});

/// Links files in place as `localFile` rows (no byte copy). Used by the
/// import wizard for photos a logbook referenced by path.
final localFileLinkServiceProvider = Provider<LocalFileLinkService>((ref) {
  return LocalFileLinkService(
    mediaRepository: ref.watch(mediaRepositoryProvider),
    handles: LocalFileHandleFactory(
      platform: ref.watch(localMediaPlatformProvider),
      bookmarkStorage: ref.watch(localBookmarkStorageProvider),
    ),
    readMetadata: ref.watch(exifExtractorProvider).extract,
    onMediaCreated: ref.watch(mediaStoreEnqueueProvider),
  );
});
