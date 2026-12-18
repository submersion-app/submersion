import 'package:flutter/widgets.dart';

import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';

/// A column of list rows in a [HomePanelFit.clip] panel that shows each
/// row whole or not at all. The panel clips what it cannot hold, which
/// used to cut a row through the middle; a two-line gear row cut between
/// its name and the line that tells it apart from same-named gear read
/// exactly like its namesake (issue #5622). The first row the panel cannot
/// hold, and every row after it, is laid out below the panel's edge, where
/// the panel clips it away whole.
///
/// Outside such a panel it is a plain column.
class HomeWholeRows extends StatelessWidget {
  final List<Widget> children;

  /// Space at the foot of each row that may fall past the panel's edge
  /// without cutting anything the diver reads: the bottom padding a row
  /// carries.
  final double slack;

  const HomeWholeRows({required this.children, this.slack = 0, super.key});

  @override
  Widget build(BuildContext context) {
    final height = HomePanel.bodyHeightOf(context);
    if (height == null || !height.isFinite) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
    }
    return CustomMultiChildLayout(
      delegate: _WholeRowsDelegate(
        count: children.length,
        height: height,
        slack: slack,
      ),
      children: [
        for (var i = 0; i < children.length; i++)
          LayoutId(id: i, child: children[i]),
      ],
    );
  }
}

class _WholeRowsDelegate extends MultiChildLayoutDelegate {
  final int count;
  final double height;
  final double slack;

  _WholeRowsDelegate({
    required this.count,
    required this.height,
    required this.slack,
  });

  @override
  Size getSize(BoxConstraints constraints) =>
      Size(constraints.maxWidth, height);

  @override
  void performLayout(Size size) {
    var y = 0.0;
    var hidden = false;
    for (var i = 0; i < count; i++) {
      final row = layoutChild(i, BoxConstraints.tightFor(width: size.width));
      // Half a pixel of tolerance for rounding in the text metrics.
      if (!hidden && y + row.height - slack > size.height + 0.5) {
        hidden = true;
      }
      positionChild(i, Offset(0, hidden ? size.height : y));
      y += row.height;
    }
  }

  @override
  bool shouldRelayout(_WholeRowsDelegate old) =>
      old.count != count || old.height != height || old.slack != slack;
}
