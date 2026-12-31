import 'dart:convert';

import 'package:submersion/core/constants/enums.dart';

// The one place a dive's weather conditions (issue #5578) are turned into
// their stored form and back. `dives.weather_conditions` holds a JSON array
// of WeatherCondition names in declaration order, or null for none, so two
// devices that save the same set store the same text and sync sees no
// change between them.

/// The stored form of [conditions]: null when empty, otherwise a JSON array
/// of their names in declaration order.
String? encodeWeatherConditions(Set<WeatherCondition> conditions) {
  if (conditions.isEmpty) return null;
  return jsonEncode([
    for (final c in WeatherCondition.values)
      if (conditions.contains(c)) c.name,
  ]);
}

/// The conditions [stored] names. Null, blank and malformed text read as
/// none, and a name this build does not know (a newer peer's) is skipped.
Set<WeatherCondition> decodeWeatherConditions(String? stored) {
  if (stored == null || stored.trim().isEmpty) return const {};
  final Object? decoded;
  try {
    decoded = jsonDecode(stored);
  } on FormatException {
    return const {};
  }
  if (decoded is! List) return const {};
  return parseWeatherConditionNames(decoded.whereType<String>());
}

/// The conditions [names] spell, matched trimmed and case-folded; anything
/// else is skipped. For text from a file (CSV, UDDF) as well as the column.
Set<WeatherCondition> parseWeatherConditionNames(Iterable<String> names) {
  final wanted = {for (final n in names) n.trim().toLowerCase()};
  return {
    for (final c in WeatherCondition.values)
      if (wanted.contains(c.name.toLowerCase())) c,
  };
}

/// The conditions a spreadsheet cell names by display name, such as
/// `Fog; Storm` (the Submersion CSV export's form), split on `;` or `,`;
/// unknown names are skipped.
Set<WeatherCondition> parseWeatherConditionDisplayNames(String? text) {
  if (text == null) return const {};
  final wanted = {
    for (final part in text.split(RegExp('[;,]'))) part.trim().toLowerCase(),
  };
  return {
    for (final c in WeatherCondition.values)
      if (wanted.contains(c.displayName.toLowerCase())) c,
  };
}

/// What a forecast's WMO weather code says about the conditions: 45 and 48
/// are fog, 95 to 99 thunderstorm. Every other code, and no code, says
/// nothing.
Set<WeatherCondition> weatherConditionsForCode(int? wmoCode) {
  if (wmoCode == null) return const {};
  if (wmoCode == 45 || wmoCode == 48) return const {WeatherCondition.fog};
  if (wmoCode >= 95 && wmoCode <= 99) {
    return const {WeatherCondition.thunderstorm};
  }
  return const {};
}
