import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// The note that opens a Reference topic: how far what it shows can be
/// relied on, such as signals differing between agencies.
class ReferenceBriefingNote extends StatelessWidget {
  const ReferenceBriefingNote({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(Radii.r12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: Spacing.s12,
          children: [
            Icon(Icons.info_outline, color: scheme.onSecondaryContainer),
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSecondaryContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
