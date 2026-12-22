import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// Moves all app-owned data of a debug or profile run under one folder.
/// Read from the environment first, then from `--dart-define`. A release
/// build ignores it, so nothing outside a shipped app can move its data.
const kDataDirVariable = 'SUBMERSION_DATA_DIR';

/// Lets a debug or profile desktop build use the release app's data again.
const kLiveDataVariable = 'SUBMERSION_LIVE_DATA';

/// Copies the release app's library into an isolated folder that has none
/// yet: `1` finds it, a path names the database file to copy.
const kSeedFromLiveVariable = 'SUBMERSION_SEED_FROM_LIVE';

const String dataDirDefine = String.fromEnvironment(kDataDirVariable);
const String liveDataDefine = String.fromEnvironment(kLiveDataVariable);
const String seedFromLiveDefine = String.fromEnvironment(kSeedFromLiveVariable);

/// Set by macOS in a sandboxed app, to the name of its container.
const kSandboxContainerVariable = 'APP_SANDBOX_CONTAINER_ID';

/// Start of every secure-storage key of an isolated run; see
/// [DataIsolation.secureKeyPrefix].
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

  /// Prefix for this folder's secure-storage keys. The keychain and the
  /// Secret Service are one store per user, so the folder is part of the key:
  /// signing out in one worktree must not revoke another's credentials.
  late final String secureKeyPrefix = secureKeyPrefixFor(root);
}

/// The [DataIsolation.secureKeyPrefix] of [root], the same for every
/// spelling of one folder: Windows ignores case, so `c:\dev` and `C:\dev`
/// must find the same keys.
String secureKeyPrefixFor(String root, {p.Context? paths}) {
  final folder = (paths ?? p.context).canonicalize(root);
  final hash = sha256.convert(utf8.encode(folder)).toString();
  return '$kIsolatedSecureKeyPrefix${hash.substring(0, 16)}.';
}

/// What `installDataIsolation` set up, and the lines to log about it once
/// file logging is attached.
class DataIsolationReport {
  const DataIsolationReport(this.isolation, [this.notes = const []]);

  final DataIsolation isolation;
  final List<String> notes;
}

/// Returns the folder this run uses, or null for the normal locations.
///
/// A release build always uses the normal locations. Otherwise the order is
/// [kDataDirVariable] from [environment], then [define], then
/// [devDefaultRoot] for a desktop build that did not set [kLiveDataVariable].
/// [devDefaultRoot] asks the platform, so it is only called when it is needed:
/// a folder that was named works even where that lookup fails.
Future<DataIsolation?> resolveDataIsolation({
  required Map<String, String> environment,
  String define = '',
  String liveDataDefine = '',
  required bool releaseMode,
  required bool desktop,
  required Future<String?> Function() devDefaultRoot,
}) async {
  if (releaseMode) return null;

  final explicit = firstSetting(environment[kDataDirVariable], define);
  if (explicit.isNotEmpty) {
    return DataIsolation(expandHome(explicit, environment));
  }

  if (!desktop) return null;
  if (isOn(firstSetting(environment[kLiveDataVariable], liveDataDefine))) {
    return null;
  }
  // A dev desktop build that asked for nothing must never fall through to
  // the release app's data because its own folder could not be found.
  String? root;
  Object? cause;
  try {
    root = await devDefaultRoot();
  } catch (e) {
    cause = e;
  }
  if (root == null) {
    throw DataIsolationException(
      'Could not find the release data folder to place the dev folder next '
      'to${cause == null ? '' : ' ($cause)'}. Set $kDataDirVariable to a '
      'folder, or $kLiveDataVariable=1 to use the release data.',
    );
  }
  return DataIsolation(root);
}

/// True when a release build was given [kDataDirVariable], which it ignores,
/// so the run can say why it opened the real library.
bool releaseIgnoresDataDir({
  required Map<String, String> environment,
  String define = '',
  required bool releaseMode,
}) =>
    releaseMode &&
    firstSetting(environment[kDataDirVariable], define).isNotEmpty;

/// The dev build default: a `-dev` sibling of the release support folder,
/// so nothing that touches the release folder reaches it.
String devDefaultDataRoot(String releaseSupportPath) =>
    '${p.normalize(releaseSupportPath)}-dev';

/// The first of [first] and [second] that is set, trimmed, or empty.
String firstSetting(String? first, [String? second]) => [
  first,
  second,
].map((v) => v?.trim() ?? '').firstWhere((v) => v.isNotEmpty, orElse: () => '');

const _onValues = {'1', 'true', 'yes', 'on'};
const _offValues = {'', '0', 'false', 'no', 'off'};

/// True only for `1`, `true`, `yes` or `on`, in any case. Anything else is
/// off, so a mistyped value keeps a dev build on its own data.
bool isOn(String value) => _onValues.contains(value.trim().toLowerCase());

/// True for blank, `0`, `false`, `no` or `off`: a switch that also takes a
/// path ([kSeedFromLiveVariable]) is off only for these.
bool isOff(String value) => _offValues.contains(value.trim().toLowerCase());

/// [path] with a leading `~` replaced by the home folder from [environment]
/// (`HOME`, or `USERPROFILE` on Windows). A shell expands `~` in a variable
/// it sets, but not inside a `--dart-define`, which would otherwise make a
/// folder literally named `~`.
String expandHome(String path, Map<String, String> environment) {
  final home = _homeFolder(environment);
  if (home == null || !path.startsWith('~')) return path;
  if (path == '~') return home;
  final rest = path.substring(1);
  if (!rest.startsWith('/') && !rest.startsWith(r'\')) return path;
  return p.join(home, rest.substring(1));
}

/// The user's home folder. In a sandboxed macOS app `HOME` is the app's
/// container inside it, which is not what `~` means to whoever typed it.
String? _homeFolder(Map<String, String> environment) {
  final home = environment['HOME'] ?? environment['USERPROFILE'];
  final container = environment[kSandboxContainerVariable];
  if (home == null || container == null) return home;
  final inHome = p.posix.join('/Library', 'Containers', container, 'Data');
  return home.endsWith(inHome)
      ? home.substring(0, home.length - inHome.length)
      : home;
}

DataIsolation? _active;

/// The isolation `installDataIsolation` set up for this process, or null.
///
/// A process fact like the host platform: set once, before anything reads
/// storage, by the first line of every entry point. Storage classes do not
/// read it; the redirected plugins carry the isolation instead. Code that
/// opens a library the diver chose asks `releaseLibraryRefusal`.
DataIsolation? get activeDataIsolation => _active;

/// Set once at startup; a test that calls it restores the old value.
void setActiveDataIsolation(DataIsolation? isolation) => _active = isolation;

/// A dev build could not set up its own data folder, so it stops rather than
/// run on the release app's data.
class DataIsolationException implements Exception {
  const DataIsolationException(this.message);

  final String message;

  @override
  String toString() => 'DataIsolationException: $message';
}
