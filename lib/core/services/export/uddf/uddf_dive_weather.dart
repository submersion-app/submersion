import 'package:xml/xml.dart';

import 'package:submersion/core/constants/enum_display_lookup.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/export/uddf/uddf_import_parsers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// A dive's wind, cloud cover, precipitation, humidity and weather
/// description in UDDF (#5680).
///
/// UDDF has no elements for these. Submersion writes its own inside the
/// dive's `<informationbeforedive>`, beside the standard `airtemperature`
/// and `atmosphericpressure`. Both writers and the reader use this class,
/// so a file round-trips through either export.
abstract final class UddfDiveWeather {
  /// Element name to dive map key, shared with the reader.
  static const elementToMapKey = {
    'windspeed': 'windSpeed',
    'winddirection': 'windDirection',
    'cloudcover': 'cloudCover',
    'precipitation': 'precipitation',
    'humidity': 'humidity',
    'weatherdescription': 'weatherDescription',
  };

  /// Every element this class writes or reads.
  static Iterable<String> get elementNames => elementToMapKey.keys;

  /// Writes each of [dive]'s weather fields that is set. Precipitation
  /// [Precipitation.none] is the same as unset and is not written.
  ///
  /// Wind speed and humidity keep every digit: wind is stored in m/s, so a
  /// speed the diver entered in knots or km/h comes back exactly only
  /// unrounded, and humidity takes decimals as entered.
  static void write(XmlBuilder builder, Dive dive) {
    final precipitation = dive.precipitation == Precipitation.none
        ? null
        : dive.precipitation;
    final values = {
      'windspeed': dive.windSpeed?.toString(),
      'winddirection': dive.windDirection?.name,
      'cloudcover': dive.cloudCover?.name,
      'precipitation': precipitation?.name,
      'humidity': dive.humidity?.toString(),
      'weatherdescription': dive.weatherDescription,
    };
    for (final MapEntry(:key, :value) in values.entries) {
      if (value == null || value.trim().isEmpty) continue;
      builder.element(key, nest: value);
    }
  }

  /// The weather fields in [before], a dive's `<informationbeforedive>`,
  /// keyed as the dive map expects them.
  ///
  /// Enums match by name or English display name ("Partly Cloudy"), in any
  /// case, as the CSV import reads them, and come back as the canonical
  /// `Enum.name`; an unknown name, a number that does not parse, a negative
  /// wind speed, a humidity outside 0 to 100 and blank text are left out.
  static Map<String, Object> read(XmlElement before) {
    String? text(String element) =>
        UddfImportParsers.getElementText(before, element);

    final windSpeed = UddfImportParsers.parseUddfDouble(text('windspeed'));
    final humidity = UddfImportParsers.parseUddfDouble(text('humidity'));
    final values = <String, Object?>{
      'windSpeed': windSpeed != null && windSpeed >= 0 ? windSpeed : null,
      'windDirection': enumByDisplayName(
        CurrentDirection.values,
        (v) => v.displayName,
        text('winddirection'),
      )?.name,
      'cloudCover': enumByDisplayName(
        CloudCover.values,
        (v) => v.displayName,
        text('cloudcover'),
      )?.name,
      'precipitation': enumByDisplayName(
        Precipitation.values,
        (v) => v.displayName,
        text('precipitation'),
      )?.name,
      'humidity': humidity != null && humidity >= 0 && humidity <= 100
          ? humidity
          : null,
      'weatherDescription': text('weatherdescription'),
    };
    return {for (final MapEntry(:key, :value) in values.entries) key: ?value};
  }
}
