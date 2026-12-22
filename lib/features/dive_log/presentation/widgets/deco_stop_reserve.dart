import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'package:submersion/core/deco/entities/deco_status.dart';

/// The different stop lists a dive shows, each once, in the order they
/// first appear: what the Deco Status card might show as the cursor moves.
///
/// Kept per [statuses] list, which an analysis never changes: the card
/// rebuilds on every cursor move, and a long dive has thousands of moments
/// but few different lists.
List<List<DecoStop>> distinctDecoStopLists(List<DecoStatus> statuses) =>
    _distinct[statuses] ??= _scanDistinct(statuses);

final _distinct = Expando<List<List<DecoStop>>>('distinctDecoStopLists');

List<List<DecoStop>> _scanDistinct(List<DecoStatus> statuses) {
  final seen = <String>{};
  final lists = <List<DecoStop>>[];
  for (final status in statuses) {
    final stops = status.decoStops;
    if (stops.isEmpty) continue;
    final key = [
      for (final stop in stops) '${stop.durationFormatted}@${stop.depthMeters}',
    ].join('|');
    if (seen.add(key)) lists.add(stops);
  }
  return List.unmodifiable(lists);
}

/// How tall a [Wrap] of children of [sizes] lays out in lines no wider than
/// [maxWidth], [spacing] apart along a line and [runSpacing] between lines,
/// as [Wrap] lays them: a child starts a new line when it would overrun the
/// width, a line always takes at least one child, and a line is as tall as
/// its tallest child.
///
/// What the Deco Status card reserves comes from this, because a chip never
/// splits: a list of fewer, wider chips can need more lines than a longer
/// list of narrow ones, so neither the count nor the characters say which
/// list is tallest.
double wrapHeight(
  List<Size> sizes, {
  required double maxWidth,
  double spacing = 0,
  double runSpacing = 0,
}) {
  var height = 0.0;
  var lines = 0;
  var lineWidth = 0.0;
  var lineHeight = 0.0;
  for (final size in sizes) {
    if (lines == 0 ||
        lineWidth + spacing + size.width > maxWidth + _tolerance) {
      if (lines > 0) height += lineHeight + runSpacing;
      lines++;
      lineWidth = size.width;
      lineHeight = size.height;
    } else {
      lineWidth += spacing + size.width;
      lineHeight = math.max(lineHeight, size.height);
    }
  }
  return lines == 0 ? 0 : height + lineHeight;
}

/// Slack for rounding in measured widths, as [Wrap] allows.
const double _tolerance = 1e-10;

/// Lays [child] out at least [minHeightFor] its width tall, at the top.
///
/// Unlike a [LayoutBuilder], it answers intrinsic size queries, which an
/// [IntrinsicHeight] row of cards asks of everything in them.
class ReservedHeight extends SingleChildRenderObjectWidget {
  const ReservedHeight({
    super.key,
    required this.minHeightFor,
    required super.child,
  });

  /// The least height for a given width: the tallest the child gets at that
  /// width over the moments it can show.
  final double Function(double width) minHeightFor;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderReservedHeight(minHeightFor);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) {
    (renderObject as _RenderReservedHeight).minHeightFor = minHeightFor;
  }
}

class _RenderReservedHeight extends RenderProxyBox {
  _RenderReservedHeight(this._minHeightFor);

  double Function(double width) _minHeightFor;
  set minHeightFor(double Function(double width) value) {
    if (identical(value, _minHeightFor)) return;
    _minHeightFor = value;
    markNeedsLayout();
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      math.max(super.computeMinIntrinsicHeight(width), _minHeightFor(width));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      math.max(super.computeMaxIntrinsicHeight(width), _minHeightFor(width));

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      _sized(constraints, child?.getDryLayout(constraints.loosen()));

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = _sized(constraints, null);
      return;
    }
    child.layout(constraints.loosen(), parentUsesSize: true);
    size = _sized(constraints, child.size);
  }

  Size _sized(BoxConstraints constraints, Size? childSize) {
    final width = childSize?.width ?? 0;
    final reserved = constraints.hasBoundedWidth
        ? _minHeightFor(constraints.maxWidth)
        : 0.0;
    return constraints.constrain(
      Size(width, math.max(childSize?.height ?? 0, reserved)),
    );
  }
}
