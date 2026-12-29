import 'package:equatable/equatable.dart';

import 'package:submersion/features/species_id/domain/entities/media_identification.dart';

/// "Don't ask about this one" on a found diver (issue #5887): the box of
/// the dismissed mark on its photo, normalised 0 to 1 against the full
/// image. Synced; each device matches it to its own mark by overlap. On a
/// video it keeps the moment it was made at, and dismisses the diver track
/// it overlaps there.
class DiverDismissal extends Equatable {
  const DiverDismissal({
    required this.id,
    required this.mediaId,
    required this.box,
    this.videoPosition,
  });

  final String id;
  final String mediaId;
  final IdentificationBox box;

  /// The moment in a video; null on a photo.
  final Duration? videoPosition;

  static const Object _undefined = Object();

  DiverDismissal copyWith({
    String? id,
    String? mediaId,
    IdentificationBox? box,
    Object? videoPosition = _undefined,
  }) => DiverDismissal(
    id: id ?? this.id,
    mediaId: mediaId ?? this.mediaId,
    box: box ?? this.box,
    videoPosition: identical(videoPosition, _undefined)
        ? this.videoPosition
        : videoPosition as Duration?,
  );

  @override
  List<Object?> get props => [id, mediaId, box, videoPosition];
}
