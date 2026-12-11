import 'package:path/path.dart' as p;

/// Moves all app-owned data of this run under one folder.
/// Read from the environment first, then from `--dart-define`.
const kDataDirVariable = 'SUBMERSION_DATA_DIR';

/// Lets a debug or profile desktop build use the release app's data again.
const kLiveDataVariable = 'SUBMERSION_LIVE_DATA';

const String dataDirDefine = String.fromEnvironment(kDataDirVariable);
const String liveDataDefine = String.fromEnvironment(kLiveDataVariable);

/// Prefix for every secure-storage key of an isolated run. The keychain and
/// the Secret Service are one store per user, so a folder alone is not enough.
const kIsolatedSecureKeyPrefix = 'submersion-dev.';

/// The folder an isolated run keeps all its data in.
class DataIsolation {
  DataIsolation(String root) : root = p.normalize(p.absolute(root));

  final String root;

  String get supportPath => p.join(root, 'support');
  String get documentsPath => p.join(root, 'documents');
  String get tempPath => p.join(root, 'temp');
  String get cachePath => p.join(root, 'cache');
  String get libraryPath => p.join(root, 'library');
  String get sharedPreferencesPath => p.join(root, 'shared_preferences.json');
}

/// Returns the folder this run uses, or null for the normal locations.
///
/// Order: [kDataDirVariable] from [environment], then [define], then
/// [devDefaultRoot] for a non-release desktop build that did not set
/// [kLiveDataVariable].
DataIsolation? resolveDataIsolation({
  required Map<String, String> environment,
  String define = '',
  String liveDataDefine = '',
  required bool releaseMode,
  required bool desktop,
  required String? devDefaultRoot,
}) {
  final explicit = [environment[kDataDirVariable], define]
      .map((v) => v?.trim() ?? '')
      .firstWhere((v) => v.isNotEmpty, orElse: () => '');
  if (explicit.isNotEmpty) return DataIsolation(explicit);

  final liveData =
      _isOn(environment[kLiveDataVariable]) || _isOn(liveDataDefine);
  if (releaseMode || !desktop || liveData || devDefaultRoot == null) {
    return null;
  }
  return DataIsolation(devDefaultRoot);
}

/// The dev build default: a `-dev` sibling of the release support folder,
/// so nothing that touches the release folder reaches it.
String devDefaultDataRoot(String releaseSupportPath) =>
    '${p.normalize(releaseSupportPath)}-dev';

DataIsolation? _active;

/// The isolation installed at startup, or null.
DataIsolation? get activeDataIsolation => _active;

/// Set once at startup; a test that calls it restores the old value.
void setActiveDataIsolation(DataIsolation? isolation) => _active = isolation;

bool _isOn(String? value) {
  final v = value?.trim().toLowerCase() ?? '';
  return v.isNotEmpty && v != '0' && v != 'false';
}
