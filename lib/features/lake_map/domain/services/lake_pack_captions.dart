import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

/// Captions for lake pack sources (issue #1511), from the manifest: each
/// source names its survey and licence holder, and new lakes may bring new
/// ones. Filled by [registerLakePackCaptions] whenever a manifest is read;
/// read by the bathymetry provenance captions.
final Map<String, String> lakePackSourceCaptions = {};

/// Takes the captions of every source in [manifest].
void registerLakePackCaptions(LakePackManifest manifest) {
  for (final s in manifest.sources) {
    lakePackSourceCaptions[s.id] = '${s.name} (${s.attribution})';
  }
}
