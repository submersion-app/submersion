import 'package:submersion/core/constants/dive_field.dart';

/// Stands in for a text: a buddy, a site, a gas mix. Fourteen letters of
/// middling width.
const String _sampleText = 'nnnnnnnnnnnnnn';

/// A value about as wide as [field] usually gets, raw and metric like the
/// one a dive holds, so `formatValue` renders it in the diver's units.
///
/// The compact dive list reads its optional stats' room from these rather
/// than from each dive's own values, so every row of a list shows the same
/// number of stats (issue #6240).
///
/// Every decimal has a fraction: some formatters drop a zero one, and "28"
/// is narrower than the "28.3" most dives hold.
Object compactStatSampleValue(DiveField field) => switch (field) {
  DiveField.diveNumber => 8888,
  DiveField.dateTime => DateTime(2028, 12, 28, 20, 28),
  DiveField.maxDepth || DiveField.avgDepth => 28.8,
  DiveField.swellHeight => 2.8,
  DiveField.visibility => 28.8,
  DiveField.bottomTime ||
  DiveField.runtime => const Duration(hours: 1, minutes: 28),
  DiveField.surfaceInterval => const Duration(hours: 20, minutes: 48),
  DiveField.waterTemp || DiveField.airTemp => 28.8,
  DiveField.altitude => 1888.8,
  DiveField.surfacePressure => 1.028,
  DiveField.windSpeed => 8.8,
  DiveField.humidity => 88.8,
  DiveField.tankCount => 2,
  DiveField.startPressure || DiveField.endPressure => 208.8,
  DiveField.sac => 1.88,
  DiveField.rmv => 18.8,
  DiveField.gasConsumed => 2888.8,
  DiveField.totalWeight => 8.8,
  DiveField.gradientFactorLow || DiveField.gradientFactorHigh => 88,
  DiveField.decoConservatism => 2,
  DiveField.cnsStart || DiveField.cnsEnd => 28.8,
  DiveField.otu => 88,
  DiveField.diveMode => 'CCR',
  DiveField.setpointLow ||
  DiveField.setpointHigh ||
  DiveField.setpointDeco => 1.28,
  DiveField.siteLatitude || DiveField.siteLongitude => 128.888888,
  DiveField.ratingStars => 5,
  DiveField.isFavorite ||
  DiveField.excludedFromStats ||
  DiveField.excludedFromGasStats => true,
  DiveField.scrubberDuration => 188,
  DiveField.tags => const [_sampleText],
  DiveField.siteName ||
  DiveField.diveName ||
  DiveField.currentDirection ||
  DiveField.currentStrength ||
  DiveField.entryMethod ||
  DiveField.exitMethod ||
  DiveField.waterType ||
  DiveField.cloudCover ||
  DiveField.precipitation ||
  DiveField.weatherDescription ||
  DiveField.weatherConditions ||
  DiveField.surfaceConditions ||
  DiveField.primaryGas ||
  DiveField.diluentGas ||
  DiveField.diveComputerModel ||
  DiveField.decoAlgorithm ||
  DiveField.buddy ||
  DiveField.diveMaster ||
  DiveField.siteLocation ||
  DiveField.diveCenterName ||
  DiveField.diveOperator ||
  DiveField.boatName ||
  DiveField.boatCaptain ||
  DiveField.tripName ||
  DiveField.notes ||
  DiveField.importSource ||
  DiveField.diveTypeName ||
  DiveField.windDirection ||
  DiveField.scrubberType ||
  DiveField.exposureProtection => _sampleText,
};
