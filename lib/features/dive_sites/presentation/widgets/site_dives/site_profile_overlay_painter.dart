import 'dart:math' as math;

import 'package:flutter/rendering.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_dives/site_profile_overlay_geometry.dart';

/// The band's stroke, in logical pixels.
const double kSiteBandStrokeWidth = 1;

/// The highlighted dive's stroke, in logical pixels.
const double kSiteHighlightStrokeWidth = 2.5;

/// How opaque each band line is when [lineCount] lines are drawn: 0.6 for a
/// lone dive, fainter as lines pile up so the band darkens where dives agree
/// instead of turning solid, and never below 0.08 so an outlier stays visible.
double bandAlphaFor(int lineCount) =>
    math.max(0.08, 0.6 / math.sqrt(math.max(1, lineCount)));

Path _pathOf(
  SiteProfileOverlayGeometry geometry,
  List<DiveProfilePoint> line,
  Size size,
) {
  final path = Path();
  for (final (index, point) in line.indexed) {
    final offset = geometry.toOffset(point, size);
    if (index == 0) {
      path.moveTo(offset.dx, offset.dy);
    } else {
      path.lineTo(offset.dx, offset.dy);
    }
  }
  return path;
}

/// Every dive in [geometry] as a faint line (issue #5365). Drawn in its own
/// layer below the highlight, so picking another dive repaints only that.
class SiteProfileBandPainter extends CustomPainter {
  const SiteProfileBandPainter({required this.geometry, required this.color});

  final SiteProfileOverlayGeometry geometry;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final ids = geometry.diveIds.toList(growable: false);
    if (ids.isEmpty) return;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = kSiteBandStrokeWidth
      ..strokeJoin = StrokeJoin.round
      ..color = color.withValues(alpha: bandAlphaFor(ids.length));
    for (final id in ids) {
      canvas.drawPath(_pathOf(geometry, geometry.lineOf(id), size), paint);
    }
  }

  @override
  bool shouldRepaint(SiteProfileBandPainter oldDelegate) =>
      !identical(oldDelegate.geometry, geometry) || oldDelegate.color != color;
}

/// The highlighted dive's line, over the band (issue #5365).
class SiteProfileHighlightPainter extends CustomPainter {
  const SiteProfileHighlightPainter({
    required this.geometry,
    required this.line,
    required this.color,
  });

  final SiteProfileOverlayGeometry geometry;
  final List<DiveProfilePoint> line;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (line.isEmpty) return;
    canvas.drawPath(
      _pathOf(geometry, line, size),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = kSiteHighlightStrokeWidth
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(SiteProfileHighlightPainter oldDelegate) =>
      !identical(oldDelegate.geometry, geometry) ||
      !identical(oldDelegate.line, line) ||
      oldDelegate.color != color;
}
