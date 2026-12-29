import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// A dive site on the lake map: a pin with the site's name above it, its
/// bottom on the spot. Tapping opens the site. A [highlighted] marker is the
/// site the view is about, set apart from the others.
class LakeSiteMarker extends StatelessWidget {
  const LakeSiteMarker({
    super.key,
    required this.label,
    this.onTap,
    this.highlighted = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool highlighted;

  /// Long names are cut so a lake with many sites stays readable.
  static const double _maxLabelWidth = 160;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final background = highlighted
        ? scheme.tertiaryContainer
        : scheme.primaryContainer;
    final foreground = highlighted
        ? scheme.onTertiaryContainer
        : scheme.onPrimaryContainer;
    final pin = highlighted ? scheme.tertiary : scheme.primary;
    return Semantics(
      container: true,
      button: onTap != null,
      label: label,
      onTap: onTap,
      // The label below would be read a second time.
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              constraints: const BoxConstraints(maxWidth: _maxLabelWidth),
              padding: const EdgeInsets.symmetric(
                horizontal: Spacing.s6,
                vertical: Spacing.s2,
              ),
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(Radii.r4),
              ),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(color: foreground),
              ),
            ),
            Icon(Icons.place, color: pin),
          ],
        ),
      ),
    );
  }
}
