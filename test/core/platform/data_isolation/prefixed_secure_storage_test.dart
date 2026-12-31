import 'dart:io';

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/platform/data_isolation/prefixed_secure_storage.dart';

/// One store per user, like the keychain: the release app's keys and the
/// isolated run's keys live side by side in [values].
class _SharedStore extends FlutterSecureStoragePlatform {
  final values = <String, String>{};

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async => values[key] = value;

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async => values[key];

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) async => values.containsKey(key);

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async => values.remove(key);

  @override
  Future<Map<String, String>> readAll({
    required Map<String, String> options,
  }) async => Map.of(values);

  @override
  Future<void> deleteAll({required Map<String, String> options}) async =>
      values.clear();
}

void main() {
  group('secureKeyPrefixOf', () {
    late Directory temp;
    setUp(() => temp = Directory.systemTemp.createTempSync('key_prefix_'));
    tearDown(() => temp.deleteSync(recursive: true));

    test('is the same through a link, as the library and the preferences '
        'are', () async {
      final folder = Directory(p.join(temp.path, 'dev'))..createSync();
      final link = Link(p.join(temp.path, 'link'))..createSync(folder.path);
      final other = Directory(p.join(temp.path, 'other'))..createSync();

      final prefix = await secureKeyPrefixOf(folder.path);
      expect(await secureKeyPrefixOf(link.path), prefix);
      expect(await secureKeyPrefixOf(other.path), isNot(prefix));
    });

    test('is still there where a drive cannot say where a folder is', () async {
      final folder = p.join(temp.path, 'missing');
      expect(await secureKeyPrefixOf(folder), await secureKeyPrefixOf(folder));
    });
  });

  const options = <String, String>{};
  late _SharedStore shared;
  late PrefixedSecureStorage isolated;

  setUp(() {
    shared = _SharedStore()..values['sync_token'] = 'release';
    isolated = PrefixedSecureStorage(prefix: 'dev.', delegate: shared);
  });

  test('writes land under the prefix, beside the release key', () async {
    await isolated.write(key: 'sync_token', value: 'dev', options: options);
    expect(shared.values, {'sync_token': 'release', 'dev.sync_token': 'dev'});
  });

  test("the release app's key is out of reach", () async {
    expect(await isolated.read(key: 'sync_token', options: options), isNull);
    expect(
      await isolated.containsKey(key: 'sync_token', options: options),
      isFalse,
    );
    await isolated.delete(key: 'sync_token', options: options);
    expect(shared.values['sync_token'], 'release');
  });

  test('its own keys read back, exist and delete', () async {
    await isolated.write(key: 'a', value: '1', options: options);
    expect(await isolated.read(key: 'a', options: options), '1');
    expect(await isolated.containsKey(key: 'a', options: options), isTrue);
    await isolated.delete(key: 'a', options: options);
    expect(shared.values.containsKey('dev.a'), isFalse);
  });

  test('readAll shows only its own keys, without the prefix', () async {
    await isolated.write(key: 'a', value: '1', options: options);
    expect(await isolated.readAll(options: options), {'a': '1'});
  });

  test('deleteAll never wipes the release app\'s keys', () async {
    await isolated.write(key: 'a', value: '1', options: options);
    await isolated.write(key: 'b', value: '2', options: options);
    await isolated.deleteAll(options: options);
    expect(shared.values, {'sync_token': 'release'});
  });
}
