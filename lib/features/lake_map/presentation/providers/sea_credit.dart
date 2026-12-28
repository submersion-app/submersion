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
    'GMRT (Global Multi-Resolution Topography) synthesis',
    _ccBy4,
    'https://www.gmrt.org',
  ),
  _source(
    'emodnet',
    'EMODnet Bathymetry Digital Terrain Model',
    _ccBy4,
    'https://emodnet.ec.europa.eu',
  ),
  _source(
    'etopo2022',
    'NOAA ETOPO 2022 Global Relief Model',
    'US public domain',
    'https://www.ncei.noaa.gov',
  ),
  _source(
    'noaa_dem',
    'NOAA NCEI DEM mosaic',
    'US public domain',
    'https://www.ncei.noaa.gov',
  ),
  _source(
    'swissbathy3d',
    'swissBATHY3D lake-bed elevation model',
    'Open government data, free use with source attribution required',
    'https://www.swisstopo.admin.ch',
  ),
];

/// The credit for depth grids from the sources [sourceIds] name: one entry
/// a source, the bathymetry services first in a fixed order, then the
/// surveys of any lake pack grid, so the line does not reshuffle as grids
/// come and go.
///
/// A source without an entry is still named, by its id, so that a new one
/// is never drawn uncredited.
List<LakeSource> seaCreditOf(Iterable<String> sourceIds) {
  final ids = sourceIds.toSet();
  final out = <LakeSource>[
    for (final source in _bathymetrySources)
      if (ids.remove(source.id)) source,
  ];
  final seen = {for (final source in out) source.id};
  for (final id in ids.toList()..sort()) {
    final sources = LakePackCoverage.sourcesOfGrid(id);
    for (final source in sources.isEmpty ? [_unnamed(id)] : sources) {
      if (seen.add(source.id)) out.add(source);
    }
  }
  return out;
}

LakeSource _unnamed(String id) {
  final name = bathymetrySourceDisplayName(id);
  return LakeSource(
    id: id,
    name: name,
    attribution: name,
    license: '',
    url: Uri(),
  );
}
