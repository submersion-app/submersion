import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/shared/widgets/detail_row/detail_row_group.dart';

/// From these widths the groups sit two and three across.
const double kDetailGroupTwoColumnMinWidth = 540;
const double kDetailGroupThreeColumnMinWidth = 840;

/// A named run of a card's detail rows: "About", "Specification".
class DetailGroup {
  const DetailGroup({required this.title, required this.rows});

  final String title;

  /// The group's rows, in order. A caller leaves out a group with none.
  final List<Widget> rows;
}

/// A card's detail rows in named [groups] (issue #6209): side by side where
/// the card is wide enough, stacked where it is not.
///
/// As many columns as the width allows and there are groups to fill, of
/// equal width. Groups are dealt to the columns in turn, so three groups in
/// two columns put the first and third in one and the second in the other.
/// A heading is drawn only with two or more groups: one group reads as the
/// card's own rows.
///
/// Stacked, every row shares one label column, as a card with one list
/// has. Side by side, each column has its own, so a long label in one
/// group does not push another group's values out. The label columns are
/// made here, inside the width check, because a `DetailRowGroup` must not
/// sit above the builder that lays its rows out.
class DetailGroupColumns extends StatelessWidget {
  const DetailGroupColumns({super.key, required this.groups});

  final List<DetailGroup> groups;

  static int _columnsFor(double width) => switch (width) {
    >= kDetailGroupThreeColumnMinWidth => 3,
    >= kDetailGroupTwoColumnMinWidth => 2,
    _ => 1,
  };

  @override
  Widget build(BuildContext context) {
    if (groups.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = math.min(
          _columnsFor(constraints.maxWidth),
          groups.length,
        );
        if (columns == 1) {
          return DetailRowGroup(child: _column(context, groups));
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var c = 0; c < columns; c++) ...[
              if (c > 0) const SizedBox(width: Spacing.s24),
              Expanded(
                child: DetailRowGroup(
                  child: _column(context, [
                    for (var i = c; i < groups.length; i += columns) groups[i],
                  ]),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _column(BuildContext context, List<DetailGroup> shown) {
    final theme = Theme.of(context);
    final headed = groups.length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, group) in shown.indexed) ...[
          if (headed) ...[
            if (i > 0) const SizedBox(height: Spacing.s12),
            Text(
              group.title,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: Spacing.s4),
          ],
          ...group.rows,
        ],
      ],
    );
  }
}
