import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_outline.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';

/// Test data for the lake map: two waters, three sources, one outline.
LakeWater lakeWater({
  String id = 'ch-test',
  String name = 'Testsee',
  String country = 'CH',
  String? shoreSourceId,
}) => LakeWater(
  id: id,
  name: name,
  country: country,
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

LakeLocator lakeLocator(LakePackManifest manifest) => LakeLocator(
  manifest: manifest,
  outlines: [
    LakeOutline(
      waterId: 'ch-test',
      name: 'Testsee',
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
