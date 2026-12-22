import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// The docked control card's laid-out size, and whether it held the pane's
/// own actions then (it gains them when the scene is ready).
typedef DockMeasure = ({Size size, bool withOwnActions});

/// Captions in the top-left corner of a pane's scene, laid out around the
/// control card docked in the top-right one: beside it, or below it on a pane
/// too narrow for both. The card paints over the scene, so anything under it
/// is hidden; until it is measured with the pane's own actions nothing is
/// shown, and no frame draws a caption underneath.
///
/// Place it directly in the scene's [Stack].
class DockAwareOverlay extends StatelessWidget {
  const DockAwareOverlay({super.key, required this.dock, required this.child});

  final ValueListenable<DockMeasure?> dock;
  final Widget child;

  /// Narrowest the overlay may get beside the card before it moves below the
  /// card instead.
  static const double _minWidth = 160;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: dock,
    builder: (context, dock, child) => Positioned(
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
                  child: child,
                );
              },
            ),
    ),
    child: child,
  );
}
