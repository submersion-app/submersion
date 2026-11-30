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

/// A label's lines at most: a long name over two, its weight under it.
const int trimBehindLabelLines = 3;

/// [text] laid out as a label on [side] draws it, within a [column] wide:
/// set toward the drawing, wrapped over at most [trimBehindLabelLines].
/// The caller disposes of it.
TextPainter trimBehindLabelPainter({
  required String text,
  required TextStyle style,
  required TrimLateral side,
  required double column,
}) => TextPainter(
  text: TextSpan(text: text, style: style),
  textDirection: TextDirection.ltr,
  textAlign: side == TrimLateral.left ? TextAlign.right : TextAlign.left,
  maxLines: trimBehindLabelLines,
  ellipsis: '…',
)..layout(maxWidth: column);

/// The height the labels of [sizes] need to stack apart on each side, with
/// [gap] between: the taller side's stack (issue #5249). A view given less
/// would have to push its labels onto each other.
double trimBehindLabelsHeight(
  Map<TrimBehindMark, Size> sizes, {
  double gap = trimBehindLabelGap,
}) {
  var tallest = 0.0;
  for (final side in const [TrimLateral.left, TrimLateral.right]) {
    final heights = [
      for (final MapEntry(key: m, value: size) in sizes.entries)
        if (m.side == side) size.height,
    ];
    if (heights.isEmpty) continue;
    final stack =
        heights.fold(0.0, (sum, h) => sum + h) + gap * (heights.length - 1);
    tallest = math.max(tallest, stack);
  }
  return tallest;
}
