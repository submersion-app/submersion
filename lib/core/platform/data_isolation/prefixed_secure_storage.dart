import 'dart:io';

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';

/// The key prefix of the folder that [root] is, a link to it or another
/// spelling included: the library and the preferences in it are the same, so
/// the keys they need have to be too. [root] must exist.
Future<String> secureKeyPrefixOf(String root) async {
  String folder;
  try {
    folder = await Directory(root).resolveSymbolicLinks();
  } on FileSystemException {
    // Some virtual drives cannot say where they are, now or at any start.
    folder = root;
  }
  return secureKeyPrefixFor(folder);
}

/// Gives an isolated run its own keys in the shared keychain or Secret
/// Service, which are one store per user rather than per folder.
///
/// Installed as `FlutterSecureStoragePlatform.instance`, so every caller of
/// `FlutterSecureStorage` gets it without knowing. Keys without [prefix]
/// stay out of reach: [readAll] leaves them out and [deleteAll] removes only
/// prefixed keys, so an isolated run can never read or wipe the release
/// app's credentials.
class PrefixedSecureStorage extends FlutterSecureStoragePlatform {
  PrefixedSecureStorage({required this.prefix, required this.delegate});

  final String prefix;
  final FlutterSecureStoragePlatform delegate;

  String _key(String key) => '$prefix$key';

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) => delegate.write(key: _key(key), value: value, options: options);

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) => delegate.read(key: _key(key), options: options);

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) => delegate.containsKey(key: _key(key), options: options);

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) => delegate.delete(key: _key(key), options: options);

  @override
  Future<Map<String, String>> readAll({
    required Map<String, String> options,
  }) async {
    final all = await delegate.readAll(options: options);
    return {
      for (final MapEntry(:key, :value) in all.entries)
        if (key.startsWith(prefix)) key.substring(prefix.length): value,
    };
  }

  @override
  Future<void> deleteAll({required Map<String, String> options}) async {
    final all = await delegate.readAll(options: options);
    for (final key in all.keys.where((k) => k.startsWith(prefix))) {
      await delegate.delete(key: key, options: options);
    }
  }
}
