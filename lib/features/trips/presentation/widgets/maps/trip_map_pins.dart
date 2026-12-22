import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// How much larger an emphasized dot is than a plain one: enough to find the
/// selected trip by size alone, so selection never rests on colour.
const double _emphasisScale = 1.4;

/// The glyph's share of the dot's width, leaving the border room.
const double _glyphScale = 0.6;

/// A trip's place on a map (issue #5886): a round dot in the primary colour
/// for a trip that has ended, or the tertiary colour with the trip type's
/// [glyph] for one still to come, so the two differ by more than colour.
/// [emphasized] draws it larger with a second ring, for the selected trip.
class TripMapDot extends StatelessWidget {
  const TripMapDot({
    super.key,
    required this.upcoming,
    this.glyph,
    this.emphasized = false,
    this.size = 20,
  });

  /// Finds the dot itself, for tests.
  static const dotKey = Key('trip-map-dot');

  /// Finds an emphasized dot's outer ring, for tests.
  static const ringKey = Key('trip-map-dot-ring');

  final bool upcoming;

  /// Drawn on an upcoming dot only: the sailing or take-off icon.
  final IconData? glyph;
  final bool emphasized;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = upcoming ? scheme.tertiary : scheme.primary;
    final ink = upcoming ? scheme.onTertiary : scheme.onPrimary;
    final diameter = emphasized ? size * _emphasisScale : size;
    final glyph = this.glyph;
    final dot = Container(
      key: dotKey,
      width: diameter,
      height: diameter,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: Border.all(color: ink, width: 2),
      ),
      child: upcoming && glyph != null
          ? Icon(glyph, size: diameter * _glyphScale, color: ink)
          : null,
    );
    if (!emphasized) return dot;
    return Container(
      key: ringKey,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: scheme.outline, width: 2),
      ),
      child: dot,
    );
  }
}

/// [child], usually a [TripMapDot], with [count] on its corner: the badge of
/// several places or trips that would overlap on screen.
class TripMapCountBadge extends StatelessWidget {
  const TripMapCountBadge({
    super.key,
    required this.count,
    required this.child,
  });

  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        PositionedDirectional(
          top: -Spacing.s6,
          end: -Spacing.s6,
          child: Container(
            constraints: const BoxConstraints(minWidth: 16),
            padding: const EdgeInsets.symmetric(horizontal: Spacing.s4),
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(Radii.r8),
              border: Border.all(color: scheme.onSecondaryContainer),
            ),
            child: Text(
              '$count',
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSecondaryContainer,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
