import 'package:equatable/equatable.dart';

import 'package:submersion/features/insights/domain/map/site_map_values.dart';

/// Whether a point drawn at [x], [y] on a map of [width] by [height] can be
/// seen, with the map's bottom [coveredBottom] under something else. A point
/// on an edge can.
bool isInView(
  double x,
  double y, {
  required double width,
  required double height,
  double coveredBottom = 0,
}) => x >= 0 && x <= width && y >= 0 && y <= height - coveredBottom;

/// The dives at the sites in view, together (issue #6431).
class AreaTotals extends Equatable {
  const AreaTotals({required this.siteIds, required this.values});

  factory AreaTotals.of(Iterable<SiteMapAggregate> sites) => AreaTotals(
    siteIds: [for (final s in sites) s.siteId],
    values: SiteMapValues.combine(sites.map((s) => s.values)),
  );

  final List<String> siteIds;
  final SiteMapValues values;

  @override
  List<Object?> get props => [siteIds, values];
}
