import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/providers/retain_for.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/gps_log/data/repositories/track_geometry_cache_repository.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_track_map_providers.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_route_records.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_providers.dart';
import 'package:submersion/features/nav_track/presentation/widgets/nav_track_polyline_layer.dart';

/// The data of the Insights map's track, route and trip layers (issue
/// #6086). As the map's other providers, plus a tick on the tables these
/// read that the Insights change stream does not follow.

/// The GPS tracks to draw under the Insights filter.
final mapTracksProvider = FutureProvider<MapTracks>((ref) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  ref.invalidateSelfWhen(repository.watchMapRecordChanges());
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  return repository.getMapTracks(diverId: diverId, filter: filter);
});

/// The line of each track in [mapTracksProvider] that has loaded, by track
/// id, from the geometry cache the Tracks pages fill. A track with fewer
/// than two points (deleted since the list was read, or never fixed) has no
/// entry, so the layer skips it and draws the rest. Auto-dispose, so the
/// lines go when no layer draws them.
final mapTrackLinesProvider = Provider.autoDispose<Map<String, MapLine>>((ref) {
  final tracks = ref.watch(mapTracksProvider).value?.tracks ?? const [];
  final lines = <String, MapLine>{};
  for (final track in tracks) {
    final geometry = ref
        .watch(gpsTrackGeometryProvider((track.id, TrackLod.thumbnail)))
        .value;
    if (geometry == null || geometry.length < 2) continue;
    lines[track.id] = [
      for (final p in geometry) LatLng(p.latitude, p.longitude),
    ];
  }
  return lines;
});

/// The underwater tracks to draw under the Insights filter.
final mapRoutesProvider = FutureProvider<MapRoutes>((ref) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  ref.invalidateSelfWhen(repository.watchMapRecordChanges());
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  return repository.getMapRoutes(diverId: diverId, filter: filter);
});

/// The drawn line of each track in [mapRoutesProvider] that has loaded, by
/// track id: the samples its own page draws, with every correction applied
/// (`navTrackDrawnPoints`). A track whose samples give no line maps to an
/// empty list, so it keeps its glyph and has no line. The Underwater tracks
/// and Underwater coverage layers both read this, so both on cost one read.
///
/// Auto-dispose, like the per-track providers it watches: a keep-forever
/// provider here would hold every decoded track for the app's life after
/// the layer was opened once.
final mapRouteLinesProvider = Provider.autoDispose<Map<String, MapLine>>((ref) {
  final routes = ref.watch(mapRoutesProvider).value?.routes ?? const [];
  final lines = <String, MapLine>{};
  for (final route in routes) {
    final track = ref.watch(navTrackByIdProvider(route.id)).value;
    if (track == null) continue;
    lines[route.id] = navTrackDrawnPoints(track);
  }
  return lines;
});

/// The trips to draw under the Insights filter.
final mapTripsProvider = FutureProvider<MapTrips>((ref) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  ref.invalidateSelfWhen(repository.watchMapRecordChanges());
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  return repository.getMapTrips(diverId: diverId, filter: filter);
});
