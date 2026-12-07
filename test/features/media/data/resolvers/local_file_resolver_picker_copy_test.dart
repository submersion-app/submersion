import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/resolvers/local_file_resolver.dart';
import 'package:submersion/features/media/data/services/local_bookmark_storage.dart';
import 'package:submersion/features/media/data/services/local_media_platform.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';

class _NullBookmarkStorage extends LocalBookmarkStorage {
  _NullBookmarkStorage() : super(storage: null as dynamic);
}

const _cachePath =
    '/data/user/0/app.submersion/cache/file_picker/1733/VID_1.mp4';

/// A row linked from the Files tab on Android before issue #5400 points at
/// file_picker's cache copy. Once the OS clears it, the photo it came from
/// is looked for in the library, and found, the row is moved onto it.
void main() {
  final recovered = BytesData(bytes: Uint8List.fromList([7]));

  MediaItem row({
    String id = 'v1',
    String path = _cachePath,
    String origin = 'me',
  }) => MediaItem(
    id: id,
    mediaType: MediaType.video,
    sourceType: MediaSourceType.localFile,
    localPath: path,
    originalFilename: 'VID_1.mp4',
    originDeviceId: origin,
    takenAt: DateTime.utc(2026, 12, 3, 10),
    createdAt: DateTime.utc(2026, 12, 3),
    updatedAt: DateTime.utc(2026, 12, 3),
  );

  late List<String> relinked;
  setUp(() => relinked = []);

  LocalFileResolver resolver({
    MediaSourceData? found,
    bool android = true,
    Object? throws,
  }) => LocalFileResolver(
    bookmarkStorage: _NullBookmarkStorage(),
    platform: LocalMediaPlatform(),
    readsContentUris: () => android,
    localDeviceId: () async => 'me',
    relinkPickerCopy: (item) async {
      relinked.add(item.id);
      if (throws != null) throw throws;
      return found;
    },
  );

  test('a cleared cache copy found in the library serves the photo', () async {
    final data = await resolver(found: recovered).resolve(row());

    expect(data, recovered);
    expect(relinked, ['v1']);
  });

  test('one the library does not hold is still notFound', () async {
    final data = await resolver().resolve(row());

    expect((data as UnavailableData).kind, UnavailableKind.notFound);
    expect(relinked, ['v1']);
  });

  test('a relink that throws leaves the plain verdict', () async {
    final data = await resolver(throws: StateError('channel')).resolve(row());

    expect((data as UnavailableData).kind, UnavailableKind.notFound);
  });

  test('a missing file elsewhere on disk is not searched for', () async {
    // A folder-scan path the diver moved is not a picker copy: the repair
    // flow handles it, as before.
    final data = await resolver(
      found: recovered,
    ).resolve(row(path: '/storage/emulated/0/DCIM/Camera/VID_1.mp4'));

    expect((data as UnavailableData).kind, UnavailableKind.notFound);
    expect(relinked, isEmpty);
  });

  test('another device\'s cache copy is not searched for', () async {
    // That device's copy was never here; it is From another device.
    final data = await resolver(found: recovered).resolve(row(origin: 'peer'));

    expect((data as UnavailableData).kind, UnavailableKind.fromOtherDevice);
    expect(relinked, isEmpty);
  });

  test('a host without content URIs never searches', () async {
    final data = await resolver(
      found: recovered,
      android: false,
    ).resolve(row());

    expect((data as UnavailableData).kind, UnavailableKind.notFound);
    expect(relinked, isEmpty);
  });

  test('rows on one cache copy are each searched for', () async {
    // The search reads the row (its dive, name and date), not only the
    // path, so one row's answer is not another's: v1's dive already has
    // the photo again and stays dead, v2's moves.
    final resolver = LocalFileResolver(
      bookmarkStorage: _NullBookmarkStorage(),
      platform: LocalMediaPlatform(),
      readsContentUris: () => true,
      localDeviceId: () async => 'me',
      relinkPickerCopy: (item) async {
        relinked.add(item.id);
        await Future<void>.delayed(Duration.zero);
        return item.id == 'v2' ? recovered : null;
      },
    );

    final results = await Future.wait([
      resolver.resolve(row()),
      resolver.resolve(row(id: 'v2')),
    ]);

    expect((results[0] as UnavailableData).kind, UnavailableKind.notFound);
    expect(results[1], recovered);
    expect(relinked, unorderedEquals(['v1', 'v2']));
  });
}
