import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_answer_menu.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A dive's heading on the whole-log Species to review (issue #5996): its
/// name, how many of its species are answered, and the menu that answers
/// the rest at once. Its cards follow it, so which dive a card is on, and
/// which dive a menu answers, is never in doubt.
class SpeciesReviewDiveHeader extends StatelessWidget {
  const SpeciesReviewDiveHeader({
    super.key,
    required this.title,
    required this.done,
    required this.total,
    required this.answers,
  });

  final String title;
  final int done;
  final int total;
  final List<ReviewAnswerAll> answers;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        Spacing.s4,
        Spacing.s20,
        0,
        Spacing.s8,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // A heading to move by, so a screen reader can go dive by
                // dive and knows which dive the cards after it are on.
                Semantics(
                  container: true,
                  header: true,
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
                Text(
                  context.l10n.speciesReview_progress(done, total),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          SpeciesReviewAnswerMenu(answers: answers),
        ],
      ),
    );
  }
}
