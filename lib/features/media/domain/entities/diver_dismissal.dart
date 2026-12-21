import 'package:equatable/equatable.dart';

import 'package:submersion/features/species_id/domain/entities/media_identification.dart';

/// "Don't ask about this one" on a found diver (issue #5887): the box of
/// the dismissed mark on its photo, normalised 0 to 1 against the full
/// image. Synced; each device matches it to its own mark by overlap.
class DiverDismissal extends Equatable {
  const DiverDismissal({
    required this.id,
    required this.mediaId,
    required this.box,
  });

  final String id;
  final String mediaId;
  final IdentificationBox box;

  DiverDismissal copyWith({
    String? id,
    String? mediaId,
    IdentificationBox? box,
  }) => DiverDismissal(
    id: id ?? this.id,
    mediaId: mediaId ?? this.mediaId,
    box: box ?? this.box,
  );

  @override
  List<Object?> get props => [id, mediaId, box];
}
