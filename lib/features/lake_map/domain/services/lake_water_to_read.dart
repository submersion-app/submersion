import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

/// The water to read [water]'s tiles from (issue #1511): the revision of it
/// downloaded for offline use, as [offline] (the entries kept beside the
/// downloaded archives) lists it, else [water] itself.
///
/// A downloaded revision beats the network even when the published manifest
/// has moved on: it is there without a connection, and the settings offer
/// the update.
LakeWater lakeWaterToRead(LakeWater water, LakePackManifest? offline) {
  for (final copy in offline?.waters ?? const <LakeWater>[]) {
    if (copy.id == water.id) return copy;
  }
  return water;
}

/// The revision of [water]'s archive: the start of its SHA-256, as the tile
/// cache folders and the offline file names carry it.
String lakeRevisionOf(LakeWater water) => water.asset.sha256.substring(0, 12);
