import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/safety/domain/services/live_activity_decision.dart';

/// The Live Activity switch and what the app remembers about the activity.
/// Kept on this device and never synced: both describe its Lock Screen.
class LiveActivityStore {
  static const _enabledKey = 'live_activity_enabled';
  static const _startedAtKey = 'live_activity_started_at';
  static const _shownDiveEndKey = 'live_activity_shown_dive_end';
  static const _dismissedDiveEndKey = 'live_activity_dismissed_dive_end';

  final SharedPreferences _prefs;

  LiveActivityStore(this._prefs);

  bool get enabled => _prefs.getBool(_enabledKey) ?? false;

  /// Switching on also forgets the activity before it, so one that was swiped
  /// away comes back at once.
  Future<void> setEnabled(bool value) async {
    if (value) await saveMemory(const LiveActivityMemory());
    await _prefs.setBool(_enabledKey, value);
  }

  LiveActivityMemory get memory => LiveActivityMemory(
    startedAt: _read(_startedAtKey),
    shownDiveEnd: _read(_shownDiveEndKey),
    dismissedDiveEnd: _read(_dismissedDiveEndKey),
  );

  Future<void> saveMemory(LiveActivityMemory memory) async {
    await _write(_startedAtKey, memory.startedAt);
    await _write(_shownDiveEndKey, memory.shownDiveEnd);
    await _write(_dismissedDiveEndKey, memory.dismissedDiveEnd);
  }

  DateTime? _read(String key) {
    final millis = _prefs.getInt(key);
    return millis == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
  }

  Future<void> _write(String key, DateTime? time) => time == null
      ? _prefs.remove(key)
      : _prefs.setInt(key, time.millisecondsSinceEpoch);
}
