import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Which watch marks this device has applied, and to which dive (issue
/// #637).
///
/// A mark can be delivered twice, and a surfacing has to find the dive its
/// entry made or joined. Kept on the device, in SharedPreferences: the watch
/// is paired to this phone, and the dives the marks made are what syncs.
class WatchMarkLedger {
  WatchMarkLedger(this._prefs) : _entries = _read(_prefs);

  final SharedPreferences _prefs;

  /// Mark id to dive id, oldest first. A null dive is a mark that was
  /// applied to nothing, remembered so it is not tried again.
  final Map<String, String?> _entries;

  static const prefsKey = 'watch_link_mark_ledger';

  /// How many marks are remembered: years of diving, and still small.
  static const kept = 200;

  static Map<String, String?> _read(SharedPreferences prefs) {
    final entries = <String, String?>{};
    final raw = prefs.getString(prefsKey);
    if (raw == null) return entries;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return entries;
      for (final pair in decoded) {
        if (pair is List && pair.length == 2 && pair[0] is String) {
          entries[pair[0] as String] = pair[1] is String
              ? pair[1] as String
              : null;
        }
      }
    } on FormatException {
      // Unreadable: start again. The marks' own times still place them.
    }
    return entries;
  }

  bool has(String markId) => _entries.containsKey(markId);

  /// The dive [markId] was applied to, or null when it is unknown or went
  /// to no dive.
  String? diveFor(String markId) => _entries[markId];

  Future<void> record(String markId, String? diveId) async {
    _entries.remove(markId);
    _entries[markId] = diveId;
    while (_entries.length > kept) {
      _entries.remove(_entries.keys.first);
    }
    await _prefs.setString(
      prefsKey,
      jsonEncode([
        for (final entry in _entries.entries) [entry.key, entry.value],
      ]),
    );
  }
}
