import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/providers/retain_for.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/gps_log/data/repositories/track_geometry_cache_repository.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_track_map_providers.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_route_records.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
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
  final filter = ref.watch(insightsMapFilterProvider);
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

/// Whether a line of [mapTracksProvider]'s tracks is still loading for the
/// first time: until none is, the layer's extent is not known.
final mapTrackLinesPendingProvider = Provider.autoDispose<bool>((ref) {
  final tracks = ref.watch(mapTracksProvider).value?.tracks ?? const [];
  var pending = false;
  // Every track is watched, not only the first one found loading, so this
  // answers again whichever line arrives.
  for (final track in tracks) {
    final geometry = ref.watch(
      gpsTrackGeometryProvider((track.id, TrackLod.thumbnail)),
    );
    if (!geometry.hasValue && !geometry.hasError) pending = true;
  }
  return pending;
});

/// The underwater tracks to draw under the Insights filter.
final mapRoutesProvider = FutureProvider<MapRoutes>((ref) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsMapFilterProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  ref.invalidateSelfWhen(repository.watchMapRecordChanges());
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  return repository.getMapRoutes(diverId: diverId, filter: filter);
});

/// The drawn line of each track in [mapRoutesProvider] that has loaded, by
/// track id: the samples its own page draws, with every correction applied
/// (`navTrackDrawnPoints`). A track whose samples give no line maps to an
/// empty list, so it keeps its glyph and has no line; so does one that
/// cannot be read or is gone. A track with no entry is still loading. The
/// Underwater tracks and Underwater coverage layers both read this, so both
/// on cost one read.
///
/// Auto-dispose, like the per-track providers it watches: a keep-forever
/// provider here would hold every decoded track for the app's life after
/// the layer was opened once.
final mapRouteLinesProvider = Provider.autoDispose<Map<String, MapLine>>((ref) {
  final routes = ref.watch(mapRoutesProvider).value?.routes ?? const [];
  final lines = <String, MapLine>{};
  for (final route in routes) {
    final line = ref.watch(_mapRouteLineProvider(route.id));
    if (line != null) lines[route.id] = line;
  }
  return lines;
});

/// One underwater track's drawn line, or null until the track has loaded.
/// A track that failed to load, or was deleted since the list was read,
/// has loaded with nothing to draw: an empty line, never null, so a layer
/// can tell it from one still on its way. Its own provider so the
/// corrections are applied once per track: the map above is rebuilt each
/// time one more track arrives, and would otherwise correct every earlier
/// track's samples again.
final _mapRouteLineProvider = Provider.autoDispose.family<MapLine?, String>((
  ref,
  id,
) {
  final loaded = ref.watch(navTrackByIdProvider(id));
  final track = loaded.value;
  if (track != null) return navTrackDrawnPoints(track);
  return loaded.hasValue || loaded.hasError ? const [] : null;
});

/// The trips to draw under the Insights filter.
final mapTripsProvider = FutureProvider<MapTrips>((ref) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsMapFilterProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  ref.invalidateSelfWhen(repository.watchMapRecordChanges());
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  return repository.getMapTrips(diverId: diverId, filter: filter);
});
