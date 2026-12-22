import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/shared/widgets/feature_accent.dart';

/// Finds the stripe [UpcomingTripStripe] draws, for tests.
const upcomingTripStripeKey = Key('upcoming_trip_stripe');

/// Marks an upcoming (or in-progress) trip's row with a stripe down its
/// leading edge, so it reads apart from past trips once the Upcoming header
/// has scrolled away (issue #5384).
///
/// The stripe wears the trips accent, falling back to the theme's primary
/// colour when list accents are off, so it never disappears. It sits on the
/// start edge and so moves to the right in a right-to-left locale. It is
/// decoration only: the section header and the countdown banner already say
/// "upcoming" in words.
///
/// Place it inside a card that clips (`Clip.antiAlias`) so the stripe follows
/// the card's rounded corners.
class UpcomingTripStripe extends ConsumerWidget {
  const UpcomingTripStripe({
    super.key,
    required this.show,
    this.onFill = false,
    required this.child,
  });

  /// Whether to draw the stripe. When false the child is returned as is, so
  /// a past trip's row keeps exactly the tree it had before.
  final bool show;

  /// Whether the row under the stripe wears a strong selection fill, as a
  /// table's selected or highlighted row does (primaryContainer). The trips
  /// accent can drop below 3:1 against that fill, so the stripe takes the
  /// primary colour there instead.
  final bool onFill;

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!show) return child;
    final primary = Theme.of(context).colorScheme.primary;
    final color = onFill
        ? primary
        : resolveFeatureAccent(
                context,
                ref,
                surface: AccentSurface.list,
                featureId: 'trips',
              ) ??
              primary;
    // passthrough: the child keeps exactly the constraints it had unwrapped.
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        PositionedDirectional(
          start: 0,
          top: 0,
          bottom: 0,
          width: Spacing.s4,
          // Decoration only: taps pass through to the row beneath, and
          // assistive tech hears nothing extra.
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: ColoredBox(key: upcomingTripStripeKey, color: color),
            ),
          ),
        ),
      ],
    );
  }
}
