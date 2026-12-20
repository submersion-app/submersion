import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

/// Captions for lake pack sources (issue #1511), from the manifest: each
/// source names its survey and licence holder, and new lakes may bring new
/// ones. Filled by [rememberLakePackCaptions] wherever a manifest is read;
/// read by the bathymetry provenance captions.
final Map<String, String> lakePackSourceCaptions = {};

/// Records the caption of every source of [manifest]. Called wherever a
/// manifest is read, not only when the bathymetry source decides with one:
/// a cached grid is shown without asking any source.
void rememberLakePackCaptions(LakePackManifest manifest) {
  for (final s in manifest.sources) {
    lakePackSourceCaptions[s.id] = '${s.name} (${s.attribution})';
  }
}
