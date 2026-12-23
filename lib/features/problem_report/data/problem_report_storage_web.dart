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

  /// Replaces the stored text.
  Future<void> write(String text) async {
    await (await SharedPreferences.getInstance()).setString(
      problemReportPrefKey,
      text,
    );
  }

  /// Moves unreadable text out of the way without deleting it.
  Future<void> setAside() async {
    final prefs = await SharedPreferences.getInstance();
    final text = prefs.getString(problemReportPrefKey);
    if (text != null) await prefs.setString(problemReportDamagedPrefKey, text);
    await prefs.remove(problemReportPrefKey);
  }
}
