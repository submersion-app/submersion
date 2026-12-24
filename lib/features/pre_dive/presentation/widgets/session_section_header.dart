import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A run section's title with how many of its steps are resolved. A finished
/// section is quieter and carries a check, so the eye goes to what is left.
class SessionSectionHeader extends StatelessWidget {
  const SessionSectionHeader({
    super.key,
    required this.title,
    required this.resolved,
    required this.total,
  });

  final String title;
  final int resolved;
  final int total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    final finished = resolved == total;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s16,
        Spacing.s16,
        Spacing.s4,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                color: finished ? quiet : theme.colorScheme.primary,
              ),
            ),
          ),
          const SizedBox(width: Spacing.s8),
          if (finished) ...[
            Icon(Icons.check, size: 16, color: quiet),
            const SizedBox(width: Spacing.s4),
          ],
          Text(
            context.l10n.preDive_runner_sectionCount(resolved, total),
            style: theme.textTheme.bodySmall?.copyWith(color: quiet),
          ),
        ],
      ),
    );
  }
}
