import 'package:photo_manager/photo_manager.dart' as pm;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/gallery_asset_reader.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';

const _log = LoggerService('pickerCopyRelinker');

/// Moves [item] onto library asset [assetId] through [repository], only while
/// the row still points at the picker copy the search was for: where the
/// resolver read it, `localPath`, else `filePath`.
///
/// [linkedOnDive] answers the library assets the row's dive links as this
/// device knows them. The repository sees only the ids rows store, and a
/// photo re-added on another device stores that device's id (#885), so it
/// is asked first: the dead row stays rather than show the photo twice. A
/// list that cannot be read leaves the repository's own check.
Future<bool> relinkPickerRow(
  MediaRepository repository,
  MediaItem item,
  String assetId, {
  Future<Set<String>> Function(String diveId)? linkedOnDive,
}) async {
  final diveId = item.diveId;
  if (diveId != null && linkedOnDive != null) {
    try {
      if ((await linkedOnDive(diveId)).contains(assetId)) return false;
    } on Object catch (error) {
      _log.warning(
        'Could not read the photos dive $diveId links',
        error: error,
      );
    }
  }
  return repository.relinkToGalleryAsset(
    item.id,
    assetId: assetId,
    fromPath: item.localPath ?? item.filePath ?? '',
  );
}

/// A photo library asset found by its file name.
class GalleryNamedAsset {
  const GalleryNamedAsset({
    required this.id,
    required this.name,
    required this.createDateTime,
    required this.isPhotoOrVideo,
    this.width,
    this.height,
    this.durationSeconds,
  });

  final String id;
  final String name;

  /// Whether the asset is a photo or a video. MediaStore holds audio and
  /// other files too, under the same names, and a gallery row can show only
  /// a photo or a video.
  final bool isPhotoOrVideo;

  /// When the library dates the asset (local time, as photo_manager gives
  /// it).
  final DateTime createDateTime;

  /// The asset's pixel size and a video's length, where the library knows
  /// them (0 or null when it does not).
  final int? width;
  final int? height;
  final int? durationSeconds;
}

/// Whether [asset] has the shape [item] recorded: the same pixel size,
/// either way round (a turned photo), and for a video the same length to
/// within a second of rounding. A value either side does not know is not
/// held against the match.
bool _sameShape(GalleryNamedAsset asset, MediaItem item) {
  bool known(int? v) => v != null && v > 0;
  final w = item.width, h = item.height;
  final aw = asset.width, ah = asset.height;
  if (known(w) && known(h) && known(aw) && known(ah)) {
    final same = (w == aw && h == ah) || (w == ah && h == aw);
    if (!same) return false;
  }
  final d = item.durationSeconds, ad = asset.durationSeconds;
  if (known(d) && known(ad) && (d! - ad!).abs() > 1) return false;
  return true;
}

/// Finds photo library assets by exact file name.
abstract class GalleryNameSearch {
  Future<List<GalleryNamedAsset>> assetsNamed(String fileName);
}

/// [GalleryNameSearch] over Android's MediaStore, through photo_manager.
/// Used only where content URIs are read (Android).
// coverage:ignore-start
class MediaStoreNameSearch implements GalleryNameSearch {
  const MediaStoreNameSearch();

  @override
  Future<List<GalleryNamedAsset>> assetsNamed(String fileName) async {
    // photo_manager takes the selection as SQL text with no arguments, so
    // the name is passed as a quoted literal with its quotes doubled. It is
    // a file name from this device's own row, matched for equality only.
    // A custom selection replaces photo_manager's own photo-or-video
    // condition, so it is restated: MediaStore holds audio and documents
    // under the same names (media_type 1 is an image, 3 a video).
    final literal = "'${fileName.replaceAll("'", "''")}'";
    final assets = await pm.PhotoManager.getAssetListRange(
      start: 0,
      // Far past any real run of files sharing one name; the match below
      // still needs exactly one within a day of the row.
      end: 500,
      filterOption: pm.CustomFilter.sql(
        // NOCASE, as the match below compares names.
        where:
            '_display_name = $literal COLLATE NOCASE AND media_type IN (1, 3)',
      ),
    );
    return [
      for (final asset in assets)
        GalleryNamedAsset(
          id: asset.id,
          name: await asset.titleAsync,
          createDateTime: asset.createDateTime,
          isPhotoOrVideo:
              asset.type == pm.AssetType.image ||
              asset.type == pm.AssetType.video,
          width: asset.width,
          height: asset.height,
          durationSeconds: asset.duration,
        ),
    ];
  }
}
// coverage:ignore-end

