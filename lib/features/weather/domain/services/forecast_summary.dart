import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/weather/domain/entities/forecast_series.dart';
import 'package:submersion/features/weather/domain/entities/site_forecast.dart';
import 'package:submersion/features/weather/domain/services/site_water.dart';

/// How many days the forecast shows.
const kForecastDays = 5;

const _hour = Duration(hours: 1);

/// A forecast hour with its start on the site's clock, and whether any of it
/// is still ahead in the part of the day it falls in.
typedef _SiteHour<T> = ({DateTime time, bool ahead, T hour});

/// What [weather] and [sea] say at [now], an instant, for the days ahead.
///
/// Days and their parts go by [siteClock], which gives what the site's clocks
/// show at an instant. It is asked for each hour, since a clock change may
/// fall within the forecast.
///
/// An hour counts until it has ended, so at 14:40 the 14:00 hour still does.
/// It ends with its part of the day at the latest: where the clock is half an
/// hour off, the last one runs from 18:30 to 19:30, and the afternoon is over
/// at 19:00. A day is left out once its daytime is over, so the forecast
/// starts tomorrow from then. One that the forecast ends in the middle of is
/// left out too.
///
/// The marine service answers for the nearest water it knows, so whether [sea]
/// is about this site goes by [waterType] and whether the site is [enclosed];
/// see [isSiteWater].
SiteForecast summarizeForecast({
  required ForecastSeries<WeatherHour> weather,
  ForecastSeries<SeaHour>? sea,
  WaterType? waterType,
  bool enclosed = false,
  required DateTime now,
  required DateTime Function(DateTime instant) siteClock,
}) {
  final siteNow = siteClock(now);
  _SiteHour<T> onSite<T>(DateTime start, T hour) {
    final time = siteClock(start);
    final part = _partOf(time);
    final partOver =
        part != null &&
        _dateOf(time) == _dateOf(siteNow) &&
        siteNow.hour >= part.endHour;
    return (
      time: time,
      ahead: !partOver && start.add(_hour).isAfter(now),
      hour: hour,
    );
  }

  final usesSea =
      sea != null && isSiteWater(sea, waterType, enclosed: enclosed);
  final seaHours = [
    if (usesSea)
      for (final hour in sea.hours) onSite(hour.time, hour),
  ];
  final weatherHours = [
    for (final hour in weather.hours) onSite(hour.time, hour),
  ];

  final dates = <DateTime>{
    for (final (:time, :ahead, hour: _) in weatherHours)
      if (ahead && _partOf(time) != null) _dateOf(time),
  }.toList()..sort();
  if (dates.isNotEmpty) {
    final end = siteClock(weather.hours.last.time.add(_hour));
    if (_dateOf(end) == dates.last) dates.removeLast();
  }

  return SiteForecast(
    siteNow: siteNow,
    now: _nearest(weather.hours, (hour) => hour.time, now),
    seaNow: usesSea ? _nearest(sea.hours, (hour) => hour.time, now) : null,
    noSeaHere: sea != null && !usesSea,
    days: [
      for (final date in dates.take(kForecastDays))
        _day(
          date,
          allDay: [
            for (final (:time, ahead: _, :hour) in weatherHours)
              if (_dateOf(time) == date) hour,
          ],
          weather: _byPart(weatherHours, date),
          sea: _byPart(seaHours, date),
        ),
    ],
  );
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
Map<DayPart, List<T>> _byPart<T>(List<_SiteHour<T>> hours, DateTime date) {
  final byPart = <DayPart, List<T>>{};
  for (final (:time, :ahead, :hour) in hours) {
    final part = _partOf(time);
    if (part == null || !ahead || _dateOf(time) != date) continue;
    byPart.putIfAbsent(part, () => []).add(hour);
  }
  return byPart;
}

/// The one of [hours] that starts nearest [now], or null when none does
/// within an hour of it.
T? _nearest<T>(List<T> hours, DateTime Function(T hour) startOf, DateTime now) {
  T? best;
  var closest = _hour;
  for (final hour in hours) {
    final distance = startOf(hour).difference(now).abs();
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
