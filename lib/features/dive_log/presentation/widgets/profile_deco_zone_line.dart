import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/theme/backdrop_color.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_metric_line_builders.dart';

/// The deco zone line (issue #5275), broken wherever the zone is above the
/// surface. Solid: on this chart a dash means another source's overlay.
LineChartBarData buildDecoZoneLine(
  Color color,
  UnitFormatter units,
  List<double> decoZoneCurve,
  List<DiveProfilePoint> profile,
  DecimatedCurveIndices decimatedCurveIndices,
) {
  final spots = <FlSpot>[];
  var pendingBreak = false;
  for (final i in decimatedCurveIndices(decoZoneCurve)) {
    final zone = decoZoneCurve[i];
    if (zone <= 0) {
      if (spots.isNotEmpty) pendingBreak = true;
      continue;
    }
    if (pendingBreak) {
      spots.add(FlSpot.nullSpot);
      pendingBreak = false;
    }
    spots.add(
      FlSpot(profile[i].timestamp.toDouble(), -units.convertDepth(zone)),
    );
  }
  return LineChartBarData(
    spots: spots,
    color: color,
    barWidth: 1.5,
    isStrokeCapRound: true,
    dotData: const FlDotData(show: false),
  );
}

/// The dot where the ascent enters the deco zone, in the plot rect the chart
/// hands its overlays. Takes no pointer.
class DecoZoneEntryLayer extends StatelessWidget {
  const DecoZoneEntryLayer({
    super.key,
    required this.seconds,
    required this.depth,
    required this.color,
    required this.insets,
    required this.visibleMinSeconds,
    required this.visibleMaxSeconds,
    required this.visibleMinDepth,
    required this.visibleMaxDepth,
  });

  final double seconds;

  /// In the unit of the visible depth window.
  final double depth;
  final Color color;
  final ({double left, double top, double right, double bottom}) insets;
  final double visibleMinSeconds;
  final double visibleMaxSeconds;
  final double visibleMinDepth;
  final double visibleMaxDepth;

  static const _dotRadius = 4.0;

  @override
  Widget build(BuildContext context) {
    final ring = backdropColorOf(context);
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final plot = Rect.fromLTRB(
            insets.left,
            insets.top,
            constraints.maxWidth - insets.right,
            constraints.maxHeight - insets.bottom,
          );
          final rangeX = visibleMaxSeconds - visibleMinSeconds;
          final rangeY = visibleMaxDepth - visibleMinDepth;
          if (plot.width <= 0 ||
              plot.height <= 0 ||
              rangeX <= 0 ||
              rangeY <= 0 ||
              seconds < visibleMinSeconds ||
              seconds > visibleMaxSeconds ||
              depth < visibleMinDepth ||
              depth > visibleMaxDepth) {
            return const SizedBox.shrink();
          }
          final dot = Offset(
            plot.left + (seconds - visibleMinSeconds) / rangeX * plot.width,
            plot.top + (depth - visibleMinDepth) / rangeY * plot.height,
          );
          return Stack(
            children: [
              Positioned(
                left: dot.dx - _dotRadius,
                top: dot.dy - _dotRadius,
                child: Container(
                  key: const ValueKey('decoZoneEntryDot'),
                  width: _dotRadius * 2,
                  height: _dotRadius * 2,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(color: ring),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
