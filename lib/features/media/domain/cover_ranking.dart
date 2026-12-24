import 'package:flutter/foundation.dart';

/// A photo or video that could stand for an outing or a trip.
@immutable
class CoverCandidate {
  final String mediaId;

  /// The dive it was found on, for a caller that reads several outings at
  /// once; null when read for one trip.
  final String? diveId;
  final bool isVideo;
  final bool isFavorite;
  final bool hasSpeciesTag;
  final DateTime? takenAt;

  const CoverCandidate({
    required this.mediaId,
    this.diveId,
    required this.isVideo,
    required this.isFavorite,
    required this.hasSpeciesTag,
    this.takenAt,
  });

  CoverCandidate copyWith({
    String? mediaId,
    String? diveId,
    bool? isVideo,
    bool? isFavorite,
    bool? hasSpeciesTag,
    DateTime? takenAt,
  }) => CoverCandidate(
    mediaId: mediaId ?? this.mediaId,
    diveId: diveId ?? this.diveId,
    isVideo: isVideo ?? this.isVideo,
    isFavorite: isFavorite ?? this.isFavorite,
    hasSpeciesTag: hasSpeciesTag ?? this.hasSpeciesTag,
    takenAt: takenAt ?? this.takenAt,
  );
}

/// [candidates] in the order they should stand for an outing or a trip whose
/// diver chose no cover, best first: a favourite, then one with a species
/// tag, then the rest; within a tier photos before videos, then the earliest
/// (an undated item last), then by id so the order is stable.
///
/// Home's Recent outings (issue #4898) and the trip page (issue #6062) share
/// it, so both show the same photo.
List<CoverCandidate> rankCovers(Iterable<CoverCandidate> candidates) {
  int tier(CoverCandidate c) => c.isFavorite
      ? 0
      : c.hasSpeciesTag
      ? 1
      : 2;
  int compare(CoverCandidate a, CoverCandidate b) {
    final byTier = tier(a).compareTo(tier(b));
    if (byTier != 0) return byTier;
    if (a.isVideo != b.isVideo) return a.isVideo ? 1 : -1;
    final at = a.takenAt, bt = b.takenAt;
    if (at != bt) {
      if (at == null) return 1;
      if (bt == null) return -1;
      final byTime = at.compareTo(bt);
      if (byTime != 0) return byTime;
    }
    return a.mediaId.compareTo(b.mediaId);
  }

  return [...candidates]..sort(compare);
}
