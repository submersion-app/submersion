import 'package:flutter/material.dart';

import 'package:submersion/features/training/domain/signal_catalogue.dart';
import 'package:submersion/features/training/presentation/widgets/equal_height_grid.dart';
import 'package:submersion/features/training/presentation/widgets/signal_card.dart';

/// The widest a signal card grows before the grid adds a column. Two cards
/// a row on any phone, four or more on a desktop window.
const double kSignalCardMaxWidth = 220;

/// One group's signals as rows of cards, each row as tall as its tallest
/// card.
class SignalGroupGrid extends StatelessWidget {
  const SignalGroupGrid({super.key, required this.entries});

  final List<SignalEntry> entries;

  @override
  Widget build(BuildContext context) => EqualHeightGrid(
    maxChildWidth: kSignalCardMaxWidth,
    children: [
      for (final e in entries)
        SignalCard(key: ValueKey('signal_card_${e.id}'), entry: e),
    ],
  );
}
