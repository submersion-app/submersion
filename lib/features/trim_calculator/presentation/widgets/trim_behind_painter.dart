import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_geometry.dart';

/// The colours the behind view paints with, each from a theme role.
class TrimBehindColors {
  const TrimBehindColors({
    required this.body,
    required this.bodyEdge,
    required this.fin,
    required this.level,
    required this.lead,
    required this.leadEdge,
    required this.test,
    required this.testEdge,
    required this.gear,
    required this.gearEdge,
    required this.selected,
    required this.label,
  });

  /// The body, legs and fins are drawn in [ColorScheme.onSurface] at
  /// reduced strength, so the diver reads on a light card and a dark one
  /// alike (a container colour all but vanished on a dark card).
  factory TrimBehindColors.of(ColorScheme scheme) => TrimBehindColors(
    body: scheme.onSurface.withValues(alpha: 0.22),
    bodyEdge: scheme.onSurface.withValues(alpha: 0.7),
    fin: scheme.onSurface.withValues(alpha: 0.45),
    level: scheme.outlineVariant,
    lead: scheme.secondaryContainer,
    leadEdge: scheme.onSecondaryContainer,
    test: scheme.tertiaryContainer,
    testEdge: scheme.onTertiaryContainer,
    gear: scheme.surfaceContainerHigh,
    gearEdge: scheme.onSurfaceVariant,
    selected: scheme.primary,
    label: scheme.onSurface,
  );

  final Color body;
  final Color bodyEdge;
  final Color fin;
  final Color level;
  final Color lead;
  final Color leadEdge;
  final Color test;
  final Color testEdge;
  final Color gear;
  final Color gearEdge;
  final Color selected;
  final Color label;
}

/// Paints the behind view (issue #5028): a level line, the torso leaning
/// with roll, cylinders, and each piece that can roll the diver with its
/// weight beside it. A piece being dragged shows as a ring at the finger.
class TrimBehindPainter extends CustomPainter {
  TrimBehindPainter({
    required this.geometry,
    required this.colors,
    required this.labels,
    required this.textStyle,
    this.selectedElementId,
    this.dragAt,
  });

  final TrimBehindGeometry geometry;
  final TrimBehindColors colors;

  /// Each mark's weight as shown, by element id; a both-sides half shows
  /// its own half.
  final Map<TrimBehindMark, String> labels;
  final TextStyle textStyle;
  final String? selectedElementId;
  final Offset? dragAt;

  /// The level line's dash and gap.
  static const double _dash = 4;

  /// The space between a mark and its weight.
  static const double _labelGap = 3;

  @override
  void paint(Canvas canvas, Size size) {
    final g = geometry;
    final level = Paint()
      ..color = colors.level
      ..strokeWidth = 1;
    for (var x = g.box.left; x < g.box.right; x += _dash * 2) {
      canvas.drawLine(
        Offset(x, g.centre.dy),
        Offset(math.min(x + _dash, g.box.right), g.centre.dy),
        level,
      );
    }

    canvas.save();
    canvas.translate(g.centre.dx, g.centre.dy);
    canvas.rotate(g.tiltDeg * math.pi / 180);
    canvas.translate(-g.centre.dx, -g.centre.dy);
    _silhouette(canvas, g);
    canvas.drawOval(g.torso, Paint()..color = colors.body);
    canvas.drawOval(
      g.torso,
      Paint()
        ..color = colors.bodyEdge
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    for (final m in g.marks) {
      _mark(canvas, m);
    }
    canvas.restore();

    // Weights read upright, beside their marks as leaned.
    for (final m in g.marks) {
      final text = labels[m];
      if (text == null) continue;
      final c = g.toScreen(m.centre);
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: textStyle.copyWith(color: colors.label),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      // On the outer side of its mark, clear of the torso; a centred one
      // below it.
      final at = switch (m.side) {
        TrimLateral.left => Offset(
          c.dx - m.radius - _labelGap - painter.width,
          c.dy - painter.height / 2,
        ),
        TrimLateral.right => Offset(
          c.dx + m.radius + _labelGap,
          c.dy - painter.height / 2,
        ),
        TrimLateral.centre => Offset(
          c.dx - painter.width / 2,
          c.dy + m.radius + _labelGap,
        ),
      };
      painter.paint(canvas, at);
    }

    final at = dragAt;
    if (at != null) {
      canvas.drawCircle(
        at,
        10,
        Paint()
          ..color = colors.selected
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  /// The head beyond the shoulders, the legs bent in a frog kick and the
  /// fins raised to the sides, under the torso and the marks.
  void _silhouette(Canvas canvas, TrimBehindGeometry g) {
    final s = g.silhouette;
    final edge = Paint()
      ..color = colors.bodyEdge
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeJoin = StrokeJoin.round;
    canvas.drawOval(s.head, Paint()..color = colors.body);
    canvas.drawOval(s.head, edge);
    final limb = Paint()
      ..color = colors.body
      ..style = PaintingStyle.stroke
      ..strokeWidth = g.torso.height * 0.45
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final leg in [s.leftLeg, s.rightLeg]) {
      final path = Path()..addPolygon(leg, false);
      canvas.drawPath(path, limb);
      canvas.drawPath(path, edge);
    }
    for (final fin in [s.leftFin, s.rightFin]) {
      final path = Path()..addPolygon(fin, true);
      canvas.drawPath(path, Paint()..color = colors.fin);
      canvas.drawPath(path, edge);
    }
  }

  void _mark(Canvas canvas, TrimBehindMark m) {
    final (fill, edge) = switch (m.kind) {
      TrimElementKind.lead => (colors.lead, colors.leadEdge),
      TrimElementKind.test => (colors.test, colors.testEdge),
      _ => (colors.gear, colors.gearEdge),
    };
    final selected = m.elementId == selectedElementId;
    final stroke = Paint()
      ..color = selected ? colors.selected : edge
      ..style = PaintingStyle.stroke
      ..strokeWidth = selected ? 2.5 : 1.5;
    if (m.kind == TrimElementKind.tank) {
      canvas.drawCircle(m.centre, m.radius, Paint()..color = fill);
      canvas.drawCircle(m.centre, m.radius, stroke);
      return;
    }
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: m.centre,
        width: m.radius * 2,
        height: m.radius * 1.6,
      ),
      Radius.circular(m.radius * 0.3),
    );
    canvas.drawRRect(rect, Paint()..color = fill);
    canvas.drawRRect(rect, stroke);
  }

  @override
  bool shouldRepaint(TrimBehindPainter old) =>
      old.geometry != geometry ||
      old.colors != colors ||
      old.selectedElementId != selectedElementId ||
      old.dragAt != dragAt ||
      old.textStyle != textStyle;
}
