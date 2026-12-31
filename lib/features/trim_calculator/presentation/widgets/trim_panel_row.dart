import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// A section heading in the Trim Calculator's panel (issue #5249): the
/// title, with a short reading at the end of its line.
class TrimPanelHeading extends StatelessWidget {
  const TrimPanelHeading({super.key, required this.title, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.s4),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.end,
        spacing: Spacing.s8,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          if (trailing case final text?)
            Text(text, style: theme.textTheme.labelLarge),
        ],
      ),
    );
  }
}

/// One piece in the panel (issue #5249): its name with what sits at the end
/// of its line, then its controls on a line that wraps. Tapping the name
/// line picks the piece; a picked row is washed in the secondary container.
class TrimPanelRow extends StatelessWidget {
  const TrimPanelRow({
    super.key,
    required this.name,
    required this.selected,
    required this.onTap,
    this.reading,
    this.readingColor,
    this.trailing = const [],
    this.controls = const [],
  });

  final String name;

  /// A short reading after the name ("Sinks 0.8 kg"). It takes at most
  /// half the line and wraps there, so large text never pushes the name
  /// off the row.
  final String? reading;
  final Color? readingColor;
  final bool selected;
  final VoidCallback onTap;

  /// At the end of the name's line: a weight field, a reading, remove.
  final List<Widget> trailing;

  /// Under the name, wrapping when the panel is narrow.
  final List<Widget> controls;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      // Only a picked row is washed; the rest show the panel through.
      type: selected ? MaterialType.canvas : MaterialType.transparency,
      color: selected ? scheme.secondaryContainer : null,
      borderRadius: BorderRadius.circular(Radii.r8),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Spacing.s8,
          vertical: Spacing.s8,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) =>
              _content(context, constraints.maxWidth),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, double width) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(Radii.r4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Spacing.s8),
                  child: Tooltip(
                    message: name,
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: selected
                            ? scheme.onSecondaryContainer
                            : scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (reading case final text?) ...[
              const SizedBox(width: Spacing.s8),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: width / 2),
                child: Text(
                  text,
                  textAlign: TextAlign.end,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: readingColor ?? scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            for (final w in trailing) ...[const SizedBox(width: Spacing.s8), w],
          ],
        ),
        if (controls.isNotEmpty) ...[
          const SizedBox(height: Spacing.s4),
          Wrap(
            spacing: Spacing.s16,
            runSpacing: Spacing.s8,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: controls,
          ),
        ],
      ],
    );
  }
}

/// A control with the name of what it sets above it.
class TrimLabelled extends StatelessWidget {
  const TrimLabelled({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: Spacing.s4),
        child,
      ],
    );
  }
}
