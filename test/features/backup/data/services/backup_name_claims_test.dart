import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/features/backup/data/services/backup_name_claims.dart';

void main() {
  late Directory dir;
  final now = DateTime(2026, 3, 4, 10, 20, 30, 400);

  setUp(() => dir = Directory.systemTemp.createTempSync('backup_name_claims'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('a name time is the whole second it is asked for in', () async {
    final time = await claimBackupNameTime(now, directory: () async => dir);
    expect(time, DateTime(2026, 3, 4, 10, 20, 30));
  });

  test('backups in several isolates never share a name time', () async {
    final path = dir.path;
    final times = await Future.wait([
      for (var i = 0; i < 4; i++)
        Isolate.run(() async {
          return [
            for (var j = 0; j < 3; j++)
              await claimBackupNameTime(
                now,
                directory: () async => Directory(path),
              ),
          ];
        }),
    ]);
    expect(times.expand((t) => t).toSet(), hasLength(12));
  });

  test('claims from earlier days are cleared', () async {
    await claimBackupNameTime(now, directory: () async => dir);
    final claim = dir.listSync(recursive: true).whereType<File>().single
      ..setLastModifiedSync(DateTime.now().subtract(const Duration(days: 2)));

    await claimBackupNameTime(
      now.add(const Duration(days: 2)),
      directory: () async => dir,
    );
    expect(claim.existsSync(), isFalse);
  });

  test('without a folder to claim in, one isolate still never repeats a '
      'name time', () async {
    Future<Directory> none() async => throw UnsupportedError('no folder');
    // A file where the folder should be, as a full or read-only disk fails.
    final blocked = File(p.join(dir.path, 'file'))..createSync();
    final later = now.add(const Duration(hours: 1));
    final times = {
      await claimBackupNameTime(later, directory: none),
      await claimBackupNameTime(later, directory: none),
      await claimBackupNameTime(
        later,
        directory: () async => Directory(blocked.path),
      ),
    };
    expect(times, hasLength(3));
  });
}
