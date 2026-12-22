import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:submersion/core/services/export/shared/save_files_to_folder.dart';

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
}
