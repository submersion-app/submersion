import 'dart:ui' show Size;

import 'package:submersion/features/media/data/immich/immich_api.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';

/// Serves Immich items straight from the server, with the API key header.
class ImmichMediaResolver implements MediaSourceResolver {
  ImmichMediaResolver(this._api);

  final ImmichApi? Function() _api;

  @override
  MediaSourceType get sourceType => MediaSourceType.serviceConnector;

  @override
  bool canResolveOnThisDevice(MediaItem item) => _api() != null;

  @override
  Future<MediaSourceData> resolve(MediaItem item) async =>
      _rendition(item, preview: true);

  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) async => _rendition(item, preview: false);

  @override
  Future<VerifyResult> verify(MediaItem item) async =>
      _api() == null ? VerifyResult.unauthenticated : VerifyResult.available;

  MediaSourceData _rendition(MediaItem item, {required bool preview}) {
    final api = _api();
    final id = item.remoteAssetId;
    if (api == null || id == null) {
      return const UnavailableData(kind: UnavailableKind.signInRequired);
    }
    return NetworkData(
      url: Uri.parse(api.thumbnailUrl(id, preview: preview)),
      headers: api.headers,
      servedTier: preview ? ServedTier.original : ServedTier.thumbnail,
    );
  }
}