/// Moves a row whose Android picker cache copy is gone onto the photo
/// library asset it came from (issue #5400).
///
/// Before #5400 the Files tab and Identify linked an Android pick by the
/// copy file_picker makes in the app's cache, which the OS may clear. The
/// photo is usually still in the library under the same file name. The
/// capture time cannot find it: the row holds a video's recording START
/// (issue #5063) and any capture-time correction the diver applied, while
/// Android dates a video by when it was saved, a clip's length later. So
/// the library is asked for the file name, and the one asset of that name
/// dated within [_window] of the row (and of the row's pixel size and clip
/// length, where it recorded them) becomes the row's pointer through the
/// move, keeping its id, caption, tags and species findings. The move is
/// refused for a row whose dive already links that photo, re-added after the
/// copy went: the dead row then stays as it is rather than show it twice.
///
/// The row keeps no record of which app the pick came from: the same cache
/// path held a Drive or document pick. The size and length check keeps such
/// a row off a different library file that shares its name and day, but
/// only where the row recorded them: in practice a photo's EXIF pixel size.
/// A picked video recorded neither (its metadata read gives no size or
/// length), so a video is matched by name and day alone.
///
/// A search that looked and found nothing is remembered for the session,
/// so a dead row does not query the library on every render.
class PickerCopyRelinker {
  PickerCopyRelinker({
    required GalleryNameSearch search,
    required Future<PhotoPermissionStatus> Function() permission,
    required GalleryAssetReader reader,
    required Future<bool> Function(MediaItem item, String assetId) relink,
  }) : _search = search,
       _permission = permission,
       _reader = reader,
       _relink = relink;

  final GalleryNameSearch _search;
  final Future<PhotoPermissionStatus> Function() _permission;
  final GalleryAssetReader _reader;
  final Future<bool> Function(MediaItem item, String assetId) _relink;

  /// Rows the library was searched for this session and did not hold.
  final Set<String> _missed = {};

  /// How far the library's date may sit from the row's capture time: a day
  /// absorbs any time zone reading and a capture-time correction, and the
  /// clip's own length is added for a video.
  static Duration _window(MediaItem item) =>
      Duration(days: 1, seconds: item.durationSeconds ?? 0);

  /// The photo [item] came from, read from the library, with the row moved
  /// onto it; an inconclusive answer when the library could not be searched
  /// in full; null when it was searched and holds nothing that reads.
  Future<MediaSourceData?> relink(MediaItem item) async {
    final name = item.originalFilename;
    if (name == null || name.isEmpty || _missed.contains(item.id)) {
      return null;
    }
    final permission = await _permission();
    final limited = permission == PhotoPermissionStatus.limited;
    if (!limited && permission != PhotoPermissionStatus.authorized) {
      // Not looked at, so not a miss: the diver may allow access.
      return const UnavailableData(kind: UnavailableKind.accessDenied);
    }
    final window = _window(item);
    final matches = [
      for (final asset in await _search.assetsNamed(name))
        if (asset.isPhotoOrVideo &&
            asset.name.toLowerCase() == name.toLowerCase() &&
            asset.createDateTime.difference(item.takenAt).abs() <= window &&
            _sameShape(asset, item))
          asset,
    ];
    if (matches.length != 1) {
      // A limited selection hides photos the device does have.
      if (limited && matches.isEmpty) {
        return const UnavailableData(
          kind: UnavailableKind.accessDenied,
          limitedAccess: true,
        );
      }
      _missed.add(item.id);
      return null;
    }
    final assetId = matches.single.id;
    final data = await readGalleryOriginal(_reader, assetId);
    if (data == null) {
      _missed.add(item.id);
      return null;
    }
    try {
      if (!await _relink(item, assetId)) {
        // Not moved: the row's dive already has the photo again (the diver
        // re-added it), so the dead row stays as it is rather than show it
        // twice; or the row changed meanwhile and its next read decides.
        _log.info('Left media ${item.id} off library photo $assetId');
        _missed.add(item.id);
        return null;
      }
      _log.info('Moved media ${item.id} onto library photo $assetId');
    } on Object catch (error, stackTrace) {
      // The photo still shows; the next read searches again and retries.
      _log.error(
        'Could not move media ${item.id} onto library photo $assetId',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return data;
  }
}
