import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/chart_tooltip_colors.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart.dart'
    show TooltipRow;
import 'package:submersion/features/dive_log/presentation/widgets/profile_cursor_tooltip.dart';

/// The part of [box] and of the room around it that is on screen, in [box]'s
/// own coordinates: every clip above it, a scroll view's among them. A bound
/// nothing clips is infinite.
Rect visibleBoundsOf(RenderBox box) {
  var visible = Rect.largest;
  RenderObject child = box;
  for (
    var parent = child.parent;
    parent != null;
    child = parent, parent = parent.parent
  ) {
    final clip = parent.describeApproximatePaintClip(child);
    if (clip == null) continue;
    final toParent = box.getTransformTo(parent);
    if (toParent.invert() == 0) continue;
    visible = visible.intersect(MatrixUtils.transformRect(toParent, clip));
  }
  return visible;
}

/// Between the cursor and the card: less than the fullscreen chart's
/// [tooltipCursorGap], which would leave the card no room beside the cursor on
/// a phone.
const double _cursorGap = 16;

/// The dive page's cursor readout while there is no room for it above the
/// chart (issue #6322): the readout as a card beside the cursor, moved, and
/// if need be shrunk, to stay within the part of the chart that is on screen.
///
/// The card is as wide as its longest row, unlike [TooltipCard], so it leaves
/// as much of the curves free as it can.
class VisibleCursorTooltip extends StatelessWidget {
  const VisibleCursorTooltip({
    super.key,
    required this.rows,
    required this.cursorLocal,
    required this.insets,
    required this.visible,
    this.highlightedMetric,
  });

  /// Rows to render, from the chart's one tooltip row builder.
  final List<TooltipRow> rows;

  /// The cursor's position in the chart's coordinates.
  final Offset cursorLocal;

  /// Reserved axis gutters around the plot.
  final ({double left, double top, double right, double bottom}) insets;

  /// What of the chart's surroundings is on screen ([visibleBoundsOf]).
  final Rect visible;

  /// The metric whose row reads bold.
  final Object? highlightedMetric;

  /// How far above the chart the card may reach where nothing clips it.
  static const double _reachAbove = 4000;

  /// How far the text may shrink so that the card fits beside the cursor
  /// rather than over it.
  static const double _besideMinScale = 10 / tooltipBaseFontSize;

  static const double _bulletSize = 8;
  static const double _bulletMargin = 6;
  static const double _rowVerticalPadding = 1;
  static const double _labelGap = 12;

