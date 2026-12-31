import 'package:flutter/material.dart';

/// Available metrics for the right Y-axis on dive profile charts.
///
/// Each metric includes display metadata and rendering configuration.
/// The chart uses these to dynamically render the appropriate axis labels
/// and scale the data correctly.
enum ProfileRightAxisMetric {
  temperature(
    displayName: 'Temperature',
    shortName: 'Temp',
    color: null, // Uses colorScheme.tertiary
    unitSuffix: null, // Uses unit formatter
    category: ProfileMetricCategory.primary,
  ),
  pressure(
    displayName: 'Pressure',
    shortName: 'Press',
    color: Colors.orange,
    unitSuffix: null, // Uses unit formatter
    category: ProfileMetricCategory.primary,
  ),
  heartRate(
    displayName: 'Heart Rate',
    shortName: 'HR',
    color: Colors.red,
    unitSuffix: 'bpm',
    category: ProfileMetricCategory.primary,
  ),
  sac(
    displayName: 'SAC Rate',
    shortName: 'SAC',
    color: Colors.teal,
    unitSuffix: null, // Uses unit formatter (bar/min or L/min)
    category: ProfileMetricCategory.primary,
  ),
  ascentRate(
    displayName: 'Ascent Rate',
    shortName: 'Rate',
    color: Colors.lime,
    unitSuffix: null, // Uses unit formatter (depth/min)
    category: ProfileMetricCategory.primary,
  ),
  ndl(
    displayName: 'NDL',
    shortName: 'NDL',
    color: Color(0xFF689F38), // Colors.lightGreen.shade700
    unitSuffix: 'min',
    category: ProfileMetricCategory.decompression,
  ),
  ppO2(
    displayName: 'ppO2',
    shortName: 'ppO2',
    color: Color(0xFF00ACC1), // Cyan 600 - distinct from depth blue
    unitSuffix: 'bar',
    category: ProfileMetricCategory.gasAnalysis,
  ),
  ppN2(
    displayName: 'ppN2',
    shortName: 'ppN2',
    color: Colors.indigo,
    unitSuffix: 'bar',
    category: ProfileMetricCategory.gasAnalysis,
  ),
  ppHe(
    displayName: 'ppHe',
    shortName: 'ppHe',
    color: Color(0xFFF48FB1), // Colors.pink.shade300
    unitSuffix: 'bar',
    category: ProfileMetricCategory.gasAnalysis,
  ),
  gasDensity(
    displayName: 'Gas Density',
    shortName: 'Density',
    color: Color(0xFF827717),
    unitSuffix: 'g/L',
    category: ProfileMetricCategory.gasAnalysis,
  ),
  gf(
    displayName: 'GF%',
    shortName: 'GF%',
    color: Colors.deepPurple,
    unitSuffix: '%',
    category: ProfileMetricCategory.gradientFactor,
  ),
  surfaceGf(
    displayName: 'Surface GF',
    shortName: 'SrfGF',
    color: Color(0xFFBA68C8), // Colors.purple.shade300
    unitSuffix: '%',
    category: ProfileMetricCategory.gradientFactor,
  ),
  meanDepth(
    displayName: 'Mean Depth',
    shortName: 'Mean',
    color: Colors.blueGrey,
    unitSuffix: null, // Uses unit formatter
    category: ProfileMetricCategory.other,
  ),
  tts(
    displayName: 'TTS',
    shortName: 'TTS',
    color: Color(0xFFAD1457), // Pink 800 - distinct from pressure orange
    unitSuffix: 'min',
    category: ProfileMetricCategory.decompression,
  ),
  cns(
    displayName: 'CNS%',
    shortName: 'CNS',
    color: Color(0xFFE65100), // Orange 900
    unitSuffix: '%',
    category: ProfileMetricCategory.decompression,
  ),
  otu(
    displayName: 'OTU',
    shortName: 'OTU',
    color: Color(0xFF6D4C41), // Brown 600
    unitSuffix: null, // Unit is the name itself; avoids "OTU (OTU)" on axis
    category: ProfileMetricCategory.decompression,
  ),
  o2CellMv(
    displayName: 'O2 Cells',
    shortName: 'Cells',
    // Cyan 800 - the ppO2 family, darker; individual cells shade from here.
    color: Color(0xFF00838F),
    unitSuffix: 'mV',
    category: ProfileMetricCategory.gasAnalysis,
  ),
  gtr(
    displayName: 'GTR',
    shortName: 'GTR',
    // Green 800 - apart from NDL's yellow-green and SAC's teal, the two
    // lines it is most likely to share a chart with.
    color: Color(0xFF2E7D32),
    unitSuffix: 'min',
    category: ProfileMetricCategory.gasAnalysis,
  ),
  buoyancy(
    displayName: 'Buoyancy',
    shortName: 'Buoyancy',
    // The buoyant side's colour; the line itself is two-coloured (#4593).
    color: Color(0xFF00936B),
    unitSuffix: null, // Uses unit formatter (kg or lbs)
    category: ProfileMetricCategory.other,
  ),
  // The three values Shearwater's Avelo mode logs (issue #4664), as the
  // computer recorded them. Their colours are the diver's palette's.
  aveloBuoyancy(
    displayName: 'Avelo buoyancy',
    shortName: 'Avelo',
    color: Color(0xFF29B6F6),
    unitSuffix: null, // Uses unit formatter (kg or lbs)
    category: ProfileMetricCategory.other,
  ),
  aveloGasRemaining(
    displayName: 'Gas remaining',
    shortName: 'Gas',
    color: Color(0xFF689F38),
    unitSuffix: '%',
    category: ProfileMetricCategory.gasAnalysis,
  ),
  computerRmv(
    displayName: 'RMV (computer)',
    shortName: 'RMV',
    color: Color(0xFFFF7043),
    unitSuffix: null, // Uses unit formatter (L/min or cuft/min)
    category: ProfileMetricCategory.gasAnalysis,
  ),
  // The computer's own pitch, as a Halcyon Symbios logs it (issue #5098).
  // Its colour is the diver's palette's.
  trim(
    displayName: 'Trim',
    shortName: 'Trim',
    color: Color(0xFF8D6E63),
    unitSuffix: '°',
    category: ProfileMetricCategory.other,
  );

