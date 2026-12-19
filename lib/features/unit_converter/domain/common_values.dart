import 'package:submersion/features/unit_converter/domain/converter_category.dart';

/// Figures a diver converts often, offered as one-tap chips under a plain
/// pair: fill pressures, recreational and technical depth limits, water
/// temperatures, weighting, gas supplies, altitude-dive sites and distances.
/// Each list is in one system's own round numbers, not the other system's
/// figures converted, so a psi diver sees 3000 rather than 2901.
///
/// Throws [ArgumentError] for [ConverterCategory.cylinder] and
/// [ConverterCategory.sacRmv], whose quick picks are cylinders.
List<double> commonValuesFor(
  ConverterCategory category, {
  required bool metric,
}) {
  final (metricValues, imperialValues) = switch (category) {
    ConverterCategory.depth => (
      const [5.0, 18.0, 30.0, 40.0],
      const [15.0, 60.0, 100.0, 130.0],
    ),
    ConverterCategory.pressure => (
      const [50.0, 200.0, 232.0, 300.0],
      const [725.0, 3000.0, 3442.0, 4351.0],
    ),
    ConverterCategory.temperature => (
      const [4.0, 10.0, 20.0, 28.0],
      const [39.0, 50.0, 68.0, 82.0],
    ),
    ConverterCategory.weight => (
      const [2.0, 4.0, 6.0, 8.0],
      const [4.0, 10.0, 14.0, 20.0],
    ),
    ConverterCategory.gasVolume => (
      const [1000.0, 2000.0, 2400.0, 3000.0],
      const [40.0, 63.0, 80.0, 100.0],
    ),
    ConverterCategory.altitude => (
      const [300.0, 700.0, 1000.0, 2000.0],
      const [1000.0, 2300.0, 3000.0, 6000.0],
    ),
    ConverterCategory.distance => (
      const [1.0, 5.0, 10.0, 50.0],
      const [1.0, 3.0, 5.0, 25.0],
    ),
    ConverterCategory.cylinder || ConverterCategory.sacRmv =>
      throw ArgumentError('$category has no common values'),
  };
  return metric ? metricValues : imperialValues;
}
