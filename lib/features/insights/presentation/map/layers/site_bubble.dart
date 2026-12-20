import 'package:flutter/material.dart';

import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/spacing.dart';

/// The outline drawn around every bubble.
const double kSiteBubbleOutline = 2;

/// The outline of the selected site's bubble.
const double _selectedOutline = 4;

/// Room around a bubble for its outline, so the marker holding it never
/// clips the ring.
const double kSiteBubblePadding = _selectedOutline;

/// One circle on the Insights map: a site, or several sites merged into one
/// when zoomed out ([siteCount] above one, shown in a badge).
class SiteBubble extends StatelessWidget {
  const SiteBubble({
    super.key,
    required this.radius,
    required this.color,
    required this.semanticsLabel,
    this.siteCount = 1,
    this.selected = false,
    this.onTap,
  });

  final double radius;
  final Color color;
  final String semanticsLabel;
  final int siteCount;
  final bool selected;
  final VoidCallback? onTap;

  /// The square a marker needs to hold a bubble of [radius].
  static double extentFor(double radius) => 2 * (radius + kSiteBubblePadding);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final circle = Container(
      width: 2 * radius,
      height: 2 * radius,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? scheme.primary : MapDataColors.outline,
          width: selected ? _selectedOutline : kSiteBubbleOutline,
        ),
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: siteCount <= 1
              ? circle
              : Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    circle,
                    Positioned(
                      top: -Spacing.s4,
                      right: -Spacing.s4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: Spacing.s4,
                          vertical: Spacing.s2,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surface,
                          borderRadius: BorderRadius.circular(Radii.pill),
                          border: Border.all(color: scheme.outlineVariant),
                        ),
                        child: Text(
                          '$siteCount',
                          style: textTheme.labelSmall?.copyWith(
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
