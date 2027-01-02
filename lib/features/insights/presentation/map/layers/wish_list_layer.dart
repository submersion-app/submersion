import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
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

/// The Wish list layer's id in the catalogue.
const String kWishListLayerId = 'wishList';

/// A star's size on the map.
const double _starSize = 22;

/// A star at each site the diver wished for on a trip and has not dived
/// there yet (issue #6306). It reads a wish as the trip page does, so the
/// map never stars a site that page ticks as dived.
class WishListLayer extends InsightsMapLayer {
  const WishListLayer();

  @override
  String get id => kWishListLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.places;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 35;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_wishList;

  @override
  Widget buildMapLayer(BuildContext context) => const _WishListMapLayer();

  @override
  Widget buildLegend(BuildContext context) => const _WishListLegend();

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      WishListCard(siteId: key);

  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) => framePointsOf(
    ref.watch(mapWishesProvider),
    (data) => data.sites.map((s) => s.position),
  );
}

class _WishListMapLayer extends ConsumerWidget {
  const _WishListMapLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sites = ref.watch(mapWishesProvider).value?.sites;
    if (sites == null || sites.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final extent = Size.square(MapMark.extentFor(_starSize));

    String semantics(String what) => l10n.insights_map_semantics_mark(
      l10n.insights_map_layer_wishList,
      what,
    );

    return ClusteredMarksLayer(
      identity: (sites, l10n),
      placement: MapMarkSlot.wishes,
      clusterSize: extent,
      marks: [
        for (final site in sites)
          MapMarkSpec(
            key: site.siteId,
            point: site.position,
            size: extent,
            child: _WishMark(site: site, semanticsLabel: semantics(site.name)),
          ),
      ],
      clusterBuilder: (context, keys) => MapMark(
        shape: MapMarkShape.star,
        color: MapDataColors.wishList,
        size: _starSize,
        label: mapMarkCount(l10n, keys.length),
        semanticsLabel: semantics(l10n.insights_map_legend_wished(keys.length)),
      ),
    );
  }
}

/// One site's star, watching only whether it is the selected one.
class _WishMark extends ConsumerWidget {
  const _WishMark({required this.site, required this.semanticsLabel});

  final MapWishSite site;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MapMark(
    key: ValueKey('wish_mark_${site.siteId}'),
    shape: MapMarkShape.star,
    color: MapDataColors.wishList,
    size: _starSize,
    // How many trips wish for it, when more than one does.
    label: site.trips.length > 1
        ? mapMarkCount(context.l10n, site.trips.length)
        : null,
    selected: ref.watch(isMapItemSelected(kWishListLayerId, site.siteId)),
    semanticsLabel: semanticsLabel,
    onTap: () => toggleMapSelection(ref, kWishListLayerId, site.siteId),
  );
}

/// Opens the trip [tripId]; replaced in tests.
typedef WishTripOpener = void Function(BuildContext context, String tripId);

void _openTrip(BuildContext context, String tripId) =>
    context.push('/trips/$tripId');

/// The card of one wished site: a row per trip that wishes for it, with
/// its dates, soonest first, and "Planned" where a dive is planned there.
class WishListCard extends ConsumerWidget {
  const WishListCard({
    super.key,
    required this.siteId,
    this.openTrip = _openTrip,
  });

  final String siteId;
  final WishTripOpener openTrip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(mapWishesProvider);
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
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return MapRecordCard(
      title: site.name,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final trip in site.trips)
            InkWell(
              key: ValueKey('wish_row_${trip.tripId}'),
              onTap: () => openTrip(context, trip.tripId),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Spacing.s4),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            trip.name,
                            style: theme.textTheme.bodyMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (trip.start != null ||
                              trip.end != null ||
                              trip.planned)
                            Text(
                              mapListJoin(l10n, [
                                if (trip.start != null || trip.end != null)
                                  units.formatDateRange(
                                    trip.start,
                                    trip.end,
                                    l10n: l10n,
                                  ),
                                if (trip.planned) l10n.diveLog_planned_chip,
                              ]),
                              style: muted,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => context.push('/sites/${site.siteId}'),
          child: Text(l10n.speciesMap_card_openSite),
        ),
      ],
    );
  }
}

class _WishListLegend extends ConsumerWidget {
  const _WishListLegend();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final title = l10n.insights_map_layer_wishList;
    final filtered = ref.watch(
      insightsMapFilterProvider.select((f) => f.hasActiveFilters),
    );
    return MapLegendBlock.async<MapWishes>(
      title: title,
      value: ref.watch(mapWishesProvider),
      isEmpty: (data) => data.sites.isEmpty && data.noPosition == 0,
      onRetry: () => ref.invalidate(mapWishesProvider),
      data: (data) => MapLegendBlock(
        title: title,
        rows: [
          if (data.sites.isNotEmpty)
            (
              const ExcludeSemantics(
                child: MapMark(
                  shape: MapMarkShape.star,
                  color: MapDataColors.wishList,
                  size: 16,
                  semanticsLabel: '',
                ),
              ),
              l10n.insights_map_legend_wished(data.sites.length),
            ),
        ],
        notes: [
          if (data.noPosition > 0)
            l10n.insights_map_legend_wishedNoPosition(data.noPosition),
          if (filtered) l10n.insights_map_legend_notFiltered,
        ],
      ),
    );
  }
}
