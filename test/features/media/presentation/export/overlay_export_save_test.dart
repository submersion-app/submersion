import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import 'package:submersion/features/media/presentation/export/overlay_export_save.dart';

/// Save puts an export where this device keeps photos (issue #5143).
void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('save_test'));
  tearDown(() => dir.delete(recursive: true));

  XFile file(String name) {
    final f = File(p.join(dir.path, 'from', name))
      ..createSync(recursive: true)
      ..writeAsStringSync(name);
    return XFile(f.path, name: name);
  }

  test('a phone puts photos and videos in its library album', () async {
    final put = <(String, bool)>[];
    final saved = await saveExportedFiles(
      [file('a-overlay.jpg'), file('b-overlay.mp4')],
      toLibrary: true,
      putInLibrary: (path, {required video}) async =>
          put.add((p.basename(path), video)),
      pickFolder: () async => fail('no folder picker on a phone'),
    );
    expect(saved, isTrue);
    expect(put, [('a-overlay.jpg', false), ('b-overlay.mp4', true)]);
  });

  test('a desktop copies them into the folder the diver picks', () async {
    final target = Directory(p.join(dir.path, 'to'))..createSync();
    final saved = await saveExportedFiles(
      [file('a-overlay.jpg'), file('b-overlay.mp4')],
      toLibrary: false,
      putInLibrary: (path, {required video}) async => fail('no library here'),
      pickFolder: () async => target.path,
    );
    expect(saved, isTrue);
    expect(target.listSync().map((e) => p.basename(e.path)).toList()..sort(), [
      'a-overlay.jpg',
      'b-overlay.mp4',
    ]);
  });

  test('a name already in the folder is not overwritten', () async {
    final target = Directory(p.join(dir.path, 'to'))..createSync();
    File(p.join(target.path, 'a-overlay.jpg')).writeAsStringSync('older');
    await saveExportedFiles(
      [file('a-overlay.jpg')],
      toLibrary: false,
      putInLibrary: (path, {required video}) async {},
      pickFolder: () async => target.path,
    );
    expect(
      File(p.join(target.path, 'a-overlay.jpg')).readAsStringSync(),
      'older',
    );
    expect(File(p.join(target.path, 'a-overlay (2).jpg')).existsSync(), isTrue);
  });

  test('cancelling the folder picker saves nothing', () async {
    final saved = await saveExportedFiles(
      [file('a-overlay.jpg')],
      toLibrary: false,
      putInLibrary: (path, {required video}) async {},
      pickFolder: () async => null,
    );
    expect(saved, isFalse);
  });

  test('one file the library refuses does not keep the rest out', () async {
    final put = <String>[];
    final saved = await saveExportedFiles(
      [file('a-overlay.jpg'), file('b-overlay.mp4')],
      toLibrary: true,
      putInLibrary: (path, {required video}) async {
        if (video) throw StateError('refused');
        put.add(p.basename(path));
      },
      pickFolder: () async => null,
    );
    expect(saved, isTrue);
    expect(put, ['a-overlay.jpg']);
  });

  test('a library that refuses every file is a failure', () async {
    await expectLater(
      saveExportedFiles(
        [file('a-overlay.jpg')],
        toLibrary: true,
        putInLibrary: (path, {required video}) async =>
            throw StateError('refused'),
        pickFolder: () async => null,
      ),
      throwsStateError,
    );
  });
}
