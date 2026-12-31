import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// A [Card] around a [sliver], for a card whose rows must be built lazily
/// inside a [CustomScrollView], such as a list of thousands of dives.
///
/// [DecoratedSliver] paints the card from the ambient [CardThemeData] with
/// Material 3's [Card] defaults, so it matches the box cards around it.
/// Ink from rows inside it only shows if each row brings its own transparent
/// [Material]: the decoration is painted over the page's Material.
class SliverCard extends StatelessWidget {
  const SliverCard({super.key, this.margin, required this.sliver});

  /// Space around the card; null takes the theme's, as a [Card] does.
  final EdgeInsetsGeometry? margin;
  final Widget sliver;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cardTheme = CardTheme.of(context);
    final shadowColor = cardTheme.shadowColor ?? theme.colorScheme.shadow;
    final elevation = cardTheme.elevation ?? 1;
    return SliverPadding(
      padding: margin ?? cardTheme.margin ?? const EdgeInsets.all(Spacing.s4),
      sliver: DecoratedSliver(
        decoration: ShapeDecoration(
          // Card's Material tints its colour by elevation when the theme sets
          // a surface tint (Card's own default is transparent, so no tint).
          color: ElevationOverlay.applySurfaceTint(
            cardTheme.color ?? theme.colorScheme.surfaceContainerLow,
            cardTheme.surfaceTintColor,
            elevation,
          ),
          shape:
              cardTheme.shape ??
              RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Radii.r12),
              ),
          shadows: _cardShadows(elevation, shadowColor),
        ),
        sliver: sliver,
      ),
    );
  }
}

/// The Material shadow for the highest standard elevation at or below
/// [elevation], in [color] at each layer's own opacity.
List<BoxShadow> _cardShadows(double elevation, Color color) {
  final key = kElevationToShadow.keys
      .where((k) => k <= elevation)
      .fold<int>(0, (best, k) => k > best ? k : best);
  return [
    for (final shadow in kElevationToShadow[key]!)
      BoxShadow(
        color: color.withValues(alpha: shadow.color.a),
        offset: shadow.offset,
        blurRadius: shadow.blurRadius,
        spreadRadius: shadow.spreadRadius,
      ),
  ];
}
