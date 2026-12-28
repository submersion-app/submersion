import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';

/// A dive center's affiliations as chips, each with the number its agency
/// gives the center (issue #5661). A label too long for one line wraps, so
/// the number at its end is always readable.
class DiveCenterAffiliationChips extends StatelessWidget {
  const DiveCenterAffiliationChips({super.key, required this.center});

  final DiveCenter center;

  static const _padding = EdgeInsets.all(Spacing.s8);
  static const _labelPadding = EdgeInsets.symmetric(horizontal: Spacing.s8);

  /// What a chip takes from its label's width: its padding and its border.
  static final double _chrome =
      _padding.horizontal + _labelPadding.horizontal + 2;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) => Wrap(
        spacing: Spacing.s8,
        runSpacing: Spacing.s8,
        children: [
          for (final affiliation in center.affiliations)
            Chip(
              padding: _padding,
              labelPadding: _labelPadding,
              // A chip takes its height from the label measured at the
              // chip's whole width, then lays it out narrower, so a label
              // could wrap onto a line the chip had no room for. Held under
              // both widths, it is laid out alike in both.
              label: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: math.max(0, constraints.maxWidth - _chrome),
                ),
                // A null maxLines would take the chip's one line, so the cap
                // is explicit, and above what a name and number need.
                child: Text(
                  center.affiliationLabel(affiliation),
                  softWrap: true,
                  maxLines: 20,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              backgroundColor: colors.secondaryContainer,
              labelStyle: TextStyle(color: colors.onSecondaryContainer),
            ),
        ],
      ),
    );
  }
}
