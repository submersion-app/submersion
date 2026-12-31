import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:submersion/features/media/data/services/taken_share_files.dart';

/// Issue #3606: a save on Linux works on files only it uses.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('taken_files'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('files are moved, keep their names, and go when deleted', () async {
    final source = File(p.join(dir.path, 'a.jpg'))..writeAsStringSync('mine');
    final taken = TakenShareFiles.take([
      XFile(source.path, mimeType: 'image/jpeg'),
    ]);
    expect(source.existsSync(), isFalse);
    expect(taken.files.single.name, 'a.jpg');
    expect(taken.files.single.mimeType, 'image/jpeg');
    expect(await taken.files.single.readAsString(), 'mine');

    // Another share of the same item writes its own file there.
    source.writeAsStringSync('theirs');
    await taken.delete();
    expect(File(taken.files.single.path).existsSync(), isFalse);
    expect(source.readAsStringSync(), 'theirs');
  });

  test('a file that cannot be moved stays, for the save to report', () async {
    final good = File(p.join(dir.path, 'a.jpg'))..writeAsStringSync('mine');
    final gone = p.join(dir.path, 'gone.jpg');
    final taken = TakenShareFiles.take([XFile(gone), XFile(good.path)]);
    expect(taken.files.first.path, gone);
    expect(await taken.files.last.readAsString(), 'mine');
    await taken.delete();
    // No folder is left behind for either.
    expect(dir.listSync(), isEmpty);
  });
}
