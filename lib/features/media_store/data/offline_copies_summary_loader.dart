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
    this.otherKept = 0,
    this.otherBytes = 0,
  });

  final int videosKept;
  final int videosWanted;
  final int photosKept;
  final int photosWanted;
  final int videoBytes;
  final int photoBytes;
  final List<KeptCopyFailure> failures;

  /// Kept copies the counts above leave out: one whose item was deleted, or
  /// one past what is wanted that the next pass will remove. They still
  /// count towards removing every copy.
  final int otherKept;
  final int otherBytes;

  /// Every kept copy, for removing them all.
  int get keptCount => videosKept + photosKept + otherKept;

  int get totalBytes => videoBytes + photoBytes + otherBytes;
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
        break;
    }
  }
  var videoBytes = 0;
  var photoBytes = 0;
  var otherBytes = 0;
  for (final MapEntry(key: hash, value: bytes) in sizes.entries) {
    switch (types[hash]) {
      case MediaType.video:
        videoBytes += bytes;
      case MediaType.photo:
        photoBytes += bytes;
      default:
        otherBytes += bytes;
    }
  }
  final wanted = storeId == null
      ? (videos: videosKept, photos: photosKept)
      : await candidates.eligibleCounts(storeId: storeId, deviceId: deviceId);
  // A copy no longer wanted stays until the keeper's next pass removes it;
  // it never counts past what is wanted.
  final shownVideos = videosKept < wanted.videos ? videosKept : wanted.videos;
  final shownPhotos = photosKept < wanted.photos ? photosKept : wanted.photos;
  return OfflineCopiesSummary(
    videosKept: shownVideos,
    videosWanted: wanted.videos,
    photosKept: shownPhotos,
    photosWanted: wanted.photos,
    videoBytes: videoBytes,
    photoBytes: photoBytes,
    failures: failures,
    otherKept: keptHashes.length - shownVideos - shownPhotos,
    otherBytes: otherBytes,
  );
}
