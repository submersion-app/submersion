import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';

MediaItem _item({
  MediaSourceType source = MediaSourceType.platformGallery,
  String? origin,
  String? appleId,
  DateTime? thumb,
  DateTime? original,
  DateTime? compressed,
  String? store,
}) {
  final at = DateTime.utc(2026, 7, 1);
  return MediaItem(
    id: 'm1',
    mediaType: MediaType.photo,
    sourceType: source,
    platformAssetId: 'asset',
    originDeviceId: origin,
    cloudAssetId: appleId,
    remoteThumbUploadedAt: thumb,
    remoteUploadedAt: original,
    remoteCompressedUploadedAt: compressed,
    remoteStoreId: store,
    takenAt: at,
    createdAt: at,
    updatedAt: at,
  );
}

void main() {
  const me = 'me';

  LibraryThumbnailRule rule({
    bool apple = false,
    bool android = false,
    PhotoLibraryKind? library,
  }) => LibraryThumbnailRule(
    apple: apple,
    android: android,
    deviceId: me,
    library: library,
  );

  group('covers', () {
    test('nothing while both switches are off', () {
      for (final library in [null, ...PhotoLibraryKind.values]) {
        final r = rule(library: library);
        expect(r.isOff, isTrue);
        expect(r.covers(_item(origin: me)), isFalse);
        expect(r.covers(_item(origin: 'other', appleId: 'a')), isFalse);
      }
      expect(LibraryThumbnailRule.off.covers(_item(origin: me)), isFalse);
    });

    test('an item linked here follows this device\'s own switch', () {
      final own = _item(origin: me);
      expect(
        rule(apple: true, library: PhotoLibraryKind.apple).covers(own),
        isTrue,
      );
      expect(
        rule(android: true, library: PhotoLibraryKind.apple).covers(own),
        isFalse,
      );
      expect(
        rule(android: true, library: PhotoLibraryKind.android).covers(own),
        isTrue,
      );
      expect(
        rule(apple: true, library: PhotoLibraryKind.android).covers(own),
        isFalse,
      );
    });

    test('an item with an Apple identifier follows the Apple switch', () {
      final apple = _item(origin: 'other', appleId: 'cloud-1');
      for (final library in [null, ...PhotoLibraryKind.values]) {
        expect(rule(apple: true, library: library).covers(apple), isTrue);
        expect(rule(android: true, library: library).covers(apple), isFalse);
      }
    });

    test('an item from an unknown library follows either switch', () {
      for (final item in [
        _item(origin: 'other'),
        _item(),
        _item(origin: 'other', appleId: ''),
      ]) {
        expect(rule(apple: true).covers(item), isTrue);
        expect(rule(android: true).covers(item), isTrue);
      }
    });

    test('an item linked by a device without a library is not its own', () {
      // A computer that once ran another system keeps its id.
      expect(rule(android: true).covers(_item(origin: me)), isTrue);
    });

    test('never an item from anywhere but a photo library', () {
      for (final source in MediaSourceType.values) {
        if (source == MediaSourceType.platformGallery) continue;
        expect(
          rule(
            apple: true,
            android: true,
            library: PhotoLibraryKind.apple,
          ).covers(_item(source: source, origin: me, appleId: 'a')),
          isFalse,
          reason: source.name,
        );
      }
    });
  });

  group('excusesMissing', () {
    final at = DateTime.utc(2026, 7, 2);

    test('an Android photo whose thumbnail is kept', () {
      final r = rule(android: true, library: PhotoLibraryKind.android);
      expect(r.excusesMissing(_item(origin: me, thumb: at)), isTrue);
      expect(r.excusesMissing(_item(origin: me)), isFalse);
      expect(
        r.excusesMissing(
          _item(origin: me, thumb: at, source: MediaSourceType.localFile),
        ),
        isFalse,
      );
    });

    // It is still to be had from the store, and kept for offline use: the
    // flag is what says this device no longer has it.
    test('not one the store holds a full copy of', () {
      final r = rule(android: true, library: PhotoLibraryKind.android);
      expect(
        r.excusesMissing(_item(origin: me, thumb: at, original: at)),
        isFalse,
      );
      expect(
        r.excusesMissing(_item(origin: me, thumb: at, compressed: at)),
        isFalse,
      );
    });

    test('only a thumbnail in the store in use counts', () {
      final r = rule(android: true, library: PhotoLibraryKind.android);
      final moved = _item(origin: me, thumb: at, store: 'old');
      expect(r.excusesMissing(moved, storeId: 'new'), isFalse);
      expect(r.excusesMissing(moved, storeId: 'old'), isTrue);
    });

    test('never with the switch off, and never on Apple', () {
      final item = _item(origin: me, thumb: at);
      expect(
        rule(library: PhotoLibraryKind.android).excusesMissing(item),
        isFalse,
      );
      expect(
        rule(
          apple: true,
          android: true,
          library: PhotoLibraryKind.apple,
        ).excusesMissing(item),
        isFalse,
      );
    });
  });
}
