import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:submersion/core/services/immich/immich_api_client.dart';
import 'package:submersion/core/services/lightroom/lightroom_api_client.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/core/services/media_store/store_keys.dart';

/// Fetches one rendition of an asset; null when this device cannot sign in.
typedef _RenditionFetch = Future<Uint8List?> Function(String remoteAssetId);

/// Resolver for `serviceConnector` media rows. Dispatches by
/// [MediaItem.connectorAccountId]: Immich accounts read Immich; the
/// Lightroom account or no account (rows from before accounts) read
/// Lightroom; any other account cannot be read here.
///
/// This is the single source of connector bytes for BOTH display (via
/// MediaItemView) and store upload (MediaUploadPipeline materializes
/// through the registry). On devices without the connector account or the
/// Immich key it declines via [canResolveOnThisDevice]; those devices
/// display through the media store fallback instead.
///
/// Rendition bytes are cached in the media store cache pools once the
/// row's contentHash is stamped by the upload pipeline: the rendition IS
/// this row's store content, so the hash of freshly-downloaded bytes can
/// be verified against it before entering the content-addressed cache.
/// For Immich the rendition is the preview (a video's is its poster frame).
/// The small Immich grid thumbnail never enters the cache.
class ConnectorMediaResolver
    implements
        MediaSourceResolver,
        TileThumbnailResolver,
        OriginalBytesResolver {
  ConnectorMediaResolver({
    required String? lightroomAccountId,
    required Future<LightroomApiClient?> Function() apiClient,
    required Future<String?> Function() catalogId,
    required Future<MediaCacheStore?> Function() cache,
    Set<String> immichAccountIds = const {},
    Set<String> immichSignedInIds = const {},
    Future<ImmichApiClient?> Function(String accountId)? immichClient,
  }) : _lightroomAccountId = lightroomAccountId,
       _apiClient = apiClient,
       _catalogId = catalogId,
       _cache = cache,
       _immichAccountIds = immichAccountIds,
       _immichSignedInIds = immichSignedInIds,
       _immichClient = immichClient;

  /// Null on a device without a Lightroom account.
  final String? _lightroomAccountId;
  final Future<LightroomApiClient?> Function() _apiClient;
  final Future<String?> Function() _catalogId;
  final Future<MediaCacheStore?> Function() _cache;

  /// The Immich accounts in the library.
  final Set<String> _immichAccountIds;

  /// The Immich accounts with an API key on this device.
  final Set<String> _immichSignedInIds;
  final Future<ImmichApiClient?> Function(String accountId)? _immichClient;
  final _log = LoggerService.forClass(ConnectorMediaResolver);

  @override
  MediaSourceType get sourceType => MediaSourceType.serviceConnector;

  bool _isImmich(MediaItem item) =>
      _immichAccountIds.contains(item.connectorAccountId);

  /// Rows of an unknown account are never sent to Lightroom.
  bool _signedIn(MediaItem item) {
    final accountId = item.connectorAccountId;
    if (_isImmich(item)) return _immichSignedInIds.contains(accountId);
    return _lightroomAccountId != null &&
        (accountId == null || accountId == _lightroomAccountId);
  }

  @override
  bool canResolveOnThisDevice(MediaItem item) =>
      _signedIn(item) && item.remoteAssetId != null;

  @override
  Future<MediaSourceData> resolve(MediaItem item) => _isImmich(item)
      ? _immichPreview(item)
      : _resolveRendition(
          item,
          label: 'Lightroom 2048',
          kind: MediaCacheKind.original,
          fetch: (id) => _lightroom(id, '2048'),
        );

  /// For Immich the preview too: the small Immich thumbnail is smaller than
  /// the store's thumb.
  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) => _isImmich(item)
      ? _immichPreview(item)
      : _resolveRendition(
          item,
          label: 'Lightroom thumbnail2x',
          kind: MediaCacheKind.thumb,
          fetch: (id) => _lightroom(id, 'thumbnail2x'),
        );

  @override
  Future<MediaSourceData> resolveTileThumbnail(
    MediaItem item, {
    required Size target,
  }) => _isImmich(item)
      ? _immichTileThumbnail(item)
      : resolveThumbnail(item, target: target);

  /// A cached store thumb serves first. A fetched one is never cached: the
  /// thumb pool keys by the row's hash, which these bytes do not match.
  Future<MediaSourceData> _immichTileThumbnail(MediaItem item) =>
      _resolveRendition(
        item,
        label: 'Immich thumbnail',
        kind: MediaCacheKind.thumb,
        cacheFetched: false,
        fetch: (id) => _immich(item, id, preview: false),
      );

  /// An Immich photo's original. A video's stays its poster (share and
  /// export stream or skip videos), and Lightroom has none to give, so its
  /// rendition.
  @override
  Future<MediaSourceData> resolveOriginal(MediaItem item) =>
      _isImmich(item) && !item.isVideo
      ? _resolveRendition(
          item,
          label: 'Immich original',
          kind: MediaCacheKind.original,
          readCache: false,
          cacheFetched: false,
          fetch: (id) => _immichOriginal(item, id),
        )
      : resolve(item);

  Future<Uint8List?> _immichOriginal(MediaItem item, String assetId) async {
    final accountId = item.connectorAccountId;
    if (accountId == null) return null;
    final client = await _immichClient?.call(accountId);
    return client?.original(assetId);
  }

  @override
  Future<VerifyResult> verify(MediaItem item) async {
    if (!_signedIn(item)) return VerifyResult.unauthenticated;
    if (item.remoteAssetId == null) return VerifyResult.notFound;
    return VerifyResult.available;
  }

  Future<MediaSourceData> _immichPreview(MediaItem item) => _resolveRendition(
    item,
    label: 'Immich preview',
    kind: MediaCacheKind.original,
    fetch: (id) => _immich(item, id, preview: true),
  );

  Future<Uint8List?> _lightroom(String assetId, String size) async {
    final api = await _apiClient();
    final catalogId = await _catalogId();
    if (api == null || catalogId == null) return null;
    return api.getRendition(catalogId: catalogId, assetId: assetId, size: size);
  }

  Future<Uint8List?> _immich(
    MediaItem item,
    String assetId, {
    required bool preview,
  }) async {
    final accountId = item.connectorAccountId;
    if (accountId == null) return null;
    final client = await _immichClient?.call(accountId);
    return client?.thumbnail(assetId, preview: preview);
  }

  /// The cache pool a rendition targets also names its tier.
  ServedTier _tierFor(MediaCacheKind kind) =>
      kind == MediaCacheKind.thumb ? ServedTier.thumbnail : ServedTier.original;

  Future<MediaSourceData> _resolveRendition(
    MediaItem item, {
    required String label,
    required MediaCacheKind kind,
    required _RenditionFetch fetch,
    bool cacheFetched = true,
    bool readCache = true,
  }) async {
    final remoteAssetId = item.remoteAssetId;
    if (remoteAssetId == null) {
      return const UnavailableData(kind: UnavailableKind.notFound);
    }
    if (!_signedIn(item)) {
      return const UnavailableData(kind: UnavailableKind.signInRequired);
    }

    // Both services serve a poster-frame JPEG for a video asset, so these
    // bytes are a decodable image. MediaItemView cannot tell that from the
    // row, and by default reads a video's FileData as "not decodable".
    final isPoster = item.isVideo;

    try {
      final cache = await _cache();
      final contentHash = item.contentHash;

      if (readCache && cache != null && contentHash != null) {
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

      final bytes = await fetch(remoteAssetId);
      if (bytes == null) {
        return const UnavailableData(kind: UnavailableKind.signInRequired);
      }

      // Enter the content-addressed cache only when the bytes provably ARE
      // the row's content: full renditions verify against contentHash;
      // thumbs are derived and keyed by the original's hash unverified,
      // mirroring the store pipeline's thumb semantics.
      if (cacheFetched && cache != null && contentHash != null) {
        final staging = await cache.stagingFile();
        try {
          await staging.writeAsBytes(bytes, flush: true);
          if (kind == MediaCacheKind.thumb ||
              (await sha256OfFile(staging)).hash == contentHash) {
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
      // Not cached (no hash on the row, failed verification, or a grid
      // thumbnail), so the bytes came from the API on this call.
      return BytesData(
        bytes: bytes,
        isPoster: isPoster,
        servedFrom: ServedFrom.connectorNetwork,
        servedTier: _tierFor(kind),
      );
    } on LightroomApiException catch (e) {
      _log.warning('$label failed for ${item.id}: $e');
      return UnavailableData(
        kind: e.statusCode == 401
            ? UnavailableKind.unauthenticated
            : UnavailableKind.networkError,
        userMessage: e.message,
      );
    } on ImmichApiException catch (e) {
      // The exception names a kind and a status, never the key.
      _log.warning('$label failed for ${item.id}: $e');
      return UnavailableData(
        kind: e.kind == ImmichErrorKind.keyRejected
            ? UnavailableKind.signInRequired
            : UnavailableKind.networkError,
      );
    } on Exception catch (e) {
      _log.warning('$label failed for ${item.id}: $e');
      return const UnavailableData(kind: UnavailableKind.networkError);
    }
  }
}
