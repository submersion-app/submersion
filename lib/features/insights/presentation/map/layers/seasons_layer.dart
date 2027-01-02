import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_ring_records.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_option_switch.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_mark_card.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_ring_painters.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_ring_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A ring of twelve months around each site, January at the top, shaded by
/// how many of the site's dives fall in each (issue #6412).
class SeasonsLayer extends InsightsMapLayer {
  const SeasonsLayer();

  @override
  String get id => kSeasonsLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.yourDives;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 25;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_seasons;

  @override
  Widget buildMapLayer(BuildContext context) =>
      const SiteAnchoredLayer(layerId: kSeasonsLayerId);

  @override
  Widget buildOptions(BuildContext context) => const _SeasonsNotes();

  @override
  Widget buildLegend(BuildContext context) => const _SeasonsLegend();

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      _SeasonsCard(siteIds: [key]);

  @override
  Widget buildGroupCard(BuildContext context, List<String> keys) =>
      _SeasonsCard(siteIds: keys);

  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) => watchSiteMarkPoints(
    ref,
    ref.watch(mapSeasonsShownProvider),
    (data, siteId) => data.bySite.containsKey(siteId),
  );
}

/// Why the layer draws nothing, said at its switch as well as in the
/// legend, which a phone starts closed.
class _SeasonsNotes extends ConsumerWidget {
  const _SeasonsNotes();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final notes = siteMarkNotes(
      l10n,
      ref.watch(mapSeasonsShownProvider),
      whyEmpty: (data) => [
        if (data.bySite.isEmpty) l10n.insights_map_legend_none,
      ],
    );
    if (notes.isEmpty) return const SizedBox.shrink();
    return mapOptionNotes(
      context,
      key: const ValueKey('insights_map_seasonsNotes'),
      notes: notes,
    );
  }
}

class _SeasonsLegend extends ConsumerWidget {
  const _SeasonsLegend();

  /// January strongest, so the swatch shows where the year starts.
  static const _sample = [4, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final title = l10n.insights_map_layer_seasons;
    return MapLegendBlock.async<MapSeasons>(
      title: title,
      value: ref.watch(mapSeasonsShownProvider),
      isEmpty: (data) => data.bySite.isEmpty,
      onRetry: () => ref.invalidate(mapSeasonsProvider),
      data: (data) => MapLegendBlock(
        title: title,
        rows: [
          (
            const SiteMarkSwatch(
              part: MonthRingPart(months: _sample, band: (inner: 6, outer: 13)),
            ),
            l10n.insights_map_seasons_legendRing,
          ),
          (
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final tone in MapDataColors.seasonsTones)
                  ColoredBox(
                    color: tone,
                    child: const SizedBox(
                      width: Spacing.s6,
                      height: Spacing.s12,
                    ),
                  ),
              ],
            ),
            l10n.insights_map_seasons_legendStrength,
          ),
        ],
      ),
    );
  }
}

class _SeasonsCard extends ConsumerWidget {
  const _SeasonsCard({required this.siteIds});

  final List<String> siteIds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final monthName = DateFormat.MMMM(l10n.localeName);
    String nameOf(int index) => monthName.format(DateTime(2024, index + 1));
    return SiteMarkCard<MapSeasons, List<int>>(
      siteIds: siteIds,
      chart: l10n.insights_map_layer_seasons,
      data: ref.watch(mapSeasonsShownProvider),
      siteOf: (data, siteId) => data.bySite[siteId],
      draws: (sites) => sites.any((months) => monthsWithDives(months) > 0),
      content: (data, sites) {
        final months = addMonths(sites);
        final busiest = busiestMonthIndex(months);
        return (
          facts: [
            l10n.insights_map_seasons_cardSummary(
              l10n.insights_map_card_dives(months.fold(0, (n, m) => n + m)),
              monthsWithDives(months),
            ),
            if (busiest >= 0)
              l10n.insights_map_seasons_cardBusiest(
                nameOf(busiest),
                l10n.insights_map_card_dives(months[busiest]),
              ),
          ],
          body: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, dives) in months.indexed)
                _MonthRow(
                  label: l10n.insights_map_legend_labelCount(
                    nameOf(index),
                    dives,
                  ),
                  dives: dives,
                  busiest: busiest < 0 ? 0 : months[busiest],
                ),
            ],
          ),
        );
      },
      load: (ids) =>
          (repository, diverId, scope) => repository.getMapSitesDiveIds(
            siteIds: ids,
            diverId: diverId,
            filter: scope,
          ),
    );
  }
}

/// One month of the card: its name and count, and a bar in the tone its
/// segment has on the map, as long as its share of the busiest month.
class _MonthRow extends StatelessWidget {
  const _MonthRow({
    required this.label,
    required this.dives,
    required this.busiest,
  });

  final String label;
  final int dives;
  final int busiest;

  @override
  Widget build(BuildContext context) {
    final step = monthStep(dives, busiest);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.s2),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
          const SizedBox(width: Spacing.s8),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: step == 0
                  ? const SizedBox(height: Spacing.s8)
                  : FractionallySizedBox(
                      // Never so short that a month with one dive is lost.
                      widthFactor: math.max(dives / busiest, 0.02),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: MapDataColors.seasonsTones[step - 1],
                          borderRadius: BorderRadius.circular(Radii.r4),
                        ),
                        child: const SizedBox(height: Spacing.s8),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
