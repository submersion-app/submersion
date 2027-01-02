import 'package:flutter/material.dart';
import 'package:submersion/core/theme/spacing.dart';

/// The answer of a fill calculator: a title, its figures, and what belongs
/// to them.
class FillResultCard extends StatelessWidget {
  const FillResultCard({
    super.key,
    required this.title,
    this.rows = const [],
    this.children = const [],
  });

  final String title;

  /// Label and value. A label wraps; a value never does.
  final List<(String, String)> rows;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onPrimaryContainer;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
            const SizedBox(height: Spacing.s8),
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Spacing.s4),
                child: MergeSemantics(
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          style: textTheme.bodyMedium?.copyWith(color: color),
                        ),
                      ),
                      const SizedBox(width: Spacing.s12),
                      Text(
                        value,
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ...children,
          ],
        ),
      ),
    );
  }
}
