import 'dart:math' as math;

import 'package:flutter/painting.dart';

import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_geometry.dart';

/// A rear-view label (issue #5028): where its text goes and the leader from
/// its mark.
class TrimBehindLabel {
  const TrimBehindLabel({
    required this.mark,
    required this.rect,
    required this.leader,
  });

  final TrimBehindMark mark;
  final Rect rect;

  /// From the mark's edge out level to the lane, then to the label.
  final List<Offset> leader;
}

/// Places a label for each mark of [sizes] that sits on a side, in the
/// column at the edge of that side (issue #5028).
///
/// A side's labels stack in the order of their marks from top to bottom,
/// each as near level with its mark as the others allow. Each leader runs
/// out level from its mark to the lane beside the column, then across to
/// its label: the level runs are parallel and the runs across the lane go
/// in the same order at both ends, so no two leaders cross.
List<TrimBehindLabel> layoutTrimBehindLabels(
  TrimBehindGeometry g,
  Map<TrimBehindMark, Size> sizes, {
  double gap = trimBehindLabelGap,
}) {
  final column = g.labelColumn;
  final labels = <TrimBehindLabel>[];
  for (final side in const [TrimLateral.left, TrimLateral.right]) {
    final marks =
        [
          for (final m in sizes.keys)
            if (m.side == side) m,
        ]..sort(
          (a, b) => g.toScreen(a.centre).dy.compareTo(g.toScreen(b.centre).dy),
        );
    if (marks.isEmpty) continue;
    final heights = [for (final m in marks) sizes[m]!.height];
    final tops = _spread(
      [for (final m in marks) g.toScreen(m.centre).dy],
      heights,
      start: g.box.top,
      end: g.box.bottom,
      gap: gap,
    );
    final left = side == TrimLateral.left;
    final laneX = left
        ? g.box.left + column + TrimBehindGeometry.labelLane
        : g.box.right - column - TrimBehindGeometry.labelLane;
    for (final (i, m) in marks.indexed) {
      final size = sizes[m]!;
      final w = math.min(size.width, column);
      final rect = left
          ? Rect.fromLTWH(g.box.left + column - w, tops[i], w, heights[i])
          : Rect.fromLTWH(g.box.right - column, tops[i], w, heights[i]);
      final c = g.toScreen(m.centre);
      final from = Offset(left ? c.dx - m.radius : c.dx + m.radius, c.dy);
      // The turn is never past the mark's own edge, toward the spine.
      final turnX = left ? math.min(laneX, from.dx) : math.max(laneX, from.dx);
      labels.add(
        TrimBehindLabel(
          mark: m,
          rect: rect,
          leader: [
            from,
            Offset(turnX, c.dy),
            Offset(left ? rect.right : rect.left, rect.center.dy),
          ],
        ),
      );
    }
  }
  return labels;
}

/// Tops for boxes of [heights] in order, each as near centred on its
/// [centres] as the others allow, within [start] and [end]: pushed down
/// past the one before it, then back up from [end].
List<double> _spread(
  List<double> centres,
  List<double> heights, {
  required double start,
  required double end,
  required double gap,
}) {
  final n = centres.length;
  final tops = <double>[
    for (var i = 0; i < n; i++)
      (centres[i] - heights[i] / 2).clamp(
        start,
        math.max(start, end - heights[i]),
      ),
  ];
  for (var i = 1; i < n; i++) {
    tops[i] = math.max(tops[i], tops[i - 1] + heights[i - 1] + gap);
  }
  for (var i = n - 1; i >= 0; i--) {
    final limit = i == n - 1
        ? end - heights[i]
        : tops[i + 1] - gap - heights[i];
    tops[i] = math.max(start, math.min(tops[i], limit));
  }
  return tops;
}

/// The space between two labels stacked on one side.
const double trimBehindLabelGap = 3;

/// A label's name lines at most: a long name wraps over two and is cut
/// short there, so the weight under it always shows.
const int trimBehindLabelNameLines = 2;

/// A label as the behind view sets it (issue #5249): the piece's name over
/// at most [trimBehindLabelNameLines], cut short with an ellipsis, and its
/// weight whole under it, each set toward the drawing. Laid out apart, a
/// long name or a large system text size can never push the weight out.
class TrimBehindLabelText {
  TrimBehindLabelText._(this._parts, this.textAlign, this.textDirection);

  /// The name, then the weight, top to bottom.
  final List<TextPainter> _parts;

  /// Toward the drawing: right on the left side, left on the right.
  final TextAlign textAlign;

  /// The direction it is read in.
  final TextDirection textDirection;

  double get width => _parts.fold(0.0, (w, p) => math.max(w, p.width));
  double get height => _parts.fold(0.0, (h, p) => h + p.height);
  Size get size => Size(width, height);

  /// The lines it is set over, the name's and the weight's together.
  int get lineCount =>
      _parts.fold(0, (n, p) => n + p.computeLineMetrics().length);

  /// Paints it with its top left at [offset], each part set toward the
  /// drawing.
  void paint(Canvas canvas, Offset offset) {
    final w = width;
    var y = offset.dy;
    for (final p in _parts) {
      final dx = textAlign == TextAlign.right ? w - p.width : 0.0;
      p.paint(canvas, Offset(offset.dx + dx, y));
      y += p.height;
    }
  }

  void dispose() {
    for (final p in _parts) {
      p.dispose();
    }
  }
}

/// [text], a name over its weight on the last line, laid out as a label on
/// [side] draws it, within a [column] wide, in [textDirection], at the
/// system text size [textScaler] gives; see [TrimBehindLabelText]. The
/// caller disposes of it.
TrimBehindLabelText trimBehindLabelPainter({
  required String text,
  required TextStyle style,
  required TrimLateral side,
  required double column,
  TextScaler textScaler = TextScaler.noScaling,
  TextDirection textDirection = TextDirection.ltr,
}) {
  // Set toward the drawing whichever way the text reads: the sides are the
  // diver's, not the reader's.
  final align = side == TrimLateral.left ? TextAlign.right : TextAlign.left;
  TextPainter part(String s, {int? maxLines}) => TextPainter(
    text: TextSpan(text: s, style: style),
    textDirection: textDirection,
    textScaler: textScaler,
    textAlign: align,
    maxLines: maxLines,
    ellipsis: maxLines == null ? null : '…',
  )..layout(maxWidth: column);
  final cut = text.lastIndexOf('\n');
  final name = cut < 0 ? text : text.substring(0, cut);
  return TrimBehindLabelText._(
    [
      if (name.isNotEmpty) part(name, maxLines: trimBehindLabelNameLines),
      if (cut >= 0) part(text.substring(cut + 1)),
    ],
    align,
    textDirection,
  );
}

/// The height labels of [heights] need stacked on one side, [gap] between
/// each (issue #5249). A view given less would have to push its labels onto
/// each other.
double trimBehindStackHeight(
  Iterable<double> heights, {
  double gap = trimBehindLabelGap,
}) {
  if (heights.isEmpty) return 0;
  return heights.fold(0.0, (sum, h) => sum + h) + gap * (heights.length - 1);
}
