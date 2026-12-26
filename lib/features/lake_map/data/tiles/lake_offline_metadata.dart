import 'dart:convert';

import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

/// The manifest entry of a lake downloaded for offline use, kept beside its
/// archive (issue #1511).
///
/// The published manifest needs the network, so without this a cold start
/// offline could neither find the archive (its name holds the start of the
/// checksum) nor credit the sources its data came from. It is written as a
/// manifest of that one water with the sources it names, so reading it back
/// goes through [LakePackManifest.parse] and all of its checks.
String encodeLakeOfflineMetadata(LakePackManifest manifest, LakeWater water) {
  final credited = {water.sourceId, ?water.shoreSourceId};
  return jsonEncode({
    'schemaVersion': _schemaVersion,
    'release': manifest.release,
    'prototype': manifest.prototype,
    'sources': [
      for (final source in manifest.sources)
        if (credited.contains(source.id)) _source(source),
    ],
    'waters': [_water(water)],
  });
}

/// The manifest schema of what [encodeLakeOfflineMetadata] writes.
const _schemaVersion = 0;

Map<String, Object?> _source(LakeSource source) => {
  'id': source.id,
  'name': source.name,
  'attribution': source.attribution,
  'license': source.license,
  'url': source.url.toString(),
  'licenseUrl': ?source.licenseUrl?.toString(),
};

Map<String, Object?> _water(LakeWater water) => {
  'id': water.id,
  'name': water.name,
  'country': water.country,
  if (water.otherCountries.isNotEmpty) 'countries': water.countries,
  'sourceId': water.sourceId,
  'shoreSourceId': ?water.shoreSourceId,
  'bbox': [
    water.bbox.west,
    water.bbox.south,
    water.bbox.east,
    water.bbox.north,
  ],
  'waterLevelM': water.waterLevelM,
  'sourceDatetime': ?water.sourceDatetime,
  'minZoom': water.minZoom,
  'maxZoom': water.maxZoom,
  'asset': {
    'url': water.asset.url.toString(),
    'size': water.asset.size,
    'sha256': water.asset.sha256,
  },
};
