import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
import 'package:submersion/core/platform/file_lock_io.dart';

/// The file a dev run locks while it copies a library into [isolation]'s
/// folder.
String seedLockPath(DataIsolation isolation) =>
    p.join(isolation.root, 'seed.lock');

/// Runs [copy] while no other dev run copies into [isolation]'s folder, or
/// throws after [wait].
///
/// The operating system holds the lock for the process and drops it when that
/// ends, a crash included. The file stays: removing it could take the lock
/// from a run that is just opening it. A folder whose file system has no
/// locks is copied into without one.
Future<T> oneCopyAtATime<T>(
  DataIsolation isolation,
  Duration wait,
  Future<T> Function() copy,
) async {
  final file = File(seedLockPath(isolation));
  await file.parent.create(recursive: true);
  final handle = await file.open(mode: FileMode.append);
  try {
    final waited = Stopwatch()..start();
    while (await tryFileLock(handle) == FileLockAnswer.heldElsewhere) {
      if (waited.elapsed >= wait) {
        throw DataIsolationException(
          'Another dev run is copying a library into ${isolation.root}. '
          'Start this one again when that is done.',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return await copy();
  } finally {
    await handle.close();
  }
}

/// Returns once no dev run copies a library into [isolation]'s folder, or
/// throws after [wait]. For a run that copies nothing itself: the library it
/// would make there would get in the way of the copy.
Future<void> waitForCopy(DataIsolation isolation, Duration wait) async {
  if (!File(seedLockPath(isolation)).existsSync()) return;
  await oneCopyAtATime(isolation, wait, () async {});
}
