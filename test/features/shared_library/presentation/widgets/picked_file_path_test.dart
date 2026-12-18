import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/shared_library/presentation/widgets/picked_file_path.dart';

import '../../../../helpers/mock_file_picker_platform.dart';

void main() {
  final content = Uri.parse('content://picker/backup.zip');

  test('a content pick is copied to a temporary file for use', () async {
    final bytes = Uint8List.fromList(List.generate(300, (i) => i & 0xff));
    String? seen;

    final read = await withLocalPath(
      FakePlatformFile.contentUri(content, name: 'backup.zip', bytes: bytes),
      (path) async {
        seen = path;
        return File(path).readAsBytes();
      },
      maxBytes: 300,
    );

    expect(read, bytes);
    expect(File(seen!).existsSync(), isFalse, reason: 'the copy is removed');
  });

  test('a content pick past the cap is refused before use', () async {
    var used = false;

    await expectLater(
      withLocalPath(
        FakePlatformFile.contentUri(
          content,
          name: 'backup.zip',
          bytes: Uint8List(301),
        ),
        (path) async => used = true,
        maxBytes: 300,
        tooLarge: () => const FormatException('too large'),
      ),
      throwsA(isA<FormatException>()),
    );
    expect(used, isFalse);
  });

  test('a pick with its own path is used as it is', () async {
    final dir = Directory.systemTemp.createTempSync('picked_path_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File(p.join(dir.path, 'b.zip'))..writeAsBytesSync([1, 2, 3]);

    final path = await withLocalPath(
      FakePlatformFile(file.path),
      (path) async => path,
      maxBytes: 1,
    );

    expect(path, file.path);
  });
}
