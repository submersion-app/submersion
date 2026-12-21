import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every entry point installs data isolation before it touches storage.
///
/// The entry points never run under test, so this reads their source. The
/// order matters: `SharedPreferences.getInstance()` caches the store it
/// finds, so a call ahead of the install would keep the release app's
/// preferences for the whole run (docs/developer/isolated-dev-data.md).
void main() {
  int indexIn(String body, String needle) {
    final index = body.indexOf(needle);
    expect(index, isNonNegative, reason: 'missing: $needle');
    return index;
  }

  test('main installs isolation before the pop-out and the bootstrap', () {
    final source = File('lib/main.dart').readAsStringSync();
    final body = source.substring(indexIn(source, 'void main()'));
    final install = indexIn(body, 'await installDataIsolation()');
    expect(install, lessThan(indexIn(body, 'readPopOutLaunch(')));
    expect(install, lessThan(indexIn(body, 'bootstrapApp(')));
  });

  test('the background dispatcher installs isolation before its prefs', () {
    final source = File(
      'lib/core/services/background_service.dart',
    ).readAsStringSync();
    final body = source.substring(indexIn(source, 'void callbackDispatcher()'));
    expect(
      indexIn(body, 'await installDataIsolation()'),
      lessThan(indexIn(body, 'SharedPreferences.getInstance()')),
    );
  });
}
