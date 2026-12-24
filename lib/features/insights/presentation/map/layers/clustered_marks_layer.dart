import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/insights/presentation/map/insights_map_frame.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/maps/presentation/widgets/world_copies.dart';

/// The most marks a merged mark spreads in place. The cluster plugin lays
/// up to this many out in a circle and any more in a spiral, which runs
/// off the screen long before it holds a home site's dives.
const int kMapFanOutLimit = 8;

/// One mark of a record layer: its key within the layer, where it sits,
/// the marker box it needs and the widget that draws it.
@immutable
class MapMarkSpec {
  const MapMarkSpec({
    required this.key,
    required this.point,
    required this.size,
    required this.child,
    this.placement,
  });

  final String key;
  final LatLng point;
  final Size size;
  final Widget child;

  /// Where this mark's box sits relative to its position, when it is not
  /// where the layer puts its marks: a mark that would otherwise share a
  /// point with another layer's.
  final MapMarkPlacement? placement;
}

/// One record layer's marks on the Insights map (issue #6086): merged when
/// they come close, repeated across copies of the world, each in the place
/// its layer takes around a shared position ([placement]).
///
/// It carries what the Sites layer worked out for its bubbles, once for
/// every other point layer: the marker list is rebuilt only when
/// [identity] changes, because the cluster plugin re-clusters every marker
/// it is handed; a tapped merged mark is framed by the page, with its
/// padding, and spreads in place only once zooming can no longer separate
/// its members. With an [onGroupTap], a merged mark of more than
/// [kMapFanOutLimit] members opens one card for them all at that point
/// instead.
class ClusteredMarksLayer extends StatefulWidget {
  const ClusteredMarksLayer({
    super.key,
    required this.marks,
    required this.identity,
    required this.clusterBuilder,
    this.onGroupTap,
    this.placement = MapMarkSlot.own,
    this.clusterSize = const Size.square(32),
    this.clusterRadius = 36,
  });

  final List<MapMarkSpec> marks;

  /// What [marks] were built from. A new list with the same identity is
  /// ignored, so a rebuild that changes nothing costs no re-clustering.
  final Object identity;

  /// The merged mark for the marks with these keys.
  final Widget Function(BuildContext context, List<String> keys) clusterBuilder;

  /// Opens one card for the marks with these keys. Called for a tap on a
  /// merged mark that zooming can no longer separate and that holds more
  /// than [kMapFanOutLimit] marks; without it such a mark spreads them
  /// all, as a smaller one always does.
  final void Function(List<String> keys)? onGroupTap;

  /// Where a mark's box sits relative to its position.
  final MapMarkPlacement placement;
  final Size clusterSize;

  /// How close two marks get, in pixels, before they merge.
  final int clusterRadius;

  @override
  State<ClusteredMarksLayer> createState() => _ClusteredMarksLayerState();
}

class _ClusteredMarksLayerState extends State<ClusteredMarksLayer> {
  Object? _identity;
  MapMarkPlacement? _placement;
  bool? _spiderfy;
  List<Marker>? _markers;
  MarkerClusterLayerOptions? _options;

  @override
  Widget build(BuildContext context) {
    if (widget.marks.isEmpty) return const SizedBox.shrink();
    // Below the zoom a tapped merged mark frames to, a tap always zooms in,
    // so the plugin must not also fan its members out; from there in,
    // spreading them in place is the only way to reach them.
    final spiderfy = MapCamera.of(context).zoom >= kInsightsClusterMaxZoom;
    if (widget.identity != _identity ||
        widget.placement != _placement ||
        _markers == null) {
      _identity = widget.identity;
      _placement = widget.placement;
      _markers = [
        for (final mark in widget.marks)
          Marker(
            key: ValueKey(mark.key),
            point: mark.point,
            width: mark.size.width,
            height: mark.size.height,
            alignment: (mark.placement ?? widget.placement)(mark.size),
            child: mark.child,
          ),
      ];
      _options = null;
    }
    if (spiderfy != _spiderfy || _options == null) {
      _spiderfy = spiderfy;
      _options = MarkerClusterLayerOptions(
        markers: _markers!,
        maxClusterRadius: widget.clusterRadius,
        size: widget.clusterSize,
        alignment: widget.placement(widget.clusterSize),
        markerChildBehavior: true,
        showPolygon: false,
        zoomToBoundsOnClick: false,
        spiderfyCluster: spiderfy,
        onClusterTap: (node) =>
            InsightsMapFrame.maybeOf(context)?.zoomToBounds(node.bounds),
        builder: (context, markers) {
          final keys = [
            for (final m in markers) (m.key! as ValueKey<String>).value,
          ];
          final mark = widget.clusterBuilder(context, keys);
          final openGroup = widget.onGroupTap;
          if (!spiderfy ||
              openGroup == null ||
              keys.length <= kMapFanOutLimit) {
            return mark;
          }
          // The plugin spreads every merged mark of a layer or none, and
          // asks nobody which. This tap target sits inside the plugin's
          // own, so it takes the tap and the plugin never hears it: the
          // group opens, nothing is framed and nothing is spread. The
          // plugin's target stays around this one as a node with no name
          // of its own, which nothing in its API takes away.
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => openGroup(keys),
            child: mark,
          );
        },
      );
    }
    return WorldWrappedMarkerClusterLayer(options: _options!);
  }
}
