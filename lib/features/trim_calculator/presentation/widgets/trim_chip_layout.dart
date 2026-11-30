import 'dart:math' as math;
import 'dart:ui';

/// A chip the trim figure wants to show (issue #5028): its element, the
/// point on the figure it names, its measured size, and whether it belongs
/// above the figure (gear on the back) or below it.
class TrimChipRequest {
  const TrimChipRequest({
    required this.elementId,
    required this.anchor,
    required this.size,
    required this.above,
  });

  final String elementId;
  final Offset anchor;
  final Size size;
  final bool above;
}

class TrimChipPlacement {
  const TrimChipPlacement({
    required this.elementId,
    required this.anchor,
    required this.rect,
    Offset? bend,
  }) : bend = bend ?? anchor;

  final String elementId;
  final Offset anchor;
  final Rect rect;

  /// Where the leader turns: straight out from [anchor] to the lane beside
  /// the figure. Upright from every pin, leaders cannot cross there.
  final Offset bend;

  /// Where the leader meets the chip: its edge nearest the figure, as close
  /// above or below the pin as the chip allows. Chips in pin order give
  /// these in pin order too, so the leaders' runs across the lane cannot
  /// cross either.
  Offset get attach => Offset(
    anchor.dx.clamp(rect.left + 4, rect.right - 4),
    bend.dy < rect.top ? rect.top : rect.bottom,
  );
}

class TrimChipLayout {
  const TrimChipLayout(this.chips);

  final List<TrimChipPlacement> chips;

  /// The highest top and lowest bottom of any chip; the figure's own box
  /// when there are none.
  double topOf(double figureTop) =>
      chips.fold(figureTop, (t, c) => math.min(t, c.rect.top));
  double bottomOf(double figureBottom) =>
      chips.fold(figureBottom, (b, c) => math.max(b, c.rect.bottom));
}

/// Packs chips into rows above and below the figure so no two overlap and
/// no two leaders cross (issue #5028).
///
/// Each band takes its chips in pin order, left to right, and spreads them
/// along one row: each starts centred on its pin and is pushed aside only as
/// far as its neighbours need. A band too wide for one row deals its chips
/// to the fewest rows that fit, in turn (the first to the row nearest the
/// figure, the next to the row beyond), so every row keeps pin order and an
/// outer chip's leader runs between the chips of the rows inside it. Each
/// row is as tall as its tallest chip.
TrimChipLayout packTrimChips(
  List<TrimChipRequest> requests, {
  required double width,
  required double figureTop,
  required double figureBottom,
  double gap = 4,
  double lane = 12,
}) {
  final placed = <TrimChipPlacement>[];
  for (final above in const [true, false]) {
    final band = [
      for (final r in requests)
        if (r.above == above) r,
    ]..sort((a, b) => a.anchor.dx.compareTo(b.anchor.dx));
    if (band.isEmpty) continue;
    double widthOf(TrimChipRequest r) => math.min(r.size.width, width);
    bool fits(List<TrimChipRequest> row) =>
        row.fold(0.0, (sum, r) => sum + widthOf(r)) + gap * (row.length - 1) <=
        width;
    var count = 1;
    List<List<TrimChipRequest>> deal(int n) => [
      for (var row = 0; row < n; row++)
        [for (var i = row; i < band.length; i += n) band[i]],
    ];
    var rows = deal(count);
    while (count < band.length && !rows.every(fits)) {
      count++;
      rows = deal(count);
    }
    // The lane between the figure and the first row, where the leaders
    // run across to their chips.
    final bendY = above ? figureTop - gap : figureBottom + gap;
    var edge = above ? bendY - lane : bendY + lane;
    for (final row in rows) {
      final lefts = _spread(
        [for (final r in row) r.anchor.dx],
        [for (final r in row) widthOf(r)],
        width: width,
        gap: gap,
      );
      final height = row.fold(0.0, (h, r) => math.max(h, r.size.height));
      for (final (i, r) in row.indexed) {
        final top = above ? edge - r.size.height : edge;
        placed.add(
          TrimChipPlacement(
            elementId: r.elementId,
            anchor: r.anchor,
            rect: Rect.fromLTWH(lefts[i], top, widthOf(r), r.size.height),
            bend: Offset(r.anchor.dx, bendY),
          ),
        );
      }
      edge = above ? edge - height - gap : edge + height + gap;
    }
  }
  return TrimChipLayout(placed);
}

/// Lefts for chips of [widths] in order, each as near centred on its
/// [centres] as the others allow: pushed right past the one before it, then
/// back left from [width]'s end. A row wider than [width] starts at 0.
List<double> _spread(
  List<double> centres,
  List<double> widths, {
  required double width,
  required double gap,
}) {
  final n = centres.length;
  final lefts = <double>[
    for (var i = 0; i < n; i++)
      (centres[i] - widths[i] / 2).clamp(0.0, math.max(0.0, width - widths[i])),
  ];
  for (var i = 1; i < n; i++) {
    lefts[i] = math.max(lefts[i], lefts[i - 1] + widths[i - 1] + gap);
  }
  for (var i = n - 1; i >= 0; i--) {
    final limit = i == n - 1
        ? width - widths[i]
        : lefts[i + 1] - gap - widths[i];
    lefts[i] = math.max(0.0, math.min(lefts[i], limit));
  }
  return lefts;
}
