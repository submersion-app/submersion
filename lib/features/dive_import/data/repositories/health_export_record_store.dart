import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/dive_import/domain/entities/health_export_record.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// The dives this device saved to Apple Health, and those it found Health
/// must not hold, in SharedPreferences beside the other Apple Health state:
/// device-local, so library sync never carries them to another device.
///
/// Read from preferences once and kept in memory. Every change is written
/// at once, except inside [deferWrites], which writes once at its end.
class HealthExportRecordStore {
  HealthExportRecordStore(this._prefs);

  final SharedPreferences _prefs;

  /// The key a skipped dive's entry keeps its version under. Its entry has
  /// no workout, so a [HealthExportRecord] never reads it.
  static const _skippedVersionKey = 'skippedVersion';

  Map<String, HealthExportRecord>? _records;
  Map<String, int>? _skipped;
  int _deferDepth = 0;
  bool _dirty = false;

  // A version already occupied by a different energy payload cannot be
  // reused, even if the replacement is interrupted a second time. Write
  // this floor immediately, outside the sweep's deferred receipt batch.
  String _floorKey(String id) =>
      '${SettingsKeys.healthExportRecords}.floor.$id';

  int versionFloor(String id) => _prefs.getInt(_floorKey(id)) ?? 0;

  Future<void> reserveVersion(String id, int version) async {
    if (!await _prefs.setInt(_floorKey(id), version)) {
      throw StateError('Could not reserve a workout version');
    }
  }

  /// Every record, by dive id. Unreadable entries are left out.
  Map<String, HealthExportRecord> all() => Map.unmodifiable(_loadedRecords);

  HealthExportRecord? recordFor(String diveId) => _loadedRecords[diveId];

  /// The version at which [diveId] was found to be a dive Health must not
  /// hold, or null when it was not.
  int? skippedVersion(String diveId) => _loadedSkipped[diveId];

  Future<void> save(HealthExportRecord record) {
    _records = {..._loadedRecords, record.diveId: record};
    _skipped = _without(_loadedSkipped, record.diveId);
    return _changed();
  }

  /// Notes that [diveId] at [version] is a dive Health must not hold, so it
  /// is not read again until it changes.
  Future<void> skip(String diveId, int version) {
    _skipped = {..._loadedSkipped, diveId: version};
    return _changed();
  }

  /// Forgets [diveId]'s record and skip.
  Future<void> remove(String diveId) async {
    if (_prefs.containsKey(_floorKey(diveId))) {
      await _prefs.remove(_floorKey(diveId));
    }
    if (!_loadedRecords.containsKey(diveId) &&
        !_loadedSkipped.containsKey(diveId)) {
      return;
    }
    _records = _without(_loadedRecords, diveId);
    _skipped = _without(_loadedSkipped, diveId);
    return _changed();
  }

  /// Runs [body] with every change kept in memory, then writes them once,
  /// even when [body] throws, so what was saved before a failure stays
  /// recorded.
  Future<T> deferWrites<T>(Future<T> Function() body) async {
    _deferDepth++;
    try {
      return await body();
    } finally {
      _deferDepth--;
      if (_deferDepth == 0 && _dirty) await _write();
    }
  }

  Map<String, HealthExportRecord> get _loadedRecords {
    if (_records == null) _load();
    return _records!;
  }

  Map<String, int> get _loadedSkipped {
    if (_skipped == null) _load();
    return _skipped!;
  }

  static Map<String, V> _without<V>(Map<String, V> map, String key) => {
    for (final entry in map.entries)
      if (entry.key != key) entry.key: entry.value,
  };

  void _load() {
    final records = <String, HealthExportRecord>{};
    final skipped = <String, int>{};
    for (final MapEntry(:key, :value) in _decode().entries) {
      if (key is! String) continue;
      final record = HealthExportRecord.fromJson(key, value);
      final skippedVersion = value is Map ? value[_skippedVersionKey] : null;
      if (record != null) {
        records[key] = record;
      } else if (skippedVersion is int) {
        skipped[key] = skippedVersion;
      }
    }
    _records = records;
    _skipped = skipped;
  }

  Map<Object?, Object?> _decode() {
    final raw = _prefs.getString(SettingsKeys.healthExportRecords);
    if (raw == null) return const {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? decoded : const {};
    } on FormatException {
      return const {};
    }
  }

  Future<void> _changed() {
    if (_deferDepth > 0) {
      _dirty = true;
      return Future.value();
    }
    return _write();
  }

  Future<void> _write() {
    _dirty = false;
    return _prefs.setString(
      SettingsKeys.healthExportRecords,
      jsonEncode({
        for (final entry in _loadedSkipped.entries)
          entry.key: {_skippedVersionKey: entry.value},
        for (final entry in _loadedRecords.entries)
          entry.key: entry.value.toJson(),
      }),
    );
  }
}
