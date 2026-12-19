import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/features/planner/domain/services/bailout_rmv_phases.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_geometry.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_palette.dart';
import 'package:submersion/features/planner/presentation/providers/plan_rmv_bands.dart';

/// The bailout's breathing-rate phases as a band along the bottom of the
/// plot (issue #5646): one coloured stretch per phase, from loop failure to
/// the surface, so the chart shows which rate the bailout volumes were
/// charged at from where to where. The scrub readout names the phase.
class PlanRmvBandPainter extends CustomPainter {
  const PlanRmvBandPainter({
    required this.geometry,
    required this.palette,
    required this.bands,
  });

  final PlanChartGeometry geometry;
  final PlanChartPalette palette;
  final List<CanvasRmvBand> bands;

  /// The band's height in logical pixels, inside the plot's bottom edge.
  /// Never deeper than the headroom below the deepest point, so the band
  /// does not cover the profile on a short chart.
  static const double height = 8;

  /// The height the band takes in [geometry]: [height], or the headroom
  /// below the deepest point less a pixel where that is less. Zero when
  /// there is no headroom to spare: the band is left out rather than drawn
  /// over the profile.
  static double heightIn(PlanChartGeometry geometry) {
    final plot = geometry.plotRect;
    final headroom = plot.bottom - geometry.yFor(geometry.maxDepthMeters);
    return math.max(0.0, math.min(height, headroom - 1));
  }

  Color colorOf(BailoutRmvPhaseKind kind) => switch (kind) {
    BailoutRmvPhaseKind.problemSolving => palette.rmvProblemSolving,
    BailoutRmvPhaseKind.hypercapnia => palette.rmvHypercapnia,
    BailoutRmvPhaseKind.stressed => palette.rmvStressed,
    BailoutRmvPhaseKind.deco => palette.rmvDeco,
  };

  @override
  void paint(Canvas canvas, Size size) {
    if (bands.isEmpty) return;
    final bandHeight = heightIn(geometry);
    if (bandHeight <= 0) return;
    final plot = geometry.plotRect;
    final top = plot.bottom - bandHeight;
    for (final band in bands) {
      final left = geometry
          .xFor(band.startSeconds)
          .clamp(plot.left, plot.right);
      final right = geometry.xFor(band.endSeconds).clamp(plot.left, plot.right);
      if (right - left <= 0) continue;
      canvas.drawRect(
        Rect.fromLTRB(left, top, right, plot.bottom),
        Paint()..color = colorOf(band.kind).withValues(alpha: 0.85),
      );
    }
  }

  @override
  bool shouldRepaint(PlanRmvBandPainter oldDelegate) =>
      oldDelegate.geometry != geometry ||
      oldDelegate.palette != palette ||
      !identical(oldDelegate.bands, bands);
}
