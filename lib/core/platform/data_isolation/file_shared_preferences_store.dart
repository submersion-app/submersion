import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

/// A shared-preferences store kept in one JSON file of the caller's choice.
///
/// The platform stores cannot be pointed at another folder:
/// `shared_preferences_windows` and `_linux` resolve their file through
/// their own path provider, not `PathProviderPlatform.instance`, and macOS
/// and iOS use the app's `NSUserDefaults` domain. A data-isolated run
/// installs this store instead, so its settings live next to its data.
///
/// Holds every key in memory and rewrites the file on each change, through
/// a temporary file and a rename so a crash mid-write leaves the last good
/// copy. The value types are the ones `SharedPreferences` writes: bool, int,
/// double, String and List of String; JSON keeps int and double apart.
class FileSharedPreferencesStore extends SharedPreferencesStorePlatform {
  FileSharedPreferencesStore._(this._file, this._data);

  /// Opens [path], reading what it holds. A missing or unreadable file
  /// starts empty: a dev run must never fail to start over its settings.
  static Future<FileSharedPreferencesStore> open(String path) async {
    final file = File(path);
    return FileSharedPreferencesStore._(file, await _read(file));
  }

  static const String _defaultPrefix = 'flutter.';

  final File _file;
  final Map<String, Object> _data;

  @override
  Future<bool> remove(String key) async {
    if (_data.remove(key) == null) return true;
    return _write();
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    _data[key] = value is List ? List<String>.from(value) : value;
    return _write();
  }

  @override
  Future<bool> clear() => clearWithParameters(
    ClearParameters(filter: PreferencesFilter(prefix: _defaultPrefix)),
  );

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) async {
    final filter = parameters.filter;
    _data.removeWhere((key, _) => _matches(filter, key));
    return _write();
  }

  @override
  Future<Map<String, Object>> getAll() => getAllWithParameters(
    GetAllParameters(filter: PreferencesFilter(prefix: _defaultPrefix)),
  );

  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) async {
    final filter = parameters.filter;
    return {
      for (final entry in _data.entries)
        if (_matches(filter, entry.key)) entry.key: entry.value,
    };
  }

  static bool _matches(PreferencesFilter filter, String key) =>
      key.startsWith(filter.prefix) &&
      (filter.allowList == null || filter.allowList!.contains(key));

  Future<bool> _write() async {
    try {
      await _file.parent.create(recursive: true);
      final temp = File('${_file.path}.tmp');
      await temp.writeAsString(jsonEncode(_data), flush: true);
      await temp.rename(_file.path);
      return true;
    } on FileSystemException {
      return false;
    }
  }

  static Future<Map<String, Object>> _read(File file) async {
    try {
      if (!await file.exists()) return <String, Object>{};
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return <String, Object>{};
      return {
        for (final entry in decoded.entries)
          if (_restore(entry.value) case final Object value) entry.key: value,
      };
    } on FormatException {
      return <String, Object>{};
    } on FileSystemException {
      return <String, Object>{};
    }
  }

  static Object? _restore(Object? value) => switch (value) {
    final List<dynamic> list => list.whereType<String>().toList(),
    bool() || int() || double() || String() => value,
    _ => null,
  };
}
