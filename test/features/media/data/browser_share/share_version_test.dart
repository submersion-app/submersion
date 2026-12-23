import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/core/services/media_store/store_keys.dart';
import 'package:submersion/features/media/data/browser_share/share_version.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

const _hash =
    'abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789';

MediaItem _item(
  String name, {
  MediaType type = MediaType.photo,
  String? hash = _hash,
}) => MediaItem(
  id: 'm1',
  mediaType: type,
  originalFilename: name,
  contentHash: hash,
  takenAt: DateTime.utc(2026, 6, 9),
  createdAt: DateTime.utc(2026, 6, 9),
  updatedAt: DateTime.utc(2026, 6, 9),
);

class _Store implements MediaObjectStore {
  _Store(this.sizes);

  final Map<String, int> sizes;

  @override
  Future<StoreObjectInfo?> head(String key) async => switch (sizes[key]) {
    null => null,
    final size => StoreObjectInfo(
      key: key,
      sizeBytes: size,
      lastModified: DateTime.utc(2026),
    ),
  };

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String _original(String extension) =>
    StoreKeys.objectKey(_hash, extension: extension);
String _rendition(String extension) =>
    StoreKeys.renditionKey(_hash, ext: extension);

/// Which stored copy a browser downloads (issue #4169).
void main() {
  test('the original goes out under its own name', () async {
    final version = await findShareVersion(
      _item('GOPR0012.MOV', type: MediaType.video),
      _Store({_original('mov'): 40, _rendition('mp4'): 4}),
    );
    expect(version!.key, _original('mov'));
    expect(version.fileName, 'GOPR0012.MOV');
    expect(version.mimeType, 'video/quicktime');
    expect(version.sizeBytes, 40);
  });

  test('a photo with only a smaller copy goes out as a JPEG', () async {
    final version = await findShareVersion(
      _item('IMG_1.HEIC'),
      _Store({_rendition('jpg'): 4}),
    );
    expect(version!.key, _rendition('jpg'));
    expect(version.fileName, 'IMG_1.jpg');
    expect(version.mimeType, 'image/jpeg');
    expect(version.sizeBytes, 4);
  });

  test('a video with only a smaller copy goes out as an MP4', () async {
    final version = await findShareVersion(
      _item('GOPR0012.MOV', type: MediaType.video),
      _Store({_rendition('mp4'): 4}),
    );
    expect(version!.fileName, 'GOPR0012.mp4');
    expect(version.mimeType, 'video/mp4');
  });

  test('a document never goes out as a smaller copy', () async {
    expect(
      await findShareVersion(
        _item('card.pdf', type: MediaType.document),
        _Store({_rendition('jpg'): 4}),
      ),
      isNull,
    );
  });

  test('nothing when the store holds neither, or there is no hash', () async {
    expect(await findShareVersion(_item('a.jpg'), _Store({})), isNull);
    expect(
      await findShareVersion(
        _item('a.jpg', hash: null),
        _Store({_original('jpg'): 1}),
      ),
      isNull,
    );
  });
}
