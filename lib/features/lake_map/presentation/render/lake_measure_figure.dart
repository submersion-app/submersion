import 'dart:math' as math;

import 'package:flutter/painting.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_measure.dart';

/// What is written on one section of a measured line; null for what is not
/// known.
typedef LakeSectionLabels = ({String level, String? straight, String? drop});

/// The labels of every section of [profile]: how far it is level, how far
/// straight, and how much deeper (or, with an arrow up, shallower) its end is
/// than the first point of the line (issue #6371). With more than two points
/// that names the two it compares: no line of the figure joins them.
List<LakeSectionLabels> lakeSectionLabels(
  LakeProfile profile,
  UnitFormatter units,
) {
  final straight = profile.straightSections, drops = profile.dropsFromStart;
  return [
    for (final (i, level) in profile.sections.indexed)
      (
        level: units.formatGeoDistance(level, decimals: 2),
        straight: switch (straight[i]) {
          final s? => units.formatGeoDistance(s, decimals: 2),
          null => null,
        },
        drop: switch (drops[i]) {
          final d? when drops.length > 1 => '1–${i + 2}: ${_drop(d, units)}',
          final d? => _drop(d, units),
          null => null,
        },
      ),
  ];
}

/// The change in depth [d] with an arrow, or without one where it reads as
/// none at all.
String _drop(double d, UnitFormatter units) {
  final text = units.formatDepth(d.abs());
  if (text == units.formatDepth(0)) return text;
  return '${d < 0 ? '↑' : '↓'} $text';
}

/// The straight ways of a measurement as they are drawn, in the
/// cross-section and over the terrain alike (issue #6221): from point to
/// point, under a level line at the height of the highest one. For two points
/// that is a filled triangle with the difference in depth as its third side;
/// for more, a dashed line goes from the level one down to each point.
class LakeMeasureFigure {
  const LakeMeasureFigure({required this.points, required this.levels});

  /// Where each measured point is drawn; null where it is not.
  final List<Offset?> points;

  /// The spot of the level line above each point.
  final List<Offset?> levels;

  static const double _dash = 4;
  static const double _gap = 3;

  void paintFill(Canvas canvas, Color color) {
    if ((points, levels) case ([final a?, final b?], [final la?, final lb?])) {
      canvas.drawPath(
        Path()..addPolygon([a, _corner(a, b, la, lb), b], true),
        Paint()..color = color,
      );
    }
  }

  void paintLines(Canvas canvas, Color color, double width) {
    final line = Paint()
      ..color = color
      ..strokeWidth = width;
    if ((points, levels) case ([final a?, final b?], [final la?, final lb?])) {
      final corner = _corner(a, b, la, lb);
      canvas.drawLine(corner, corner == la ? a : b, line);
    } else if (points.length > 2) {
      for (final (i, point) in points.indexed) {
        if ((levels[i], point) case (final level?, final point?)) {
          _dashed(canvas, level, point, line);
        }
      }
    }
    for (final way in [levels, points]) {
      for (var i = 1; i < way.length; i++) {
        if ((way[i - 1], way[i]) case (final a?, final b?)) {
          canvas.drawLine(a, b, line);
        }
      }
    }
  }

  /// Writes [labels], one for each section, where there is room for them: on
  /// the lines, or [beside] them, where the figure may be small. The
  /// difference in depth is on the upright side of the triangle for two
  /// points. For more it is next to its point: the line down to that starts at
  /// the highest point, while the difference is to the first one.
  void paintLabels(
    Canvas canvas,
    List<LakeSectionLabels> labels,
    LakeLabelPlacer placer, {
    bool beside = false,
  }) {
    if (labels.length != points.length - 1) return;
    void each(void Function(LakeSectionLabels labels, int end) write) {
      for (final (i, section) in labels.indexed) {
        write(section, i + 1);
      }
    }

    void write(String label, Offset a, Offset b, int end) {
      final middle = (a + b) / 2;
      placer.write(
        canvas,
        label,
        middle,
        room: _room(end),
        away: beside ? _outwards(a, b, end) : null,
      );
    }

    void along(String? label, List<Offset?> way, int end) {
      if ((label, way[end - 1], way[end]) case (
        final label?,
        final a?,
        final b?,
      )) {
        write(label, a, b, end);
      }
    }

    each((l, i) => along(l.level, levels, i));
    each((l, i) => along(l.straight, points, i));
    each((l, i) {
      if ((l.drop, levels[i], points[i]) case (
        final drop?,
        final level?,
        final point?,
      )) {
        if (points.length > 2) {
          // It names its points, so it may reach half over the next section.
          placer.write(canvas, drop, point, room: _room(i) * 2, around: true);
          return;
        }
        // The line down to the deeper of two points may be the first one's.
        final (from, to) = switch ((levels[0], points[0])) {
          (final la?, final a?) when _corner(a, point, la, level) == la => (
            la,
            a,
          ),
          _ => (level, point),
        };
        write(drop, from, to, i);
      }
    });
  }

