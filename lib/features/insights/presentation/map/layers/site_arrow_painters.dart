import 'dart:math' as math;

import 'package:flutter/painting.dart';

import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';

/// Current is solid; wind has a hollow head and a thinner shaft, so the two
/// differ in shape and not in hue alone.
enum SiteArrowStyle { current, wind }

const List<double> _currentShafts = [2, 3.5, 5];
const List<double> _windShafts = [1.5, 2.5, 3.5];

/// Half the width of a head, by thickness step.
const List<double> _headHalf = [3.5, 4.25, 5];
const double _headLength = 7;

/// The white line around an arrow, and the selection's color outside it
/// while its card is open. The white stays between the two: the theme's
/// color can be close to the arrow's own, and would make a light current
/// look like a strong one.
const double _halo = 1.25;
const double _selectedHalo = 2;

/// How far from an arrow's line, or from the round mark, a tap still
/// counts.
const double _arrowReach = 6;
const double _roundReach = 8;
const double _roundRadius = 4;

/// How far to its side of the top a round mark sits: Current's left of it
/// and Wind's right, so neither hides the other at a site with both.
const double _roundLane = 7;

/// Paints one arrow in [canvas] with its tail at the origin, pointing to
/// positive x.
void paintSiteArrow(
  Canvas canvas, {
  required SiteArrowStyle style,
  required int step,
  required Color color,
  Color? outline,
  double length = kSiteArrowLength,
}) {
  final shaft = style == SiteArrowStyle.current
      ? _currentShafts[step]
      : _windShafts[step];
  final neck = length - _headLength;
  final line = Path()
    ..addRect(Rect.fromLTRB(0, -shaft / 2, neck + 0.5, shaft / 2));
  final head = Path()
    ..moveTo(neck, -_headHalf[step])
    ..lineTo(length, 0)
    ..lineTo(neck, _headHalf[step])
    ..close();
  void halo(Color color, double width) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 2 * width;
    canvas
      ..drawPath(line, paint)
      ..drawPath(head, paint);
  }

  if (outline != null) halo(outline, _halo + _selectedHalo);
  halo(MapDataColors.outline, _halo);
  final ink = Paint()..color = color;
  canvas.drawPath(line, ink);
  if (style == SiteArrowStyle.current) {
    canvas.drawPath(head, ink);
  } else {
    canvas
      ..drawPath(head, Paint()..color = MapDataColors.outline)
      ..drawPath(
        head,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 1.5,
      );
  }
}

/// Paints the round mark centred on [centre]: something was recorded, but
/// no single direction.
void paintSiteRoundMark(
  Canvas canvas,
  Offset centre, {
  required Color color,
  Color? outline,
}) {
  const edge = _roundRadius + 1 + _halo;
  if (outline != null) {
    canvas.drawCircle(centre, edge + _selectedHalo, Paint()..color = outline);
  }
  canvas
    ..drawCircle(centre, edge, Paint()..color = MapDataColors.outline)
    ..drawCircle(
      centre,
      _roundRadius,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
}

/// The arrows of the Current or the Wind layer at one site, each at a
/// [arrows] bearing in degrees clockwise from north.
class ArrowsPart extends SiteMarkPart {
  const ArrowsPart({
    required this.layerId,
    required this.style,
    required this.color,
    required this.arrows,
    required this.start,
  });

  @override
  final String layerId;
  final SiteArrowStyle style;
  final Color color;
  final List<({double bearing, int step})> arrows;

  /// How far from the site an arrow's tail sits.
  final double start;

  /// Canvas angle of a bearing: a canvas counts from east.
  static double _angle(double bearing) => (bearing - 90) * math.pi / 180;

  /// Across the way an arrow points: negative is to its left.
  double get _lane =>
      style == SiteArrowStyle.current ? -kSiteArrowLane : kSiteArrowLane;

  @override
  void paint(Canvas canvas, Offset centre, double rotation, Color? outline) {
    for (final (:bearing, :step) in arrows) {
      canvas
        ..save()
        ..translate(centre.dx, centre.dy)
        ..rotate(_angle(bearing))
        ..translate(start, _lane);
      paintSiteArrow(
        canvas,
        style: style,
        step: step,
        color: color,
        outline: outline,
      );
      canvas.restore();
    }
  }

  @override
  bool hits(Offset fromCentre, double rotation) {
    // Its reach stops halfway over the gap to a ring inside it, where the
    // ring's own begins.
    if (fromCentre.distance < start - kSiteRingGap / 2) return false;
    for (final (:bearing, step: _) in arrows) {
      // The tap as the arrow sees it: along its line, then across it.
      final angle = _angle(bearing);
      final along =
          fromCentre.dx * math.cos(angle) + fromCentre.dy * math.sin(angle);
      final across =
          fromCentre.dy * math.cos(angle) -
          fromCentre.dx * math.sin(angle) -
          _lane;
      final past = along - along.clamp(start, start + kSiteArrowLength);
      if (math.sqrt(past * past + across * across) <= _arrowReach) return true;
    }
    return false;
  }

  @override
  List<Object?> get props => [layerId, style, color, arrows, start];
}

/// The round mark of a site with readings and no heading, at the top of
/// the screen in the arrows' band.
class RoundMarkPart extends SiteMarkPart {
  const RoundMarkPart({
    required this.layerId,
    required this.style,
    required this.color,
    required this.start,
  });

  @override
  final String layerId;
  final SiteArrowStyle style;
  final Color color;
  final double start;

  /// Its centre from the site's position, on a map turned by [rotation].
  Offset centreFrom(double rotation) {
    final up = Offset.fromDirection(-math.pi / 2 - rotation);
    final right = Offset(-up.dy, up.dx);
    return up * (start + kSiteArrowLength / 2) +
        right * (style == SiteArrowStyle.current ? -_roundLane : _roundLane);
  }

  @override
  void paint(Canvas canvas, Offset centre, double rotation, Color? outline) =>
      paintSiteRoundMark(
        canvas,
        centre + centreFrom(rotation),
        color: color,
        outline: outline,
      );

  @override
  bool hits(Offset fromCentre, double rotation) =>
      (fromCentre - centreFrom(rotation)).distance <= _roundReach;

  @override
  List<Object?> get props => [layerId, style, color, start];
}
