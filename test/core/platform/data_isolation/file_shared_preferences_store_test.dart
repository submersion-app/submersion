import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences_platform_interface/types.dart';

import 'package:submersion/core/platform/data_isolation/file_shared_preferences_store.dart';

void main() {
  late Directory sandbox;
  late String path;

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('data_isolation_prefs_');
    path = p.join(sandbox.path, 'nested', 'shared_preferences.json');
  });

  tearDown(() async {
    if (sandbox.existsSync()) await sandbox.delete(recursive: true);
  });

  test('a missing file starts empty', () async {
    final store = await FileSharedPreferencesStore.open(path);
    expect(await store.getAll(), isEmpty);
  });

  test('every value type survives a reopen with its type', () async {
    final store = await FileSharedPreferencesStore.open(path);
    await store.setValue('Bool', 'flutter.b', true);
    await store.setValue('Int', 'flutter.i', 42);
    await store.setValue('Double', 'flutter.d', 1.0);
    await store.setValue('String', 'flutter.s', 'text');
    await store.setValue('StringList', 'flutter.l', <String>['a', 'b']);

    final reopened = await FileSharedPreferencesStore.open(path);
    final all = await reopened.getAll();
    expect(all, {
      'flutter.b': true,
      'flutter.i': 42,
      'flutter.d': 1.0,
      'flutter.s': 'text',
      'flutter.l': ['a', 'b'],
    });
    expect(all['flutter.i'], isA<int>());
    expect(all['flutter.d'], isA<double>());
    expect(all['flutter.l'], isA<List<String>>());
  });

  test('remove and clear reach the file', () async {
    final store = await FileSharedPreferencesStore.open(path);
    await store.setValue('String', 'flutter.keep', 'k');
    await store.setValue('String', 'flutter.drop', 'd');
    await store.setValue('String', 'other.key', 'o');

    await store.remove('flutter.drop');
    expect(
      (await FileSharedPreferencesStore.open(path)).getAll(),
      completion({'flutter.keep': 'k'}),
    );

    await store.clear();
    final reopened = await FileSharedPreferencesStore.open(path);
    expect(await reopened.getAll(), isEmpty);
    expect(
      await reopened.getAllWithParameters(
        GetAllParameters(filter: PreferencesFilter(prefix: '')),
      ),
      {'other.key': 'o'},
    );
  });

  test('the allow list limits reads and clears', () async {
    final store = await FileSharedPreferencesStore.open(path);
    await store.setValue('Int', 'flutter.a', 1);
    await store.setValue('Int', 'flutter.b', 2);

    expect(
      await store.getAllWithParameters(
        GetAllParameters(
          filter: PreferencesFilter(
            prefix: 'flutter.',
            allowList: const {'flutter.a'},
          ),
        ),
      ),
      {'flutter.a': 1},
    );

    await store.clearWithParameters(
      ClearParameters(
        filter: PreferencesFilter(
          prefix: 'flutter.',
          allowList: const {'flutter.a'},
        ),
      ),
    );
    expect(await store.getAll(), {'flutter.b': 2});
  });

  test('an unreadable file starts empty instead of failing', () async {
    await File(path).create(recursive: true);
    await File(path).writeAsString('{not json');
    final store = await FileSharedPreferencesStore.open(path);
    expect(await store.getAll(), isEmpty);

    await store.setValue('String', 'flutter.s', 'fresh');
    expect(jsonDecode(await File(path).readAsString()), {'flutter.s': 'fresh'});
  });

  test('a write that cannot reach the disk reports false', () async {
    final blocker = File(p.join(sandbox.path, 'blocker'));
    await blocker.writeAsString('a file, not a folder');
    final store = await FileSharedPreferencesStore.open(
      p.join(blocker.path, 'shared_preferences.json'),
    );
    expect(await store.setValue('String', 'flutter.s', 'v'), isFalse);
  });

  test('values of a type it does not write are skipped on read', () async {
    await File(path).create(recursive: true);
    await File(path).writeAsString(
      jsonEncode({
        'flutter.ok': 'yes',
        'flutter.map': {'a': 1},
        'flutter.null': null,
        'flutter.mixed': ['a', 1],
      }),
    );
    final store = await FileSharedPreferencesStore.open(path);
    expect(await store.getAll(), {
      'flutter.ok': 'yes',
      'flutter.mixed': ['a'],
    });
  });
}
