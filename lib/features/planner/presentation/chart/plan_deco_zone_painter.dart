import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'package:submersion/features/planner/presentation/chart/plan_chart_geometry.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_paint_utils.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';

/// [zone] as a line, broken where it is above the surface.
@visibleForTesting
Path decoZonePath(PlanChartGeometry geometry, List<CanvasPoint> zone) {
  final path = Path();
  var drawing = false;
  for (final point in zone) {
    if (point.depth <= 0) {
      drawing = false;
      continue;
    }
    final at = geometry.toPixel(point.timeSeconds, point.depth);
    drawing ? path.lineTo(at.dx, at.dy) : path.moveTo(at.dx, at.dy);
    drawing = true;
  }
  return path;
}

/// The deco zone (issue #5275), dashed like the ceiling.
void paintDecoZone(
  Canvas canvas,
  PlanChartGeometry geometry,
  List<CanvasPoint> zone,
  Color color,
) {
  canvas.drawPath(
    dashedPath(decoZonePath(geometry, zone), dash: 5, gap: 4),
    Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke,
  );
}

/// The dot where the ascent enters the deco zone, ringed by [ring].
void paintDecoZoneEntry(
  Canvas canvas,
  PlanChartGeometry geometry,
  CanvasPoint entry, {
  required Color color,
  required Color ring,
}) {
  final at = geometry.toPixel(entry.timeSeconds, entry.depth);
  canvas
    ..drawCircle(at, 5, Paint()..color = ring)
    ..drawCircle(at, 4, Paint()..color = color);
}
