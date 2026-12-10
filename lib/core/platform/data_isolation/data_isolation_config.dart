import 'package:path/path.dart' as p;

/// Environment variable (or `--dart-define`) that puts every app-owned
/// location of this run under one folder: app support, documents, temp,
/// cache, logs, backups, shared preferences and the secure-storage keys.
const kDataDirVariable = 'SUBMERSION_DATA_DIR';

/// Environment variable (or `--dart-define`) that lets a debug or profile
/// build use the release app's live data again, as it did before data
/// isolation existed. Any value but empty, `0` or `false` turns it on.
const kLiveDataVariable = 'SUBMERSION_LIVE_DATA';

/// The `--dart-define` values, read at compile time. Empty when not given.
const String dataDirDefine = String.fromEnvironment(kDataDirVariable);
const String liveDataDefine = String.fromEnvironment(kLiveDataVariable);

/// Why this run keeps its data apart from the release app.
enum DataIsolationSource {
  /// `SUBMERSION_DATA_DIR` was set in the process environment.
  environment,

  /// `SUBMERSION_DATA_DIR` was compiled in with `--dart-define`.
  define,

  /// A debug or profile desktop build with no override: it gets its own dev
  /// folder so it can never touch the release app's data by accident.
  devBuildDefault,
}

/// Where this run keeps its data, when it keeps it apart from the release
/// app. Every path is derived from [root], so two runs with the same root
/// share everything and two runs with different roots share nothing.
class DataIsolation {
  DataIsolation({required String root, required this.source})
    : root = p.normalize(p.absolute(root));

  final String root;
  final DataIsolationSource source;

  /// Stands in for `getApplicationSupportDirectory()`.
  String get supportPath => p.join(root, 'support');

  /// Stands in for `getApplicationDocumentsDirectory()`.
  String get documentsPath => p.join(root, 'documents');

  /// Stands in for `getTemporaryDirectory()`.
  String get tempPath => p.join(root, 'temp');

  /// Stands in for `getApplicationCacheDirectory()`.
  String get cachePath => p.join(root, 'cache');

  /// Stands in for `getLibraryDirectory()` (Apple platforms).
  String get libraryPath => p.join(root, 'library');

  /// The file that holds this run's shared preferences.
  String get sharedPreferencesPath => p.join(root, 'shared_preferences.json');

  /// Put before every secure-storage key. The OS keychain (macOS, iOS) and
  /// the Secret Service (Linux) are one store per user, not per folder, so a
  /// key prefix is the only way to keep this run's credentials apart from the
  /// release app's. It names the root, so two isolated roots stay apart too.
  String get secureKeyPrefix => 'submersion-data-dir.${_fnv1a(root)}.';

  @override
  String toString() => 'DataIsolation($root, ${source.name})';
}

/// Decides whether this run keeps its data apart and where.
///
/// In order: an explicit [environment] value of [kDataDirVariable], then
/// [define] (the `--dart-define`), then, for a non-release desktop build
/// that did not opt back in to live data, [devDefaultRoot]. Returns null when
/// the run uses the normal locations: every release build without an
/// override, every mobile build without an override, and every dev build
/// that set [kLiveDataVariable].
DataIsolation? resolveDataIsolation({
  required Map<String, String> environment,
  required String define,
  required String liveDataDefine,
  required bool releaseMode,
  required bool desktop,
  required String? devDefaultRoot,
}) {
  final fromEnvironment = environment[kDataDirVariable]?.trim() ?? '';
  if (fromEnvironment.isNotEmpty) {
    return DataIsolation(
      root: fromEnvironment,
      source: DataIsolationSource.environment,
    );
  }
  final fromDefine = define.trim();
  if (fromDefine.isNotEmpty) {
    return DataIsolation(root: fromDefine, source: DataIsolationSource.define);
  }
  if (releaseMode || !desktop || devDefaultRoot == null) return null;
  final liveData =
      _isOn(environment[kLiveDataVariable]) || _isOn(liveDataDefine);
  if (liveData) return null;
  return DataIsolation(
    root: devDefaultRoot,
    source: DataIsolationSource.devBuildDefault,
  );
}

/// The folder a dev build uses when nothing else is set: a sibling of the
/// release app's support folder with `-dev` on its name, for example
/// `%APPDATA%\Submersion\submersion-dev` next to
/// `%APPDATA%\Submersion\submersion`. A sibling, not a child, so nothing that
/// reads, migrates or clears the release folder ever reaches it.
String devDefaultDataRoot(String releaseSupportPath) {
  final normalized = p.normalize(releaseSupportPath);
  return p.join(p.dirname(normalized), '${p.basename(normalized)}-dev');
}

DataIsolation? _active;

/// The isolation this process installed at startup, or null when it uses
/// the normal locations. Set once by `installDataIsolation()` before any
/// storage is touched; read by the code that cannot see a directory, such
/// as the secure-storage key prefix and the agent-access default port.
DataIsolation? get activeDataIsolation => _active;

/// Records the isolation this process runs with. Startup calls it once;
/// a test that calls it puts the previous value back.
void setActiveDataIsolation(DataIsolation? isolation) => _active = isolation;

bool _isOn(String? value) {
  final v = value?.trim().toLowerCase() ?? '';
  return v.isNotEmpty && v != '0' && v != 'false';
}

/// 32-bit FNV-1a as eight hex digits: short, stable across runs and
/// platforms, and enough to tell a handful of dev folders apart.
String _fnv1a(String input) {
  var hash = 0x811c9dc5;
  for (final unit in input.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}
