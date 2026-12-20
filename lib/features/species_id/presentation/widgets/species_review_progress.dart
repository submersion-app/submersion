import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// How thick the progress bar is: [LinearProgressIndicator]'s own height.
const double _kBarHeight = 4;

/// How many species are answered of all on Species to review (issue
/// #5996), under the title so it stays in view while the list scrolls.
class SpeciesReviewProgress extends StatelessWidget
    implements PreferredSizeWidget {
  const SpeciesReviewProgress({
    super.key,
    required this.done,
    required this.total,
    required this.height,
  });

  final int done;
  final int total;

  /// How tall it is: [heightFor] the screen it is shown on.
  final double height;

  /// The height its line of text and bar need at the text size in force.
  /// An app bar gives its bottom what it asks for and squeezes the title
  /// row by the rest, so a fixed height clipped the title with large text.
  static double heightFor(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall;
    final painter = TextPainter(
      text: TextSpan(text: 'Ag', style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final line = painter.height;
    painter.dispose();
    return line + Spacing.s4 + _kBarHeight + Spacing.s6;
  }

  @override
  Size get preferredSize => Size.fromHeight(height);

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
