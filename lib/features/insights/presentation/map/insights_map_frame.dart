import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';

/// The closest a tapped cluster's framing zooms, as on the app's other maps.
/// From here in, a tap cannot zoom closer, so the Sites layer lets the
/// cluster plugin spread a cluster's sites in place instead.
const double kInsightsClusterMaxZoom = 14;

/// How the Insights map's layers ask the page to frame a set of points.
///
/// The page owns the camera and knows what covers the map's edges (the
/// corner controls, and on a phone the layers panel), so a layer hands it
/// the bounds rather than moving the camera itself.
class InsightsMapFrame extends InheritedWidget {
  const InsightsMapFrame({
    super.key,
    required this.zoomToBounds,
    required super.child,
  });

  /// Eases the camera to show [bounds] with every point clear of the edges,
  /// no closer than `maxZoom`. Its longitudes count from `worldCentre`, for
  /// a layer that counts its markers' from there.
  final void Function(LatLngBounds bounds, {double maxZoom, double worldCentre})
  zoomToBounds;

  /// The nearest frame, read without depending on it: the callback reads
  /// the page's current insets when it runs, so a new one changes nothing.
  static InsightsMapFrame? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<InsightsMapFrame>();

  @override
  bool updateShouldNotify(InsightsMapFrame oldWidget) => false;
}
