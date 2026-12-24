import 'dart:io';

import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/changeset_log/sync_temp_dir.dart';

const _log = LoggerService('BackupNameClaims');

/// How long a claim is kept. It only has to outlast the hour that repeats
/// when summer time ends.
const _claimAge = Duration(days: 1);

/// The stamps this isolate has given out.
final _given = <String>{};

/// The time stamp to name a backup made at [now] with, which no other backup
/// on this device gets: `yyyy-MM-dd_HHmmss` in local time, as the backup
/// lists read it back.
///
/// A stamp holds whole seconds, and a second backup under one name would
/// overwrite the first. The scheduled backup runs in an isolate of its own,
/// which shares no memory with the app's, so each stamp is claimed as an
/// empty file of that name in [directory], which only one of them can create.
/// One that is taken gives way to the next second. Where no file can be, this
/// isolate's own backups still never share a name.
Future<String> claimBackupStamp(
  DateTime now, {
  Future<Directory> Function() directory = resolveSyncTempDir,
}) async {
  final claims = await _claimsFolder(directory);
  final format = DateFormat('yyyy-MM-dd_HHmmss');
  for (var time = now; ; time = time.add(const Duration(seconds: 1))) {
    final stamp = format.format(time);
    if (!_given.add(stamp)) continue;
    if (claims == null || await _claim(claims, stamp)) return stamp;
  }
}

/// Whether [stamp] was still free. One that cannot be claimed for another
/// reason, such as a full disk, counts as free.
Future<bool> _claim(Directory claims, String stamp) async {
  try {
    await File(p.join(claims.path, stamp)).create(exclusive: true);
    return true;
  } on PathExistsException {
    return false;
  } on FileSystemException catch (error, stackTrace) {
    _warn(error, stackTrace);
    return true;
  }
}

/// The folder of the claims, rid of old ones, or null when there is none.
Future<Directory?> _claimsFolder(Future<Directory> Function() directory) async {
  try {
    final claims = Directory(p.join((await directory()).path, 'backup-names'));
    await claims.create(recursive: true);
    final oldest = DateTime.now().subtract(_claimAge);
    await for (final claim in claims.list()) {
      try {
        if ((await claim.stat()).modified.isBefore(oldest)) {
          await claim.delete();
        }
      } on FileSystemException {
        // The other isolate cleared it first.
      }
    }
    return claims;
  } catch (error, stackTrace) {
    _warn(error, stackTrace);
    return null;
  }
}

void _warn(Object error, StackTrace stackTrace) => _log.warning(
  'Could not claim a backup name; only this isolate avoids it',
  error: error,
  stackTrace: stackTrace,
);
