import 'package:equatable/equatable.dart';

import 'package:submersion/features/species_id/domain/entities/video_detections.dart';

/// A photo's check for divers on this device (issue #5887): the diver
/// model that looked, when, and the divers it found, best first. Never
/// synced: each device makes its own.
class DiverCheck extends Equatable {
  const DiverCheck({
    required this.mediaId,
    required this.peopleDetectorId,
    required this.checkedAt,
    required this.marks,
  });

  final String mediaId;

  /// The `peopleDetector` block's id the check was made with.
  final String peopleDetectorId;
  final DateTime checkedAt;

  /// Normalised 0 to 1 against the full image, best first; empty when the
  /// model looked and found nobody.
  final List<DetectedBox> marks;

  DiverCheck copyWith({
    String? mediaId,
    String? peopleDetectorId,
    DateTime? checkedAt,
    List<DetectedBox>? marks,
  }) => DiverCheck(
    mediaId: mediaId ?? this.mediaId,
    peopleDetectorId: peopleDetectorId ?? this.peopleDetectorId,
    checkedAt: checkedAt ?? this.checkedAt,
    marks: marks ?? this.marks,
  );

  @override
  List<Object?> get props => [mediaId, peopleDetectorId, checkedAt, marks];
}
