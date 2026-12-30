import 'dart:math' as math;

import 'package:flutter/material.dart';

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

/// The dive page's cursor readout while there is no room for it above the
/// chart (issue #6322): the readout as a card beside the cursor, moved, and
/// if need be shrunk, to stay within the part of the chart that is on screen.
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
      // computeTooltipCardSize keeps its margin clear of the hard limit; the
      // room here has its margins taken off already.
      final hardMaxHeight = room.height + tooltipCeilingMargin;
      final size = computeTooltipCardSize(
        rowCount: rows.length,
        maxWidth: room.width,
        shortSideForCap: room.height,
        hardMaxHeight: hardMaxHeight,
      );
      final beside = computeTooltipBoxPosition(
        cursorLocal: cursorLocal,
        boxSize: size,
        plotRect: room,
      );
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: beside.left,
            top: cursorLocal.dy.clamp(
              room.top,
              math.max(room.top, room.bottom - size.height),
            ),
            child: TooltipCard(
              rows: rows,
              maxWidth: room.width,
              shortSideForCap: room.height,
              hardMaxHeight: hardMaxHeight,
              highlightedMetric: highlightedMetric,
            ),
          ),
        ],
      );
    },
  );

  /// How far above the chart the card may reach where nothing clips it.
  static const double _reachAbove = 4000;
}
