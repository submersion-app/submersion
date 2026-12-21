import 'package:equatable/equatable.dart';

import 'package:submersion/features/species_id/domain/entities/track_sample.dart';

/// One diver followed through a video (issue #5887): where they were at
/// each sampled frame, on this device only. A people tag or a dismissal
/// matched to it at one moment applies to the whole track.
class DiverTrack extends Equatable {
  const DiverTrack({
    required this.id,
    required this.mediaId,
    required this.startMs,
    required this.endMs,
    required this.score,
    required this.path,
  });

  final String id;
  final String mediaId;
  final int startMs;
  final int endMs;

  /// The detector's best score along the track.
  final double score;

  /// The diver's box at each sampled frame, oldest first.
  final List<TrackSample> path;

  DiverTrack copyWith({
    String? id,
    String? mediaId,
    int? startMs,
    int? endMs,
    double? score,
    List<TrackSample>? path,
  }) => DiverTrack(
    id: id ?? this.id,
    mediaId: mediaId ?? this.mediaId,
    startMs: startMs ?? this.startMs,
    endMs: endMs ?? this.endMs,
    score: score ?? this.score,
    path: path ?? this.path,
  );

  @override
  List<Object?> get props => [id, mediaId, startMs, endMs, score, path];
}
