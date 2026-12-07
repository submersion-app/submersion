import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/data/kept_copy_failures_repository.dart';
import 'package:submersion/features/media_store/data/kept_copy_store.dart';
import 'package:submersion/features/media_store/data/offline_copy_candidates.dart';

/// What the Offline page and its row show (issue #5443).
class OfflineCopiesSummary {
  const OfflineCopiesSummary({
    required this.videosKept,
    required this.videosWanted,
    required this.photosKept,
    required this.photosWanted,
    required this.videoBytes,
    required this.photoBytes,
    required this.failures,
    int? videoCopies,
    int? photoCopies,
    this.strayCopies = 0,
    this.strayBytes = 0,
  }) : videoCopies = videoCopies ?? videosKept,
       photoCopies = photoCopies ?? photosKept;

  final int videosKept;
  final int videosWanted;
  final int photosKept;
  final int photosWanted;
  final int videoBytes;
  final int photoBytes;
  final List<KeptCopyFailure> failures;

  /// Every kept copy of each type, those the counts above leave out
  /// included: a copy past what the attached store wants (one whose row
  /// another store stamped stays kept), which turning the switch off
  /// removes all the same.
  final int videoCopies;
  final int photoCopies;

  /// Kept copies no media row names any more (the item was deleted). They
  /// belong to no switch, and go with either type's removal.
  final int strayCopies;
  final int strayBytes;

  /// Every kept copy, for removing them all.
  int get keptCount => videoCopies + photoCopies + strayCopies;

  int get totalBytes => videoBytes + photoBytes + strayBytes;

  /// What turning [type]'s switch off removes: its copies and the strays.
  ({int count, int bytes}) removedWith(MediaType type) =>
      type == MediaType.video
      ? (count: videoCopies + strayCopies, bytes: videoBytes + strayBytes)
      : (count: photoCopies + strayCopies, bytes: photoBytes + strayBytes);
}

/// Counts and sizes kept copies by type, against what the library would
/// have kept with each switch on. With no store attached nothing is
/// computed against the store, so the counts are of what is kept.
Future<OfflineCopiesSummary> loadOfflineCopiesSummary({
  required OfflineCopyCandidates candidates,
  required KeptCopyStore kept,
  required List<KeptCopyFailure> failures,
  required String? storeId,
  required String deviceId,
}) async {
  final types = await candidates.typesOfHashes();
  final keptHashes = await kept.keptHashes();
  final sizes = await kept.sizes();
  var videosKept = 0;
  var photosKept = 0;
  for (final hash in keptHashes) {
    switch (types[hash]) {
      case MediaType.video:
        videosKept++;
      case MediaType.photo:
        photosKept++;
      default:
    }
  }
  // What a removal takes counts a poster left without its copy too, so the
  // page still offers to remove it.
  var videoCopies = 0;
  var photoCopies = 0;
  var strayCopies = 0;
  for (final hash in {...keptHashes, ...await kept.keptThumbHashes()}) {
    switch (types[hash]) {
      case MediaType.video:
        videoCopies++;
      case MediaType.photo:
        photoCopies++;
      default:
        strayCopies++;
    }
  }
  var videoBytes = 0;
  var photoBytes = 0;
  var strayBytes = 0;
  for (final MapEntry(key: hash, value: bytes) in sizes.entries) {
    switch (types[hash]) {
      case MediaType.video:
        videoBytes += bytes;
      case MediaType.photo:
        photoBytes += bytes;
      default:
        strayBytes += bytes;
    }
  }
  final wanted = storeId == null
      ? null
      : await candidates.eligibleHashes(storeId: storeId, deviceId: deviceId);
  // Only a copy of a wanted item counts as kept: one the store does not want
  // (a row another store stamped, or one awaiting the keeper's removal) must
  // not stand in for an item still to download.
  final shownVideos = wanted == null
      ? videosKept
      : keptHashes.where(wanted.videos.contains).length;
  final shownPhotos = wanted == null
      ? photosKept
      : keptHashes.where(wanted.photos.contains).length;
  return OfflineCopiesSummary(
    videosKept: shownVideos,
    videosWanted: wanted?.videos.length ?? videosKept,
    photosKept: shownPhotos,
    photosWanted: wanted?.photos.length ?? photosKept,
    videoBytes: videoBytes,
    photoBytes: photoBytes,
    failures: failures,
    videoCopies: videoCopies,
    photoCopies: photoCopies,
    strayCopies: strayCopies,
    strayBytes: strayBytes,
  );
}
