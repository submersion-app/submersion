import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:submersion/core/services/export/shared/save_files_to_folder.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';

import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/mock_file_picker_platform.dart';

/// Where the share sheet takes no files, they go to a picked folder (#3606).
void main() {
  late Directory dir;
  late Directory target;
  late MockFilePickerPlatform picker;
  late FilePickerPlatform originalPicker;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('save_files_to_folder');
    target = Directory(p.join(dir.path, 'to'))..createSync();
    originalPicker = FilePickerPlatform.instance;
    picker = MockFilePickerPlatform()..directoryPathResult = target.path;
    FilePickerPlatform.instance = picker;
  });
  tearDown(() {
    FilePickerPlatform.instance = originalPicker;
    dir.deleteSync(recursive: true);
  });

  XFile file(String folder, String name) {
    final f = File(p.join(dir.path, folder, name))
      ..createSync(recursive: true)
      ..writeAsStringSync(folder);
    return XFile(f.path);
  }

  test('two files of one name are both kept', () async {
    final saved = await saveFilesToFolder([
      file('a', 'reef.jpg'),
      file('b', 'reef.jpg'),
    ], dialogTitle: 'Pick one');

    expect(saved, isTrue);
    expect(picker.lastDirectoryDialogTitle, 'Pick one');
    expect(File(p.join(target.path, 'reef.jpg')).readAsStringSync(), 'a');
    expect(File(p.join(target.path, 'reef (2).jpg')).readAsStringSync(), 'b');
  });

  test('a cancelled picker saves nothing', () async {
    picker.directoryPathResult = null;
    expect(await saveFilesToFolder([file('a', 'reef.jpg')]), isFalse);
    expect(target.listSync(), isEmpty);
  });

  test('a folder that cannot be written throws', () async {
    picker.directoryPathResult = p.join(dir.path, 'missing');
    await expectLater(
      saveFilesToFolder([file('a', 'reef.jpg')]),
      throwsA(isA<FileSystemException>()),
    );
  });

  test('one file that cannot be copied does not keep the rest out', () async {
    final gone = XFile(p.join(dir.path, 'gone.jpg'));
    await expectLater(
      saveFilesToFolder([file('a', 'one.jpg'), gone, file('a', 'two.jpg')]),
      throwsA(isA<FileSystemException>()),
    );
    expect(target.listSync().map((e) => p.basename(e.path)).toList()..sort(), [
      'one.jpg',
      'two.jpg',
    ]);
  });

  group('in demo mode', () {
    setUp(() => DemoModeGate.instance.debugActive = true);
    tearDown(applyGlobalTestDefaults);

    test('nothing is saved and no folder is asked for', () async {
      await expectLater(
        saveFilesToFolder([file('a', 'reef.jpg')]),
        throwsA(isA<DemoModeSealedException>()),
      );
      expect(picker.directoryPicks, 0);
    });

    test('files that are not logbook data are saved', () async {
      final log = file('a', 'log.txt');
      expect(await saveFilesToFolder([log], seal: null), isTrue);
      expect(target.listSync(), hasLength(1));
    });
  });

  test('a folder of the same name counts as taken', () async {
    Directory(p.join(target.path, 'reef.jpg')).createSync();
    expect(await saveFilesToFolder([file('a', 'reef.jpg')]), isTrue);
    expect(File(p.join(target.path, 'reef (2).jpg')).readAsStringSync(), 'a');
  });

  test('saves that overlap never write to one name', () async {
    const saves = 8;
    await Future.wait([
      for (var i = 0; i < saves; i++)
        saveFilesToFolder([file('from$i', 'reef.jpg')]),
    ]);
    expect(
      target.listSync().map((e) => File(e.path).readAsStringSync()).toSet(),
      {for (var i = 0; i < saves; i++) 'from$i'},
    );
  });

  test('a copy that fails leaves no empty file', () async {
    final gone = XFile(p.join(dir.path, 'gone.jpg'));
    await expectLater(
      saveFilesToFolder([gone]),
      throwsA(isA<FileSystemException>()),
    );
    expect(target.listSync(), isEmpty);
  });
}
