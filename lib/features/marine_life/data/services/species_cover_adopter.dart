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
    required Future<String> Function() deviceId,
  }) : _imports = imports,
       _media = media,
       _matcher = matcher,
       _linked = linkedGalleryAssets,
       _tagging = tagging,
       _covers = covers,
       _enqueueUpload = enqueueUpload,
       _deviceId = deviceId;

  final MediaImportService _imports;
  final MediaRepository _media;

  /// Built for each pick: a matcher holds a database, which a restore or a
  /// library adopt can swap while the adopter lives.
  final ExistingMediaMatcher Function() _matcher;
  final LinkedGalleryAssets _linked;
  final SpeciesTaggingService _tagging;
  final SpeciesCoverRepository _covers;
  final void Function(String mediaId) _enqueueUpload;
  final Future<String> Function() _deviceId;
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
      await _queueIfNewlyEligible(mediaId);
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

  /// Makes one of the species' own pictures the cover (a crop when
  /// [identificationId] is set), and queues it for upload when that makes
  /// it newly eligible: a photo kept with no place (issue #5771).
  Future<void> useTile({
    required String diverId,
    required String speciesId,
    required String mediaId,
    String? identificationId,
  }) async {
    await _covers.setCover(
      diverId: diverId,
      speciesId: speciesId,
      mediaId: mediaId,
      identificationId: identificationId,
    );
    await _queueIfNewlyEligible(mediaId);
  }

  /// Queues [mediaId] when being a cover is what makes it uploadable: on no
  /// record of the logbook, not copied yet, and made on this device. A row
  /// on a dive or site was eligible already; another device's row is that
  /// device's to upload, as `MediaRepository` decides for backfill.
  Future<void> _queueIfNewlyEligible(String mediaId) async {
    final item = await _media.getMediaById(mediaId);
    if (item == null || item.owners.isNotEmpty) return;
    if (item.remoteUploadedAt != null) return;
    final origin = item.originDeviceId;
    if (origin != null && origin != await _deviceId()) return;
    _enqueueUpload(mediaId);
  }

  Future<String> _importKept(AssetInfo asset) async {
    // Queued only once it is the cover: until then it is not uploadable,
    // and a failed tag or cover write must upload nothing.
    final result = await _imports.importPhotosUnplaced(
      selectedAssets: [asset],
      queueUploads: false,
    );
    if (result.failures.isNotEmpty) {
      throw StateError(result.failures.values.first);
    }
    if (result.imported.isNotEmpty) return result.imported.single.id;
    if (result.linked.isNotEmpty) return result.linked.single;
    // Skipped as a picture already kept with no place, under the asset id
    // of the device that kept it (#885): the row this device knows it by.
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
