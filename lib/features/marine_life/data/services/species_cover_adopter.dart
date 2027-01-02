import 'dart:io';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/marine_life/data/repositories/species_cover_repository.dart';
import 'package:submersion/features/marine_life/domain/entities/species_cover.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/existing_media_matcher.dart';
import 'package:submersion/features/media/data/services/linked_gallery_assets.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/data/services/species_tagging_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';

/// The store this device uploads to, whether it takes over rows copied to
/// another, and which photo library items need only a thumbnail.
typedef UploadScope = ({
  String? storeId,
  bool takesOver,
  LibraryThumbnailRule library,
});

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
    required Future<MediaItem> Function(String path) linkFile,
    required Future<void> Function(String mediaId, String path) keepReadable,
    required SpeciesTaggingService tagging,
    required SpeciesCoverRepository covers,
    required void Function(String mediaId) enqueueUpload,
    required Future<UploadScope> Function() storeScope,
  }) : _imports = imports,
       _media = media,
       _matcher = matcher,
       _linked = linkedGalleryAssets,
       _linkFile = linkFile,
       _keepReadable = keepReadable,
       _tagging = tagging,
       _covers = covers,
       _enqueueUpload = enqueueUpload,
       _storeScope = storeScope;

  final MediaImportService _imports;
  final MediaRepository _media;

  /// Built for each pick: a matcher holds a database, which a restore or a
  /// library adopt can swap while the adopter lives.
  final ExistingMediaMatcher Function() _matcher;
  final LinkedGalleryAssets _linked;

  /// Links a file in place with no owner, so that it can be reopened after a
  /// restart (`LocalFileLinkService.linkFileUnplaced`).
  final Future<MediaItem> Function(String path) _linkFile;

  /// Makes a file already linked one that this device can reopen after a
  /// restart too (`LocalFileLinkService.keepReadable`).
  final Future<void> Function(String mediaId, String path) _keepReadable;
  final SpeciesTaggingService _tagging;
  final SpeciesCoverRepository _covers;
  final void Function(String mediaId) _enqueueUpload;

  /// What this device uploads and where, as the backfill reads it.
  final Future<UploadScope> Function() _storeScope;
  final _log = LoggerService.forClass(SpeciesCoverAdopter);

  /// An unsaved item of [asset], as [adopt] would keep it, to show the
  /// picture before it is adopted: the species page's sitting holds the
  /// choice until Save (issue #5916). Writes nothing.
  MediaItem previewOf(AssetInfo asset) => _imports.unsavedItemFor(asset);

  /// Makes [asset] the cover of [speciesId] for [diverId] and returns its
  /// media id. A failure before the cover is written leaves the old cover.
  /// With [queueUpload] false the upload waits for the caller, which runs
  /// [queueIfNewlyEligible] once its own transaction has committed.
  Future<String> adopt({
    required String diverId,
    required String speciesId,
    required AssetInfo asset,
    bool queueUpload = true,
  }) {
    // The identity the import would give the row: a desktop pick is a
    // file, anything else a photo library asset.
    final path = asset.filePath;
    final isFile = path != null && path.isNotEmpty;
    return _adopt(
      diverId: diverId,
      speciesId: speciesId,
      platformAssetId: isFile ? null : asset.id,
      localPath: isFile ? path : null,
      importKept: () => _importKept(asset),
      setCover: (mediaId) => _covers.setCover(
        diverId: diverId,
        speciesId: speciesId,
        mediaId: mediaId,
      ),
      queueUpload: queueUpload,
    );
  }

  /// Makes the photo at [path] the cover of [speciesId] for [diverId] and
  /// returns its media id: one of a folder of pictures (issue #5694). The
  /// same as [adopt] otherwise, a failure leaving the old cover included.
  ///
  /// [replacing] is the cover the diver saw the species have, or null for
  /// none. Another one it got since, such as from a sync, is kept, and this
  /// throws a [SpeciesCoverChangedException].
  Future<String> adoptFile({
    required String diverId,
    required String speciesId,
    required String path,
    required SpeciesCover? replacing,
  }) async {
    final mediaId = await _adopt(
      diverId: diverId,
      speciesId: speciesId,
      localPath: path,
      // Both before anything is linked or tagged, which stays.
      ensureUsable: () async {
        // A row that links the file already does not say it still opens.
        await (await File(path).open()).close();
        await _covers.ensureNotReplaced(
          diverId: diverId,
          speciesId: speciesId,
          seen: replacing,
        );
      },
      importKept: () async => (await _linkFile(path)).id,
      setCover: (mediaId) => _covers.replaceCover(
        diverId: diverId,
        speciesId: speciesId,
        mediaId: mediaId,
        replacing: replacing,
      ),
      queueUpload: true,
    );
    // A row it reused may have been linked on another device, or by its path
    // alone.
    await _keepReadable(mediaId, path);
    return mediaId;
  }

  /// Reuses the picture of this identity when the diver already has it, else
  /// keeps a new one through [importKept], then tags it and makes it the
  /// cover through [setCover]. What [ensureUsable] throws stops it first.
  Future<String> _adopt({
    required String diverId,
    required String speciesId,
    String? platformAssetId,
    String? localPath,
    Future<void> Function()? ensureUsable,
    required Future<String> Function() importKept,
    required Future<void> Function(String mediaId) setCover,
    required bool queueUpload,
  }) async {
    try {
      await ensureUsable?.call();
      final owned = await _matcher().match(
        platformAssetId: platformAssetId,
        localPath: localPath,
        diverId: diverId,
      );
      final kept = owned != null
          ? null
          : await _media.findUnplacedMatch(
              platformAssetId: platformAssetId,
              localPath: localPath,
            );
      final mediaId = owned ?? kept ?? await importKept();
      await _tagging.tagPhoto(mediaId: mediaId, speciesId: speciesId);
      await setCover(mediaId);
      if (queueUpload) await queueIfNewlyEligible(mediaId);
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
  /// it newly eligible: a photo kept with no place (issue #5771). With
  /// [queueUpload] false the upload waits for the caller, as in [adopt].
  Future<void> useTile({
    required String diverId,
    required String speciesId,
    required String mediaId,
    String? identificationId,
    bool queueUpload = true,
  }) async {
    await _covers.setCover(
      diverId: diverId,
      speciesId: speciesId,
      mediaId: mediaId,
      identificationId: identificationId,
    );
    if (queueUpload) await queueIfNewlyEligible(mediaId);
  }

  /// Queues [mediaId] when a backfill would upload it now, by the
  /// backfill's own rule (`MediaRepository.isUploadCandidate`): a photo kept
  /// with no place becomes eligible by being a cover, while a row already
  /// copied, another device's row or a web link is left alone.
  ///
  /// Best effort: the cover is already written, and a lookup that fails
  /// only leaves the upload to the next backfill.
  Future<void> queueIfNewlyEligible(String mediaId) async {
    try {
      final scope = await _storeScope();
      final candidate = await _media.isUploadCandidate(
        mediaId,
        storeId: scope.storeId,
        takesOver: scope.takesOver,
        library: scope.library,
      );
      if (candidate) _enqueueUpload(mediaId);
    } catch (e, stackTrace) {
      _log.warning(
        'Could not check whether cover $mediaId needs uploading',
        error: e,
        stackTrace: stackTrace,
      );
    }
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
