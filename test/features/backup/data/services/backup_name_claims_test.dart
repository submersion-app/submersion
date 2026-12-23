import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:timezone/data/latest.dart';
import 'package:timezone/timezone.dart';

import 'package:submersion/features/backup/data/services/backup_name_claims.dart';

void main() {
  late Directory dir;
  final now = DateTime(2026, 3, 4, 10, 20, 30, 400);

  setUp(() => dir = Directory.systemTemp.createTempSync('backup_name_claims'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<Directory> folder() async => dir;

  test('a name holds the local second it is asked for in', () async {
    expect(await claimBackupStamp(now, directory: folder), '2026-03-04_102030');
  });

  test('backups in several isolates never share a name', () async {
    final path = dir.path;
    final stamps = await Future.wait([
      for (var i = 0; i < 4; i++)
        Isolate.run(() async {
          return [
            for (var j = 0; j < 3; j++)
              await claimBackupStamp(
                now,
                directory: () async => Directory(path),
              ),
          ];
        }),
    ]);
    expect(stamps.expand((s) => s).toSet(), hasLength(12));
  });

  test('the hour repeated when summer time ends gives other names', () async {
    initializeTimeZones();
    final newYork = getLocation('America/New_York');
    // 01:30:00 twice: in summer time, and an hour later in winter time.
    final first = TZDateTime.from(DateTime.utc(2026, 11, 1, 5, 30), newYork);
    final second = first.add(const Duration(hours: 1));
    expect((first.hour, second.hour), (1, 1));

    // Another isolate, which knows only what is claimed on disk.
    final path = dir.path;
    final stamps = [
      await Isolate.run(
        () => claimBackupStamp(first, directory: () async => Directory(path)),
      ),
      await claimBackupStamp(second, directory: folder),
    ];
    expect(stamps, ['2026-11-01_013000', '2026-11-01_013001']);
  });

  test('claims from earlier days are cleared', () async {
    await claimBackupStamp(now, directory: folder);
    final claim = dir.listSync(recursive: true).whereType<File>().single
      ..setLastModifiedSync(DateTime.now().subtract(const Duration(days: 2)));

    await claimBackupStamp(now.add(const Duration(days: 2)), directory: folder);
    expect(claim.existsSync(), isFalse);
  });

  test('without a folder to claim in, one isolate still never repeats a '
      'name', () async {
    Future<Directory> none() async => throw UnsupportedError('no folder');
    // A file where the folder should be, as a full or read-only disk fails.
    final blocked = File(p.join(dir.path, 'file'))..createSync();
    final later = now.add(const Duration(hours: 1));
    final stamps = {
      await claimBackupStamp(later, directory: none),
      await claimBackupStamp(later, directory: none),
      await claimBackupStamp(
        later,
        directory: () async => Directory(blocked.path),
      ),
    };
    expect(stamps, hasLength(3));
  });
}
