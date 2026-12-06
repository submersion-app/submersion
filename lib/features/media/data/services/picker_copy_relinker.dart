import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/data/services/gallery_asset_reader.dart';
import 'package:submersion/features/media/data/services/library_search_outcome.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';

const _log = LoggerService('pickerCopyRelinker');

/// Moves a row whose Android picker cache copy is gone onto the photo
/// library asset it came from (issue #5400).
///
/// Before #5400 the Files tab and Identify linked an Android pick by the
/// copy file_picker makes in the app's cache, which the OS may clear. The
/// photo is usually still in the library: [find] looks for it by the row's
/// metadata (file name and capture time), and a match becomes the row's
/// pointer through [relink], so the row reads from the library from then on
/// and keeps its id, caption, tags and species findings.
class PickerCopyRelinker {
  PickerCopyRelinker({
    required Future<ResolutionResult> Function(MediaItem item) find,
    required GalleryAssetReader reader,
    required Future<void> Function(String mediaId, String assetId) relink,
  }) : _find = find,
       _reader = reader,
       _relink = relink;

  final Future<ResolutionResult> Function(MediaItem item) _find;
  final GalleryAssetReader _reader;
  final Future<void> Function(String mediaId, String assetId) _relink;

  /// The photo [item] came from, read from the library, with the row moved
  /// onto it; an inconclusive answer when the library could not be searched;
  /// null when it was searched and holds nothing that reads.
  Future<MediaSourceData?> relink(MediaItem item) async {
    final found = await _find(item);
    final outcome = await librarySearchOutcome(found, _reader);
    final assetId = found.localAssetId;
    if (outcome == null || outcome is UnavailableData || assetId == null) {
      return outcome;
    }
    try {
      await _relink(item.id, assetId);
      _log.info('Moved media ${item.id} onto library photo $assetId');
    } on Object catch (error, stackTrace) {
      // The photo still shows: the search is cached, so the next read finds
      // it at once and tries the move again.
      _log.error(
        'Could not move media ${item.id} onto library photo $assetId',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return outcome;
  }
}
