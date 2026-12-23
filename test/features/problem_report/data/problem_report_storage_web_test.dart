import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:submersion/features/problem_report/data/problem_report_pref_keys.dart';
import 'package:submersion/features/problem_report/data/problem_report_storage_web.dart';

/// The browser's storage of problem reports, without a browser: the file has
/// no web-only import.
void main() {
  setUp(() {
    final before = SharedPreferencesAsyncPlatform.instance;
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = before);
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('sees what another tab has written since', () async {
    final here = ProblemReportStorage();
    final there = ProblemReportStorage();
    await here.write('first');
    expect(await there.read(), 'first');

    await there.write('second');

    expect(await here.read(), 'second');
  });

  test('keeps a copy of a text that could not be read', () async {
    final storage = ProblemReportStorage();
    await storage.write('damaged');

    await storage.write('new', keepStored: true);

    expect(await storage.read(), 'new');
    expect(
      await SharedPreferencesAsync().getString(
        'flutter.$problemReportDamagedPrefKey',
      ),
      'damaged',
    );
  });

  // "Forget this device" and the demo mode reach the keys through the plain
  // preferences, which know only names with this prefix.
  test('stores under a name that the plain preferences know', () async {
    await ProblemReportStorage().write('text');

    expect(await SharedPreferencesAsync().getKeys(), {
      'flutter.$problemReportPrefKey',
    });
  });
}
