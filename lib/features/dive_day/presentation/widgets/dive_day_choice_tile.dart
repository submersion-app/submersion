import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// The least height of a debrief answer tile (issue #6052): twice the
/// platform's minimum touch size, for wet or gloved hands.
const double kDiveDayTileMinHeight = 96;

/// One answer of a debrief question. Selected is a container fill and a
/// check, so it reads without colour.
class DiveDayChoiceTile extends StatelessWidget {
  const DiveDayChoiceTile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.caption,
  });

  final String label;

  /// What the answer stands for, such as a band's distances.
  final String? caption;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = selected
        ? scheme.onSecondaryContainer
        : scheme.onSurface;
    final caption = this.caption;
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(Radii.r16)),
    );
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? scheme.secondaryContainer
            : scheme.surfaceContainerHigh,
        shape: shape.copyWith(
          side: BorderSide(
            color: selected ? scheme.secondary : scheme.outlineVariant,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kDiveDayTileMinHeight),
            child: Padding(
              padding: const EdgeInsets.all(Spacing.s12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: foreground,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (caption != null) ...[
                          const SizedBox(height: Spacing.s4),
                          Text(
                            caption,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: foreground,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (selected)
                    ExcludeSemantics(
                      child: Icon(Icons.check_circle, color: foreground),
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