  final String displayName;
  final String shortName;

  /// The colour shipped for this metric. The chart reads only ascent rate's
  /// and O2 cells' from here; every other metric's colour is the diver's
  /// choice, resolved through `ProfileMetricPalette` (issue #3012).
  final Color? color;
  final String? unitSuffix;
  final ProfileMetricCategory category;

  const ProfileRightAxisMetric({
    required this.displayName,
    required this.shortName,
    required this.color,
    required this.unitSuffix,
    required this.category,
  });

  /// Fallback priority chain for when selected metric has no data.
  /// Returns metrics in order of preference for automatic fallback.
  static const List<ProfileRightAxisMetric> fallbackPriority = [
    temperature,
    pressure,
    heartRate,
    sac,
    ndl,
    ppO2,
  ];
}

/// Categories for grouping metrics in the UI
enum ProfileMetricCategory {
  primary('Primary Metrics'),
  decompression('Decompression'),
  gasAnalysis('Gas Analysis'),
  gradientFactor('Gradient Factors'),
  other('Other');

  final String displayName;
  const ProfileMetricCategory(this.displayName);
}

/// Extension to get metrics by category
extension ProfileMetricCategoryExtension on ProfileMetricCategory {
  List<ProfileRightAxisMetric> get metrics {
    return ProfileRightAxisMetric.values
        .where((m) => m.category == this)
        .toList();
  }
}

/// Data source preference for metrics that can come from a dive computer
/// or app calculation.
enum MetricDataSource {
  computer, // Prefer dive-computer-reported data
  calculated; // Always use app-calculated data

  /// Serialize to int for database storage (0 = computer, 1 = calculated).
  int toInt() => index;

  /// Deserialize from int. Returns [calculated] for unknown values.
  static MetricDataSource fromInt(int value) =>
      value == 0 ? MetricDataSource.computer : MetricDataSource.calculated;
}

/// The lines with a DC/Calc switch that a dive computer may have recorded,
/// besides the deco stops (#5299).
enum ComputerMetric { ndl, tts, cns, gtr }

///
/// When a user prefers `computer` but no computer data exists for that metric,
/// the actual source falls back to `calculated`. Deco stops do so
/// only when the computer's stops are unknown.
typedef MetricSourceInfo = ({
  MetricDataSource ndlActual,
  MetricDataSource ceilingActual,
  MetricDataSource ttsActual,
  MetricDataSource cnsActual,
  MetricDataSource decoStopActual,
  MetricDataSource gtrActual,
});
