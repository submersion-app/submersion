import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/services/shared_library/backup/library_backup_archive.dart';
import 'package:submersion/core/services/shared_library/backup/library_backup_file.dart';

void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('backup_file_test'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('reads a file within the cap', () async {
    final path = p.join(tmp.path, 'b.zip');
    File(path).writeAsBytesSync(Uint8List(100));

    expect(await readLibraryBackupFile(path, maxBytes: 100), hasLength(100));
  });

  test('refuses a file past the cap before reading it', () async {
    final path = p.join(tmp.path, 'b.zip');
    File(path).writeAsBytesSync(Uint8List(101));

    await expectLater(
      readLibraryBackupFile(path, maxBytes: 100),
      throwsA(
        isA<BackupRefusedError>().having((e) => e.reason, 'reason', 'tooLarge'),
      ),
    );
  });

  test('the default cap leaves room past the archive cap', () {
    expect(
      maxLibraryBackupFileBytes,
      greaterThan(LibraryBackupArchive.maxBytes),
    );
  });
}
