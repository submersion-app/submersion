import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// [children] as rows of equal-width cells. Every cell in a row takes the
/// tallest one's height, so a long translation or a large text size grows the
/// row rather than clipping a cell. Shared by the Reference tab's topics.
class EqualHeightGrid extends StatelessWidget {
  const EqualHeightGrid({
    super.key,
    required this.children,
    this.maxChildWidth = 220,
  });

  final List<Widget> children;

  /// The widest a cell grows before the grid adds a column. With the default,
  /// two cells a row on any phone and four or more on a desktop window.
  final double maxChildWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // Enough columns that no cell is wider than the maximum, and never
      // fewer than two.
      final columns = math.max(
        2,
        (constraints.maxWidth / maxChildWidth).ceil(),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Spacing.s12,
        children: [
          for (var start = 0; start < children.length; start += columns)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Spacing.s12,
                children: [
                  for (var i = start; i < start + columns; i++)
                    Expanded(
                      // An empty slot keeps the last row's cells the same
                      // width as the rows above.
                      child: i < children.length
                          ? children[i]
                          : const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
        ],
      );
    },
  );
}
