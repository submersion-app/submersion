/// Display names for bathymetry source ids (used in provenance captions
/// and satisfying CC-BY attribution for GMRT/EMODnet).
///
/// Lake pack grids (issue #1511) carry `lakepack:<origin source id>`, so the
/// caption names the survey and its licence holder, not the pack.
String bathymetrySourceDisplayName(String id) => switch (id) {
  'lakepack:swissbathy3d' => 'swissBATHY3D (© swisstopo)',
  'lakepack:ktn-woerthersee' => 'Land Kärnten, data.gv.at (CC BY)',
  _ when id.startsWith('lakepack:') => id.substring('lakepack:'.length),
  'gmrt' => 'GMRT',
  'emodnet' => 'EMODnet',
  'etopo2022' => 'ETOPO 2022',
  'noaa_dem' => 'NOAA NCEI',
  'swissbathy3d' => 'swissBATHY3D (© swisstopo)',
  _ => id,
};
