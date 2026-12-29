import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/application/lake_offline_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_offline_store.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_outline.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
import 'package:submersion/features/lake_map/presentation/providers/ground_terrain.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_browse_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_world.dart';

/// Test data for the lake map: two waters, three sources, one outline.
LakeWater lakeWater({
  String id = 'ch-test',
  String name = 'Testsee',
  String country = 'CH',
  List<String> otherCountries = const [],
  String? shoreSourceId,
}) => LakeWater(
  id: id,
  name: name,
  country: country,
  otherCountries: otherCountries,
  sourceId: 'bathy',
  shoreSourceId: shoreSourceId,
  bbox: const LakeBbox(west: 9.0, south: 47.0, east: 9.1, north: 47.1),
  waterLevelM: 400,
  minZoom: 10,
  maxZoom: 17,
  asset: LakePackAsset(
    url: Uri.parse('https://example.org/$id.pmtiles'),
    size: 1,
    sha256: 'a' * 64,
  ),
);

LakeSource lakeSource(String id, String attribution) => LakeSource(
  id: id,
  name: id,
  attribution: attribution,
  license: 'OGD',
  url: Uri.parse('https://example.org/$id'),
);

LakePackManifest lakeManifest({List<LakeWater>? waters}) => LakePackManifest(
  schemaVersion: 0,
  release: 'v0',
  prototype: true,
  sources: [
    lakeSource('bathy', 'Survey A'),
    lakeSource('shore', 'Survey B'),
    lakeSource('other', 'Survey C'),
  ],
  waters:
      waters ??
      [
        lakeWater(shoreSourceId: 'shore'),
        lakeWater(id: 'ch-alpha', name: 'Alphasee'),
      ],
);

/// The entry kept beside an offline copy of [water], crediting
/// [attribution].
LakePackManifest lakeCopy(LakeWater water, {String attribution = 'Survey A'}) =>
    lakeManifest(
      waters: [water],
    ).copyWith(sources: [lakeSource(water.sourceId, attribution)]);

LakeLocator lakeLocator(LakePackManifest manifest, {String name = 'Testsee'}) =>
    LakeLocator(
      manifest: manifest,
      outlines: [
        LakeOutline(
          waterId: 'ch-test',
          name: name,
          polygons: [
            LakePolygon(
              outer: const [
                GeoPoint(47.0, 9.0),
                GeoPoint(47.0, 9.1),
                GeoPoint(47.1, 9.1),
                GeoPoint(47.1, 9.0),
                GeoPoint(47.0, 9.0),
              ],
            ),
          ],
        ),
      ],
    );

/// Lake pack coverage fixed for a test: [locator] (null for none known),
/// and no fetch of the published release, so no request leaves the test.
class FixedLakeCoverage extends LakeCoverageNotifier {
  FixedLakeCoverage(this.locator);

  final LakeLocator? locator;

  @override
  Future<LakeLocator?> build() async => locator;

  @override
  void refreshIfDue({bool retryNow = false}) {}

  @override
  Future<void> refresh({bool retryNow = false}) async {}
}

/// Coverage of [manifest] known on the device, or none for null.
Override lakeCoverage(LakePackManifest? manifest) =>
    lakeLocatorProvider.overrideWith(
      () => FixedLakeCoverage(manifest == null ? null : lakeLocator(manifest)),
    );

/// Makes the lake renderer fail at once, as on a device without Flutter
/// GPU, for the rest of the test. The real failure goes through a static
/// future that an earlier test in the isolate can leave pending, so a
/// bundled run would never see it.
void withoutFlutterGpu() {
  final previous = LakeTerrainView.initializeRenderer;
  LakeTerrainView.initializeRenderer = () async =>
      throw UnsupportedError('no Flutter GPU in tests');
  addTearDown(() => LakeTerrainView.initializeRenderer = previous);
}

/// Keeps the lake renderer preparing for the rest of the test: neither
/// drawing nor known to be unsupported.
void withRendererLoading() {
  final previous = LakeTerrainView.initializeRenderer;
  LakeTerrainView.initializeRenderer = () => Completer<void>().future;
  addTearDown(() => LakeTerrainView.initializeRenderer = previous);
}

/// What a view of [water] is given to draw, for a test that plays the
/// view's part and reports a status.
GroundTerrain drawnLake(LakeWater water) => GroundTerrain(
  world: lakeTerrainOf(
    water,
    readTile: (z, x, y) async => null,
    rejectTile: (z, x, y) async {},
  ),
  credit: ValueNotifier(const []),
  water: water,
);

/// Offline downloads that only record what a row asked for.
class RecordingLakeDownloads extends LakeDownloadsNotifier {
  RecordingLakeDownloads([this.initial = const {}]);

  final Map<String, LakeDownloadProgress> initial;
  final List<String> calls = [];

  @override
  Map<String, LakeDownloadProgress> build() => initial;

  @override
  Future<LakeDownloadFailure?> download(LakeWater water) async {
    calls.add('download ${water.id}');
    return null;
  }

  @override
  void cancel(String waterId) => calls.add('cancel $waterId');

  @override
  Future<bool> remove(LakeWater water) async {
    calls.add('remove ${water.id}');
    return true;
  }
}

/// Overrides for a lake list over [manifest] (null for no pack) with the
/// given offline copies and stopped downloads, and no request leaving the
/// test.
List<Override> lakeListOverrides(
  LakePackManifest? manifest, {
  Map<String, LakeOfflineState> offline = const {},
  Map<String, int> partial = const {},
  Map<String, int> siteCounts = const {},
  // What a row that starts no check of the lake pack reads; as [offline]
  // and [partial] when not given.
  Map<String, LakeOfflineState>? knownOffline,
  Map<String, int>? knownPartial,
  RecordingLakeDownloads? downloads,
  // What the lake screens read, when it is not simply [manifest]: a load
  // that never ends, or one that fails.
  Future<LakePackManifest?> Function()? screen,
}) => [
  lakeScreenManifestProvider.overrideWith(
    (ref) => screen == null ? Future.value(manifest) : screen(),
  ),
  lakePackManifestProvider.overrideWith((ref) async => manifest),
  lakeOfflineLakesProvider.overrideWith((ref) async => offline),
  lakePartialDownloadsProvider.overrideWith((ref) async => partial),
  lakeKnownOfflineLakesProvider.overrideWith(
    (ref) async => knownOffline ?? offline,
  ),
  lakeKnownPartialDownloadsProvider.overrideWith(
    (ref) async => knownPartial ?? partial,
  ),
  lakeSiteCountsProvider.overrideWith((ref) async => siteCounts),
  lakeDownloadsProvider.overrideWith(
    () => downloads ?? RecordingLakeDownloads(),
  ),
];
