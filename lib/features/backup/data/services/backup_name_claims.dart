import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/changeset_log/sync_temp_dir.dart';

const _log = LoggerService('BackupNameClaims');

/// How long a claim is kept. It only has to outlast its own second.
const _claimAge = Duration(days: 1);

DateTime? _lastNameTime;

/// The time to name a backup made at [now] with, which no other backup on
/// this device gets.
///
/// Names hold whole seconds, and a second backup under one name would
/// overwrite the first. The scheduled backup runs in an isolate of its own,
/// which shares no memory with the app's, so each second used is claimed as
/// an empty file in [directory], which only one of them can create. Where no
/// file can be, this isolate's own backups still never share a name.
Future<DateTime> claimBackupNameTime(
  DateTime now, {
  Future<Directory> Function() directory = resolveSyncTempDir,
}) async {
  var time = _nextNameTime(now);
  try {
    final claims = Directory(p.join((await directory()).path, 'backup-names'));
    await claims.create(recursive: true);
    await _clearOldClaims(claims);
    while (true) {
      final seconds = time.millisecondsSinceEpoch ~/ 1000;
      try {
        await File(p.join(claims.path, '$seconds')).create(exclusive: true);
        return time;
      } on PathExistsException {
        time = _nextNameTime(time);
      }
    }
  } catch (error, stackTrace) {
    _log.warning(
      'Could not claim a backup name; using this isolate\'s own count',
      error: error,
      stackTrace: stackTrace,
    );
    return time;
  }
}

/// The second of [now], or the next one this isolate has not used. A clock
/// set back starts afresh.
DateTime _nextNameTime(DateTime now) {
  final last = _lastNameTime;
  final second = now.copyWith(millisecond: 0, microsecond: 0);
  final taken =
      last != null &&
      !second.isAfter(last) &&
      last.difference(second) < const Duration(minutes: 1);
  return _lastNameTime = taken ? last.add(const Duration(seconds: 1)) : second;
}

Future<void> _clearOldClaims(Directory claims) async {
  final oldest = DateTime.now().subtract(_claimAge);
  await for (final claim in claims.list()) {
    try {
      if ((await claim.stat()).modified.isBefore(oldest)) await claim.delete();
    } on FileSystemException {
      // The other isolate cleared it first.
    }
  }
}
