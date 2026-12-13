import 'package:xml/xml.dart';

import 'package:submersion/core/constants/enum_display_lookup.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/export/uddf/uddf_import_parsers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/weather_conditions.dart';

/// A dive's wind, cloud cover, precipitation, weather conditions, humidity,
/// weather description and the code, source and time of a weather fetch in
/// UDDF (#5578, #5680).
///
/// UDDF has no elements for these. Submersion writes its own inside the
/// dive's `<informationbeforedive>`, beside the standard `airtemperature`
/// and `atmosphericpressure`. Both writers and the reader use this class,
/// so a file round-trips through either export.
abstract final class UddfDiveWeather {
  /// Element name to dive map key: what [write] writes and every key [read]
  /// can return.
  static const elementToMapKey = {
    'windspeed': 'windSpeed',
    'winddirection': 'windDirection',
    'cloudcover': 'cloudCover',
    'precipitation': 'precipitation',
    'weathercondition': 'weatherConditions',
    'humidity': 'humidity',
    'weatherdescription': 'weatherDescription',
    'weathercode': 'weatherCode',
    'weathersource': 'weatherSource',
    'weatherfetchedat': 'weatherFetchedAt',
  };

  /// Every element this class writes or reads.
  static Iterable<String> get elementNames => elementToMapKey.keys;

  /// Writes each of [dive]'s weather fields that is set. Precipitation
  /// [Precipitation.none] is the same as unset and is not written. Each
  /// weather condition gets its own element, in declaration order.
  ///
  /// Wind speed and humidity keep every digit: wind is stored in m/s, so a
  /// speed the diver entered in knots or km/h comes back exactly only
  /// unrounded, and humidity takes decimals as entered.
  static void write(XmlBuilder builder, Dive dive) {
    final precipitation = dive.precipitation == Precipitation.none
        ? null
        : dive.precipitation;
    final values = <(String, String?)>[
      ('windspeed', dive.windSpeed?.toString()),
      ('winddirection', dive.windDirection?.name),
      ('cloudcover', dive.cloudCover?.name),
      ('precipitation', precipitation?.name),
      for (final c in WeatherCondition.values)
        if (dive.weatherConditions.contains(c)) ('weathercondition', c.name),
      ('humidity', dive.humidity?.toString()),
      ('weatherdescription', dive.weatherDescription),
      ('weathercode', dive.weatherCode?.toString()),
      ('weathersource', dive.weatherSource?.name),
      ('weatherfetchedat', dive.weatherFetchedAt?.toUtc().toIso8601String()),
    ];
    for (final (element, value) in values) {
      if (value == null || value.trim().isEmpty) continue;
      builder.element(element, nest: value);
    }
  }

  /// The weather fields in [before], a dive's `<informationbeforedive>`,
  /// keyed as the dive map expects them.
  ///
  /// Enums match by name or English display name ("Partly Cloudy"), in any
  /// case, as the CSV import reads them, and come back as the canonical
  /// `Enum.name`. Weather conditions come back as a set, matched by name in
  /// any case. The fetch time comes back in UTC. An unknown name, a
  /// number or time that does not parse, a negative wind speed, a humidity
  /// outside 0 to 100, a weather code outside WMO's 0 to 99 and blank text
  /// are left out.
  static Map<String, Object> read(XmlElement before) {
    String? text(String element) =>
        UddfImportParsers.getElementText(before, element);

    final windSpeed = UddfImportParsers.parseUddfDouble(text('windspeed'));
    final humidity = UddfImportParsers.parseUddfDouble(text('humidity'));
    final code = int.tryParse(text('weathercode') ?? '');
    final fetchedAtText = text('weatherfetchedat');
    final conditions = parseWeatherConditionNames(
      before.findElements('weathercondition').map((e) => e.innerText),
    );
    // Keyed by element, so every key read returns is one [elementToMapKey]
    // names.
    final values = <String, Object?>{
      'windspeed': windSpeed != null && windSpeed >= 0 ? windSpeed : null,
      'winddirection': enumByDisplayName(
        CurrentDirection.values,
        (v) => v.displayName,
        text('winddirection'),
      )?.name,
      'cloudcover': enumByDisplayName(
        CloudCover.values,
        (v) => v.displayName,
        text('cloudcover'),
      )?.name,
      'precipitation': enumByDisplayName(
        Precipitation.values,
        (v) => v.displayName,
        text('precipitation'),
      )?.name,
      'weathercondition': conditions.isEmpty ? null : conditions,
      'humidity': humidity != null && humidity >= 0 && humidity <= 100
          ? humidity
          : null,
      'weatherdescription': text('weatherdescription'),
      'weathercode': code != null && code >= 0 && code <= 99 ? code : null,
      'weathersource': enumByDisplayName(
        WeatherSource.values,
        (v) => v.displayName,
        text('weathersource'),
      )?.name,
      'weatherfetchedat': fetchedAtText == null
          ? null
          : DateTime.tryParse(fetchedAtText)?.toUtc(),
    };
    return {
      for (final MapEntry(:key, :value) in values.entries)
        elementToMapKey[key]!: ?value,
    };
  }
}
