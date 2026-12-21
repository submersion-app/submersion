import 'dart:io';

import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
import 'package:submersion/features/agent_access/data/agent_access_preferences.dart';
import 'package:submersion/features/agent_access/domain/agent_access_settings.dart';

/// How many ports above the release app's default an isolated run's agent
/// port is spread over.
const kIsolatedAgentPortSpan = 1000;

/// The agent ports an isolated folder tries, in order, before it seeds one.
///
/// The first is fixed by [root], so a folder keeps its port from run to run
/// and two folders (two worktrees, say) rarely start on the same one; the
/// rest are its neighbours, for when that port is taken. None is the release
/// app's default.
List<int> isolatedAgentPortCandidates(String root, {int count = 20}) {
  final offset = _stableHash(root) % kIsolatedAgentPortSpan;
  return [
    for (var i = 0; i < count; i++)
      kAgentAccessDefaultPort + 1 + (offset + i) % kIsolatedAgentPortSpan,
  ];
}

/// A polynomial hash of the UTF-16 code units, kept below 2^31 so it is
/// exact on every platform and stable across runs and Dart versions, which
/// `String.hashCode` is not promised to be.
int _stableHash(String value) {
  var hash = 0;
  for (final unit in value.codeUnits) {
    hash = (hash * 31 + unit) % 1000003;
  }
  return hash;
}

/// Gives a new isolated folder its own agent port in [prefs], so it does not
/// collide with the release app or another folder, and returns it for the
/// log. A port already stored, by this step or by the diver in Settings, is
/// kept. When every candidate is taken the first is stored anyway: the
/// status card then says the port is in use, as it would for any other.
///
/// Throws [DataIsolationException] when the port cannot be saved: settings
/// that vanish on restart are not an isolated folder.
Future<String> seedAgentPort(
  SharedPreferencesStorePlatform prefs,
  String root, {
  Future<bool> Function(int port) isFree = loopbackPortIsFree,
}) async {
  const key = 'flutter.${AgentAccessPreferences.portKey}';
  final stored = await prefs.getAllWithParameters(
    GetAllParameters(filter: PreferencesFilter(prefix: key)),
  );
  if (stored[key] case final int port) return 'Agent access port: $port';

  final candidates = isolatedAgentPortCandidates(root);
  var port = candidates.first;
  for (final candidate in candidates) {
    if (await isFree(candidate)) {
      port = candidate;
      break;
    }
  }
  if (!await prefs.setValue('Int', key, port)) {
    throw const DataIsolationException(
      "Could not save the isolated folder's preferences.",
    );
  }
  return 'Agent access port: $port (new for this folder)';
}

/// Whether nothing listens on [port] on the loopback address.
Future<bool> loopbackPortIsFree(int port) async {
  try {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
    await socket.close();
    return true;
  } on SocketException {
    return false;
  }
}
