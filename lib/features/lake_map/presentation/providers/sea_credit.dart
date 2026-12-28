import 'package:submersion/features/bathymetry/presentation/bathymetry_labels.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';

const String _ccBy4 = 'CC BY 4.0 https://creativecommons.org/licenses/by/4.0/';

LakeSource _source(String id, String name, String license, String url) =>
    LakeSource(
      id: id,
      name: name,
      attribution: bathymetrySourceDisplayName(id),
      license: license,
      url: Uri.parse(url),
    );

/// The bathymetry sources a sea terrain is cut from, in the order a credit
/// names them. What the app's licence page says of each (see
/// `BathymetryAttribution`), as entries for the sources sheet.
final List<LakeSource> _bathymetrySources = [
  _source(
    'gmrt',
    'GMRT (Global Multi-Resolution Topography) synthesis, Lamont-Doherty '
        'Earth Observatory, Columbia University',
    _ccBy4,
    'https://www.gmrt.org',
  ),
  _source(
    'emodnet',
    'EMODnet Bathymetry Digital Terrain Model, European Marine Observation '
        'and Data Network',
    _ccBy4,
    'https://emodnet.ec.europa.eu',
  ),
  _source(
    'etopo2022',
    'NOAA ETOPO 2022 Global Relief Model, NOAA National Centers for '
        'Environmental Information',
    'US public domain',
    'https://www.ncei.noaa.gov',
  ),
  _source(
    'noaa_dem',
    'NOAA NCEI DEM mosaic, NOAA National Centers for Environmental '
        'Information',
    'US public domain',
    'https://www.ncei.noaa.gov',
  ),
  _source(
    'swissbathy3d',
    'swissBATHY3D lake-bed elevation model, Federal Office of Topography',
    'Open government data, free use with source attribution required',
    'https://www.swisstopo.admin.ch',
  ),
];

/// The credit for depth grids from the sources [sourceIds] name: one entry
/// a source, the bathymetry services first in a fixed order, then the
/// surveys of any lake pack grid, so the line does not reshuffle as grids
/// come and go.
///
/// A lake pack grid read from an outdated offline copy of its lake is
/// credited from the entry kept with that copy ([offlineCopy] gives it for
/// a water): the published release may name another survey by now.
///
/// A source without an entry is still named, by what a caption would call
/// it, so that a new one is never drawn uncredited. It has no link to
/// offer, and the sources sheet shows none.
List<LakeSource> seaCreditOf(
  Iterable<String> sourceIds, {
  LakePackManifest? Function(String waterId)? offlineCopy,
}) {
  final ids = sourceIds.toSet();
  final out = <LakeSource>[
    for (final source in _bathymetrySources)
      if (ids.remove(source.id)) source,
  ];
  // One entry an id, which the sources sheet keys its entries by. Never by
  // name: two surveys can share the name of their dataset and still have
  // holders and licences of their own. An entry without an id of its own
  // has its name for one (see [_unnamed]), so two grids of one survey no
  // coverage names are one line.
  final seen = {for (final source in out) source.id};
  for (final id in ids.toList()..sort()) {
    for (final source in _lakePackSources(id, offlineCopy)) {
      if (seen.add(source.id)) out.add(source);
    }
  }
  return out;
}

List<LakeSource> _lakePackSources(
  String gridId,
  LakePackManifest? Function(String waterId)? offlineCopy,
) {
  final other = LakePackCoverage.waterOfOtherArchive(gridId);
  final copy = other == null ? null : offlineCopy?.call(other);
  if (copy != null) {
    final kept = LakePackCoverage.sourcesOfCopyGrid(gridId, copy);
    if (kept.isNotEmpty) return kept;
  }
  final published = LakePackCoverage.sourcesOfGrid(gridId);
  return published.isEmpty ? [_unnamed(gridId)] : published;
}

LakeSource _unnamed(String id) {
  final name = bathymetrySourceDisplayName(id);
  return LakeSource(
    // One entry a survey, whichever of its grids names it.
    id: name,
    name: name,
    attribution: name,
    license: '',
    url: Uri(),
  );
}
