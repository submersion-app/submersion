import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_weather_values.dart';

/// Issue #5578: Diving Log keeps weather as one word in the logbook's
/// language. Recognised words fill cloud cover, precipitation or the weather
/// conditions; anything unrecognised keeps the whole text.
void main() {
  test('Nebel gives fog only', () {
    final w = divingLogWeather('Nebel');
    expect(w.conditions, {WeatherCondition.fog});
    expect(w.cloudCover, isNull);
    expect(w.precipitation, isNull);
    expect(w.leftoverText, isNull);
  });

  test('Gewitter gives thunderstorm', () {
    expect(divingLogWeather('Gewitter').conditions, {
      WeatherCondition.thunderstorm,
    });
  });

  test('the four conditions in English and German', () {
    for (final (word, condition) in [
      ('Fog', WeatherCondition.fog),
      ('foggy', WeatherCondition.fog),
      ('neblig', WeatherCondition.fog),
      ('Haze', WeatherCondition.haze),
      ('hazy', WeatherCondition.haze),
      ('Dunst', WeatherCondition.haze),
      ('dunstig', WeatherCondition.haze),
      ('diesig', WeatherCondition.haze),
      ('Storm', WeatherCondition.storm),
      ('stormy', WeatherCondition.storm),
      ('Sturm', WeatherCondition.storm),
      ('stürmisch', WeatherCondition.storm),
      ('Thunderstorm', WeatherCondition.thunderstorm),
    ]) {
      final w = divingLogWeather(word);
      expect(w.conditions, {condition}, reason: word);
      expect(w.leftoverText, isNull, reason: word);
    }
  });

  test('Sunny gives clear', () {
    final w = divingLogWeather('Sunny');
    expect(w.cloudCover, CloudCover.clear);
    expect(w.conditions, isEmpty);
    expect(w.leftoverText, isNull);
  });

  test('cloud cover and precipitation words', () {
    expect(divingLogWeather('sonnig').cloudCover, CloudCover.clear);
    expect(
      divingLogWeather('partly cloudy').cloudCover,
      CloudCover.partlyCloudy,
    );
    expect(
      divingLogWeather('leicht bewölkt').cloudCover,
      CloudCover.partlyCloudy,
    );
    expect(divingLogWeather('Cloudy').cloudCover, CloudCover.mostlyCloudy);
    expect(divingLogWeather('bedeckt').cloudCover, CloudCover.overcast);
    expect(divingLogWeather('Regen').precipitation, Precipitation.rain);
    expect(
      divingLogWeather('Starkregen').precipitation,
      Precipitation.heavyRain,
    );
    expect(divingLogWeather('Schnee').precipitation, Precipitation.snow);
    expect(divingLogWeather('Hagel').precipitation, Precipitation.hail);
  });

  test('bewölkt, Regen gives mostlyCloudy and rain', () {
    final w = divingLogWeather('bewölkt, Regen');
    expect(w.cloudCover, CloudCover.mostlyCloudy);
    expect(w.precipitation, Precipitation.rain);
    expect(w.leftoverText, isNull);
  });

  test('sunny, cloudy keeps the first cloud cover', () {
    expect(divingLogWeather('sunny, cloudy').cloudCover, CloudCover.clear);
  });

  test('mixed value keeps the text', () {
    final w = divingLogWeather('Regen, windig');
    expect(w.precipitation, Precipitation.rain);
    expect(w.leftoverText, 'Regen, windig');
  });

  test('unknown word gives text only', () {
    final w = divingLogWeather('herrlich');
    expect(w.cloudCover, isNull);
    expect(w.precipitation, isNull);
    expect(w.conditions, isEmpty);
    expect(w.leftoverText, 'herrlich');
  });

  test('blank gives nothing', () {
    for (final raw in [null, '', '   ', ' , ']) {
      final w = divingLogWeather(raw);
      expect(w.cloudCover, isNull, reason: '$raw');
      expect(w.conditions, isEmpty, reason: '$raw');
      expect(w.leftoverText, isNull, reason: '$raw');
    }
  });

  test('splits on slash, semicolon and plus too', () {
    final w = divingLogWeather('Nebel / Sturm; Regen + bedeckt');
    expect(w.conditions, {WeatherCondition.fog, WeatherCondition.storm});
    expect(w.precipitation, Precipitation.rain);
    expect(w.cloudCover, CloudCover.overcast);
    expect(w.leftoverText, isNull);
  });
}
