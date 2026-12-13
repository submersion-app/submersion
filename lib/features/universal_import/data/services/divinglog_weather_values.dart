import 'package:submersion/core/constants/enums.dart';

/// What a Diving Log Weather value says (issue #5578): the cloud cover,
/// precipitation and weather conditions its words name, and the original
/// text when any word was not recognised, so nothing is lost.
typedef DivingLogWeather = ({
  CloudCover? cloudCover,
  Precipitation? precipitation,
  Set<WeatherCondition> conditions,
  String? leftoverText,
});

/// Diving Log keeps weather as one free-text value in the logbook's
/// language, such as `Regen` or `bewölkt, Nebel`. Each part (split on
/// `,`, `/`, `;` and `+`) is matched, case folded, against English and
/// German words. When two parts name the same single-value field, the first
/// wins. When every part is recognised, [DivingLogWeather.leftoverText] is
/// null; otherwise it is the whole original text.
DivingLogWeather divingLogWeather(String? raw) {
  final text = raw?.trim();
  final parts = [
    for (final part in (text ?? '').split(RegExp('[,/;+]')))
      if (part.trim().isNotEmpty) _normalize(part),
  ];
  CloudCover? cloudCover;
  Precipitation? precipitation;
  final conditions = <WeatherCondition>{};
  var unknown = false;
  for (final part in parts) {
    if (_cloudCover[part] case final c?) {
      cloudCover ??= c;
    } else if (_precipitation[part] case final p?) {
      precipitation ??= p;
    } else if (_conditions[part] case final w?) {
      conditions.add(w);
    } else {
      unknown = true;
    }
  }
  return (
    cloudCover: cloudCover,
    precipitation: precipitation,
    conditions: {
      for (final c in WeatherCondition.values)
        if (conditions.contains(c)) c,
    },
    leftoverText: unknown ? text : null,
  );
}

/// [word] trimmed, lower case, single spaced, with German letters spelled
/// out (`ö` or `o` plus a combining diaeresis becomes `oe`, `ß` becomes
/// `ss`), so `bewölkt`, a decomposed `bewölkt` and `bewoelkt` all match.
String _normalize(String word) => word
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp('[ö]|ö'), 'oe')
    .replaceAll(RegExp('[ü]|ü'), 'ue')
    .replaceAll(RegExp('[ä]|ä'), 'ae')
    .replaceAll('ß', 'ss');

// The tables hold normalized words (see [_normalize]).

const Map<String, CloudCover> _cloudCover = {
  'sunny': CloudCover.clear,
  'clear': CloudCover.clear,
  'sonnig': CloudCover.clear,
  'klar': CloudCover.clear,
  'heiter': CloudCover.clear,
  'partly cloudy': CloudCover.partlyCloudy,
  'leicht bewoelkt': CloudCover.partlyCloudy,
  'teilweise bewoelkt': CloudCover.partlyCloudy,
  'cloudy': CloudCover.mostlyCloudy,
  'mostly cloudy': CloudCover.mostlyCloudy,
  'bewoelkt': CloudCover.mostlyCloudy,
  'overcast': CloudCover.overcast,
  'bedeckt': CloudCover.overcast,
};

const Map<String, Precipitation> _precipitation = {
  'drizzle': Precipitation.drizzle,
  'nieselregen': Precipitation.drizzle,
  'light rain': Precipitation.lightRain,
  'leichter regen': Precipitation.lightRain,
  'rain': Precipitation.rain,
  'rainy': Precipitation.rain,
  'regen': Precipitation.rain,
  'heavy rain': Precipitation.heavyRain,
  'starker regen': Precipitation.heavyRain,
  'starkregen': Precipitation.heavyRain,
  'snow': Precipitation.snow,
  'schnee': Precipitation.snow,
  'sleet': Precipitation.sleet,
  'schneeregen': Precipitation.sleet,
  'hail': Precipitation.hail,
  'hagel': Precipitation.hail,
};

const Map<String, WeatherCondition> _conditions = {
  'fog': WeatherCondition.fog,
  'foggy': WeatherCondition.fog,
  'nebel': WeatherCondition.fog,
  'neblig': WeatherCondition.fog,
  'haze': WeatherCondition.haze,
  'hazy': WeatherCondition.haze,
  'dunst': WeatherCondition.haze,
  'dunstig': WeatherCondition.haze,
  'diesig': WeatherCondition.haze,
  'storm': WeatherCondition.storm,
  'stormy': WeatherCondition.storm,
  'sturm': WeatherCondition.storm,
  'stuermisch': WeatherCondition.storm,
  'thunderstorm': WeatherCondition.thunderstorm,
  'thunderstorms': WeatherCondition.thunderstorm,
  'gewitter': WeatherCondition.thunderstorm,
};
