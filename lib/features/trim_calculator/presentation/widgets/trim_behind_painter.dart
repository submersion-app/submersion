import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_geometry.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_labels.dart';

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

/// Paints the behind view (issues #5028, #5249): a level line, the diver
/// leaning with roll and posed as the side view is, cylinders, and each
/// piece that can roll the diver, named at the edge of its side. A piece
/// being dragged shows as a ring at the finger.
class TrimBehindPainter extends CustomPainter {
  TrimBehindPainter({
    required this.geometry,
    required this.colors,
    required this.labels,
    required this.textStyle,
    this.textScaler = TextScaler.noScaling,
    this.textDirection = TextDirection.ltr,
    this.selectedElementId,
    this.dragAt,
  });

  final TrimBehindGeometry geometry;
  final TrimBehindColors colors;

  /// Each mark's label, by mark: the piece's name over its weight there; a
  /// both-sides half shows its own half.
  final Map<TrimBehindMark, String> labels;
  final TextStyle textStyle;

  /// The system text size the labels are set at.
  final TextScaler textScaler;

  /// The direction the labels are read in.
  final TextDirection textDirection;
  final String? selectedElementId;
  final Offset? dragAt;

  /// The level line's dash and gap.
  static const double _dash = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final g = geometry;
    final level = Paint()
      ..color = colors.level
      ..strokeWidth = 1;
    final (from, to) = g.levelLine;
    for (var x = from.dx; x < to.dx; x += _dash * 2) {
      canvas.drawLine(
        Offset(x, from.dy),
        Offset(math.min(x + _dash, to.dx), to.dy),
        level,
      );
    }

    canvas.save();
    canvas.translate(g.centre.dx, g.centre.dy);
    canvas.rotate(g.tiltDeg * math.pi / 180);
    canvas.translate(-g.centre.dx, -g.centre.dy);
    _silhouette(canvas, g);
    for (final m in g.marks) {
      _mark(canvas, m);
    }
    canvas.restore();

    // Names and weights read upright, in the column at the edge of their
    // side, each leader out from its mark as leaned.
    final column = g.labelColumn;
    final painters = <TrimBehindMark, TrimBehindLabelText>{
      for (final MapEntry(key: m, value: text) in labels.entries)
        if (m.side != TrimLateral.centre)
          m: trimBehindLabelPainter(
            text: text,
            style: textStyle.copyWith(color: colors.label),
            side: m.side,
            column: column,
            textScaler: textScaler,
            textDirection: textDirection,
          ),
    };
    final leader = Paint()
      ..color = colors.label.withValues(alpha: 0.6)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    for (final l in layoutTrimBehindLabels(g, {
      for (final MapEntry(key: m, value: p) in painters.entries) m: p.size,
    })) {
      canvas.drawPath(Path()..addPolygon(l.leader, false), leader);
      final p = painters[l.mark]!;
      p.paint(
        canvas,
        Offset(
          l.mark.side == TrimLateral.left
              ? l.rect.right - p.width
              : l.rect.left,
          l.rect.top,
        ),
      );
    }
    for (final p in painters.values) {
      p.dispose();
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

  /// The diver, farthest first as a buddy behind them sees them: the arms
  /// from the shoulders and the head, then the torso, then the legs and the
  /// fins nearest the viewer, all under the marks.
  void _silhouette(Canvas canvas, TrimBehindGeometry g) {
    final s = g.silhouette;
    final fill = Paint()..color = colors.body;
    final edge = Paint()
      ..color = colors.bodyEdge
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeJoin = StrokeJoin.round;
    void outlined(Path path, Paint body) {
      canvas.drawPath(path, body);
      canvas.drawPath(path, edge);
    }

    for (final arm in [s.leftArm, s.rightArm]) {
      outlined(_limb(arm.first, arm.last, s.armWidth / 2), fill);
    }
    outlined(Path()..addOval(s.head), fill);
    outlined(Path()..addOval(g.torso), fill);
    for (final leg in [s.leftLeg, s.rightLeg]) {
      outlined(_limb(leg.first, leg.last, s.legWidth / 2), fill);
    }
    for (final fin in [s.leftFin, s.rightFin]) {
      outlined(Path()..addPolygon(fin, true), Paint()..color = colors.fin);
    }
  }

  /// A limb from [a] to [b], [r] round at each end: a round alone when it
  /// points straight at the viewer.
  static Path _limb(Offset a, Offset b, double r) {
    final d = b - a;
    final length = d.distance;
    final rect = Rect.fromLTRB(-r, -r, length + r, r);
    final local = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(r)));
    final angle = length == 0 ? 0.0 : math.atan2(d.dy, d.dx);
    final matrix = Matrix4.identity()
      ..translateByDouble(a.dx, a.dy, 0, 1)
      ..rotateZ(angle);
    return local.transform(matrix.storage);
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
      old.textStyle != textStyle ||
      old.textScaler != textScaler ||
      old.textDirection != textDirection ||
      // Units or language changed: the same pieces, new text.
      !mapEquals(old.labels, labels);
}
