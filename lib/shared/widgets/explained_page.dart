import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/theme/spacing.dart';

/// Shown in place of a screen that cannot be used here: what it is called,
/// one paragraph saying why, and a way back.
class ExplainedPage extends StatelessWidget {
  const ExplainedPage({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(Spacing.s24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 48, color: theme.colorScheme.primary),
                  const SizedBox(height: Spacing.s16),
                  Text(
                    title,
                    style: theme.textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: Spacing.s8),
                  Text(
                    body,
                    style: theme.textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: Spacing.s24),
                  FilledButton.icon(
                    icon: const Icon(Icons.arrow_back),
                    label: Text(
                      MaterialLocalizations.of(context).backButtonTooltip,
                    ),
                    onPressed: () {
                      // The nearest navigator first: the page may sit in the
                      // desktop settings pane.
                      final navigator = Navigator.of(context);
                      navigator.canPop()
                          ? navigator.pop()
                          : context.go('/dashboard');
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
