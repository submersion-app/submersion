import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/features/insights/domain/map/map_place_records.dart';
import 'package:submersion/features/insights/presentation/formatters/map_record_labels.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame_points.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/clustered_marks_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_place_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Sites not dived layer's id in the catalogue.
const String kUndivedLayerId = 'undived';

/// A site's ring, smaller than a planned dive's so the two are not
/// confused, and the size of a merged mark, which carries a count.
const double _ringSize = 14;
const double _mergedSize = 20;

/// A small ring at each site in the diver's library that they have not
/// dived (issue #6306), by the Sites page's own "Not dived" count. A site
/// with no dive has no bubble, so the ring sits on the site's position.
class UndivedLayer extends InsightsMapLayer {
  const UndivedLayer();

  @override
  String get id => kUndivedLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.places;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 29;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_undived;

  @override
  Widget buildMapLayer(BuildContext context) => const _UndivedMapLayer();

  @override
  Widget buildLegend(BuildContext context) => const _UndivedLegend();

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      _UndivedCard(siteId: key);

  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) => framePointsOf(
    ref.watch(mapUndivedSitesProvider),
    (undived) => undived.sites.map((s) => s.position),
  );
}

class _UndivedMapLayer extends ConsumerWidget {
  const _UndivedMapLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sites = ref.watch(mapUndivedSitesProvider).value?.sites;
    if (sites == null || sites.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final extent = Size.square(MapMark.extentFor(_ringSize));

    String semantics(String what) =>
        l10n.insights_map_semantics_mark(l10n.insights_map_layer_undived, what);

    return ClusteredMarksLayer(
      identity: (sites, l10n),
      clusterSize: Size.square(MapMark.extentFor(_mergedSize)),
      marks: [
        for (final site in sites)
          MapMarkSpec(
            key: site.siteId,
            point: site.position,
            size: extent,
            child: _UndivedMark(
              siteId: site.siteId,
              semanticsLabel: semantics(site.name),
            ),
          ),
      ],
      clusterBuilder: (context, keys) => MapMark(
        shape: MapMarkShape.dotRing,
        color: MapDataColors.undived,
        size: _mergedSize,
        label: mapMarkCount(l10n, keys.length),
        semanticsLabel: semantics(
          l10n.insights_map_legend_undived(keys.length),
        ),
      ),
    );
  }
}

/// One site's ring, watching only whether it is the selected one.
class _UndivedMark extends ConsumerWidget {
  const _UndivedMark({required this.siteId, required this.semanticsLabel});

  final String siteId;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MapMark(
    key: ValueKey('undived_mark_$siteId'),
    shape: MapMarkShape.dotRing,
    color: MapDataColors.undived,
    size: _ringSize,
    selected: ref.watch(isMapItemSelected(kUndivedLayerId, siteId)),
    semanticsLabel: semanticsLabel,
    onTap: () => toggleMapSelection(ref, kUndivedLayerId, siteId),
  );
}

class _UndivedCard extends ConsumerWidget {
  const _UndivedCard({required this.siteId});

  final String siteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(mapUndivedSitesProvider);
    final site = async.value?.sites
        .where((s) => s.siteId == siteId)
        .firstOrNull;
    if (site == null) {
      return async.hasValue && !async.isLoading
          ? const ClearMapSelection()
          : const SizedBox.shrink();
    }
    final l10n = context.l10n;
    return MapRecordCard(
      title: site.name,
      facts: [
        ?site.place,
        l10n.insights_map_card_notDivedYet,
        if (site.wished) l10n.insights_map_card_onWishList,
      ],
      actions: [
        TextButton(
          onPressed: () => context.push('/sites/${site.siteId}'),
          child: Text(l10n.speciesMap_card_openSite),
        ),
      ],
    );
  }
}

class _UndivedLegend extends ConsumerWidget {
  const _UndivedLegend();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final title = l10n.insights_map_layer_undived;
    final filtered = ref.watch(
      insightsMapFilterProvider.select((f) => f.hasActiveFilters),
    );
    return MapLegendBlock.async<MapUndived>(
      title: title,
      value: ref.watch(mapUndivedSitesProvider),
      // A site with no position is still one the Sites page counts as not
      // dived, so the layer never says None while there is one.
      isEmpty: (undived) => undived.sites.isEmpty && undived.noPosition == 0,
      onRetry: () => ref.invalidate(mapUndivedSitesProvider),
      data: (undived) => MapLegendBlock(
        title: title,
        rows: [
          if (undived.sites.isNotEmpty)
            (
              const ExcludeSemantics(
                child: MapMark(
                  shape: MapMarkShape.dotRing,
                  color: MapDataColors.undived,
                  size: _ringSize,
                  semanticsLabel: '',
                ),
              ),
              l10n.insights_map_legend_undived(undived.sites.length),
            ),
        ],
        notes: [
          if (undived.noPosition > 0)
            l10n.insights_map_legend_undivedNoPosition(undived.noPosition),
          if (filtered) l10n.insights_map_legend_notFiltered,
        ],
      ),
    );
  }
}
