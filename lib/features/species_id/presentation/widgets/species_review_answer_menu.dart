import 'package:flutter/material.dart';

import 'package:submersion/l10n/l10n_extension.dart';

/// One answer a [SpeciesReviewAnswerMenu] offers, such as Yes to every
/// suggestion of a dive.
class ReviewAnswerAll {
  const ReviewAnswerAll({
    required this.key,
    required this.label,
    required this.onSelected,
  });

  /// The menu item's key.
  final Key key;
  final String label;
  final VoidCallback onSelected;
}

/// Answers many species at once (issue #5996): a dive's tags or
/// suggestions on its header, or every dive's in the app bar. A menu
/// rather than a row of text buttons beside each heading, which made the
/// page a wall of same-looking buttons; the answers here are the rare way,
/// each species' own Yes is the usual one. Answers with nothing left to
/// answer are left out, and with none the menu is not shown at all.
class SpeciesReviewAnswerMenu extends StatelessWidget {
  const SpeciesReviewAnswerMenu({super.key, required this.answers});

  final List<ReviewAnswerAll> answers;

  @override
  Widget build(BuildContext context) {
    if (answers.isEmpty) return const SizedBox.shrink();
    // Each item carries its own answer: the list can change while the menu
    // is open (a reload answers species meanwhile), and a place in the new
    // list would run another answer than the one chosen, or none.
    return PopupMenuButton<ReviewAnswerAll>(
      tooltip: context.l10n.speciesReview_answerAll,
      icon: const Icon(Icons.done_all),
      onSelected: (answer) => answer.onSelected(),
      itemBuilder: (context) => [
        for (final answer in answers)
          PopupMenuItem<ReviewAnswerAll>(
            key: answer.key,
            value: answer,
            child: Text(answer.label),
          ),
      ],
    );
  }
}
