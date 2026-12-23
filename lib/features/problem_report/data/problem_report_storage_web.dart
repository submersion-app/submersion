import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/problem_report/data/problem_report_pref_keys.dart';

/// One key in the browser's storage for this site.
class ProblemReportStorage {
  ProblemReportStorage({
    String? directory,
    Future<void> Function(String folder)? keepOutOfBackup,
  });

  /// The stored text, or null when nothing was stored.
  Future<String?> read() async =>
      (await SharedPreferences.getInstance()).getString(problemReportPrefKey);

  /// Replaces the stored text. [keepStored] copies the old text aside first.
  Future<void> write(String text, {bool keepStored = false}) async {
    final prefs = await SharedPreferences.getInstance();
    final stored = keepStored ? prefs.getString(problemReportPrefKey) : null;
    if (stored != null) {
      await prefs.setString(problemReportDamagedPrefKey, stored);
    }
    await prefs.setString(problemReportPrefKey, text);
  }
}
