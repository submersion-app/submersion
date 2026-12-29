import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/scene_ground.dart';
import 'package:submersion/features/lake_map/presentation/providers/sea_terrain_providers.dart';

/// What the lake renderer draws a dive site on, so that every screen that
/// opens a site, a dive there or a track there chooses alike: the pack lake
/// it lies in, unless that lake's terrain could not be loaded; else, where
/// the build offers it, the sea terrain of its place.
///
/// Data null where the site keeps what it shows today: the build has no
/// lake map, this device failed to draw it, or the site has neither
/// ground. Loading while the lake, and then the sea ground, are not known:
/// a host waits, since what it would show meanwhile is thrown away. Never
/// an error, as neither question is.
///
/// Not a future: a host has its answer in the frame the last part of it
/// arrives, and a ground is kept while its lake or its site is read again.
final siteSceneGroundProvider = Provider.autoDispose
    .family<AsyncValue<SceneGround?>, String>((ref, siteId) {
      if (!ref.watch(lakeMapOfferedProvider) ||
          ref.watch(lakeRendererUnsupportedProvider)) {
        return const AsyncData(null);
      }
      return _groundOf(
        ref,
        lake: ref.watch(siteLakeProvider(siteId)),
        sea: () => ref.watch(siteSeaGroundProvider(siteId)),
      );
    });

/// [siteSceneGroundProvider] for a bare position: the GPS entry of a dive
/// without a site, or where a track starts. Its host asks only where the
/// lake map is usable, so there is no such test here.
final positionSceneGroundProvider = Provider.autoDispose
    .family<AsyncValue<SceneGround?>, GeoPoint>(
      (ref, position) => _groundOf(
        ref,
        lake: ref.watch(positionLakeProvider(position)),
        sea: () => ref.watch(seaGroundAtProvider(position)),
      ),
    );

/// The order of choice. [sea] is asked only when the lake has answered and
/// is not the ground: a site in a pack lake never reads its depth square
/// for this.
AsyncValue<SceneGround?> _groundOf(
  Ref ref, {
  required AsyncValue<LakeWater?> lake,
  required AsyncValue<SeaGround?> Function() sea,
}) {
  if (!lake.hasValue && !lake.hasError) return const AsyncLoading();
  // The value kept through a reload (the site or the pack changed): the
  // lake would otherwise give way until the reload ends.
  final water = lake.value;
  if (water != null && !ref.watch(lakeTerrainUnavailableProvider(water.id))) {
    return AsyncData(LakeGround(water));
  }
  if (!ref.watch(seaTerrainOfferedProvider)) return const AsyncData(null);
  final ground = sea();
  if (!ground.hasValue && !ground.hasError) return const AsyncLoading();
  return AsyncData(ground.value);
}
