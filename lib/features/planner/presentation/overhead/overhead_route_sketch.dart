import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_sketch.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The height of the route sketch in the planner: tall enough to tell side
/// passages apart on a phone, short enough to leave the segments in view.
const double _sketchHeight = 220;

/// A plan view of an overhead route (issue #5534, D18): the way in as a
/// solid line, the exit dashed over it, junctions by name, the entrance and
/// the turn. North is up when every passage carries a heading; otherwise the
/// drawing is schematic and says so.
class OverheadRouteSketch extends StatelessWidget {
  const OverheadRouteSketch({super.key, required this.sketch});

  final OverheadSketch sketch;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final status = StatusColors.of(context);
    final colors = SketchColors(
      wayIn: status.ok.accent,
      exit: status.alert.accent,
      node: theme.colorScheme.onSurface,
      label: theme.colorScheme.onSurface,
      turn: theme.colorScheme.primary,
    );
    final legendStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      key: const Key('overheadRouteSketch'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: _sketchHeight,
          child: Semantics(
            label: l10n.plannerOverhead_sketch_title,
            child: CustomPaint(
              painter: OverheadSketchPainter(
                sketch: sketch,
                colors: colors,
                labelStyle: theme.textTheme.labelSmall ?? const TextStyle(),
                entranceLabel: l10n.plannerOverhead_sketch_entrance,
                turnLabel: l10n.plannerOverhead_sketch_turn,
              ),
            ),
          ),
        ),
        const SizedBox(height: Spacing.s4),
        Wrap(
          spacing: Spacing.s16,
          runSpacing: Spacing.s4,
          children: [
            _LegendEntry(
              color: colors.wayIn,
              dashed: false,
              label: l10n.plannerOverhead_sketch_wayIn,
              style: legendStyle,
            ),
            _LegendEntry(
              color: colors.exit,
              dashed: true,
              label: l10n.plannerOverhead_sketch_exit,
              style: legendStyle,
            ),
          ],
        ),
        if (!sketch.toScale)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.s4),
            child: Text(
              l10n.plannerOverhead_sketch_schematic,
              style: legendStyle,
            ),
          ),
      ],
    );
  }
}

class _LegendEntry extends StatelessWidget {
  const _LegendEntry({
    required this.color,
    required this.dashed,
    required this.label,
    required this.style,
  });

  final Color color;
  final bool dashed;
  final String label;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        width: Spacing.s24,
        height: Spacing.s8,
        child: CustomPaint(
          painter: _LinePainter(color: color, dashed: dashed),
        ),
      ),
      const SizedBox(width: Spacing.s4),
      Text(label, style: style),
    ],
  );
}

class _LinePainter extends CustomPainter {
  const _LinePainter({required this.color, required this.dashed});

  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final paint = Paint()
      ..color = color
      ..strokeWidth = dashed ? _exitStroke : _wayInStroke
      ..strokeCap = StrokeCap.butt;
    _line(canvas, Offset(0, y), Offset(size.width, y), paint, dashed: dashed);
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.color != color || old.dashed != dashed;
}

/// The colours the sketch draws with, from the theme.
class SketchColors {
  const SketchColors({
    required this.wayIn,
    required this.exit,
    required this.node,
    required this.label,
    required this.turn,
  });

  final Color wayIn;
  final Color exit;
  final Color node;
  final Color label;
  final Color turn;
}

/// Stroke widths of the way in and of the exit drawn over it.
const double _wayInStroke = 5;
const double _exitStroke = 2;

/// Dash and gap of the exit line.
const double _dash = 6;
const double _gap = 4;

void _line(
  Canvas canvas,
  Offset a,
  Offset b,
  Paint paint, {
  required bool dashed,
}) {
  if (!dashed) {
    canvas.drawLine(a, b, paint);
    return;
  }
  final length = (b - a).distance;
  if (length == 0) return;
  final dir = (b - a) / length;
  for (var d = 0.0; d < length; d += _dash + _gap) {
    final end = math.min(d + _dash, length);
    canvas.drawLine(a + dir * d, a + dir * end, paint);
  }
}

/// Paints an [OverheadSketch], scaled to fit with north up. Used on screen
/// and rendered to an image for the slate.
class OverheadSketchPainter extends CustomPainter {
  OverheadSketchPainter({
    required this.sketch,
    required this.colors,
    required this.labelStyle,
    required this.entranceLabel,
    required this.turnLabel,
  });

  final OverheadSketch sketch;
  final SketchColors colors;
  final TextStyle labelStyle;
  final String entranceLabel;
  final String turnLabel;

  /// Room kept around the drawing for node labels.
  static const double _margin = 28;
  static const double _nodeRadius = 4;

  @override
  void paint(Canvas canvas, Size size) {
    if (sketch.isEmpty) return;
    final frame = sketch.fit(size.width, size.height, _margin);
    Offset at(SketchPoint p) {
      final m = frame.map(p);
      return Offset(m.x, m.y);
    }

    final wayIn = Paint()
      ..color = colors.wayIn
      ..strokeWidth = _wayInStroke
      ..strokeCap = StrokeCap.round;
    final exit = Paint()
      ..color = colors.exit
      ..strokeWidth = _exitStroke;
    for (final p in sketch.passages) {
      final points = p.points.map(at).toList();
      for (var i = 1; i < points.length; i++) {
        canvas.drawLine(points[i - 1], points[i], wayIn);
      }
    }
    for (final p in sketch.passages.where((p) => p.onExit)) {
      final points = p.points.map(at).toList();
      for (var i = 1; i < points.length; i++) {
        _line(canvas, points[i - 1], points[i], exit, dashed: true);
      }
    }

    final nodePaint = Paint()..color = colors.node;
    for (final MapEntry(key: name, value: point) in sketch.nodes.entries) {
      final o = at(point);
      if (name == overheadEntranceNode) {
        canvas.drawRect(
          Rect.fromCenter(center: o, width: 10, height: 10),
          nodePaint,
        );
        _label(canvas, entranceLabel, o);
      } else if (!name.startsWith('\u0000')) {
        canvas.drawCircle(o, _nodeRadius, nodePaint);
        _label(canvas, name, o);
      }
    }

    final turn = sketch.turnPoint;
    if (turn != null) {
      final o = at(turn);
      final paint = Paint()
        ..color = colors.turn
        ..strokeWidth = 2.5;
      canvas.drawLine(o + const Offset(-6, -6), o + const Offset(6, 6), paint);
      canvas.drawLine(o + const Offset(-6, 6), o + const Offset(6, -6), paint);
      _label(canvas, turnLabel, o, color: colors.turn);
    }
  }

  void _label(Canvas canvas, String text, Offset at, {Color? color}) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: labelStyle.copyWith(color: color ?? colors.label),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    painter.paint(canvas, at + const Offset(8, -18));
  }

  @override
  bool shouldRepaint(OverheadSketchPainter old) =>
      old.sketch != sketch ||
      old.colors.wayIn != colors.wayIn ||
      old.labelStyle != labelStyle;
}
