import 'dart:math' as math;

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/bathymetry/application/bathymetry_providers.dart';
import 'package:submersion/features/bathymetry/application/bathymetry_reset_providers.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/lake_map/data/sea_terrain.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_grid.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_squares.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/scene_ground.dart';

/// Sea sites in the lake renderer: a place with depth data outside the
/// lake pack is drawn like a pack lake. In every build that has the lake
/// map; a build can still leave it out, and then every such place keeps
/// its seascape: `flutter run --dart-define=SEA_TERRAIN=false`.
const seaTerrainFlag = bool.fromEnvironment('SEA_TERRAIN', defaultValue: true);

/// Whether sea sites are drawn in the lake renderer here: [seaTerrainFlag],
/// in a build that has the lake map, on a device that can draw it. Asked
/// at runtime, so a test can switch it.
///
/// A device without Flutter GPU is known before any view was tried (see
/// [lakeRendererAvailableProvider]), and its sea sites go straight to
/// their seascape. Every place with depth data would otherwise start a
/// view only to see it fail, once a session.
final seaTerrainOfferedProvider = Provider<bool>(
  (ref) =>
      seaTerrainFlag &&
      ref.watch(lakeMapOfferedProvider) &&
      ref.watch(lakeRendererAvailableProvider),
);

/// Asks for the depth squares of every sea view of the session; null while
/// the bathymetry cache is not ready.
///
/// One for the session, not one a view: it remembers the provisional grids
/// the cache keeps no row for (see [seaSquareLoader]). The place's own
/// square is read from [bathymetryGridProvider] where that holds it, which
/// it does once anything has asked whether the place has terrain, so
/// opening a view asks the bathymetry services for nothing.
final seaSquareLoaderProvider = Provider<SeaSquareLoader?>((ref) {
  final repository = ref.watch(bathymetryRepositoryProvider);
  if (repository == null) return null;
  return seaSquareLoader(
    getGrid: repository.getGrid,
    hasCachedAnswer: repository.hasCachedAnswer,
    held: (cell) {
      final grid = bathymetryGridProvider(cell);
      if (!ref.exists(grid)) return null;
      final read = ref.read(grid);
      // One being read again is not held: what it shows meanwhile is the
      // answer from before, which a cleared cache no longer stands behind.
      return read.isLoading ? null : read.value;
    },
    generation: () => ref.read(bathymetryCacheGenerationProvider),
  );
});

/// Asks for the sharper patches of every sea view of the session; null
/// while the bathymetry cache is not ready.
final seaPatchLoaderProvider = Provider<SeaPatchSource?>((ref) {
  final repository = ref.watch(bathymetryRepositoryProvider);
  if (repository == null) return null;
  return seaPatchLoader(
    getGridForSpan: repository.getGridForSpan,
    hasCachedAnswer: repository.hasCachedAnswer,
  );
});

/// What the last view of the sea terrain with this id found, when it found
/// no terrain: true when the terrain answered without anything to draw,
/// false when it was out of reach. Kept only while something watches it,
/// so the terrain is tried again the next time a view opens.
final seaTerrainMissNotifierProvider = NotifierProvider.autoDispose
    .family<SeaTerrainMissNotifier, bool?, String>(SeaTerrainMissNotifier.new);

class SeaTerrainMissNotifier extends Notifier<bool?> {
  SeaTerrainMissNotifier(this.groundId);

  final String groundId;

  @override
  bool? build() {
    // Only a change counts: the first report says what was already so when
    // the terrain failed.
    ref.listen(lakeNetworkProvider, (previous, next) {
      final before = previous?.value;
      final now = next.value;
      if (before == null || now == null || now == before) return;
      // In reach again, perhaps. A terrain that did answer, without any
      // data, would only answer the same.
      if (now != NetworkKind.offline && state == false) state = null;
    });
    return null;
  }

  /// Records that a view found no terrain; [blank] when it had answered.
  void report({required bool blank}) => state = blank;
}

/// Whether the sea terrain with this id is known to give nothing to draw:
/// its place then keeps its seascape.
final seaTerrainUnavailableProvider = Provider.autoDispose.family<bool, String>(
  (ref, groundId) =>
      ref.watch(seaTerrainMissNotifierProvider(groundId)) != null,
);

/// The sea ground at a position: there when this build offers sea sites in
/// the lake renderer, the renderer can draw around the position (see
/// [seaTerrainReaches]), the position's own depth square has data (the
/// same grid that decides whether a site has terrain at all, see
/// [bathymetryGridProvider]), and its sea terrain has not failed. Null
/// otherwise, and then the place keeps what it shows today.
final seaGroundAtProvider = FutureProvider.autoDispose
    .family<SeaGround?, GeoPoint>((ref, position) async {
      // Before anything else is read: with the flag off this must cost
      // nothing, not even a look at the grid.
      if (!ref.watch(seaTerrainOfferedProvider)) return null;
      if (!seaTerrainReaches(position)) return null;
      final ground = SeaGround(position);
      if (ref.watch(seaTerrainUnavailableProvider(ground.id))) return null;
      final grid = await ref.watch(
        bathymetryGridProvider(BathymetryRepository.quantize(position)).future,
      );
      return grid == null ? null : ground;
    });

/// [seaGroundAtProvider] for a dive site: at its own position, and none
/// for a site without one.
final siteSeaGroundProvider = FutureProvider.autoDispose
    .family<SeaGround?, String>((ref, siteId) async {
      if (!ref.watch(seaTerrainOfferedProvider)) return null;
      final site = await ref.watch(siteProvider(siteId).future);
      final location = site?.location;
      if (location == null) return null;
      return ref.watch(seaGroundAtProvider(location).future);
    });

/// The diver's own dive sites within [kSeaRoamMeters] of a place: the ones
/// a sea view can show, since its camera goes no further.
final sitesNearProvider = FutureProvider.autoDispose
    .family<List<DiveSite>, GeoPoint>((ref, place) async {
      final sites = await ref.watch(sitesProvider.future);
      final east = kMetersPerDegree * math.cos(place.latitude * math.pi / 180);
      bool near(GeoPoint site) {
        final north = (site.latitude - place.latitude) * kMetersPerDegree;
        // The short way round: a place just east of the antimeridian is
        // near one just west of it.
        var turn = (site.longitude - place.longitude).abs();
        if (turn > 180) turn = 360 - turn;
        return north * north + turn * east * turn * east <=
            kSeaRoamMeters * kSeaRoamMeters;
      }

      return [
        for (final site in sites)
          if (site.location case final location? when near(location)) site,
      ];
    });
