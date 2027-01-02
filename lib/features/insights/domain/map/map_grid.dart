import 'dart:math' as math;

import 'package:equatable/equatable.dart';

import 'package:submersion/features/insights/domain/map/site_map_values.dart';

/// One square of the Insights map's grid (issue #6431): a tile of the web
/// map's own grid, at level [z]. So a cell stays put while the map pans,
/// and splits into four when the level goes up.
typedef GridCellKey = ({int z, int x, int y});

/// How much finer than the map's zoom the cells are: a tile is 256 px at
/// its own zoom, so two levels finer is 64.
const int kGridLevelsFiner = 2;

/// The level whose cells are 64 to 128 px across at [zoom].
int gridLevelForZoom(double zoom) =>
    math.max(0, zoom.floor() + kGridLevelsFiner);

/// How far north and south the tile grid reaches.
const double _tileLatitude = 85.0511287798;

/// The cell [latitude], [longitude] is in at [level]. Past the grid's north
/// and south edges, the cell on the edge.
GridCellKey gridCellOf(double latitude, double longitude, int level) {
  final n = 1 << level;
  final phi = latitude.clamp(-_tileLatitude, _tileLatitude) * math.pi / 180;
  final mercator = math.log(math.tan(phi) + 1 / math.cos(phi));
  final y = ((1 - mercator / math.pi) / 2 * n).floor().clamp(0, n - 1);
  // 180 east is 180 west, the first column's edge.
  final x = ((longitude + 180) / 360 * n).floor() % n;
  return (z: level, x: x, y: y);
}

/// A cell as the map's selection names it, as `z/x/y`.
String gridCellId(GridCellKey key) => '${key.z}/${key.x}/${key.y}';

/// The cell [id] names, or null when it names none.
GridCellKey? parseGridCellId(String id) {
  final parts = [for (final p in id.split('/')) int.tryParse(p)];
  return switch (parts) {
    [final z?, final x?, final y?] => (z: z, x: x, y: y),
    _ => null,
  };
}

/// The sites inside one cell, and their dives together.
class GridCell extends Equatable {
  const GridCell({
    required this.key,
    required this.siteIds,
    required this.values,
  });

  final GridCellKey key;
  final List<String> siteIds;
  final SiteMapValues values;

  @override
  List<Object?> get props => [key, siteIds, values];
}

/// [sites] gathered into the cells of [level]; only cells with a dive.
Map<GridCellKey, GridCell> binSites(List<SiteMapAggregate> sites, int level) {
  final bins = <GridCellKey, List<SiteMapAggregate>>{};
  for (final s in sites) {
    if (s.values.diveCount == 0) continue;
    (bins[gridCellOf(s.latitude, s.longitude, level)] ??= []).add(s);
  }
  return {
    for (final MapEntry(:key, :value) in bins.entries)
      key: GridCell(
        key: key,
        siteIds: [for (final s in value) s.siteId],
        values: SiteMapValues.combine(value.map((s) => s.values)),
      ),
  };
}

/// What a cell's figure and shade stand for.
enum MapGridShow { dives, time, sites }

/// [cell]'s worth under [show]; time in seconds.
double gridValue(GridCell cell, MapGridShow show) => switch (show) {
  MapGridShow.dives => cell.values.diveCount.toDouble(),
  MapGridShow.time => cell.values.runtimeSeconds.toDouble(),
  MapGridShow.sites => cell.siteIds.length.toDouble(),
};
