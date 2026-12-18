import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/training/domain/signal_catalogue.dart';
import 'package:submersion/features/training/presentation/signal_strings.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One signal of the hand signals reference (#5864): its illustration, then its
/// name, how to make it and what it means. A screen reader hears the three
/// lines as one item; the picture adds nothing to them, so it is skipped.
class SignalCard extends StatelessWidget {
  const SignalCard({super.key, required this.entry});

  final SignalEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = signalText(context.l10n, entry);
    return MergeSemantics(
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Square, as every illustration is, and kept while it loads or
            // if it fails, so the text below never jumps.
            AspectRatio(
              aspectRatio: 1,
              child: ExcludeSemantics(
                child: Image.asset(
                  entry.assetPath,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      ColoredBox(color: scheme.surfaceContainerHighest),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(Spacing.s12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(text.name, style: theme.textTheme.titleSmall),
                  const SizedBox(height: Spacing.s4),
                  Text(text.how, style: theme.textTheme.bodySmall),
                  const SizedBox(height: Spacing.s4),
                  Text(
                    text.means,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
