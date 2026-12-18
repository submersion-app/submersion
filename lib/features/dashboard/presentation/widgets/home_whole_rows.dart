import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';

/// A column of list rows in a [HomePanelFit.clip] panel that shows each
/// row whole or not at all. The panel clips what it cannot hold, which
/// used to cut a row through the middle; a two-line gear row cut between
/// its name and the line that tells it apart from same-named gear read
/// exactly like its namesake (issue #5622).
///
/// The first row the panel cannot hold, and every row after it, is left
/// out: not painted, not hit, not read by a screen reader and out of
/// keyboard focus. The column is as tall as the rows it shows, so a short
/// list lets the panel, and the grid row it sits in, close up around it.
///
/// Outside such a panel it is a plain column.
class HomeWholeRows extends StatefulWidget {
  final List<Widget> children;

  /// Space at the foot of each row that may fall past the panel's edge
  /// without cutting anything the diver reads: the bottom padding a row
  /// carries.
  final double slack;

  const HomeWholeRows({required this.children, this.slack = 0, super.key});

  @override
  State<HomeWholeRows> createState() => _HomeWholeRowsState();
}

class _HomeWholeRowsState extends State<HomeWholeRows> {
  /// How many rows the last layout showed. Layout cannot rebuild, so the
  /// rows it leaves out are taken out of focus and semantics on the next
  /// frame; until then they are already invisible and cannot be hit.
  int? _shown;

  void _onShown(int shown) {
    if (!mounted || shown == _shown) return;
    setState(() => _shown = shown);
  }

  @override
  Widget build(BuildContext context) {
    final room = HomePanel.bodyHeightOf(context);
    if (room == null || !room.isFinite) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: widget.children,
      );
    }
    final shown = _shown ?? widget.children.length;
    return _WholeRows(
      room: room,
      slack: widget.slack,
      onShown: _onShown,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          // The same wrappers on every row, so a row's element survives a
          // change in how many fit.
          ExcludeFocus(
            excluding: i >= shown,
            child: ExcludeSemantics(
              excluding: i >= shown,
              child: widget.children[i],
            ),
          ),
      ],
    );
  }
}

class _WholeRows extends MultiChildRenderObjectWidget {
  final double room;
  final double slack;
  final ValueChanged<int> onShown;

  const _WholeRows({
    required this.room,
    required this.slack,
    required this.onShown,
    required super.children,
  });

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderWholeRows(room: room, slack: slack, onShown: onShown);

  @override
  void updateRenderObject(BuildContext context, _RenderWholeRows render) {
    render
      ..room = room
      ..slack = slack
      ..onShown = onShown;
  }
}

class _WholeRowsParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderWholeRows extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _WholeRowsParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _WholeRowsParentData> {
  _RenderWholeRows({
    required double room,
    required double slack,
    required this.onShown,
  }) : _room = room,
       _slack = slack;

  double _room;
  set room(double value) {
    if (value == _room) return;
    _room = value;
    markNeedsLayout();
  }

  double _slack;
  set slack(double value) {
    if (value == _slack) return;
    _slack = value;
    markNeedsLayout();
  }

  ValueChanged<int> onShown;

  /// Rows laid out in view, from the first.
  int _shown = 0;
  int? _reported;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _WholeRowsParentData) {
      child.parentData = _WholeRowsParentData();
    }
  }

  /// The rows' heights under [constraints], measured with [measure], and
  /// how many of them fit the room whole.
  (int, double) _fit(
    BoxConstraints constraints,
    Size Function(RenderBox child, BoxConstraints rowConstraints) measure,
  ) {
    final rowConstraints = BoxConstraints.tightFor(width: constraints.maxWidth);
    var y = 0.0;
    var shown = 0;
    var full = false;
    var child = firstChild;
    while (child != null) {
      final height = measure(child, rowConstraints).height;
      // Half a pixel of tolerance for rounding in the text metrics.
      if (!full && y + height - _slack <= _room + 0.5) {
        shown++;
        y += height;
      } else {
        full = true;
      }
      child = childAfter(child);
    }
    return (shown, y);
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final (_, height) = _fit(
      constraints,
      (child, rows) => child.getDryLayout(rows),
    );
    return constraints.constrain(
      Size(constraints.maxWidth, math.min(height, _room)),
    );
  }

  @override
  void performLayout() {
    final (shown, height) = _fit(constraints, (child, rows) {
      child.layout(rows, parentUsesSize: true);
      return child.size;
    });
    _shown = shown;
    var y = 0.0;
    var index = 0;
    var child = firstChild;
    while (child != null) {
      final data = child.parentData! as _WholeRowsParentData;
      data.offset = Offset(0, y);
      if (index < shown) y += child.size.height;
      index++;
      child = childAfter(child);
    }
    size = constraints.constrain(
      Size(constraints.maxWidth, math.min(height, _room)),
    );
    if (_reported != shown) {
      _reported = shown;
      SchedulerBinding.instance.addPostFrameCallback((_) => onShown(shown));
    }
  }

  /// Calls [visit] on the rows in view only.
  void _visitShown(void Function(RenderBox child) visit) {
    var index = 0;
    var child = firstChild;
    while (child != null && index < _shown) {
      visit(child);
      index++;
      child = childAfter(child);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    _visitShown((child) {
      final data = child.parentData! as _WholeRowsParentData;
      context.paintChild(child, offset + data.offset);
    });
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    var hit = false;
    _visitShown((child) {
      if (hit) return;
      final data = child.parentData! as _WholeRowsParentData;
      hit = result.addWithPaintOffset(
        offset: data.offset,
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed),
      );
    });
    return hit;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) =>
      _visitShown(visitor);
}
