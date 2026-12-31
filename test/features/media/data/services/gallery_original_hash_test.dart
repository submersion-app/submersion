import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/media/data/services/gallery_asset_reader.dart';
import 'package:submersion/features/media/data/services/gallery_original_hash.dart';

import '../../../../helpers/temp_dir.dart';

/// Reads originals as photo_manager does on Android: from [copies] on, it
/// hands out a copy that it makes once and never again.
class _AndroidReader implements GalleryAssetReader {
  _AndroidReader(this.photo, {this.copies});

  final File photo;
  final Directory? copies;

  @override
  Future<File?> originFile(String assetId) async {
    if (!await photo.exists()) return null;
    final cache = copies;
    if (cache == null) return photo;
    final copy = File(p.join(cache.path, 'pm_${assetId}_o_reef.jpg'));
    return await copy.exists() ? copy : photo.copy(copy.path);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// The bytes a photo has now, not the ones it had when last read (issue
/// #5815).
void main() {
  final before = Uint8List.fromList([1, 2, 3]);
  final after = Uint8List.fromList([4, 5, 6, 7]);
  late Directory root;
  late Directory cache;
  late File photo;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('original_hash');
    cache = await Directory(p.join(root.path, 'cache')).create();
    photo = File(p.join(root.path, 'reef.jpg'));
    await photo.writeAsBytes(before);
  });
  tearDown(() => deleteTempDir(root));

  Future<String?> hash(_AndroidReader reader, {Directory? cacheDirectory}) =>
      galleryOriginalHash(
        reader,
        '7',
        cacheDirectory: () async => cacheDirectory ?? cache,
      );

  test('an edit shows although an older copy is still cached', () async {
    final reader = _AndroidReader(photo, copies: cache);
    // The upload read it, which left a copy of the photo as it was.
    await reader.originFile('7');
    await photo.writeAsBytes(after);

    expect(await hash(reader), sha256.convert(after).toString());
  });

  test('leaves no copy in the cache, and the photo where it is', () async {
    expect(
      await hash(_AndroidReader(photo, copies: cache)),
      sha256.convert(before).toString(),
    );
    expect(await cache.list().toList(), isEmpty);
    expect(await photo.readAsBytes(), before);
  });

  test('never deletes the photo where it is handed out itself', () async {
    expect(
      await hash(_AndroidReader(photo)),
      sha256.convert(before).toString(),
    );
    expect(await photo.readAsBytes(), before);
  });

  test('a copy in an unexpected place gives no answer', () async {
    final elsewhere = await Directory(p.join(root.path, 'other')).create();
    final reader = _AndroidReader(photo, copies: elsewhere);
    await expectLater(hash(reader), throwsStateError);
    // Nor a photo that only happens to be kept in the cache folder.
    await expectLater(
      hash(_AndroidReader(photo), cacheDirectory: root),
      throwsStateError,
    );
    expect(await photo.readAsBytes(), before);
  });

  test('is null for a photo that is gone', () async {
    await photo.delete();
    expect(await hash(_AndroidReader(photo, copies: cache)), isNull);
  });
}
