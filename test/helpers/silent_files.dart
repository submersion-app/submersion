import 'dart:async';
import 'dart:io';

/// Runs [body] with the paths [silent] picks on a network share that has
/// stopped answering: looking one up never completes. A synchronous call on
/// one throws, where a real share would hold the whole app.
T withSilentFiles<T>(bool Function(String path) silent, T Function() body) =>
    IOOverrides.runZoned(
      body,
      createFile: (path) =>
          silent(path) ? _SilentFile(path) : Zone.root.run(() => File(path)),
    );

class _SilentFile implements File {
  _SilentFile(this.path);

  @override
  final String path;

  @override
  Future<String> resolveSymbolicLinks() => Completer<String>().future;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('${invocation.memberName} on a silent share: $path');
}
