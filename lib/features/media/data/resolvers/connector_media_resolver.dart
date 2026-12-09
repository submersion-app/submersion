import 'dart:ui' show Size;

import 'package:submersion/core/services/lightroom/lightroom_api_client.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/immich/immich_media.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/core/services/media_store/store_keys.dart';

/// Resolver for `serviceConnector` media rows. Dispatches by the row's
/// connector type; v1 knows only Lightroom.
///
/// This is the single source of connector bytes for BOTH display (via
/// MediaItemView) and store upload (MediaUploadPipeline materializes
/// through the registry). On devices without the connector account it
/// declines via [canResolveOnThisDevice]; those devices display through
/// the media store fallback instead.
///
/// Rendition bytes are cached in the media store cache pools once the
/// row's contentHash is stamped by the upload pipeline: the rendition IS
/// this row's store content, so the hash of freshly-downloaded bytes can
/// be verified against it before entering the content-addressed cache.
class ConnectorMediaResolver implements MediaSourceResolver {
  ConnectorMediaResolver({
    required bool hasLightroomAccount,
    required Future<LightroomApiClient?> Function() apiClient,
    required Future<String?> Function() catalogId,
    required Future<MediaCacheStore?> Function() cache,
    MediaSourceResolver? immich,
  }) : _immich = immich,
       _hasLightroomAccount = hasLightroomAccount,
       _apiClient = apiClient,
       _catalogId = catalogId,
       _cache = cache;

  /// Serves Immich items, which are never stored; null declines them.
  final MediaSourceResolver? _immich;
  final bool _hasLightroomAccount;
  final Future<LightroomApiClient?> Function() _apiClient;
  final Future<String?> Function() _catalogId;
  final Future<MediaCacheStore?> Function() _cache;
  final _log = LoggerService.forClass(ConnectorMediaResolver);

  @override
  MediaSourceType get sourceType => MediaSourceType.serviceConnector;

  @override
  bool canResolveOnThisDevice(MediaItem item) => isImmichItem(item)
      ? _immich?.canResolveOnThisDevice(item) ?? false
      : _hasLightroomAccount && item.remoteAssetId != null;

  @override
  Future<MediaSourceData> resolve(MediaItem item) => isImmichItem(item)
      ? _immich?.resolve(item) ?? Future.value(_noImmich)
      : _resolveRendition(item, size: '2048', kind: MediaCacheKind.original);

  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) => isImmichItem(item)
      ? _immich?.resolveThumbnail(item, target: target) ??
            Future.value(_noImmich)
      : _resolveRendition(
          item,
          size: 'thumbnail2x',
          kind: MediaCacheKind.thumb,
        );

  static const _noImmich = UnavailableData(
    kind: UnavailableKind.signInRequired,
  );

  @override
  Future<VerifyResult> verify(MediaItem item) async {
    if (isImmichItem(item)) {
      return _immich?.verify(item) ?? VerifyResult.unauthenticated;
    }
    if (!_hasLightroomAccount) return VerifyResult.unauthenticated;
    if (item.remoteAssetId == null) return VerifyResult.notFound;
    return VerifyResult.available;
  }

  /// The cache pool a rendition request targets also names its tier: the
  /// connector fetches a 'thumbnail2x' rendition into the thumb pool and a
  /// '2048' rendition into the originals pool.
  ServedTier _tierFor(MediaCacheKind kind) =>
      kind == MediaCacheKind.thumb ? ServedTier.thumbnail : ServedTier.original;

  Future<MediaSourceData> _resolveRendition(
    MediaItem item, {
    required String size,
    required MediaCacheKind kind,
  }) async {
    final remoteAssetId = item.remoteAssetId;
    if (remoteAssetId == null) {
      return const UnavailableData(kind: UnavailableKind.notFound);
    }
    if (!_hasLightroomAccount) {
      return const UnavailableData(kind: UnavailableKind.signInRequired);
    }

    // Lightroom serves a poster-frame JPEG for a video asset at every
    // rendition size (LightroomApiClient.getRendition), so a video row's
    // bytes here are always a decodable image rather than the video itself.
    // MediaItemView cannot tell the two apart from the row alone, and its
    // default reading of a video's FileData is "not decodable".
    final isPoster = item.isVideo;

    try {
      final cache = await _cache();
      final contentHash = item.contentHash;

      if (cache != null && contentHash != null) {
        // A thumbnail takes the cheap hit first, as on the store path.
        final cached =
            (kind == MediaCacheKind.thumb
                ? await cache.peekThumb(contentHash)
                : null) ??
            await cache.get(contentHash, kind);
        if (cached != null) {
          return FileData(
            file: cached,
            isPoster: isPoster,
            servedFrom: ServedFrom.connectorCache,
            servedTier: _tierFor(kind),
          );
        }
      }

      final api = await _apiClient();
      final catalogId = await _catalogId();
      if (api == null || catalogId == null) {
        return const UnavailableData(kind: UnavailableKind.signInRequired);
      }
      final bytes = await api.getRendition(
        catalogId: catalogId,
        assetId: remoteAssetId,
        size: size,
      );

      // Enter the content-addressed cache only when the bytes provably ARE
      // the row's content: full renditions verify against contentHash;
      // thumbs are derived and keyed by the original's hash unverified,
      // mirroring the store pipeline's thumb semantics.
      if (cache != null && contentHash != null) {
        final staging = await cache.stagingFile();
        try {
          await staging.writeAsBytes(bytes, flush: true);
          if (kind == MediaCacheKind.thumb) {
            final file = await cache.put(
              contentHash,
              kind,
              staging,
              extension: 'jpg',
            );
            return FileData(
              file: file,
              isPoster: isPoster,
              servedFrom: ServedFrom.connectorNetwork,
              servedTier: _tierFor(kind),
            );
          }
          final digest = await sha256OfFile(staging);
          if (digest.hash == contentHash) {
            final file = await cache.put(
              contentHash,
              kind,
              staging,
              extension: 'jpg',
            );
            return FileData(
              file: file,
              isPoster: isPoster,
              servedFrom: ServedFrom.connectorNetwork,
              servedTier: _tierFor(kind),
            );
          }
        } finally {
          if (await staging.exists()) {
            await staging.delete();
          }
        }
      }
      // Reached only when the bytes could not enter the content-addressed
      // cache (no hash on the row, or a rendition that failed verification),
      // so they were still pulled from the API on this call.
      return BytesData(
        bytes: bytes,
        servedFrom: ServedFrom.connectorNetwork,
        servedTier: _tierFor(kind),
      );
    } on LightroomApiException catch (e) {
      _log.warning('Lightroom rendition $size failed for ${item.id}: $e');
      return UnavailableData(
        kind: e.statusCode == 401
            ? UnavailableKind.unauthenticated
            : UnavailableKind.networkError,
        userMessage: e.message,
      );
    } on Exception catch (e) {
      _log.warning('Lightroom resolve failed for ${item.id}: $e');
      return const UnavailableData(kind: UnavailableKind.networkError);
    }
  }
}
