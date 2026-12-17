import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// One row of Home's grid: its panels side by side, each taking its share of
/// the width left after the gaps by [flexes], all of them the same height.
///
/// The row is as tall as its tallest panel's content and never taller than
/// [maxHeight] (issue #5818). A panel that fills whatever height it is given
/// (a chart, the map) holds the row at [maxHeight]; a row of lists with few
/// items closes up under them instead of leaving a blank band at the bottom.
///
/// The panels are laid out, not measured through their intrinsic sizes:
/// charts and lists built by a [LayoutBuilder] cannot report those.
class HomePanelRow extends MultiChildRenderObjectWidget {
  final List<int> flexes;
  final double gap;
  final double maxHeight;

  const HomePanelRow({
    required this.flexes,
    required this.gap,
    required this.maxHeight,
    required super.children,
    super.key,
  });

  @override
  RenderObject createRenderObject(BuildContext context) => RenderHomePanelRow(
    flexes: flexes,
    gap: gap,
    maxHeight: maxHeight,
    textDirection: Directionality.of(context),
  );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderHomePanelRow renderObject,
  ) {
    renderObject
      ..flexes = flexes
      ..gap = gap
      ..maxHeight = maxHeight
      ..textDirection = Directionality.of(context);
  }
}

class _PanelRowParentData extends ContainerBoxParentData<RenderBox> {}

/// The render object behind [HomePanelRow].
class RenderHomePanelRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _PanelRowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _PanelRowParentData> {
  RenderHomePanelRow({
    required List<int> flexes,
    required double gap,
    required double maxHeight,
    required TextDirection textDirection,
  }) : _flexes = flexes,
       _gap = gap,
       _maxHeight = maxHeight,
       _textDirection = textDirection;

  List<int> _flexes;
  set flexes(List<int> value) {
    if (listEquals(_flexes, value)) return;
    _flexes = value;
    markNeedsLayout();
  }

  double _gap;
  set gap(double value) {
    if (_gap == value) return;
    _gap = value;
    markNeedsLayout();
  }

  double _maxHeight;
  set maxHeight(double value) {
    if (_maxHeight == value) return;
    _maxHeight = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (_textDirection == value) return;
    _textDirection = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _PanelRowParentData) {
      child.parentData = _PanelRowParentData();
    }
  }

  List<double> _widths(double total) {
    final count = childCount;
    final free = math.max(0.0, total - _gap * math.max(0, count - 1));
    final sum = _flexes.fold<int>(0, (a, b) => a + b);
    return [
      for (var i = 0; i < count; i++)
        sum <= 0 ? free / count : free * _flexes[i] / sum,
    ];
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final cap = constraints.constrainHeight(_maxHeight);
    assert(
      _flexes.length == childCount,
      'HomePanelRow needs one flex per panel',
    );
    final widths = _widths(width);

    // First pass: each panel at its own height, up to the cap.
    var height = 0.0;
    var child = firstChild;
    var i = 0;
    while (child != null) {
      child.layout(
        BoxConstraints(
          minWidth: widths[i],
          maxWidth: widths[i],
          maxHeight: cap,
        ),
        parentUsesSize: true,
      );
      height = math.max(height, child.size.height);
      child = childAfter(child);
      i++;
    }

    // Second pass: the shorter panels stretched to the row, so they line up.
    // A panel already that tall keeps its first layout: its loose
    // constraints leave it reporting a change of size to this row, where a
    // tight layout would make it a relayout boundary and the row would
    // never hear that its content had changed. A shorter one is laid out
    // tight only when the row sits at its cap, where it cannot grow anyway,
    // and the panel holding it there is not tight.
    var x = 0.0;
    child = firstChild;
    i = 0;
    while (child != null) {
      if (child.size.height != height) {
        child.layout(
          BoxConstraints(
            minWidth: widths[i],
            maxWidth: widths[i],
            minHeight: height,
            maxHeight: cap,
          ),
          parentUsesSize: true,
        );
        assert(
          child.size.height == height,
          'a panel came back taller than its row',
        );
      }
      final parentData = child.parentData! as _PanelRowParentData;
      parentData.offset = Offset(
        _textDirection == TextDirection.rtl ? width - x - widths[i] : x,
        0,
      );
      x += widths[i] + _gap;
      child = childAfter(child);
      i++;
    }
    size = constraints.constrain(Size(width, height));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
