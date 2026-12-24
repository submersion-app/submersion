import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// The docked control card's laid-out size, and whether it held the pane's
/// own actions then; null until it has been measured.
typedef SiteTerrainDockSize = ({Size size, bool withOwnActions});

/// The captions at the top left of a site's terrain, for a [Stack] that the
/// pane's docked card is painted over.
///
/// One column, so a caption that wraps on a narrow pane pushes the others
/// down rather than running into them. It sits beside the docked card, or
/// below it on a pane too narrow for both, and is hidden until the card is
/// measured with the pane's own actions, so no frame draws it underneath.
class SiteTerrainOverlayColumn extends StatelessWidget {
  const SiteTerrainOverlayColumn({
    super.key,
    required this.dock,
    required this.children,
  });

  final ValueListenable<SiteTerrainDockSize?> dock;
  final List<Widget> children;

  /// Narrowest the column may get beside the docked card before it moves
  /// below the card instead.
  static const double _minWidth = 160;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: dock,
      builder: (context, dock, column) => Positioned(
        top: Spacing.s8,
        left: Spacing.s8,
        right: Spacing.s8,
        child: dock == null || !dock.withOwnActions
            ? const SizedBox.shrink()
            : LayoutBuilder(
                builder: (context, constraints) {
                  final dockWidth = dock.size.width + Spacing.s8;
                  final beside = constraints.maxWidth - dockWidth >= _minWidth;
                  return Padding(
                    padding: beside
                        ? EdgeInsets.only(right: dockWidth)
                        : EdgeInsets.only(top: dock.size.height + Spacing.s8),
                    child: column,
                  );
                },
              ),
      ),
      // Lined up on the physical left, as the docked card and the zoom
      // column are fixed to the physical right; only the alignment, not the
      // text inside.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        textDirection: TextDirection.ltr,
        children: children,
      ),
    );
  }
}
