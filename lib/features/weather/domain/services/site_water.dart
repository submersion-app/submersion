import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/weather/domain/entities/forecast_series.dart';

/// Whether [sea], an answer of the marine service, is about the site's own
/// water.
///
/// A point the wave model counts as land has no waves, but may still carry the
/// nearest sea's temperature: right for a sheltered bay, wrong for a quarry.
/// The wave model covers the Great Lakes too, and those waves come without a
/// temperature. At a fresh-water site, waves with one are the sea's nearby. An
/// [enclosed] site is given those of the sea or lake beside it, never its own.
bool isSiteWater(
  ForecastSeries<SeaHour> sea,
  WaterType? waterType, {
  required bool enclosed,
}) {
  if (enclosed) return false;
  final hasWaves = sea.hours.any((hour) => hour.waveHeight != null);
  return switch (waterType) {
    WaterType.salt || WaterType.brackish => true,
    WaterType.fresh =>
      hasWaves && sea.hours.every((hour) => hour.waterTemp == null),
    null => hasWaves,
  };
}

/// Whether the site's weather is that over the water, not that on land.
///
/// A water type of salt or brackish says so by itself. Otherwise [sea] tells,
/// since the marine service has figures for the sea and the Great Lakes and
/// none for other lakes: asked for water there, the weather service gives the
/// nearest cell, which in the mountains may be a mountainside. While [sea] is
/// null, not known yet, the site counts as on land.
bool isOverWater(
  ForecastSeries<SeaHour>? sea,
  WaterType? waterType, {
  required bool enclosed,
}) {
  if (enclosed) return false;
  return switch (waterType) {
    WaterType.salt || WaterType.brackish => true,
    WaterType.fresh =>
      sea != null && isSiteWater(sea, waterType, enclosed: enclosed),
    null => sea != null && sea.hours.isNotEmpty,
  };
}
