import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/dive_sites/domain/services/site_lookup_memory.dart';

/// Keeps [SiteLookupNote]s in this device's preferences, one JSON map per
/// diver (issue #4992).
///
/// A store that cannot be read gives no notes, so the worst a damaged value
/// does is offer every incomplete site again, which is how the run behaved
/// before notes existed.
class PrefsSiteLookupMemory implements SiteLookupMemory {
  PrefsSiteLookupMemory(this._prefs, {String? diverId})
    : _key = keyFor(diverId);

  static const String prefsKey = 'site_location_lookup_notes';

  static String keyFor(String? diverId) =>
      diverId == null ? prefsKey : '$prefsKey:$diverId';

  final SharedPreferences _prefs;
  final String _key;

  @override
  Future<Map<String, SiteLookupNote>> read() async {
    final raw = _prefs.getString(_key);
    if (raw == null) return {};
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return {};
    }
    if (decoded is! Map<String, dynamic>) return {};
    return {
      for (final entry in decoded.entries) entry.key: ?_noteFrom(entry.value),
    };
  }

  @override
  Future<void> write(Map<String, SiteLookupNote> notes) async {
    if (notes.isEmpty) {
      await _prefs.remove(_key);
      return;
    }
    await _prefs.setString(
      _key,
      jsonEncode({
        for (final entry in notes.entries)
          entry.key: {
            'lat': entry.value.latitude,
            'lon': entry.value.longitude,
            'blank': [for (final field in entry.value.blank) field.name],
            'types': ?entry.value.typeIds?.toList(),
          },
      }),
    );
  }

  /// One stored note, or null for an entry this version cannot read. An
  /// unknown field name, or site types that are not text, drop the whole
  /// note rather than narrowing it, so a partial note never hides a field
  /// from the next run.
  static SiteLookupNote? _noteFrom(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final lat = value['lat'];
    final lon = value['lon'];
    final blank = value['blank'];
    final types = value['types'];
    if (lat is! num || lon is! num || blank is! List) return null;
    if (types != null && (types is! List || types.any((t) => t is! String))) {
      return null;
    }
    final byName = SiteLocationField.values.asNameMap();
    final fields = [for (final name in blank) byName[name]];
    if (fields.isEmpty || fields.contains(null)) return null;
    return SiteLookupNote(
      latitude: lat.toDouble(),
      longitude: lon.toDouble(),
      blank: fields.whereType<SiteLocationField>().toSet(),
      typeIds: types is List ? types.whereType<String>().toSet() : null,
    );
  }
}
