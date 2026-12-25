import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/router/track_locations.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/insights/domain/map/map_route_records.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame_points.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/clustered_marks_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/gps_tracks_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_route_providers.dart';
import 'package:submersion/features/maps/presentation/widgets/map_track_style.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Underwater tracks layer's id in the catalogue.
const String kRoutesLayerId = 'routes';

const IconData _glyph = Icons.route;

/// Recorded underwater tracks as lines, each where its own page places it,
/// with a glyph at its anchor that takes the tap (issue #6086). A track
/// with no anchor has no position on Earth and is counted in the legend.
class UnderwaterRoutesLayer extends InsightsMapLayer {
  const UnderwaterRoutesLayer();

  @override
  String get id => kRoutesLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.routesAndTrips;

  @override
  bool get onByDefault => false;

  /// Just above the Sites layer: a track anchored at its site has its
  /// glyph above the site's position, where a large bubble would hide it.
  @override
  int get drawOrder => 31;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_routes;

  @override
  Widget buildMapLayer(BuildContext context) => const _RoutesMapLayer();

  @override
  Widget buildLegend(BuildContext context) => const _RoutesLegend();

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      _RouteCard(routeId: key);

  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) => framePointsOf(
    ref.watch(mapRoutesProvider),
    (data) => data.routes.map((r) => r.anchor),
  );
}

class _RoutesMapLayer extends ConsumerWidget {
  const _RoutesMapLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final routes = ref.watch(mapRoutesProvider).value?.routes;
    if (routes == null || routes.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final lines = [
      for (final line in ref.watch(mapRouteLinesProvider).values)
        if (line.length >= 2) line,
    ];
    final extent = Size.square(MapMark.extentFor(kMapTrackGlyphSize));

    return Stack(
      children: [
        if (lines.isNotEmpty) ...[
          PolylineLayer(
            key: MapTrackStyle.underlayKey,
            polylines: MapTrackStyle.underlay(
              lines,
              strokeWidth: kMapTrackLineWidth,
            ),
          ),
          PolylineLayer(
            key: const ValueKey('underwater_route_lines'),
            polylines: [
              for (final line in lines)
                MapTrackStyle.line(
                  points: line,
                  strokeWidth: kMapTrackLineWidth,
                  color: MapDataColors.underwaterRoute,
                ),
            ],
          ),
        ],
        ClusteredMarksLayer(
          identity: (routes, l10n),
          // A track's anchor is its site's position until the diver moves
          // it, so its glyph takes a place beside the site, not on it.
          placement: MapMarkSlot.routes,
          clusterSize: extent,
          marks: [
            for (final route in routes)
              MapMarkSpec(
                key: route.id,
                point: route.anchor,
                size: extent,
                child: _RouteGlyph(
                  routeId: route.id,
                  semanticsLabel: l10n.insights_map_semantics_mark(
                    l10n.insights_map_layer_routes,
                    route.name ?? l10n.navTrack_detail_defaultTrackTitle,
                  ),
                ),
              ),
          ],
          clusterBuilder: (context, keys) => MapMark(
            shape: MapMarkShape.glyph,
            color: MapDataColors.underwaterRoute,
            size: kMapTrackGlyphSize,
            icon: _glyph,
            label: '${keys.length}',
            semanticsLabel: l10n.insights_map_semantics_mark(
              l10n.insights_map_layer_routes,
              l10n.insights_map_semantics_area(keys.length),
            ),
          ),
        ),
      ],
    );
  }
}

/// One track's glyph, watching only whether it is the selected one.
class _RouteGlyph extends ConsumerWidget {
  const _RouteGlyph({required this.routeId, required this.semanticsLabel});

  final String routeId;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MapMark(
    key: ValueKey('underwater_route_glyph_$routeId'),
    shape: MapMarkShape.glyph,
    color: MapDataColors.underwaterRoute,
    size: kMapTrackGlyphSize,
    icon: _glyph,
    selected: ref.watch(isMapItemSelected(kRoutesLayerId, routeId)),
    semanticsLabel: semanticsLabel,
    onTap: () => toggleMapSelection(ref, kRoutesLayerId, routeId),
  );
}

class _RouteCard extends ConsumerWidget {
  const _RouteCard({required this.routeId});

  final String routeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(mapRoutesProvider);
    final route = async.value?.routes.where((r) => r.id == routeId).firstOrNull;
    if (route == null) {
      return async.hasValue && !async.isLoading
          ? const ClearMapSelection()
          : const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    return MapRecordCard(
      title: route.name ?? l10n.navTrack_detail_defaultTrackTitle,
      facts: [
        units.formatDate(route.start),
        if (route.distanceMeters != null)
          l10n.insights_map_card_distance(
            units.formatDistance(route.distanceMeters!),
          ),
        if (route.maxDepthMeters != null)
          l10n.insights_map_card_deepest(
            units.formatDepth(route.maxDepthMeters),
          ),
      ],
      actions: [
        TextButton(
          onPressed: () => context.push(underwaterTrackLocation(route.id)),
          child: Text(l10n.insights_map_card_openTrack),
        ),
      ],
    );
  }
}

class _RoutesLegend extends ConsumerWidget {
  const _RoutesLegend();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final title = l10n.insights_map_layer_routes;
    return MapLegendBlock.async<MapRoutes>(
      title: title,
      value: ref.watch(mapRoutesProvider),
      isEmpty: (data) => data.total == 0 && data.unanchored == 0,
      onRetry: () => ref.invalidate(mapRoutesProvider),
      data: (data) => MapLegendBlock(
        title: title,
        rows: [
          if (data.total > 0)
            (
              const ExcludeSemantics(
                child: MapMark(
                  shape: MapMarkShape.glyph,
                  color: MapDataColors.underwaterRoute,
                  size: 16,
                  icon: _glyph,
                  semanticsLabel: '',
                ),
              ),
              l10n.insights_map_legend_trackStart,
            ),
        ],
        notes: [
          if (data.unanchored > 0)
            l10n.insights_map_legend_unplacedTracks(data.unanchored),
          if (data.dropped > 0)
            l10n.insights_map_legend_capped(data.routes.length, data.total),
        ],
      ),
    );
  }
}
