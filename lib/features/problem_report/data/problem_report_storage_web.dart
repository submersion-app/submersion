import 'package:shared_preferences/shared_preferences.dart';

/// One key in the browser's storage for this site.
class ProblemReportStorage {
  ProblemReportStorage({String? directory});

  static const _key = 'problem_report';
  static const _damagedKey = 'problem_report_damaged';

  /// The stored text, or null when nothing was stored.
  Future<String?> read() async =>
      (await SharedPreferences.getInstance()).getString(_key);

  /// Replaces the stored text.
  Future<void> write(String text) async {
    await (await SharedPreferences.getInstance()).setString(_key, text);
  }

  /// Moves unreadable text out of the way without deleting it.
  Future<void> setAside() async {
    final prefs = await SharedPreferences.getInstance();
    final text = prefs.getString(_key);
    if (text != null) await prefs.setString(_damagedKey, text);
    await prefs.remove(_key);
  }
}
