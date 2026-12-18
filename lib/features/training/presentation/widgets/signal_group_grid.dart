import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/training/domain/signal_catalogue.dart';
import 'package:submersion/features/training/presentation/widgets/signal_card.dart';

/// The widest a signal card grows before the grid adds a column. Two cards
/// a row on any phone, four or more on a desktop window.
const double kSignalCardMaxWidth = 220;

/// One group's signals as rows of cards. Every card in a row takes the
/// tallest one's height, so a long translation or a large text size grows
/// the row rather than clipping a card.
class SignalGroupGrid extends StatelessWidget {
  const SignalGroupGrid({super.key, required this.entries});

  final List<SignalEntry> entries;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // Enough columns that no card is wider than the maximum, and never
      // fewer than two.
      final columns = math.max(
        2,
        (constraints.maxWidth / kSignalCardMaxWidth).ceil(),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Spacing.s12,
        children: [
          for (var start = 0; start < entries.length; start += columns)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Spacing.s12,
                children: [
                  for (var i = start; i < start + columns; i++)
                    Expanded(
                      // An empty slot keeps the last row's cards the same
                      // width as the rows above.
                      child: i < entries.length
                          ? SignalCard(
                              key: ValueKey('signal_card_${entries[i].id}'),
                              entry: entries[i],
                            )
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
