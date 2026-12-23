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

/// Runs [body] where the file at [path] can be opened but never locked, as in
/// a folder on a share without file locks.
T withoutFileLocks<T>(String path, T Function() body) => IOOverrides.runZoned(
  body,
  createFile: (name) {
    final file = Zone.root.run(() => File(name));
    return name == path ? _LocklessFile(file) : file;
  },
);

class _LocklessFile implements File {
  _LocklessFile(this._file);

  final File _file;

  @override
  Directory get parent => _file.parent;

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) async =>
      _LocklessHandle(await _file.open(mode: mode));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('${invocation.memberName} on ${_file.path}');
}

class _LocklessHandle implements RandomAccessFile {
  _LocklessHandle(this._handle);

  final RandomAccessFile _handle;

  @override
  Future<RandomAccessFile> lock([
    FileLock mode = FileLock.exclusive,
    int start = 0,
    int end = -1,
  ]) async => throw FileSystemException(
    'lock failed',
    _handle.path,
    const OSError('No locks available', 77),
  );

  @override
  Future<void> close() => _handle.close();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('${invocation.memberName} on ${_handle.path}');
}

class _SilentFile implements File {
  _SilentFile(this.path);

  @override
  final String path;

  @override
  Future<String> resolveSymbolicLinks() => Completer<String>().future;

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) =>
      Completer<RandomAccessFile>().future;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('${invocation.memberName} on a silent share: $path');
}
