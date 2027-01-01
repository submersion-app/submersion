/// The groups a chart preset's switches are shown in, in editor order.
enum ChartPresetGroup {
  standard,
  decompression,
  gasAnalysis,
  gradientFactor,
  markers,
}

/// Every on/off choice a chart preset holds (issue #5504), each named once.
///
/// The order is the order the preset editor lists them in, group by group.
/// A value's [name] is its key in a stored preset, so a value is never
/// renamed; a new one is added at the end of its group, with a line in each
/// of the bindings that map a switch to its settings field, its chart state
/// field and its label (the compiler asks for all three).
enum ChartPresetSwitch {
  // Standard metrics.
  temperature(ChartPresetGroup.standard),
  pressure(ChartPresetGroup.standard),
  estimatedTankPressure(ChartPresetGroup.standard),
  heartRate(ChartPresetGroup.standard),
  sac(ChartPresetGroup.standard),
  buoyancy(ChartPresetGroup.standard),
  aveloBuoyancy(ChartPresetGroup.standard),
  aveloGasRemaining(ChartPresetGroup.standard),
  computerRmv(ChartPresetGroup.standard),
  trim(ChartPresetGroup.standard),
  events(ChartPresetGroup.standard),
  photoMarkers(ChartPresetGroup.standard),

  // Decompression.
  ceiling(ChartPresetGroup.decompression),
  decoZone(ChartPresetGroup.decompression),
  decoStops(ChartPresetGroup.decompression),
  ascentRateColors(ChartPresetGroup.decompression),
  ascentRateLine(ChartPresetGroup.decompression),
  ndl(ChartPresetGroup.decompression),
  tts(ChartPresetGroup.decompression),
  gtr(ChartPresetGroup.decompression),
  cns(ChartPresetGroup.decompression),
  otu(ChartPresetGroup.decompression),

  // Gas analysis.
  ppO2(ChartPresetGroup.gasAnalysis),
  ppN2(ChartPresetGroup.gasAnalysis),
  ppHe(ChartPresetGroup.gasAnalysis),
  counterdiffusion(ChartPresetGroup.gasAnalysis),
  gasDensity(ChartPresetGroup.gasAnalysis),
  o2Cells(ChartPresetGroup.gasAnalysis),

  // Gradient factors.
  gf(ChartPresetGroup.gradientFactor),
  surfaceGf(ChartPresetGroup.gradientFactor),
  meanDepth(ChartPresetGroup.gradientFactor),

  // Markers.
  maxDepthMarker(ChartPresetGroup.markers),
  pressureMarkers(ChartPresetGroup.markers),
  gasSwitchMarkers(ChartPresetGroup.markers),
  lateGasSwitches(ChartPresetGroup.markers),
  gasTimeline(ChartPresetGroup.markers);

  const ChartPresetSwitch(this.group);

  final ChartPresetGroup group;

  /// The key this switch is stored under in a preset's config.
  String get storageKey => name;
}
