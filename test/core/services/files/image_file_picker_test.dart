import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/services/files/image_file_picker.dart';

import '../../../helpers/mock_file_picker_platform.dart';

/// A photo picked from the file browser rather than the gallery
/// (issue #5790).
void main() {
  late FilePickerPlatform originalPicker;
  late MockFilePickerPlatform picker;

  setUp(() {
    originalPicker = FilePickerPlatform.instance;
    picker = MockFilePickerPlatform();
    FilePickerPlatform.instance = picker;
  });

  tearDown(() => FilePickerPlatform.instance = originalPicker);

  test('asks for a custom type, never FileType.image, so Android opens the '
      'document browser rather than the photo picker', () async {
    await pickImageFile();

    expect(picker.lastPickType, FileType.custom);
    expect(picker.lastPickAllowedExtensions, kImageFileExtensions);
    expect(kImageFileExtensions, containsAll(['jpg', 'png', 'heic']));
  });

  test('a caller narrows the formats to the ones it can read', () async {
    await pickImageFile(extensions: kPlatformImageFileExtensions);
    expect(picker.lastPickAllowedExtensions, kPlatformImageFileExtensions);

    await pickImageFilePath(extensions: kPlatformImageFileExtensions);
    expect(picker.lastPickAllowedExtensions, kPlatformImageFileExtensions);

    // Android's codecs read no TIFF, so a flow that decodes through them
    // must not offer one; package:image's encode path still can.
    expect(kPlatformImageFileExtensions, isNot(contains('tif')));
    expect(kPlatformImageFileExtensions, isNot(contains('tiff')));
    expect(kPlatformImageFileExtensions, containsAll(['jpg', 'png', 'heic']));
    expect(kImageFileExtensions, containsAll(kPlatformImageFileExtensions));
  });

  test('reads an Android SAF pick through its handle, which has no '
      'path', () async {
    final bytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
    picker.pickFilesResult = [
      FakePlatformFile.contentUri(
        Uri.parse('content://com.android.providers.downloads/document/7'),
        name: 'card.jpg',
        bytes: bytes,
      ),
    ];

    final picked = await pickImageFile();

    expect(picked!.name, 'card.jpg');
    expect(picked.bytes, bytes);
  });

  test('a cancelled pick is null', () async {
    expect(await pickImageFile(), isNull);
    expect(await pickImageFilePath(), isNull);
  });

  test('pickImageFilePath hands back a local file path', () async {
    final dir = await Directory.systemTemp.createTemp('image_file_picker');
    addTearDown(() => dir.delete(recursive: true));
    final file = File(p.join(dir.path, 'page.png'));
    await file.writeAsBytes([1, 2, 3]);
    picker.pickFilesResult = [FakePlatformFile(file.path)];

    expect(await pickImageFilePath(), file.path);
    expect(picker.lastPickType, FileType.custom);
  });
}
