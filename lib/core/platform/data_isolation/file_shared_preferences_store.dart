import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

import 'package:submersion/core/platform/data_isolation/file_turn_io.dart';
import 'package:submersion/core/platform/host_platform.dart';

/// Preferences kept in one JSON file.
///
/// Needed because the platform stores cannot move: Windows and Linux resolve
/// their own file path, and macOS uses `NSUserDefaults`.
///
/// The file is the only truth. Every engine and process on the same folder
/// opens its own store, so each change waits for its turn ([inFileTurn]),
/// reads the file again, applies itself and replaces the file: a change made
/// elsewhere is kept, and nobody shares the temporary file.
class FileSharedPreferencesStore extends SharedPreferencesStorePlatform {
  FileSharedPreferencesStore._(this._file, this._windows);

  /// A missing file starts empty. A broken one is moved aside to
  /// `<path>.broken` and the store starts over; any other error, a folder
  /// that cannot be written included, is thrown, so the run fails closed.
  static Future<FileSharedPreferencesStore> open(
    String path, {
    @visibleForTesting bool? windows,
  }) async {
    final store = FileSharedPreferencesStore._(File(path), windows);
    await store._exclusive(store._read);
    return store;
  }

  /// How long to wait for another run on the same folder. Each step takes it
  /// milliseconds, so one that is slower is held up, by a debugger say, and
  /// waiting on would leave this run without a window.
  static const _turnLimit = Duration(seconds: 10);

  final File _file;
  final bool? _windows;

  /// Every step on a file goes through this; see [retryWhileBusy].
  Future<T> _retry<T>(Future<T> Function() step) =>
      retryWhileBusy(step, windows: _windows);

  @override
  Future<bool> setValue(String valueType, String key, Object value) =>
      _change((all) => all.setValue(valueType, key, value));

  @override
  Future<bool> remove(String key) => _change((all) => all.remove(key));

  @override
  Future<bool> clear() => _change((all) => all.clear());

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) =>
      _change((all) => all.clearWithParameters(parameters));

  @override
  Future<Map<String, Object>> getAll() async =>
      (await _exclusive(_read)).getAll();

  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) async => (await _exclusive(_read)).getAllWithParameters(parameters);

  /// Applies [change] to the values as they are on disk now.
  Future<bool> _change(
    Future<bool> Function(InMemorySharedPreferencesStore all) change,
  ) async {
    try {
      return await _exclusive(() async {
        final all = await _read();
        return await change(all) && await _write(all);
      });
    } on FileSystemException {
      return false;
    } on JsonUnsupportedObjectError {
      // NaN or an infinite double: the platform stores keep them, JSON
      // cannot, so the change is reported as not saved.
      return false;
    }
  }

  /// The last action queued on this store; each waits for the one before it.
  Future<void> _last = Future.value();

  /// Runs [action] with no other action on this file, in this store or in
  /// another engine or process.
  Future<T> _exclusive<T>(Future<T> Function() action) {
    final result = _last.then((_) async {
      await _file.parent.create(recursive: true);
      return inFileTurn('${_file.path}.lock', action, limit: _turnLimit);
    });
    _last = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<InMemorySharedPreferencesStore> _read() async {
    final Uint8List bytes;
    try {
      bytes = await _retry(_file.readAsBytes);
    } on PathNotFoundException {
      return InMemorySharedPreferencesStore.empty();
    }
    try {
      // Decoded here: a file in another encoding is a broken one, which
      // readAsString would report as one that cannot be read.
      final json = jsonDecode(utf8.decode(bytes));
      if (json is Map<String, dynamic>) {
        return InMemorySharedPreferencesStore.withData(_restore(json));
      }
    } on FormatException {
      // Falls through to keep the broken copy below.
    }
    await _retry(() => _file.rename('${_file.path}.broken'));
    return InMemorySharedPreferencesStore.empty();
  }

  /// Writes a temporary file and renames it, so a crash keeps the last copy.
  Future<bool> _write(InMemorySharedPreferencesStore store) async {
    final all = await store.getAllWithParameters(
      GetAllParameters(filter: PreferencesFilter(prefix: '')),
    );
    final text = jsonEncode(all);
    final temp = File('${_file.path}.tmp');
    await _retry(() => temp.writeAsString(text, flush: true));
    await _retry(() => temp.rename(_file.path));
    return true;
  }

  /// Keeps the types `SharedPreferences` writes; JSON keeps int and double apart.
  static Map<String, Object> _restore(Map<String, dynamic> json) => {
    for (final MapEntry(:key, :value) in json.entries)
      if (value is List)
        key: value.whereType<String>().toList()
      else if (value is bool || value is num || value is String)
        key: value as Object,
  };
}

/// Windows' "access denied", "sharing violation" and "lock violation": what
/// a file step meets while a virus scanner or indexer has the file open, or
/// while a deleted file is not quite gone.
const _windowsBusyErrors = {5, 32, 33};

/// Runs [step], again for up to [limit] while Windows reports the file busy.
/// Any other failure, and every failure elsewhere, is thrown at once.
Future<T> retryWhileBusy<T>(
  Future<T> Function() step, {
  bool? windows,
  Duration limit = const Duration(seconds: 1),
}) async {
  final waited = Stopwatch()..start();
  while (true) {
    try {
      return await step();
    } on FileSystemException catch (e) {
      final busy =
          (windows ?? HostPlatform.isWindows) &&
          _windowsBusyErrors.contains(e.osError?.errorCode);
      if (!busy || waited.elapsed >= limit) rethrow;
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}
