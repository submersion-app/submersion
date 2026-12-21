import 'package:submersion/features/lake_map/domain/services/lake_pack_captions.dart';

/// Display names for bathymetry source ids (used in provenance captions
/// and satisfying CC-BY attribution for GMRT/EMODnet).
///
/// Lake pack grids (issue #1511) carry
/// `lakepack:<origin source id>:<water id>:<revision>:<water level>`, so
/// the caption names the survey and its licence holder, not the pack.
String bathymetrySourceDisplayName(String id) => switch (id) {
  _ when id.startsWith('lakepack:') => _lakePackCaption(id.split(':')[1]),
  'gmrt' => 'GMRT',
  'emodnet' => 'EMODnet',
  'etopo2022' => 'ETOPO 2022',
  'noaa_dem' => 'NOAA NCEI',
  'swissbathy3d' => 'swissBATHY3D (© swisstopo)',
  _ => id,
};

/// The manifest's caption once one was read in this session; before that
/// (a cached grid after a restart, offline) the one listed here, so every
/// source of the published pack needs an entry.
String _lakePackCaption(String origin) =>
    lakePackSourceCaptions[origin] ??
    switch (origin) {
      'swissbathy3d' => 'swissBATHY3D (© swisstopo)',
      'ktn-woerthersee' => 'Land Kärnten, data.gv.at (CC BY)',
      'viadonau-sga' => 'viadonau, data.gv.at (CC BY 4.0)',
      _ => origin,
    };
