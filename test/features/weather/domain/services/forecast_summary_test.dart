import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/weather/domain/entities/forecast_series.dart';
import 'package:submersion/features/weather/domain/entities/site_forecast.dart';
import 'package:submersion/features/weather/domain/services/forecast_summary.dart';

/// Midnight of the first forecast day, on the site's clock.
final _start = DateTime.utc(2026, 12, 21);

/// Six days of hours from [_start], each built by [hour].
ForecastSeries<T> _series<T>(
  T Function(DateTime time) hour, {
  Duration offset = Duration.zero,
}) => ForecastSeries(
  utcOffset: offset,
  hours: [
    for (var i = 0; i < 6 * 24; i++) hour(_start.add(Duration(hours: i))),
  ],
);

ForecastSeries<WeatherHour> _calm({Duration offset = Duration.zero}) => _series(
  (time) => WeatherHour(time: time, airTemp: 26, windSpeed: 3, weatherCode: 1),
  offset: offset,
);

ForecastSeries<WeatherHour> _wind(double? Function(DateTime time) speed) =>
    _series((time) => WeatherHour(time: time, windSpeed: speed(time)));

void main() {
  test('five days from today, parts split at 11 and 15', () {
    // Each hour's wind is its own hour of the day.
    final forecast = summarizeForecast(
      weather: _wind((time) => time.hour.toDouble()),
      now: DateTime.utc(2026, 12, 21, 5),
    );

    expect(forecast.days, hasLength(kForecastDays));
    expect(forecast.days.map((d) => d.date.day), [21, 22, 23, 24, 25]);
    final parts = forecast.days.first.parts;
    expect(parts.map((p) => p.part), DayPart.values);
    expect(parts.map((p) => p.windSpeed), [10, 14, 18]);
    expect(forecast.days.first.windSpeed, 18);
  });

  test("a windy night does not raise the day's wind", () {
    final forecast = summarizeForecast(
      weather: _wind((time) => time.hour == 2 || time.hour == 22 ? 20 : 5),
      now: DateTime.utc(2026, 12, 21, 1),
    );

    expect(forecast.days.map((d) => d.windSpeed), everyElement(5));
  });

  test('today counts only the hours ahead', () {
    final forecast = summarizeForecast(
      weather: _wind((time) => time.hour == 8 ? 15 : 6),
      now: DateTime.utc(2026, 12, 21, 14, 40),
    );

    expect(forecast.days.first.date, _start);
    expect(forecast.days.first.windSpeed, 6);
    expect(forecast.days.first.parts.map((p) => p.part), [
      DayPart.midday,
      DayPart.afternoon,
    ]);
    expect(forecast.days[1].windSpeed, 15);
  });

  test('high and low cover the whole date, hours past included', () {
    final forecast = summarizeForecast(
      weather: _series(
        (time) => WeatherHour(time: time, airTemp: 20.0 + time.hour),
      ),
      now: DateTime.utc(2026, 12, 21, 14, 40),
    );

    expect(forecast.days.first.low, 20);
    expect(forecast.days.first.high, 43);
  });

  test('the strip turns over at 19:00 and keeps five days', () {
    SiteForecast at(int hour, int minute) => summarizeForecast(
      weather: _calm(),
      now: DateTime.utc(2026, 12, 21, hour, minute),
    );

    expect(at(18, 59).days.first.date.day, 21);
    expect(at(18, 59).days, hasLength(5));
    expect(at(19, 0).days.first.date.day, 22);
    expect(at(19, 0).days, hasLength(5));
  });

  test("the site's day is used, not the device's", () {
    final forecast = summarizeForecast(
      weather: _calm(offset: const Duration(hours: 10)),
      now: DateTime.utc(2026, 12, 21, 23, 30),
    );

    expect(forecast.siteNow, DateTime.utc(2026, 12, 22, 9, 30));
    expect(forecast.days.first.date, DateTime.utc(2026, 12, 22));
  });

  test('a device-local now is read as the instant it is', () {
    final now = DateTime.utc(2026, 12, 21, 12);

    expect(
      summarizeForecast(weather: _calm(), now: now.toLocal()).siteNow,
      now,
    );
  });

  test('now is the nearest hour', () {
    final weather = _wind((time) => time.hour.toDouble());
    WeatherHour? at(int minute) => summarizeForecast(
      weather: weather,
      now: DateTime.utc(2026, 12, 21, 14, minute),
    ).now;

    expect(at(20)?.windSpeed, 14);
    expect(at(40)?.windSpeed, 15);
  });

  test('an old series keeps only the days ahead', () {
    final forecast = summarizeForecast(
      weather: _wind((time) => time.day.toDouble()),
      now: DateTime.utc(2026, 12, 24, 9),
    );

    expect(forecast.days.map((d) => d.date.day), [24, 25, 26]);
    expect(forecast.now?.time, DateTime.utc(2026, 12, 24, 9));
  });

  test('a series wholly in the past has no days and no now', () {
    final forecast = summarizeForecast(
      weather: _calm(),
      now: DateTime.utc(2026, 12, 30),
    );

    expect(forecast.days, isEmpty);
    expect(forecast.now, isNull);
  });

  test('nulls are skipped, and a day of nulls gives null, not 0', () {
    final forecast = summarizeForecast(
      weather: _wind((time) => time.day == 22 || time.hour == 12 ? null : 4),
      now: DateTime.utc(2026, 12, 21, 1),
    );

    expect(forecast.days[0].windSpeed, 4);
    expect(forecast.days[0].parts[1].windSpeed, 4);
    expect(forecast.days[1].windSpeed, isNull);
    expect(forecast.days[1].high, isNull);
  });

  test('no sea series leaves every wave null', () {
    final forecast = summarizeForecast(
      weather: _calm(),
      now: DateTime.utc(2026, 12, 21, 1),
    );

    expect(forecast.seaNow, isNull);
    expect(forecast.days.map((d) => d.waveHeight), everyElement(isNull));
  });

  test('direction and period come from the hour that set the maximum', () {
    final forecast = summarizeForecast(
      weather: _series(
        (time) => WeatherHour(
          time: time,
          windSpeed: time.hour == 9 ? 8 : 3,
          windGust: time.hour == 7 ? 14 : 5,
          windDirection: time.hour == 9 ? 90 : 200,
          rainChance: time.hour == 6 ? 35 : 10,
        ),
      ),
      sea: _series(
        (time) => SeaHour(
          time: time,
          waveHeight: time.hour == 10 ? 1.4 : 0.6,
          wavePeriod: time.hour == 10 ? 9 : 5,
        ),
      ),
      now: DateTime.utc(2026, 12, 21, 1),
    );

    final morning = forecast.days.first.parts.first;
    expect(morning.windSpeed, 8);
    expect(morning.windDirection, 90);
    expect(morning.windGust, 14);
    expect(morning.waveHeight, 1.4);
    expect(morning.wavePeriod, 9);
    expect(morning.rainChance, 35);
    expect(forecast.days.first.waveHeight, 1.4);
  });

  test('sea hours saved on another offset land on the right hour', () {
    // The two answers are saved apart, so a clock change can fall between
    // them: the same hour is then 12:00 in one and 13:00 in the other.
    final forecast = summarizeForecast(
      weather: _calm(offset: const Duration(hours: 1)),
      sea: _series(
        (time) => SeaHour(time: time, waveHeight: time.hour / 10),
        offset: const Duration(hours: 2),
      ),
      now: DateTime.utc(2026, 12, 21, 11),
    );

    expect(forecast.siteNow.hour, 12);
    expect(forecast.seaNow?.waveHeight, 1.3);
  });

  test('sea temperature without any waves is other water, and left out', () {
    // What the marine service answers for a quarry a few kilometres inland:
    // the nearest sea cell's temperature, and null for every wave.
    final forecast = summarizeForecast(
      weather: _calm(),
      sea: _series((time) => SeaHour(time: time, waterTemp: 4.7)),
      now: DateTime.utc(2026, 12, 21, 12),
    );

    expect(forecast.seaNow, isNull);
  });

  test('at a site known to be in the sea it is kept without waves', () {
    // A sheltered bay the wave model counts as land.
    final forecast = summarizeForecast(
      weather: _calm(),
      sea: _series((time) => SeaHour(time: time, waterTemp: 27)),
      waterType: WaterType.salt,
      now: DateTime.utc(2026, 12, 21, 12),
    );

    expect(forecast.seaNow?.waterTemp, 27);
  });

  test('fresh water keeps waves that come without a sea temperature', () {
    // What the marine service answers for the Great Lakes.
    final forecast = summarizeForecast(
      weather: _calm(),
      sea: _series((time) => SeaHour(time: time, waveHeight: 1.7)),
      waterType: WaterType.fresh,
      now: DateTime.utc(2026, 12, 21, 12),
    );

    expect(forecast.seaNow?.waveHeight, 1.7);
    expect(forecast.days.first.waveHeight, 1.7);
    expect(forecast.noSeaHere, isFalse);
  });

  test('fresh water leaves out waves that come with a sea temperature', () {
    // A cenote a few kilometres from the coast: these are the sea's waves.
    // One hour with a temperature is enough to tell.
    final forecast = summarizeForecast(
      weather: _calm(),
      sea: _series(
        (time) => SeaHour(
          time: time,
          waveHeight: 0.7,
          waterTemp: time.hour == 3 ? 28 : null,
        ),
      ),
      waterType: WaterType.fresh,
      now: DateTime.utc(2026, 12, 21, 12),
    );

    expect(forecast.seaNow, isNull);
    expect(forecast.days.map((d) => d.waveHeight), everyElement(isNull));
    expect(forecast.noSeaHere, isTrue);
  });

  test('a quarry on the shore of a great lake leaves out its waves', () {
    // The marine service answers it with the nearest cell of the lake.
    final forecast = summarizeForecast(
      weather: _calm(),
      sea: _series((time) => SeaHour(time: time, waveHeight: 0.9)),
      waterType: WaterType.fresh,
      enclosed: true,
      now: DateTime.utc(2026, 12, 21, 12),
    );

    expect(forecast.seaNow, isNull);
    expect(forecast.days.map((d) => d.waveHeight), everyElement(isNull));
    expect(forecast.noSeaHere, isTrue);
  });

  test('a brackish cenote by the coast leaves out the sea', () {
    // Casa Cenote is brackish, and is answered with the open sea's figures.
    final forecast = summarizeForecast(
      weather: _calm(),
      sea: _series(
        (time) => SeaHour(time: time, waveHeight: 1.4, waterTemp: 28),
      ),
      waterType: WaterType.brackish,
      enclosed: true,
      now: DateTime.utc(2026, 12, 21, 12),
    );

    expect(forecast.seaNow, isNull);
    expect(forecast.days.map((d) => d.waveHeight), everyElement(isNull));
    expect(forecast.noSeaHere, isTrue);
  });

  test('only an answer can say there is no sea', () {
    bool noSea(ForecastSeries<SeaHour>? sea) => summarizeForecast(
      weather: _calm(),
      sea: sea,
      now: DateTime.utc(2026, 12, 21, 12),
    ).noSeaHere;

    expect(noSea(null), isFalse);
    expect(
      noSea(const ForecastSeries(utcOffset: Duration.zero, hours: [])),
      isTrue,
    );
  });

  test('one hour without waves keeps its sea temperature', () {
    final forecast = summarizeForecast(
      weather: _calm(),
      sea: _series(
        (time) => SeaHour(
          time: time,
          waterTemp: 28,
          waveHeight: time.hour == 12 ? null : 0.4,
        ),
      ),
      now: DateTime.utc(2026, 12, 21, 12),
    );

    expect(forecast.seaNow?.waterTemp, 28);
  });

  test('the sky is the highest code of the daytime', () {
    final forecast = summarizeForecast(
      weather: _series(
        (time) => WeatherHour(
          time: time,
          weatherCode: switch (time.hour) {
            3 => 95,
            13 => 61,
            _ => 1,
          },
        ),
      ),
      now: DateTime.utc(2026, 12, 21, 1),
    );

    expect(forecast.days.first.weatherCode, 61);
  });
}
