import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/dive_import/domain/entities/health_export_record.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// The dives this device saved to Apple Health, in SharedPreferences beside
/// the other Apple Health state: device-local, so library sync never carries
/// them to another device.
class HealthExportRecordStore {
  HealthExportRecordStore(this._prefs);

  final SharedPreferences _prefs;

  /// Every record, by dive id. Unreadable entries are left out.
  Map<String, HealthExportRecord> all() {
    final raw = _prefs.getString(SettingsKeys.healthExportRecords);
    if (raw == null) return const {};
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return const {};
    }
    if (decoded is! Map) return const {};
    final records = <String, HealthExportRecord>{};
    for (final MapEntry(:key, :value) in decoded.entries) {
      final record = key is String
          ? HealthExportRecord.fromJson(key, value)
          : null;
      if (record != null) records[key as String] = record;
    }
    return records;
  }

  HealthExportRecord? recordFor(String diveId) => all()[diveId];

  Future<void> save(HealthExportRecord record) =>
      _write({...all(), record.diveId: record});

  Future<void> remove(String diveId) async {
    final records = all();
    if (!records.containsKey(diveId)) return;
    await _write({
      for (final entry in records.entries)
        if (entry.key != diveId) entry.key: entry.value,
    });
  }

  Future<void> _write(Map<String, HealthExportRecord> records) =>
      _prefs.setString(
        SettingsKeys.healthExportRecords,
        jsonEncode({
          for (final entry in records.entries) entry.key: entry.value.toJson(),
        }),
      );
}
