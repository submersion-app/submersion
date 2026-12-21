import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';

/// Display names for bathymetry source ids (used in provenance captions
/// and satisfying CC-BY attribution for GMRT/EMODnet).
///
/// Lake pack grids (issue #1511) carry
/// `lakepack:<origin source id>:<water id>:<revision>`, so the caption names
/// the survey and its licence holder, not the pack: from the coverage kept on
/// the device as soon as it is read, so a grid served from the cache is
/// captioned too, with the known sources as a fallback before that.
String bathymetrySourceDisplayName(String id) => switch (id) {
  _ when id.startsWith('lakepack:') => _lakePackCaption(id.split(':')[1]),
  'gmrt' => 'GMRT',
  'emodnet' => 'EMODnet',
  'etopo2022' => 'ETOPO 2022',
  'noaa_dem' => 'NOAA NCEI',
  'swissbathy3d' => 'swissBATHY3D (© swisstopo)',
  _ => id,
};

String _lakePackCaption(String origin) =>
    LakePackCoverage.captionOf(origin) ??
    switch (origin) {
      'swissbathy3d' => 'swissBATHY3D (© swisstopo)',
      'ktn-woerthersee' => 'Land Kärnten, data.gv.at (CC BY)',
      _ => origin,
    };
