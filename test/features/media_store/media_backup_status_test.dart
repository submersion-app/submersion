import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';
import 'package:submersion/features/media_store/domain/media_backup_status.dart';

void main() {
  MediaItem item({
    MediaType mediaType = MediaType.photo,
    MediaSourceType sourceType = MediaSourceType.localFile,
    DateTime? remoteUploadedAt,
    DateTime? remoteCompressedUploadedAt,
    DateTime? remoteThumbUploadedAt,
  }) => MediaItem(
    id: 'm1',
    mediaType: mediaType,
    sourceType: sourceType,
    takenAt: DateTime(2026),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
    remoteUploadedAt: remoteUploadedAt,
    remoteCompressedUploadedAt: remoteCompressedUploadedAt,
    remoteThumbUploadedAt: remoteThumbUploadedAt,
  );

  final stamp = DateTime(2026, 6, 1);

  group('isBackedUp', () {
    test('false when every remote stamp is null', () {
      expect(isBackedUp(item()), isFalse);
    });

    test('true on remoteUploadedAt alone', () {
      expect(isBackedUp(item(remoteUploadedAt: stamp)), isTrue);
    });

    test('true on remoteCompressedUploadedAt alone', () {
      expect(isBackedUp(item(remoteCompressedUploadedAt: stamp)), isTrue);
    });

    test('a thumb stamp alone does not back up a normal photo', () {
      expect(isBackedUp(item(remoteThumbUploadedAt: stamp)), isFalse);
    });

    test('a connector video is backed up by its thumb stamp alone', () {
      expect(
        isBackedUp(
          item(
            mediaType: MediaType.video,
            sourceType: MediaSourceType.serviceConnector,
            remoteThumbUploadedAt: stamp,
          ),
        ),
        isTrue,
      );
    });

    test('a connector photo of an account that is not Lightroom\'s is '
        'backed up by its thumb stamp alone', () {
      final photo = item(
        sourceType: MediaSourceType.serviceConnector,
        remoteThumbUploadedAt: stamp,
      );
      // Immich, or an account since removed: thumb-only.
      final immich = photo.copyWith(connectorAccountId: 'immich1');
      expect(isThumbOnlyMedia(immich, lightroomAccountIds: {'lr1'}), isTrue);
      expect(isBackedUp(immich, lightroomAccountIds: {'lr1'}), isTrue);
      // A Lightroom photo of the same shape still needs its original.
      final lightroom = photo.copyWith(connectorAccountId: 'lr1');
      expect(
        isThumbOnlyMedia(lightroom, lightroomAccountIds: {'lr1'}),
        isFalse,
      );
      expect(isBackedUp(lightroom, lightroomAccountIds: {'lr1'}), isFalse);
      // So does a photo from before accounts.
      expect(isThumbOnlyMedia(photo), isFalse);
    });

    test('only a connector photo naming an account asks for the accounts', () {
      // The upload pipeline queries every account for this: it must skip
      // the gallery photos, files and videos a backfill is mostly made of.
      final photo = item(sourceType: MediaSourceType.serviceConnector);
      expect(
        thumbOnlyAsksAccounts(photo.copyWith(connectorAccountId: 'immich1')),
        isTrue,
      );
      expect(thumbOnlyAsksAccounts(photo), isFalse);
      expect(
        thumbOnlyAsksAccounts(
          photo.copyWith(
            connectorAccountId: 'immich1',
            mediaType: MediaType.video,
          ),
        ),
        isFalse,
      );
      expect(thumbOnlyAsksAccounts(item()), isFalse);
    });

    test('a connector video with no thumb stamp is not backed up', () {
      expect(
        isBackedUp(
          item(
            mediaType: MediaType.video,
            sourceType: MediaSourceType.serviceConnector,
            remoteUploadedAt: stamp,
          ),
        ),
        isFalse,
      );
    });

    test('a local video follows the original-stamp rule, not thumb-only', () {
      expect(
        isBackedUp(item(mediaType: MediaType.video, remoteUploadedAt: stamp)),
        isTrue,
      );
      expect(
        isBackedUp(
          item(mediaType: MediaType.video, remoteThumbUploadedAt: stamp),
        ),
        isFalse,
      );
    });
  });

  group('kUploadableSources', () {
    test('includes the three uploadable sources', () {
      expect(
        kUploadableSources,
        containsAll(<MediaSourceType>[
          MediaSourceType.platformGallery,
          MediaSourceType.localFile,
          MediaSourceType.serviceConnector,
        ]),
      );
    });

    test('excludes sources that are never uploaded', () {
      expect(kUploadableSources, isNot(contains(MediaSourceType.networkUrl)));
      expect(
        kUploadableSources,
        isNot(contains(MediaSourceType.manifestEntry)),
      );
      expect(kUploadableSources, isNot(contains(MediaSourceType.signature)));
    });
  });

  // Issue #5815.
  group('a photo library item that keeps only a thumbnail', () {
    const on = LibraryThumbnailRule(apple: true);
    MediaItem photo({DateTime? original, DateTime? thumb}) => item(
      sourceType: MediaSourceType.platformGallery,
      remoteUploadedAt: original,
      remoteThumbUploadedAt: thumb,
    );

    test('uploads only its thumbnail', () {
      expect(isThumbOnlyMedia(photo(), library: on), isTrue);
      expect(isThumbOnlyMedia(photo()), isFalse);
      expect(isThumbOnlyMedia(item(), library: on), isFalse);
    });

    test('is backed up by its thumbnail', () {
      expect(isBackedUp(photo(), library: on), isFalse);
      expect(isBackedUp(photo(thumb: stamp), library: on), isTrue);
      expect(isBackedUp(photo(thumb: stamp)), isFalse);
    });

    test('is backed up by a full copy whose thumbnail never made it', () {
      expect(isBackedUp(photo(original: stamp), library: on), isTrue);
    });
  });
}
