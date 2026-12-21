import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

/// The in-memory store, saved to one JSON file after each change.
///
/// Needed because the platform stores cannot move: Windows and Linux resolve
/// their own file path, and macOS uses `NSUserDefaults`.
class FileSharedPreferencesStore extends InMemorySharedPreferencesStore {
  FileSharedPreferencesStore._(this._file, super.data) : super.withData();

  /// A missing file starts empty. A broken one is moved aside to
  /// `<path>.broken` and the store starts over; any other read error is
  /// thrown, so the run fails closed instead of overwriting the file.
  static Future<FileSharedPreferencesStore> open(String path) async {
    final file = File(path);
    final String text;
    try {
      text = await file.readAsString();
    } on PathNotFoundException {
      return FileSharedPreferencesStore._(file, const {});
    }
    try {
      final json = jsonDecode(text);
      if (json is Map<String, dynamic>) {
        return FileSharedPreferencesStore._(file, _restore(json));
      }
    } on FormatException {
      // Falls through to keep the broken copy below.
    }
    await file.rename('$path.broken');
    return FileSharedPreferencesStore._(file, const {});
  }

  final File _file;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      await super.setValue(valueType, key, value) && await _save();

  @override
  Future<bool> remove(String key) async =>
      await super.remove(key) && await _save();

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) async =>
      await super.clearWithParameters(parameters) && await _save();

  /// The last queued write; each waits for the one before it.
  Future<bool> _lastWrite = Future.value(true);

  /// Queues a write of the whole map. Writes never overlap, so two saves
  /// cannot share the temporary file or land out of order, and each writes
  /// the map as it is when its turn comes.
  Future<bool> _save() =>
      _lastWrite = _lastWrite.then((_) => _write(), onError: (_) => _write());

  /// Writes a temporary file and renames it, so a crash keeps the last copy.
  Future<bool> _write() async {
    final all = await getAllWithParameters(
      GetAllParameters(filter: PreferencesFilter(prefix: '')),
    );
    try {
      await _file.parent.create(recursive: true);
      final temp = File('${_file.path}.tmp');
      await temp.writeAsString(jsonEncode(all), flush: true);
      await temp.rename(_file.path);
      return true;
    } on FileSystemException {
      return false;
    } on JsonUnsupportedObjectError {
      // NaN or an infinite double: the platform stores keep them, JSON
      // cannot, so the change is reported as not saved.
      return false;
    }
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
