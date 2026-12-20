import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// How tall [SpeciesReviewProgress] is under the app bar's title: a line of
/// small text and the bar under it.
const double kReviewProgressHeight = 28;

/// How many species are answered of all on Species to review (issue
/// #5996), under the title so it stays in view while the list scrolls.
class SpeciesReviewProgress extends StatelessWidget
    implements PreferredSizeWidget {
  const SpeciesReviewProgress({
    super.key,
    required this.done,
    required this.total,
  });

  final int done;
  final int total;

  @override
  Size get preferredSize => const Size.fromHeight(kReviewProgressHeight);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = context.l10n.speciesReview_progress(done, total);
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Spacing.s16,
          0,
          Spacing.s16,
          Spacing.s6,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: Spacing.s4),
            LinearProgressIndicator(
              value: total == 0 ? 0 : done / total,
              borderRadius: BorderRadius.circular(Radii.pill),
            ),
          ],
        ),
      ),
    );
  }
}
