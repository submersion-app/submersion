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

  /// A missing or broken file starts empty.
  static Future<FileSharedPreferencesStore> open(String path) async {
    final file = File(path);
    var data = <String, Object>{};
    try {
      final json = jsonDecode(await file.readAsString());
      if (json is Map<String, dynamic>) data = _restore(json);
    } on FileSystemException {
      // No file yet.
    } on FormatException {
      // Broken file: start over.
    }
    return FileSharedPreferencesStore._(file, data);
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

  /// Writes a temporary file and renames it, so a crash keeps the last copy.
  Future<bool> _save() async {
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
