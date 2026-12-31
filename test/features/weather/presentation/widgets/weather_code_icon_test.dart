import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/weather/presentation/widgets/site_weather/weather_code_icon.dart';
import 'package:submersion/features/weather/presentation/widgets/weather_description_builder.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

void main() {
  test('each kind of sky has its icon', () {
    final skies = {
      Icons.wb_sunny_outlined: [0, 1],
      Icons.wb_cloudy_outlined: [2],
      Icons.cloud: [3],
      Icons.foggy: [45, 48],
      Icons.grain: [51, 53, 55, 56, 57],
      Icons.water_drop_outlined: [61, 63, 65, 66, 67, 80, 81, 82],
      Icons.ac_unit: [71, 73, 75, 77, 85, 86],
      Icons.thunderstorm_outlined: [95, 96, 99],
    };
    for (final MapEntry(key: icon, value: codes) in skies.entries) {
      for (final code in codes) {
        expect(weatherCodeIcon(code), icon, reason: 'code $code');
      }
    }
  });

  test('an unknown sky is a dash, never a sun', () {
    for (final code in [null, -1, 4, 44, 100]) {
      expect(weatherCodeIcon(code), Icons.remove, reason: 'code $code');
    }
  });

  test('every code with words has an icon', () {
    final l10n = AppLocalizationsEn();
    for (var code = 0; code < 100; code++) {
      if (wmoCodeLabel(l10n, code) == null) continue;
      expect(weatherCodeIcon(code), isNot(Icons.remove), reason: 'code $code');
    }
  });
}
