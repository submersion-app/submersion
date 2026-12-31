import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_route_records.dart';
import 'package:submersion/features/insights/presentation/formatters/map_record_labels.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame_points.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/clustered_marks_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/open_chart_dives.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_route_providers.dart';
import 'package:submersion/features/maps/presentation/widgets/map_track_style.dart';
import 'package:submersion/features/trips/presentation/editing/trip_header_card_editor.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Trips layer's id in the catalogue.
const String kTripsLayerId = 'trips';

/// A trip's route line: its width and its dashes.
const double _routeWidth = 3;
final StrokePattern _routePattern = StrokePattern.dashed(
  segments: const [10, 6],
);

/// Where a trip's name sits in its marker box: the marker is below the
/// trip's position (under the marks that sit below left and below right of
/// a site, which a trip with one site shares its position with), so the
/// name hugs the top of the box.
const Alignment _labelInBox = Alignment.topCenter;

/// Each trip's name where it happened, and for a trip with an itinerary
/// the route its boat was scheduled to take: a dashed line from the embark
/// port through the itinerary days to the disembark port (issue #6086).
///
/// Not a second Journey lines layer: journey lines join sites in the order
/// they were dived across the whole log; this names the groups.
class TripsLayer extends InsightsMapLayer {
  const TripsLayer();

  @override
  String get id => kTripsLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.routesAndTrips;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 22;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_trips;

  @override
  Widget buildMapLayer(BuildContext context) => const _TripsMapLayer();

  @override
  Widget buildLegend(BuildContext context) => const _TripsLegend();

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      _TripCard(tripId: key);

  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) => framePointsOf(
    ref.watch(mapTripsProvider),
    (data) => [for (final trip in data.trips) ?trip.labelPoint],
  );
}

class _TripsMapLayer extends ConsumerWidget {
  const _TripsMapLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trips = ref.watch(mapTripsProvider).value?.trips;
    if (trips == null || trips.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    // A name's box follows the diver's text size, so the marks are made
    // again when that changes.
    final extent = MapLabelMark.extentFor(MediaQuery.textScalerOf(context));
    // A single stop is a point, not a route.
    final routes = [
      for (final trip in trips)
        if (trip.routeStops.length >= 2) trip.routeStops,
    ];

    return Stack(
      children: [
        if (routes.isNotEmpty) ...[
          PolylineLayer(
            key: MapTrackStyle.underlayKey,
            polylines: MapTrackStyle.underlay(
              routes,
              strokeWidth: _routeWidth,
              pattern: _routePattern,
            ),
          ),
          // Raw positions, as journey lines are given: flutter_map draws
          // each leg the short way, across the date line when that is it.
          PolylineLayer(
            key: const ValueKey('trip_route_lines'),
            polylines: [
              for (final stops in routes)
                MapTrackStyle.line(
                  points: stops,
                  strokeWidth: _routeWidth,
                  color: MapDataColors.trips,
                  pattern: _routePattern,
                ),
            ],
          ),
        ],
        ClusteredMarksLayer(
          identity: (trips, l10n, extent),
          placement: MapMarkSlot.trips,
          clusterSize: extent,
          marks: [
            for (final trip in trips)
              if (trip.labelPoint case final point?)
                MapMarkSpec(
                  key: trip.id,
                  point: point,
                  size: extent,
                  child: _TripLabel(tripId: trip.id, name: trip.name),
                ),
          ],
          clusterBuilder: (context, keys) {
            final label = l10n.insights_map_cluster_trips(keys.length);
            return MapLabelMark(
              text: label,
              color: MapDataColors.trips,
              alignment: _labelInBox,
              semanticsLabel: l10n.insights_map_semantics_mark(
                l10n.insights_map_layer_trips,
                label,
              ),
            );
          },
        ),
      ],
    );
  }
}

/// One trip's name, watching only whether it is the selected one.
class _TripLabel extends ConsumerWidget {
  const _TripLabel({required this.tripId, required this.name});

  final String tripId;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return MapLabelMark(
      key: ValueKey('trip_label_$tripId'),
      text: name,
      color: MapDataColors.trips,
      alignment: _labelInBox,
      selected: ref.watch(isMapItemSelected(kTripsLayerId, tripId)),
      semanticsLabel: l10n.insights_map_semantics_mark(
        l10n.insights_map_layer_trips,
        name,
      ),
      onTap: () => toggleMapSelection(ref, kTripsLayerId, tripId),
    );
  }
}

class _TripCard extends ConsumerWidget {
  const _TripCard({required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(mapTripsProvider);
    final trip = async.value?.trips.where((t) => t.id == tripId).firstOrNull;
    if (trip == null) {
      return async.hasValue && !async.isLoading
          ? const ClearMapSelection()
          : const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final type = tripTypeName(l10n, trip.type);
    return MapRecordCard(
      title: trip.name,
      facts: [
        if (trip.start != null || trip.end != null)
          units.formatDateRange(trip.start, trip.end, l10n: l10n),
        mapListJoin(l10n, [type, ?trip.vesselName]),
        l10n.insights_map_card_dives(trip.divesInScope),
      ],
      actions: [
        TextButton(
          onPressed: () => context.push('/trips/${trip.id}'),
          child: Text(l10n.insights_map_card_openTrip),
        ),
        // Nothing to list for a trip none of whose dives is in scope.
        if (trip.divesInScope > 0)
          TextButton(
            onPressed: () => openChartDives(
              context,
              ref,
              chart: l10n.insights_map_layer_trips,
              row: trip.name,
              load: (repository, diverId, scope) =>
                  repository.getMapTripDiveIds(
                    tripId: trip.id,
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

class _TripsLegend extends ConsumerWidget {
  const _TripsLegend();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final title = l10n.insights_map_layer_trips;
    return MapLegendBlock.async<MapTrips>(
      title: title,
      value: ref.watch(mapTripsProvider),
      isEmpty: (data) => data.trips.isEmpty && data.unplaced == 0,
      onRetry: () => ref.invalidate(mapTripsProvider),
      data: (data) => MapLegendBlock(
        title: title,
        rows: [
          if (data.trips.isNotEmpty) ...[
            (
              Container(
                width: 20,
                height: 10,
                decoration: BoxDecoration(
                  color: MapDataColors.trips,
                  border: Border.all(color: MapDataColors.outline),
                ),
              ),
              l10n.insights_map_legend_tripName,
            ),
            // Only when a route is drawn: a single stop is a point.
            if (data.trips.any((t) => t.routeStops.length >= 2))
              (const _RouteSwatch(), l10n.insights_map_legend_tripRoute),
          ],
        ],
        notes: [
          if (data.unplaced > 0)
            l10n.insights_map_legend_tripsOffMap(data.unplaced),
        ],
      ),
    );
  }
}

/// Two dashes, as a trip's route is drawn.
class _RouteSwatch extends StatelessWidget {
  const _RouteSwatch();

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < 2; i++)
        Container(
          width: 8,
          height: 3,
          margin: const EdgeInsets.symmetric(horizontal: Spacing.s2),
          color: MapDataColors.trips,
        ),
    ],
  );
}
