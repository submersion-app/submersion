import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/weather/presentation/widgets/site_weather/forecast_text.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

void main() {
  final text = ForecastText(
    AppLocalizationsEn(),
    const UnitFormatter(AppSettings()),
  );

  test('wind is named by the nearest of eight directions', () {
    final names = {
      0.0: 'N',
      22.0: 'N',
      23.0: 'NE',
      45.0: 'NE',
      90.0: 'E',
      135.0: 'SE',
      180.0: 'S',
      225.0: 'SW',
      270.0: 'W',
      315.0: 'NW',
      337.0: 'NW',
      338.0: 'N',
      360.0: 'N',
    };
    for (final MapEntry(key: degrees, value: name) in names.entries) {
      expect(
        text.wind(5, degrees),
        'Wind 18 km/h $name',
        reason: '$degrees degrees',
      );
    }
  });

  test('a figure without its companion stands alone', () {
    expect(text.wind(5), 'Wind 18 km/h');
    expect(text.waves(0.8), 'Waves 0.8m');
    expect(text.waves(0.8, 6.4), 'Waves 0.8m, 6 s');
  });

  test('a missing value gives no line', () {
    expect(text.temperature(null), isNull);
    expect(text.sea(null), isNull);
    expect(text.wind(null, 90), isNull);
    expect(text.gusts(null), isNull);
    expect(text.waves(null, 6), isNull);
    expect(text.rain(null), isNull);
  });
}
