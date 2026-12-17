import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/weather_conditions.dart';

/// The stored form of a dive's weather conditions and what a forecast's
/// WMO code says about them (issue #5578).
void main() {
  group('encodeWeatherConditions', () {
    test('an empty set is stored as null', () {
      expect(encodeWeatherConditions(const {}), isNull);
    });

    test('names are written in enum order, whatever the set order', () {
      expect(
        encodeWeatherConditions({WeatherCondition.storm, WeatherCondition.fog}),
        '["fog","storm"]',
      );
    });
  });

  group('decodeWeatherConditions', () {
    test('null, blank and malformed text read as none', () {
      expect(decodeWeatherConditions(null), isEmpty);
      expect(decodeWeatherConditions(''), isEmpty);
      expect(decodeWeatherConditions('   '), isEmpty);
      expect(decodeWeatherConditions('fog'), isEmpty);
      expect(decodeWeatherConditions('{"fog":true}'), isEmpty);
      expect(decodeWeatherConditions('[1,2]'), isEmpty);
    });

    test('decode drops unknown names', () {
      expect(decodeWeatherConditions('["storm","mist","fog"]'), {
        WeatherCondition.fog,
        WeatherCondition.storm,
      });
    });

    test('round trip every subset', () {
      const all = WeatherCondition.values;
      for (var mask = 0; mask < 1 << all.length; mask++) {
        final set = {
          for (var i = 0; i < all.length; i++)
            if (mask & (1 << i) != 0) all[i],
        };
        expect(
          decodeWeatherConditions(encodeWeatherConditions(set)),
          set,
          reason: 'mask $mask',
        );
      }
    });
  });

  group('weatherConditionsForCode', () {
    test('codes 45 and 48 give fog', () {
      expect(weatherConditionsForCode(45), {WeatherCondition.fog});
      expect(weatherConditionsForCode(48), {WeatherCondition.fog});
    });

    test('codes 95 to 99 give thunderstorm', () {
      for (var code = 95; code <= 99; code++) {
        expect(weatherConditionsForCode(code), {WeatherCondition.thunderstorm});
      }
    });

    test('other codes and no code give none', () {
      for (final code in [0, 3, 44, 49, 61, 94, 100, null]) {
        expect(weatherConditionsForCode(code), isEmpty, reason: '$code');
      }
    });
  });

  test('parseWeatherConditionNames keeps known names, folding case', () {
    expect(parseWeatherConditionNames([' Fog ', 'mist', 'THUNDERSTORM']), {
      WeatherCondition.fog,
      WeatherCondition.thunderstorm,
    });
  });

  test('parseWeatherConditionDisplayNames reads a CSV cell', () {
    expect(parseWeatherConditionDisplayNames('Fog; storm, Mist'), {
      WeatherCondition.fog,
      WeatherCondition.storm,
    });
    expect(parseWeatherConditionDisplayNames(null), isEmpty);
    expect(parseWeatherConditionDisplayNames(''), isEmpty);
  });
}
