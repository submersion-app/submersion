import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/reports/inventory_photos.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media_store/data/image_resize_job.dart';
import 'package:submersion/features/media_store/data/native_image_resize.dart';

const _log = LoggerService('InventoryPhotoLoader');

/// The name a gallery rendition is decoded under: the gallery always answers
/// a sized request with a JPEG.
const _renditionName = 'rendition.jpg';

/// Reads and scales the gear photos the equipment inventory prints (issues
/// #2024, #2148): each item's identification photos, its cover first, as
/// small JPEGs sized to the inventory's budget ([inventoryPhotoEdge]).
///
/// A photo whose original is not on this device is downloaded: the gallery
/// pulls an iCloud-only asset for its sized rendition, a photo linked by URL
/// is fetched from it, and a photo from another device comes from the media
/// store. The scaled copy lives only in
/// a staging file that is deleted once read; the photo itself stays a link.
///
/// Never throws: a photo that cannot be read is an unavailable entry, which
/// prints as an empty frame.
class InventoryPhotoLoader {
  InventoryPhotoLoader({
    required Future<List<MediaItem>> Function(String equipmentId)
    identificationPhotos,
    required Future<MediaItem?> Function(String equipmentId, String coverId)
    coverFor,
    required MediaSourceResolverRegistry registry,
    required Future<MediaSourceData?> Function(MediaItem item) remote,
    required Future<File> Function() stagingFile,
    required Future<Uint8List?> Function(Uri url) fetch,
    Future<ImageResizeResult> Function(ImageResizeRequest request) resize =
        resizeToJpegFileNative,
  }) : _identificationPhotos = identificationPhotos,
       _coverFor = coverFor,
       _registry = registry,
       _remote = remote,
       _stagingFile = stagingFile,
       _fetch = fetch,
       _resize = resize;

  final Future<List<MediaItem>> Function(String equipmentId)
  _identificationPhotos;
  final Future<MediaItem?> Function(String equipmentId, String coverId)
  _coverFor;
  final MediaSourceResolverRegistry _registry;
  final Future<MediaSourceData?> Function(MediaItem item) _remote;
  final Future<File> Function() _stagingFile;
  final Future<Uint8List?> Function(Uri url) _fetch;
  final Future<ImageResizeResult> Function(ImageResizeRequest request) _resize;

  /// The photos of [items], in print order, keyed by item id. An item with no
  /// photo has no entry. [onProgress] hears each photo as it is done.
  Future<Map<String, InventoryItemPhotos>> load(
    List<EquipmentItem> items, {
    void Function(int done, int total)? onProgress,
  }) async {
    // Every item's pick first, so the print size is known before any photo
    // is read.
    final picks =
        <String, ({List<MediaItem> picked, bool firstIsCover, int leftOut})>{};
    for (final item in items) {
      final pick = await _pick(item);
      if (pick.picked.isNotEmpty) picks[item.id] = pick;
    }
    final total = picks.values.fold(0, (sum, p) => sum + p.picked.length);
    final edge = inventoryPhotoEdge(total);

    var done = 0;
    final result = <String, InventoryItemPhotos>{};
    for (final MapEntry(key: id, value: pick) in picks.entries) {
      final photos = <InventoryPhoto>[];
      for (final media in pick.picked) {
        photos.add(await _loadOne(media, edge));
        onProgress?.call(++done, total);
      }
      result[id] = InventoryItemPhotos(
        photos: photos,
        firstIsCover: pick.firstIsCover,
        leftOut: pick.leftOut,
      );
    }
    return result;
  }

  Future<({List<MediaItem> picked, bool firstIsCover, int leftOut})> _pick(
    EquipmentItem item,
  ) async {
    try {
      final coverId = item.coverMediaId;
      final identification = await _identificationPhotos(item.id);
      final cover = coverId == null ? null : await _coverFor(item.id, coverId);
      return pickInventoryPhotos(identification, cover);
    } on Object catch (e, st) {
      _log.warning('Photos of ${item.id} unreadable', error: e, stackTrace: st);
      return (picked: const <MediaItem>[], firstIsCover: false, leftOut: 0);
    }
  }

  Future<InventoryPhoto> _loadOne(MediaItem item, int edge) async {
    File? staged;
    try {
      final source = await _source(item, edge);
      if (source == null) return const InventoryPhoto.unavailable();
      staged = await _stagingFile();
      final request = switch (source.data) {
        FileData(file: final file) => ImageResizeRequest.fromFile(
          sourcePath: file.path,
          destinationPath: staged.path,
          declaredName: source.name,
          maxDimension: edge,
          jpegQuality: inventoryPhotoJpegQuality,
        ),
        BytesData(bytes: final bytes) => ImageResizeRequest.fromBytes(
          bytes: bytes,
          destinationPath: staged.path,
          declaredName: source.name,
          maxDimension: edge,
          jpegQuality: inventoryPhotoJpegQuality,
        ),
        _ => null,
      };
      if (request == null) return const InventoryPhoto.unavailable();
      final resized = await _resize(request);
      if (resized.outcome != ImageResizeOutcome.written) {
        _log.warning('Photo ${item.id} not scaled: ${resized.error}');
        return const InventoryPhoto.unavailable();
      }
      return InventoryPhoto(await staged.readAsBytes());
    } on Object catch (e, st) {
      _log.warning('Photo ${item.id} unreadable', error: e, stackTrace: st);
      return const InventoryPhoto.unavailable();
    } finally {
      await _discard(staged);
    }
  }

  /// Where [item]'s pixels come from (this device's own source, else the
  /// media store) and the file name that tells the fallback decoder their
  /// format. Null when neither has them.
  Future<({MediaSourceData data, String? name})?> _source(
    MediaItem item,
    int edge,
  ) async {
    var native = await _native(item, edge);
    // A photo linked by URL is downloaded like any photo not on this device.
    // Only the URL is passed on: [_fetch] looks the credentials up for each
    // host it reaches, so a redirect never carries this host's sign-in.
    if (native case NetworkData(:final url)) {
      final bytes = await _fetch(url);
      native = bytes == null ? null : BytesData(bytes: bytes);
    }
    if (native != null && (native is FileData || native is BytesData)) {
      return (
        data: native,
        // The gallery answers with its rendition, a JPEG whatever the
        // original's name.
        name: item.sourceType == MediaSourceType.platformGallery
            ? _renditionName
            : item.originalFilename,
      );
    }
    // The store holds the original itself, in its own format.
    final remote = await _remote(item);
    return remote != null && (remote is FileData || remote is BytesData)
        ? (data: remote, name: item.originalFilename)
        : null;
  }

  /// The gallery serves a rendition at the asked size (and downloads an
  /// iCloud-only asset for it). Every other resolver's thumbnail is a fixed
  /// small cache whatever the target, so those read the original.
  Future<MediaSourceData?> _native(MediaItem item, int edge) async {
    try {
      final resolver = _registry.resolverFor(item.sourceType);
      return item.sourceType == MediaSourceType.platformGallery
          ? await resolver.resolveThumbnail(
              item,
              target: Size(edge.toDouble(), edge.toDouble()),
            )
          : await resolver.resolve(item);
    } on Object catch (e, st) {
      _log.warning(
        'Photo ${item.id} not resolved here',
        error: e,
        stackTrace: st,
      );
      return null;
    }
  }

  Future<void> _discard(File? staged) async {
    if (staged == null) return;
    try {
      if (await staged.exists()) await staged.delete();
    } on FileSystemException catch (e) {
      _log.warning('Staged photo not deleted: $e');
    }
  }
}
