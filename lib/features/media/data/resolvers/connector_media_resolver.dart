import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:submersion/core/services/accounts/account_kind.dart';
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

/// Resolver for `serviceConnector` media rows. Dispatches by the kind of
/// the row's connector account ([MediaItem.connectorAccountId]): Immich
/// rows read their Immich account, every other row (a Lightroom account, an
/// account this device does not know, or no account at all on rows from
/// before accounts) reads Lightroom.
///
/// This is the single source of connector bytes for BOTH display (via
/// MediaItemView) and store upload (MediaUploadPipeline materializes
/// through the registry). On devices without the connector account, or
/// without the Immich account's key, it declines via
/// [canResolveOnThisDevice]; those devices display through the media store
/// fallback instead.
///
/// Rendition bytes are cached in the media store cache pools once the
/// row's contentHash is stamped by the upload pipeline: the rendition IS
/// this row's store content, so the hash of freshly-downloaded bytes can
/// be verified against it before entering the content-addressed cache.
/// For Immich that rendition is the preview (about 1440 px), for photos
/// and videos alike: a video's preview is its poster frame.
class ConnectorMediaResolver
    implements MediaSourceResolver, TileThumbnailResolver {
  ConnectorMediaResolver({
    required bool hasLightroomAccount,
    required Future<LightroomApiClient?> Function() apiClient,
    required Future<String?> Function() catalogId,
    required Future<MediaCacheStore?> Function() cache,
    Map<String, AccountKind> accountKinds = const {},
    Set<String> immichSignedInIds = const {},
    Future<ImmichApiClient?> Function(String accountId)? immichClient,
  }) : _hasLightroomAccount = hasLightroomAccount,
       _apiClient = apiClient,
       _catalogId = catalogId,
       _cache = cache,
       _accountKinds = accountKinds,
       _immichSignedInIds = immichSignedInIds,
       _immichClient = immichClient;

  final bool _hasLightroomAccount;
  final Future<LightroomApiClient?> Function() _apiClient;
  final Future<String?> Function() _catalogId;
  final Future<MediaCacheStore?> Function() _cache;

  /// The kinds of the connector accounts in the library, by account id.
  final Map<String, AccountKind> _accountKinds;

  /// The Immich accounts with an API key on this device.
  final Set<String> _immichSignedInIds;
  final Future<ImmichApiClient?> Function(String accountId)? _immichClient;
  final _log = LoggerService.forClass(ConnectorMediaResolver);

  @override
  MediaSourceType get sourceType => MediaSourceType.serviceConnector;

  bool _isImmich(MediaItem item) =>
      _accountKinds[item.connectorAccountId] == AccountKind.immich;

  /// Whether this device can read [item]'s connector account.
  bool _signedIn(MediaItem item) => _isImmich(item)
      ? _immichSignedInIds.contains(item.connectorAccountId)
      : _hasLightroomAccount;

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

  /// For Immich the preview too: the thumbnail generator resizes it, and
  /// the small Immich thumbnail is smaller than the store's thumb.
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

  /// A grid tile of an Immich row reads the small Immich thumbnail; every
  /// other row reads what [resolveThumbnail] does.
  @override
  Future<MediaSourceData> resolveTileThumbnail(
    MediaItem item, {
    required Size target,
  }) => _isImmich(item)
      ? _resolveRendition(
          item,
          label: 'Immich thumbnail',
          kind: MediaCacheKind.thumb,
          fetch: (id) => _immich(item, id, preview: false),
        )
      : resolveThumbnail(item, target: target);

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

  /// The cache pool a rendition request targets also names its tier: a
  /// thumbnail rendition lands in the thumb pool, a full one in the
  /// originals pool.
  ServedTier _tierFor(MediaCacheKind kind) =>
      kind == MediaCacheKind.thumb ? ServedTier.thumbnail : ServedTier.original;

  Future<MediaSourceData> _resolveRendition(
    MediaItem item, {
    required String label,
    required MediaCacheKind kind,
    required _RenditionFetch fetch,
  }) async {
    final remoteAssetId = item.remoteAssetId;
    if (remoteAssetId == null) {
      return const UnavailableData(kind: UnavailableKind.notFound);
    }
    if (!_signedIn(item)) {
      return const UnavailableData(kind: UnavailableKind.signInRequired);
    }

    // Both services serve a JPEG for a video asset (Lightroom's rendition
    // and Immich's thumbnail and preview are poster frames), so a video
    // row's bytes here are always a decodable image rather than the video
    // itself. MediaItemView cannot tell the two apart from the row alone,
    // and its default reading of a video's FileData is "not decodable".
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

      final bytes = await fetch(remoteAssetId);
      if (bytes == null) {
        return const UnavailableData(kind: UnavailableKind.signInRequired);
      }

      // Enter the content-addressed cache only when the bytes provably ARE
      // the row's content: full renditions verify against contentHash;
      // thumbs are derived and keyed by the original's hash unverified,
      // mirroring the store pipeline's thumb semantics.
      if (cache != null && contentHash != null) {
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
      // Reached only when the bytes could not enter the content-addressed
      // cache (no hash on the row, or a rendition that failed verification),
      // so they were still pulled from the API on this call.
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
