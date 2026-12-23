import 'package:equatable/equatable.dart';

/// One forecast hour of weather. A value the source left out is null.
class WeatherHour extends Equatable {
  /// The start of the hour, as an instant in UTC.
  final DateTime time;

  /// Celsius.
  final double? airTemp;

  /// Metres per second.
  final double? windSpeed;

  /// Metres per second.
  final double? windGust;

  /// Degrees the wind blows from.
  final double? windDirection;

  /// WMO weather code.
  final int? weatherCode;

  /// Percent, 0 to 100.
  final double? rainChance;

  const WeatherHour({
    required this.time,
    this.airTemp,
    this.windSpeed,
    this.windGust,
    this.windDirection,
    this.weatherCode,
    this.rainChance,
  });

  /// Whether the source gave nothing at all for this hour.
  bool get isEmpty =>
      airTemp == null &&
      windSpeed == null &&
      windGust == null &&
      windDirection == null &&
      weatherCode == null &&
      rainChance == null;

  @override
  List<Object?> get props => [
    time,
    airTemp,
    windSpeed,
    windGust,
    windDirection,
    weatherCode,
    rainChance,
  ];
}

/// One forecast hour of sea conditions. A value the source left out is null.
class SeaHour extends Equatable {
  /// The start of the hour, as an instant in UTC.
  final DateTime time;

  /// Metres.
  final double? waveHeight;

  /// Seconds.
  final double? wavePeriod;

  /// Celsius.
  final double? waterTemp;

  const SeaHour({
    required this.time,
    this.waveHeight,
    this.wavePeriod,
    this.waterTemp,
  });

  /// Whether the source gave nothing at all for this hour, as it does for a
  /// point inland.
  bool get isEmpty =>
      waveHeight == null && wavePeriod == null && waterTemp == null;

  @override
  List<Object?> get props => [time, waveHeight, wavePeriod, waterTemp];
}

/// Hours of [T] in time order.
class ForecastSeries<T> extends Equatable {
  final List<T> hours;

  const ForecastSeries({required this.hours});

  @override
  List<Object?> get props => [hours];
}
