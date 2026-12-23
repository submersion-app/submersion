import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'package:submersion/core/platform/data_isolation/release_preferences_io.dart';

void main() {
  late Directory temp;
  late File file;
  // What the plugin remembers from its first read.
  final store = InMemorySharedPreferencesStore.withData({'flutter.a': 'old'});

  setUp(() {
    temp = Directory.systemTemp.createTempSync('release_prefs_');
    file = File(p.join(temp.path, 'shared_preferences.json'));
  });
  tearDown(() => temp.deleteSync(recursive: true));

  Future<Map<String, Object>> read() =>
      readReleasePreferences(store: store, file: file.path);

  test('come from the file as it is now, not from the plugin', () async {
    for (final value in ['one', 'two']) {
      file.writeAsStringSync(jsonEncode({'flutter.a': value}));
      expect(await read(), {'flutter.a': value});
    }
  });

  test('are empty where the release app has none', () async {
    expect(await read(), isEmpty);
    file.writeAsStringSync('');
    expect(await read(), isEmpty);
  });

  test('that are half-written throw, as they say nothing', () async {
    file.writeAsStringSync('{"flutter.a": "o');
    await expectLater(read(), throwsFormatException);
  });

  test('come from the plugin where they are in no file', () async {
    expect(await readReleasePreferences(store: store, file: null), {
      'flutter.a': 'old',
    });
  });
}
