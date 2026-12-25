import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_dive_records.dart';
import 'package:submersion/features/insights/presentation/formatters/map_record_labels.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame_points.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/clustered_marks_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/open_chart_dives.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_record_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Planned dives layer's id in the catalogue.
const String kPlannedLayerId = 'planned';

/// A ring's size on the map.
const double _ringSize = 24;

/// A dashed ring at each site with a dive planned and not yet dived (issue
/// #6086). Hollow, because nothing has happened there yet.
class PlannedLayer extends InsightsMapLayer {
  const PlannedLayer();

  @override
  String get id => kPlannedLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.yourDives;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 32;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_planned;

  @override
  Widget buildMapLayer(BuildContext context) => const _PlannedMapLayer();

  @override
  Widget buildLegend(BuildContext context) => const _PlannedLegend();

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      _PlannedCard(siteId: key);

  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) => framePointsOf(
    ref.watch(mapPlannedSitesProvider),
    (data) => data.sites.map((s) => s.position),
  );
}

class _PlannedMapLayer extends ConsumerWidget {
  const _PlannedMapLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sites = ref.watch(mapPlannedSitesProvider).value?.sites;
    if (sites == null || sites.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final byId = {for (final s in sites) s.siteId: s};
    final extent = Size.square(MapMark.extentFor(_ringSize));

    String semantics(String place, int count) =>
        l10n.insights_map_semantics_mark(
          l10n.insights_map_layer_planned,
          mapListJoin(l10n, [l10n.insights_map_card_planned(count), place]),
        );

    return ClusteredMarksLayer(
      identity: (sites, l10n),
      placement: MapMarkSlot.planned,
      clusterSize: extent,
      marks: [
        for (final site in sites)
          MapMarkSpec(
            key: site.siteId,
            point: site.position,
            size: extent,
            child: _PlannedMark(
              siteId: site.siteId,
              count: site.count,
              semanticsLabel: semantics(site.name, site.count),
            ),
          ),
      ],
      clusterBuilder: (context, keys) {
        final count = keys.fold<int>(
          0,
          (n, key) => n + (byId[key]?.count ?? 0),
        );
        return MapMark(
          shape: MapMarkShape.ring,
          color: MapDataColors.planned,
          size: _ringSize,
          label: mapMarkCount(l10n, count),
          semanticsLabel: semantics(
            l10n.insights_map_semantics_area(keys.length),
            count,
          ),
        );
      },
    );
  }
}

/// One site's ring, watching only whether it is the selected one.
class _PlannedMark extends ConsumerWidget {
  const _PlannedMark({
    required this.siteId,
    required this.count,
    required this.semanticsLabel,
  });

  final String siteId;
  final int count;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MapMark(
    key: ValueKey('planned_mark_$siteId'),
    shape: MapMarkShape.ring,
    color: MapDataColors.planned,
    size: _ringSize,
    label: count > 1 ? mapMarkCount(context.l10n, count) : null,
    selected: ref.watch(isMapItemSelected(kPlannedLayerId, siteId)),
    semanticsLabel: semanticsLabel,
    onTap: () => toggleMapSelection(ref, kPlannedLayerId, siteId),
  );
}

class _PlannedCard extends ConsumerWidget {
  const _PlannedCard({required this.siteId});

  final String siteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(mapPlannedSitesProvider);
    final site = async.value?.sites
        .where((s) => s.siteId == siteId)
        .firstOrNull;
    if (site == null) {
      return async.hasValue && !async.isLoading
          ? const ClearMapSelection()
          : const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    return MapRecordCard(
      title: site.name,
      facts: [
        l10n.insights_map_card_planned(site.count),
        if (site.next != null)
          l10n.insights_map_card_nextPlanned(units.formatDate(site.next)),
      ],
      actions: [
        TextButton(
          onPressed: () => context.push('/sites/${site.siteId}'),
          child: Text(l10n.speciesMap_card_openSite),
        ),
        TextButton(
          onPressed: () => openChartDives(
            context,
            ref,
            chart: l10n.insights_map_layer_planned,
            row: site.name,
            load: (repository, diverId, scope) =>
                repository.getMapPlannedDiveIds(
                  siteId: site.siteId,
                  diverId: diverId,
                  filter: scope,
                ),
          ),
          child: Text(l10n.insights_chart_viewDives),
        ),
      ],
    );
  }
}

class _PlannedLegend extends ConsumerWidget {
  const _PlannedLegend();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final title = l10n.insights_map_layer_planned;
    return MapLegendBlock.async<MapPlannedSites>(
      title: title,
      value: ref.watch(mapPlannedSitesProvider),
      isEmpty: (data) => data.sites.isEmpty && data.unplaced == 0,
      onRetry: () => ref.invalidate(mapPlannedSitesProvider),
      data: (data) {
        final placed = data.sites.fold<int>(0, (n, s) => n + s.count);
        return MapLegendBlock(
          title: title,
          rows: [
            if (placed > 0)
              (
                const ExcludeSemantics(
                  child: MapMark(
                    shape: MapMarkShape.ring,
                    color: MapDataColors.planned,
                    size: 16,
                    semanticsLabel: '',
                  ),
                ),
                l10n.insights_map_card_planned(placed),
              ),
          ],
          notes: [
            if (data.unplaced > 0)
              l10n.insights_map_legend_plannedOffMap(data.unplaced),
          ],
        );
      },
    );
  }
}
