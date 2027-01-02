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

  /// Whether the next copy runs out of space half way. photo_manager leaves
  /// what it has written, and hands that out from then on.
  bool cutOff = false;
  int copied = 0;

  @override
  Future<File?> originFile(String assetId) async {
    if (!await photo.exists()) return null;
    final cache = copies;
    if (cache == null) return photo;
    final copy = File(p.join(cache.path, 'pm_${assetId}_o_reef.jpg'));
    if (await copy.exists()) return copy;
    copied++;
    if (cutOff) {
      await copy.writeAsBytes([1]);
      throw FileSystemException('no space left', copy.path);
    }
    return photo.copy(copy.path);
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
        cacheDirectory: () async => (cacheDirectory ?? cache).path,
      );

  Future<List<String>> cached() async => [
    await for (final file in cache.list()) p.basename(file.path),
  ];

  test('an edit shows although an older copy is still cached', () async {
    final reader = _AndroidReader(photo, copies: cache);
    // The upload read it, which left a copy of the photo as it was.
    await reader.originFile('7');
    await photo.writeAsBytes(after);

    expect(await hash(reader), sha256.convert(after).toString());
  });

  // The viewer or a player may be showing it, by its path.
  test('a copy that was cached is replaced by a fresh one', () async {
    final reader = _AndroidReader(photo, copies: cache);
    final shown = (await reader.originFile('7'))!;
    await photo.writeAsBytes(after);

    await hash(reader);
    expect(await shown.readAsBytes(), after);
    expect(await cached(), [p.basename(shown.path)]);
  });

  // A video takes long to copy, and room for two copies may not be there.
  test('the original is copied once', () async {
    final reader = _AndroidReader(photo, copies: cache);
    await hash(reader);
    expect(reader.copied, 1);
  });

  test('a copy cut off by a failed read is not left behind', () async {
    for (final before in [false, true]) {
      final reader = _AndroidReader(photo, copies: cache);
      if (before) await reader.originFile('7');
      reader.cutOff = true;

      await expectLater(hash(reader), throwsA(isA<FileSystemException>()));
      expect(await cached(), isEmpty, reason: 'cached before: $before');
    }
  });

  test('only copies of this photo\'s original are touched', () async {
    for (final name in ['pm_77_o_reef.jpg', 'pm_7_reef.jpg', 'reef.jpg']) {
      await File(p.join(cache.path, name)).writeAsBytes(before);
    }
    await hash(_AndroidReader(photo, copies: cache));
    expect(
      await cached(),
      unorderedEquals(['pm_77_o_reef.jpg', 'pm_7_reef.jpg', 'reef.jpg']),
    );
  });

  test('works before anything was ever cached', () async {
    await cache.delete();
    expect(
      await hash(_AndroidReader(photo)),
      sha256.convert(before).toString(),
    );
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
