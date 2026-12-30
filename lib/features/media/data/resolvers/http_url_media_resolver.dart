// Adapted from plan
// `docs/design/plans/2026-04-28-media-source-extension-phase3b.md` Task 9.
// Deviations from the plan code:
//
// - The plan introduces a `NetworkUrlResolverFacade` decoupling interface so
//   3b can be authored before 3a's class names are fixed. By the time this
//   task runs, 3a's `NetworkUrlResolver` is concrete (an HTTP fetch utility
//   that returns `NetworkBytesResult`) and is *not* a `MediaSourceResolver`.
//   The plan's facade signatures (`resolveBytes`, `resolveThumbnail` with
//   `int? maxWidth`, etc.) also do not match the actual
//   `MediaSourceResolver` interface (which exposes `resolve`,
//   `resolveThumbnail({required Size target})`, plus
//   `canResolveOnThisDevice`). The plan explicitly permits skipping the
//   facade in that case, so this implementation calls the concrete
//   `NetworkUrlResolver` (HTTP) directly.
//
// - Metadata extraction is not the resolver's job. The eager fetch pipeline
//   (`NetworkFetchPipeline`) runs `UrlMetadataExtractor` itself before the
//   row exists, including the manifest-aware skip when the feed already
//   provided every field the extractor would fill (`takenAt`, `width`,
//   `height`, `lat`, `lon`).
//
// - Originally registered only for [MediaSourceType.manifestEntry]. The
//   class was later renamed to [HttpUrlMediaResolver] and the source-type
//   advertisement parameterised so the same implementation can register
//   for both [MediaSourceType.manifestEntry] and
//   [MediaSourceType.networkUrl] — the two only differ in provenance, and
//   the eager fetch pipeline reads that distinction directly off the
//   [MediaItem].
import 'dart:ui' show Size;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/services/network_url_resolver.dart';
import 'package:submersion/features/media/data/synology/synology_api.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';

/// Resolver for HTTP(S) URL-backed [MediaItem]s.
///
/// Both [MediaSourceType.manifestEntry] and [MediaSourceType.networkUrl]
/// items are HTTP(S) URLs — the only difference is provenance (how the
/// URL arrived: a manifest feed vs. ad-hoc bulk import). From the
/// resolver's perspective the byte transport and reachability check
/// are identical, so a single implementation handles
/// both. The [sourceType] parameter is supplied at construction time so
/// the [MediaSourceResolverRegistry] can register a separate instance
/// per source type while sharing this code path.
///
/// The implementation reuses the Phase 3a HTTP stack's
/// [NetworkUrlResolver] for byte fetches. `resolve` returns a
/// [NetworkData] handle (URL + auth headers) so that
/// `cached_network_image` handles the actual byte transport and disk
/// cache. `verify` issues a one-byte range fetch: a 200/206 means the
/// entry is reachable, a 401 means credentials are missing, a 404 or 410
/// means it is gone, and anything else is a transient error.
class HttpUrlMediaResolver implements MediaSourceResolver {
  HttpUrlMediaResolver({
    required MediaSourceType sourceType,
    required NetworkUrlResolver networkUrlResolver,
    Future<Map<String, String>?> Function(Uri uri)? headersFor,
  }) : _sourceType = sourceType,
       _networkUrlResolver = networkUrlResolver,
       _headersFor = headersFor;

  final MediaSourceType _sourceType;
  final NetworkUrlResolver _networkUrlResolver;

  /// Request headers for an image URL (saved credentials, or a Synology
  /// share session). `cached_network_image` sends only the headers handed
  /// to it, so without this the image view would fetch anonymously.
  final Future<Map<String, String>?> Function(Uri uri)? _headersFor;
  final _log = LoggerService.forClass(HttpUrlMediaResolver);

  @override
  MediaSourceType get sourceType => _sourceType;

  @override
  bool canResolveOnThisDevice(MediaItem item) {
    // HTTP URLs are reachable from any device with network access; there
    // is no device-local pointer to honour the way `localFile` does.
    return item.url != null && item.url!.isNotEmpty;
  }

