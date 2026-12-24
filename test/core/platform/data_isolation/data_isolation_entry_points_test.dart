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

  test('a pop-out whose setup fails is shown, not left hidden', () {
    final source = File('lib/main.dart').readAsStringSync();
    final body = source.substring(
      indexIn(source, 'on DataIsolationException catch'),
    );
    expect(
      indexIn(body, 'showFailedPopOut()'),
      lessThan(indexIn(body, 'bootstrapApp(')),
    );
  });

  test('only the main window clears old temporary files', () {
    // installDataIsolation runs in every engine, pop-out windows included,
    // while the app they belong to uses the folder.
    final install = File(
      'lib/core/platform/data_isolation/data_isolation_install_io.dart',
    ).readAsStringSync();
    expect(install, isNot(contains('pruneStaleTemp(')));
    final bootstrap = File(
      'lib/core/bootstrap/app_bootstrap_io.dart',
    ).readAsStringSync();
    indexIn(bootstrap, 'pruneStaleTemp(');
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

  test('the voice action entry point installs isolation before its prefs', () {
    final source = File(
      'lib/features/voice_actions/voice_entry_point.dart',
    ).readAsStringSync();
    final body = source.substring(indexIn(source, 'voiceActionMain('));
    indexIn(body, 'isolate = installDataIsolation,');
    indexIn(body, 'await answerVoiceArgument(args.firstOrNull);');
    expect(
      indexIn(body, 'await isolate()'),
      lessThan(indexIn(body, 'SharedPreferences.getInstance()')),
    );
  });

  test('the native bootstrap keeps the voice action entry point', () {
    // Nothing in Dart calls it, so without the export a release build has no
    // such function for Swift and Kotlin to start.
    final bootstrap = File(
      'lib/core/bootstrap/app_bootstrap_io.dart',
    ).readAsStringSync();
    indexIn(
      bootstrap,
      "export 'package:submersion/features/voice_actions/voice_entry_point.dart'",
    );
  });
}