  /// Square away from the line [a] to [b], out of the section up to point
  /// [end] it is an edge of.
  Offset _outwards(Offset a, Offset b, int end) {
    final along = b - a;
    if (along.distance < 1) return const Offset(0, -1);
    final square = Offset(along.dy, -along.dx) / along.distance;
    final middle = (a + b) / 2;
    var out =
        middle -
        _middleOf([levels[end - 1], levels[end], points[end - 1], points[end]]);
    // Seen from straight above the section is a line: then away from the
    // rest of the measurement, or the number would read as its neighbour's.
    if (out.distance < 1) out = middle - _middleOf(points);
    return out.dx * square.dx + out.dy * square.dy < 0 ? -square : square;
  }

  static Offset _middleOf(List<Offset?> spots) {
    final known = spots.nonNulls.toList();
    return known.reduce((a, b) => a + b) / known.length.toDouble();
  }

  /// How large the section up to point [end] is drawn.
  double _room(int end) {
    double between(Offset? a, Offset? b) =>
        a == null || b == null ? 0 : (a - b).distance;
    return [
      between(levels[end - 1], levels[end]),
      between(points[end - 1], points[end]),
      between(levels[end], points[end]),
    ].reduce(math.max);
  }

  /// The end of the level line above the deeper of two points.
  static Offset _corner(Offset a, Offset b, Offset la, Offset lb) =>
      (a - la).distanceSquared > (b - lb).distanceSquared ? la : lb;

  static void _dashed(Canvas canvas, Offset from, Offset to, Paint paint) {
    final length = (to - from).distance;
    // Seen from close by, a line may run far out of the view.
    if (length <= 0 || length > 20000) return;
    final step = (to - from) / length;
    for (var at = 0.0; at < length; at += _dash + _gap) {
      canvas.drawLine(
        from + step * at,
        from + step * math.min(at + _dash, length),
        paint,
      );
    }
  }
}

/// Writes labels on plates inside [area], none over another: one without
/// room is left out.
class LakeLabelPlacer {
  LakeLabelPlacer({
    required this.area,
    required this.style,
    required this.plate,
    required this.textScaler,
    Iterable<Rect> taken = const [],
  }) : _taken = [...taken];

  final Rect area;
  final TextStyle style;
  final Color plate;
  final TextScaler textScaler;
  final List<Rect> _taken;

  /// Writes [label] at [center], or a little above or below it. [room] is how
  /// large the drawn thing is that it belongs to: a label wider than that
  /// would say nothing. With [away], a direction, it is put beside [center]
  /// on that side, no farther than it needs to be; with [around], next to
  /// [center] on whichever side is free.
  void write(
    Canvas canvas,
    String label,
    Offset center, {
    required double room,
    Offset? away,
    bool around = false,
  }) {
    if (!area.inflate(1).contains(center)) return;
    final text = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final size = Size(text.width + Spacing.s4 * 2, text.height);
    if (size.width <= room && size.width <= area.width) {
      for (final offset in around ? _around(size) : _offsets(size, away)) {
        final rect = _inside(
          Rect.fromCenter(
            center: center + offset,
            width: size.width,
            height: size.height,
          ),
        );
        if (rect == null || _taken.any(rect.overlaps)) continue;
        // Moved into the area it may have come to lie on its point.
        if (around && rect.inflate(1).contains(center)) continue;
        _taken.add(rect);
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(Radii.r4)),
          Paint()..color = plate,
        );
        text.paint(canvas, rect.topLeft + const Offset(Spacing.s4, 0));
        break;
      }
    }
    text.dispose();
  }

  /// Where a label of [size] may be from its place, the best first.
  static Iterable<Offset> _offsets(Size size, Offset? away) {
    if (away == null) {
      return [
        for (final lines in const [0.0, 1.0, -1.0, 2.0])
          Offset(0, lines * size.height),
      ];
    }
    final clear =
        away.dx.abs() * size.width / 2 + away.dy.abs() * size.height / 2;
    return [
      for (var gap = Spacing.s4; gap <= Spacing.s24; gap += Spacing.s4)
        away * (clear + gap),
    ];
  }

  /// Where a label of [size] may be next to its place: close to it, or clear
  /// of the dot of a point there.
  static Iterable<Offset> _around(Size size) => [
    for (final gap in const [Spacing.s4, Spacing.s12]) ...[
      Offset(0, size.height / 2 + gap),
      Offset(size.width / 2 + gap, 0),
      Offset(-size.width / 2 - gap, 0),
      Offset(0, -size.height / 2 - gap),
    ],
  ];

  /// [rect] moved sideways into [area]; null where it is too high or low.
  Rect? _inside(Rect rect) {
    if (rect.top < area.top || rect.bottom > area.bottom) return null;
    final left = rect.left.clamp(area.left, area.right - rect.width);
    return rect.translate(left - rect.left, 0);
  }
}
