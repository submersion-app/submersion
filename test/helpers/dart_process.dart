import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// A Dart script in a process of its own, for what only a second process can
/// show: on macOS and Linux a file lock never holds off the process that has
/// it.
class DartProcess {
  DartProcess._(this._process)
    : _lines = StreamIterator(
        _process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );

  /// Runs [source] with [arguments]; the script is written to [folder].
  static Future<DartProcess> start(
    Directory folder,
    String source,
    List<String> arguments,
  ) async {
    final script = File(p.join(folder.path, 'other_process.dart'));
    await script.writeAsString(source);
    final process = await Process.start(_dart(), [script.path, ...arguments]);
    unawaited(process.stderr.forEach(stderr.add));
    return DartProcess._(process);
  }

  final Process _process;
  final StreamIterator<String> _lines;

  /// The next line the script prints, or null when it ended without one.
  Future<String?> nextLine() async =>
      await _lines.moveNext() ? _lines.current : null;

  /// Ends the process and waits until it is gone, with all it held.
  Future<void> stop() async {
    _process.kill();
    await _process.exitCode;
  }

  /// The SDK's `dart`: under FLUTTER_ROOT when it is set, otherwise found by
  /// walking up from the test binary.
  static String _dart() {
    String under(String root) => p.join(
      root,
      'bin',
      'cache',
      'dart-sdk',
      'bin',
      Platform.isWindows ? 'dart.exe' : 'dart',
    );
    final root = Platform.environment['FLUTTER_ROOT'];
    if (root != null) return under(root);
    var dir = p.dirname(Platform.resolvedExecutable);
    while (p.dirname(dir) != dir) {
      if (File(under(dir)).existsSync()) return under(dir);
      dir = p.dirname(dir);
    }
    throw StateError('No Flutter SDK above ${Platform.resolvedExecutable}');
  }
}