  static const _rowStyle = TextStyle(
    fontFamily: 'RobotoMono',
    fontSize: tooltipBaseFontSize,
    color: ChartTooltipColors.text,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  TextStyle _styleOf(TooltipRow row) =>
      row.metric != null && row.metric == highlightedMetric
      ? _rowStyle.copyWith(fontWeight: FontWeight.bold)
      : _rowStyle;

  /// The most a readable card may shrink: the text goes down to
  /// [tooltipMinFontSize] and no further.
  static double _minScale(BuildContext context) => math.min(
    1,
    tooltipMinFontSize /
        MediaQuery.textScalerOf(context).scale(tooltipBaseFontSize),
  );

  /// The most rows that stay readable in [height]: the text shrinks down to
  /// [tooltipMinFontSize] and no further.
  int _readableRows(BuildContext context, double height) {
    final painter = TextPainter(
      text: TextSpan(
        text: 'Ag0',
        style: DefaultTextStyle.of(context).style.merge(_rowStyle),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final rowHeight =
        math.max(painter.height, _bulletSize) + 2 * _rowVerticalPadding;
    painter.dispose();
    return math.max(
      1,
      ((height / _minScale(context) - 2 * tooltipContentPadding) / rowHeight)
          .floor(),
    );
  }

  /// The card's width before any shrinking.
  double _naturalWidth(BuildContext context, List<TooltipRow> rows) {
    final base = DefaultTextStyle.of(context).style;
    double widthOf(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: base.merge(style)),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    var widest = 0.0;
    for (final row in rows) {
      final style = _styleOf(row);
      widest = math.max(
        widest,
        widthOf(row.label, style) + widthOf(row.value, style),
      );
    }
    return widest +
        _bulletSize +
        _bulletMargin +
        _labelGap +
        2 * tooltipContentPadding;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final chart = Offset.zero & constraints.biggest;
      // Up into whatever is above the chart, which it is drawn over, but not
      // below it, where the next card would be drawn over the readout.
      final top = math.max(visible.top, -_reachAbove);
      final bottom = math.min(chart.bottom, visible.bottom);
      final room = Rect.fromLTRB(
        chart.left + insets.left,
        top + tooltipCeilingMargin,
        chart.right - insets.right,
        bottom - tooltipTopMargin,
      );
      if (rows.isEmpty || room.width <= 0 || room.height <= 0) {
        return const SizedBox.shrink();
      }
      // With too little of the chart on screen for all of them, the first
      // rows stay readable and an ellipsis stands for the rest.
      final readable = _readableRows(context, room.height);
      final cut = rows.length > readable;
      final shown = cut ? rows.sublist(0, math.max(1, readable - 1)) : rows;
      final widerSide =
          math.max(cursorLocal.dx - room.left, room.right - cursorLocal.dx) -
          _cursorGap;
      final fitsBeside =
          widerSide >= _naturalWidth(context, shown) * _besideMinScale;
      final maxWidth = fitsBeside ? widerSide : room.width;
      return CustomSingleChildLayout(
        delegate: _BesideCursor(
          cursor: cursorLocal,
          room: room,
          maxWidth: maxWidth,
        ),
        child: _card(
          shown,
          ellipsis: cut && readable > 1,
          maxRowWidth: math.max(
            0,
            maxWidth / _minScale(context) - 2 * tooltipContentPadding,
          ),
        ),
      );
    },
  );

  /// The card with [rows], none wider than [maxRowWidth] before shrinking: one
  /// long label is shortened rather than taking every row below the readable
  /// size.
  Widget _card(
    List<TooltipRow> rows, {
    required bool ellipsis,
    required double maxRowWidth,
  }) => DecoratedBox(
    key: const Key('visible_cursor_tooltip_card'),
    decoration: BoxDecoration(
      color: ChartTooltipColors.background,
      border: Border.all(color: ChartTooltipColors.outline),
      borderRadius: BorderRadius.circular(6),
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Padding(
        padding: const EdgeInsets.all(tooltipContentPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: _rowVerticalPadding,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxRowWidth),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TooltipBullet(
                        color: row.bulletColor,
                        diamond: row.diamondBullet,
                        size: _bulletSize,
                        margin: _bulletMargin,
                      ),
                      Flexible(
                        child: Text(
                          row.label,
                          style: _styleOf(row),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: _labelGap),
                      // The value has first call on the room, short of
                      // pushing the label out altogether.
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: maxRowWidth * 0.7,
                        ),
                        child: Text(
                          row.value,
                          style: _styleOf(row),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (ellipsis) const Text('\u2026', style: _rowStyle),
          ],
        ),
      ),
    ),
  );
}

/// Puts the card right of the cursor, else left of it, else at the end of
/// [room] farther from it; its top at the cursor while it fits there.
class _BesideCursor extends SingleChildLayoutDelegate {
  const _BesideCursor({
    required this.cursor,
    required this.room,
    required this.maxWidth,
  });

  final Offset cursor;
  final Rect room;
  final double maxWidth;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: maxWidth, maxHeight: room.height);

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final right = cursor.dx + _cursorGap;
    final left = cursor.dx - _cursorGap - childSize.width;
    final x = right + childSize.width <= room.right
        ? right
        : left >= room.left
        ? left
        : cursor.dx > room.center.dx
        ? room.left
        : room.right - childSize.width;
    final lowest = math.max(room.top, room.bottom - childSize.height);
    return Offset(x, cursor.dy.clamp(room.top, lowest));
  }

  @override
  bool shouldRelayout(_BesideCursor old) =>
      cursor != old.cursor || room != old.room || maxWidth != old.maxWidth;
}
