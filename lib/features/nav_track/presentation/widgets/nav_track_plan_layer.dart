import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/theme/foreground_on.dart';
import 'package:submersion/core/theme/map_track_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/maps/presentation/widgets/map_track_style.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_settings_parser.dart';
import 'package:submersion/features/nav_track/domain/nav_track_georef.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One point of a plan drawn on a map: the start ([number] 0) or a waypoint
/// (its [SeacraftEncWaypoint.number]), with its name and where it lands.
typedef NavTrackPlanPlacement = ({int number, String? name, LatLng latLng});

/// Where [plan]'s start point and waypoints land on a map, in order, placed
/// from the plan's own start point (design spec
/// 2026-12-19-seacraft-enc-plan-and-source-names-design.md, D4). Empty when
/// the plan has no start point: its waypoints are offsets from it.
List<NavTrackPlanPlacement> navTrackPlanPlacements(SeacraftEncPlan plan) {
  final origin = plan.origin;
  if (origin == null) return const [];
  return [
    (number: 0, name: null, latLng: LatLng(origin.latitude, origin.longitude)),
    for (final waypoint in plan.waypoints)
      () {
        final geo = offsetToGeoPoint(
          origin,
          east: waypoint.east,
          north: waypoint.north,
        );
        return (
          number: waypoint.number,
          name: waypoint.name,
          latLng: LatLng(geo.latitude, geo.longitude),
        );
      }(),
  ];
}

/// [plan]'s geometry (start point and waypoint offsets) as a value, for
/// telling whether a re-read plan moved: the console file is read again on
/// every change to the route, each time into a new plan object.
Object navTrackPlanGeometryKey(SeacraftEncPlan plan) => Object.hash(
  plan.origin,
  Object.hashAll([
    for (final waypoint in plan.waypoints)
      Object.hash(waypoint.north, waypoint.east),
  ]),
);

/// The planned course as a dashed line from the start through every
/// waypoint, in the magenta of a plotted course on a nautical chart
/// ([MapTrackColors.track]), so it reads apart from the depth-coloured
/// recorded route.
class NavTrackPlanLineLayer extends StatelessWidget {
  const NavTrackPlanLineLayer({super.key, required this.plan});

  final SeacraftEncPlan plan;

  static const double _width = 3;

  /// The widest stroke drawn with the dashes: the light edge under the
  /// line and its dark edge.
  static const double _edgedWidth =
      _width + (MapTrackStyle.edgeWidth + MapTrackStyle.haloWidth) * 2;

  /// Dash and gap, in pixels, of the planned course. Every dash is stroked
  /// with round caps, which add half the stroke's width at both ends, so
  /// the gap is widened by the widest stroke to stay 6 px open.
  static const List<double> _dashes = [10, 6 + _edgedWidth];

  @override
  Widget build(BuildContext context) {
    final points = [
      for (final placement in navTrackPlanPlacements(plan)) placement.latLng,
    ];
    if (points.length < 2) return const SizedBox.shrink();
    // The light edge is dashed like the line, or it fills the gaps.
    final pattern = StrokePattern.dashed(segments: _dashes);
    return PolylineLayer(
      key: const ValueKey('nav-track-plan-line'),
      polylines: [
        ...MapTrackStyle.underlay(
          [points],
          strokeWidth: _width + MapTrackStyle.edgeWidth * 2,
          darkEdge: false,
          pattern: pattern,
        ),
        MapTrackStyle.line(
          points: points,
          strokeWidth: _width,
          edge: MapTrackEdge.dark,
          pattern: pattern,
        ),
      ],
    );
  }
}

/// The plan's start and waypoints as square marks, apart from the round
/// marks of the console's markers. The selected target ([selected], 1-based)
/// is drawn larger. A tap names the point.
class NavTrackPlanMarkerLayer extends StatelessWidget {
  const NavTrackPlanMarkerLayer({super.key, required this.plan, this.selected});

  final SeacraftEncPlan plan;
  final int? selected;

  static const double _size = 20;
  static const double _selectedSize = 26;

  @override
  Widget build(BuildContext context) {
    final placements = navTrackPlanPlacements(plan);
    if (placements.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    const fill = MapTrackColors.track;
    final onFill = blackOrWhiteOn(fill);
    return MarkerLayer(
      markers: [
        for (final placement in placements)
          () {
            final isSelected = selected != null && placement.number == selected;
            final size = isSelected ? _selectedSize : _size;
            final label = placement.number == 0
                ? l10n.navTrack_console_planStart
                : placement.name ??
                      l10n.navTrack_console_waypoint('${placement.number}');
            return Marker(
              point: placement.latLng,
              width: size,
              height: size,
              child: Tooltip(
                key: ValueKey('nav-track-plan-point-${placement.number}'),
                triggerMode: TooltipTriggerMode.tap,
                message: label,
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: fill,
                    border: Border.all(
                      color: MapTrackColors.halo,
                      width: isSelected ? 2.5 : 1.5,
                    ),
                    borderRadius: BorderRadius.circular(Radii.r4),
                  ),
                  child: placement.number == 0
                      ? Icon(Icons.flag, size: size * 0.6, color: onFill)
                      // Scaled down rather than wrapped once the number
                      // outgrows the mark (waypoint 100 on, or a large
                      // text size), so it never spills past its edges.
                      : FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${placement.number}',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: onFill,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                ),
              ),
            );
          }(),
      ],
    );
  }
}
