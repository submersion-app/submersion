import 'package:flutter/widgets.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/marine_life/data/services/species_cover_adopter.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_gallery_providers.dart';
import 'package:submersion/features/media/data/services/existing_media_matcher.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/presentation/pages/media_import_view.dart';
import 'package:submersion/features/media/presentation/pages/photo_picker_launch.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/providers/species_media_providers.dart';
import 'package:submersion/features/media_store/domain/media_backup_status.dart';
import 'package:submersion/features/media_store/presentation/providers/library_thumbnails_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_enqueue_provider.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';

/// Makes a picture from outside the app a species' cover (issue #5771).
final speciesCoverAdopterProvider = Provider<SpeciesCoverAdopter>(
  (ref) => SpeciesCoverAdopter(
    imports: ref.watch(mediaImportServiceProvider),
    media: ref.watch(mediaRepositoryProvider),
    // Built per pick, so a swapped database is the one matched against.
    matcher: () => ExistingMediaMatcher(DatabaseService.instance.database),
    linkedGalleryAssets: ref.watch(linkedGalleryAssetsProvider),
    linkFile: ref.watch(localFileLinkServiceProvider).linkFileUnplaced,
    keepReadable: ref.watch(localFileLinkServiceProvider).keepReadable,
    tagging: ref.watch(speciesTaggingServiceProvider),
    covers: ref.watch(speciesCoverRepositoryProvider),
    enqueueUpload: ref.watch(mediaStoreEnqueueProvider),
    // The backfill's own reading of the store (MediaBackfillService).
    storeScope: () async {
      final storeId = await ref
          .read(mediaStoreAttachStateProvider)
          .attachedStoreId();
      final announced =
          (await ref.read(mediaStoresRepositoryProvider).getActive())?.id;
      return (
        storeId: storeId,
        takesOver: takesOverStores(storeId, announced),
        library: await ref.read(libraryThumbnailsPolicyProvider).rule(),
      );
    },
  ),
);

/// Picks the pictures a cover may come from: the photo library over all of
/// it (not a dive's window), or files on desktop. Null when cancelled.
typedef SpeciesCoverPicker =
    Future<List<AssetInfo>?> Function(BuildContext context);

/// The [SpeciesCoverPicker] the species page uses; a seam for tests.
final speciesCoverPickerProvider = Provider<SpeciesCoverPicker>(
  // coverage:ignore-start
  // The photo picker drives photo_manager and the OS file dialog.
  (ref) =>
      (context) => showPhotoPicker(
        context: context,
        diveStartTime: MediaImportView.libraryWindowStart,
        diveEndTime: DateTime.now().add(const Duration(days: 1)),
        buffer: Duration.zero,
        // Only the Gallery's choice comes back; Files and URL write rows of
        // their own.
        galleryOnly: true,
      ),
  // coverage:ignore-end
);
