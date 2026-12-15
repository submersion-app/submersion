import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/marine_life/data/repositories/species_cover_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/existing_media_matcher.dart';
import 'package:submersion/features/media/data/services/linked_gallery_assets.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/data/services/species_tagging_service.dart';

/// Makes a picture from outside the app the cover of a species (issue
/// #5771): the diver's own photo not yet in Submersion, or anyone else's.
///
/// The picture is linked where it lives, never copied. A picture the diver
/// already has (on one of their records, or kept with no place) is reused;
/// otherwise it is kept in the library with no place. Either way it is
/// tagged with the species, so the cover query finds it, then made the
/// cover, which makes it eligible for cloud copies.
class SpeciesCoverAdopter {
  SpeciesCoverAdopter({
    required MediaImportService imports,
    required MediaRepository media,
    required ExistingMediaMatcher Function() matcher,
    required LinkedGalleryAssets linkedGalleryAssets,
    required SpeciesTaggingService tagging,
    required SpeciesCoverRepository covers,
    required void Function(String mediaId) enqueueUpload,
  }) : _imports = imports,
       _media = media,
       _matcher = matcher,
       _linked = linkedGalleryAssets,
       _tagging = tagging,
       _covers = covers,
       _enqueueUpload = enqueueUpload;

  final MediaImportService _imports;
  final MediaRepository _media;

  /// Built for each pick: a matcher holds a database, which a restore or a
  /// library adopt can swap while the adopter lives.
  final ExistingMediaMatcher Function() _matcher;
  final LinkedGalleryAssets _linked;
  final SpeciesTaggingService _tagging;
  final SpeciesCoverRepository _covers;
  final void Function(String mediaId) _enqueueUpload;
  final _log = LoggerService.forClass(SpeciesCoverAdopter);

  /// Makes [asset] the cover of [speciesId] for [diverId] and returns its
  /// media id. A failure before the cover is written leaves the old cover.
  Future<String> adopt({
    required String diverId,
    required String speciesId,
    required AssetInfo asset,
  }) async {
    try {
      // The identity the import would give the row: a desktop pick is a
      // file, anything else a photo library asset.
      final path = asset.filePath;
      final isFile = path != null && path.isNotEmpty;
      final owned = await _matcher().match(
        platformAssetId: isFile ? null : asset.id,
        localPath: isFile ? path : null,
        diverId: diverId,
      );
      final kept = owned != null
          ? null
          : await _media.findUnplacedMatch(
              platformAssetId: isFile ? null : asset.id,
              localPath: isFile ? path : null,
            );
      final mediaId = owned ?? kept ?? await _importKept(asset);
      await _tagging.tagPhoto(mediaId: mediaId, speciesId: speciesId);
      await _covers.setCover(
        diverId: diverId,
        speciesId: speciesId,
        mediaId: mediaId,
      );
      // A new row was queued by the import, and a row on the diver's
      // records was eligible already; only a kept row is newly eligible.
      if (kept != null) _enqueueUpload(mediaId);
      return mediaId;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to make a picture the cover of species $speciesId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<String> _importKept(AssetInfo asset) async {
    final result = await _imports.importPhotosUnplaced(selectedAssets: [asset]);
    if (result.failures.isNotEmpty) {
      throw StateError(result.failures.values.first);
    }
    if (result.imported.isNotEmpty) return result.imported.single.id;
    if (result.linked.isNotEmpty) return result.linked.single;
    // Skipped as a picture already kept with no place, under the asset id
    // of the device that kept it (#885): the row this device knows it by.
    // That device holds the file and uploads it, so nothing is queued here.
    if (asset.filePath == null || asset.filePath!.isEmpty) {
      for (final row in await _media.getGalleryLinksUnplaced()) {
        if ((await _linked.idsOnThisDevice([row])).contains(asset.id)) {
          return row.id;
        }
      }
    }
    throw StateError('The picture was not imported');
  }
}
