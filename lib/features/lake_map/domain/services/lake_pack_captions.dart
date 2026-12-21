import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

/// Captions for lake pack sources (issue #1511), from the manifest: each
/// source names its survey and licence holder, and new lakes may bring new
/// ones. Filled by [rememberLakePackCaptions] wherever a manifest is read;
/// read by the bathymetry provenance captions.
final Map<String, String> lakePackSourceCaptions = {};

/// The sources themselves, by id, for the source sheet a caption opens
/// (issue #6003). Filled with [lakePackSourceCaptions].
final Map<String, LakeSource> lakePackSources = {};

/// The source ids of each water, by water id: its survey and, when it has
/// one, the survey of its shore ring.
final Map<String, List<String>> lakePackWaterSourceIds = {};

/// Records the caption of every source of [manifest]. Called wherever a
/// manifest is read, not only when the bathymetry source decides with one:
/// a cached grid is shown without asking any source.
void rememberLakePackCaptions(LakePackManifest manifest) {
  for (final s in manifest.sources) {
    lakePackSourceCaptions[s.id] = '${s.name} (${s.attribution})';
    lakePackSources[s.id] = s;
  }
  for (final w in manifest.waters) {
    lakePackWaterSourceIds[w.id] = [w.sourceId, ?w.shoreSourceId];
  }
}

/// The sources of a lake pack grid, from its id
/// `lakepack:<origin source id>:<water id>:<revision>`: the origin source
/// first, as the caption names it, then the water's other sources when the
/// manifest still builds the water from that origin. Empty for any other
/// grid; a source no manifest read so far has named is left out.
List<LakeSource> lakePackSourcesOfGrid(String gridId) {
  final parts = gridId.split(':');
  if (parts.length < 2 || parts.first != 'lakepack') return const [];
  final origin = parts[1];
  final water = parts.length > 2 ? lakePackWaterSourceIds[parts[2]] : null;
  final ids = {origin, if (water != null && water.first == origin) ...water};
  return [for (final id in ids) ?lakePackSources[id]];
}
