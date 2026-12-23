import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/features/bathymetry/presentation/terrain_imagery_providers.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/data/imagery/lake_imagery_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_mesh_pool.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// A lake pack water by its id; null when the manifest has no such water
/// (renamed or dropped in a newer release) or no pack is published.
final lakeWaterProvider = FutureProvider.autoDispose.family<LakeWater?, String>(
  (ref, id) async {
    final manifest = await ref.watch(lakeScreenManifestProvider.future);
    if (manifest == null) return null;
    for (final water in manifest.waters) {
      if (water.id == id) return water;
    }
    return null;
  },
  retry: (_, _) => null,
);

/// The diver's own dive sites in a water: inside its outline or within the
/// shore tolerance. Decided from the coverage known on the device
/// ([lakeLocatorProvider]), like the site's own lake, so a site's lake view
/// never waits for the network for them.
final lakeSitesProvider = FutureProvider.autoDispose
    .family<List<DiveSite>, String>((ref, waterId) async {
      final locator = await ref.watch(lakeLocatorProvider.future);
      if (locator == null) return const [];
      final sites = await ref.watch(sitesProvider.future);
      return [
        for (final site in sites)
          if (site.location case final location?)
            if (locator.waterAt(location)?.id == waterId) site,
      ];
    });

/// The credit line of a water's data: its survey and, when it has one, the
/// survey of its shore ring, from the manifest's sources.
List<LakeSource> lakeSourcesOf(LakePackManifest manifest, LakeWater water) {
  final ids = {water.sourceId, ?water.shoreSourceId};
  return [
    for (final source in manifest.sources)
      if (ids.contains(source.id)) source,
  ];
}

/// How the lake map's drag gestures turn and move the view. Stored per
/// device, since the habit belongs to the hand on that screen.
class LakeMapControls {
  const LakeMapControls({
    this.invertX = true,
    this.invertY = true,
    this.invertGrab = false,
  });

  /// Reverse left/right and up/down when looking around. Reversed is the
  /// default: testers in the spike found it more natural (the content
  /// follows the finger).
  final bool invertX;
  final bool invertY;

  /// Reverse the map grab (two fingers, middle mouse button). Not reversed
  /// by default: the map follows the fingers like a grabbed sheet.
  final bool invertGrab;

  LakeMapControls copyWith({bool? invertX, bool? invertY, bool? invertGrab}) =>
      LakeMapControls(
        invertX: invertX ?? this.invertX,
        invertY: invertY ?? this.invertY,
        invertGrab: invertGrab ?? this.invertGrab,
      );
}

class LakeMapControlsNotifier extends Notifier<LakeMapControls> {
  static const _invertX = 'lake_map_invert_x';
  static const _invertY = 'lake_map_invert_y';
  static const _invertGrab = 'lake_map_invert_grab';

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  LakeMapControls build() {
    const defaults = LakeMapControls();
    final prefs = _prefs;
    return LakeMapControls(
      invertX: prefs.getBool(_invertX) ?? defaults.invertX,
      invertY: prefs.getBool(_invertY) ?? defaults.invertY,
      invertGrab: prefs.getBool(_invertGrab) ?? defaults.invertGrab,
    );
  }

  /// The writes of earlier updates: each update writes once they are done,
  /// so a quick change is never overtaken by an earlier one that lands late.
  Future<void> _writes = Future<void>.value();

  Future<void> update(LakeMapControls controls) {
    state = controls;
    final prefs = _prefs;
    final done = _writes.then((_) async {
      await prefs.setBool(_invertX, controls.invertX);
      await prefs.setBool(_invertY, controls.invertY);
      await prefs.setBool(_invertGrab, controls.invertGrab);
    });
    // A failed write must not stop the later ones.
    _writes = done.then<void>((_) {}, onError: (Object _) {});
    return done;
  }
}

final lakeMapControlsNotifierProvider =
    NotifierProvider<LakeMapControlsNotifier, LakeMapControls>(
      LakeMapControlsNotifier.new,
    );

/// Map tiles in the diver's map style for the lake terrain's imagery
/// surface, the style the 3D seascape drapes too. A style change is a new
/// client, which the running lake view swaps in without rebuilding.
///
/// Null for the nautical style: its ocean chart has no data inland and
/// answers a lake with "Map data not yet available" tiles, so the lake
/// terrain keeps its depth colours there.
final lakeImageryClientProvider = Provider.autoDispose<LakeImageryClient?>((
  ref,
) {
  final style = ref.watch(settingsProvider.select((s) => s.mapStyle));
  if (style == MapStyle.nautical) return null;
  return LakeImageryClient(ref.watch(terrainImageryHttpClientProvider), style);
});

/// Worker isolates for lake tile meshes, one pool for the app's lifetime and
/// every lake view, so switching lakes leaves no idle isolates behind. Two
/// on a phone, up to three on a desktop with cores to spare. Null where no
/// pool can start; the builds then run one isolate each.
final lakeMeshPoolProvider = FutureProvider<TileMeshPool?>((ref) async {
  final size = HostPlatform.isMobile
      ? 2
      : math.max(1, math.min(3, HostPlatform.numberOfProcessors - 2));
  try {
    final pool = await TileMeshPool.start(size);
    ref.onDispose(pool.close);
    return pool;
  } on Object {
    return null;
  }
});