  @override
  Future<MediaSourceData> resolve(MediaItem item) async {
    final raw = item.url;
    if (raw == null || raw.isEmpty) {
      return const UnavailableData(kind: UnavailableKind.notFound);
    }
    final uri = Uri.tryParse(raw);
    if (uri == null) {
      return const UnavailableData(kind: UnavailableKind.notFound);
    }
    // Returning [NetworkData] hands transport to `cached_network_image`,
    // which already runs through the auth-header injection wired up by
    // Phase 3a's image-cache provider. We do not pre-fetch bytes here —
    // that would defeat the disk cache.
    // [ServedFrom] records the byte transport, not the link provenance, so
    // both source types this resolver serves stamp the same value. What
    // distinguishes them stays on [MediaItem.sourceType].
    return _networkData(uri);
  }

  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) async {
    final raw = item.url;
    final uri = raw == null ? null : Uri.tryParse(raw);
    // A Synology share renders small versions itself: a grid tile loads
    // about 50 KB instead of a multi-megabyte original.
    final thumbnail = uri == null
        ? null
        : SynologyShareLink.thumbnailFor(uri, SynologyThumbnailSize.m);
    if (thumbnail != null) return _networkData(thumbnail);
    return resolve(item);
  }

  Future<NetworkData> _networkData(Uri uri) async {
    Map<String, String>? headers;
    final lookup = _headersFor;
    if (lookup != null) {
      try {
        headers = await lookup(uri);
      } catch (e) {
        // Headers are optional for painting: without them the host answers
        // with its own error, which the image widget already renders.
        _log.warning(
          'Header lookup failed for ${uri.scheme}://${uri.host}: $e',
        );
      }
    }
    return NetworkData(
      url: uri,
      headers: headers ?? const {},
      servedFrom: ServedFrom.networkUrl,
    );
  }

  @override
  Future<VerifyResult> verify(MediaItem item) async {
    final raw = item.url;
    if (raw == null || raw.isEmpty) return VerifyResult.notFound;
    final uri = Uri.tryParse(raw);
    if (uri == null) return VerifyResult.notFound;
    // A share this device holds no session for (no password saved, or the
    // saved one refused) answers only with an error, which says nothing about
    // the photo. Said as such, the caller can ask for the password.
    final lookup = _headersFor;
    if (lookup != null && SynologyShareLink.tryParseApiUri(uri) != null) {
      Map<String, String>? headers;
      try {
        headers = await lookup(uri);
      } catch (e) {
        _log.warning(
          'Header lookup failed for ${uri.scheme}://${uri.host}: $e',
        );
        return VerifyResult.transientError;
      }
      if (headers == null || headers.isEmpty) {
        return VerifyResult.unauthenticated;
      }
    }
    // A small range fetch is enough to confirm the entry is reachable
    // without pulling the whole asset. The Phase 3a resolver already
    // collapses 3xx redirects and surfaces 401s as
    // [NetworkBytesUnauthenticated].
    final result = await _networkUrlResolver.fetch(
      uri,
      extraHeaders: const {'Range': 'bytes=0-0'},
    );
    // A Synology share answers every error, a deleted item included, as
    // HTTP 200 with a JSON body. That proves nothing either way: the
    // poller's diff, not this check, orphans rows that left the album.
    if (result is NetworkBytesOk &&
        SynologyShareLink.tryParseApiUri(uri) != null &&
        isSynologyJsonResponse(result.contentType)) {
      return VerifyResult.transientError;
    }
    if (result is NetworkBytesOk) return VerifyResult.available;
    if (result is NetworkBytesUnauthenticated) {
      return VerifyResult.unauthenticated;
    }
    // Only 404 and 410 are the host saying the object is gone. A 403, a
    // 429, a 5xx, a transport failure and a redirect loop are all the host
    // declining to answer, and notFound is the one verdict that flips the
    // orphan flag, which is sticky and syncs (media sync program spec 5.2).
    // Reporting them as absence marked a live library missing on every
    // device. transientError records nothing and leaves the flag alone.
    final status = result is NetworkBytesError ? result.statusCode : null;
    return status == 404 || status == 410
        ? VerifyResult.notFound
        : VerifyResult.transientError;
  }
}
