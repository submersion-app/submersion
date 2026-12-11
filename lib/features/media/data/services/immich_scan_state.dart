import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/services/immich/immich_api_client.dart';

/// This device's Immich scan state for one account: when it last scanned
/// and why its last scan failed. Per device, like the Lightroom poll state:
/// each signed-in device scans on its own.
class ImmichScanState {
  ImmichScanState({required SharedPreferences prefs, required String accountId})
    : _prefs = prefs,
      _accountId = accountId;

  final SharedPreferences _prefs;
  final String _accountId;

  String get _lastScanKey => 'immich_${_accountId}_last_scan_at';
  String get _lastErrorKey => 'immich_${_accountId}_last_error';

  DateTime? lastScanAt() {
    final ms = _prefs.getInt(_lastScanKey);
    return ms == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  }

  Future<void> setLastScanAt(DateTime t) =>
      _prefs.setInt(_lastScanKey, t.millisecondsSinceEpoch);

  /// What failed the last scan: an `ImmichErrorKind` name, or `other`.
  /// Null when the last scan succeeded.
  String? lastError() => _prefs.getString(_lastErrorKey);

  Future<void> setLastError(String? error) async {
    if (error == null) {
      await _prefs.remove(_lastErrorKey);
    } else {
      await _prefs.setString(_lastErrorKey, error);
    }
  }

  /// Runs [scan] and records it: the start time and no error when it
  /// succeeds, the error's kind when it fails (then rethrows).
  Future<T> record<T>(Future<T> Function() scan) async {
    final started = DateTime.now();
    try {
      final result = await scan();
      await setLastScanAt(started);
      await setLastError(null);
      return result;
    } on Exception catch (e) {
      await setLastError(e is ImmichApiException ? e.kind.name : 'other');
      rethrow;
    }
  }
}
