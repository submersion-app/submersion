import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/maps/domain/entities/heat_map_point.dart';
import 'package:submersion/features/maps/presentation/widgets/heat_map_layer.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The heat map's cloud radius and opacity, as the Dive Log map draws it.
const double _radius = 60;
const double _opacity = 0.55;

/// The legend strip's size.
const double _stripWidth = 200;
const double _stripHeight = 8;

/// Where the diver dives most: the existing heat map, each site weighted by
/// its dives under the Insights filter. It has no options.
class DensityLayer extends InsightsMapLayer {
  const DensityLayer();

  @override
  String get id => 'density';

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.yourDives;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 10;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_density;

  @override
  Widget buildMapLayer(BuildContext context) => const _DensityMapLayer();

  @override
  Widget buildLegend(BuildContext context) => const _DensityLegend();
}

class _DensityMapLayer extends ConsumerWidget {
  const _DensityMapLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sites = ref.watch(siteMapAggregatesProvider).value;
    if (sites == null || sites.isEmpty) return const SizedBox.shrink();
    return HeatMapLayer(
      points: [
        for (final s in sites)
          HeatMapPoint(
            location: LatLng(s.latitude, s.longitude),
            weight: s.values.diveCount.toDouble(),
            label: s.name,
          ),
      ],
      radius: _radius,
      opacity: _opacity,
    );
  }
}

class _DensityLegend extends StatelessWidget {
  const _DensityLegend();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.insights_map_layer_density, style: textTheme.labelMedium),
        const SizedBox(height: Spacing.s4),
        Container(
          width: _stripWidth,
          height: _stripHeight,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.r4),
            gradient: const LinearGradient(colors: MapDataColors.densityRamp),
          ),
        ),
        const SizedBox(height: Spacing.s2),
        // The two ends' words under the strip, each free to wrap, so a long
        // translation never pushes the strip off the legend.
        SizedBox(
          width: _stripWidth,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  l10n.insights_map_legend_densityLow,
                  style: textTheme.bodySmall,
                ),
              ),
              const SizedBox(width: Spacing.s8),
              Expanded(
                child: Text(
                  l10n.insights_map_legend_densityHigh,
                  style: textTheme.bodySmall,
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
