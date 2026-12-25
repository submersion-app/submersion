import 'package:latlong2/latlong.dart';

/// Where one photo or video sits on a map, and the dives it is on: the
/// library map's placement as a position only, for a map that draws counts
/// and not thumbnails (the Insights map, issue #6086).
class MediaMapPlacement {
  const MediaMapPlacement({
    required this.id,
    this.takenAt,
    required this.point,
    required this.diveIds,
  });

  final String id;
  final DateTime? takenAt;
  final LatLng point;

  /// Every dive the item is linked to; empty for one on no dive.
  final Set<String> diveIds;

  /// A copy with the given fields replaced. A null argument keeps the
  /// field, so this cannot clear [takenAt].
  MediaMapPlacement copyWith({
    String? id,
    DateTime? takenAt,
    LatLng? point,
    Set<String>? diveIds,
  }) => MediaMapPlacement(
    id: id ?? this.id,
    takenAt: takenAt ?? this.takenAt,
    point: point ?? this.point,
    diveIds: diveIds ?? this.diveIds,
  );
}

/// The library's mappable rows as positions: those that can be placed, and
/// for each that cannot, the dives it is on.
class MediaMapPlacements {
  const MediaMapPlacements(this.placed, this.unplaced);

  static const empty = MediaMapPlacements([], []);

  final List<MediaMapPlacement> placed;

  /// One set per mappable row with no position: its dives, so a reader
  /// that narrows by dive can still count the rows it keeps.
  final List<Set<String>> unplaced;
}
