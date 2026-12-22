import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/weather/domain/entities/forecast_series.dart';
import 'package:submersion/features/weather/domain/entities/site_forecast.dart';

/// How many days the forecast shows.
const kForecastDays = 5;

const _hour = Duration(hours: 1);

/// What [weather] and [sea] say at [now], an instant, for the days ahead.
///
/// An hour counts until it has ended, so at 14:40 the 14:00 hour still does.
/// A day is left out once its daytime is over, so the forecast starts
/// tomorrow from 19:00.
///
/// The marine service answers for the nearest water it knows, so whether [sea]
/// is about this site goes by [waterType] and, in fresh water, on whether the
/// site is [enclosed]; see [_isSiteWater].
SiteForecast summarizeForecast({
  required ForecastSeries<WeatherHour> weather,
  ForecastSeries<SeaHour>? sea,
  WaterType? waterType,
  bool enclosed = false,
  required DateTime now,
}) {
  final siteNow = now.toUtc().add(weather.utcOffset);
  // The two are saved apart, so a clock change at the site may fall between
  // them. Sea hours are read on the weather's clock.
  final seaShift = weather.utcOffset - (sea?.utcOffset ?? Duration.zero);
  final usesSea =
      sea != null && _isSiteWater(sea, waterType, enclosed: enclosed);
  final seaHours = [
    if (usesSea)
      for (final hour in sea.hours) (time: hour.time.add(seaShift), hour: hour),
  ];
  final weatherHours = [
    for (final hour in weather.hours) (time: hour.time, hour: hour),
  ];

  bool ahead(DateTime time) => time.add(_hour).isAfter(siteNow);

  final dates = <DateTime>{
    for (final (:time, hour: _) in weatherHours)
      if (_partOf(time) != null && ahead(time)) _dateOf(time),
  }.toList()..sort();

  return SiteForecast(
    siteNow: siteNow,
    now: _nearest(weatherHours, siteNow),
    seaNow: _nearest(seaHours, siteNow),
    noSeaHere: sea != null && !usesSea,
    days: [
      for (final date in dates.take(kForecastDays))
        _day(
          date,
          allDay: [
            for (final (:time, :hour) in weatherHours)
              if (_dateOf(time) == date) hour,
          ],
          weather: _byPart(weatherHours, date, ahead),
          sea: _byPart(seaHours, date, ahead),
        ),
    ],
  );
}

/// Whether [sea] is about the site's own water.
///
/// A point the wave model counts as land has no waves, but may still carry the
/// nearest sea's temperature: right for a sheltered bay, wrong for a quarry.
/// The wave model covers the Great Lakes too, and those waves come without a
/// temperature. At a fresh-water site, waves with one are the sea's nearby. An
/// [enclosed] one on a lake's shore is given the lake's, so it has none.
bool _isSiteWater(
  ForecastSeries<SeaHour> sea,
  WaterType? waterType, {
  required bool enclosed,
}) {
  final hasWaves = sea.hours.any((hour) => hour.waveHeight != null);
  return switch (waterType) {
    WaterType.salt || WaterType.brackish => true,
    WaterType.fresh =>
      !enclosed &&
          hasWaves &&
          sea.hours.every((hour) => hour.waterTemp == null),
    null => hasWaves,
  };
}

ForecastDay _day(
  DateTime date, {
  required List<WeatherHour> allDay,
  required Map<DayPart, List<WeatherHour>> weather,
  required Map<DayPart, List<SeaHour>> sea,
}) {
  final daytime = [for (final hours in weather.values) ...hours];
  final seaDaytime = [for (final hours in sea.values) ...hours];
  return ForecastDay(
    date: date,
    weatherCode: _peak(daytime, (h) => h.weatherCode)?.weatherCode,
    high: _peak(allDay, (h) => h.airTemp)?.airTemp,
    low: _peak(allDay, (h) => h.airTemp == null ? null : -h.airTemp!)?.airTemp,
    windSpeed: _peak(daytime, (h) => h.windSpeed)?.windSpeed,
    waveHeight: _peak(seaDaytime, (h) => h.waveHeight)?.waveHeight,
    parts: [
      for (final part in DayPart.values)
        if (weather[part] case final hours?)
          _part(part, hours, sea[part] ?? const []),
    ],
  );
}

ForecastPart _part(DayPart part, List<WeatherHour> weather, List<SeaHour> sea) {
  final windiest = _peak(weather, (h) => h.windSpeed);
  final roughest = _peak(sea, (h) => h.waveHeight);
  return ForecastPart(
    part: part,
    windSpeed: windiest?.windSpeed,
    windGust: _peak(weather, (h) => h.windGust)?.windGust,
    windDirection: windiest?.windDirection,
    waveHeight: roughest?.waveHeight,
    wavePeriod: roughest?.wavePeriod,
    rainChance: _peak(weather, (h) => h.rainChance)?.rainChance,
  );
}

/// The hour where [value] is highest, the earliest of equals, or null when
/// no hour carries one.
T? _peak<T>(Iterable<T> hours, num? Function(T hour) value) {
  T? best;
  num? highest;
  for (final hour in hours) {
    final current = value(hour);
    if (current == null || (highest != null && current <= highest)) continue;
    best = hour;
    highest = current;
  }
  return best;
}

/// The hours of [date] still ahead, under the part of the day they fall in.
/// A part with none has no entry.
Map<DayPart, List<T>> _byPart<T>(
  List<({DateTime time, T hour})> hours,
  DateTime date,
  bool Function(DateTime time) ahead,
) {
  final byPart = <DayPart, List<T>>{};
  for (final (:time, :hour) in hours) {
    final part = _partOf(time);
    if (part == null || _dateOf(time) != date || !ahead(time)) continue;
    byPart.putIfAbsent(part, () => []).add(hour);
  }
  return byPart;
}

T? _nearest<T>(List<({DateTime time, T hour})> hours, DateTime siteNow) {
  T? best;
  var closest = _hour;
  for (final (:time, :hour) in hours) {
    final distance = time.difference(siteNow).abs();
    if (distance >= closest) continue;
    best = hour;
    closest = distance;
  }
  return best;
}

DayPart? _partOf(DateTime time) {
  for (final part in DayPart.values) {
    if (time.hour >= part.startHour && time.hour < part.endHour) return part;
  }
  return null;
}

DateTime _dateOf(DateTime time) =>
    DateTime.utc(time.year, time.month, time.day);
