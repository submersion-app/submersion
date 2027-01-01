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
  _Store(this.sizes, {this.refusesMissing = false, this.originalFault});

  final Map<String, int> sizes;

  /// Like S3 for a key that may not list the folder: 403, not 404.
  final bool refusesMissing;

  /// What asking for the original fails with.
  final MediaStoreException? originalFault;

  static const refused = MediaStoreException(
    'Access denied',
    kind: MediaStoreErrorKind.auth,
  );

  @override
  Future<StoreObjectInfo?> head(String key) async {
    final fault = originalFault;
    if (fault != null && key.contains('/objects/')) throw fault;
    return _held(key);
  }

  StoreObjectInfo? _held(String key) => switch (sizes[key]) {
    null when refusesMissing => throw refused,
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

  test('a store that will not say still gives the smaller copy', () async {
    final version = await findShareVersion(
      _item('GOPR0012.MOV', type: MediaType.video),
      _Store({_rendition('mp4'): 4}, refusesMissing: true),
    );
    expect(version!.key, _rendition('mp4'));
  });

  // S3 and Dropbox call a brief 503 fatal; the original may well be there.
  for (final kind in [
    MediaStoreErrorKind.fatal,
    MediaStoreErrorKind.transient,
  ]) {
    test('a ${kind.name} fault never passes the smaller copy off', () {
      final fault = MediaStoreException('503', kind: kind);
      expect(
        findShareVersion(
          _item('GOPR0012.MOV', type: MediaType.video),
          _Store({_rendition('mp4'): 4}, originalFault: fault),
        ),
        throwsA(same(fault)),
      );
    });
  }

  test('what the store refused is told when there is no copy at all', () {
    for (final type in [MediaType.photo, MediaType.document]) {
      expect(
        findShareVersion(
          _item('a.jpg', type: type),
          _Store({}, refusesMissing: true),
        ),
        throwsA(same(_Store.refused)),
      );
    }
  });

  test('only an original says what its bytes must hash to', () async {
    final original = await findShareVersion(
      _item('a.jpg'),
      _Store({_original('jpg'): 1}),
    );
    expect(original!.sha256, _hash);
    final smaller = await findShareVersion(
      _item('a.jpg'),
      _Store({_rendition('jpg'): 1}),
    );
    expect(smaller!.sha256, isNull);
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
