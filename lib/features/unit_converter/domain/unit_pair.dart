import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter_settings.dart';
import 'package:submersion/features/unit_converter/domain/converter_category.dart';

/// One plain metric/imperial pair of the unit converter.
///
/// The arithmetic is the app's own: each pair delegates to the `convert()` of
/// the unit enum the rest of the app displays through, so the converter can
/// never disagree with a dive's figures by a rounding constant.
class UnitPair {
  final String metricSymbol;
  final String imperialSymbol;

  /// Decimals each side is written with, matching how the app displays it.
  final int metricDecimals;
  final int imperialDecimals;

  /// Whether a value below zero is meaningful: true only for temperature
  /// (ice dives) and altitude (sites below sea level, such as the Dead Sea).
  final bool allowNegative;

  final double Function(double metric) _toImperial;
  final double Function(double imperial) _toMetric;
  final bool Function(UnitFormatterSettings settings) _isMetricYours;

  const UnitPair._({
    required this.metricSymbol,
    required this.imperialSymbol,
    required this.metricDecimals,
    required this.imperialDecimals,
    required this.allowNegative,
    required double Function(double) toImperial,
    required double Function(double) toMetric,
    required bool Function(UnitFormatterSettings) isMetricYours,
  }) : _toImperial = toImperial,
       _toMetric = toMetric,
       _isMetricYours = isMetricYours;

  double toImperial(double metric) => _toImperial(metric);

  double toMetric(double imperial) => _toMetric(imperial);

  /// Whether the metric side is the unit the diver's settings display.
  bool isMetricYours(UnitFormatterSettings settings) =>
      _isMetricYours(settings);
}

/// The plain pair for [category]. Throws [ArgumentError] for
/// [ConverterCategory.cylinder] and [ConverterCategory.sacRmv], which are not
/// pairs.
UnitPair unitPairFor(ConverterCategory category) => switch (category) {
  ConverterCategory.depth => UnitPair._(
    metricSymbol: DepthUnit.meters.symbol,
    imperialSymbol: DepthUnit.feet.symbol,
    metricDecimals: 1,
    imperialDecimals: 0,
    allowNegative: false,
    toImperial: (v) => DepthUnit.meters.convert(v, DepthUnit.feet),
    toMetric: (v) => DepthUnit.feet.convert(v, DepthUnit.meters),
    isMetricYours: (s) => s.depthUnit == DepthUnit.meters,
  ),
  ConverterCategory.pressure => UnitPair._(
    metricSymbol: PressureUnit.bar.symbol,
    imperialSymbol: PressureUnit.psi.symbol,
    metricDecimals: 1,
    imperialDecimals: 0,
    allowNegative: false,
    toImperial: (v) => PressureUnit.bar.convert(v, PressureUnit.psi),
    toMetric: (v) => PressureUnit.psi.convert(v, PressureUnit.bar),
    isMetricYours: (s) => s.pressureUnit == PressureUnit.bar,
  ),
  ConverterCategory.temperature => UnitPair._(
    // Written with the degree sign, as UnitFormatter.temperatureSymbol does.
    metricSymbol: '°${TemperatureUnit.celsius.symbol}',
    imperialSymbol: '°${TemperatureUnit.fahrenheit.symbol}',
    metricDecimals: 1,
    imperialDecimals: 1,
    allowNegative: true,
    toImperial: (v) =>
        TemperatureUnit.celsius.convert(v, TemperatureUnit.fahrenheit),
    toMetric: (v) =>
        TemperatureUnit.fahrenheit.convert(v, TemperatureUnit.celsius),
    isMetricYours: (s) => s.temperatureUnit == TemperatureUnit.celsius,
  ),
  ConverterCategory.weight => UnitPair._(
    metricSymbol: WeightUnit.kilograms.symbol,
    imperialSymbol: WeightUnit.pounds.symbol,
    metricDecimals: 1,
    imperialDecimals: 1,
    allowNegative: false,
    toImperial: (v) => WeightUnit.kilograms.convert(v, WeightUnit.pounds),
    toMetric: (v) => WeightUnit.pounds.convert(v, WeightUnit.kilograms),
    isMetricYours: (s) => s.weightUnit == WeightUnit.kilograms,
  ),
  ConverterCategory.gasVolume => UnitPair._(
    metricSymbol: VolumeUnit.liters.symbol,
    imperialSymbol: VolumeUnit.cubicFeet.symbol,
    metricDecimals: 0,
    imperialDecimals: 1,
    allowNegative: false,
    toImperial: (v) => VolumeUnit.liters.convert(v, VolumeUnit.cubicFeet),
    toMetric: (v) => VolumeUnit.cubicFeet.convert(v, VolumeUnit.liters),
    isMetricYours: (s) => s.volumeUnit == VolumeUnit.liters,
  ),
  ConverterCategory.altitude => UnitPair._(
    metricSymbol: AltitudeUnit.meters.symbol,
    imperialSymbol: AltitudeUnit.feet.symbol,
    metricDecimals: 0,
    imperialDecimals: 0,
    allowNegative: true,
    toImperial: (v) => AltitudeUnit.meters.convert(v, AltitudeUnit.feet),
    toMetric: (v) => AltitudeUnit.feet.convert(v, AltitudeUnit.meters),
    isMetricYours: (s) => s.altitudeUnit == AltitudeUnit.meters,
  ),
  ConverterCategory.distance => UnitPair._(
    metricSymbol: DistanceUnit.kilometers.symbol,
    imperialSymbol: DistanceUnit.miles.symbol,
    metricDecimals: 2,
    imperialDecimals: 2,
    allowNegative: false,
    toImperial: (v) => DistanceUnit.kilometers.convert(v, DistanceUnit.miles),
    toMetric: (v) => DistanceUnit.miles.convert(v, DistanceUnit.kilometers),
    isMetricYours: (s) => s.distanceUnit == DistanceUnit.kilometers,
  ),
  ConverterCategory.cylinder || ConverterCategory.sacRmv => throw ArgumentError(
    '$category is not a plain unit pair',
  ),
};
