import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_track_colors.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_layer.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/maps/presentation/widgets/map_track_style.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The line widths and opacities journey lines run between. The thinnest
/// and faintest still read over their edges on any basemap: older lines are
/// fainter, never hard to see.
const double _thinnest = 3;
const double _thickest = 8;
const double _onlyPairWidth = 4;
const double _faintest = 0.55;
const double _strongest = 1;

/// Line width for a pair travelled [trips] times when the busiest pair was
/// travelled [maxTrips] times. Area-like (square root), so a pair travelled
/// a hundred times does not drown the rest.
double journeyLineWidth(int trips, int maxTrips) {
  if (maxTrips <= 1) return _onlyPairWidth;
  final t = (trips.clamp(1, maxTrips) - 1) / (maxTrips - 1);
  return _thinnest + (_thickest - _thinnest) * math.sqrt(t);
}

/// How much of the track color the pair at [index] of [count] shows, oldest
/// first; the rest is the light halo, so older lines are paler. Blended
/// rather than see-through: a see-through line over its dark edge would come
/// out darker, not fainter.
double journeyLineOpacity(int index, int count) {
  if (count <= 1) return _strongest;
  return _faintest + (_strongest - _faintest) * index / (count - 1);
}

/// Sites joined in the order they were dived.
class JourneyLayer extends InsightsMapLayer {
  const JourneyLayer();

  @override
  String get id => 'journey';

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.yourDives;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 20;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_journey;

  @override
  Widget buildMapLayer(BuildContext context) => const _JourneyMapLayer();

  @override
  Widget buildLegend(BuildContext context) => const _JourneyLegend();

  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) => watchSiteFramePoints(ref);
}

class _JourneyMapLayer extends ConsumerWidget {
  const _JourneyMapLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pairs = ref.watch(siteJourneyPairsProvider).value;
    if (pairs == null || pairs.isEmpty) return const SizedBox.shrink();
    final maxTrips = pairs.map((p) => p.trips).reduce(math.max);
    List<LatLng> points(SiteJourneyPair p) => [
      LatLng(p.latitudeA, p.longitudeA),
      LatLng(p.latitudeB, p.longitudeB),
    ];
    // Both layers are left to draw across copies of the world, so a line
    // over the date line takes the short way and shows in every copy.
    return Stack(
      children: [
        // The dark and light edges every track gets (MapTrackStyle), one
        // per line at that line's width, so each reads on light and dark
        // tiles alike.
        PolylineLayer(
          key: MapTrackStyle.underlayKey,
          polylines: [
            for (final p in pairs)
              ...MapTrackStyle.underlay([
                points(p),
              ], strokeWidth: journeyLineWidth(p.trips, maxTrips)),
          ],
        ),
        PolylineLayer(
          polylines: [
            for (final (i, p) in pairs.indexed)
              MapTrackStyle.line(
                points: points(p),
                strokeWidth: journeyLineWidth(p.trips, maxTrips),
                color: Color.alphaBlend(
                  MapTrackColors.track.withValues(
                    alpha: journeyLineOpacity(i, pairs.length),
                  ),
                  MapTrackColors.halo,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _JourneyLegend extends StatelessWidget {
  const _JourneyLegend();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.insights_map_layer_journey, style: textTheme.labelMedium),
        Text(l10n.insights_map_legend_journey, style: textTheme.bodySmall),
      ],
    );
  }
}
