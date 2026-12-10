import 'package:submersion/features/media/data/immich/immich_api.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

/// The connector account Immich items carry; they have no stored row.
const immichConnector = 'immich';

bool isImmichItem(MediaItem item) =>
    item.sourceType == MediaSourceType.serviceConnector &&
    item.connectorAccountId == immichConnector;

/// [asset] as a media item shown beside the stored ones and never saved.
MediaItem immichMediaItem(ImmichAsset asset, ImmichApi api, {String? diveId}) =>
    MediaItem(
      id: 'immich:${asset.id}',
      diveId: diveId,
      mediaType: asset.isVideo ? MediaType.video : MediaType.photo,
      takenAt: asset.takenAt,
      width: asset.width,
      height: asset.height,
      sourceType: MediaSourceType.serviceConnector,
      connectorAccountId: immichConnector,
      remoteAssetId: asset.id,
      // Videos play through the network video cache, which downloads this.
      url: asset.isVideo ? api.videoUrl(asset.id).toString() : null,
      createdAt: asset.takenAt,
      updatedAt: asset.takenAt,
    );

/// [stored] with [immich] placed by capture time; the stored items keep
/// their order. An Immich photo that is also stored is left out: stored
/// when a species was accepted on it (same id), or imported from a phone
/// that backs up to Immich (same second, same size).
List<MediaItem> withImmich(List<MediaItem> stored, List<MediaItem> immich) {
  final storedIds = {for (final m in stored) m.id};
  final storedKeys = {for (final m in stored) _sameShot(m)};
  final extra = [
    for (final m in immich)
      if (!storedIds.contains(m.id) &&
          (_sameShot(m) == null || !storedKeys.contains(_sameShot(m))))
        m,
  ];
  if (extra.isEmpty) return stored;
  final merged = <MediaItem>[];
  var i = 0;
  for (final item in stored) {
    while (i < extra.length && extra[i].takenAt.isBefore(item.takenAt)) {
      merged.add(extra[i++]);
    }
    merged.add(item);
  }
  return merged..addAll(extra.skip(i));
}

(int, int, int)? _sameShot(MediaItem m) => m.width == null || m.height == null
    ? null
    : (m.takenAt.millisecondsSinceEpoch ~/ 1000, m.width!, m.height!);
