import 'package:flutter/foundation.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/sea_terrain.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_world.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/scene_ground.dart';
import 'package:submersion/features/lake_map/presentation/providers/sea_credit.dart';
import 'package:submersion/features/lake_map/presentation/providers/sea_terrain_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_world.dart';

/// What a scene draws on its ground: the terrain, the credit for it, and,
/// for a pack lake, the archive it reads.
class GroundTerrain {
  const GroundTerrain({required this.world, required this.credit, this.water});

  final TerrainWorld world;

  /// The sources of what is drawn. A lake's are fixed with its archive; at
  /// sea they follow the grids the open views hold.
  final ValueListenable<List<LakeSource>> credit;

  /// The water a lake view reads: the published one, or an offline copy of
  /// another revision (see [lakeToDraw]). Null at sea.
  final LakeWater? water;
}

/// Resolves [SceneGround] into what a scene draws on it. Null while a pack
/// lake's tile store is not ready; an error where it cannot be read, or
/// where the bathymetry cache a sea terrain reads is missing.
final groundTerrainProvider = FutureProvider.autoDispose
    .family<GroundTerrain?, SceneGround>(
      (ref, ground) => switch (ground) {
        LakeGround(:final water) => _lakeTerrain(ref, water),
        SeaGround(:final place) => _seaTerrain(ref, place),
      },
    );

Future<GroundTerrain?> _lakeTerrain(Ref ref, LakeWater water) async {
  // Everything is watched before the first wait: a provider that is built
  // again meanwhile leaves this run with a ref it may no longer use.
  final repositoryFuture = ref.watch(lakeTileRepositoryProvider.future);
  // A copy downloaded for offline use is read instead of the published
  // archive, whatever its revision (see [lakeToDraw]). Waited for: the view
  // would read over the network first, or start over and lose the camera
  // once the copy is known. One that cannot be read is no copy.
  final copyFuture = ref
      .watch(offlineLakeCopyProvider(water.id).future)
      .then<LakePackManifest?>((copy) => copy, onError: (Object _) => null);
  final published = ref.watch(lakePackManifestProvider).value;
  final credit = ValueNotifier<List<LakeSource>>(const []);
  ref.onDispose(credit.dispose);

  final repository = await repositoryFuture;
  final copy = await copyFuture;
  if (repository == null || !ref.mounted) return null;
  final read = lakeToDraw(water, copy);
  credit.value = lakeCreditOf(water, published: published, copy: copy);
  return GroundTerrain(
    world: lakeTerrainOf(
      read,
      readTile: (z, x, y) => repository.tile(read, z, x, y),
      rejectTile: (z, x, y) => repository.forget(read, z, x, y),
    ),
    credit: credit,
    water: read,
  );
}

Future<GroundTerrain?> _seaTerrain(Ref ref, GeoPoint place) async {
  final load = ref.watch(seaSquareLoaderProvider);
  final loadPatch = ref.watch(seaPatchLoaderProvider);
  if (load == null || loadPatch == null) {
    throw StateError('the bathymetry cache is not ready');
  }
  final credit = ValueNotifier<List<LakeSource>>(const []);
  // Two views of one place (the card on the site page and the full screen)
  // hold grids of their own: the credit names what either draws.
  final sourcesByView = <Object, Set<String>>{};
  var disposed = false;
  ref.onDispose(() {
    disposed = true;
    credit.dispose();
  });
  return GroundTerrain(
    world: seaTerrainOf(
      place,
      load: load,
      loadPatch: loadPatch,
      onSources: (view, sourceIds) {
        // A view can outlive the provider that built its terrain.
        if (disposed) return;
        if (sourceIds.isEmpty) {
          sourcesByView.remove(view);
        } else {
          sourcesByView[view] = sourceIds;
        }
        final now = seaCreditOf({
          for (final ids in sourcesByView.values) ...ids,
        });
        if (!listEquals(now, credit.value)) credit.value = now;
      },
    ),
    credit: credit,
  );
}

/// Loads a failed [groundTerrainProvider] again, down to its source: a
/// provider keeps the error it ended in.
void retryGroundTerrain(WidgetRef ref, SceneGround ground) {
  if (ground is LakeGround) {
    // The repository waits on the cache and the offline store, and an
    // error there would come back unchanged.
    ref
      ..invalidate(lakeTileCacheProvider)
      ..invalidate(lakeOfflineStoreProvider)
      ..invalidate(lakeTileRepositoryProvider);
  }
  ref.invalidate(groundTerrainProvider(ground));
}

/// Records what a view of [ground] reported: a device that cannot draw at
/// all, for every view from now on; a terrain that would not load or had
/// nothing to draw, for this ground, so its host shows what it has without
/// the lake renderer. [drawn] is what that view was given.
void reportGroundStatus(
  WidgetRef ref,
  SceneGround ground,
  GroundTerrain drawn,
  LakeViewStatus status,
) {
  if (status == LakeViewStatus.unsupported) {
    ref.read(lakeRendererUnsupportedProvider.notifier).state = true;
    return;
  }
  if (status != LakeViewStatus.failed && status != LakeViewStatus.empty) {
    return;
  }
  final blank = status == LakeViewStatus.empty;
  switch (ground) {
    case LakeGround(:final water):
      ref
          .read(lakeTerrainMissNotifierProvider(water.id).notifier)
          .report(drawn.water ?? water, blank: blank);
    case SeaGround():
      ref
          .read(seaTerrainMissNotifierProvider(ground.id).notifier)
          .report(blank: blank);
  }
}
