import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/bathymetry/application/bathymetry_reset_providers.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/lake_pack_source.dart';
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

/// Resolves [SceneGround] into what a scene draws on it: loading while a
/// pack lake's tile store or its offline copy are not known yet, an error
/// where the store cannot be read, or where the bathymetry cache a sea
/// terrain reads is missing.
///
/// Not a future: what it waits for is combined as it stands, so a scene
/// has its terrain in the very frame the last of it arrives, and a ground
/// whose parts are already known is resolved at once.
final groundTerrainProvider = Provider.autoDispose
    .family<AsyncValue<GroundTerrain>, SceneGround>(
      (ref, ground) => switch (ground) {
        LakeGround(:final water) => _lakeTerrain(ref, water),
        SeaGround(:final place) => _seaTerrain(ref, place),
      },
    );

AsyncValue<GroundTerrain> _lakeTerrain(Ref ref, LakeWater water) {
  final repositoryAsync = ref.watch(lakeTileRepositoryProvider);
  // A copy downloaded for offline use is read instead of the published
  // archive, whatever its revision (see [lakeToDraw]). Waited for: the view
  // would read over the network first, or start over and lose the camera
  // once the copy is known. One that cannot be read is no copy.
  final copyAsync = ref.watch(offlineLakeCopyProvider(water.id));
  final published = ref.watch(lakePackManifestProvider).value;
  final repository = repositoryAsync.value;
  if (repository == null && repositoryAsync.hasError) {
    return AsyncError(repositoryAsync.error!, repositoryAsync.stackTrace!);
  }
  if (repository == null || !copyAsync.hasSettled) return const AsyncLoading();
  final copy = copyAsync.value;
  final read = lakeToDraw(water, copy);
  final credit = ValueNotifier(
    lakeCreditOf(water, published: published, copy: copy),
  );
  ref.onDispose(credit.dispose);
  return AsyncData(
    GroundTerrain(
      world: lakeTerrainOf(
        read,
        readTile: (z, x, y) => repository.tile(read, z, x, y),
        rejectTile: (z, x, y) => repository.forget(read, z, x, y),
      ),
      credit: credit,
      water: read,
    ),
  );
}

AsyncValue<GroundTerrain> _seaTerrain(Ref ref, GeoPoint place) {
  final load = ref.watch(seaSquareLoaderProvider);
  final loadPatch = ref.watch(seaPatchLoaderProvider);
  if (load == null || loadPatch == null) {
    return AsyncError(
      StateError('the bathymetry cache is not ready'),
      StackTrace.current,
    );
  }
  // A view holds the grids it opened with. Once the diver has the map data
  // cleared or read again, the terrain is another revision of the place,
  // and a scene still mounted starts a view on the new depths.
  final generation = ref.watch(bathymetryCacheGenerationProvider);
  final credit = ValueNotifier<List<LakeSource>>(const []);
  // Two views of one place (the card on the site page and the full screen)
  // hold grids of their own: the credit names what either draws.
  //
  // Kept with this resolution of the ground. Were the loaders ever built
  // again under a running view, its tiles would go on reporting to the
  // resolution they were opened from, and the new credit would stay empty
  // until that view opened tiles anew. Only a cleared cache rebuilds this
  // today, and then the terrain is another revision: the view starts over.
  final sourcesByView = <Object, Set<String>>{};
  var disposed = false;
  ref.onDispose(() {
    disposed = true;
    credit.dispose();
  });
  var writing = false;
  late final void Function() write;
  // Not at once: a view closes its tiles from its own dispose, while the
  // widget tree is locked, and another scene of the same place may be
  // showing this credit.
  void schedule() {
    if (writing || disposed) return;
    writing = true;
    scheduleMicrotask(write);
  }

  // What a lake pack grid is credited with can be known only after the
  // grid is drawn: the coverage, read after a cached grid, and the entry
  // kept with an outdated offline copy, which is credited from there as
  // the seascape's caption credits it. The credit is written again when
  // either arrives.
  var followsCoverage = false;
  final copiesAwaited = <String>{};
  LakePackManifest? offlineCopy(String waterId) {
    final provider = offlineLakeCopyProvider(waterId);
    final copy = ref.read(provider);
    if (!copy.hasValue && !copy.hasError && copiesAwaited.add(waterId)) {
      // A copy that cannot be read is no copy: what is published stands.
      unawaited(
        ref
            .read(provider.future)
            .then<void>((_) => schedule(), onError: (Object _) {}),
      );
    }
    return copy.value;
  }

  write = () {
    writing = false;
    if (disposed) return;
    final ids = {for (final ids in sourcesByView.values) ...ids};
    if (!followsCoverage &&
        ids.any((id) => id.startsWith(LakePackSource.gridSourcePrefix))) {
      followsCoverage = true;
      // Only once a lake pack grid is drawn: a view of the open sea has no
      // use for the coverage.
      ref.listen(lakeLocatorProvider, (_, _) => schedule());
    }
    final now = seaCreditOf(ids, offlineCopy: offlineCopy);
    if (!listEquals(now, credit.value)) credit.value = now;
  };

  return AsyncData(
    GroundTerrain(
      world: seaTerrainOf(
        place,
        load: load,
        loadPatch: loadPatch,
        generation: generation,
        onSources: (view, sourceIds) {
          // A view can outlive the provider that built its terrain.
          if (disposed) return;
          if (sourceIds.isEmpty) {
            sourcesByView.remove(view);
          } else {
            sourcesByView[view] = sourceIds;
          }
          schedule();
        },
      ),
      credit: credit,
    ),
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
///
/// A view that could not start counts for every view only on a device
/// without Flutter GPU, as on the lake map's own page (issue #6005). Any
/// other failed start may work the next time, and the flag hides every
/// lake and every sea site until the app is started again: it is this
/// ground's miss.
void reportGroundStatus(
  WidgetRef ref,
  SceneGround ground,
  GroundTerrain drawn,
  LakeViewStatus status,
) {
  if (status == LakeViewStatus.unsupported &&
      !ref.read(lakeRendererAvailableProvider)) {
    ref.read(lakeRendererUnsupportedProvider.notifier).state = true;
    return;
  }
  if (status != LakeViewStatus.failed &&
      status != LakeViewStatus.empty &&
      status != LakeViewStatus.unsupported) {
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
