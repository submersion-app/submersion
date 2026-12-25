import 'package:equatable/equatable.dart';

import 'package:submersion/features/weather/domain/entities/forecast_series.dart';

/// The parts a dive day is read in, by the site's clock: from [startHour] up
/// to, not including, [endHour].
enum DayPart {
  morning(6, 11),
  midday(11, 15),
  afternoon(15, 19);

  const DayPart(this.startHour, this.endHour);

  final int startHour;
  final int endHour;
}

/// The strongest conditions within one part of a day. Units are those of
/// [WeatherHour] and [SeaHour]; a value the source did not give is null.
class ForecastPart extends Equatable {
  final DayPart part;
  final double? windSpeed;

  /// The strongest gust, which may fall in another hour than [windSpeed].
  final double? windGust;

  /// The direction at the windiest hour.
  final double? windDirection;
  final double? waveHeight;

  /// The period of the highest waves.
  final double? wavePeriod;
  final double? rainChance;

  const ForecastPart({
    required this.part,
    this.windSpeed,
    this.windGust,
    this.windDirection,
    this.waveHeight,
    this.wavePeriod,
    this.rainChance,
  });

  @override
  List<Object?> get props => [
    part,
    windSpeed,
    windGust,
    windDirection,
    waveHeight,
    wavePeriod,
    rainChance,
  ];
}

/// One day of the forecast. Wind, waves and sky cover the daytime only and,
/// for today, the hours still to come.
class ForecastDay extends Equatable {
  /// The site's date, as a UTC-flagged midnight.
  final DateTime date;

  /// The highest WMO code, which is the roughest sky.
  final int? weatherCode;

  /// Celsius, over the whole date.
  final double? high;

  /// Celsius, over the whole date.
  final double? low;
  final double? windSpeed;
  final double? waveHeight;

  /// The parts not over yet.
  final List<ForecastPart> parts;

  const ForecastDay({
    required this.date,
    required this.parts,
    this.weatherCode,
    this.high,
    this.low,
    this.windSpeed,
    this.waveHeight,
  });

  @override
  List<Object?> get props => [
    date,
    weatherCode,
    high,
    low,
    windSpeed,
    waveHeight,
    parts,
  ];
}

/// A forecast as the weather card shows it at one moment.
class SiteForecast extends Equatable {
  /// The moment it was read, on the site's clock.
  final DateTime siteNow;

  /// The hour nearest [siteNow], or null when the forecast does not reach it.
  final WeatherHour? now;
  final SeaHour? seaNow;

  /// Whether the marine service answered and has no sea or lake figures for
  /// this site, so none are missing. False while it has not answered.
  final bool noSeaHere;

  /// The days ahead, today first until its daytime is over.
  final List<ForecastDay> days;

  const SiteForecast({
    required this.siteNow,
    required this.days,
    this.now,
    this.seaNow,
    this.noSeaHere = false,
  });

  @override
  List<Object?> get props => [siteNow, now, seaNow, noSeaHere, days];
}
