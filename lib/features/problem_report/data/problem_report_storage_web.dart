import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/problem_report/data/problem_report_pref_keys.dart';

/// One key in the browser's storage for this site.
///
/// Read past the cache of [SharedPreferences], which does not see what another
/// tab writes. The prefix is the one that cache gives its keys, so clearing the
/// preferences clears this too.
class ProblemReportStorage {
  ProblemReportStorage({
    String? directory,
    Future<void> Function(String folder)? keepOutOfBackup,
  });

  static const _key = 'flutter.$problemReportPrefKey';
  static const _damagedKey = 'flutter.$problemReportDamagedPrefKey';

  final _prefs = SharedPreferencesAsync();

  /// The stored text, or null when nothing was stored.
  Future<String?> read() => _prefs.getString(_key);

  /// Replaces the stored text. [keepStored] copies the old text aside first.
  Future<void> write(String text, {bool keepStored = false}) async {
    final stored = keepStored ? await _prefs.getString(_key) : null;
    if (stored != null) await _prefs.setString(_damagedKey, stored);
    await _prefs.setString(_key, text);
  }
}
