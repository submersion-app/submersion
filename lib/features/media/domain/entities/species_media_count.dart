import 'package:equatable/equatable.dart';

/// How many of a dive's photos and videos carry one species' tag, so the
/// species row on the dive page can say which it has (issue #5177).
class SpeciesMediaCount extends Equatable {
  /// Tagged media that are not videos.
  final int photos;

  /// Tagged videos.
  final int videos;

  const SpeciesMediaCount({this.photos = 0, this.videos = 0});

  /// Every tagged photo and video.
  int get total => photos + videos;

  SpeciesMediaCount copyWith({int? photos, int? videos}) => SpeciesMediaCount(
    photos: photos ?? this.photos,
    videos: videos ?? this.videos,
  );

  @override
  List<Object?> get props => [photos, videos];
}
