import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_header.dart';

/// One part of the Trim Calculator in a card with its title (issue #5028),
/// styled as the dive page's cards are: the section's icon and title, an
/// optional line of help under it, then its content.
class TrimSectionCard extends StatelessWidget {
  const TrimSectionCard({
    super.key,
    required this.icon,
    required this.title,
    required this.child,
    this.help = const [],
    this.trailing,
  });

  final IconData icon;
  final String title;

  /// Lines of help under the title, in the small muted style.
  final List<String> help;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            RecordCardHeader(
              title: title,
              leading: Icon(icon, color: theme.colorScheme.primary),
              trailing: trailing,
            ),
            for (final line in help) ...[
              const SizedBox(height: Spacing.s4),
              Text(line, style: small),
            ],
            const SizedBox(height: Spacing.s12),
            child,
          ],
        ),
      ),
    );
  }
}

/// The Trim Calculator's widest content: wide windows use the room for the
/// two views side by side and the results beside the controls, up to a
/// width that keeps lines readable.
const double kTrimCalculatorMaxContentWidth = 1200;

/// A start's page of cards (issue #5028), scrolling, centred and no wider
/// than [kTrimCalculatorMaxContentWidth]; it clears the keyboard while a
/// field is typed in.
class TrimStartScroll extends StatelessWidget {
  const TrimStartScroll({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.only(
      top: Spacing.s8,
      bottom: MediaQuery.viewInsetsOf(context).bottom + Spacing.s16,
    ),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: kTrimCalculatorMaxContentWidth,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
}
