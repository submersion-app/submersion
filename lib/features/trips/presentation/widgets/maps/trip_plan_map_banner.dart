import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/services/trip_map_geometry.dart';
import 'package:submersion/features/trips/presentation/pages/trip_plan_map_page.dart';
import 'package:submersion/features/trips/presentation/providers/trip_map_point_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/maps/trip_plan_map.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The map a planned trip's page opens on (issue #5886): where the diver is
/// going, edge to edge above the trip's header. The whole banner is one
/// button that opens the map full screen.
///
/// With nothing to pin it invites the diver to add the sites they want to
/// dive, through [onAddSites]; with no [onAddSites] (a trip being created,
/// which has nothing stored yet) it shows nothing at all.
class TripPlanMapBanner extends ConsumerWidget {
  const TripPlanMapBanner({super.key, required this.trip, this.onAddSites});

  final Trip trip;
  final VoidCallback? onAddSites;

  /// Finds the banner itself, for tests.
  static const bannerKey = Key('trip-plan-map-banner');

  /// The banner's height at phone width.
  static const double phoneHeight = 200;

  /// The banner's height on a page at least [wideWidth] across.
  static const double wideHeight = 280;

  /// From this width the page is wide enough for the taller banner.
  static const double wideWidth = 600;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final places = ref.watch(tripMapPointsProvider);
    // Nothing while the places load or cannot be read: the invitation is for
    // a trip known to have none, not a flash before the map arrives.
    if (!places.hasValue) return const SizedBox.shrink();
    final points = places.value?[trip.id] ?? const [];
    if (points.isEmpty) {
      final onAddSites = this.onAddSites;
      return onAddSites == null
          ? const SizedBox.shrink()
          : _Invitation(onAddSites: onAddSites);
    }
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    void open() => showTripPlanMapPage(context, trip: trip, points: points);
    return LayoutBuilder(
      builder: (context, constraints) {
        final target = constraints.maxWidth >= wideWidth
            ? wideHeight
            : phoneHeight;
        // Never more than a third of the space it has, so the header and
        // summary stay on the first screen; in a scrolling page, of the
        // screen.
        final space = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height;
        return Semantics(
          container: true,
          button: true,
          label: l10n.trips_planMap_semantics(tripMapPinPoints(points).length),
          onTap: open,
          excludeSemantics: true,
          child: SizedBox(
            key: bannerKey,
            height: math.min(target, space / 3),
            child: Stack(
              children: [
                Positioned.fill(child: TripPlanMap(points: points)),
                Positioned.fill(
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(onTap: open),
                  ),
                ),
                // Says the banner opens; the tap is the banner's own.
                PositionedDirectional(
                  top: Spacing.s8,
                  end: Spacing.s8,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.surface.withValues(alpha: 0.85),
                        shape: BoxShape.circle,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(Spacing.s8),
                        child: Icon(Icons.fullscreen, color: scheme.onSurface),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// In the banner's place while the trip has nothing to pin.
class _Invitation extends StatelessWidget {
  const _Invitation({required this.onAddSites});

  final VoidCallback onAddSites;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s16,
        Spacing.s16,
        0,
      ),
      child: DecoratedBox(
        key: const Key('trip-plan-map-invite'),
        decoration: BoxDecoration(
          color: scheme.tertiaryContainer,
          borderRadius: BorderRadius.circular(Radii.r12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(Spacing.s16),
          child: Row(
            children: [
              Icon(Icons.map_outlined, color: scheme.onTertiaryContainer),
              const SizedBox(width: Spacing.s12),
              Expanded(
                child: Text(
                  l10n.trips_planMap_invite,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onTertiaryContainer,
                  ),
                ),
              ),
              const SizedBox(width: Spacing.s8),
              FilledButton.tonal(
                onPressed: onAddSites,
                child: Text(l10n.trips_planMap_inviteAction),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
