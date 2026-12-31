import 'dart:io';
import 'dart:typed_data';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/features/media_store/presentation/providers/kept_copies_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/data/services/run_media_resolvers.dart';

/// What `identificationImageOf` would read for the photo [item], but only
/// from what is on this device: for a photo a run reads before its turn
/// (issue #6264). Nothing is downloaded and nothing cached is removed, since
/// the run notes what an item has here only when it asks for it (issue
/// #5127). Null for anything missing, out of date, unreadable or slow to
/// answer, which is then read in its turn. [libraryOriginalHere] says
/// whether the photo library holds an item's original here.
Future<IdentificationImage?> identificationImageHere(
  Ref ref,
  MediaItem item, {
  required Future<bool> Function(MediaItem item) libraryOriginalHere,
}) async {
  final local = item.localPath;
  var refused = false;
  if (local != null && local.isNotEmpty) {
    switch (await lookForFile(local)) {
      case FileLook.opens:
        return IdentificationImage.path(local);
      case FileLook.noAnswer:
        return null;
      case FileLook.refused:
        refused = true;
      case FileLook.missing:
        break;
    }
  }
  final bytes = await _bytesHere(
    ref,
    item,
    refused: refused,
    libraryOriginalHere: libraryOriginalHere,
  );
  return bytes == null ? null : IdentificationImage.bytes(bytes);
}

/// [refused]: the item's own file is here and only its bookmark opens it.
Future<Uint8List?> _bytesHere(
  Ref ref,
  MediaItem item, {
  required bool refused,
  required Future<bool> Function(MediaItem item) libraryOriginalHere,
}) async {
  final type = item.sourceType;
  // Every other source goes to the network first, even with a copy here.
  if (type != MediaSourceType.platformGallery &&
      type != MediaSourceType.localFile &&
      type != MediaSourceType.mediaStore) {
    return null;
  }
  final inLibrary = item.platformAssetId != null;
  if (inLibrary && !await libraryOriginalHere(item)) return null;
  if (type != MediaSourceType.mediaStore && (inLibrary || refused)) {
    final native = await ref
        .read(mediaSourceResolverRegistryProvider)
        .resolverFor(type)
        .resolve(item);
    final bytes = await _read(native);
    if (bytes != null) return bytes;
  }
  final kept = await ref
      .read(keptCopiesLookupProvider)
      .find(item, thumbnail: false);
  if (kept != null) return _read(kept);
  return _cachedBytes(ref, item);
}

/// The media store's copy of [item] cached here, where reading the item
/// would use it as it is: its original, or its rendition where that is what
/// is read ([readsStoreRendition]) and no newer one was uploaded.
Future<Uint8List?> _cachedBytes(Ref ref, MediaItem item) async {
  final hash = item.contentHash;
  if (hash == null || hash.isEmpty) return null;
  final rendition = readsStoreRendition(item);
  if (!rendition && item.remoteUploadedAt == null) return null;
  final cache = (await ref.read(mediaStoreRuntimeProvider.future))?.cache;
  final file = await cache?.peek(
    hash,
    rendition ? MediaCacheKind.rendition : MediaCacheKind.original,
    freshAfter: rendition ? item.remoteCompressedUploadedAt : null,
  );
  return file == null ? null : _read(FileData(file: file));
}

Future<Uint8List?> _read(MediaSourceData data) async {
  switch (data) {
    case BytesData(:final bytes):
      return bytes;
    case FileData(:final file):
      try {
        return await file.readAsBytes();
      } on FileSystemException {
        return null;
      }
    case NetworkData():
    case UnavailableData():
      return null;
  }
}
