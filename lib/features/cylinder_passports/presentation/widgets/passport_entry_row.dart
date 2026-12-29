import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// From this width the row has room for its button beside its text.
/// Narrower is narrower than a phone's card: the gear page's side rail at
/// its narrowest (issue #6209).
const double kPassportEntryButtonBesideMinWidth = 300;

/// What a passport's card on the gear page shows: its code or icon
/// ([leading]), a title over one line about the passport, and the button
/// that opens it.
///
/// The button sits beside the text where the three fit on one line. Where
/// they do not it goes under the text, which then has the whole row beside
/// [leading]: a button that stayed put left the title a few pixels and
/// broke it a word, or a letter, to a line.
class PassportEntryRow extends StatelessWidget {
  const PassportEntryRow({
    super.key,
    required this.leading,
    required this.title,
    required this.openLabel,
    required this.onOpen,
    this.subtitle,
  });

  final Widget leading;
  final String title;

  /// The line under the title, or null for none.
  final String? subtitle;
  final String openLabel;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final beside = constraints.maxWidth >= kPassportEntryButtonBesideMinWidth;
      final open = TextButton(onPressed: onOpen, child: Text(openLabel));
      return Row(
        children: [
          leading,
          const SizedBox(width: Spacing.s16),
          Expanded(
            child: Column(
              // As tall as its lines, wherever the row is put.
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                if (subtitle case final line?) Text(line),
                if (!beside)
                  Align(alignment: AlignmentDirectional.centerEnd, child: open),
              ],
            ),
          ),
          if (beside) open,
        ],
      );
    },
  );
}
