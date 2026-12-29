import 'package:equatable/equatable.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/data/sea_terrain.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

/// What the lake renderer draws a scene on: a lake of the lake pack, or a
/// place at sea (or in a lake outside the pack) whose terrain is cut from
/// depth grids. A scene asks no more of it than its [id]; what it draws is
/// resolved by `groundTerrainProvider`.
sealed class SceneGround extends Equatable {
  const SceneGround();

  /// Names the terrain: another id is another scene.
  String get id;
}

class LakeGround extends SceneGround {
  const LakeGround(this.water);

  final LakeWater water;

  @override
  String get id => water.id;

  @override
  List<Object?> get props => [water];
}

class SeaGround extends SceneGround {
  const SeaGround(this.place);

  /// The site's own position, or the bare one a dive or track starts at.
  final GeoPoint place;

  @override
  String get id => seaTerrainIdOf(place);

  /// One terrain is one ground. A scene and its view are keyed by the id,
  /// so a place that moved by less than the id tells apart (about a metre)
  /// must resolve to the terrain the running view was opened from, or that
  /// view would go on reporting to a terrain nobody listens to.
  @override
  List<Object?> get props => [id];
}
