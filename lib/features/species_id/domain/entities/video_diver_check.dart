import 'package:equatable/equatable.dart';

import 'package:submersion/features/species_id/domain/entities/scanned_ranges.dart';

/// A video's check for divers (issue #5887), on this device only: which
/// diver model and tracker looked, and which stretches of the video they
/// covered. Kept apart from the video's fish run, which it never changes.
class VideoDiverCheck extends Equatable {
  const VideoDiverCheck({
    required this.mediaId,
    required this.peopleDetectorId,
    required this.trackerVersion,
    required this.durationMs,
    required this.scanned,
    required this.checkedAt,
  });

  final String mediaId;

  /// The `peopleDetector` block's id the check was made with.
  final String peopleDetectorId;

  /// The diver tracker's version ([diverTrackerVersion]) it was made with.
  final int trackerVersion;

  /// The video's length when it was checked.
  final int durationMs;

  /// The stretches scanned for divers.
  final ScannedRanges scanned;

  final DateTime checkedAt;

  VideoDiverCheck copyWith({
    String? mediaId,
    String? peopleDetectorId,
    int? trackerVersion,
    int? durationMs,
    ScannedRanges? scanned,
    DateTime? checkedAt,
  }) => VideoDiverCheck(
    mediaId: mediaId ?? this.mediaId,
    peopleDetectorId: peopleDetectorId ?? this.peopleDetectorId,
    trackerVersion: trackerVersion ?? this.trackerVersion,
    durationMs: durationMs ?? this.durationMs,
    scanned: scanned ?? this.scanned,
    checkedAt: checkedAt ?? this.checkedAt,
  );

  @override
  List<Object?> get props => [
    mediaId,
    peopleDetectorId,
    trackerVersion,
    durationMs,
    scanned,
    checkedAt,
  ];
}
