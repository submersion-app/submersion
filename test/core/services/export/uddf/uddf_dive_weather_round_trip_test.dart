import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/export/uddf/uddf_dive_weather.dart';
import 'package:submersion/core/services/export/uddf/uddf_export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_import_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// Issue #5680: wind, cloud cover, precipitation, humidity and the weather
/// description survive a UDDF export and re-import from both writers.
void main() {
  Dive dive({
    double? windSpeed,
    CurrentDirection? windDirection,
    CloudCover? cloudCover,
    Precipitation? precipitation,
    double? humidity,
    String? weatherDescription,
    int? weatherCode,
    WeatherSource? weatherSource,
    DateTime? weatherFetchedAt,
    Set<WeatherCondition> weatherConditions = const {},
  }) => Dive(
    id: 'dive-a',
    diveNumber: 1,
    dateTime: DateTime.utc(2026, 3, 1, 9),
    bottomTime: const Duration(minutes: 45),
    maxDepth: 25.0,
    tanks: const [DiveTank(id: 'tank-a', gasMix: GasMix(o2: 32))],
    windSpeed: windSpeed,
    windDirection: windDirection,
    cloudCover: cloudCover,
    precipitation: precipitation,
    humidity: humidity,
    weatherDescription: weatherDescription,
    weatherCode: weatherCode,
    weatherSource: weatherSource,
    weatherFetchedAt: weatherFetchedAt,
    weatherConditions: weatherConditions,
  );

  final writers = <String, Future<String> Function(List<Dive>)>{
    'full backup': (dives) =>
        UddfFullExportService().generateAllDataXmlForTest(dives: dives),
    'dives-only export': (dives) =>
        UddfExportService().generateDivesUddfContent(dives),
  };

  Future<Map<String, dynamic>> restore(String xml) async =>
      (await UddfFullImportService().importAllDataFromUddf(xml)).dives.single;

  for (final MapEntry(key: name, value: write) in writers.entries) {
    group(name, () {
      test('restores all six weather fields', () async {
        final restored = await restore(
          await write([
            dive(
              windSpeed: 7.5,
              windDirection: CurrentDirection.northEast,
              cloudCover: CloudCover.partlyCloudy,
              precipitation: Precipitation.lightRain,
              humidity: 82,
              weatherDescription: 'Squalls & <sun>',
            ),
          ]),
        );

        expect(restored['windSpeed'], 7.5);
        expect(restored['windDirection'], 'northEast');
        expect(restored['cloudCover'], 'partlyCloudy');
        expect(restored['precipitation'], 'lightRain');
        expect(restored['humidity'], 82);
        expect(restored['weatherDescription'], 'Squalls & <sun>');
      });

      test('restores the weather code, source and fetch time', () async {
        final fetchedAt = DateTime.utc(2026, 3, 1, 12, 30, 5);
        final restored = await restore(
          await write([
            dive(
              weatherCode: 95,
              weatherSource: WeatherSource.openMeteo,
              weatherFetchedAt: fetchedAt,
            ),
          ]),
        );

        expect(restored['weatherCode'], 95);
        expect(restored['weatherSource'], 'openMeteo');
        expect(restored['weatherFetchedAt'], fetchedAt);
      });

      test('restores the weather conditions (#5578)', () async {
        final xml = await write([
          dive(
            weatherConditions: const {
              WeatherCondition.thunderstorm,
              WeatherCondition.fog,
            },
          ),
        ]);

        expect('<weathercondition>'.allMatches(xml), hasLength(2));
        final restored = await restore(xml);
        expect(restored['weatherConditions'], {
          WeatherCondition.fog,
          WeatherCondition.thunderstorm,
        });
      });

      test('keeps knots wind and fractional humidity exact', () async {
        // 10 kn, stored in m/s: rounded to 0.1 m/s it reads back as 9.9 kn.
        const tenKnots = 10 * 0.514444;
        final restored = await restore(
          await write([dive(windSpeed: tenKnots, humidity: 82.5)]),
        );

        expect(restored['windSpeed'], tenKnots);
        expect(restored['humidity'], 82.5);
      });

      test('writes and restores nothing for unset weather', () async {
        final xml = await write([dive(precipitation: Precipitation.none)]);

        for (final element in UddfDiveWeather.elementNames) {
          expect(xml, isNot(contains('<$element')), reason: element);
        }
        final restored = await restore(xml);
        for (final key in UddfDiveWeather.elementToMapKey.values) {
          expect(restored.containsKey(key), isFalse, reason: key);
        }
      });
    });
  }

  group('read', () {
    Map<String, Object> read(String inner) => UddfDiveWeather.read(
      XmlDocument.parse(
        '<informationbeforedive>$inner</informationbeforedive>',
      ).rootElement,
    );

    test('matches enum names in any case and trims text', () {
      expect(
        read(
          '<winddirection> SOUTHWEST </winddirection>'
          '<cloudcover>overcast</cloudcover>'
          '<precipitation>Hail</precipitation>'
          '<weatherdescription>  Calm  </weatherdescription>',
        ),
        {
          'windDirection': 'southWest',
          'cloudCover': 'overcast',
          'precipitation': 'hail',
          'weatherDescription': 'Calm',
        },
      );
    });

    test('matches English display names, as the CSV import does', () {
      expect(
        read(
          '<winddirection>North-East</winddirection>'
          '<cloudcover>partly cloudy</cloudcover>'
          '<precipitation>Light Rain</precipitation>',
        ),
        {
          'windDirection': 'northEast',
          'cloudCover': 'partlyCloudy',
          'precipitation': 'lightRain',
        },
      );
    });

    test('reads the fetch time as UTC, whatever offset it carries', () {
      expect(
        read('<weatherfetchedat>2026-03-01T14:30:05+02:00</weatherfetchedat>'),
        {'weatherFetchedAt': DateTime.utc(2026, 3, 1, 12, 30, 5)},
      );
    });

    test('ignores a code outside WMO 0 to 99 and an unknown source', () {
      expect(
        read(
          '<weathercode>100</weathercode>'
          '<weathersource>satellite</weathersource>'
          '<weatherfetchedat>yesterday</weatherfetchedat>',
        ),
        isEmpty,
      );
      expect(read('<weathercode>-1</weathercode>'), isEmpty);
      expect(read('<weathercode>2.5</weathercode>'), isEmpty);
      expect(
        read(
          '<weathercode>0</weathercode><weathersource>Manual</weathersource>',
        ),
        {'weatherCode': 0, 'weatherSource': 'manual'},
      );
    });

    test('ignores unknown names, bad numbers and blank text', () {
      expect(
        read(
          '<windspeed>breezy</windspeed>'
          '<winddirection>upwind</winddirection>'
          '<cloudcover>fog</cloudcover>'
          '<precipitation>frogs</precipitation>'
          '<humidity>wet</humidity>'
          '<weatherdescription>   </weatherdescription>',
        ),
        isEmpty,
      );
    });

    test('ignores negative wind and humidity outside 0 to 100', () {
      expect(
        read('<windspeed>-3</windspeed><humidity>140</humidity>'),
        isEmpty,
      );
      expect(read('<humidity>-1</humidity>'), isEmpty);
      expect(read('<windspeed>0</windspeed><humidity>100</humidity>'), {
        'windSpeed': 0.0,
        'humidity': 100.0,
      });
    });
  });
}
